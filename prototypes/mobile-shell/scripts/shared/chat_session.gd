# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## UI-facing chat ownership. Construction stays offline; requests never recycle.
const Offline = preload("res://scripts/shared/offline_chat.gd")
const Private = preload("res://scripts/shared/private_chat.gd")
const Paired = preload("res://scripts/shared/paired_chat.gd")
const Contract = preload("res://scripts/shared/chat_contract.gd")
const MAX_TRACKED_REQUESTS := 64
signal message_received(entry: Dictionary)
signal delivery_changed(result: Dictionary)
signal changed()
signal worker_owner_available(owner: RefCounted)
var adapter: RefCounted
var local_name := "Mote"
var room := "lobby"
var active := true
var provider_generation := 0
var _draft_clear_epoch := 1
var _draft_clear_exhausted := false
var next_request := 0
var _changing := false
var _dispatching := false
var _connections: Dictionary = {}
var _requests: Dictionary = {}
var _early_deliveries: Array[Dictionary] = []

func _init() -> void:
    _replace(Offline.new())

func _candidate_valid(candidate: RefCounted) -> bool:
    if candidate == null: return false
    for method in ["configure", "send_chat", "poll", "set_active", "disconnect_network", "snapshot"]:
        if not candidate.has_method(method): return false
    for signal_name in ["message_received", "delivery_changed", "changed"]:
        if not candidate.has_signal(signal_name): return false
    return true

func replacement_ready() -> bool:
    if _changing or _dispatching: return false
    if adapter != null and adapter.has_method("replacement_ready"):
        var ready: Variant = adapter.replacement_ready()
        return ready is bool and ready
    return true

func _replace(candidate: RefCounted) -> bool:
    if not _candidate_valid(candidate) or not replacement_ready() or candidate == adapter: return false
    if provider_generation >= Contract.MAX_SEQUENCE: return false
    _changing = true
    var configured: Variant = candidate.configure(local_name,room)
    if not configured is bool or not configured:
        _changing = false; return false
    candidate.set_active(active)
    var previous := adapter
    if previous != null:
        for signal_name in _connections:
            if previous.is_connected(signal_name,_connections[signal_name]): previous.disconnect(signal_name,_connections[signal_name])
    provider_generation += 1
    adapter = candidate
    _requests.clear(); _early_deliveries.clear()
    var source_ref: WeakRef = weakref(candidate)
    _connections = {
        "message_received": _on_message.bind(source_ref,provider_generation),
        "delivery_changed": _on_delivery.bind(source_ref,provider_generation),
        "changed": _on_changed.bind(source_ref,provider_generation),
    }
    for signal_name in _connections: candidate.connect(signal_name,_connections[signal_name])
    if previous != null: previous.disconnect_network()
    _changing = false
    changed.emit()
    return adapter == candidate

func _current(source: RefCounted, generation: int) -> bool:
    return not _changing and source == adapter and generation == provider_generation

func _on_message(entry: Variant, source_ref: WeakRef, generation: int) -> void:
    var source: RefCounted = source_ref.get_ref()
    if not active or not _current(source,generation) or not entry is Dictionary: return
    var outgoing: Dictionary = entry.duplicate(true)
    outgoing.provider_generation = generation
    message_received.emit(outgoing)

func _on_delivery(result: Variant, source_ref: WeakRef, generation: int) -> void:
    var source: RefCounted = source_ref.get_ref()
    if not _current(source,generation) or not result is Dictionary: return
    if _dispatching:
        if _early_deliveries.size() < 8: _early_deliveries.append(result.duplicate(true))
        return
    var raw_request: Variant = result.get("request")
    if not Contract.valid_sequence(raw_request): return
    var raw_state: Variant = result.get("status")
    if not raw_state is String: return
    for public_request in _requests.keys():
        var record: Dictionary = _requests[public_request]
        if record.source != source or record.generation != generation or record.local_request != int(raw_request): continue
        if record.enriched and (not result.get("draft_revision") is int or result.draft_revision != record.revision): return
        if not record.provider_epoch.is_empty() and (not result.get("provider_epoch") is String or result.provider_epoch != record.provider_epoch): return
        if record.owner_generation >= 0 and (not result.get("owner_generation") is int or result.owner_generation != record.owner_generation): return
        if raw_state == "delivered" and (record.get("message_id","").is_empty() or not result.get("message_id") is String or result.message_id != record.message_id): return
        var outgoing := _public_result(result,int(public_request),generation,int(record.revision))
        outgoing.clear_draft = outgoing.clear_draft and record.clear_available
        _track_result(int(public_request),outgoing)
        delivery_changed.emit(outgoing)
        return

func _on_changed(source_ref: WeakRef, generation: int) -> void:
    var source: RefCounted = source_ref.get_ref()
    if _current(source,generation): changed.emit()

func configure(name_value: String, room_value := "lobby") -> bool:
    if _changing or _dispatching or not Contract.valid_name(name_value) or not Contract.valid_room(room_value): return false
    var source := adapter; var generation := provider_generation
    var configured: Variant = source.configure(name_value,room_value)
    if not _current(source,generation) or not configured is bool or not configured: return false
    local_name = name_value.strip_edges(); room = room_value
    return true

func use_offline() -> bool:
    return _replace(Offline.new())

func start_private_host(port := 24873, address := "127.0.0.1") -> Error:
    if not active: return ERR_UNAUTHORIZED
    if not Contract.private_address(address) or port < 1024 or port > 65535: return ERR_INVALID_PARAMETER
    if not _replace(Private.new()): return ERR_BUSY
    var source := adapter; var generation := provider_generation
    var result: Error = source.start_host(port,address)
    return result if _current(source,generation) else ERR_BUSY

func join_private_host(address: String, port := 24873) -> Error:
    if not active: return ERR_UNAUTHORIZED
    if not Contract.private_address(address) or port < 1024 or port > 65535: return ERR_INVALID_PARAMETER
    if not _replace(Private.new()): return ERR_BUSY
    var source := adapter; var generation := provider_generation
    var result: Error = source.join_host(address,port)
    return result if _current(source,generation) else ERR_BUSY

func start_paired(profile: Dictionary) -> Error:
    # Trusted local provisioning, never a chat packet or GUI resource.
    if not active: return ERR_UNAUTHORIZED
    if not replacement_ready(): return ERR_BUSY
    var candidate := Paired.new()
    var provisioned: Error = candidate.provision_trusted(profile)
    if provisioned != OK: return provisioned
    if not _replace(candidate): return ERR_BUSY
    var generation := provider_generation
    worker_owner_available.emit(candidate.retirement_owner())
    if not _current(candidate,generation): return ERR_BUSY
    return candidate.start_provisioned()

func _refused(reason: String, revision: int) -> Dictionary:
    return {"status":"rejected","request":0,"reason":reason,"provider_generation":provider_generation,"draft_revision":revision,"clear_draft":false}

func send_chat(text: String, draft_revision: int = 0) -> Dictionary:
    if _changing or _dispatching: return _refused("busy",draft_revision)
    if not active: return _refused("inactive",draft_revision)
    if not Contract.valid_text(text) or draft_revision < 0 or draft_revision > Contract.MAX_SEQUENCE: return _refused("invalid",draft_revision)
    if next_request >= Contract.MAX_SEQUENCE: return _refused("invalid",draft_revision)
    if _requests.size() >= MAX_TRACKED_REQUESTS:
        var evicted := false
        for id in _requests.keys():
            if _requests[id].get("state") == "queued": _requests.erase(id); evicted = true; break
        if not evicted: return _refused("busy",draft_revision)
    var source := adapter; var generation := provider_generation
    next_request += 1
    var request_id := next_request
    _dispatching = true; _early_deliveries.clear()
    var raw: Variant
    if source.has_method("retirement_owner"): raw = source.send_chat(text,draft_revision)
    else: raw = source.send_chat(text)
    _dispatching = false
    if not _current(source,generation):
        _early_deliveries.clear()
        return {"status":"uncertain","request":request_id,"reason":"provider_changed","provider_generation":generation,"draft_revision":draft_revision,"clear_draft":false}
    var local_request: Variant = raw.get("request") if raw is Dictionary else null
    if not raw is Dictionary or not (Contract.valid_sequence(local_request) or (local_request is int and local_request == 0)):
        _early_deliveries.clear(); return _refused("invalid_result",draft_revision)
    # A synchronous result may precede admission. Resolve that source/request
    # before publishing one UI-facing result.
    for early in _early_deliveries:
        var early_request: Variant = early.get("request")
        var early_state: Variant = early.get("status")
        if not (Contract.valid_sequence(early_request) or (early_request is int and early_request == 0)) or not early_state is String: continue
        if int(early_request) == int(local_request) and early_state in ["accepted","queued","rejected","uncertain"]: raw = early
    _early_deliveries.clear()
    var outgoing := _public_result(raw,request_id,generation,draft_revision)
    if Contract.valid_sequence(local_request):
        _requests[request_id] = {"source":source,"generation":generation,"local_request":int(local_request),"revision":draft_revision,"state":outgoing.status,"enriched":raw.has("draft_revision"),"provider_epoch":outgoing.get("provider_epoch",""),"owner_generation":outgoing.get("owner_generation",-1),"clear_available":true}
        _track_result(request_id,outgoing)
    delivery_changed.emit(outgoing.duplicate(true))
    return outgoing

func _public_result(raw: Dictionary, request_id: int, generation: int, revision: int) -> Dictionary:
    var state: Variant = raw.get("status")
    var context_invalid: bool = (raw.has("draft_revision") and (not raw.draft_revision is int or raw.draft_revision != revision)) or (raw.has("provider_epoch") and not raw.provider_epoch is String) or (raw.has("owner_generation") and (not raw.owner_generation is int or raw.owner_generation < 0 or raw.owner_generation > Contract.MAX_SEQUENCE))
    if state is String and state == "queued":
        context_invalid = context_invalid or not raw.get("message_id") is String or raw.message_id.is_empty() or raw.message_id.length() > 128
    if not state is String or not state in ["pending","accepted","queued","delivered","rejected","retiring","uncertain"] or context_invalid:
        return {"status":"rejected","request":request_id,"provider_generation":generation,"draft_revision":revision,"reason":"invalid_result","clear_draft":false}
    var reason: Variant = raw.get("reason","")
    if not reason is String or reason.length() > 80: reason = "invalid_result"
    if state == "accepted" and adapter.get_script() not in [Offline,Private]:
        state = "uncertain"; reason = "unconfirmed_admission"
    # This epoch belongs to Session's UI clear permission, never a provider
    # packet. A callback can quiesce/resume while this result is being emitted.
    var result := {"status":state,"request":request_id,"provider_generation":generation,"draft_revision":revision,"draft_clear_epoch":_draft_clear_epoch,"reason":reason,"clear_draft":false}
    if raw.get("message_id") is String and raw.message_id.length() <= 128: result.message_id = raw.message_id
    if raw.get("provider_epoch") is String and raw.provider_epoch.length() <= 128: result.provider_epoch = raw.provider_epoch
    if raw.get("owner_generation") is int: result.owner_generation = raw.owner_generation
    var clear_allowed: Variant = raw.get("clear_draft",state == "accepted")
    result.clear_draft = active and not _draft_clear_exhausted and generation == provider_generation and clear_allowed is bool and clear_allowed and state in ["accepted","queued"]
    return result

func can_clear_draft(result: Dictionary) -> bool:
    var permit: Variant = result.get("clear_draft")
    var generation: Variant = result.get("provider_generation")
    var epoch: Variant = result.get("draft_clear_epoch")
    return active and not _changing and not _draft_clear_exhausted and permit is bool and permit and generation is int and generation == provider_generation and epoch is int and epoch == _draft_clear_epoch

func _track_result(id: int, result: Dictionary) -> void:
    if not _requests.has(id): return
    if result.status == "queued":
        _requests[id].state = "queued"
        _requests[id].message_id = result.get("message_id","")
        _requests[id].clear_available = false
    elif not result.status in ["pending","retiring"]: _requests.erase(id)

func poll(delta: float) -> void:
    # Inactive workers still drain definitive results and join retirement.
    if adapter != null: adapter.poll(delta)

func set_active(value: bool) -> void:
    if active and not value:
        if _draft_clear_epoch >= Contract.MAX_SEQUENCE:
            # Exhaustion permanently denies clear, retaining results and worker
            # retirement. Never wrap or reauthorize an earlier outgoing ticket.
            _draft_clear_exhausted = true
        else: _draft_clear_epoch += 1
    active = value
    if not value:
        for id in _requests: _requests[id].clear_available = false
    if adapter != null: adapter.set_active(value)

func retirement_owners() -> Array:
    if adapter != null and adapter.has_method("retirement_owner"):
        var owner: Variant = adapter.retirement_owner()
        if owner is RefCounted: return [owner]
    return []

func display_history() -> Array:
    if adapter == null: return []
    var history: Variant
    if adapter.has_method("display_history"): history = adapter.display_history()
    else: history = adapter.snapshot().get("history",[])
    return history.duplicate(true) if history is Array else []

func snapshot() -> Dictionary:
    var result: Variant = adapter.snapshot() if adapter != null else {}
    if not result is Dictionary: result = {}
    result = result.duplicate(true)
    result.provider_generation = provider_generation
    return result

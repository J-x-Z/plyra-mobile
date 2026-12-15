# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Data broker only: default offline, no socket, physics, files, resources or AppHost calls.
## The desktop authority resolves proposals; the mobile client consumes view snapshots.
const Contract = preload("res://scripts/platform/computer_scene_contract.gd")
const App = preload("res://scripts/platform/application_contract.gd")
const Epoch = preload("res://scripts/shared/chat_contract.gd")
signal changed()
signal view_changed(view: Dictionary)
signal packet_ready(connection_key: String, packet: Dictionary)
signal presence_proposed(proposal: Dictionary)
signal proposal_completed(result: Dictionary)
var role := "offline"
var status := "offline"
var active := true
var transport_available := false # A real trusted transport adapter remains to be injected.
var local_mote := Contract.default_mote()
var session_id := ""
var scene_id := ""
var authority_revision := 0
var scene_data: Dictionary = {}
var mote_data: Array = []
var peers: Dictionary = {}
var connection: Dictionary = {}
var view: Dictionary = {}
var pending: Dictionary = {}
var next_request_id := 1
var outgoing_sequence := 0
var incoming_sequence := 0
var rejected_packets := 0
var authorizer: Callable
var time_source: Callable

func _init(clock := Callable()) -> void:
    time_source = clock

func _now() -> int:
    if time_source.is_valid():
        var value: Variant = time_source.call()
        if App.integer(value,0): return int(value)
    return Time.get_ticks_msec()

func set_local_mote(value: Dictionary) -> bool:
    if role != "offline" or not Contract.mote(value): return false
    local_mote = value.duplicate(true); changed.emit(); return true

func set_presence_authorizer(callback: Callable) -> void:
    authorizer = callback # Trusted desktop integration only; not writable by packets.

func start_authority(scene_value: Dictionary, motes_value: Array) -> bool:
    if not active or role != "offline" or not Contract.view_data(scene_value,motes_value): return false
    scene_data = scene_value.duplicate(true); mote_data = motes_value.duplicate(true)
    scene_id = scene_value.scene_id; session_id = Epoch.new_epoch(); authority_revision = 1
    role = "authority"; status = "authority_contract"; changed.emit(); return true

func _mote_known(id: String) -> bool:
    for mote in mote_data:
        if mote.mote_id == id: return true
    return false

func bind_peer(key: String, mote_id: String, permission: Dictionary) -> Dictionary:
    if role != "authority" or not active or peers.has(key) or peers.size() >= Contract.MAX_BINDINGS or not App.token(key,48) or not _mote_known(mote_id) or not Contract.permissions(permission): return {}
    if permission.propose_presence:
        for peer in peers.values():
            if peer.binding.mote_id == mote_id and peer.binding.permissions.propose_presence: return {}
    var item := {"connection_key":key,"session_id":session_id,"connection_epoch":Epoch.new_epoch(),"scene_id":scene_id,"mote_id":mote_id,"authority_revision":authority_revision,"permissions":permission.duplicate(true)}
    peers[key] = {"binding":item,"in_seq":0,"out_seq":0,"last_request_id":0,"last_proposal_ms":-1000}
    return item.duplicate(true)

func attach_authority(binding: Dictionary) -> bool:
    if not active or role != "offline" or not Contract.binding(binding) or not binding.permissions.observe: return false
    connection = binding.duplicate(true); session_id = binding.session_id; scene_id = binding.scene_id
    authority_revision = int(binding.authority_revision)
    # An explicit trusted binding changes the logical identity of the same local
    # model. No second Mote/node or client-selected authority is created here.
    local_mote.mote_id = binding.mote_id
    role = "client"; status = "awaiting_snapshot"; changed.emit(); return true

func _envelope(key: String, kind: String, payload: Dictionary) -> Dictionary:
    if role != "authority" or not peers.has(key): return {}
    var peer: Dictionary = peers[key]
    if int(peer.out_seq) >= App.MAX_COUNTER: return {}
    var packet := {"schema":"plyra.computer-scene","version":1,"plane":"scene","kind":kind,"session_id":session_id,"connection_epoch":peer.binding.connection_epoch,"scene_id":scene_id,"authority_revision":authority_revision,"sequence":int(peer.out_seq)+1,"payload":payload.duplicate(true)}
    if not Contract.packet(packet): return {}
    peer.out_seq += 1
    return packet

func make_snapshot(key: String) -> Dictionary:
    if not active or not peers.has(key) or not peers[key].binding.permissions.observe: return {}
    return _envelope(key,"snapshot",{"scene":scene_data,"motes":mote_data})

func update_authoritative_view(scene_value: Dictionary, motes_value: Array) -> bool:
    if not active or role != "authority" or not Contract.view_data(scene_value,motes_value) or scene_value.scene_id != scene_id or authority_revision >= App.MAX_COUNTER: return false
    for item in peers.values():
        var found := false
        for mote in motes_value:
            if mote.mote_id == item.binding.mote_id: found = true
        if not found: return false
    scene_data = scene_value.duplicate(true); mote_data = motes_value.duplicate(true); authority_revision += 1
    _cancel_pending("superseded"); changed.emit(); return true

func receive(key: String, packet: Dictionary) -> bool:
    if not active or not Contract.packet(packet): rejected_packets += 1; return false
    if role == "client": return _client_receive(key,packet)
    if role == "authority": return _authority_receive(key,packet)
    rejected_packets += 1; return false

func receive_bytes(key: String, bytes: PackedByteArray) -> bool:
    var packet := Contract.decode(bytes)
    if packet.is_empty(): rejected_packets += 1; return false
    return receive(key,packet)

func _client_receive(key: String, packet: Dictionary) -> bool:
    if connection.is_empty() or key != connection.connection_key or packet.session_id != session_id or packet.connection_epoch != connection.connection_epoch or packet.scene_id != scene_id or int(packet.authority_revision) < authority_revision or int(packet.sequence) <= incoming_sequence: rejected_packets += 1; return false
    if packet.kind == "snapshot":
        var bound_mote := false
        for mote in packet.payload.motes:
            if mote.mote_id == connection.mote_id: bound_mote = true
        if not bound_mote: rejected_packets += 1; return false
        incoming_sequence = int(packet.sequence)
        var advanced := int(packet.authority_revision) > authority_revision
        authority_revision = int(packet.authority_revision)
        view = {"session_id":session_id,"connection_epoch":connection.connection_epoch,"authority_revision":authority_revision,"scene":packet.payload.scene.duplicate(true),"motes":packet.payload.motes.duplicate(true)}
        status = "view_contract"
        if advanced: _cancel_pending("superseded")
        # Completion callbacks may detach/background the client.
        if role != "client" or not active: return true
        view_changed.emit(view.duplicate(true)); changed.emit(); return true
    if packet.kind == "proposal_result":
        var request_id: int = int(packet.payload.request_id)
        if not pending.has(request_id) or packet.payload.mote_id != connection.mote_id: rejected_packets += 1; return false
        incoming_sequence = int(packet.sequence)
        var result: Dictionary = pending[request_id].result.duplicate(true)
        pending.erase(request_id); result.status = "accepted" if packet.payload.accepted else "rejected"; result.reason = packet.payload.reason
        # ACK never applies a client pose or changes local application authority.
        proposal_completed.emit(result); return true
    if packet.kind == "revoked":
        incoming_sequence = int(packet.sequence); detach(packet.payload.reason); return true
    rejected_packets += 1; return false

func propose_presence(presence: Dictionary) -> Dictionary:
    var refusal := {"status":"rejected","request_id":0,"reason":"disconnected","packet":{}}
    if not active: refusal.reason = "background"; return refusal
    if role != "client" or connection.is_empty() or status != "view_contract": return refusal
    if not connection.permissions.propose_presence: refusal.reason = "permission_denied"; return refusal
    if not Contract.presence(presence): refusal.reason = "invalid"; return refusal
    if not pending.is_empty(): refusal.reason = "busy"; return refusal
    if next_request_id > App.MAX_COUNTER or outgoing_sequence >= App.MAX_COUNTER: return refusal
    var request_id := next_request_id; next_request_id += 1; outgoing_sequence += 1
    var packet := {"schema":"plyra.computer-scene","version":1,"plane":"scene","kind":"presence_proposal","session_id":session_id,"connection_epoch":connection.connection_epoch,"scene_id":scene_id,"authority_revision":authority_revision,"sequence":outgoing_sequence,"payload":{"request_id":request_id,"mote_id":connection.mote_id,"based_on_revision":authority_revision,"presence":presence.duplicate(true)}}
    var result := {"status":"pending","request_id":request_id,"reason":"","packet":packet.duplicate(true)}
    pending[request_id] = {"result":result.duplicate(true),"deadline_ms":_now() + 3000}
    packet_ready.emit(connection.connection_key,packet.duplicate(true)); return result

func _authority_receive(key: String, packet: Dictionary) -> bool:
    if not peers.has(key) or packet.kind != "presence_proposal" or packet.session_id != session_id or packet.connection_epoch != peers[key].binding.connection_epoch or packet.scene_id != scene_id or int(packet.sequence) <= int(peers[key].in_seq) or int(packet.payload.request_id) <= int(peers[key].last_request_id) or packet.payload.mote_id != peers[key].binding.mote_id: rejected_packets += 1; return false
    var context: Dictionary = peers[key].binding.duplicate(true)
    var peer: Dictionary = peers[key]; peer.in_seq = int(packet.sequence); peer.last_request_id = int(packet.payload.request_id)
    if int(packet.authority_revision) != authority_revision: _reply(key,packet.payload,false,"stale_revision",context); return false
    if not peer.binding.permissions.propose_presence: _reply(key,packet.payload,false,"permission_denied",context); return false
    var now := _now()
    if not _authority_context(key,context) or int(packet.authority_revision)!=authority_revision:return false
    if now - int(peer.last_proposal_ms) < Contract.MIN_PROPOSAL_INTERVAL_MS: _reply(key,packet.payload,false,"rate",context); return false
    peer.last_proposal_ms = now
    var id := "%s:%d" % [key,int(packet.payload.request_id)]
    if pending.has(id) or pending.size() >= Contract.MAX_PROPOSALS: _reply(key,packet.payload,false,"busy",context); return false
    var proposal := {"connection_key":key,"connection_epoch":peer.binding.connection_epoch,"session_id":session_id,"authority_revision":authority_revision,"request_id":int(packet.payload.request_id),"mote_id":peer.binding.mote_id,"presence":packet.payload.presence.duplicate(true)}
    var permitted: Variant = authorizer.call(proposal.duplicate(true)) if authorizer.is_valid() else false
    # Both acceptance and refusal belong to the captured binding. A trusted
    # callback may detach/rebind before returning either true or false.
    if not _authority_context(key,context) or authority_revision != proposal.authority_revision:return false
    if not permitted is bool or not permitted: _reply(key,packet.payload,false,"permission_denied",context); return false
    pending[id] = {"proposal":proposal,"deadline_ms":now + 3000}
    presence_proposed.emit(proposal.duplicate(true)); return true

func _authority_context(key:String,context:Dictionary)->bool:
    if not active or role!="authority" or not peers.has(key):return false
    var binding:Dictionary=peers[key].binding
    return context.get("connection_key") == key and context.get("session_id") == session_id and context.get("connection_epoch") == binding.connection_epoch and context.get("mote_id") == binding.mote_id

func _reply(key: String, payload: Dictionary, accepted: bool, reason: String, context:Dictionary) -> void:
    if not _authority_context(key,context):return
    var packet := _envelope(key,"proposal_result",{"request_id":int(payload.request_id),"mote_id":payload.mote_id,"accepted":accepted,"reason":reason})
    if not packet.is_empty(): packet_ready.emit(key,packet)

func resolve_presence(key: String, request_id: int, accepted: bool, committed_presence := {}) -> bool:
    var id := "%s:%d" % [key,request_id]
    if not active or role != "authority" or not peers.has(key) or not pending.has(id): return false
    var proposal: Dictionary = pending[id].proposal
    var context: Dictionary = peers[key].binding.duplicate(true)
    if proposal.connection_epoch != peers[key].binding.connection_epoch or proposal.session_id != session_id or int(proposal.authority_revision) != authority_revision: return false
    if accepted and (not Contract.presence(committed_presence) or authority_revision >= App.MAX_COUNTER): return false
    pending.erase(id)
    var resolved_revision:=authority_revision
    if accepted:
        for mote in mote_data:
            if mote.mote_id == proposal.mote_id: mote.presence = committed_presence.duplicate(true)
        authority_revision += 1;resolved_revision=authority_revision
        _cancel_pending("superseded")
    if not _authority_context(key,context) or authority_revision!=resolved_revision:return false
    _reply(key,proposal,accepted,"accepted" if accepted else "permission_denied",context)
    return true

func revoke_peer(key: String, reason := "permission_denied") -> void:
    if not peers.has(key) or not reason in ["disconnected","background","permission_denied","superseded"]: return
    var packet := _envelope(key,"revoked",{"reason":reason})
    peers.erase(key)
    for id in pending.keys():
        if pending[id].proposal.connection_key == key: pending.erase(id)
    if not packet.is_empty(): packet_ready.emit(key,packet)

func _cancel_pending(reason: String) -> void:
    var records := pending.values().duplicate(true); pending.clear()
    for item in records:
        if item.has("result"):
            var result: Dictionary = item.result
            result.status = "rejected"; result.reason = reason; proposal_completed.emit(result)
        elif item.has("proposal"):
            _reply(item.proposal.connection_key,item.proposal,false,reason,item.proposal)

func detach(reason := "disconnected") -> void:
    var records := pending.values().duplicate(true)
    pending.clear(); peers.clear(); connection.clear(); view.clear(); scene_data.clear(); mote_data.clear()
    role = "offline"; status = "offline"; session_id = ""; scene_id = ""; authority_revision = 0
    outgoing_sequence = 0; incoming_sequence = 0
    for item in records:
        if item.has("result"):
            var result: Dictionary = item.result
            result.status = "rejected"; result.reason = reason; proposal_completed.emit(result)
    view_changed.emit({}); changed.emit()

func set_active(value: bool) -> void:
    if active == value: return
    active = value
    if not value: detach("background")
    changed.emit()

func poll() -> void:
    var now := _now()
    for id in pending.keys():
        if not pending.has(id) or now < int(pending[id].deadline_ms): continue
        var item: Dictionary = pending[id]; pending.erase(id)
        if item.has("result"):
            var result: Dictionary = item.result
            result.status = "rejected"; result.reason = "timeout"; proposal_completed.emit(result)
        else: _reply(item.proposal.connection_key,item.proposal,false,"timeout",item.proposal)

func snapshot() -> Dictionary:
    return {"role":role,"status":status,"active":active,"transport_available":transport_available,"local_mote":local_mote.duplicate(true),"authority_revision":authority_revision,"view":view.duplicate(true),"bound_peers":peers.size(),"pending_proposals":pending.size(),"rejected_packets":rejected_packets}

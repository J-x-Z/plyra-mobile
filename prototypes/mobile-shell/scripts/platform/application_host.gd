# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Authority broker for a trusted local ApplicationBackend. Not an application renderer.
const Contract = preload("res://scripts/platform/application_contract.gd")
const Backend = preload("res://scripts/platform/application_backend.gd")
const Epoch = preload("res://scripts/shared/chat_contract.gd")
signal changed()
signal request_completed(result: Dictionary)
signal application_changed(instance: Dictionary)
signal surface_invalidated(instance_id: String)
signal frame_presented(frame: Dictionary)
var backend: RefCounted
var active := true
var epoch := Epoch.new_epoch()
var epoch_revision := 1
var capabilities: Dictionary = {}
var apps: Array = []
var replaces_catalogue:=false
var instances: Dictionary = {}
var pending: Dictionary = {}
var completed: Dictionary = {}
var surfaces: Dictionary = {}
var primary_contacts: Dictionary = {}
var pointer_contacts: Dictionary = {}
var held_keys: Dictionary = {}
var preedits: Dictionary = {}
var next_request_id := 1
var rejected_events := 0
var request_timeout_ms := 8000
var time_source: Callable
var transitioning := false

func _init(clock := Callable()) -> void:
    time_source = clock
    inject_backend(Backend.new())

func _now() -> int:
    if time_source.is_valid():
        var value: Variant = time_source.call()
        if Contract.integer(value,0): return int(value)
    return Time.get_ticks_msec()

func _disconnect_backend() -> void:
    if backend == null: return
    if backend.event_received.is_connected(_receive_event): backend.event_received.disconnect(_receive_event)
    if backend.frame_received.is_connected(_receive_frame): backend.frame_received.disconnect(_receive_frame)
    if backend.capabilities_changed.is_connected(_capabilities_changed): backend.capabilities_changed.disconnect(_capabilities_changed)

    if backend.catalogue_changed.is_connected(_catalogue_changed): backend.catalogue_changed.disconnect(_catalogue_changed)

func _catalogue_changed() -> void:
    if transitioning or not capabilities.catalog or backend.capabilities()!=capabilities:return
    var rows:Variant=backend.catalogue()
    if not Contract.catalogue(rows):return
    var present:Dictionary={}
    for row in rows:present[row.app_ref]=true
    for instance in instances.values():
        if not present.has(instance.app_ref):return
    for item in pending.values():
        if not present.has(item.request.app_ref):return
    replaces_catalogue=true
    apps=rows.duplicate(true)
    changed.emit()

func inject_backend(candidate: RefCounted) -> bool:
    if transitioning or not candidate is Backend or candidate == backend: return false
    var caps: Variant = candidate.capabilities()
    var catalog: Variant = candidate.catalogue() if Contract.capabilities(caps) and caps.catalog else []
    if not Contract.capabilities(caps) or not Contract.catalogue(catalog): return false
    if backend != null:
        _revoke("backend_replaced")
        _disconnect_backend()
    backend = candidate; capabilities = caps.duplicate(true); apps = catalog.duplicate(true)
    backend.event_received.connect(_receive_event)
    backend.frame_received.connect(_receive_frame)
    replaces_catalogue=false
    backend.capabilities_changed.connect(_capabilities_changed)
    backend.catalogue_changed.connect(_catalogue_changed)
    changed.emit(); return true

func _capabilities_changed() -> void:
    if transitioning: return
    replaces_catalogue=false
    var caps: Variant = backend.capabilities()
    var catalog: Variant = backend.catalogue() if Contract.capabilities(caps) and caps.catalog else []
    if not Contract.capabilities(caps) or not Contract.catalogue(catalog) or caps.backend_id != capabilities.backend_id or int(caps.revision) <= int(capabilities.revision):
        # A malformed capability transition cannot leave old input leases active.
        _revoke("capability_changed")
        capabilities = Backend.new().capabilities(); apps = []; changed.emit(); return
    _revoke("capability_changed")
    capabilities = caps.duplicate(true); apps = catalog.duplicate(true); changed.emit()

func set_active(value: bool) -> void:
    if active == value: return
    active = value
    if not value: _revoke("background")
    changed.emit()

func _revoke(reason: String) -> void:
    transitioning = true
    var previous := epoch
    # Rotate before calling the backend or user signals, so reentrant late events
    # are already stale. Resuming never reconnects or restores old input authority.
    epoch = Epoch.new_epoch(); epoch_revision += 1
    var requests := pending.values().duplicate(true); pending.clear()
    var contacts := primary_contacts.values().duplicate(true); primary_contacts.clear()
    for entries in pointer_contacts.values(): contacts.append_array(entries.values().duplicate(true))
    for entries in held_keys.values(): contacts.append_array(entries.values().duplicate(true))
    contacts.append_array(preedits.values().duplicate(true))
    pointer_contacts.clear();held_keys.clear();preedits.clear()
    var old_instances := instances.keys(); instances.clear()
    var old_surfaces := surfaces.keys(); surfaces.clear()
    if backend != null:
        for lease in contacts: backend.revoke_input(lease,reason)
        backend.revoke_epoch(previous,reason)
    for id in old_surfaces: surface_invalidated.emit(id)
    for item in requests:
        if backend != null: backend.cancel_request(item.request.request_id,previous)
        _complete(item.request,"rejected",reason)
    for id in old_instances: application_changed.emit({"instance_id":id,"state":"revoked","epoch":previous,"reason":reason})
    transitioning = false

func _invalidate_surface(id: String) -> void:
    var expected_epoch:=epoch
    surfaces.erase(id); _release_input(id,"superseded")
    if epoch==expected_epoch: surface_invalidated.emit(id)

func _release_contact(id: String, reason: String) -> void:
    if not primary_contacts.has(id): return
    var lease: Dictionary = primary_contacts[id].duplicate(true)
    primary_contacts.erase(id)
    if backend != null: backend.revoke_input(lease,reason)

func _release_input(id: String, reason: String) -> void:
    # Clear all old state before the first trusted callback. A callback may bind
    # a new backend reusing this instance ID; never erase its newer input state.
    var bound_backend: RefCounted=backend
    var leases: Array=[]
    if primary_contacts.has(id): leases.append(primary_contacts[id].duplicate(true));primary_contacts.erase(id)
    if pointer_contacts.has(id): leases.append_array(pointer_contacts[id].values().duplicate(true));pointer_contacts.erase(id)
    if held_keys.has(id): leases.append_array(held_keys[id].values().duplicate(true));held_keys.erase(id)
    if preedits.has(id): leases.append(preedits[id].duplicate(true));preedits.erase(id)
    var requests: Array=[]
    for request_id in pending.keys():
        if not pending.has(request_id): continue
        var pending_request: Dictionary = pending[request_id].request
        if pending_request.instance_id != id or not pending_request.operation in Contract.INPUT_OPERATIONS: continue
        pending.erase(request_id);requests.append(pending_request.duplicate(true))
    for lease in leases:
        if bound_backend!=null: bound_backend.revoke_input(lease,reason)
    for request in requests:
        if bound_backend!=null: bound_backend.cancel_request(request.request_id,request.epoch)
        _complete(request,"rejected",reason)

func catalogue() -> Array:
    return apps.duplicate(true)

func _app_known(app_ref: String) -> bool:
    for item in apps:
        if item.app_ref == app_ref: return true
    return false

func request_launch(app_ref: String, size := Vector2i(360,720)) -> Dictionary:
    return _request("launch",app_ref,"",{"size":[size.x,size.y]})

func request_focus(instance_id: String) -> Dictionary:
    return _request_instance("focus",instance_id,{})

func request_show(instance_id: String, visible := true) -> Dictionary:
    var generation: int = instances[instance_id].generation + 1 if instances.has(instance_id) else 1
    return _request_instance("show",instance_id,{"visible":visible,"generation":generation})

func request_resize(instance_id: String, size: Vector2i) -> Dictionary:
    var generation: int = instances[instance_id].generation + 1 if instances.has(instance_id) else 1
    return _request_instance("resize",instance_id,{"size":[size.x,size.y],"generation":generation})

func request_close(instance_id: String) -> Dictionary:
    return _request_instance("close",instance_id,{})

func _frame_metadata(value: Dictionary) -> Dictionary:
    var metadata := value.duplicate(true)
    metadata.erase("texture")
    return metadata if Contract.frame(metadata) else {}

func request_primary_touch(instance_id: String, source_frame: Dictionary, phase: String, normalized_position: Vector2, contact_id := 1) -> Dictionary:
    return _request_instance("touch",instance_id,{"frame":_frame_metadata(source_frame),"phase":phase,"contact_id":contact_id,"position":[normalized_position.x,normalized_position.y]})

func request_text_commit(instance_id: String, source_frame: Dictionary, text: String) -> Dictionary:
    # Committed Unicode only. IME preedit/selection and hardware key events need
    # separate negotiated contracts; this method never accepts raw keycodes.
    return _request_instance("text",instance_id,{"frame":_frame_metadata(source_frame),"text":text})

func request_pointer(instance_id: String, source_frame: Dictionary, phase: String, position: Vector2, button: int=0, scroll: Vector2=Vector2.ZERO, pointer_id: int=1) -> Dictionary:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return {"status":"rejected","request_id":0,"operation":"pointer","reason":"invalid"}
    return _request_instance("pointer",instance_id,{"frame":_frame_metadata(source_frame),"phase":phase,"pointer_id":pointer_id,"button":button,"position":[position.x,position.y],"scroll":[scroll.x,scroll.y]})

func request_hardware_key(instance_id: String, source_frame: Dictionary, phase: String, key_id: int, keycode: int, physical_keycode: int, unicode_value: int=0, location: int=0, modifiers: int=0) -> Dictionary:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return {"status":"rejected","request_id":0,"operation":"key","reason":"invalid"}
    return _request_instance("key",instance_id,{"frame":_frame_metadata(source_frame),"phase":phase,"key_id":key_id,"keycode":keycode,"physical_keycode":physical_keycode,"unicode":unicode_value,"location":location,"modifiers":modifiers})

func request_preedit(instance_id: String, source_frame: Dictionary, phase: String, composition_id: int, text: String="", cursor: int=0, anchor: int=0) -> Dictionary:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return {"status":"rejected","request_id":0,"operation":"preedit","reason":"invalid"}
    return _request_instance("preedit",instance_id,{"frame":_frame_metadata(source_frame),"phase":phase,"composition_id":composition_id,"text":text,"cursor":cursor,"anchor":anchor})

func _extended_input_valid(operation: String, id: String, payload: Dictionary) -> bool:
    if operation=="pointer":
        var buttons: Dictionary=pointer_contacts.get(id,{})
        if payload.phase=="down":
            for button_lease in buttons.values():
                if button_lease.pointer_id!=payload.pointer_id: return false
            return not buttons.has(int(payload.button)) and buttons.size()<3
        if payload.phase in ["up","cancel"]:
            return buttons.has(int(payload.button)) and buttons[int(payload.button)].pointer_id==payload.pointer_id
        for button_lease in buttons.values():
            if button_lease.pointer_id!=payload.pointer_id: return false
        return true
    if operation=="key":
        var keys: Dictionary=held_keys.get(id,{})
        if payload.phase=="down":
            var count: int=0
            for held in held_keys.values(): count+=held.size()
            for key_lease in keys.values():
                if key_lease.keycode==payload.keycode and key_lease.physical_keycode==payload.physical_keycode and key_lease.location==payload.location: return false
            return not keys.has(int(payload.key_id)) and count<Contract.MAX_HELD_KEYS
        if not keys.has(int(payload.key_id)): return false
        var lease: Dictionary=keys[int(payload.key_id)]
        return lease.keycode==payload.keycode and lease.physical_keycode==payload.physical_keycode and lease.location==payload.location
    if operation=="preedit":
        if payload.phase=="clear": return preedits.has(id) and preedits[id].composition_id==payload.composition_id
        return not preedits.has(id) or preedits[id].composition_id==payload.composition_id
    return true

func _remember_extended(operation: String,id: String,payload: Dictionary) -> void:
    var lease:=payload.duplicate(true)
    lease.kind=operation
    if operation=="pointer":
        if payload.phase in ["down","up","cancel"]:
            if not pointer_contacts.has(id): pointer_contacts[id]={}
            pointer_contacts[id][int(payload.button)]=lease
        else:
            for button in pointer_contacts.get(id,{}):
                pointer_contacts[id][button].frame=payload.frame.duplicate(true)
                pointer_contacts[id][button].position=payload.position.duplicate()
    elif operation=="key":
        if not held_keys.has(id): held_keys[id]={}
        held_keys[id][int(payload.key_id)]=lease
    elif operation=="preedit": preedits[id]=lease

func cancel_instance_input(instance_id: String, expected_epoch: String, reason: String = "cancelled") -> bool:
    # Trusted frontend cancellation only; a stale view cannot cancel a new
    # backend's reused instance identity. No focus/surface authority is granted.
    if transitioning or expected_epoch!=epoch or not Contract.token(instance_id) or not instances.has(instance_id): return false
    if reason not in ["cancelled","background","superseded","closed","capability_changed","backend_replaced"]: return false
    _release_input(instance_id,reason)
    return true

func cancel_launch_request(request_id: int, expected_epoch: String) -> bool:
    # A trusted transaction owner may cancel only a pending launch in its epoch.
    # Withdraw before backend callbacks so a synchronous late ACK is already stale.
    if transitioning or expected_epoch != epoch or not Contract.integer(request_id) or not pending.has(request_id): return false
    var request: Dictionary = pending[request_id].request
    if request.operation != "launch" or request.epoch != expected_epoch: return false
    pending.erase(request_id)
    if backend != null: backend.cancel_request(request_id,expected_epoch)
    _complete(request,"rejected","cancelled")
    return true

func _request_instance(operation: String, instance_id: String, payload: Dictionary) -> Dictionary:
    if not instances.has(instance_id): return _refusal(operation,"","", "not_found")
    return _request(operation,instances[instance_id].app_ref,instance_id,payload)

func _refusal(operation: String, app_ref: String, instance_id: String, reason: String) -> Dictionary:
    return {"status":"rejected","request_id":0,"epoch":epoch,"backend_id":capabilities.backend_id,"operation":operation,"app_ref":app_ref,"instance_id":instance_id,"reason":reason}

func _request(operation: String, app_ref: String, instance_id: String, payload: Dictionary) -> Dictionary:
    if transitioning: return _refusal(operation,app_ref,instance_id,"cancelled")
    if not active: return _refusal(operation,app_ref,instance_id,"background")
    if not capabilities.available: return _refusal(operation,app_ref,instance_id,"unavailable")
    if not capabilities.get(operation,false) or (operation in Contract.V2_OPERATIONS and int(capabilities.version)!=Contract.INPUT_VERSION): return _refusal(operation,app_ref,instance_id,"unsupported")
    if not _app_known(app_ref): return _refusal(operation,app_ref,instance_id,"not_catalogued")
    if pending.size() >= Contract.MAX_REQUESTS or next_request_id > Contract.MAX_COUNTER or (operation == "launch" and instances.size() >= Contract.MAX_INSTANCES): return _refusal(operation,app_ref,instance_id,"limit")
    if not instance_id.is_empty():
        for item in pending.values():
            if item.request.instance_id == instance_id: return _refusal(operation,app_ref,instance_id,"busy")
        if operation == "focus" and (not instances[instance_id].visible or instances[instance_id].state == "error"): return _refusal(operation,app_ref,instance_id,"invalid")
    var version: int=Contract.INPUT_VERSION if operation in Contract.V2_OPERATIONS else Contract.VERSION
    var request := {"schema":"plyra.mobile.application-request","version":version,"request_id":next_request_id,"epoch":epoch,"backend_id":capabilities.backend_id,"capability_revision":capabilities.revision,"operation":operation,"app_ref":app_ref,"instance_id":instance_id,"instance_generation":instances[instance_id].generation if instances.has(instance_id) else 0,"payload":payload.duplicate(true)}
    if not Contract.request(request): return _refusal(operation,app_ref,instance_id,"invalid")
    if operation in Contract.INPUT_OPERATIONS:
        var source: Dictionary = payload.frame
        if not can_route_input(instance_id,source.epoch,int(source.generation),int(source.frame_sequence)) or source != _frame_metadata(surfaces[instance_id]): return _refusal(operation,app_ref,instance_id,"permission_denied")
        if operation == "touch":
            if payload.phase == "begin":
                if not primary_contacts.is_empty(): return _refusal(operation,app_ref,instance_id,"busy")
            elif not primary_contacts.has(instance_id) or int(primary_contacts[instance_id].contact_id) != int(payload.contact_id) or primary_contacts[instance_id].frame.epoch != source.epoch or int(primary_contacts[instance_id].frame.generation) != int(source.generation): return _refusal(operation,app_ref,instance_id,"invalid")
        elif not _extended_input_valid(operation,instance_id,payload): return _refusal(operation,app_ref,instance_id,"invalid")
    next_request_id += 1
    pending[request.request_id] = {"request":request.duplicate(true),"deadline_ms":_now() + clampi(request_timeout_ms,100,30000),"was_visible":instances[instance_id].visible if instances.has(instance_id) else false}
    if operation == "touch": primary_contacts[instance_id] = {"frame":payload.frame.duplicate(true),"contact_id":payload.contact_id,"position":payload.position.duplicate()}
    elif operation in Contract.V2_OPERATIONS: _remember_extended(operation,instance_id,payload)
    if operation == "focus":
        for id in pending.keys():
            if not pending.has(id): continue
            if id == request.request_id or pending[id].request.operation != "focus": continue
            var older: Dictionary = pending[id].request
            pending.erase(id); backend.cancel_request(id,older.epoch); _complete(older,"rejected","superseded")
        _unfocus_all()
    if operation in ["show","resize","close"] and instances.has(instance_id):
        var item: Dictionary = instances[instance_id]
        item.focused = false; item.visible = false; _invalidate_surface(instance_id)
        if request.epoch==epoch and pending.has(request.request_id): application_changed.emit(item.duplicate(true))
    # Register pending before dispatch. A backend may complete synchronously.
    # UI callbacks above can background the host. Never dispatch after revocation.
    if not pending.has(request.request_id) or not active or request.epoch != epoch:
        return completed[request.request_id].duplicate(true) if completed.has(request.request_id) else _refusal(operation,app_ref,instance_id,"cancelled")
    if not backend.submit(request.duplicate(true)) and pending.has(request.request_id):
        pending.erase(request.request_id)
        if operation in Contract.INPUT_OPERATIONS: _mark_error(instance_id,"backend_error")
        _complete(request,"rejected","backend_error")
    if completed.has(request.request_id): return completed[request.request_id].duplicate(true)
    return {"status":"pending","request_id":request.request_id,"epoch":request.epoch,"backend_id":request.backend_id,"operation":operation,"app_ref":app_ref,"instance_id":instance_id,"reason":""}

func _unfocus_all(emit_updates := true, except_id := "") -> Array[Dictionary]:
    var updates: Array[Dictionary] = []
    var expected_epoch:=epoch
    for id in instances.keys():
        if epoch!=expected_epoch: return []
        if not instances.has(id) or id == except_id: continue
        if instances[id].focused:
            var item: Dictionary = instances[id]
            item.focused = false; _release_input(id,"superseded"); updates.append(item.duplicate(true))
    if emit_updates and epoch==expected_epoch:
        for item in updates:
            if epoch!=expected_epoch: break
            application_changed.emit(item)
    return updates

func _complete(request: Dictionary, status: String, reason: String, instance_id := "") -> void:
    var result := {"status":status,"request_id":request.request_id,"epoch":request.epoch,"backend_id":request.backend_id,"operation":request.operation,"app_ref":request.app_ref,"instance_id":request.instance_id if instance_id.is_empty() else instance_id,"reason":reason}
    if request.operation in Contract.V2_OPERATIONS:
        result.version=Contract.INPUT_VERSION
        result.payload=request.payload.duplicate(true) if status=="confirmed" else {}
    completed[request.request_id] = result
    while completed.size() > 64: completed.erase(completed.keys()[0])
    request_completed.emit(result.duplicate(true)); changed.emit()

func _current(event: Dictionary) -> bool:
    return active and capabilities.available and event.backend_id == capabilities.backend_id and event.epoch == epoch and int(event.capability_revision) == int(capabilities.revision)

func _receive_event(event: Dictionary) -> void:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return
    if not event.get("kind") is String: rejected_events += 1; return
    if event.get("kind") == "result" and Contract.result(event):
        _receive_result(event); return
    if event.get("kind") == "lifecycle" and Contract.lifecycle(event):
        _receive_lifecycle(event); return
    rejected_events += 1

func _receive_result(event: Dictionary) -> void:
    if not _current(event) or not pending.has(int(event.request_id)): rejected_events += 1; return
    var pending_item: Dictionary = pending[int(event.request_id)]
    var request: Dictionary = pending_item.request
    if event.version!=request.version or event.operation != request.operation or event.app_ref != request.app_ref or int(event.instance_generation) != int(request.instance_generation) or (request.operation != "launch" and event.instance_id != request.instance_id): rejected_events += 1; return
    if request.operation != "launch" and (not instances.has(request.instance_id) or int(instances[request.instance_id].generation) != int(request.instance_generation)): rejected_events += 1; return
    if event.ok:
        if request.operation == "launch":
            if instances.has(event.instance_id) or instances.size() >= Contract.MAX_INSTANCES or event.payload.size != request.payload.size: rejected_events += 1; return
        elif request.operation in ["show","resize"]:
            if event.payload != request.payload: rejected_events += 1; return
        elif request.operation in Contract.INPUT_OPERATIONS:
            # New pixels may legitimately arrive after an input was submitted.
            # The ACK mirrors the submitted snapshot; current focus/generation
            # must remain valid, but its frame sequence may have advanced.
            if event.payload != request.payload or not surfaces.has(request.instance_id) or not can_route_input(request.instance_id,request.epoch,int(request.instance_generation),int(surfaces[request.instance_id].frame_sequence)): rejected_events += 1; return
        if not capabilities.get(request.operation,false): rejected_events += 1; return
    pending.erase(int(event.request_id))
    if not event.ok:
        if instances.has(request.instance_id):
            if request.operation=="close" and event.reason=="busy":
                var retained:Dictionary=instances[request.instance_id]
                retained.visible=pending_item.was_visible
                retained.state="visible" if retained.visible else "hidden"
                application_changed.emit(retained.duplicate(true))
            elif request.operation in Contract.INPUT_OPERATIONS and event.reason=="unsupported":
                # A field can withdraw text-input-v3 between tap and commit.
                # Retire only the input lease. The app and frame remain valid.
                _release_input(request.instance_id,event.reason)
            else:
                _mark_error(request.instance_id,event.reason)
        _complete(request,"rejected",event.reason); return
    var unfocused_updates: Array[Dictionary] = []
    match request.operation:
        "launch":
            instances[event.instance_id] = {"instance_id":event.instance_id,"app_ref":event.app_ref,"epoch":epoch,"generation":1,"size":event.payload.size.duplicate(),"visible":false,"focused":false,"state":"created","event_sequence":0,"last_error":""}
        "focus":
            unfocused_updates = _unfocus_all(false,event.instance_id)
            if not _current(event) or not instances.has(event.instance_id):
                _complete(request,"rejected","cancelled"); return
            instances[event.instance_id].focused = true
        "show":
            instances[event.instance_id].generation = int(event.payload.generation)
            instances[event.instance_id].visible = event.payload.visible
            instances[event.instance_id].state = "visible" if event.payload.visible else "hidden"
            instances[event.instance_id].last_error = ""; _invalidate_surface(event.instance_id)
        "resize":
            instances[event.instance_id].generation = int(event.payload.generation)
            instances[event.instance_id].size = event.payload.size.duplicate()
            instances[event.instance_id].visible = pending_item.was_visible
            instances[event.instance_id].state = "visible" if pending_item.was_visible else "hidden"
            instances[event.instance_id].last_error = ""; _invalidate_surface(event.instance_id)
        "close":
            _invalidate_surface(event.instance_id)
            if _current(event): instances.erase(event.instance_id)
        "touch":
            if request.payload.phase in ["end","cancel"]: primary_contacts.erase(event.instance_id)
        "pointer":
            if request.payload.phase in ["up","cancel"] and pointer_contacts.has(event.instance_id):
                pointer_contacts[event.instance_id].erase(int(request.payload.button))
                if pointer_contacts[event.instance_id].is_empty(): pointer_contacts.erase(event.instance_id)
        "key":
            if request.payload.phase in ["up","cancel"] and held_keys.has(event.instance_id):
                held_keys[event.instance_id].erase(int(request.payload.key_id))
                if held_keys[event.instance_id].is_empty(): held_keys.erase(event.instance_id)
        "preedit":
            if request.payload.phase=="clear": preedits.erase(event.instance_id)
        "text": preedits.erase(event.instance_id)
    if not _current(event):
        _complete(request,"rejected","cancelled");return
    var update: Dictionary = instances[event.instance_id].duplicate(true) if instances.has(event.instance_id) else {"instance_id":event.instance_id,"state":"closed","epoch":event.epoch}
    for item in unfocused_updates: application_changed.emit(item)
    application_changed.emit(update)
    _complete(request,"confirmed","",event.instance_id)

func _cancel_instance(id: String, reason: String) -> void:
    var bound_backend: RefCounted=backend
    var requests: Array[Dictionary]=[]
    for request_id in pending.keys():
        if not pending.has(request_id): continue
        var request: Dictionary = pending[request_id].request
        if request.instance_id != id: continue
        pending.erase(request_id);requests.append(request.duplicate(true))
    for request in requests:
        if bound_backend!=null: bound_backend.cancel_request(request.request_id,request.epoch)
        _complete(request,"rejected",reason)

func _mark_error(id: String, reason: String) -> void:
    if not instances.has(id): return
    var item: Dictionary = instances[id]
    item.visible = false; item.focused = false; item.state = "error"; item.last_error = reason
    var expected_epoch:=epoch
    _invalidate_surface(id)
    if epoch==expected_epoch: application_changed.emit(item.duplicate(true))

func _receive_lifecycle(event: Dictionary) -> void:
    if not _current(event) or not instances.has(event.instance_id): rejected_events += 1; return
    var item: Dictionary = instances[event.instance_id]
    if int(event.event_sequence) <= int(item.event_sequence): rejected_events += 1; return
    var operation: String = {"focus":"focus","visibility":"show","resized":"resize","closed":"","error":""}[event.event]
    if not operation.is_empty() and not capabilities.get(operation,false): rejected_events += 1; return
    if event.event in ["visibility","resized"] and int(event.payload.generation) <= int(item.generation): rejected_events += 1; return
    if event.event == "focus" and event.payload.focused and (not item.visible or item.state == "error"): rejected_events += 1; return
    item.event_sequence = int(event.event_sequence)
    match event.event:
        "closed":
            _cancel_instance(event.instance_id,"closed")
            if not _current(event): return
            _invalidate_surface(event.instance_id)
            if not _current(event): return
            instances.erase(event.instance_id)
        "error":
            _cancel_instance(event.instance_id,event.payload.reason)
            if not _current(event): return
            _mark_error(event.instance_id,event.payload.reason)
        "focus":
            if event.payload.focused: _unfocus_all(false,event.instance_id)
            item.focused = event.payload.focused
            if not item.focused: _release_input(event.instance_id,"superseded")
        "visibility":
            _cancel_instance(event.instance_id,"superseded")
            if not _current(event): return
            _invalidate_surface(event.instance_id)
            if not _current(event): return
            item.generation = int(event.payload.generation); item.visible = event.payload.visible
            item.focused = false
            item.state = "visible" if item.visible else "hidden"
            item.last_error = ""
        "resized":
            _cancel_instance(event.instance_id,"superseded")
            if not _current(event): return
            _invalidate_surface(event.instance_id)
            if not _current(event): return
            item.generation = int(event.payload.generation); item.size = event.payload.size.duplicate(); item.focused = false
    if not _current(event): return
    application_changed.emit(item.duplicate(true) if instances.has(event.instance_id) else {"instance_id":event.instance_id,"state":"closed","epoch":epoch})
    changed.emit()

func _receive_frame(envelope: Dictionary, texture: Texture2D) -> void:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return
    if not Contract.frame(envelope) or not _current(envelope) or not capabilities.surface or not instances.has(envelope.instance_id) or texture == null: rejected_events += 1; return
    var item: Dictionary = instances[envelope.instance_id]
    if not item.visible or item.state != "visible" or int(envelope.generation) != int(item.generation) or envelope.size != item.size or Vector2i(texture.get_width(),texture.get_height()) != Vector2i(envelope.size[0],envelope.size[1]): rejected_events += 1; return
    if surfaces.has(envelope.instance_id) and int(envelope.frame_sequence) <= int(surfaces[envelope.instance_id].frame_sequence): rejected_events += 1; return
    var frame := envelope.duplicate(true); frame.texture = texture
    surfaces[envelope.instance_id] = frame; frame_presented.emit(frame.duplicate(true))

func surface_snapshot(instance_id: String) -> Dictionary:
    return surfaces[instance_id].duplicate(true) if surfaces.has(instance_id) else {}

func can_route_input(instance_id: String, owner_epoch: String, generation: int, frame_sequence: int) -> bool:
    if not active or owner_epoch != epoch or not capabilities.focus or not capabilities.surface or not instances.has(instance_id) or not surfaces.has(instance_id): return false
    var item: Dictionary = instances[instance_id]; var frame: Dictionary = surfaces[instance_id]
    # A trusted backend may accidentally reuse and resize an ImageTexture object
    # after publishing it. Its accepted envelope alone cannot preserve this lease.
    if not frame.get("texture") is Texture2D or frame.texture.get_width()!=int(frame.size[0]) or frame.texture.get_height()!=int(frame.size[1]): return false
    return item.visible and item.focused and item.state == "visible" and generation == int(item.generation) and generation == int(frame.generation) and frame_sequence == int(frame.frame_sequence)

func poll(delta := 0.0) -> void:
    if backend != null: backend.poll(delta)
    var now := _now()
    for id in pending.keys():
        if not pending.has(id): continue
        if now < int(pending[id].deadline_ms): continue
        var request: Dictionary = pending[id].request
        pending.erase(id); backend.cancel_request(id,request.epoch)
        if _current(request) and not request.instance_id.is_empty(): _mark_error(request.instance_id,"timeout")
        _complete(request,"rejected","timeout")

func snapshot() -> Dictionary:
    var key_count: int=0
    for keys in held_keys.values(): key_count+=keys.size()
    var pointer_count: int=0
    for buttons in pointer_contacts.values(): pointer_count+=buttons.size()
    return {"active":active,"epoch":epoch,"epoch_revision":epoch_revision,"capabilities":capabilities.duplicate(true),"catalogue":catalogue(),"instances":instances.duplicate(true),"pending_requests":pending.size(),"rejected_events":rejected_events,"surface_count":surfaces.size(),"primary_contacts":primary_contacts.size(),"pointer_buttons":pointer_count,"held_keys":key_count,"preedit_count":preedits.size()}

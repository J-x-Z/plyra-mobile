# SPDX-License-Identifier: GPL-3.0-only
extends Control
## Trusted front end for an already confirmed ApplicationHost instance.
## No launch/close, backend injection or text editor/surrounding contents here.
## V2 pointer/key/preedit are portable requests, not OS protocol integration.
const Host = preload("res://scripts/platform/application_host.gd")
const Contract = preload("res://scripts/platform/application_contract.gd")
const Router = preload("res://scripts/touch_router.gd")
const Native = preload("res://scripts/ime/native_edit_adapter.gd")
signal operation_completed(result: Dictionary)
static var _owners: Dictionary = {}
## Bounded release bookkeeping survives Control destruction. No text/Host refs.
## Slots are reserved before a physical Down; never evicted before its Up.
static var _key_ledger: Dictionary = {}
var host: RefCounted
var instance_id := ""
var owner_epoch := ""
var owner_backend := ""
var owner_revision := 0
var desired_visible := false
var desired_focused := false
var desired_size := Vector2i.ONE
var _state_initialized := false
var frame: Dictionary = {}
var rendered_rect := Rect2()
var blocked_reason := ""
var pending_id := 0
var pending_operation := ""
var contact: Dictionary = {}
var queued_pointer: Dictionary = {}
var next_contact_id := 1
var _binding_serial := 0
var _queued := false
var _dispatching := false
var _unbinding := false
var _last_host_focus := false
var _cancelled_pending: Dictionary = {}
var _extended_queue: Array[Dictionary] = []
var _held_keys: Dictionary = {}
var _pointer_buttons: Dictionary = {}
var _next_key_id := 1
var _next_pointer_id := 1
var _next_composition_id := 1
var _composition_id := 0
var _pointer_id := 1

func _init() -> void:
    mouse_filter = Control.MOUSE_FILTER_STOP
    focus_mode = Control.FOCUS_NONE # Committed text uses an explicit local adapter.
    clip_contents = true
    resized.connect(_control_resized)
    visibility_changed.connect(_visibility_changed)

func _ready() -> void: _schedule()

func _ui_live() -> bool:
    if not is_inside_tree(): return false
    var ancestor: Node = self
    while ancestor != null:
        if ancestor.is_queued_for_deletion(): return false
        ancestor = ancestor.get_parent()
    return true

func _require_live() -> bool:
    if _ui_live(): return true
    # queue_free marks an ancestor before _exit_tree. Retire this local owner
    # now; backend cancellation callbacks must not restore its frame or input.
    unbind_host(); return false

func _owner_available(key: String, epoch: String) -> bool:
    if not _owners.has(key): return true
    var current: Object = _owners[key].control.get_ref()
    if current != null and current != self and not current._ui_live():
        # Revoke the previous contact before a replacement can own the instance.
        # Its later _exit_tree then has no Host lease to cancel on our behalf.
        current.unbind_host()
    if not _owners.has(key): return true
    current = _owners[key].control.get_ref()
    return current == null or current == self or _owners[key].epoch != epoch

func bind_host(candidate: RefCounted, verified_instance_id: String) -> bool:
    if not _require_live() or _unbinding or not _verified_instance(candidate,verified_instance_id): return false
    var key := _owner_key(candidate,verified_instance_id)
    if not _owner_available(key,candidate.epoch): return false
    if not _require_live() or not _verified_instance(candidate,verified_instance_id): return false
    if host == candidate and instance_id == verified_instance_id and owner_epoch == candidate.epoch: return true
    unbind_host()
    # Revoking the old contact calls trusted backend/user callbacks. They may
    # revoke this target or let another Control claim it before we bind it.
    if not _require_live() or not _verified_instance(candidate,verified_instance_id): return false
    if not _owner_available(key,candidate.epoch): return false
    if not _require_live() or not _verified_instance(candidate,verified_instance_id): return false
    var item: Dictionary = candidate.instances[verified_instance_id]
    host = candidate; instance_id = verified_instance_id; owner_epoch = candidate.epoch
    owner_backend = candidate.capabilities.backend_id; owner_revision = int(candidate.capabilities.revision)
    desired_size = Vector2i(item.size[0],item.size[1]); _last_host_focus = item.focused
    _owners[key] = {"control":weakref(self),"epoch":owner_epoch}
    host.changed.connect(_host_changed)
    host.application_changed.connect(_application_changed)
    host.surface_invalidated.connect(_surface_invalidated)
    host.frame_presented.connect(_frame_presented)
    host.request_completed.connect(_request_completed)
    _binding_serial += 1; blocked_reason = ""; _schedule()
    return true

static func _verified_instance(candidate: RefCounted, id: String) -> bool:
    if not candidate is Host or not Contract.token(id) or not candidate.active or candidate.transitioning or not candidate.capabilities.available or not candidate.instances.has(id): return false
    var item: Dictionary = candidate.instances[id]
    return item.epoch == candidate.epoch and item.state not in ["error","closed","revoked"] and Contract.size_value(item.size)

func unbind_host() -> void:
    if _unbinding: return
    _unbinding = true; _binding_serial += 1
    desired_visible = false; desired_focused = false; _state_initialized = false
    _clear_frame("cancelled")
    if host != null:
        for pair in [[host.changed,_host_changed],[host.application_changed,_application_changed],[host.surface_invalidated,_surface_invalidated],[host.frame_presented,_frame_presented],[host.request_completed,_request_completed]]:
            if pair[0].is_connected(pair[1]): pair[0].disconnect(pair[1])
        var key := _owner_key(host,instance_id)
        if _owners.has(key) and _owners[key].control.get_ref() == self and _owners[key].epoch == owner_epoch: _owners.erase(key)
    host = null; instance_id = ""; owner_epoch = ""; owner_backend = ""; owner_revision = 0
    pending_id = 0; pending_operation = ""; blocked_reason = ""; _unbinding = false

func set_shell_state(shell_visible: bool, shell_focused: bool, target_size: Vector2i) -> bool:
    if not _require_live() or not Contract.size_value([target_size.x,target_size.y]) or not _authority_current(): return false
    var focus := shell_visible and shell_focused
    var changed := desired_visible != shell_visible or desired_focused != focus or desired_size != target_size
    var geometry_changed := desired_size != target_size
    desired_visible = shell_visible; desired_focused = focus; desired_size = target_size; _state_initialized = true
    if changed and blocked_reason not in ["authority_lost","background"]: blocked_reason = ""
    if not shell_visible or geometry_changed: _clear_frame("superseded")
    elif not focus: cancel_contact("superseded")
    _schedule(); return true

func retry_sync() -> bool:
    # Explicit trusted intent, never called automatically after a failed request.
    if not _require_live() or not _state_initialized or not _authority_current() or not host.active: return false
    blocked_reason = ""; _schedule(); return true

func _authority_current() -> bool:
    return _ui_live() and not _unbinding and host != null and host.active and not host.transitioning and host.epoch == owner_epoch and host.capabilities.available and host.capabilities.backend_id == owner_backend and int(host.capabilities.revision) == owner_revision and host.instances.has(instance_id) and host.instances[instance_id].epoch == owner_epoch and host.instances[instance_id].state not in ["error","closed","revoked"]

func _schedule() -> void:
    if not _require_live() or _queued or _unbinding: return
    _queued = true; call_deferred("_pump")

func _pump() -> void:
    _queued = false
    if not _require_live() or _dispatching or _unbinding or host == null: return
    if not _authority_current():
        blocked_reason = "background" if not host.active else "authority_lost"
        _clear_frame("background" if not host.active else "superseded"); return
    if not _state_initialized or not blocked_reason.is_empty() or pending_id != 0: return
    for item in host.pending.values():
        if item.request.instance_id == instance_id: return # Another owner operation/ACK, not a retry loop.
    var item: Dictionary = host.instances[instance_id]
    if not desired_visible:
        _clear_frame("superseded")
        if item.visible: _dispatch("show",false)
        return
    if not item.visible: _dispatch("show",true); return
    if Vector2i(item.size[0],item.size[1]) != desired_size: _dispatch("resize",desired_size); return
    if desired_focused and not item.focused: _dispatch("focus"); return
    _refresh_frame()
    if not queued_pointer.is_empty():
        var value := queued_pointer.duplicate(); queued_pointer.clear()
        if _frame_current() and not contact.is_empty(): _dispatch("touch",value)
        else: cancel_contact("superseded")
        return
    if not _extended_queue.is_empty():
        var queued: Dictionary=_extended_queue.pop_front()
        if not _input_context_current(queued.context): cancel_contact("superseded")
        else: _dispatch(queued.operation,queued.payload)

func _dispatch(operation: String, payload: Variant = null) -> Dictionary:
    if not _require_live() or not _authority_current() or _dispatching: return _refusal(operation,"permission_denied")
    var bound_host: RefCounted = host
    var serial := _binding_serial
    _dispatching = true; pending_operation = operation; pending_id = 0
    var result: Dictionary
    match operation:
        "show": result = bound_host.request_show(instance_id,payload)
        "resize": result = bound_host.request_resize(instance_id,payload)
        "focus": result = bound_host.request_focus(instance_id)
        "touch": result = bound_host.request_primary_touch(instance_id,frame,payload.phase,payload.position,int(contact.id))
        "text": result = bound_host.request_text_commit(instance_id,frame,payload)
        "pointer": result = bound_host.request_pointer(instance_id,frame,payload.phase,payload.position,payload.button,payload.scroll,payload.pointer_id)
        "key": result = bound_host.request_hardware_key(instance_id,frame,payload.phase,payload.key_id,payload.keycode,payload.physical_keycode,payload.unicode,payload.location,payload.modifiers)
        "preedit": result = bound_host.request_preedit(instance_id,frame,payload.phase,payload.composition_id,payload.text,payload.cursor,payload.anchor)
        _: result = _refusal(operation,"invalid")
    _dispatching = false
    # Signals and backend.submit may complete synchronously or rebind this node.
    # Keep an already-admitted transport result accurate, without attaching its
    # pending ID or granting new local authority after a queued/revoked callback.
    if not _require_live(): return result
    if serial != _binding_serial or host != bound_host: return result
    if not _authority_current(): _host_changed(); return result
    if result.status == "pending": pending_id = int(result.request_id)
    else:
        pending_id = 0; pending_operation = ""
        if result.status == "rejected":
            if operation in ["show","resize","focus"] and result.reason != "busy": blocked_reason = result.reason; cancel_contact("superseded"); _refresh_frame()
            elif operation == "touch": contact.clear(); queued_pointer.clear()
            elif operation in Contract.V2_OPERATIONS: cancel_contact("cancelled")
        elif operation == "touch" and payload.phase in ["end","cancel"]: contact.clear()
        _schedule()
    return result

func _request_completed(result: Dictionary) -> void:
    if not _require_live(): return
    if not _cancelled_pending.is_empty() and int(result.request_id) == _cancelled_pending.id and result.epoch == _cancelled_pending.epoch and result.backend_id == _cancelled_pending.backend and result.instance_id == _cancelled_pending.instance:
        _cancelled_pending.clear(); operation_completed.emit(result.duplicate(true)); return
    if host == null or result.epoch != owner_epoch or result.instance_id != instance_id or int(result.request_id) != pending_id: return
    var operation := pending_operation
    pending_id = 0; pending_operation = ""
    if result.status != "confirmed":
        if operation in ["show","resize","focus"]: blocked_reason = result.reason
        contact.clear(); queued_pointer.clear(); _refresh_frame()
        if operation in Contract.V2_OPERATIONS: cancel_contact("cancelled")
    elif operation == "touch" and not contact.is_empty() and contact.get("ending",false) and queued_pointer.is_empty(): contact.clear()
    operation_completed.emit(result.duplicate(true)); _schedule()

func _host_changed() -> void:
    if not _require_live() or _unbinding: return
    if not _authority_current():
        blocked_reason = "background" if host != null and not host.active else "authority_lost"
        _clear_frame("background" if blocked_reason == "background" else "superseded")
    _schedule()

func _application_changed(item: Dictionary) -> void:
    if not _require_live() or _unbinding or item.get("instance_id","") != instance_id: return
    var focused: bool = bool(item.get("focused",false))
    if _last_host_focus and not focused:
        cancel_contact("superseded")
        if pending_operation not in ["show","resize","focus"]: blocked_reason = "focus_lost"
    _last_host_focus = focused
    if item.get("state","") in ["closed","revoked","error"]: _clear_frame("superseded")
    _schedule()

func _surface_invalidated(id: String) -> void:
    if not _require_live(): return
    if id == instance_id: _clear_frame("superseded")

func _frame_presented(value: Dictionary) -> void:
    if not _require_live(): return
    if value.get("instance_id","") == instance_id: _refresh_frame()

func _frame_current() -> bool:
    # Input permission is deliberately stricter than permission to display.
    return _display_current() and desired_focused and blocked_reason.is_empty() and host.can_route_input(instance_id,owner_epoch,int(frame.generation),int(frame.frame_sequence))

func _display_current() -> bool:
    if not _authority_current() or not desired_visible or blocked_reason in ["background","authority_lost"] or not is_visible_in_tree() or frame.is_empty() or rendered_rect.size.x <= 0 or rendered_rect.size.y <= 0: return false
    # Texture2D resources remain mutable after Host acceptance. Recheck dimensions
    # before drawing, even without another frame-presented event/generation.
    if not frame.get("texture") is Texture2D or frame.texture.get_width()!=int(frame.size[0]) or frame.texture.get_height()!=int(frame.size[1]): return false
    var item: Dictionary = host.instances[instance_id]
    return item.visible and item.state == "visible" and int(item.generation) == int(frame.generation) and frame.epoch == owner_epoch and frame.backend_id == owner_backend and int(frame.capability_revision) == owner_revision and Vector2i(frame.size[0],frame.size[1]) == desired_size and host.surface_snapshot(instance_id) == frame

func _refresh_frame() -> void:
    if not _require_live(): return
    if not _authority_current() or not desired_visible or blocked_reason in ["background","authority_lost"] or not is_visible_in_tree(): _clear_frame("superseded"); return
    var current: Dictionary = host.surface_snapshot(instance_id)
    var item: Dictionary = host.instances[instance_id]
    if current.is_empty() or not item.visible or item.state != "visible" or int(current.generation) != int(item.generation) or Vector2i(current.size[0],current.size[1]) != desired_size: _clear_frame("superseded"); return
    var metadata := current.duplicate(true); metadata.erase("texture")
    if not Contract.frame(metadata) or not current.texture is Texture2D or Vector2i(current.texture.get_width(),current.texture.get_height()) != desired_size: _clear_frame("superseded"); return
    frame = current; _letterbox(); queue_redraw()

func _letterbox() -> void:
    if frame.is_empty() or size.x <= 0 or size.y <= 0 or not is_finite(size.x) or not is_finite(size.y): rendered_rect = Rect2(); return
    var dimensions := Vector2(frame.size[0],frame.size[1])
    var factor := minf(size.x/dimensions.x,size.y/dimensions.y)
    var extent := dimensions*factor
    rendered_rect = Rect2((size-extent)*0.5,extent)

func _clear_frame(reason: String) -> void:
    frame.clear(); rendered_rect = Rect2(); cancel_contact(reason); queue_redraw()

func cancel_contact(reason := "cancelled") -> bool:
    var owned := not contact.is_empty() or pending_operation in Contract.INPUT_OPERATIONS or not _extended_queue.is_empty() or _composition_id!=0
    for entry in _held_keys.values():
        if not entry.retired: owned=true
        entry.retired=true
    for identity in _key_ledger:
        var marker: Dictionary=_key_ledger[identity]
        if marker.owner.get_ref()==self: marker.retired=true
    for entry in _pointer_buttons.values():
        if not entry.retired: owned=true
        entry.retired=true
    _extended_queue.clear();_composition_id=0
    contact.clear(); queued_pointer.clear()
    if not owned or host == null: return false
    # Clear before the broker/backend callbacks to make cancellation reentrant.
    if pending_operation in Contract.INPUT_OPERATIONS:
        if pending_id != 0: _cancelled_pending = {"id":pending_id,"epoch":owner_epoch,"backend":owner_backend,"instance":instance_id}
        pending_id = 0; pending_operation = ""
    var released: bool = host.cancel_instance_input(instance_id,owner_epoch,reason)
    _cancelled_pending.clear()
    return released

func commit_text(text: String) -> Dictionary:
    if not _require_live(): return _refusal("text","permission_denied")
    if not Contract.committed_text(text): return _refusal("text","invalid")
    if not _frame_current(): return _refusal("text","permission_denied")
    var extended: bool=int(host.capabilities.version)==Contract.INPUT_VERSION
    if not extended and (pending_id != 0 or _dispatching): return _refusal("text","busy")
    var old_composition:=_composition_id
    var serial:=_binding_serial
    _composition_id=0
    var result: Dictionary=_enqueue_extended("text",text) if extended else _dispatch("text",text)
    if result.status=="rejected" and serial==_binding_serial and _composition_id==0 and _frame_current() and host.preedits.has(instance_id): _composition_id=old_composition
    return result

func _input_context() -> Dictionary:
    return {"serial":_binding_serial,"epoch":owner_epoch,"backend":owner_backend,"revision":owner_revision,"instance":instance_id,"generation":int(frame.get("generation",0))}

func _input_context_current(context: Dictionary) -> bool:
    return _ui_live() and _frame_current() and context==_input_context()

func _extended_ready(operation: String) -> bool:
    return _frame_current() and int(host.capabilities.version)==Contract.INPUT_VERSION and host.capabilities.get(operation,false)

func _enqueue_extended(operation: String,payload: Variant) -> Dictionary:
    if not _require_live() or not _frame_current(): return _refusal(operation,"permission_denied")
    if not _extended_ready(operation): return _refusal(operation,"unsupported")
    if _extended_queue.size()>=Contract.MAX_INPUT_QUEUE:
        cancel_contact("cancelled");return _refusal(operation,"limit")
    var blocked: bool=pending_id!=0 or _dispatching or not _extended_queue.is_empty()
    for item in host.pending.values():
        if item.request.instance_id==instance_id: blocked=true
    if not blocked: return _dispatch(operation,payload)
    var context:=_input_context()
    # Coalesce motion only. Ordered presses/releases/scroll/keys/preedit remain.
    if operation=="pointer" and payload.phase=="move" and not _extended_queue.is_empty():
        var previous: Dictionary=_extended_queue.back()
        if previous.operation=="pointer" and previous.payload.phase=="move" and previous.context==context:
            previous.payload=payload.duplicate(true)
            return {"status":"queued","request_id":0,"operation":operation,"reason":""}
    var frozen: Variant=payload.duplicate(true) if payload is Dictionary else payload
    _extended_queue.append({"operation":operation,"payload":frozen,"context":context})
    _schedule()
    return {"status":"queued","request_id":0,"operation":operation,"reason":""}

static func _key_identity(event: InputEventKey) -> String:
    var code: int=event.physical_keycode if event.physical_keycode!=KEY_NONE else event.keycode
    return "%d:%d:%d:%d" % [event.device,event.window_id,code,event.location]

static func _key_modifiers(event: InputEventKey) -> int:
    return (1 if event.shift_pressed else 0) | (2 if event.ctrl_pressed else 0) | (4 if event.alt_pressed else 0) | (8 if event.meta_pressed else 0)

static func drain_retired_keys(raw: Variant) -> bool:
    # Root calls before foreground/view gates. This never grants input or submits
    # a request. It may revoke an original owner whose ancestry just became dead.
    if OS.get_thread_caller_id()!=OS.get_main_thread_id() or not raw is InputEventKey: return false
    var event: InputEventKey=raw
    if Native.is_keyboard_action(event) or (event.keycode==KEY_NONE and event.physical_keycode==KEY_NONE) or (event.pressed and not event.echo): return false
    var identity:=_key_identity(event)
    if not _key_ledger.has(identity): return false
    var marker: Dictionary=_key_ledger[identity]
    var captured_owner: Object=marker.owner.get_ref()
    if not marker.retired and is_instance_valid(captured_owner) and captured_owner._input_context_current(marker.context): return false
    marker.retired=true
    if is_instance_valid(captured_owner): captured_owner.cancel_contact("superseded")
    if not event.pressed and _key_ledger.has(identity) and _key_ledger[identity]==marker:
        _key_ledger.erase(identity)
        if is_instance_valid(captured_owner) and captured_owner._held_keys.has(identity) and captured_owner._held_keys[identity].key_id==marker.key_id: captured_owner._held_keys.erase(identity)
    return true

func _forget_key(identity: String,key_id: int) -> void:
    if _held_keys.has(identity) and _held_keys[identity].key_id==key_id: _held_keys.erase(identity)
    if _key_ledger.has(identity) and _key_ledger[identity].owner.get_ref()==self and _key_ledger[identity].key_id==key_id: _key_ledger.erase(identity)

func drain_retired_host_key(raw: Variant) -> bool:
    # Before Root's foreground gate: only an already-owned retired Up/Echo.
    # No new press, queue, backend.submit, focus, text or IME capture here.
    return drain_retired_keys(raw)

func handle_host_key(raw: Variant) -> Dictionary:
    # Only focused/foreground Root routes new Down here; the static release lane
    # works before those gates and after this Control was actually destroyed.
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return {"handled":false,"status":"rejected","reason":"wrong_thread","request_id":0}
    if not raw is InputEventKey: return {"handled":false,"status":"rejected","reason":"not_key","request_id":0}
    var event: InputEventKey=raw
    if Native.is_keyboard_action(event) or (event.keycode==KEY_NONE and event.physical_keycode==KEY_NONE): return {"handled":false,"status":"rejected","reason":"native_passthrough","request_id":0}
    if drain_retired_host_key(event): return {"handled":true,"status":"drained","reason":"retired_press","request_id":0}
    var identity:=_key_identity(event)
    var phase:="down"
    var key_id: int=0
    if _held_keys.has(identity):
        var entry: Dictionary=_held_keys[identity]
        if entry.retired or not _input_context_current(entry.context):
            if not entry.retired: cancel_contact("superseded")
            entry.retired=true
            if not event.pressed: _forget_key(identity,int(entry.key_id))
            return {"handled":true,"status":"drained","reason":"retired_press","request_id":0}
        key_id=int(entry.key_id)
        if not event.pressed: phase="up";_forget_key(identity,key_id)
        elif event.echo: phase="repeat"
        else: return {"handled":true,"status":"drained","reason":"duplicate_down","request_id":0}
    else:
        if event.device!=InputEvent.DEVICE_ID_KEYBOARD or not event.pressed or event.echo: return {"handled":false,"status":"rejected","reason":"unowned_key","request_id":0}
        if not _require_live() or not _frame_current(): return {"handled":false,"status":"rejected","reason":"permission_denied","request_id":0}
        if not _extended_ready("key"): return {"handled":false,"status":"rejected","reason":"unsupported","request_id":0}
        if _key_ledger.has(identity) or _key_ledger.size()>=Contract.MAX_HELD_KEYS or _next_key_id>Contract.MAX_COUNTER: return {"handled":true,"status":"rejected","reason":"limit","request_id":0}
        key_id=_next_key_id;_next_key_id+=1
        var context:=_input_context()
        _held_keys[identity]={"key_id":key_id,"context":context,"retired":false}
        _key_ledger[identity]={"owner":weakref(self),"key_id":key_id,"context":context.duplicate(true),"retired":false}
    var result:=_enqueue_extended("key",{"phase":phase,"key_id":key_id,"keycode":int(event.keycode),"physical_keycode":int(event.physical_keycode),"unicode":event.unicode,"location":int(event.location),"modifiers":_key_modifiers(event)})
    result.handled=true
    if result.status=="rejected": cancel_contact("cancelled")
    return result

func soft_control(code:int) -> bool:
    # One local soft-key transaction, independent of the hardware Up ledger.
    if code not in [KEY_BACKSPACE,KEY_DELETE,KEY_ENTER,KEY_LEFT,KEY_RIGHT] or not _extended_ready("key"):return false
    if _next_key_id>Contract.MAX_COUNTER or _extended_queue.size()>Contract.MAX_INPUT_QUEUE-2:return false
    var key_id:=_next_key_id
    _next_key_id+=1
    var context:=_input_context()
    for phase in ["down","up"]:
        if not _input_context_current(context):return false
        var result:=_enqueue_extended("key",{"phase":phase,"key_id":key_id,"keycode":code,"physical_keycode":code,"unicode":0,"location":0,"modifiers":0})
        if result.status=="rejected":
            cancel_contact("cancelled")
            return false
    return true


func update_host_preedit(text: String,cursor: int,anchor: int) -> Dictionary:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return {"status":"rejected","request_id":0,"operation":"preedit","reason":"invalid"}
    if not _require_live() or not _frame_current(): return _refusal("preedit","permission_denied")
    if not _extended_ready("preedit"): return _refusal("preedit","unsupported")
    if text.is_empty(): return clear_host_preedit()
    if _composition_id==0 and _next_composition_id>Contract.MAX_COUNTER: return _refusal("preedit","limit")
    var data: Dictionary={"frame":frame.duplicate(true),"phase":"update","composition_id":_composition_id if _composition_id!=0 else _next_composition_id,"text":text,"cursor":cursor,"anchor":anchor}
    data.frame.erase("texture")
    if not Contract.input_payload("preedit",data): return _refusal("preedit","invalid")
    if _composition_id==0:
        if _next_composition_id>Contract.MAX_COUNTER: return _refusal("preedit","limit")
        _composition_id=_next_composition_id;_next_composition_id+=1
    return _enqueue_extended("preedit",{"phase":"update","composition_id":_composition_id,"text":text,"cursor":cursor,"anchor":anchor})

func clear_host_preedit() -> Dictionary:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return {"status":"rejected","request_id":0,"operation":"preedit","reason":"invalid"}
    if _composition_id==0: return _refusal("preedit","not_found")
    var previous:=_composition_id
    var result:=_enqueue_extended("preedit",{"phase":"clear","composition_id":previous,"text":"","cursor":0,"anchor":0})
    if result.status in ["confirmed","pending","queued"] and _composition_id==previous: _composition_id=0
    return result

func _extended_mouse(event: InputEvent,at: Vector2) -> void:
    var mouse_event: InputEventMouse=event as InputEventMouse
    if mouse_event==null: return
    var normalized_position: Vector2=(at-rendered_rect.position)/rendered_rect.size
    var phase:="move"
    var button: int=0
    var scroll:=Vector2.ZERO
    var pointer_id:=_pointer_id
    for held_button in _pointer_buttons.values():
        if held_button.device!=mouse_event.device or held_button.window_id!=mouse_event.window_id: return
    if event is InputEventMouseButton:
        button=int(event.button_index)
        if button in [4,5,6,7]:
            if not event.pressed: accept_event();return
            var factor: float=event.factor
            if not is_finite(factor) or factor<=0 or factor>32: return
            scroll=Vector2(-factor if button==6 else factor if button==7 else 0,-factor if button==4 else factor if button==5 else 0)
            button=0;phase="scroll"
        elif button in [1,2,3]:
            if _pointer_buttons.has(button):
                var pressed_button: Dictionary=_pointer_buttons[button]
                if pressed_button.retired or not _input_context_current(pressed_button.context):
                    if not pressed_button.retired: cancel_contact("superseded")
                    pressed_button.retired=true
                    if not event.pressed and _pointer_buttons.has(button) and _pointer_buttons[button].pointer_id==pressed_button.pointer_id and _pointer_buttons[button].context==pressed_button.context: _pointer_buttons.erase(button)
                    accept_event();return
                if event.pressed: accept_event();return
                pointer_id=int(pressed_button.pointer_id);phase="up";_pointer_buttons.erase(button)
            else:
                if not event.pressed: return
                for entry in _pointer_buttons.values():
                    if entry.retired: accept_event();return
                if _pointer_buttons.is_empty():
                    if _next_pointer_id>Contract.MAX_COUNTER: return
                    _pointer_id=_next_pointer_id;_next_pointer_id+=1
                pointer_id=_pointer_id;phase="down"
                _pointer_buttons[button]={"pointer_id":pointer_id,"context":_input_context(),"retired":false,"device":mouse_event.device,"window_id":mouse_event.window_id}
        else: return
    else:
        for entry in _pointer_buttons.values():
            if entry.retired: accept_event();return
    var result:=_enqueue_extended("pointer",{"phase":phase,"pointer_id":pointer_id,"button":button,"position":normalized_position,"scroll":scroll})
    if result.status=="rejected": cancel_contact("cancelled")
    accept_event()

func _gui_input(event: InputEvent) -> void:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return
    if event is InputEventMouseButton and event.device>=0 and _pointer_buttons.has(int(event.button_index)):
        var retired: Dictionary=_pointer_buttons[int(event.button_index)]
        if retired.device!=event.device or retired.window_id!=event.window_id: return
        if retired.retired or not _input_context_current(retired.context):
            if not retired.retired: cancel_contact("superseded")
            retired.retired=true
            if not event.pressed and _pointer_buttons.has(int(event.button_index)) and _pointer_buttons[int(event.button_index)].pointer_id==retired.pointer_id and _pointer_buttons[int(event.button_index)].context==retired.context: _pointer_buttons.erase(int(event.button_index))
            if _ui_live(): accept_event()
            return
    if not _require_live(): return
    if not (event is InputEventMouseButton or event is InputEventMouseMotion): return
    # Raw screen touches and Godot emulated mouse (-1) cannot duplicate the
    # shell's explicitly tagged primary compatibility sequence.
    if event.device < 0 and event.device != Router.GUI_TOUCH_DEVICE: return
    if event.device>=0 and host!=null and host.capabilities.get("pointer",false):
        if not _frame_current(): cancel_contact("superseded");return
        var pointer_at: Vector2=event.position
        if not pointer_at.is_finite() or not _painted_rect().has_point(pointer_at): cancel_contact("cancelled");return
        _extended_mouse(event,pointer_at);return
    var source := "primary_touch" if event.device == Router.GUI_TOUCH_DEVICE else "mouse"
    if not _frame_current():
        if not _display_current(): _clear_frame("superseded")
        else: cancel_contact("superseded")
        return
    var at: Vector2 = event.position
    if not is_finite(at.x) or not is_finite(at.y) or not _painted_rect().has_point(at):
        if not contact.is_empty() and contact.device == event.device: cancel_contact("cancelled")
        return
    var normalized := (at-rendered_rect.position)/rendered_rect.size
    if event is InputEventMouseButton:
        if event.button_index != MOUSE_BUTTON_LEFT: return
        if event.pressed:
            if not contact.is_empty() or pending_id != 0 or _dispatching or next_contact_id > Contract.MAX_COUNTER: return
            contact = {"id":next_contact_id,"source":source,"device":event.device,"ending":false}
            next_contact_id += 1
            _dispatch("touch",{"phase":"begin","position":normalized})
        elif not contact.is_empty() and contact.device == event.device:
            contact.ending = true; _pointer("end",normalized)
        else: return
    elif not contact.is_empty() and contact.device == event.device and not contact.ending:
        if not event.button_mask & MOUSE_BUTTON_MASK_LEFT: cancel_contact("cancelled"); return
        _pointer("update",normalized)
    else: return
    accept_event()

func _pointer(phase: String, position_value: Vector2) -> void:
    var value := {"phase":phase,"position":position_value}
    if pending_id != 0: queued_pointer = value # One latest update/end, never an unbounded queue.
    else: _dispatch("touch",value)

func has_press_in_flight() -> bool:
    if not contact.is_empty():return true
    for held in _pointer_buttons.values():
        if not held.retired:return true
    return false


func _control_resized() -> void:
    cancel_contact("superseded"); _letterbox(); queue_redraw()

func _visibility_changed() -> void:
    if is_inside_tree() and not is_visible_in_tree(): _clear_frame("superseded")

func _process(_delta: float) -> void:
    # Host polling belongs to the shell; this component never polls/reconnects it.
    if not _require_live(): return
    if not frame.is_empty() and not _display_current(): _clear_frame("superseded")

# An IME inset can crop the bottom of a full-sized Wayland output. Keep
# the normalized pointer origin and scale of the actual accepted frame.
func _painted_rect() -> Rect2:
    if frame.is_empty():return Rect2()
    var height:int=frame.size[1]
    var used:Variant=frame.texture.get_meta(&"plyra_content_height",height)
    if not used is int or used<=0 or used>=height:return rendered_rect
    var painted:=rendered_rect
    painted.size.y*=float(used)/height
    return painted

func _draw() -> void:
    if not _require_live(): return
    if _display_current():
        var paint:=_painted_rect()
        if paint.size.y<rendered_rect.size.y:
            var source:=Vector2(frame.size[0],roundf(frame.size[1]*paint.size.y/rendered_rect.size.y))
            draw_rect(Rect2(Vector2.ZERO,Vector2(size.x,paint.end.y)),Color(.015,.025,.03,1))
            draw_texture_rect_region(frame.texture,paint,Rect2(Vector2.ZERO,source))
        else:
            draw_rect(Rect2(Vector2.ZERO,size),Color(.015,.025,.03,1))
            draw_texture_rect(frame.texture,rendered_rect,false)

func _notification(what: int) -> void:
    if what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_FOCUS_OUT] and host != null:
        blocked_reason = "background"; _clear_frame("background")
    # Resume is deliberately inert. Trusted shell state must be set explicitly.

func _exit_tree() -> void: unbind_host()
func _refusal(operation: String, reason: String) -> Dictionary:
    return {"status":"rejected","operation":operation,"reason":reason,"request_id":0}
static func _owner_key(candidate: RefCounted, id: String) -> String: return str(candidate.get_instance_id())+":"+id
func debug_snapshot() -> Dictionary:
    return {"bound":host != null,"instance_id":instance_id,"epoch":owner_epoch,"authority_current":_authority_current(),"state_initialized":_state_initialized,"desired_visible":desired_visible,"desired_focused":desired_focused,"desired_size":[desired_size.x,desired_size.y],"display_current":_display_current(),"input_current":_frame_current(),"frame_current":_frame_current(),"frame_sequence":frame.get("frame_sequence",0),"rendered_rect":[rendered_rect.position.x,rendered_rect.position.y,rendered_rect.size.x,rendered_rect.size.y],"pending_id":pending_id,"pending_operation":pending_operation,"contact_count":0 if contact.is_empty() else 1,"queued_pointer_count":0 if queued_pointer.is_empty() else 1,"blocked_reason":blocked_reason,"extended_queued":_extended_queue.size(),"held_key_markers":_held_keys.size(),"pointer_markers":_pointer_buttons.size(),"composition_id":_composition_id}

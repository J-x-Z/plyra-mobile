# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
const Backend = preload("res://scripts/ime/input_method_backend.gd")
const NativeEdit = preload("res://scripts/ime/native_edit_adapter.gd")
const KeyboardTarget = preload("res://scripts/ime/native_keyboard_target.gd")
const MAX_FRAGMENT := 256
const MAX_CANDIDATES := 32
signal composition_changed
var _backend: RefCounted
var _field: WeakRef
var _field_epoch := -1
var _generation := 0
var _request_id := 0
var _pending := -1
var _last_seq := 0
var _revision := 0
var _anchor: Array = []
var _preedit := ""
var _candidates: Array[String] = []
var _sensitive := false
var _foreground := true
var _committing := false
var _enter_latch := false
var _text_callable: Callable
var _focus_callable: Callable
var _gui_callable: Callable
var _caret_callable: Callable
var _keyboard_ticket: RefCounted
var _keyboard_stamp: Array = []
var _keyboard_epoch := -1
var _keyboard_generation := -1
var _keyboard_sensitive := false
var _keyboard_deferred := false
var _keyboard_settling := false
var _key_action_active := false

func install_provider(provider: RefCounted, trusted_local: bool = false) -> bool:
    if provider != null:
        if not trusted_local or not provider is Backend: return false
        var validating_generation := _generation
        var caps: Dictionary = provider.capabilities()
        # A trusted getter can reenter revoke/install/background. Its later
        # declaration must not override the authority established inside it.
        if validating_generation != _generation: return false
        if caps.size() != 3: return false
        var local: Variant = caps.get("local")
        var network: Variant = caps.get("network")
        var context: Variant = caps.get("context")
        if not local is bool or not network is bool or not context is String: return false
        if not local or network or context != "composition_only": return false
    # Provider identity participates in authority even with the same editor.
    # Rotate before cancel: a reentrant install/revoke must win over this one.
    _generation += 1
    var installing_generation := _generation
    cancel_composition()
    if installing_generation != _generation: return false
    if _backend != null and _backend.result_ready.is_connected(_receive): _backend.result_ready.disconnect(_receive)
    _backend = provider
    if _backend != null: _backend.result_ready.connect(_receive)
    return true

func begin(field: Control, field_epoch: int, sensitive: bool = false) -> bool:
    var effective_sensitive: bool = sensitive or (is_instance_valid(field) and field is LineEdit and field.secret)
    if _editor() == field and _field_epoch == field_epoch and _sensitive == effective_sensitive and _authorized(): return true
    var previous_generation := _generation
    revoke("focus_changed")
    if _generation != previous_generation+1: return false
    if not _foreground or not is_instance_valid(field) or not (field is LineEdit or field is TextEdit) or field_epoch < 0: return false
    if not NativeEdit.has_live_ancestry(field) or not field.is_inside_tree() or not field.is_visible_in_tree() or field.get_viewport().gui_get_focus_owner() != field: return false
    _generation += 1
    _field = weakref(field); _field_epoch = field_epoch
    _sensitive = effective_sensitive
    _text_callable = _edited.unbind(1) if field is LineEdit else _edited
    _focus_callable = _focus_left
    _gui_callable = _native_gui_input
    _caret_callable = _native_caret_changed
    field.text_changed.connect(_text_callable)
    field.focus_exited.connect(_focus_callable)
    field.gui_input.connect(_gui_callable)
    if field is TextEdit: field.caret_changed.connect(_caret_callable)
    return true

func revoke(_reason: String = "revoked") -> void:
    cancel_keyboard_target()
    var old := _pending
    _generation += 1; _pending = -1; _last_seq = 0
    _preedit = ""; _candidates.clear(); _anchor.clear()
    var field := _editor()
    if field != null:
        if field.text_changed.is_connected(_text_callable): field.text_changed.disconnect(_text_callable)
        if field.focus_exited.is_connected(_focus_callable): field.focus_exited.disconnect(_focus_callable)
        if field.gui_input.is_connected(_gui_callable): field.gui_input.disconnect(_gui_callable)
        if field is TextEdit and field.caret_changed.is_connected(_caret_callable): field.caret_changed.disconnect(_caret_callable)
    _field = null; _field_epoch = -1; _sensitive = false
    # Authority is removed before a provider's cancel can synchronously reply.
    if old >= 0 and _backend != null: _backend.cancel(old)
    composition_changed.emit()

func set_foreground(value: bool) -> void:
    _foreground = value
    if not value: revoke("background")

func request_fragment(fragment: String) -> Dictionary:
    if _key_action_active: return {"accepted":false,"reason":"native_action_active"}
    if _backend == null: return {"accepted":false,"reason":"native_passthrough"}
    if not _authorized(): return {"accepted":false,"reason":"unauthorized_field"}
    if _is_sensitive():
        cancel_composition()
        return {"accepted":false,"reason":"sensitive_field"}
    var field := _editor()
    if not field.editable or field.has_ime_text() or (field is TextEdit and field.get_caret_count() != 1):
        cancel_composition()
        return {"accepted":false,"reason":"native_editor_busy"}
    if not _valid_fragment(fragment): return {"accepted":false,"reason":"invalid_fragment"}
    if fragment.is_empty():
        cancel_composition()
        return {"accepted":false,"reason":"composition_cleared"}
    var generation := _generation
    var stamp := _stamp()
    cancel_composition()
    if not _authorized() or _is_sensitive() or generation != _generation or stamp != _stamp() or _pending >= 0: return {"accepted":false,"reason":"revoked"}
    _request_id += 1; _pending = _request_id; _last_seq = 0
    _anchor = _stamp(); _preedit = fragment
    var ticket := _ticket()
    var packet := {"epoch":_field_epoch,"request":_pending,"composition":fragment}
    # Install the ticket before calling an in-process provider: synchronous
    # result, focus loss and background callbacks are all legal here.
    _backend.request(packet)
    return {"accepted":_authorized() and _pending == ticket.request,"request":ticket.request,"epoch":ticket.epoch}

func cancel_composition() -> void:
    cancel_keyboard_target()
    var old := _pending
    _pending = -1; _last_seq = 0; _preedit = ""; _candidates.clear(); _anchor.clear()
    if old >= 0 and _backend != null: _backend.cancel(old)
    composition_changed.emit()

func view() -> Dictionary:
    refresh()
    if not _authorized() or _is_sensitive(): return {"surface":"application_composition","preedit":"","candidates":[],"ticket":{}}
    return {"surface":"application_composition","preedit":_preedit,"candidates":_candidates.duplicate(),"ticket":_ticket()}
func debug_snapshot() -> Dictionary:
    refresh()
    return {"mode":"native_passthrough" if _backend == null else "trusted_local","foreground":_foreground,"authorized":_authorized(),"sensitive":_is_sensitive(),"epoch":_field_epoch,"request":_pending,"seq":_last_seq,"candidate_count":_candidates.size(),"has_preedit":not _preedit.is_empty(),"committing":_committing}
func can_submit() -> bool:
    refresh()
    return not _committing and (_backend == null or (_pending < 0 and _preedit.is_empty() and _candidates.is_empty()))

func choose(index: int, ticket: Dictionary) -> Dictionary:
    refresh()
    if not _ticket_matches(ticket) or not _authorized() or _is_sensitive(): return {"committed":false,"reason":"stale_ticket"}
    var field := _editor()
    if not field.editable: return {"committed":false,"reason":"read_only"}
    if field.has_ime_text(): return {"committed":false,"reason":"native_composition"}
    if field is TextEdit and field.get_caret_count() != 1: return {"committed":false,"reason":"multiple_carets"}
    if _stamp() != _anchor: cancel_composition(); return {"committed":false,"reason":"editor_changed"}
    if index < 0 or index >= _candidates.size(): return {"committed":false,"reason":"candidate_index"}
    var candidate := _candidates[index]
    var insertion_error := NativeEdit.insertion_error(field,candidate)
    if not insertion_error.is_empty(): return {"committed":false,"reason":insertion_error}
    var generation := _generation
    var epoch := _field_epoch
    var anchor := _anchor.duplicate()
    cancel_composition()
    if generation != _generation or epoch != _field_epoch or not _authorized() or _is_sensitive() or _stamp() != anchor or _pending >= 0:
        return {"committed":false,"reason":"revoked_during_cancel"}
    _committing = true
    var committed: Dictionary = NativeEdit.commit(field,candidate)
    _committing = false
    composition_changed.emit()
    return committed

func keyboard_available() -> bool:
    # Availability metadata only: do not capture authority or read user text.
    refresh()
    return _authorized() and NativeEdit.availability(_editor()).is_empty()

func capture_keyboard_target() -> RefCounted:
    refresh()
    if _key_action_active or _committing: return null
    cancel_keyboard_target()
    if not _authorized() or not NativeEdit.availability(_editor(),true).is_empty(): return null
    _keyboard_ticket = KeyboardTarget.new()
    _keyboard_epoch = _field_epoch; _keyboard_generation = _generation
    _keyboard_sensitive = _is_sensitive(); _keyboard_stamp = _stamp()
    # A native signal already queued before capture may describe this exact
    # captured state. Seal after it; later GUI input revokes synchronously.
    _keyboard_settling = true
    _settle_keyboard_target.call_deferred(_keyboard_ticket)
    return _keyboard_ticket

func keyboard_target_valid(ticket: Variant) -> bool:
    refresh()
    var valid: bool = ticket is RefCounted and ticket == _keyboard_ticket and _keyboard_ticket != null and not _key_action_active and _authorized() and _keyboard_epoch == _field_epoch and _keyboard_generation == _generation and _keyboard_sensitive == _is_sensitive() and _keyboard_stamp == _stamp() and NativeEdit.availability(_editor(),true).is_empty()
    if not valid and ticket is RefCounted and ticket == _keyboard_ticket and not _key_action_active: cancel_keyboard_target()
    return valid

func cancel_keyboard_target() -> void:
    _keyboard_ticket = null; _keyboard_stamp.clear()
    _keyboard_epoch = -1; _keyboard_generation = -1; _keyboard_deferred = false; _keyboard_settling = false

func invalidate_native_revision() -> void:
    # Programmatic setters that do not emit native text_changed must notify
    # this boundary explicitly. No text is read to manufacture a revision.
    _revision += 1
    cancel_keyboard_target()
    if not can_submit(): cancel_composition()

func apply_keyboard_action(ticket: Variant, action: Variant, payload: Variant = "") -> Dictionary:
    if not keyboard_target_valid(ticket): return {"accepted":false,"committed":false,"reason":"stale_keyboard_target","next_ticket":null}
    if _keyboard_deferred: return {"accepted":false,"committed":false,"reason":"native_change_pending","next_ticket":ticket}
    if not action is String or action not in ["insert","delete_backward","delete_forward","move_left","move_right","confirm","cancel"] or not payload is String or (action != "insert" and not payload.is_empty()):
        cancel_keyboard_target()
        return {"accepted":false,"committed":false,"reason":"invalid_keyboard_action","next_ticket":null}
    var field := _editor()
    var reason := NativeEdit.availability(field,action == "cancel")
    if action == "insert" and reason.is_empty(): reason = NativeEdit.insertion_error(field,payload)
    if not reason.is_empty():
        cancel_keyboard_target()
        return {"accepted":false,"committed":false,"reason":reason,"next_ticket":null}
    if action in ["insert","delete_backward","delete_forward","move_left","move_right"] and not can_submit():
        cancel_keyboard_target()
        return {"accepted":false,"committed":false,"reason":"application_composition_active","next_ticket":null}
    var epoch := _field_epoch; var generation := _generation; var stamp := _stamp(); var sensitive := _is_sensitive()
    cancel_keyboard_target()
    var outcome := {"accepted":true,"committed":false,"reason":"native_control"}
    _key_action_active = true
    if action == "cancel":
        cancel_composition()
        if epoch != _field_epoch or generation != _generation or not _authorized() or _stamp() != stamp or sensitive != _is_sensitive():
            outcome = {"accepted":false,"committed":false,"reason":"revoked_during_cancel"}
        else:
            if field.has_ime_text(): field.cancel_ime()
            outcome.reason = "input_composition_canceled"
    elif action == "confirm" and not can_submit():
        if not _candidates.is_empty():
            var chosen := choose(0,_ticket())
            outcome = {"accepted":chosen.committed,"committed":chosen.committed,"reason":"application_composition_confirm" if chosen.committed else chosen.reason}
        else:
            outcome.reason = "application_composition_pending"
    elif action == "insert":
        _committing = true
        var inserted: Dictionary = NativeEdit.commit(field,payload)
        _committing = false
        outcome = {"accepted":inserted.committed,"committed":inserted.committed,"reason":inserted.reason}
    else:
        var key: int = {"confirm":KEY_ENTER,"delete_backward":KEY_BACKSPACE,"delete_forward":KEY_DELETE,"move_left":KEY_LEFT,"move_right":KEY_RIGHT}[action]
        var guard := func(): return _authorized() and _field_epoch == epoch and _generation == generation and _stamp() == stamp and sensitive == _is_sensitive() and can_submit() and NativeEdit.availability(field).is_empty()
        var dispatched: Dictionary = NativeEdit.native_key(field,key,guard)
        outcome = {"accepted":dispatched.accepted,"committed":false,"reason":dispatched.reason}
    _key_action_active = false
    outcome["next_ticket"] = null
    if outcome.accepted and epoch == _field_epoch and generation == _generation and _authorized() and sensitive == _is_sensitive():
        outcome.next_ticket = capture_keyboard_target()
        if outcome.next_ticket != null and action != "cancel":
            # Native text_changed is deferred for TextEdit and LineEdit insert.
            # Renew only this own edit's unchanged post-action caret/version;
            # a different edit/selection/focus always breaks the held chain.
            _keyboard_deferred = _revision == int(stamp[0]) and (outcome.committed or field is TextEdit)
            _keyboard_settling = true
    return outcome

func _settle_keyboard_target(ticket: RefCounted) -> void:
    if ticket == _keyboard_ticket:
        if _keyboard_stamp != _stamp(): cancel_keyboard_target()
        else: _keyboard_deferred = false; _keyboard_settling = false

func handle_key(event: InputEventKey) -> Dictionary:
    refresh()
    if _key_action_active and NativeEdit.is_keyboard_action(event): return {"handled":false}
    var enter := event.keycode in [KEY_ENTER,KEY_KP_ENTER] or event.physical_keycode in [KEY_ENTER,KEY_KP_ENTER]
    if enter and _enter_latch:
        if not event.pressed: _enter_latch = false
        return {"handled":true,"reason":"confirmation_sequence"}
    if _backend == null or not _authorized() or not event.pressed: return {"handled":false}
    if enter and not can_submit():
        _enter_latch = true
        if not _candidates.is_empty(): choose(0,_ticket())
        return {"handled":true,"reason":"application_composition_confirm"}
    if (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE) and not can_submit():
        cancel_composition()
        return {"handled":true,"reason":"application_composition_canceled"}
    return {"handled":false}

func _receive(result: Dictionary) -> void:
    refresh()
    if not _authorized() or _is_sensitive() or _pending < 0 or _stamp() != _anchor: return
    for name in ["epoch","request","seq"]:
        if not result.get(name) is int: return
    if result.epoch != _field_epoch or result.request != _pending or result.seq <= _last_seq: return
    var preedit: Variant = result.get("preedit","")
    var candidates: Variant = result.get("candidates",[])
    if not preedit is String or not _valid_fragment(preedit) or not candidates is Array or candidates.size() > MAX_CANDIDATES: return
    var checked: Array[String] = []
    for candidate in candidates:
        if not candidate is String or candidate.is_empty() or not _valid_fragment(candidate): return
        checked.append(candidate)
    _last_seq = result.seq; _preedit = preedit; _candidates = checked
    if preedit.is_empty() and checked.is_empty():
        _pending = -1; _last_seq = 0; _anchor.clear()
    composition_changed.emit()

func refresh() -> void:
    if _field_epoch >= 0 and not _authorized(): revoke("field_unavailable")
    elif _is_sensitive() and (_pending >= 0 or not _preedit.is_empty() or not _candidates.is_empty()): cancel_composition()

func _editor() -> Control:
    if _field == null: return null
    var field: Variant = _field.get_ref()
    return field if is_instance_valid(field) else null
func _authorized() -> bool:
    var field := _editor()
    return _foreground and NativeEdit.has_live_ancestry(field) and field.is_inside_tree() and field.is_visible_in_tree() and field.get_viewport().gui_get_focus_owner() == field
func _is_sensitive() -> bool:
    var field := _editor()
    return _sensitive or (field is LineEdit and field.secret)
func _stamp() -> Array:
    var field := _editor()
    if field == null: return []
    if field is LineEdit:
        return [_revision,field.caret_column,field.has_selection(),field.get_selection_from_column() if field.has_selection() else -1,field.get_selection_to_column() if field.has_selection() else -1]
    return [_revision,field.get_caret_count(),field.get_caret_line(),field.get_caret_column(),field.has_selection(),field.get_selection_from_line() if field.has_selection() else -1,field.get_selection_from_column() if field.has_selection() else -1,field.get_selection_to_line() if field.has_selection() else -1,field.get_selection_to_column() if field.has_selection() else -1,field.get_version()]
func _ticket() -> Dictionary:
    return {"epoch":_field_epoch,"request":_pending,"seq":_last_seq,"generation":_generation}
func _ticket_matches(ticket: Dictionary) -> bool:
    return _pending >= 0 and ticket == _ticket()
func _valid_fragment(fragment: String) -> bool:
    if fragment.length() > MAX_FRAGMENT or fragment.to_utf8_buffer().size() > MAX_FRAGMENT*4: return false
    for column in range(fragment.length()):
        var character := fragment.unicode_at(column)
        if character == 0 or character == 27 or (character >= 0xd800 and character <= 0xdfff): return false
    return true
func _edited() -> void:
    _revision += 1
    if (_keyboard_deferred or _keyboard_settling) and _keyboard_ticket != null and _keyboard_stamp.slice(1) == _stamp().slice(1):
        _keyboard_stamp = _stamp(); _keyboard_deferred = false
    else: cancel_keyboard_target()
    if _backend != null and not _committing and not can_submit(): cancel_composition()
func _focus_left() -> void:
    revoke("native_focus_lost")
func _native_gui_input(event: InputEvent) -> void:
    if not _key_action_active and not NativeEdit.is_keyboard_action(event): cancel_keyboard_target()
func _native_caret_changed() -> void:
    if not _key_action_active and not _committing and not (_keyboard_settling and _keyboard_stamp == _stamp()): cancel_keyboard_target()

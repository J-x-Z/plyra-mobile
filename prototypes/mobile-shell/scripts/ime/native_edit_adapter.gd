# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
const KEYBOARD_TAG := &"plyra_native_keyboard_action"
const KEYBOARD_GUARD := &"plyra_native_keyboard_guard"
const MAX_INSERT_SCALARS := 256
const MAX_INSERT_BYTES := 1024

static func is_keyboard_action(event: InputEvent) -> bool:
    return event is InputEventKey and event.get_meta(KEYBOARD_TAG,false) is bool and event.get_meta(KEYBOARD_TAG,false)

static func keyboard_action_allowed(event: InputEvent) -> bool:
    if not is_keyboard_action(event) or not event.has_meta(KEYBOARD_GUARD): return false
    var guard: Variant = event.get_meta(KEYBOARD_GUARD)
    return guard is Callable and guard.is_valid() and bool(guard.call())

static func has_live_ancestry(field: Control) -> bool:
    if not is_instance_valid(field) or not (field is LineEdit or field is TextEdit): return false
    # queue_free on a parent does not mark its children until deferred deletion.
    # Reject that synchronous gap before reading or editing the native field.
    var ancestor: Node = field
    while ancestor != null:
        if ancestor.is_queued_for_deletion(): return false
        ancestor = ancestor.get_parent()
    return true

static func availability(field: Control, allow_native_ime := false) -> String:
    if not has_live_ancestry(field): return "editor_unavailable"
    if not field.is_inside_tree() or not field.is_visible_in_tree() or field.get_viewport().gui_get_focus_owner() != field: return "native_focus_lost"
    if not field.editable: return "read_only"
    if field is TextEdit and field.get_caret_count() != 1: return "multiple_carets"
    if not allow_native_ime and field.has_ime_text(): return "native_composition"
    return ""

static func insertion_error(field: Control, value: Variant) -> String:
    var unavailable := availability(field)
    if not unavailable.is_empty(): return unavailable
    if not value is String or value.is_empty() or value.length() > MAX_INSERT_SCALARS or value.to_utf8_buffer().size() > MAX_INSERT_BYTES: return "invalid_insert"
    for column in range(value.length()):
        var scalar: int = value.unicode_at(column)
        if (scalar < 32 and scalar not in [9,10]) or scalar == 127 or (scalar >= 0xd800 and scalar <= 0xdfff): return "invalid_insert"
    if field is LineEdit:
        if value.contains("\n") or value.contains("\r") or value.contains("\t"): return "single_line_candidate"
        var selected: int = field.get_selection_to_column()-field.get_selection_from_column() if field.has_selection() else 0
        # Observe a length only. Never retain or forward surrounding text.
        if field.max_length > 0 and field.text.length()-selected+value.length() > field.max_length: return "max_length"
    return ""

static func commit(field: Control, value: Variant) -> Dictionary:
    var reason := insertion_error(field,value)
    if not reason.is_empty(): return {"committed":false,"reason":reason}
    if field is LineEdit:
        if field.has_selection():
            var start: int = field.get_selection_from_column()
            field.delete_text(start,field.get_selection_to_column())
            field.caret_column = start; field.deselect()
        field.insert_text_at_caret(value)
        # Godot 4.7.2 public insertion alone does not schedule the native
        # changed/undo group. This empty native range schedules it once.
        field.delete_text(field.caret_column,field.caret_column)
    else:
        field.insert_text_at_caret(value,0)
    return {"committed":true,"reason":"native_control"}

static func native_key(field: Control, key: int, guard: Callable) -> Dictionary:
    var reason := availability(field)
    if not reason.is_empty(): return {"accepted":false,"reason":reason}
    if key not in [KEY_BACKSPACE,KEY_DELETE,KEY_ENTER,KEY_LEFT,KEY_RIGHT] or not guard.is_valid() or not guard.call(): return {"accepted":false,"reason":"invalid_native_key"}
    var viewport := field.get_viewport()
    var stopped := [false]
    # push_input exercises the real native key editor. A focus change in an
    # _input/gui_input callback must never send this key to a new editor.
    var focus_guard := func(_next: Control):
        if not guard.call():
            stopped[0] = true; viewport.set_input_as_handled()
    var blur_guard := func():
        stopped[0] = true; viewport.set_input_as_handled()
    var gui_guard := func(event: InputEvent):
        if is_keyboard_action(event) and not guard.call():
            stopped[0] = true; viewport.set_input_as_handled()
    viewport.gui_focus_changed.connect(focus_guard)
    field.focus_exited.connect(blur_guard)
    field.gui_input.connect(gui_guard)
    var event := InputEventKey.new()
    event.set_meta(KEYBOARD_TAG,true)
    # Custom native input sinks (the terminal) consume control keys at GUI
    # dispatch, while Shell's pointer compatibility bridge is reentrant. Give
    # that immediate local event the same revocable guard, never a new lease.
    event.set_meta(KEYBOARD_GUARD,guard)
    event.device = InputEvent.DEVICE_ID_KEYBOARD; event.keycode = key; event.physical_keycode = key; event.pressed = true
    viewport.push_input(event,true)
    if is_instance_valid(field) and field.is_inside_tree() and viewport.gui_get_focus_owner() == field and not stopped[0]:
        event = event.duplicate(); event.pressed = false
        # Key release has no edit, but it still stays with the same owner.
        field.gui_input.disconnect(gui_guard)
        viewport.push_input(event,true)
    if is_instance_valid(viewport) and viewport.gui_focus_changed.is_connected(focus_guard): viewport.gui_focus_changed.disconnect(focus_guard)
    if is_instance_valid(field):
        if field.focus_exited.is_connected(blur_guard): field.focus_exited.disconnect(blur_guard)
        if field.gui_input.is_connected(gui_guard): field.gui_input.disconnect(gui_guard)
    return {"accepted":not stopped[0],"reason":"native_key" if not stopped[0] else "revoked_during_dispatch"}

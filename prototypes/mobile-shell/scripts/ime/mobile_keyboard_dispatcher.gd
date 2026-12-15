# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Local keyboard physical-key frontend. Root owns input and activity ordering.
## Empty Enter is the original native path, not an atomic app-submit adapter.
const Writer := preload("res://scripts/ime/mobile_keyboard_controller.gd")
const Session := preload("res://scripts/text_input_session.gd")
const Native := preload("res://scripts/ime/native_edit_adapter.gd")
const Contract := preload("res://scripts/ime/local_composition_outcome_v2.gd")
const Token := preload("res://scripts/ime/local_composition_token_v2.gd")
const MAX_HELD := 64
var _writer: RefCounted
var _session: RefCounted
var _viewport: WeakRef
var _listener: Callable
var _active := false
var _binding: RefCounted = Token.new()
var _revision: RefCounted = Token.new()
var _held: Dictionary = {}
var _saturated := false

func bind_context(writer: Variant, session: Variant, viewport: Variant) -> bool:
	if not _main(): return false
	if writer != null and not writer is Writer: return false
	if writer != null and (not session is Session or not viewport is Viewport or not is_instance_valid(viewport)): return false
	var current: Variant = _viewport.get_ref() if _viewport != null else null
	if _writer == writer and _session == session and current == viewport: return true
	_drain()
	if _writer != null and _writer.changed.is_connected(_listener): _writer.changed.disconnect(_listener)
	_writer = writer; _session = session if writer != null else null
	_viewport = weakref(viewport) if writer != null else null
	_binding = Token.new(); _revision = Token.new()
	if _writer != null:
		var holder: WeakRef = weakref(self)
		_listener = func() -> void:
			var dispatcher: Variant = holder.get_ref()
			if is_instance_valid(dispatcher): dispatcher._changed()
		_writer.changed.connect(_listener)
	return true

func set_active(active: bool) -> void:
	if not _main() or active == _active: return
	_active = active; _binding = Token.new(); _drain()

func refresh() -> void:
	if _main() and _writer != null: _writer.refresh()

func cancel_held() -> void:
	if _main(): _drain()

func reset_after_all_keys_released() -> bool:
	# Explicit owning-host recovery only. Synthetic event fixtures do not prove
	# the physical device state. Never evict a live Enter just to make capacity.
	if not _main() or Input.is_anything_pressed(): return false
	_held.clear(); _saturated = false
	return true

func held_snapshot() -> Dictionary:
	return {"count": _held.size(), "saturated": _saturated, "active": _active} if _main() else {}

func drain_owned_key(raw: Variant) -> Dictionary:
	# Owning-host release lane: safe before its global activity/input gate.
	# No writer/session getter, new target, engine operation or native dispatch.
	if not _main(): return _native("wrong_thread")
	if not raw is InputEventKey: return _native("not_key")
	var event: InputEventKey = raw
	# NativeEdit's own bounded native-key dispatch already has its focus guard.
	# It must not recursively become a new Rime Backspace/Enter operation.
	if Native.is_keyboard_action(event): return _native("native_adapter_event")
	if event.keycode == KEY_NONE and event.physical_keycode == KEY_NONE: return _native("unowned_key")
	var identity: String = _identity(event)
	if not _held.has(identity): return _native("unowned_key")
	# Match only original device/window/physical identity. Modifiers and
	# current editor/context can change while this captured press is held.
	if not event.pressed: _held.erase(identity)
	return _handled("captured_press_drain")

func feed(raw: Variant) -> Dictionary:
	var drained: Dictionary = drain_owned_key(raw)
	if drained.handled or drained.reason != "unowned_key": return drained
	var event: InputEventKey = raw
	var identity: String = _identity(event)
	if event.device != InputEvent.DEVICE_ID_KEYBOARD: return _native("foreign_device")
	# macOS native text/IME delivery can use the keyboard-class device with
	# only Unicode and no physical/logical key identity. It has no supported
	# held-key lifecycle and must not become a second Rime character operation.
	if event.keycode == KEY_NONE and event.physical_keycode == KEY_NONE:
		return _native("native_text_event_no_key_identity")
	if not event.pressed: return _native("unmatched_release")
	var action: Dictionary = _action(event)
	if action.is_empty(): return _native("unsupported_key")
	if _saturated and event.echo: return _handled("capacity_echo_drain")
	if event.ctrl_pressed or event.meta_pressed or event.alt_pressed: return _native("native_shortcut")
	if not _active or _writer == null: return _native("inactive")
	var scope: Variant = _viewport.get_ref() if _viewport != null else null
	if not scope is Viewport or not is_instance_valid(scope) or scope.is_queued_for_deletion(): return _native("scope_unavailable")
	if event.window_id != scope.get_window().get_window_id(): return _native("foreign_window")
	var snapshot: Dictionary = _native_snapshot(scope)
	if snapshot.is_empty(): return _native("native_editor_unavailable")
	var source: RefCounted = _writer
	var binding: RefCounted = _binding
	var revision: RefCounted = _revision
	var state: Dictionary = source.view()
	# A getter can synchronously change the writer, field or authority before
	# returning an invalid/unauthorized old view. Do not turn that old composing
	# press into native input at the newly focused editor via any fallback.
	if _writer != source or _binding != binding or _revision != revision or not _same_snapshot(snapshot, scope):
		_remember(identity, source, binding, snapshot)
		return _handled("source_changed_during_view")
	# The visible loading state disables Chinese characters. Own this press and
	# drain its echo/release; never turn it into Latin text or replay it later
	# at a potentially different field. Return/Backspace keep native behavior.
	if state.get("engine_loading", false) == true and state.get("language", "") == "zh" and action.kind == "character":
		_remember(identity, source, binding, snapshot)
		return _handled("engine_loading_no_capture")
	if not _safe_state(state) or state.field_epoch != snapshot.epoch: return _native("writer_unavailable")
	# A genuinely empty Enter is not an engine confirm/reject or a fabricated
	# submit. The host continues the SAME original event through Godot's native
	# path. Later _input observers can still change focus: no atomic guarantee.
	if action.kind == "confirm" and Contract.state_empty(state) and not state.has_terminal:
		return _native("native_passthrough_empty_enter")
	if action.kind == "cancel" and Contract.state_empty(state) and not state.has_terminal:
		return _native("native_passthrough_empty_escape")
	if event.echo: return _handled("unmatched_echo_no_capture")
	if _saturated or _held.size() >= MAX_HELD:
		_saturated = true
		return _handled("capacity_no_capture")
	var sequence: RefCounted = _remember(identity, source, binding, snapshot)
	var joint: RefCounted = source.capture_action()
	if joint == null or _writer != source or _binding != binding or not _active \
		or not _same_snapshot(snapshot, scope) or not source.action_valid(joint):
		if joint != null: source.cancel_action(joint)
		return _handled("captured_press_revoked")
	if not _held.has(identity) or _held[identity].sequence != sequence: return _handled("sequence_reentered")
	_held[identity].joint = joint
	var outcome: Dictionary = source.perform(joint, action)
	# Success, rejection and may-have-written outcomes all consume this one
	# physical down. No retries, native fallback or release-time fresh capture.
	if _held.has(identity) and _held[identity].sequence == sequence: _held[identity].drain = true
	return {"handled": true, "reason": "composition_operation", "outcome": outcome}

func _remember(identity: String, source: RefCounted, binding: RefCounted, snapshot: Dictionary) -> RefCounted:
	if _held.size() >= MAX_HELD: _saturated = true; return null
	var sequence: RefCounted = Token.new()
	_held[identity] = {"sequence": sequence, "source": weakref(source), "binding": binding,
		"field": snapshot.field, "epoch": snapshot.epoch, "joint": null, "drain": true}
	return sequence

func _changed() -> void:
	_revision = Token.new(); _drain()

func _drain() -> void:
	for record: Dictionary in _held.values(): record.drain = true

func _native_snapshot(scope: Viewport) -> Dictionary:
	if _session == null: return {}
	var field: Variant = _session.editor
	if not is_instance_valid(field) or not field is Control or not Native.has_live_ancestry(field) or field.get_viewport() != scope \
		or not _session.accepts(_session.epoch) or _session.sensitive \
		or (field is LineEdit and field.secret) or not Native.availability(field).is_empty(): return {}
	return {"field": weakref(field), "epoch": _session.epoch}

func _same_snapshot(snapshot: Dictionary, scope: Viewport) -> bool:
	var current: Dictionary = _native_snapshot(scope)
	return not current.is_empty() and current.epoch == snapshot.epoch and current.field.get_ref() == snapshot.field.get_ref()

func _safe_state(state: Dictionary) -> bool:
	if typeof(state.get("authorized")) != TYPE_BOOL or not state.authorized or typeof(state.get("has_terminal")) != TYPE_BOOL: return false
	for key in ["field_epoch", "generation", "revision"]:
		if not Contract.V1.counter(state.get(key)): return false
	return Contract.V1.result({"schema": 1, "field_epoch": state.field_epoch, "generation": state.generation,
		"request": 0, "seq": 1, "composition": state.get("composition"), "preedit": state.get("preedit"),
		"candidates": state.get("candidates"), "commit": null}).accepted

func _identity(event: InputEventKey) -> String:
	var physical: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	# The keypad Enter's logical family must remain distinct from regular Enter.
	var family: int = KEY_KP_ENTER if event.keycode == KEY_KP_ENTER else 0
	return "%d:%d:%d:%d" % [event.device, event.window_id, physical, family]

func _action(event: InputEventKey) -> Dictionary:
	var key: int = event.keycode if event.keycode != 0 else event.physical_keycode
	if key in [KEY_ENTER, KEY_KP_ENTER]: return {"kind": "confirm"}
	if key == KEY_BACKSPACE: return {"kind": "backspace"}
	if key == KEY_ESCAPE: return {"kind": "cancel"}
	if key == KEY_SPACE: return {"kind": "character", "text": " "}
	var point: int = event.unicode
	if point == 0 and key >= KEY_A and key <= KEY_Z: point = key if event.shift_pressed else key + 32
	if (point >= 65 and point <= 90) or (point >= 97 and point <= 122): return {"kind": "character", "text": String.chr(point)}
	# Non-text navigation keys have unicode=0; they must never become a NUL.
	if point >= 32 and point <= 126 and String.chr(point) in Writer.CHINESE_SCHEMA_PUNCTUATION: return {"kind": "character", "text": String.chr(point)}
	return {}

func _main() -> bool:
	return OS.get_thread_caller_id() == OS.get_main_thread_id()

func _native(reason: String) -> Dictionary:
	return {"handled": false, "reason": reason}

func _handled(reason: String) -> Dictionary:
	return {"handled": true, "reason": reason}

# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Local synchronous keyboard controller. The host supplies current activity.
## No editor contents, native Node or filesystem path enter the C++ engine.
signal changed()

const Broker := preload("res://scripts/ime/input_method_broker.gd")
const TextSession := preload("res://scripts/text_input_session.gd")
const Native := preload("res://scripts/ime/native_edit_adapter.gd")
const Contract := preload("res://scripts/ime/local_composition_outcome_v2.gd")
const Owner := preload("res://scripts/ime/local_composition_transaction_v2.gd")
const Token := preload("res://scripts/ime/local_composition_token_v2.gd")
const LEASE_KEY := &"plyra_mobile_keyboard_engine_attachment_v1"
const CHINESE_SCHEMA_PUNCTUATION := [",", ".", "?", "!", ":", ";"]

var _broker: RefCounted
var _text_session: RefCounted
var _engine: RefCounted
var _engine_lease: RefCounted
var _owner: RefCounted = Owner.new()
var _field: WeakRef
var _binding: RefCounted
var _epoch := -1
var _generation := -1
var _joint: RefCounted
var _action_target: RefCounted
var _native_target: RefCounted
var _anchor_target: RefCounted
var _native_listener: Callable
var _foreground := false
var _home := false
var _modal := false
var _retiring := false
var _performing := false
var _detaching := false
var _starting := false
var _refreshing := false
var _context_revision := 0
var _language := "zh"
var _engine_loading := false
var _captured_operation: Dictionary = {}
var _direct_field: WeakRef
var _direct_epoch := -1
var _direct_revision := -1

func _init() -> void:
	# The weak callable does not form a RefCounted owner/coordinator cycle.
	var holder: WeakRef = weakref(self)
	_owner.changed.connect(func() -> void:
		var current: Variant = holder.get_ref()
		if is_instance_valid(current): current.changed.emit())

func bind_context(broker: Variant, text_session: Variant) -> bool:
	if not _main_thread() or _performing or _starting or _detaching or _retiring: return false
	if not broker is Broker or not text_session is TextSession: return false
	if _broker == broker and _text_session == text_session: return true
	_context_revision += 1
	var revision: int = _context_revision
	_retire()
	if revision != _context_revision: return false
	if _broker != null and _native_listener.is_valid() and _broker.composition_changed.is_connected(_native_listener):
		_broker.composition_changed.disconnect(_native_listener)
	_broker = broker; _text_session = text_session
	var holder: WeakRef = weakref(self)
	_native_listener = func() -> void:
		var current: Variant = holder.get_ref()
		if is_instance_valid(current): current.refresh()
	_broker.composition_changed.connect(_native_listener)
	return true

func bind_engine(engine: Variant) -> bool:
	if not _main_thread() or _performing or _starting or _detaching or _retiring: return false
	if engine == _engine and _lease_valid(): return true
	if engine != null:
		if not is_instance_valid(engine) or not engine is RefCounted: return false
		for method in ["capabilities", "status", "begin_field", "perform", "end_field", "shutdown"]:
			if not engine.has_method(method): return false
		var revision: int = _context_revision
		var caps: Variant = engine.capabilities()
		if revision != _context_revision or not Contract.capabilities(caps).accepted: return false
		var status: Variant = engine.status()
		if revision != _context_revision or not _engine_status(status) or not status.owned or engine.has_meta(LEASE_KEY): return false
	_context_revision += 1
	var attaching_revision: int = _context_revision
	_detach_engine()
	if attaching_revision != _context_revision: return false
	if engine == null: return true
	if engine.has_meta(LEASE_KEY): return false
	_engine_lease = Token.new()
	engine.set_meta(LEASE_KEY, {"token": _engine_lease, "holder": weakref(self), "retiring": false})
	_engine = engine
	return true

func configure(broker: Variant, text_session: Variant, engine: Variant) -> Dictionary:
	return {"accepted": bind_context(broker, text_session) and bind_engine(engine)}

func set_active(value: bool) -> void:
	if not _main_thread() or value == _foreground: return
	if value and (_retiring or _detaching or _starting or _performing): return
	_context_revision += 1
	_foreground = value
	if not value: _retire()
	changed.emit()

func set_engine_loading(value: bool) -> void:
	if not _main_thread() or value == _engine_loading: return
	_context_revision += 1
	_engine_loading = value
	_retire()
	changed.emit()

func set_language(value: Variant) -> bool:
	if not _main_thread() or _performing or _starting or _detaching or _retiring or not value is String or value not in ["zh", "en"]: return false
	if value == _language: return true
	# Cancel-only switch: the exact engine field ends; native text/selection
	# are not read, committed, cleared or moved by this policy.
	_context_revision += 1
	_language = value
	_retire()
	changed.emit()
	return _language == value

func language() -> String:
	return _language

func begin_field() -> Dictionary:
	if not _main_thread(): return _no("wrong_thread")
	if _retiring or _detaching or _starting or _language != "zh" or _broker == null or _text_session == null or not _lease_valid() or not _context_allowed(): return _no("unavailable")
	_retire()
	if not _lease_valid() or not _context_allowed(): return _no("revoked")
	var current_editor: Variant = _text_session.editor
	if not is_instance_valid(current_editor) or not current_editor is Control: return _no("editor_unavailable")
	var editor: Control = current_editor
	var epoch: int = _text_session.epoch
	var reason := _editor_gate(editor, epoch)
	if not reason.is_empty(): return _no(reason)
	var native_state: Dictionary = _broker.debug_snapshot()
	if not _native_metadata(native_state): return _no("native_metadata")
	if native_state.mode != "native_passthrough": return _no("provider_conflict")
	# Reaffirm this public binding. An epoch number alone is not editor identity.
	if not _broker.begin(editor, epoch, false): return _no("native_binding")
	if not _lease_valid() or not _context_allowed() or not _editor_gate(editor, epoch).is_empty(): return _no("reentered")
	var revision: int = _context_revision
	_starting = true
	var created: Variant = _engine.begin_field(epoch, false)
	_starting = false
	if typeof(created) != TYPE_DICTIONARY or typeof(created.get("accepted")) != TYPE_BOOL or not created.accepted or not Contract.V1.counter(created.get("generation")) or typeof(created.get("field_epoch")) != TYPE_INT or created.field_epoch != epoch: return _no("engine_field")
	if revision != _context_revision or not _lease_valid() or not _context_allowed() or not _editor_gate(editor, epoch).is_empty():
		# end_field only for our exact post-begin session, never a new owner.
		var stale_status: Variant = _engine.status() if _engine != null else {}
		if _engine_status(stale_status) and stale_status.active and stale_status.generation == created.generation and stale_status.field_epoch == epoch: _engine.end_field()
		return _no("revoked_during_begin")
	_field = weakref(editor)
	_epoch = epoch
	_generation = created.generation
	_binding = Token.new()
	var captured: RefCounted = _binding
	var begun: Dictionary = _owner.begin_field(epoch, _generation, false)
	if not begun.accepted or _binding != captured or not _binding_valid(captured):
		_retire_if(captured)
		return _no("reentered")
	return {"accepted": true}

func set_context(raw: Variant) -> Dictionary:
	if not _main_thread(): return _no("wrong_thread")
	if not Contract.V1._fixed(raw, ["foreground", "home", "modal"]): return _no("context_shape")
	for key in ["foreground", "home", "modal"]:
		if typeof(raw[key]) != TYPE_BOOL: return _no("context_type")
	if raw.foreground == _foreground and raw.home == _home and raw.modal == _modal: return {"accepted": true}
	if raw.foreground and not raw.home and not raw.modal and (_retiring or _detaching or _starting or _performing): return _no("action_active")
	_context_revision += 1
	_foreground = raw.foreground
	_home = raw.home
	_modal = raw.modal
	# These are explicitly injected host gates, not inferred OS activity.
	_retire()
	return {"accepted": true}

func capture_action(operation: Variant = {}, payload: Variant = "") -> RefCounted:
	if not _main_thread() or _performing or _retiring or _detaching or _starting: return null
	if operation is String: operation = _operation(operation, payload)
	if typeof(operation) != TYPE_DICTIONARY: return null
	var checked: Dictionary = {"accepted": true, "value": {}}
	if not operation.is_empty(): checked = Contract.V1.action(operation)
	if not checked.accepted: return null
	refresh()
	if _language == "en" or _native_edit_fallback(checked.value): return _capture_direct(checked.value)
	if not _main_thread() or _performing or not _binding_valid(_binding):
		return null
	_joint = null
	_action_target = _owner.capture_action_target()
	_native_target = _broker.capture_keyboard_target()
	_anchor_target = _native_target
	if _action_target == null or _native_target == null or not _binding_valid(_binding): return null
	_captured_operation = checked.value
	_joint = Token.new()
	return _joint

func capture_followup_action() -> RefCounted:
	# Only renew a still-authorized same-field native edit chain. Replacing its
	# Broker ticket would lose the deferred TextEdit own-write acknowledgement.
	if not _main_thread() or _performing or _retiring or _detaching or _starting: return null
	refresh()
	if _language != "zh" or not _binding_valid(_binding): return null
	var binding: RefCounted = _binding
	var native: RefCounted = _anchor_target
	if native == null or not _broker.keyboard_target_valid(native): return null
	var action: RefCounted = _owner.capture_action_target()
	if action == null or _binding != binding or not _binding_valid(binding) or _anchor_target != native \
		or not _broker.keyboard_target_valid(native) or not _owner.action_target_valid(action): return null
	_joint = null
	_action_target = action
	_native_target = native
	_captured_operation = {}
	_joint = Token.new()
	return _joint

func action_valid(ticket: Variant) -> bool:
	refresh()
	if not _main_thread() or not _same(ticket, _joint): return false
	if _direct_field != null:
		return (_language == "en" or _native_edit_fallback(_captured_operation)) and _direct_valid(ticket)
	return _binding_valid(_binding) and _owner.action_target_valid(_action_target) \
		and _broker.keyboard_target_valid(_native_target) and _same(ticket, _joint)

func cancel_action(ticket: Variant) -> Dictionary:
	if not _main_thread(): return _no("wrong_thread")
	if _performing or not _same(ticket, _joint): return _no("stale_joint")
	# Revoking a UI press does not cancel its native composition/selection
	# anchor, edit the document or issue a Rime operation.
	_joint = null
	_action_target = null
	_native_target = null
	_captured_operation = {}
	_direct_field = null
	return {"accepted": true}

func perform(ticket: Variant, operation: Variant) -> Dictionary:
	if not _main_thread(): return _no("wrong_thread")
	if _performing: return _no("action_active")
	var checked: Dictionary = Contract.V1.action(operation)
	if not checked.accepted: return checked
	if not _captured_operation.is_empty() and checked.value != _captured_operation: return _no("captured_action_changed")
	if checked.value.kind == "choose_candidate" and _captured_operation.is_empty(): return _no("candidate_not_captured")
	if not action_valid(ticket):
		# An invalid foreign ticket does not revoke a valid current UI target.
		if _same(ticket, _joint): _retire()
		return _no("stale_joint")
	if _direct_field != null: return _perform_direct(ticket, checked.value)
	var captured: RefCounted = _binding
	var native_ticket: RefCounted = _native_target
	var action_ticket: RefCounted = _action_target
	_joint = null
	_action_target = null
	_native_target = null
	_captured_operation = {}
	_performing = true
	var outcome: Dictionary = _perform(captured, native_ticket, action_ticket, checked.value)
	_performing = false
	return outcome

func _perform(binding: RefCounted, native_ticket: RefCounted, target: RefCounted, action: Dictionary) -> Dictionary:
	# Space is a first-candidate confirmation only while composition exists.
	# Empty Enter is native only in this guarded keyboard action lane.
	var state: Dictionary = _owner.view()
	if action.kind == "confirm" and Contract.state_empty(state):
		return _native_once(binding, native_ticket, "confirm", "")
	if action.kind == "backspace" and Contract.state_empty(state):
		return _native_once(binding, native_ticket, "delete_backward", "")
	if action.kind == "character" and action.text == " " and not Contract.state_empty(state):
		action = {"kind": "confirm"}
	if action.kind == "character" and Contract.state_empty(state) and not _ascii_letter(action.text) and action.text not in CHINESE_SCHEMA_PUNCTUATION:
		return _native_once(binding, native_ticket, "insert", action.text)
	var dispatched: Dictionary = _owner.dispatch(action, target)
	if not dispatched.accepted or not _write_gate(binding, native_ticket):
		_retire_if(binding)
		return _no("revoked_before_engine")
	var response: Variant = _engine.perform(dispatched.packet)
	if typeof(response) != TYPE_DICTIONARY or response.get("accepted") is not bool or not response.accepted:
		_retire_if(binding)
		return _no("engine_operation")
	var normalized: Dictionary = Contract.result(response.get("result"))
	if not normalized.accepted:
		_retire_if(binding)
		return _no("engine_observation")
	# Do not retain a terminal callable cycle or blindly process a later callback.
	var terminals: Array = []
	var listener := func(value: RefCounted) -> void: terminals.append(value)
	_owner.terminal_requested.connect(listener)
	var received: Dictionary = _owner.receive(dispatched.ticket, normalized.value)
	_owner.terminal_requested.disconnect(listener)
	if not received.accepted or not _write_gate(binding, native_ticket):
		_retire_if(binding)
		return _no("revoked_after_engine")
	var kind: String = normalized.value.outcome
	if kind not in ["commit", "passthrough"]:
		return {"accepted": true, "outcome": kind, "reason": normalized.value.reason,
			"wrote": false, "may_have_written": false, "acknowledged": false}
	if terminals.size() != 1:
		_retire_if(binding)
		return _no("terminal_revoked")
	var claim: RefCounted = _owner.claim_terminal(terminals[0])
	if claim == null or not _owner.claim_valid(claim) or not _write_gate(binding, native_ticket):
		_retire_if(binding)
		return _no("claim_revoked")
	var record: Dictionary = _owner.read_claim(claim)
	var native_action := "insert"
	var payload := ""
	if record.kind == "commit": payload = record.text
	elif record.action.kind == "character": payload = record.action.text
	elif record.action.kind == "backspace": native_action = "delete_backward"
	else:
		_retire_if(binding)
		return _no("passthrough_policy")
	# Claim/native leases remain current after all outward changed callbacks.
	var written: Dictionary = _broker.apply_keyboard_action(native_ticket, native_action, payload)
	if not _native_result(written):
		# The adapter was called. A malformed response cannot establish that
		# no native mutation happened; do not use truthiness or invent rollback.
		_retire_if(binding)
		return {"accepted": false, "reason": "native_result_type", "wrote": false,
			"may_have_written": true, "acknowledged": false}
	var may_have_written: bool = bool(written.get("committed", false)) or native_action == "delete_backward"
	# A consumed old native ticket must NEVER be reused after an edit. Only the
	# adapter's fresh same-edit-chain ticket can authorize post-write ack.
	var post: Variant = written.get("next_ticket")
	var current: bool = written.get("accepted", false) and _owner.claim_valid(claim) \
		and _write_gate(binding, post)
	if not current:
		_retire_if(binding)
		return {"accepted": false, "reason": "native_write_or_context_lost",
			"native_reason": written.get("reason", "unknown"), "wrote": bool(written.get("committed", false)),
			"may_have_written": may_have_written, "acknowledged": false}
	# A valid partial commit may have a nonempty poststate. Its native anchor
	# must follow this own edit's verified fresh ticket BEFORE ack callbacks.
	_anchor_target = post
	var acknowledged: bool = _owner.acknowledge(claim)
	# A later changed callback may rebind; do not overwrite/retire that new field.
	return {"accepted": acknowledged, "outcome": kind, "wrote": bool(written.get("committed", false)),
		"may_have_written": may_have_written, "acknowledged": acknowledged,
		"still_current": _binding == binding and _binding_valid(binding)}

func end_field() -> void:
	if _main_thread(): _retire()

func cancel_composition() -> void:
	# Explicit cancel retains the native field contents. A later refresh may
	# begin a new empty engine field only under the same current host gates.
	if _main_thread(): _retire()

func _detach_engine() -> void:
	if not _main_thread() or _engine == null or _detaching: return
	_detaching = true
	var engine: RefCounted = _engine
	var lease: RefCounted = _engine_lease
	if _lease_valid():
		var row: Dictionary = engine.get_meta(LEASE_KEY)
		row.retiring = true
		engine.set_meta(LEASE_KEY, row)
	_retire()
	# A release callback cannot attach the same instance until end_field returns.
	if engine.has_meta(LEASE_KEY):
		var row: Variant = engine.get_meta(LEASE_KEY)
		if typeof(row) == TYPE_DICTIONARY and row.get("token") == lease: engine.remove_meta(LEASE_KEY)
	_engine = null
	_engine_lease = null
	_detaching = false

func detach() -> void:
	if not _main_thread() or _performing or _starting: return
	_context_revision += 1
	_detach_engine()
	_retire()
	if _broker != null and _native_listener.is_valid() and _broker.composition_changed.is_connected(_native_listener): _broker.composition_changed.disconnect(_native_listener)
	_broker = null; _text_session = null

func shutdown() -> bool:
	if not _main_thread() or _performing or _starting or _retiring or _detaching: return false
	var engine: RefCounted = _engine
	var owned: bool = _lease_valid()
	var lease: RefCounted = _engine_lease
	_context_revision += 1
	_foreground = false
	_detaching = true
	if owned:
		var row: Dictionary = engine.get_meta(LEASE_KEY)
		row.retiring = true
		engine.set_meta(LEASE_KEY, row)
	_retire()
	# Keep the attachment barrier through actual shutdown, so a release callback
	# cannot bind this same engine to a new holder before the old call finishes.
	var result: Variant = engine.shutdown() if owned else {"accepted": engine == null}
	if engine != null and engine.has_meta(LEASE_KEY):
		var row: Variant = engine.get_meta(LEASE_KEY)
		if typeof(row) == TYPE_DICTIONARY and row.get("token") == lease: engine.remove_meta(LEASE_KEY)
	_engine = null; _engine_lease = null
	if _broker != null and _native_listener.is_valid() and _broker.composition_changed.is_connected(_native_listener): _broker.composition_changed.disconnect(_native_listener)
	_broker = null; _text_session = null
	_detaching = false
	return typeof(result) == TYPE_DICTIONARY and result.get("accepted") is bool and result.accepted

func view() -> Dictionary:
	if not _main_thread(): return Contract.freeze({})
	refresh()
	var revision: int = _context_revision
	var binding: RefCounted = _binding
	var result: Dictionary = _owner.view().duplicate(true)
	result["language"] = _language
	result["engine_available"] = _engine_available()
	result["engine_loading"] = _engine_loading and _language == "zh" and not result["engine_available"]
	if _language == "en":
		result["authorized"] = _native_context_valid()
		result["field_epoch"] = _text_session.epoch if _text_session != null else -1
		result["generation"] = _context_revision
	if revision != _context_revision or binding != _binding or not _context_allowed():
		result = _owner.view().duplicate(true)
		result["authorized"] = false
		result["language"] = _language
		result["engine_available"] = false
		result["engine_loading"] = _engine_loading and _language == "zh" and _context_allowed()
	return Contract.freeze(result)

func snapshot() -> Dictionary:
	return view()

func has_composition() -> bool:
	var state: Dictionary = view()
	return not state.is_empty() and (not Contract.state_empty(state) or state.get("has_terminal", false) or state.get("pending", false))

func refresh() -> void:
	if not _main_thread() or _refreshing or _retiring or _starting or _performing or _detaching: return
	_refreshing = true
	if _binding != null:
		var binding: RefCounted = _binding
		if not _binding_valid(binding): _retire_if(binding)
		elif not Contract.state_empty(_owner.view()) and (_anchor_target == null or not _broker.keyboard_target_valid(_anchor_target)): _retire_if(binding)
	if _binding == null and _language == "zh" and _engine_available() and _native_context_valid(): begin_field()
	_refreshing = false

func _editor_gate(editor: Control, epoch: int) -> String:
	if not Native.has_live_ancestry(editor): return "editor_unavailable"
	if _text_session.editor != editor or not _text_session.accepts(epoch): return "text_session_lost"
	if _text_session.sensitive or (editor is LineEdit and editor.secret): return "sensitive"
	if editor.has_ime_text(): return "native_composition"
	return Native.availability(editor)

func _binding_valid(binding: RefCounted) -> bool:
	if binding == null or _binding != binding or not _lease_valid() or not _context_allowed() or _field == null: return false
	var editor: Variant = _field.get_ref()
	if not is_instance_valid(editor) or not editor is Control: return false
	if not _editor_gate(editor, _epoch).is_empty(): return false
	var status: Variant = _engine.status()
	if not _engine_status(status) or not status.owned or not status.active or not status.foreground \
		or status.generation != _generation or status.field_epoch != _epoch: return false
	var native_state: Dictionary = _broker.debug_snapshot()
	return _binding == binding and _lease_valid() and _context_allowed() and _native_metadata(native_state) and native_state.mode == "native_passthrough" and native_state.authorized \
		and native_state.foreground and not native_state.sensitive and native_state.epoch == _epoch

func _write_gate(binding: RefCounted, ticket: Variant) -> bool:
	return _binding_valid(binding) and ticket != null and _broker.keyboard_target_valid(ticket)

func _native_result(raw: Variant) -> bool:
	return Contract.V1._fixed(raw, ["accepted", "committed", "reason", "next_ticket"]) \
		and typeof(raw.accepted) == TYPE_BOOL and typeof(raw.committed) == TYPE_BOOL \
		and Contract.V1._text(raw.reason, 128, 512) \
		and (raw.next_ticket == null or raw.next_ticket is RefCounted)

func _native_metadata(raw: Variant) -> bool:
	if not Contract.V1._fixed(raw, ["mode", "foreground", "authorized", "sensitive", "epoch", "request", "seq", "candidate_count", "has_preedit", "committing"]): return false
	if typeof(raw.mode) != TYPE_STRING or raw.mode not in ["native_passthrough", "trusted_local"]: return false
	for key in ["foreground", "authorized", "sensitive", "has_preedit", "committing"]:
		if typeof(raw[key]) != TYPE_BOOL: return false
	for key in ["epoch", "request"]:
		if typeof(raw[key]) != TYPE_INT or raw[key] < -1 or raw[key] > Contract.V1.MAX_COUNTER: return false
	return Contract.V1.counter(raw.seq) and typeof(raw.candidate_count) == TYPE_INT \
		and raw.candidate_count >= 0 and raw.candidate_count <= Broker.MAX_CANDIDATES

func _retire_if(binding: RefCounted) -> void:
	if _binding == binding: _retire()

func _retire() -> void:
	if _retiring: return
	_retiring = true
	var engine: RefCounted = _engine
	var epoch: int = _epoch
	var generation: int = _generation
	_binding = null
	_field = null
	_epoch = -1
	_generation = -1
	_joint = null
	_captured_operation = {}
	_direct_field = null
	_direct_epoch = -1
	_direct_revision = -1
	_action_target = null
	_native_target = null
	_anchor_target = null
	_owner.end_field()
	# Never clear a session begun by a reentrant owner; retire exact captured one.
	if engine != null and is_instance_valid(engine) and epoch >= 0 and engine == _engine and _lease_owned(true):
		var status: Variant = engine.status()
		if _engine_status(status) and status.owned and status.active \
			and status.field_epoch == epoch and status.generation == generation:
			engine.end_field()
	_retiring = false

func _lease_valid() -> bool:
	return _lease_owned(false)

func _lease_owned(allow_retiring: bool) -> bool:
	if _engine == null or _engine_lease == null or not _engine.has_meta(LEASE_KEY): return false
	var row: Variant = _engine.get_meta(LEASE_KEY)
	if typeof(row) != TYPE_DICTIONARY or row.size() != 3 or row.get("token") != _engine_lease \
		or not row.get("holder") is WeakRef or typeof(row.get("retiring")) != TYPE_BOOL or (row.retiring and not allow_retiring): return false
	return row.holder.get_ref() == self

func _context_allowed() -> bool:
	return _foreground and not _home and not _modal

func _same(value: Variant, expected: RefCounted) -> bool:
	return expected != null and value is RefCounted and is_instance_valid(value) and value == expected

func _main_thread() -> bool:
	return OS.get_thread_caller_id() == OS.get_main_thread_id()

func _no(reason: String) -> Dictionary:
	return {"accepted": false, "reason": reason, "wrote": false, "may_have_written": false, "acknowledged": false}

func _engine_status(value: Variant) -> bool:
	if typeof(value) != TYPE_DICTIONARY: return false
	for key in ["owned", "active", "foreground"]:
		if typeof(value.get(key)) != TYPE_BOOL: return false
	for key in ["generation", "field_epoch"]:
		if typeof(value.get(key)) != TYPE_INT or value[key] < -1 or value[key] > Contract.V1.MAX_COUNTER: return false
	return true

func _engine_available() -> bool:
	if not _lease_valid(): return false
	var engine: RefCounted = _engine
	var revision: int = _context_revision
	var status: Variant = engine.status()
	return engine == _engine and revision == _context_revision and _lease_valid() and _engine_status(status) and status.owned

func _native_context_valid() -> bool:
	if not _main_thread() or not _context_allowed() or _broker == null or _text_session == null: return false
	var broker: RefCounted = _broker
	var session: RefCounted = _text_session
	var revision: int = _context_revision
	var field: Variant = session.editor
	var epoch: int = session.epoch
	if not is_instance_valid(field) or not field is Control or not session.accepts(epoch) or not Native.availability(field).is_empty(): return false
	var status: Dictionary = broker.debug_snapshot()
	return broker == _broker and session == _text_session and revision == _context_revision and _context_allowed() \
		and session.editor == field and session.accepts(epoch) and _native_metadata(status) and status.authorized \
		and status.foreground and status.mode == "native_passthrough" and status.epoch == epoch

func _capture_direct(operation: Dictionary) -> RefCounted:
	if not _native_context_valid() or _performing: return null
	var revision: int = _context_revision
	var field: Variant = _text_session.editor
	var epoch: int = _text_session.epoch
	_joint = null
	var target: RefCounted = _broker.capture_keyboard_target()
	if target == null or revision != _context_revision or not _native_context_valid() or _text_session.editor != field or _text_session.epoch != epoch: return null
	_direct_field = weakref(field)
	_direct_epoch = epoch
	_direct_revision = revision
	_native_target = target
	_captured_operation = operation
	_joint = Token.new()
	return _joint

func _native_edit_fallback(operation: Dictionary) -> bool:
	# A missing Chinese engine must not disable ordinary Return/Backspace.
	# Keep characters/candidates in the Chinese lane: do not silently type Latin
	# text or replace a pending composition. Native broker ownership still gates
	# both press and release, and binding an engine retires these direct tickets.
	if _language != "zh" or operation.get("kind", "") not in ["confirm", "backspace"] or _binding != null or _engine_available(): return false
	var state: Dictionary = _owner.view()
	return Contract.state_empty(state) and not state.get("pending", false) and not state.get("has_terminal", false)

func _direct_valid(ticket: Variant) -> bool:
	if not _same(ticket, _joint) or _direct_field == null or _direct_revision != _context_revision or not _native_context_valid(): return false
	var field: Variant = _direct_field.get_ref()
	if not is_instance_valid(field) or field != _text_session.editor or _direct_epoch != _text_session.epoch: return false
	return _broker.keyboard_target_valid(_native_target) and _same(ticket, _joint) and _direct_revision == _context_revision

func _perform_direct(ticket: Variant, operation: Dictionary) -> Dictionary:
	if not _direct_valid(ticket): return _no("stale_direct_action")
	var action: String = {"character": "insert", "backspace": "delete_backward", "confirm": "confirm", "cancel": "cancel"}.get(operation.kind, "")
	if action.is_empty(): return _no("english_candidate")
	var payload: String = operation.text if operation.kind == "character" else ""
	var target: RefCounted = _native_target
	var field: Variant = _direct_field.get_ref()
	var epoch: int = _direct_epoch
	var revision: int = _direct_revision
	_joint = null; _native_target = null; _captured_operation = {}; _direct_field = null
	_performing = true
	var written: Variant = _broker.apply_keyboard_action(target, action, payload)
	_performing = false
	if not _native_result(written): return {"accepted": false, "reason": "native_result_type", "wrote": false, "may_have_written": true, "acknowledged": false}
	var current: bool = revision == _context_revision and _native_context_valid() and _text_session.editor == field and _text_session.epoch == epoch
	return {"accepted": written.accepted and current, "reason": written.reason if current else "native_context_lost", "outcome": "native", "wrote": written.committed,
		"may_have_written": written.committed or action in ["delete_backward", "confirm"], "acknowledged": false, "still_current": current}

func _native_once(binding: RefCounted, target: RefCounted, action: String, payload: String) -> Dictionary:
	if not _write_gate(binding, target): return _no("native_context_lost")
	var written: Variant = _broker.apply_keyboard_action(target, action, payload)
	if not _native_result(written):
		_retire_if(binding)
		return {"accepted": false, "reason": "native_result_type", "wrote": false, "may_have_written": true, "acknowledged": false}
	var post: Variant = written.next_ticket
	var current: bool = written.accepted and _write_gate(binding, post)
	if current: _anchor_target = post
	else: _retire_if(binding)
	return {"accepted": written.accepted and current, "reason": written.reason if current else "native_context_lost", "outcome": "native", "wrote": written.committed,
		"may_have_written": written.committed or action in ["confirm", "delete_backward"], "acknowledged": false, "still_current": current}

static func _ascii_letter(value: String) -> bool:
	return value.length() == 1 and value.to_lower() in "abcdefghijklmnopqrstuvwxyz"

func capture_candidate(id: Variant) -> RefCounted:
	return capture_action({"kind": "choose_candidate", "id": id})

func capture_action_for(action: Variant, payload: Variant = "") -> RefCounted:
	var operation: Dictionary = _operation(action, payload)
	return capture_action(operation) if not operation.is_empty() else null

func apply_action(ticket: Variant, action: Variant, payload: Variant = "") -> Dictionary:
	var operation: Dictionary = _operation(action, payload)
	return perform(ticket, operation) if not operation.is_empty() else _no("action_type")

func _operation(action: Variant, payload: Variant) -> Dictionary:
	if not action is String or not payload is String: return {}
	if action in ["character", "insert"]: return {"kind": "character", "text": payload}
	if action in ["backspace", "delete_backward"] and payload.is_empty(): return {"kind": "backspace"}
	if action in ["confirm", "cancel"] and payload.is_empty(): return {"kind": action}
	if action == "choose_candidate": return {"kind": action, "id": payload}
	return {}

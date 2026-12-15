# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Unwired pure terminal owner. No engine, native writer or focus inference.
## A host must hold/retire its separate engine lease and validate native edits.
signal changed()
signal terminal_requested(ticket: RefCounted)

const Contract := preload("res://scripts/ime/local_composition_outcome_v2.gd")
const Token := preload("res://scripts/ime/local_composition_token_v2.gd")

var _foreground := true
var _field: RefCounted
var _epoch := -1
var _generation := -1
var _request := 0
var _revision := 0
var _sealed := false
var _state: Dictionary = Contract.empty_state()
var _dispatch: RefCounted
var _packet: Dictionary = {}
var _before_empty := true
var _terminal: RefCounted
var _terminal_record: Dictionary = {}
var _post_state: Dictionary = {}
var _claim: RefCounted
var _action_target: RefCounted
var _action_field: RefCounted
var _action_revision := -1

func begin_field(epoch: Variant, generation: Variant, sensitive: Variant = false) -> Dictionary:
	if not Contract.V1.counter(epoch) or not Contract.V1.counter(generation) or typeof(sensitive) != TYPE_BOOL:
		return _no("field_type")
	if not _foreground or _sealed:
		return _no("unavailable")
	_clear()
	if sensitive:
		changed.emit()
		return _no("sensitive")
	_field = Token.new()
	_epoch = epoch
	_generation = generation
	var captured: RefCounted = _field
	changed.emit()
	return {"accepted": _field == captured, "still_current": _field == captured}

func end_field() -> void:
	_clear()
	changed.emit()

func set_foreground(value: Variant) -> Dictionary:
	if typeof(value) != TYPE_BOOL:
		return _no("foreground_type")
	if value == _foreground:
		return {"accepted": true}
	_foreground = value
	if not value:
		_clear()
	changed.emit()
	return {"accepted": true}

func capture_action_target() -> RefCounted:
	if not _authorized():
		return null
	_action_target = Token.new()
	_action_field = _field
	_action_revision = _revision
	return _action_target

func action_target_valid(ticket: Variant) -> bool:
	return _authorized() and _same_object(ticket, _action_target) \
		and _action_field == _field and _action_revision == _revision

func dispatch(operation: Variant, target: Variant) -> Dictionary:
	var checked: Dictionary = Contract.V1.action(operation)
	if not checked.accepted:
		return checked
	if not _authorized():
		return _no("unavailable")
	if not action_target_valid(target):
		return _no("stale_action")
	var action: Dictionary = checked.value
	if action.kind != "cancel" and (_dispatch != null or _terminal != null):
		return _no("pending")
	if action.kind == "choose_candidate" and not _candidate_exists(action.id):
		return _no("unknown_candidate")
	if _request >= Contract.V1.MAX_COUNTER:
		_sealed = true
		_clear()
		changed.emit()
		return _no("counter_exhausted")
	if action.kind == "cancel":
		# Supersede old callbacks/claims before dispatching engine cancellation.
		_drop_transactions()
		_state = Contract.empty_state()
	_request += 1
	_revision += 1
	_action_target = null
	_action_field = null
	_action_revision = -1
	_before_empty = Contract.state_empty(_state)
	_packet = Contract.freeze({"schema": Contract.SCHEMA, "field_epoch": _epoch,
		"generation": _generation, "request": _request, "composition": _state.composition,
		"action": action})
	_dispatch = Token.new()
	var captured: RefCounted = _dispatch
	var captured_packet: Dictionary = _packet
	changed.emit()
	if not _dispatch_valid(captured):
		return _no("reentered")
	return {"accepted": true, "ticket": captured, "packet": captured_packet}

func receive(ticket: Variant, raw: Variant) -> Dictionary:
	if not _dispatch_valid(ticket):
		return _no("stale_dispatch")
	var checked: Dictionary = Contract.result(raw)
	if not checked.accepted:
		return checked
	var result: Dictionary = checked.value
	if result.field_epoch != _epoch or result.generation != _generation or result.request != _packet.request:
		return _no("result_metadata")
	var action: Dictionary = _packet.action
	if result.outcome == "passthrough" and (not _before_empty or not ["character", "backspace"].has(action.kind)):
		return _no("passthrough_action")
	if action.kind == "cancel" and (result.outcome != "update" or not Contract.state_empty(result)):
		return _no("cancel_policy")
	var original_request: int = _packet.request
	_dispatch = null
	_packet = {}
	_revision += 1
	if result.outcome == "update" or result.outcome == "reject":
		# Reject's validated state is authoritative post-action engine state.
		_state = Contract.state(result)
		changed.emit()
		return {"accepted": true, "outcome": result.outcome, "handled": result.handled, "reason": result.reason}
	_post_state = Contract.state(result)
	_state = Contract.empty_state()
	_terminal = Token.new()
	_terminal_record = Contract.freeze({"schema": Contract.SCHEMA, "kind": result.outcome,
		"field_epoch": _epoch, "generation": _generation, "request": original_request,
		"action": action, "text": result.commit})
	var emitted: RefCounted = _terminal
	changed.emit()
	if terminal_valid(emitted):
		terminal_requested.emit(emitted)
	return {"accepted": true, "outcome": result.outcome, "handled": result.handled,
		"reason": result.reason, "still_current": terminal_valid(emitted)}

func terminal_valid(ticket: Variant) -> bool:
	return _authorized() and _same_object(ticket, _terminal) and not _terminal_record.is_empty() \
		and _terminal_record.field_epoch == _epoch and _terminal_record.generation == _generation

func read_terminal(ticket: Variant) -> Dictionary:
	if not terminal_valid(ticket):
		return Contract.freeze({})
	return _terminal_record

func claim_terminal(ticket: Variant) -> RefCounted:
	if not terminal_valid(ticket) or _claim != null:
		return null
	_claim = Token.new()
	var captured: RefCounted = _claim
	changed.emit()
	# A changed handler may end/rebind/cancel before the caller can write.
	return captured if claim_valid(captured) else null

func claim_valid(ticket: Variant) -> bool:
	return _same_object(ticket, _claim) and terminal_valid(_terminal)

func read_claim(ticket: Variant) -> Dictionary:
	if not claim_valid(ticket):
		return Contract.freeze({})
	return _terminal_record

func acknowledge(ticket: Variant) -> bool:
	if not claim_valid(ticket):
		return false
	var acknowledged_state: Dictionary = _post_state
	_drop_transactions()
	_state = acknowledged_state
	_revision += 1
	changed.emit()
	# No mutation after callbacks: a fresh/revoked field cannot be overwritten.
	return true

func fail_claim(ticket: Variant) -> bool:
	if not claim_valid(ticket):
		return false
	# Do not restore/retry an action an engine or writer may have consumed.
	# The host must retire its engine field too. Native edits are not rolled back.
	_clear()
	changed.emit()
	return true

func view() -> Dictionary:
	return Contract.freeze({"authorized": _authorized(), "foreground": _foreground,
		"field_epoch": _epoch, "generation": _generation, "revision": _revision,
		"pending": _dispatch != null, "has_terminal": _terminal != null, "claimed": _claim != null,
		"composition": _state.composition, "preedit": _state.preedit, "candidates": _state.candidates})

func _authorized() -> bool:
	return _foreground and not _sealed and _field != null

func _dispatch_valid(ticket: Variant) -> bool:
	return _authorized() and _same_object(ticket, _dispatch) and not _packet.is_empty()

func _same_object(value: Variant, expected: RefCounted) -> bool:
	return expected != null and typeof(value) == TYPE_OBJECT and is_instance_valid(value) and value == expected

func _candidate_exists(id: String) -> bool:
	for item: Dictionary in _state.candidates:
		if item.id == id:
			return true
	return false

func _drop_transactions() -> void:
	_action_target = null
	_action_field = null
	_action_revision = -1
	_dispatch = null
	_packet = {}
	_terminal = null
	_terminal_record = {}
	_post_state = {}
	_claim = null

func _clear() -> void:
	_field = null
	_epoch = -1
	_generation = -1
	_state = Contract.empty_state()
	_drop_transactions()
	_revision += 1

func _no(reason: String) -> Dictionary:
	return {"accepted": false, "reason": reason}

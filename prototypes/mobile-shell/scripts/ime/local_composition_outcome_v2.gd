# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Unwired terminal-outcome contract. It never reads or writes an editor.
const V1 := preload("res://scripts/ime/local_composition_contract.gd")
const SCHEMA := 2
const OUTCOMES := ["update", "commit", "passthrough", "reject"]
const REASONS := ["unhandled", "unsupported", "engine_error", "empty_confirm"]

static func capabilities(raw: Variant) -> Dictionary:
	if not V1._fixed(raw, ["schema", "local", "network", "context", "actions", "outcomes"]):
		return _no("capability_shape")
	if typeof(raw.schema) != TYPE_INT or raw.schema != SCHEMA:
		return _no("capability_schema")
	if typeof(raw.local) != TYPE_BOOL or not raw.local or typeof(raw.network) != TYPE_BOOL or raw.network:
		return _no("capability_trust")
	if typeof(raw.context) != TYPE_STRING or raw.context != "composition_only":
		return _no("capability_context")
	if not _enumeration(raw.actions, V1.ACTIONS) or not _enumeration(raw.outcomes, OUTCOMES):
		return _no("capability_actions")
	return {"accepted": true}

static func packet(raw: Variant) -> Dictionary:
	if not V1._fixed(raw, ["schema", "field_epoch", "generation", "request", "composition", "action"]):
		return _no("packet_shape")
	if typeof(raw.schema) != TYPE_INT or raw.schema != SCHEMA:
		return _no("packet_schema")
	for key in ["field_epoch", "generation", "request"]:
		if not V1.counter(raw[key]):
			return _no("packet_counter")
	if not V1._text(raw.composition, V1.MAX_COMPOSITION_SCALARS, V1.MAX_COMPOSITION_BYTES):
		return _no("packet_composition")
	var operation: Dictionary = V1.action(raw.action)
	if not operation.accepted:
		return operation
	return _yes(freeze({"schema": SCHEMA, "field_epoch": raw.field_epoch,
		"generation": raw.generation, "request": raw.request,
		"composition": raw.composition, "action": operation.value}))

static func result(raw: Variant) -> Dictionary:
	if not V1._fixed(raw, ["schema", "field_epoch", "generation", "request", "seq", "handled",
		"outcome", "reason", "composition", "preedit", "candidates", "commit"]):
		return _no("result_shape")
	if typeof(raw.schema) != TYPE_INT or raw.schema != SCHEMA:
		return _no("result_schema")
	if typeof(raw.handled) != TYPE_BOOL:
		return _no("result_handled")
	if typeof(raw.outcome) != TYPE_STRING or not OUTCOMES.has(raw.outcome):
		return _no("result_outcome")
	if typeof(raw.reason) != TYPE_STRING:
		return _no("result_reason")
	# Reuse only schema 1's bounded scalar/candidate parser. Its owner and
	# explicit-confirm policy are not invoked, modified or made compatible.
	var bounded: Dictionary = V1.result({"schema": V1.SCHEMA,
		"field_epoch": raw.field_epoch, "generation": raw.generation,
		"request": raw.request, "seq": raw.seq, "composition": raw.composition,
		"preedit": raw.preedit, "candidates": raw.candidates, "commit": raw.commit})
	if not bounded.accepted:
		return bounded
	var has_commit: bool = typeof(raw.commit) == TYPE_STRING
	match raw.outcome:
		"update":
			if not raw.handled or has_commit or raw.reason != "":
				return _no("update_policy")
		"commit":
			if not raw.handled or not has_commit or raw.reason != "":
				return _no("commit_policy")
		"passthrough":
			if raw.handled or has_commit or raw.reason != "unhandled" or not state_empty(bounded.value):
				return _no("passthrough_policy")
		"reject":
			if raw.handled or has_commit or not REASONS.has(raw.reason):
				return _no("reject_policy")
	var value: Dictionary = bounded.value.duplicate()
	value.schema = SCHEMA
	# Dot insertion creates StringName keys in Godot. Wire dictionaries require
	# exact String keys so canonical output must survive its own parser.
	value["handled"] = raw.handled
	value["outcome"] = raw.outcome
	value["reason"] = raw.reason
	return _yes(freeze(value))

static func state_empty(value: Dictionary) -> bool:
	return value.composition.is_empty() and value.preedit.is_empty() and value.candidates.is_empty()

static func state(value: Dictionary) -> Dictionary:
	return freeze({"composition": value.composition, "preedit": value.preedit, "candidates": value.candidates})

static func empty_state() -> Dictionary:
	var candidates: Array = []
	candidates.make_read_only()
	return freeze({"composition": "", "preedit": "", "candidates": candidates})

static func _enumeration(raw: Variant, expected: Array) -> bool:
	if typeof(raw) != TYPE_ARRAY or raw.size() != expected.size():
		return false
	var seen: Dictionary = {}
	for value: Variant in raw:
		if typeof(value) != TYPE_STRING or not expected.has(value) or seen.has(value):
			return false
		seen[value] = true
	return true

static func freeze(value: Dictionary) -> Dictionary:
	value.make_read_only()
	return value

static func _yes(value: Dictionary) -> Dictionary:
	return {"accepted": true, "value": value}

static func _no(reason: String) -> Dictionary:
	return {"accepted": false, "reason": reason}

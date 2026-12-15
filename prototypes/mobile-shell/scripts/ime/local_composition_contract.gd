# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Pure bounded schema checks. This is distinct from InputMethodBackend's
## existing three-field capability declaration and is not wired to that Broker.
const SCHEMA := 1
const MAX_COUNTER := 1073741823
const MAX_COMPOSITION_SCALARS := 256
const MAX_COMPOSITION_BYTES := 1024
const MAX_CANDIDATES := 16
const MAX_LABEL_SCALARS := 64
const MAX_LABEL_BYTES := 256
const MAX_ID_SCALARS := 32
const MAX_ID_BYTES := 128
const MAX_RESULT_BYTES := 4096
const ACTIONS := ["character", "backspace", "confirm", "cancel", "choose_candidate"]

static func _fixed(value: Variant, keys: Array) -> bool:
	if typeof(value) != TYPE_DICTIONARY or value.size() != keys.size():
		return false
	for key: Variant in value:
		if typeof(key) != TYPE_STRING or not keys.has(key):
			return false
	return true

static func counter(value: Variant) -> bool:
	return typeof(value) == TYPE_INT and value >= 0 and value <= MAX_COUNTER

static func _text(value: Variant, scalars: int, bytes: int, empty: bool = true) -> bool:
	if typeof(value) != TYPE_STRING:
		return false
	if value.length() > scalars or (not empty and value.is_empty()):
		return false
	# Bound scalar work before encoding. No native editor text is read here.
	for index in value.length():
		var point: int = value.unicode_at(index)
		if point < 32 or point == 127 or point > 0x10ffff or (point >= 0xd800 and point <= 0xdfff):
			return false
	return value.to_utf8_buffer().size() <= bytes

static func capabilities(value: Variant) -> Dictionary:
	if not _fixed(value, ["schema", "local", "network", "context", "actions"]):
		return _no("capability_shape")
	if typeof(value.schema) != TYPE_INT or value.schema != SCHEMA:
		return _no("capability_schema")
	if typeof(value.local) != TYPE_BOOL or not value.local or typeof(value.network) != TYPE_BOOL or value.network:
		return _no("capability_trust")
	if typeof(value.context) != TYPE_STRING or value.context != "composition_only":
		return _no("capability_context")
	if typeof(value.actions) != TYPE_ARRAY or value.actions.size() != ACTIONS.size():
		return _no("capability_actions")
	var seen: Dictionary = {}
	for item: Variant in value.actions:
		if typeof(item) != TYPE_STRING or not ACTIONS.has(item) or seen.has(item):
			return _no("capability_actions")
		seen[item] = true
	return {"accepted": true}

static func action(value: Variant) -> Dictionary:
	if typeof(value) != TYPE_DICTIONARY or not value.has("kind") or typeof(value.kind) != TYPE_STRING:
		return _no("action_kind")
	var kind: String = value.kind
	if not ACTIONS.has(kind):
		return _no("action_kind")
	if kind == "character":
		if not _fixed(value, ["kind", "text"]) or not _text(value.text, 1, 4, false):
			return _no("action_character")
		return _yes(_freeze({"kind": kind, "text": value.text}))
	if kind == "choose_candidate":
		if not _fixed(value, ["kind", "id"]) or not _text(value.id, MAX_ID_SCALARS, MAX_ID_BYTES, false):
			return _no("action_candidate")
		return _yes(_freeze({"kind": kind, "id": value.id}))
	if not _fixed(value, ["kind"]):
		return _no("action_shape")
	return _yes(_freeze({"kind": kind}))

static func result(value: Variant) -> Dictionary:
	if not _fixed(value, ["schema", "field_epoch", "generation", "request", "seq", "composition", "preedit", "candidates", "commit"]):
		return _no("result_shape")
	if typeof(value.schema) != TYPE_INT or value.schema != SCHEMA or typeof(value.seq) != TYPE_INT or value.seq != 1:
		return _no("result_schema")
	for key in ["field_epoch", "generation", "request"]:
		if not counter(value[key]):
			return _no("result_counter")
	if not _text(value.composition, MAX_COMPOSITION_SCALARS, MAX_COMPOSITION_BYTES) or not _text(value.preedit, MAX_COMPOSITION_SCALARS, MAX_COMPOSITION_BYTES):
		return _no("result_text")
	if typeof(value.candidates) != TYPE_ARRAY or value.candidates.size() > MAX_CANDIDATES:
		return _no("result_candidates")
	var byte_count: int = value.composition.to_utf8_buffer().size() + value.preedit.to_utf8_buffer().size()
	var candidates: Array = []
	var ids: Dictionary = {}
	for item: Variant in value.candidates:
		if not _fixed(item, ["id", "label"]) or not _text(item.id, MAX_ID_SCALARS, MAX_ID_BYTES, false) or not _text(item.label, MAX_LABEL_SCALARS, MAX_LABEL_BYTES, false):
			return _no("result_candidate")
		if ids.has(item.id):
			return _no("result_candidate_duplicate")
		ids[item.id] = true
		byte_count += item.id.to_utf8_buffer().size() + item.label.to_utf8_buffer().size()
		if byte_count > MAX_RESULT_BYTES:
			return _no("result_budget")
		candidates.append(_freeze({"id": item.id, "label": item.label}))
	if value.commit != null:
		if not _text(value.commit, MAX_COMPOSITION_SCALARS, MAX_COMPOSITION_BYTES, false):
			return _no("result_commit")
		byte_count += value.commit.to_utf8_buffer().size()
	if byte_count > MAX_RESULT_BYTES:
		return _no("result_budget")
	candidates.make_read_only()
	return _yes(_freeze({"schema": SCHEMA, "field_epoch": value.field_epoch,
		"generation": value.generation, "request": value.request, "seq": 1,
		"composition": value.composition, "preedit": value.preedit,
		"candidates": candidates, "commit": value.commit}))

static func packet(epoch: int, generation: int, request: int, composition: String, operation: Dictionary) -> Dictionary:
	return _freeze({"schema": SCHEMA, "field_epoch": epoch, "generation": generation,
		"request": request, "composition": composition, "action": operation})

static func _freeze(value: Dictionary) -> Dictionary:
	value.make_read_only()
	return value

static func _yes(value: Dictionary) -> Dictionary:
	return {"accepted": true, "value": value}

static func _no(reason: String) -> Dictionary:
	return {"accepted": false, "reason": reason}

# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Pure mapping of explicitly supplied, trusted bounded observations.
## No librime loading, editor read/write, engine session or provider is here.
const Contract := preload("res://scripts/ime/local_composition_outcome_v2.gd")

static func normalize(raw_packet: Variant, observation: Variant) -> Dictionary:
	var checked: Dictionary = Contract.packet(raw_packet)
	if not checked.accepted:
		return checked
	if not Contract.V1._fixed(observation, ["handled", "composition", "preedit", "candidates", "commit"]):
		return Contract._no("observation_shape")
	if typeof(observation.handled) != TYPE_BOOL:
		return Contract._no("observation_handled")
	var packet: Dictionary = checked.value
	var outcome := "update"
	var reason := ""
	if observation.commit != null:
		outcome = "commit"
	elif not observation.handled:
		outcome = "reject"
		reason = "unhandled"
		# Type/budget validation occurs before state/action policy below.
	var result: Dictionary = Contract.result({"schema": Contract.SCHEMA,
		"field_epoch": packet.field_epoch, "generation": packet.generation,
		"request": packet.request, "seq": 1, "handled": observation.handled,
		"outcome": outcome, "reason": reason, "composition": observation.composition,
		"preedit": observation.preedit, "candidates": observation.candidates, "commit": observation.commit})
	if not result.accepted:
		return result
	if not observation.handled and packet.action.kind == "confirm" \
		and packet.composition.is_empty() and Contract.state_empty(result.value):
		var empty_confirm: Dictionary = result.value.duplicate()
		empty_confirm.reason = "empty_confirm"
		return Contract.result(empty_confirm)
	if not observation.handled and ["character", "backspace"].has(packet.action.kind) \
		and packet.composition.is_empty() and Contract.state_empty(result.value):
		var forwarded: Dictionary = result.value.duplicate()
		forwarded.outcome = "passthrough"
		return Contract.result(forwarded)
	if packet.action.kind == "cancel" and (result.value.outcome != "update" or not Contract.state_empty(result.value)):
		return Contract._no("cancel_observation")
	return result

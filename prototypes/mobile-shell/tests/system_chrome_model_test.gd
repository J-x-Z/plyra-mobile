# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Pure in-process contract fixture. No scene, renderer, device, DBus or commands.
const Model = preload("res://scripts/system_chrome_model.gd")
const BaseProvider = preload("res://scripts/platform/system_status_provider.gd")
var checks: Array[Dictionary] = []
var failures := 0

class LocalFixture:
	extends "res://scripts/platform/system_status_provider.gd"
	var epoch := ""
	var allow_begin := true
	var allow_submit := true
	var synchronous_ack := false
	var begin_status := false
	var burst_on_begin := false
	var requests: Array[Dictionary] = []
	var revocations: Array[Dictionary] = []
	var during_submit: Callable
	func begin(owner: String) -> bool:
		epoch = owner
		if begin_status: status_received.emit(state(1))
		if burst_on_begin:
			for sequence in range(1, 18): status_received.emit(state(sequence))
		return allow_begin
	func submit(command: Dictionary) -> bool:
		requests.append(command.duplicate(true))
		if during_submit.is_valid(): during_submit.call()
		if synchronous_ack: control_received.emit(result(command, true))
		return allow_submit
	func revoke(owner: String, reason: String) -> void:
		revocations.append({"owner_epoch": owner, "reason": reason})
	func state(sequence: int, ttl: int = 10000) -> Dictionary:
		return {"schema": "plyra.mobile.system-status", "version": 1, "owner_epoch": epoch, "sequence": sequence,
			"valid_for_ms": ttl, "capabilities": {"battery": {"read": true, "write": false}, "network": {"read": true, "write": true},
				"brightness": {"read": true, "write": true}, "volume": {"read": true, "write": true}},
			"values": {"battery": {"percent": 73.5, "charging": true}, "network": {"enabled": true, "connected": true, "label": "Fixture Wi-Fi"},
				"brightness": {"percent": 40}, "volume": {"percent": 60, "muted": false}}}
	func result(command: Dictionary, ok: bool, reason: String = "") -> Dictionary:
		return {"schema": "plyra.mobile.system-control-result", "version": command.version, "owner_epoch": command.owner_epoch,
			"request_id": command.request_id, "request_sequence": command.request_sequence, "capability": command.capability, "ok": ok, "reason": reason}
	func state_v2(sequence: int) -> Dictionary:
		var event := state(sequence)
		event.version = 2
		event.capabilities.volume.write_mute = true
		event.capabilities.network_selection = {"read": true, "write": true}
		event.capabilities.audio_output = {"read": true, "write": true}
		event.values.network_selection = {"items": [{"id": "wifi-home", "label": "Fixture saved home"}, {"id": "wifi-office", "label": "Fixture saved office"}], "selected": "wifi-home"}
		event.values.audio_output = {"items": [{"id": "speaker", "label": "Fixture speaker"}, {"id": "headset", "label": "Fixture headset"}], "selected": "speaker"}
		return event

func _initialize() -> void:
	if "--verify" not in OS.get_cmdline_user_args(): quit(2); return
	run.call_deferred()

func check(name: String, condition: bool) -> void:
	checks.append({"name": name, "passed": condition})
	if not condition: failures += 1

func context() -> Dictionary:
	var time: Array[int] = [1000]
	var model := Model.new(func() -> int: return time[0])
	var provider := LocalFixture.new()
	return {"model": model, "provider": provider, "time": time}

func ready(pair: Dictionary, ttl: int = 10000) -> void:
	check("fixture_trusted_local_attach_%d" % checks.size(), pair.model.attach(pair.provider))
	check("fixture_fresh_status_%d" % checks.size(), pair.model.receive_status(pair.provider.state(1, ttl)))

func run() -> void:
	var pair := context()
	var model: RefCounted = pair.model
	var provider: RefCounted = pair.provider
	var empty: Dictionary = model.snapshot()
	check("without_provider_unknown_no_fake_values", empty.status == "unavailable" and empty.values.is_empty() and empty.capabilities.is_empty() and empty.pending.is_empty())
	check("metadata_object_cannot_attach", not model.attach(RefCounted.new()))
	check("default_provider_performs_no_io_or_authority", not model.attach(BaseProvider.new()) and model.snapshot().values.is_empty())
	ready(pair)
	var fresh: Dictionary = model.snapshot()
	check("fresh_four_capabilities_actual_fixture_values", fresh.status == "ready" and fresh.sequence == 1 and fresh.values.battery.percent == 73.5 and fresh.capabilities.battery.write == false)
	fresh.values.battery.percent = 0; fresh.capabilities.volume.write = false
	check("snapshot_copies_do_not_mutate_authority", model.snapshot().values.battery.percent == 73.5 and model.snapshot().capabilities.volume.write)
	check("battery_and_unknown_controls_refused", not model.request("battery", 90).accepted and not model.request("bluetooth", true).accepted and provider.requests.is_empty())
	for value: Variant in [-1, 101, NAN, INF, true, "50", {"percent": 50}]:
		check("finite_percentage_control_%d" % checks.size(), not model.request("volume", value).accepted)
	check("wifi_boolean_control_only", not model.request("network", 1).accepted and provider.requests.is_empty())
	var stable: Dictionary = model.snapshot()
	var invalid: Array[Dictionary] = []
	var extra: Dictionary = provider.state(2); extra["unknown"] = true; invalid.append(extra)
	var version: Dictionary = provider.state(2); version.version = Model.LATEST_VERSION + 1; invalid.append(version)
	var ttl: Dictionary = provider.state(2); ttl.valid_for_ms = 30001; invalid.append(ttl)
	var extra_cap: Dictionary = provider.state(2); extra_cap.capabilities.bluetooth = {"read": true, "write": true}; invalid.append(extra_cap)
	var missing: Dictionary = provider.state(2); missing.values.erase("battery"); invalid.append(missing)
	var battery_write: Dictionary = provider.state(2); battery_write.capabilities.battery.write = true; invalid.append(battery_write)
	var unknown_nested: Dictionary = provider.state(2); unknown_nested.values.volume.extra = true; invalid.append(unknown_nested)
	var nonfinite: Dictionary = provider.state(2); nonfinite.values.brightness.percent = NAN; invalid.append(nonfinite)
	var hostile_label: Dictionary = provider.state(2); hostile_label.values.network.label = "bad\nlabel"; invalid.append(hostile_label)
	var control_label: Dictionary = provider.state(2); control_label.values.network.label = "bad" + String.chr(1) + "label"; invalid.append(control_label)
	var bidi_label: Dictionary = provider.state(2); bidi_label.values.network.label = String.chr(0x202e) + "label"; invalid.append(bidi_label)
	var long_label: Dictionary = provider.state(2); long_label.values.network.label = "界".repeat(65); invalid.append(long_label)
	var duplicate: Dictionary = provider.state(1); invalid.append(duplicate)
	var other_epoch: Dictionary = provider.state(2); other_epoch.owner_epoch = "a".repeat(32); invalid.append(other_epoch)
	for event: Dictionary in invalid:
		check("atomic_rejected_snapshot_%d" % checks.size(), not model.receive_status(event) and model.snapshot() == stable)
	var request: Dictionary = model.request("brightness", 80)
	check("request_pending_does_not_change_observed_values", request.accepted and request.status == "pending" and model.snapshot().values.brightness.percent == 40 and model.snapshot().pending.brightness == request.request_id)
	check("one_pending_per_capability", not model.request("brightness", 20).accepted and provider.requests.size() == 1)
	var command: Dictionary = provider.requests.back()
	var result: Dictionary = provider.result(command, true)
	var wrong: Dictionary = result.duplicate(true); wrong.request_id += 1
	check("wrong_id_cannot_complete_pending", not model.control_result(wrong) and model.snapshot().pending.has("brightness"))
	wrong = result.duplicate(true); wrong.request_sequence += 1
	check("wrong_origin_sequence_cannot_complete_pending", not model.control_result(wrong))
	wrong = result.duplicate(true); wrong["percent"] = 80
	check("ack_cannot_carry_value_or_unknown_key", not model.control_result(wrong))
	check("confirmed_ack_still_keeps_observed_value", model.control_result(result) and model.snapshot().controls.brightness.status == "confirmed" and model.snapshot().values.brightness.percent == 40)
	check("duplicate_ack_cannot_recomplete", not model.control_result(result))
	var update: Dictionary = provider.state(2); update.values.brightness.percent = 78
	check("new_snapshot_is_only_value_authority", model.receive_status(update) and model.snapshot().values.brightness.percent == 78)
	request = model.request("volume", 25); command = provider.requests.back()
	check("adapter_rejection_retains_observed_values", model.control_result(provider.result(command, false, "permission_denied")) and model.snapshot().values.volume.percent == 60 and model.snapshot().controls.volume.reason == "permission_denied")
	provider.allow_submit = false
	request = model.request("network", false)
	check("failed_submission_not_a_local_toggle", not request.accepted and request.status == "rejected" and model.snapshot().values.network.enabled and model.snapshot().pending.is_empty())
	provider.allow_submit = true; provider.synchronous_ack = true
	request = model.request("volume", 20)
	check("synchronous_ack_is_serialized_without_optimistic_state", request.accepted and request.status == "confirmed" and model.snapshot().values.volume.percent == 60 and model.snapshot().pending.is_empty())
	provider.synchronous_ack = false
	request = model.request("brightness", 10); command = provider.requests.back()
	update = provider.state(3); update.capabilities.brightness.write = false
	check("capability_withdrawal_retires_old_control", model.receive_status(update) and not model.snapshot().pending.has("brightness") and model.snapshot().controls.brightness.reason == "unsupported")
	update = provider.state(4)
	check("capability_restore_does_not_restore_old_request", model.receive_status(update) and not model.control_result(provider.result(command, true)))
	var reentry: Array = []
	provider.during_submit = func() -> void:
		reentry.append(model.request("volume", 10).reason)
		reentry.append(model.attach(LocalFixture.new()))
		reentry.append(model.detach())
	request = model.request("network", false)
	check("submit_reentry_cannot_change_owner_or_send_second_control", request.accepted and reentry == ["busy", false, false] and model.snapshot().pending.has("network"))
	provider.during_submit = Callable()
	var prior_epoch: String = model.snapshot().owner_epoch
	command = provider.requests.back()
	check("disconnect_clears_values_and_pending", model.detach() and model.snapshot().status == "disconnected" and model.snapshot().values.is_empty() and model.snapshot().pending.is_empty())
	check("old_result_after_detach_is_inert", not model.control_result(provider.result(command, true)))
	check("reattach_rotates_epoch", model.attach(provider) and model.snapshot().owner_epoch != prior_epoch)
	check("old_epoch_cannot_supply_new_state", not model.receive_status(update))
	check("fresh_new_epoch_can_recover", model.receive_status(provider.state(1)))
	var changed_attempt: Array = []
	var on_change: Callable = func() -> void:
		changed_attempt.append(model.request("brightness", 10).reason)
		changed_attempt.append(model.detach())
	model.changed.connect(on_change)
	provider.status_received.emit(provider.state(2))
	model.changed.disconnect(on_change)
	check("changed_observer_write_reentry_refused", changed_attempt == ["busy", false] and model.snapshot().status == "ready")
	pair.time[0] = 999
	check("clock_reversal_rejects_mutating_operation", not model.tick() and not model.receive_status(provider.state(3)))
	pair.time[0] = 1000
	model.detach()
	var expiry := context(); ready(expiry, 200)
	var exp_model: RefCounted = expiry.model
	var exp_provider: RefCounted = expiry.provider
	request = exp_model.request("brightness", 90); command = exp_provider.requests.back()
	expiry.time[0] = 1200
	check("expiry_exact_boundary_hides_values_without_tick", exp_model.snapshot().status == "stale" and exp_model.snapshot().values.is_empty() and exp_model.snapshot().pending.is_empty() and exp_model.snapshot().controls.brightness.reason == "expired")
	check("late_ack_after_ttl_refused", not exp_model.control_result(exp_provider.result(command, true)))
	update = exp_provider.state(2)
	check("refresh_cannot_revive_old_expired_request", exp_model.receive_status(update) and exp_model.snapshot().controls.brightness.reason == "expired" and not exp_model.control_result(exp_provider.result(command, true)))
	exp_model.detach()
	var timeout := context(); ready(timeout, 10000)
	request = timeout.model.request("volume", 80)
	timeout.time[0] = 6000
	check("request_timeout_does_not_erase_fresh_observed_state", timeout.model.tick() and timeout.model.snapshot().status == "ready" and timeout.model.snapshot().controls.volume.reason == "timeout" and timeout.model.snapshot().values.volume.percent == 60)
	timeout.model.detach()
	var synchronous := context(); synchronous.provider.begin_status = true
	check("synchronous_initial_snapshot_is_committed_after_attach", synchronous.model.attach(synchronous.provider) and synchronous.model.snapshot().status == "ready")
	synchronous.model.detach()
	var failed := context(); failed.provider.begin_status = true; failed.provider.allow_begin = false
	check("failed_begin_cannot_promote_queued_state", not failed.model.attach(failed.provider) and failed.model.snapshot().status == "unavailable" and failed.model.snapshot().values.is_empty())
	var flood := context(); flood.provider.burst_on_begin = true
	check("bounded_event_overflow_revokes_authority", not flood.model.attach(flood.provider) and flood.model.snapshot().status == "disconnected" and flood.model.snapshot().values.is_empty() and not flood.provider.revocations.is_empty())
	run_v2()
	print("MOBILE_SYSTEM_CHROME_MODEL " + JSON.stringify({"suite": "system_chrome_model_test", "checks": checks, "failures": failures, "passed": failures == 0, "device_io": false, "renderer": false, "trusted_local_fixture": true}))
	quit(0 if failures == 0 else 1)

func run_v2() -> void:
	var pair := context()
	var model: RefCounted = pair.model
	var provider: RefCounted = pair.provider
	check("v2_attach_still_requires_trusted_local_adapter", model.attach(provider))
	var initial: Dictionary = provider.state_v2(1)
	var initial_accepted: bool = model.receive_status(initial)
	check("v2_six_capabilities_and_selected_targets", initial_accepted and model.snapshot().protocol_version == 2 and model.snapshot().values.audio_output.selected == "speaker")
	if not initial_accepted:
		var diagnostics: Dictionary = {"full_schema": Model._status_valid(initial), "version": initial.version,
			"sequence": initial.sequence, "ttl": initial.valid_for_ms, "capability_count": initial.capabilities.size(),
			"value_count": initial.values.size(), "epoch_matches": initial.owner_epoch == model.snapshot().owner_epoch,
			"clock": pair.time[0], "now": model._now(), "last_time": model._last_time, "model_sequence": model._sequence,
			"mutating": model._mutating, "provider_matches": model._provider == provider}
		var key_types: Array[Dictionary] = []
		for key: Variant in initial.capabilities: key_types.append({"key": str(key), "type": typeof(key)})
		diagnostics["key_types"] = key_types
		for capability: String in initial.capabilities:
			diagnostics[capability] = {"flags": Model._flags_valid(capability, initial.capabilities[capability], 2), "value": Model._value_valid(capability, initial.values[capability])}
		checks.back()["schema_diagnostics"] = diagnostics
		return
	var fresh: Dictionary = model.snapshot()
	fresh.values.network_selection.items[0].id = "spoof"
	check("v2_nested_selection_snapshot_is_detached", model.snapshot().values.network_selection.items[0].id == "wifi-home")
	var stable: Dictionary = model.snapshot()
	var invalid: Array[Dictionary] = []
	var extra: Dictionary = provider.state_v2(2); extra.values.network_selection.items[0].password = "not-a-credential-interface"; invalid.append(extra)
	extra = provider.state_v2(2); extra.values.audio_output.items[0].path = "/dev/not-an-authority"; invalid.append(extra)
	extra = provider.state_v2(2); extra.capabilities.network_selection.write_mute = true; invalid.append(extra)
	extra = provider.state_v2(2); extra.values.network_selection.selected = "missing"; invalid.append(extra)
	extra = provider.state_v2(2); extra.values.audio_output.items[1].id = "speaker"; invalid.append(extra)
	extra = provider.state_v2(2); extra.values.network_selection.items[0].id = "invalid/command"; invalid.append(extra)
	extra = provider.state_v2(2); extra.values.audio_output.items[0].label = String.chr(0x202e) + "device"; invalid.append(extra)
	extra = provider.state_v2(2); extra.values.volume.muted = 1; invalid.append(extra)
	extra = provider.state_v2(2); extra.capabilities.volume.write_mute = "yes"; invalid.append(extra)
	extra = provider.state_v2(2); extra.values.network_selection.items = []
	for index in range(17): extra.values.network_selection.items.append({"id": "id%d" % index, "label": "Item %d" % index})
	extra.values.network_selection.selected = ""; invalid.append(extra)
	extra = provider.state_v2(2); extra.values.audio_output.items = []
	for index in range(9): extra.values.audio_output.items.append({"id": "id%d" % index, "label": "Item %d" % index})
	extra.values.audio_output.selected = ""; invalid.append(extra)
	extra = provider.state(2); extra.capabilities.volume.write_mute = true; invalid.append(extra)
	for event: Dictionary in invalid:
		check("v2_invalid_metadata_is_atomic_%d" % checks.size(), not model.receive_status(event) and model.snapshot() == stable)
	check("v2_selector_only_accepts_existing_opaque_id", not model.request("network_selection", "unlisted").accepted and not model.request("audio_output", {"id": "speaker"}).accepted and provider.requests.is_empty())
	var request: Dictionary = model.request("volume", {"muted": true})
	var command: Dictionary = provider.requests.back()
	check("v2_mute_pending_never_changes_observed_flag", request.accepted and command.version == 2 and command.value == {"muted": true} and not model.snapshot().values.volume.muted)
	var result: Dictionary = provider.result(command, true)
	var wrong: Dictionary = result.duplicate(true); wrong.version = 1
	check("v2_result_cannot_downgrade_pending_protocol", not model.control_result(wrong) and model.snapshot().pending.has("volume"))
	check("v2_mute_ack_does_not_invent_device_state", model.control_result(result) and not model.snapshot().values.volume.muted)
	var update: Dictionary = provider.state_v2(2); update.values.volume.muted = true
	check("v2_only_fresh_snapshot_displays_actual_mute", model.receive_status(update) and model.snapshot().values.volume.muted)
	request = model.request("network_selection", "wifi-office"); command = provider.requests.back()
	check("v2_select_pending_preserves_actual_selected_target", request.accepted and command.value == "wifi-office" and model.snapshot().values.network_selection.selected == "wifi-home")
	check("v2_select_rejection_is_specific_and_preserves_readback", model.control_result(provider.result(command, false, "permission_denied")) and model.snapshot().controls.network_selection.reason == "permission_denied" and model.snapshot().values.network_selection.selected == "wifi-home")
	request = model.request("audio_output", "headset"); command = provider.requests.back()
	update = provider.state_v2(3); update.values.audio_output.items.remove_at(1)
	check("v2_removed_target_retires_original_request", model.receive_status(update) and not model.snapshot().pending.has("audio_output") and model.snapshot().controls.audio_output.reason == "unsupported" and not model.control_result(provider.result(command, true)))
	update = provider.state_v2(4); update.capabilities.volume.write = false
	check("v2_mute_permission_independent_of_percent_write", model.receive_status(update) and not model.request("volume", 20).accepted and model.request("volume", {"muted": false}).accepted)
	command = provider.requests.back()
	update = provider.state_v2(5); update.capabilities.volume.write_mute = false
	check("v2_mute_permission_withdrawal_retires_request", model.receive_status(update) and not model.snapshot().pending.has("volume") and not model.control_result(provider.result(command, true)))
	update = provider.state_v2(6); update.capabilities.volume.erase("write_mute")
	check("v2_optional_mute_flag_omitted_is_readonly_for_mute", model.receive_status(update) and not model.request("volume", {"muted": true}).accepted and model.request("volume", 20).accepted)
	command = provider.requests.back()
	check("v2_protocol_change_retires_old_request", model.receive_status(provider.state(7)) and model.snapshot().protocol_version == 1 and not model.control_result(provider.result(command, true)))
	request = model.request("brightness", 70); command = provider.requests.back()
	check("legacy_request_and_ack_still_use_v1_after_v2", request.accepted and command.version == 1 and model.control_result(provider.result(command, true)) and model.snapshot().values.brightness.percent == 40)
	model.detach()

# FVPROV1 20965 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiM2U4NDM4MDkyMjA2NzEwNmNlZTliZmQyNWFhYjIzODYzMjBmMThjZThiZjBlNzk3NGQyMzEzNzAyNjI0ZTJlIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC90ZXN0cy9zeXN0ZW1fY2hyb21lX21vZGVsX3Rlc3QuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI0ZTNkODA4YmMxZGRjYmU3ZGExMmZkMDI3MzJjNTI4YTNhZTUxOGZhNDY3YWM0YjUxNDRiZWM4ZGI5N2MzMDY2N2NlZDE5MjIxMTRhZjBhNTY2NTY2ZDhhMjE4MDkyMWE2NTI5MzNjZDAyZDI2NDU3MjcxNjdmMWJkYjFmZTQwZiJ9XX1d FVPROV1-END

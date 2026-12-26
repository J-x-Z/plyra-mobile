# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Bounded system-status leases for trusted local adapters. No OS I/O here.
## Only fresh status snapshots update values; a control ACK never invents state.
const Provider = preload("res://scripts/platform/system_status_provider.gd")
const VERSION := 1
const LATEST_VERSION := 3
const CAPABILITIES := ["battery", "network", "brightness", "volume"]
const CAPABILITIES_V2 := ["battery", "network", "brightness", "volume", "network_selection", "audio_output"]
const CAPABILITIES_V3 := CAPABILITIES_V2 + ["bluetooth", "bluetooth_devices", "wifi_nearby"]
const REASONS := ["disconnected", "provider_replaced", "expired", "timeout", "unsupported", "permission_denied", "busy", "invalid", "backend_error", "event_overflow", "canceled"]
const MAX_SEQUENCE := 2147483647
const MAX_TIME := 9007199254700000
const MAX_EVENTS := 16
const REQUEST_TIMEOUT_MS := 5000
signal changed()
var _provider: RefCounted
var _clock: Callable
var _epoch := ""
var _status := "unavailable"
var _sequence := 0
var _version := VERSION
var _expires_ms := 0
var _last_time := 0
var _capabilities: Dictionary = {}
var _values: Dictionary = {}
var _pending: Dictionary = {}
var _controls: Dictionary = {}
var _next_request := 1
var _events: Array[Dictionary] = []
var _mutating := false
var _draining := false
var _overflow := false

func _init(clock := Callable()) -> void:
	_clock = clock

static func _main_thread() -> bool:
	return OS.get_thread_caller_id() == OS.get_main_thread_id()

static func _exact(value: Variant, keys: Array) -> bool:
	if not value is Dictionary or value.size() != keys.size(): return false
	for key: Variant in keys:
		if not value.has(key): return false
	return true

static func _integer(value: Variant, low: int, high: int) -> bool:
	return value is int and value >= low and value <= high

static func _percent(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and float(value) >= 0 and float(value) <= 100

static func _epoch_valid(value: Variant) -> bool:
	if not value is String or value.length() != 32: return false
	for character: String in value:
		if not character in "0123456789abcdef": return false
	return true

static func _token(value: Variant, allow_empty: bool = false) -> bool:
	if not value is String or value.length() > 64: return false
	if value.is_empty(): return allow_empty
	for character: String in value:
		if not character in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._:-": return false
	return true

static func _selection_valid(value: Variant, maximum: int) -> bool:
	if not _exact(value, ["items", "selected"]) or not value.items is Array or value.items.size() > maximum or not _token(value.selected, true): return false
	var ids: Array[String] = []
	for item: Variant in value.items:
		if not _exact(item, ["id", "label"]) or not _token(item.id) or not _label(item.label) or item.label.is_empty() or item.id in ids: return false
		ids.append(item.id)
	return value.selected.is_empty() or value.selected in ids

static func _label(value: Variant) -> bool:
	if not value is String or value.length() > 64: return false
	for index in range(value.length()):
		var scalar: int = value.unicode_at(index)
		# Refuse NUL/control and directional overrides before UTF-8 decoding can
		# itself report a diagnostic for an already invalid adapter string.
		if scalar < 32 or scalar == 127 or scalar > 0x10ffff or scalar in range(0xd800, 0xe000) or scalar in range(0x202a, 0x202f) or scalar in range(0x2066, 0x206a): return false
	var utf8: PackedByteArray = value.to_utf8_buffer()
	return utf8.size() <= 256 and utf8.get_string_from_utf8() == value

static func _allowed(version: int) -> Array:
	return CAPABILITIES if version == VERSION else (CAPABILITIES_V2 if version == 2 else CAPABILITIES_V3)

static func _observations_valid(value: Variant, wifi: bool) -> bool:
	var key := "temporary" if wifi else "scan"
	if not _exact(value, ["items", key]) or not value[key] is bool or not value.items is Array or value.items.size() > 16: return false
	var ids := {}
	for item: Variant in value.items:
		var fields := ["id", "label", "security", "signal"] if wifi else ["id", "label", "paired", "connected"]
		if not _exact(item, fields) or not _token(item.id) or ids.has(item.id) or not _label(item.label) or item.label.is_empty(): return false
		ids[item.id] = true
		if wifi:
			if not item.security in ["open", "psk", "sae", "other"] or not _percent(item["signal"]): return false
		elif not item.paired is bool or not item.connected is bool: return false
	return true

static func _value_valid(capability: String, value: Variant) -> bool:
	match capability:
		"battery": return _exact(value, ["percent", "charging"]) and _percent(value.percent) and value.charging is bool
		"network": return _exact(value, ["enabled", "connected", "label"]) and value.enabled is bool and value.connected is bool and _label(value.label)
		"brightness": return _exact(value, ["percent"]) and _percent(value.percent)
		"volume": return _exact(value, ["percent", "muted"]) and _percent(value.percent) and value.muted is bool
		"bluetooth": return _exact(value, ["available", "connected", "enabled", "label"]) and value.available is bool and value.connected is bool and value.enabled is bool and _label(value.label) and (value.available or not value.enabled) and (value.enabled or not value.connected)
		"bluetooth_devices", "wifi_nearby": return _observations_valid(value, capability == "wifi_nearby")
		"network_selection": return _selection_valid(value, 16)
		"audio_output": return _selection_valid(value, 8)
	return false

static func _flags_valid(capability: String, flags: Variant, version: int) -> bool:
	# Do not mutate a folded literal key array while walking sibling capabilities.
	# The optional volume flag must not change the next selector's exact schema.
	var mute_flag: bool = version >= 2 and capability == "volume" and flags is Dictionary and flags.has("write_mute")
	if not _exact(flags, ["read", "write", "write_mute"] if mute_flag else ["read", "write"]): return false
	if not flags.read is bool or not flags.read or not flags.write is bool: return false
	if capability == "battery" and flags.write: return false
	return not flags.has("write_mute") or flags.write_mute is bool

static func _status_valid(event: Variant) -> bool:
	if not _exact(event, ["schema", "version", "owner_epoch", "sequence", "valid_for_ms", "capabilities", "values"]): return false
	if event.schema != "plyra.mobile.system-status" or not _integer(event.version, VERSION, LATEST_VERSION) or not _epoch_valid(event.owner_epoch) or not _integer(event.sequence, 1, MAX_SEQUENCE) or not _integer(event.valid_for_ms, 100, 30000): return false
	var allowed: Array = _allowed(event.version)
	if not event.capabilities is Dictionary or event.capabilities.size() > allowed.size() or not event.values is Dictionary or event.values.size() != event.capabilities.size(): return false
	for key: Variant in event.capabilities:
		# GDScript's dictionary-dot insertion produces StringName keys. Native
		# trusted adapters and decoded JSON share the same known capability names.
		if not (key is String or key is StringName): return false
		var capability: String = str(key)
		if not capability in allowed or not event.values.has(capability): return false
		var flags: Variant = event.capabilities[capability]
		if not _flags_valid(capability, flags, int(event.version)): return false
		if not _value_valid(capability, event.values[capability]): return false
	return true

static func _result_valid(event: Variant) -> bool:
	if not _exact(event, ["schema", "version", "owner_epoch", "request_id", "request_sequence", "capability", "ok", "reason"]): return false
	if event.schema != "plyra.mobile.system-control-result" or not _integer(event.version, VERSION, LATEST_VERSION) or not _epoch_valid(event.owner_epoch) or not _integer(event.request_id, 1, MAX_SEQUENCE) or not _integer(event.request_sequence, 1, MAX_SEQUENCE) or not event.capability is String or not event.capability in _allowed(event.version) or not event.ok is bool or not event.reason is String: return false
	return event.reason == "" if event.ok else event.reason in REASONS

func _now(supplied: int = -1) -> int:
	var value: Variant = supplied
	if supplied == -1: value = _clock.call() if _clock.is_valid() else Time.get_ticks_msec()
	if not _integer(value, 0, MAX_TIME) or int(value) < _last_time: return -1
	return int(value)

func _disconnect(candidate: RefCounted, epoch: String) -> void:
	if candidate == null or not is_instance_valid(candidate): return
	for pair in [[candidate.status_received, _on_status.bind(candidate, epoch)], [candidate.control_received, _on_control.bind(candidate, epoch)], [candidate.disconnected, _on_disconnected.bind(candidate, epoch)]]:
		if pair[0].is_connected(pair[1]): pair[0].disconnect(pair[1])

func _complete(capability: String, status: String, reason: String) -> void:
	if not _pending.has(capability): return
	var item: Dictionary = _pending[capability]
	_pending.erase(capability)
	_controls[capability] = {"request_id": item.request.request_id, "status": status, "reason": reason}

func _retire(reason: String, next_status: String) -> void:
	var previous := _provider
	var old_epoch := _epoch
	# Revoke ownership before callbacks. Late results cannot regain this session.
	_provider = null; _epoch = ""; _status = next_status
	_sequence = 0; _version = VERSION; _expires_ms = 0; _capabilities.clear(); _values.clear(); _events.clear()
	for capability: String in _pending.keys(): _complete(capability, "rejected", reason)
	_disconnect(previous, old_epoch)
	if previous != null and is_instance_valid(previous): previous.revoke(old_epoch, reason)

func _notify() -> void:
	_mutating = true
	changed.emit()
	_mutating = false

func _done(notify: bool = true) -> void:
	_mutating = false
	if notify: _notify()
	_drain()

func attach(candidate: RefCounted, now_ms: int = -1) -> bool:
	if not _main_thread() or _mutating or not candidate is Provider or candidate == _provider: return false
	var now := _now(now_ms)
	if now < 0: return false
	var next_epoch: String = Crypto.new().generate_random_bytes(16).hex_encode()
	if not _epoch_valid(next_epoch): return false
	_mutating = true; _last_time = now
	_retire("provider_replaced", "waiting")
	_controls.clear(); _overflow = false
	_provider = candidate; _epoch = next_epoch
	candidate.status_received.connect(_on_status.bind(candidate, next_epoch))
	candidate.control_received.connect(_on_control.bind(candidate, next_epoch))
	candidate.disconnected.connect(_on_disconnected.bind(candidate, next_epoch))
	var accepted: Variant = candidate.begin(next_epoch)
	if not accepted is bool or not accepted: _retire("unsupported", "unavailable")
	_done()
	return accepted is bool and accepted and _provider == candidate

func detach(reason: String = "disconnected") -> bool:
	if not _main_thread() or _mutating: return false
	_mutating = true
	_retire(reason if reason in REASONS else "disconnected", "disconnected")
	_overflow = false
	_done()
	return true

func _queue(kind: String, value: Dictionary, candidate: RefCounted, epoch: String) -> void:
	if not _main_thread() or candidate != _provider or epoch != _epoch: return
	if _events.size() >= MAX_EVENTS: _overflow = true; return
	_events.append({"kind": kind, "value": value.duplicate(true), "candidate": candidate, "epoch": epoch})
	if not _mutating: _drain()

func _on_status(event: Dictionary, candidate: RefCounted, epoch: String) -> void:
	if _status_valid(event): _queue("status", event, candidate, epoch)

func _on_control(event: Dictionary, candidate: RefCounted, epoch: String) -> void:
	if _result_valid(event): _queue("control", event, candidate, epoch)

func _on_disconnected(reason: String, candidate: RefCounted, epoch: String) -> void:
	_queue("disconnect", {"reason": reason if reason in REASONS else "disconnected"}, candidate, epoch)

func _drain() -> void:
	if _mutating or _draining: return
	_draining = true
	var count := 0
	while not _events.is_empty() and count < MAX_EVENTS and not _overflow:
		var queued: Dictionary = _events.pop_front(); count += 1
		if queued.candidate != _provider or queued.epoch != _epoch: continue
		match queued.kind:
			"status": receive_status(queued.value)
			"control": control_result(queued.value)
			"disconnect": detach(queued.value.reason)
	if _overflow or not _events.is_empty():
		_overflow = false; detach("event_overflow")
	_draining = false

func receive_status(event: Variant, now_ms: int = -1) -> bool:
	if not _main_thread() or _mutating or _provider == null or not _status_valid(event): return false
	var now := _now(now_ms)
	if now < 0 or now > MAX_TIME - int(event.valid_for_ms) or event.owner_epoch != _epoch or int(event.sequence) <= _sequence: return false
	_mutating = true; _last_time = now
	# A refresh cannot revive an operation whose original lease already expired.
	_expire(now)
	_sequence = int(event.sequence); _version = int(event.version); _expires_ms = now + int(event.valid_for_ms)
	_capabilities = event.capabilities.duplicate(true); _values = event.values.duplicate(true); _status = "ready"
	for capability: String in _pending.keys():
		var command: Dictionary = _pending[capability].request
		if command.version != _version or not _write_permitted(capability, command.value):
			_complete(capability, "rejected", "unsupported")
		elif capability == "wifi_nearby" and command.value is Dictionary:
			if not _values.wifi_nearby.items.any(func(item): return item.id == command.value.id): _complete(capability, "rejected", "unsupported")
		elif not _request_value_valid(capability, command.value): _complete(capability, "rejected", "unsupported")
	_done()
	return true

func _expire(now: int) -> bool:
	var different := false
	if _status == "ready" and now >= _expires_ms:
		_status = "stale"; _capabilities.clear(); _values.clear(); different = true
		for capability: String in _pending.keys(): _complete(capability, "rejected", "expired")
	for capability: String in _pending.keys():
		if now >= int(_pending[capability].deadline_ms): _complete(capability, "rejected", "timeout"); different = true
	return different

func tick(now_ms: int = -1) -> bool:
	if not _main_thread() or _mutating: return false
	var now := _now(now_ms)
	if now < 0: return false
	_mutating = true; _last_time = now
	var different := _expire(now)
	if _provider != null: _provider.poll(now)
	_done(different)
	return true

static func _request_outcome(accepted: bool, status: String, reason: String, request_id: int = 0) -> Dictionary:
	return {"accepted": accepted, "status": status, "reason": reason, "request_id": request_id}

func _write_permitted(capability: String, value: Variant) -> bool:
	if not _capabilities.has(capability): return false
	var flags: Dictionary = _capabilities[capability]
	if capability == "volume" and value is Dictionary and _version >= 2:
		return flags.get("write_mute", false)
	return flags.write

func _request_value_valid(capability: String, value: Variant) -> bool:
	match capability:
		"network", "bluetooth": return value is bool and (capability != "bluetooth" or _values.bluetooth.available)
		"brightness": return _percent(value)
		"volume": return _percent(value) or (_version >= 2 and _exact(value, ["muted"]) and value.muted is bool)
		"wifi_nearby", "bluetooth_devices":
			if _version < 3 or not _values.has(capability): return false
			var radio: Dictionary = _values[capability]
			var wifi := capability == "wifi_nearby"
			if value is String: return value == "scan" and (wifi or radio.scan)
			if not _exact(value, ["id", "passphrase" if wifi else "action"]) or not _token(value.id): return false
			for item: Dictionary in radio.items:
				if item.id != value.id: continue
				if not wifi:
					return value.action == ("disconnect" if item.connected else "connect" if item.paired else "pair")
				if not value.passphrase is String: return false
				var count: int = value.passphrase.to_utf8_buffer().size()
				return count <= 63 and ((item.security == "open" and count == 0) or (item.security == "psk" and count >= 8) or (item.security == "sae" and count >= 1))
		"network_selection", "audio_output":
			if _version < 2 or not _token(value) or not _values.has(capability): return false
			for item: Dictionary in _values[capability].items:
				if item.id == value: return true
	return false

func request(capability: String, value: Variant, now_ms: int = -1) -> Dictionary:
	if not _main_thread() or _mutating: return _request_outcome(false, "rejected", "busy")
	var now := _now(now_ms)
	if now < 0: return _request_outcome(false, "rejected", "invalid")
	_mutating = true; _last_time = now
	var expired := _expire(now)
	if _provider == null or _status != "ready": _done(expired); return _request_outcome(false, "rejected", "disconnected")
	if not capability in _allowed(_version) or not _write_permitted(capability, value): _done(expired); return _request_outcome(false, "rejected", "unsupported")
	if _pending.has(capability): _done(expired); return _request_outcome(false, "rejected", "busy")
	if not _request_value_valid(capability, value): _done(expired); return _request_outcome(false, "rejected", "invalid")
	if _next_request > MAX_SEQUENCE: _done(expired); return _request_outcome(false, "rejected", "invalid")
	var id := _next_request; _next_request += 1
	var command := {"schema": "plyra.mobile.system-control", "version": _version, "owner_epoch": _epoch,
		"request_id": id, "request_sequence": _sequence, "capability": capability, "value": value}
	# The transient Wi-Fi secret goes straight to the local pipe. The pending
	# table and all observable snapshots contain only its target identifier.
	var tracked := command.duplicate(true)
	if capability == "wifi_nearby" and value is Dictionary: tracked.value = {"id": value.id}
	var timeout := 16000 if capability in ["bluetooth_devices", "network_selection", "wifi_nearby"] else REQUEST_TIMEOUT_MS
	_pending[capability] = {"request": tracked, "deadline_ms": mini(_expires_ms, now + timeout)}
	_controls[capability] = {"request_id": id, "status": "pending", "reason": ""}
	var submitted: Variant = _provider.submit(command.duplicate(true))
	if not submitted is bool or not submitted: _complete(capability, "rejected", "backend_error")
	_done()
	var outcome: Dictionary = _controls.get(capability, {"request_id": id, "status": "rejected", "reason": "disconnected"})
	return _request_outcome(submitted is bool and submitted, outcome.status, outcome.reason, id)

func control_result(event: Variant, now_ms: int = -1) -> bool:
	if not _main_thread() or _mutating or _provider == null or not _result_valid(event): return false
	var now := _now(now_ms)
	if now < 0 or event.owner_epoch != _epoch or not _pending.has(event.capability): return false
	var pending: Dictionary = _pending[event.capability]
	var original: Dictionary = pending.request
	if event.version != original.version or event.request_id != original.request_id or event.request_sequence != original.request_sequence or now >= int(pending.deadline_ms) or _status != "ready" or now >= _expires_ms: return false
	_mutating = true; _last_time = now
	_complete(event.capability, "confirmed" if event.ok else "rejected", event.reason)
	_done()
	return true

func snapshot(now_ms: int = -1) -> Dictionary:
	if not _main_thread(): return {"status": "unavailable", "protocol_version": VERSION, "owner_epoch": "", "sequence": 0, "capabilities": {}, "values": {}, "pending": {}, "controls": {}}
	var now := _now(now_ms)
	var current: bool = now >= 0 and _status == "ready" and now < _expires_ms
	var projected_status := "stale" if _status == "ready" and not current else _status
	var visible_pending: Dictionary = {}
	var visible_controls: Dictionary = _controls.duplicate(true)
	for capability: String in _pending:
		if not current or now >= int(_pending[capability].deadline_ms):
			visible_controls[capability] = {"request_id": int(_pending[capability].request.request_id), "status": "rejected", "reason": "expired" if not current else "timeout"}
	if current:
		for capability: String in _pending:
			if now < int(_pending[capability].deadline_ms): visible_pending[capability] = int(_pending[capability].request.request_id)
	return {"status": projected_status, "protocol_version": _version, "owner_epoch": _epoch, "sequence": _sequence,
		"capabilities": _capabilities.duplicate(true) if current else {}, "values": _values.duplicate(true) if current else {},
		"pending": visible_pending, "controls": visible_controls}

# FVPROV1 20546 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI1ZjY0YzZkMWMyN2ZlMzM3ZTcxZmE1NGU4M2Y4OGE3MjQ5YTIyY2ZhYjJmOTM0YTIxNDFhMjQyYmM0ODllZmMzIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3N5c3RlbV9jaHJvbWVfbW9kZWwuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiIyMjhlN2IxYjMxNGYxMGEzM2Y4OWM2ZTkzMDVmMWI0NGEyNzhmM2E2YTkwOWNjZTdkZGVkMGRiZTA4YjA4ZTA1NmE3MzQzNWMwOGY3NjA4ZTJlZjVjZmUxYjBmZjAwZTI2MGEzMWUwOGI1MzNiOGUwYmI4YTRiODQ0Yjg0MzUwNiJ9XX1d FVPROV1-END

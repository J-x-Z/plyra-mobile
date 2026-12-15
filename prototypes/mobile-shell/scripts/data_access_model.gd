# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Ephemeral local OS-data requests. No file paths, URI execution, persistence,
## device I/O, chat/JSON authority, or automatic insertion into a text field.
## Clipboard results are one-shot signals; the UI must still validate its own
## View/TextSession identity before applying them. Same-process code is trusted.
const Provider = preload("res://scripts/platform/data_access_provider.gd")
const VERSION := 1
const OPERATIONS := ["select_file", "open_file", "open_uri", "clipboard_read", "clipboard_write"]
const REASONS := ["unsupported", "disconnected", "provider_replaced", "permission_denied", "canceled", "expired", "timeout", "busy", "invalid", "limit", "backend_error", "event_overflow"]
const MAX_REQUESTS := 4
const MAX_GRANTS := 16
const MAX_ISSUED_GRANTS := 64
const MAX_EVENTS := 16
const MAX_RESULTS := 16
const MAX_COUNTER := 2147483647
const MAX_TIME := 9007199254700000
const MAX_TEXT := 4096
const REQUEST_TIMEOUT_MS := 10000
const SELECT_TIMEOUT_MS := 120000
const URI_CHARACTERS := "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~:/?#[]@!$&'()*+,;=%"
signal changed()
signal request_completed(event: Dictionary)
var _provider: RefCounted
var _clock: Callable
var _epoch := ""
var _status := "unavailable"
var _capabilities: Dictionary = {}
var _pending: Dictionary = {}
var _grants: Dictionary = {}
var _issued_grants: Array[String] = []
var _results: Array[Dictionary] = []
var _next_request := 1
var _last_time := 0
var _mutating := false
var _draining := false
var _events: Array[Dictionary] = []
var _overflow := false

func _init(clock := Callable()) -> void:
	_clock = clock

static func _main() -> bool:
	return OS.get_thread_caller_id() == OS.get_main_thread_id()

static func _exact(value: Variant, keys: Array) -> bool:
	if not value is Dictionary or value.size() != keys.size(): return false
	for key: Variant in keys:
		if not value.has(key): return false
	return true

static func _integer(value: Variant, minimum: int, maximum: int) -> bool:
	return value is int and value >= minimum and value <= maximum

static func _token(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.length() > 64: return false
	for character: String in value:
		if not character in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._:-": return false
	return true

static func _epoch_valid(value: Variant) -> bool:
	if not value is String or value.length() != 32: return false
	for character: String in value:
		if not character in "0123456789abcdef": return false
	return true

static func _text(value: Variant, maximum: int, multiline: bool = false, empty: bool = false) -> bool:
	if not value is String or value.length() > maximum or (value.is_empty() and not empty): return false
	for index in range(value.length()):
		var scalar: int = value.unicode_at(index)
		if scalar > 0x10ffff or scalar in range(0xd800, 0xe000) or scalar == 127 or scalar in range(0x202a, 0x202f) or scalar in range(0x2066, 0x206a): return false
		if scalar < 32 and not (multiline and scalar in [9, 10, 13]): return false
	var bytes: PackedByteArray = value.to_utf8_buffer()
	return bytes.size() <= maximum * 4 and bytes.get_string_from_utf8() == value

static func _capabilities_valid(value: Variant) -> bool:
	if not _exact(value, ["schema", "version", "operations"]) or not value.schema is String or value.schema != "plyra.mobile.data-access-capabilities" or not _integer(value.version, VERSION, VERSION): return false
	if not value.operations is Dictionary or value.operations.size() > OPERATIONS.size(): return false
	for key: Variant in value.operations:
		if not (key is String or key is StringName) or not str(key) in OPERATIONS or not value.operations[key] is bool: return false
	return true

static func uri_allowed(value: Variant) -> bool:
	# Explicit conservative browser policy: HTTP(S), ASCII DNS/IPv4 or bracketed
	# IPv6, optional numeric port; no userinfo, file/custom schemes or controls.
	if not value is String or value.length() > 2048 or not (value.begins_with("http://") or value.begins_with("https://")): return false
	for index in range(value.length()):
		if not value[index] in URI_CHARACTERS: return false
		if value[index] == "%":
			if index + 2 >= value.length(): return false
			var hex: String = value.substr(index + 1, 2)
			for character: String in hex:
				if not character in "0123456789abcdefABCDEF": return false
			var scalar: int = hex.hex_to_int()
			if scalar < 32 or scalar == 127: return false
	var tail: String = value.substr(value.find("://") + 3)
	var end := tail.length()
	for delimiter: String in ["/", "?", "#"]:
		var at := tail.find(delimiter)
		if at >= 0: end = mini(end, at)
	var authority: String = tail.substr(0, end)
	if authority.is_empty() or authority.contains("@") or authority.contains("%"): return false
	var host := authority
	var port := ""
	if authority.begins_with("["):
		var close := authority.find("]")
		if close < 0: return false
		host = authority.substr(1, close - 1)
		if not host.contains(":") or not host.is_valid_ip_address(): return false
		var suffix := authority.substr(close + 1)
		if not suffix.is_empty():
			if not suffix.begins_with(":"): return false
			port = suffix.substr(1)
			if port.is_empty(): return false
	else:
		if authority.contains(":"):
			if authority.count(":") != 1: return false
			host = authority.get_slice(":", 0); port = authority.get_slice(":", 1)
			if port.is_empty(): return false
		if host.length() > 253: return false
		for label: String in host.split(".", true):
			if label.is_empty() or label.length() > 63 or label.begins_with("-") or label.ends_with("-"): return false
			for character: String in label:
				if not character in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-": return false
	if not port.is_empty():
		if port.length() > 5: return false
		for character: String in port:
			if not character in "0123456789": return false
		if port.to_int() < 1 or port.to_int() > 65535: return false
	return true

static func _payload_valid(operation: String, payload: Variant) -> bool:
	match operation:
		"select_file": return _exact(payload, ["title"]) and _text(payload.title, 64)
		"open_file": return _exact(payload, ["grant_id", "grant_epoch"]) and _token(payload.grant_id) and _epoch_valid(payload.grant_epoch)
		"open_uri": return _exact(payload, ["uri"]) and uri_allowed(payload.uri)
		"clipboard_read": return _exact(payload, [])
		"clipboard_write": return _exact(payload, ["text"]) and _text(payload.text, MAX_TEXT, true, true)
	return false

static func _result_valid(event: Variant) -> bool:
	if not _exact(event, ["schema", "version", "owner_epoch", "request_id", "operation", "ok", "reason", "payload"]): return false
	if not event.schema is String or event.schema != "plyra.mobile.data-access-result" or not _integer(event.version, VERSION, VERSION) or not _epoch_valid(event.owner_epoch) or not _integer(event.request_id, 1, MAX_COUNTER) or not event.operation is String or not event.operation in OPERATIONS or not event.ok is bool or not event.reason is String: return false
	if not event.ok: return event.reason in REASONS and _exact(event.payload, [])
	if not event.reason.is_empty(): return false
	match event.operation:
		"select_file": return _exact(event.payload, ["grant_id", "display_name", "valid_for_ms"]) and _token(event.payload.grant_id) and _text(event.payload.display_name, 128) and not event.payload.display_name.contains("/") and not event.payload.display_name.contains("\\") and _integer(event.payload.valid_for_ms, 100, 60000)
		"clipboard_read": return _exact(event.payload, ["text"]) and _text(event.payload.text, MAX_TEXT, true, true)
	return _exact(event.payload, [])

func _now(supplied: int = -1) -> int:
	var value: Variant = supplied
	if supplied == -1: value = _clock.call() if _clock.is_valid() else Time.get_ticks_msec()
	return int(value) if _integer(value, 0, MAX_TIME) and int(value) >= _last_time else -1

func _disconnect(provider: RefCounted, epoch: String) -> void:
	if provider == null: return
	for pair in [[provider.result_received, _on_result.bind(provider, epoch)], [provider.disconnected, _on_disconnected.bind(provider, epoch)]]:
		if pair[0].is_connected(pair[1]): pair[0].disconnect(pair[1])

func _complete(id: int, status: String, reason: String, payload: Dictionary = {}) -> void:
	if not _pending.has(id): return
	var command: Dictionary = _pending[id].request
	_pending.erase(id)
	_publish_result(command, status, reason, payload)

func _publish_result(command: Dictionary, status: String, reason: String, payload: Dictionary = {}) -> void:
	var metadata := {"request_id": command.request_id, "operation": command.operation, "owner_epoch": command.owner_epoch, "status": status, "reason": reason}
	_results.push_front(metadata.duplicate(true))
	while _results.size() > MAX_RESULTS: _results.pop_back()
	var result: Dictionary = metadata.duplicate(true); result.payload = payload.duplicate(true)
	request_completed.emit(result)

func _retire(reason: String, status: String) -> void:
	var previous := _provider
	var old_epoch := _epoch
	var commands: Array[Dictionary] = []
	for item: Dictionary in _pending.values(): commands.append(item.request)
	# Revoke the entire batch before any observer or provider callback.
	_provider = null; _status = status; _epoch = ""
	_capabilities.clear(); _events.clear(); _pending.clear(); _grants.clear(); _issued_grants.clear()
	for command: Dictionary in commands: _publish_result(command, "rejected", reason)
	_disconnect(previous, old_epoch)
	if previous != null: previous.revoke(old_epoch, reason)

func _done(notify: bool = true) -> void:
	if notify: changed.emit()
	_mutating = false
	_drain()

func attach(candidate: RefCounted, now_ms: int = -1) -> bool:
	if not _main() or _mutating or not candidate is Provider or candidate == _provider: return false
	var now := _now(now_ms)
	if now < 0: return false
	_mutating = true
	var capabilities: Variant = candidate.capabilities()
	if not _capabilities_valid(capabilities): _done(false); return false
	var epoch := Crypto.new().generate_random_bytes(16).hex_encode()
	if not _epoch_valid(epoch): _done(false); return false
	_last_time = now; _retire("provider_replaced", "waiting")
	_results.clear(); _overflow = false
	_provider = candidate; _epoch = epoch; _capabilities = capabilities.operations.duplicate(true)
	candidate.result_received.connect(_on_result.bind(candidate, epoch))
	candidate.disconnected.connect(_on_disconnected.bind(candidate, epoch))
	var begun: Variant = candidate.begin(epoch)
	if not begun is bool or not begun: _retire("unsupported", "unavailable")
	else: _status = "ready"
	_done()
	return begun is bool and begun and _provider == candidate

func detach(reason: String = "disconnected") -> bool:
	if not _main() or _mutating: return false
	_mutating = true; _retire(reason if reason in REASONS else "disconnected", "disconnected"); _overflow = false; _done()
	return true

func _queue(kind: String, value: Dictionary, candidate: RefCounted, epoch: String) -> void:
	if not _main() or candidate != _provider or epoch != _epoch: return
	if _events.size() >= MAX_EVENTS: _overflow = true; return
	_events.append({"kind": kind, "value": value.duplicate(true), "provider": candidate, "epoch": epoch})
	if not _mutating: _drain()

func _on_result(event: Dictionary, candidate: RefCounted, epoch: String) -> void:
	if _result_valid(event): _queue("result", event, candidate, epoch)

func _on_disconnected(reason: String, candidate: RefCounted, epoch: String) -> void:
	_queue("disconnect", {"reason": reason if reason in REASONS else "disconnected"}, candidate, epoch)

func _drain() -> void:
	if _mutating or _draining: return
	_draining = true
	var count := 0
	while not _events.is_empty() and count < MAX_EVENTS and not _overflow:
		var event: Dictionary = _events.pop_front(); count += 1
		if event.provider != _provider or event.epoch != _epoch: continue
		if event.kind == "result": receive_result(event.value)
		else: detach(event.value.reason)
	if _overflow or not _events.is_empty(): _overflow = false; detach("event_overflow")
	_draining = false

func _expire(now: int) -> bool:
	var changed_state := false
	for id: int in _pending.keys():
		if now >= _pending[id].deadline_ms:
			var reason: String = _pending[id].deadline_reason
			_complete(id, "rejected", reason)
			if _provider != null: _provider.cancel(id, _epoch)
			changed_state = true
	for id: String in _grants.keys():
		if now >= _grants[id].expires_ms:
			_grants.erase(id)
			if _provider != null: _provider.release_grant(id, _epoch)
			changed_state = true
	return changed_state

func request(operation: String, payload: Variant, now_ms: int = -1) -> Dictionary:
	if not _main() or _mutating: return {"accepted": false, "status": "rejected", "reason": "busy", "request_id": 0}
	var now := _now(now_ms)
	if now < 0: return {"accepted": false, "status": "rejected", "reason": "invalid", "request_id": 0}
	_mutating = true; _last_time = now
	var expired := _expire(now)
	var reason := ""
	if _provider == null or _status != "ready": reason = "disconnected"
	elif not operation in OPERATIONS or not _capabilities.get(operation, false): reason = "unsupported"
	elif not _payload_valid(operation, payload): reason = "invalid"
	elif _pending.size() >= MAX_REQUESTS or _next_request > MAX_COUNTER: reason = "limit"
	elif operation == "select_file" and (_grants.size() >= MAX_GRANTS or _issued_grants.size() >= MAX_ISSUED_GRANTS): reason = "limit"
	elif operation == "open_file" and (payload.grant_epoch != _epoch or not _grants.has(payload.grant_id)): reason = "permission_denied"
	if not reason.is_empty(): _done(expired); return {"accepted": false, "status": "rejected", "reason": reason, "request_id": 0}
	var timeout: int = SELECT_TIMEOUT_MS if operation == "select_file" else REQUEST_TIMEOUT_MS
	if now > MAX_TIME - timeout: _done(expired); return {"accepted": false, "status": "rejected", "reason": "invalid", "request_id": 0}
	var id := _next_request; _next_request += 1
	var command := {"schema": "plyra.mobile.data-access-request", "version": VERSION, "owner_epoch": _epoch, "request_id": id, "operation": operation, "payload": payload.duplicate(true)}
	var deadline := now + timeout
	var deadline_reason := "timeout"
	if operation == "open_file" and _grants[payload.grant_id].expires_ms < deadline:
		deadline = _grants[payload.grant_id].expires_ms; deadline_reason = "expired"
	_pending[id] = {"request": command, "deadline_ms": deadline, "deadline_reason": deadline_reason}
	var submitted: Variant = _provider.submit(command.duplicate(true))
	if not submitted is bool or not submitted: _complete(id, "rejected", "backend_error")
	_done()
	var result := {"accepted": submitted is bool and submitted, "status": "pending", "reason": "", "request_id": id}
	for item: Dictionary in _results:
		if item.request_id == id: result.status = item.status; result.reason = item.reason; break
	return result

func receive_result(event: Variant, now_ms: int = -1) -> bool:
	if not _main() or _mutating or _provider == null or not _result_valid(event) or event.owner_epoch != _epoch or not _pending.has(event.request_id): return false
	var now := _now(now_ms)
	var pending: Dictionary = _pending[event.request_id]
	if now < 0 or now >= pending.deadline_ms or event.operation != pending.request.operation: return false
	_mutating = true; _last_time = now
	if event.ok and event.operation == "select_file":
		_expire(now)
		if event.payload.grant_id in _issued_grants:
			# Retargeted/reused provider handles cannot inherit old file authority.
			_retire("backend_error", "disconnected"); _done(); return false
		if _grants.size() >= MAX_GRANTS or _issued_grants.size() >= MAX_ISSUED_GRANTS or now > MAX_TIME - event.payload.valid_for_ms:
			_provider.release_grant(event.payload.grant_id, _epoch)
			_complete(event.request_id, "rejected", "limit"); _done(); return false
		_issued_grants.append(event.payload.grant_id)
		_grants[event.payload.grant_id] = {"id": event.payload.grant_id, "display_name": event.payload.display_name, "owner_epoch": _epoch, "expires_ms": now + event.payload.valid_for_ms}
	_complete(event.request_id, "confirmed" if event.ok else "rejected", event.reason, event.payload)
	_done()
	return true

func cancel(request_id: int) -> bool:
	if not _main() or _mutating or not _pending.has(request_id): return false
	_mutating = true; _complete(request_id, "rejected", "canceled")
	if _provider != null: _provider.cancel(request_id, _epoch)
	_done()
	return true

func tick(now_ms: int = -1) -> bool:
	if not _main() or _mutating: return false
	var now := _now(now_ms)
	if now < 0: return false
	_mutating = true; _last_time = now
	var different := _expire(now)
	if _provider != null: _provider.poll(now)
	_done(different)
	return true

func snapshot(now_ms: int = -1) -> Dictionary:
	if not _main(): return {"status": "unavailable", "owner_epoch": "", "capabilities": {}, "pending": [], "grants": [], "results": []}
	var now := _now(now_ms)
	var pending: Array[Dictionary] = []
	var grants: Array[Dictionary] = []
	if now >= 0:
		for id: int in _pending:
			if now < _pending[id].deadline_ms: pending.append({"request_id": id, "operation": _pending[id].request.operation, "deadline_ms": _pending[id].deadline_ms})
		for grant: Dictionary in _grants.values():
			if now < grant.expires_ms: grants.append(grant.duplicate(true))
	return {"status": _status if now >= 0 else "unavailable", "owner_epoch": _epoch, "capabilities": _capabilities.duplicate(true) if now >= 0 else {}, "pending": pending, "grants": grants, "results": _results.duplicate(true)}

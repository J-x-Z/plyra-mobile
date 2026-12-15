# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Trusted local notification cache, not a DBus server or persisted OS history.
## Sources/actions are display metadata. A trusted Host separately authorizes
## action_requested; notification text never becomes executable or authority.
const MAX_ITEMS := 32
const MAX_ACTIONS := 3
const MAX_COUNTER := 2147483647
const MAX_TIMESTAMP_MS := 253402300799999
const PRIVACY := ["public", "private", "secret"]
signal changed()
signal action_requested(event: Dictionary)
var _items: Array[Dictionary] = []
var _next_id := 1
var _epoch := ""
var _active := true
var _locked := false
var _mutating := false
var _clock: Callable

func _init(clock := Callable()) -> void:
	_clock = clock
	_rotate_epoch()

static func _main() -> bool:
	return OS.get_thread_caller_id() == OS.get_main_thread_id()

static func _exact(value: Variant, keys: Array) -> bool:
	if not value is Dictionary or value.size() != keys.size(): return false
	for key: Variant in keys:
		if not value.has(key): return false
	return true

static func _integer(value: Variant, minimum: int, maximum: int) -> bool:
	return value is int and value >= minimum and value <= maximum

static func _token(value: Variant, maximum: int = 64) -> bool:
	if not value is String or value.is_empty() or value.length() > maximum: return false
	for character: String in value:
		if not character in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._:-": return false
	return true

static func _text(value: Variant, maximum: int, multiline: bool = false, empty: bool = false) -> bool:
	if not value is String or value.length() > maximum or (value.is_empty() and not empty): return false
	for index in range(value.length()):
		var scalar: int = value.unicode_at(index)
		if scalar > 0x10ffff or scalar in range(0xd800, 0xe000) or scalar == 127 or scalar in range(0x202a, 0x202f) or scalar in range(0x2066, 0x206a): return false
		if scalar < 32 and not (multiline and scalar in [9, 10]): return false
	var bytes: PackedByteArray = value.to_utf8_buffer()
	return bytes.size() <= maximum * 4 and bytes.get_string_from_utf8() == value

static func _valid(record: Variant) -> bool:
	if not _exact(record, ["source", "title", "body", "timestamp_ms", "replaces_id", "actions", "urgency", "privacy"]): return false
	if not _exact(record.source, ["id", "name"]) or not _token(record.source.id) or not _text(record.source.name, 64): return false
	if not _text(record.title, 64) or not _text(record.body, 512, true, true): return false
	if not _integer(record.timestamp_ms, 0, MAX_TIMESTAMP_MS) or not _integer(record.replaces_id, 0, MAX_COUNTER): return false
	if not _integer(record.urgency, 0, 2) or not record.privacy is String or not record.privacy in PRIVACY: return false
	if not record.actions is Array or record.actions.size() > MAX_ACTIONS: return false
	var ids: Array[String] = []
	for action: Variant in record.actions:
		if not _exact(action, ["id", "label"]) or not _token(action.id, 32) or not _text(action.label, 48) or action.id in ids: return false
		ids.append(action.id)
	return true

func _rotate_epoch() -> void:
	_epoch = Crypto.new().generate_random_bytes(16).hex_encode()
	if _epoch.length() != 32: _active = false; _epoch = ""

func _finish() -> void:
	# Observers receive a stable read projection, but cannot reenter mutation.
	changed.emit()
	_mutating = false

func _index(id: int) -> int:
	for index in range(_items.size()):
		if _items[index].id == id: return index
	return -1

static func _outcome(accepted: bool, reason: String, id: int = 0, revision: int = 0) -> Dictionary:
	return {"accepted": accepted, "reason": reason, "id": id, "revision": revision}

func publish(record: Variant) -> Dictionary:
	if not _main() or _mutating: return _outcome(false, "busy")
	if _epoch.is_empty() or not _valid(record): return _outcome(false, "invalid")
	var index := -1
	var id: int = record.replaces_id
	var revision := 1
	if id != 0:
		index = _index(id)
		if index < 0: return _outcome(false, "not_found")
		if _items[index].source.id != record.source.id: return _outcome(false, "source_mismatch")
		if _items[index].revision >= MAX_COUNTER: return _outcome(false, "limit")
		revision = int(_items[index].revision) + 1
	else:
		if _next_id > MAX_COUNTER: return _outcome(false, "limit")
		id = _next_id
	_mutating = true
	var item: Dictionary = record.duplicate(true)
	item.erase("replaces_id")
	item.id = id; item.revision = revision
	if index >= 0: _items.remove_at(index)
	else: _next_id += 1
	_items.push_front(item)
	while _items.size() > MAX_ITEMS: _items.pop_back()
	_finish()
	return _outcome(true, "", id, revision)

func post_local_notice(title: String, body: String) -> bool:
	# Preserve the former simple notice's strict single-line title/body rules.
	if not _main() or _mutating or not _text(title, 64) or not _text(body, 512): return false
	if not _items.is_empty() and _items[0].source.id == "plyra" and _items[0].title == title and _items[0].body == body: return true
	var timestamp: Variant = _clock.call() if _clock.is_valid() else int(Time.get_unix_time_from_system() * 1000)
	if not _integer(timestamp, 0, MAX_TIMESTAMP_MS): return false
	return publish({"source": {"id": "plyra", "name": "Plyra"}, "title": title, "body": body, "timestamp_ms": timestamp,
		"replaces_id": 0, "actions": [], "urgency": 1, "privacy": "private"}).accepted

func snapshot() -> Dictionary:
	if not _main(): return {"owner_epoch": "", "active": false, "locked": true, "items": []}
	var items: Array[Dictionary] = []
	for record: Dictionary in _items:
		var item: Dictionary = record.duplicate(true)
		item.owner_epoch = _epoch; item.redacted = false
		if not _active or _locked: item.actions = []
		if _locked and item.privacy != "public":
			item.title = "新通知"; item.body = ""; item.redacted = true
			if item.privacy == "secret": item.source = {"id": "", "name": "通知"}
		items.append(item)
	return {"owner_epoch": _epoch, "active": _active, "locked": _locked, "items": items}

func dismiss(id: int) -> bool:
	if not _main() or _mutating or not _integer(id, 1, MAX_COUNTER): return false
	var index := _index(id)
	if index < 0: return false
	_mutating = true; _items.remove_at(index); _finish()
	return true

func dismiss_all() -> int:
	if not _main() or _mutating: return 0
	var count := _items.size()
	if count == 0: return 0
	_mutating = true; _items.clear(); _finish()
	return count

func activate(id: int, revision: int, action_id: String, owner_epoch: String) -> bool:
	if not _main() or _mutating or not _active or _locked or owner_epoch != _epoch or _epoch.is_empty(): return false
	if not _integer(id, 1, MAX_COUNTER) or not _integer(revision, 1, MAX_COUNTER) or not _token(action_id, 32): return false
	var index := _index(id)
	if index < 0 or _items[index].revision != revision: return false
	var record: Dictionary = _items[index]
	var found := false
	for action: Dictionary in record.actions:
		if action.id == action_id: found = true; break
	if not found: return false
	# A single activation consumes this record before callbacks. No old button can
	# dispatch another action, even when a Host synchronously posts a new notice.
	var event := {"id": id, "revision": revision, "owner_epoch": _epoch, "source_id": record.source.id, "action_id": action_id}
	_mutating = true; _items.remove_at(index)
	changed.emit(); action_requested.emit(event.duplicate(true)); _mutating = false
	return true

func set_active(value: bool) -> bool:
	if not _main() or _mutating: return false
	if _active == value: return true
	_mutating = true; _active = value; _rotate_epoch(); _finish()
	return true

func set_locked(value: bool) -> bool:
	if not _main() or _mutating: return false
	if _locked == value: return true
	_mutating = true; _locked = value; _rotate_epoch(); _finish()
	return true

func revoke_source(source_id: String) -> bool:
	if not _main() or _mutating or not _token(source_id): return false
	var removed := false
	for index in range(_items.size() - 1, -1, -1):
		if _items[index].source.id == source_id:
			if not removed: _mutating = true
			_items.remove_at(index); removed = true
	if removed: _finish()
	return true

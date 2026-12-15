# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Explicit retired logical-owner cleanup, never OS process management.
## Root supplies a strict predicate: no Model record and no visible/live View.
signal changed()
const Driver := preload("res://scripts/platform/application_window_driver.gd")
const Host := preload("res://scripts/platform/application_host.gd")
const Registry := preload("res://scripts/platform/application_registry.gd")
const Contract := preload("res://scripts/platform/application_contract.gd")
const MAX_RECORDS := Contract.MAX_INSTANCES
var _driver: RefCounted
var _host: RefCounted
var _retired_query: Callable
var _records: Dictionary = {}
var _targets: Dictionary = {}
var _active := true
var _dispatching := false
var _checking := false
var _notifying := false
var _changed_slot: Callable
var _ready_slot: Callable
var _failed_slot: Callable
var _closed_slot: Callable
var _result_slot: Callable

func bind(candidate: RefCounted, retired_query: Callable) -> bool:
	if _busy() or not candidate is Driver or not candidate.host is Host or not retired_query.is_valid():
		return false
	if candidate == _driver and retired_query == _retired_query and candidate.host == _host:
		return true
	if not _records.is_empty():
		return false
	_disconnect()
	_driver = candidate
	_host = candidate.host
	_retired_query = retired_query
	_targets.clear()
	var owner: WeakRef = weakref(self)
	var script: Script = get_script()
	_changed_slot = func() -> void: script.refresh_weak(owner)
	_ready_slot = func(_id: int, _instance: String) -> void: script.refresh_weak(owner)
	_failed_slot = func(_id: int, _reason: String) -> void: script.refresh_weak(owner)
	_closed_slot = func(_id: int) -> void: script.refresh_weak(owner)
	_result_slot = func(result: Dictionary) -> void: script.result_weak(owner, result)
	_driver.ready.connect(_ready_slot)
	_driver.failed.connect(_failed_slot)
	_driver.closed.connect(_closed_slot)
	_host.changed.connect(_changed_slot)
	_host.request_completed.connect(_result_slot)
	_emit_changed()
	return true

func set_active(value: Variant) -> bool:
	if typeof(value) != TYPE_BOOL or (value and _busy()):
		return false
	if value == _active:
		return true
	_active = value
	_targets.clear()
	_emit_changed()
	return true

func retire(logical_id: Variant) -> Dictionary:
	return _register(logical_id, true)

func retain(logical_id: Variant) -> Dictionary:
	# Observe a Root emergency fallback owner without dispatching another close.
	return _register(logical_id, false)

func _register(logical_id: Variant, cancel_owner: bool) -> Dictionary:
	if _busy():
		return _no("busy")
	if not _id(logical_id) or _driver == null:
		return _no("invalid")
	if not _query(logical_id):
		return _no("not_retired")
	var current: Dictionary = _driver.lookup(logical_id)
	if not _valid(current) or current.logical_id != logical_id:
		return _no("not_found")
	var identity: Dictionary = _identity(current)
	if _records.has(logical_id) and _records[logical_id].identity != identity:
		return _no("owner_changed")
	if not _records.has(logical_id):
		if _records.size() >= MAX_RECORDS:
			return _no("limit")
		_records[logical_id] = {"identity": identity, "state": current.state, "reason": current.last_error,
			"pending_request": current.request_id if current.operation == "close" else 0,
			"confirmed_close": false}
	_targets.erase(logical_id)
	_refresh(false)
	if not cancel_owner:
		_emit_changed()
		return {"ok": true, "status": "retained"}
	if not _active or not _host_current(identity):
		_emit_changed()
		return _no("unavailable")
	if current.request_id != 0 and current.operation == "close":
		_emit_changed()
		return {"ok": true, "status": "pending", "request_id": current.request_id}
	return _cancel(logical_id, identity)

func status() -> Array[Dictionary]:
	_refresh(false)
	var output: Array[Dictionary] = []
	for logical_id in _records.keys():
		if not _query(logical_id) or not _records.has(logical_id):
			_targets.erase(logical_id)
			continue
		var entry: Dictionary = _records[logical_id]
		var identity: Dictionary = entry.identity
		var label := "外部应用"
		if _driver.registry is Registry:
			var metadata: Dictionary = _driver.registry.resolve(identity.key)
			if metadata.get("title") is String and Contract.Text.valid_text(metadata.title, 80, 320):
				label = metadata.title
		output.append({"logical_id": logical_id, "key": identity.key, "label": label,
			"state": entry.state, "reason": entry.reason, "pending": entry.pending_request != 0,
			"retryable": _retryable(logical_id, identity), "dismissable": _dismissable(logical_id, identity)})
	return output.duplicate(true)

func capture_retry(logical_id: Variant) -> RefCounted:
	if _dispatching or _checking or not _id(logical_id):
		return null
	_refresh(false)
	if not _records.has(logical_id) or not _query(logical_id) or not _records.has(logical_id):
		return null
	var identity: Dictionary = _records[logical_id].identity
	if not _retryable(logical_id, identity):
		return null
	var target := RefCounted.new()
	_targets[logical_id] = {"target": target, "identity": identity.duplicate(true), "purpose": "retry", "scope": _scope()}
	return target

func retry(target: Variant) -> Dictionary:
	if _busy():
		return _no("busy")
	if typeof(target) != TYPE_OBJECT or not is_instance_valid(target):
		return _no("stale_target")
	_refresh(false)
	for logical_id in _targets.keys():
		var captured: Dictionary = _targets[logical_id]
		if captured.target != target:
			continue
		if captured.purpose != "retry":
			return _no("wrong_purpose")
		if not _query(logical_id) or not _targets.has(logical_id) or _targets[logical_id].target != target:
			_targets.erase(logical_id)
			return _no("not_retired")
		if not _records.has(logical_id) or _records[logical_id].identity != captured.identity \
			or not _retryable(logical_id, captured.identity):
			_targets.erase(logical_id)
			return _no("stale_target")
		return _cancel(logical_id, captured.identity)
	return _no("stale_target")

func capture_dismiss(logical_id: Variant) -> RefCounted:
	if _dispatching or _checking or not _id(logical_id):
		return null
	_refresh(false)
	if not _records.has(logical_id) or not _query(logical_id) or not _records.has(logical_id):
		return null
	var identity: Dictionary = _records[logical_id].identity
	if not _dismissable(logical_id, identity):
		return null
	var target := RefCounted.new()
	_targets[logical_id] = {"target": target, "identity": identity.duplicate(true), "purpose": "dismiss", "scope": _scope()}
	return target

func dismiss(target: Variant) -> Dictionary:
	if _busy():
		return _no("busy")
	if typeof(target) != TYPE_OBJECT or not is_instance_valid(target):
		return _no("stale_target")
	_refresh(false)
	for logical_id in _targets.keys():
		var captured: Dictionary = _targets[logical_id]
		if captured.target != target:
			continue
		if captured.purpose != "dismiss":
			return _no("wrong_purpose")
		if not _query(logical_id) or not _targets.has(logical_id) or _targets[logical_id].target != target:
			_targets.erase(logical_id)
			return _no("not_retired")
		if not _records.has(logical_id) or _records[logical_id].identity != captured.identity \
			or captured.scope != _scope() or not _dismissable(logical_id, captured.identity):
			_targets.erase(logical_id)
			return _no("stale_target")
		# Explicitly remove only this coordinator's expired local metadata. No
		# Driver/Host commands, and no claim about an old OS application lifetime.
		_records.erase(logical_id)
		_targets.erase(logical_id)
		_emit_changed()
		return {"ok": true, "status": "dismissed", "metadata_only": true}
	return _no("stale_target")

func _dismissable(logical_id: int, identity: Dictionary) -> bool:
	if not _active or _dispatching or _checking or _driver == null or _host == null \
		or _driver.host != _host or not _host.active or _host.transitioning or not _records.has(logical_id) \
		or _records[logical_id].state != "unavailable" or _records[logical_id].pending_request != 0 \
		or _host_current(identity):
		return false
	# Inactive alone is not proof of expiry: a current connection signature
	# must differ from the captured old epoch/backend/capability identity.
	if _host.epoch == identity.epoch and _host.capabilities.backend_id == identity.backend_id \
		and _host.capabilities.revision == identity.capability_revision:
		return false
	var current: Dictionary = _driver.lookup(logical_id)
	return current.is_empty() or (_valid(current) and not _host_current(_identity(current)))

func _scope() -> Dictionary:
	if _driver == null or _host == null or _driver.host != _host:
		return {}
	return {"epoch": _host.epoch, "backend_id": _host.capabilities.backend_id, "capability_revision": _host.capabilities.revision}

func _cancel(logical_id: int, identity: Dictionary) -> Dictionary:
	# Register the expected request before cancel: a trusted backend can ACK or
	# refuse synchronously. Never grant a second click during that dispatch.
	if not _records.has(logical_id) or identity.get("logical_id") != logical_id or _identity(_driver.lookup(logical_id)) != identity:
		return _no("owner_changed")
	_targets.erase(logical_id)
	_dispatching = true
	_records[logical_id].pending_request = _host.next_request_id if not identity.instance_id.is_empty() else 0
	var result: Dictionary = _driver.cancel(logical_id)
	_dispatching = false
	if _records.has(logical_id):
		var current: Dictionary = _driver.lookup(logical_id)
		if identity.instance_id.is_empty() and current.is_empty() and result.get("status") == "cancelled":
			# A withdrawn launch has never supplied a confirmed instance.
			_records.erase(logical_id)
		elif not current.is_empty() and _identity(current) == identity:
			_records[logical_id].pending_request = current.request_id if current.operation == "close" else 0
	_refresh(false)
	_emit_changed()
	if not _records.has(logical_id):
		return {"ok": true, "status": "closed" if not identity.instance_id.is_empty() else "cancelled", "request_id": 0}
	var entry: Dictionary = _records[logical_id]
	if entry.pending_request != 0:
		return {"ok": true, "status": "pending", "request_id": entry.pending_request}
	return _no(entry.reason if not entry.reason.is_empty() else "unavailable")

func _retryable(logical_id: int, identity: Dictionary) -> bool:
	if not _active or _dispatching or _driver == null or not _records.has(logical_id) \
		or _records[logical_id].pending_request != 0 or not _host_current(identity):
		return false
	var current: Dictionary = _driver.lookup(logical_id)
	return _valid(current) and _identity(current) == identity and not identity.instance_id.is_empty() \
		and current.request_id == 0 and current.operation == "" and current.state in ["ready", "error"] \
		and _host.instances.has(identity.instance_id) and _host.instances[identity.instance_id].epoch == identity.epoch \
		and _host.instances[identity.instance_id].app_ref == identity.app_ref

func _query(logical_id: int) -> bool:
	if _checking or _driver == null or not _retired_query.is_valid():
		return false
	var source: RefCounted = _driver
	var bound_host: RefCounted = _host
	_checking = true
	var answer: Variant = _retired_query.call(logical_id)
	_checking = false
	return typeof(answer) == TYPE_BOOL and answer and _driver == source and _host == bound_host \
		and _driver.host == bound_host

func _refresh(notify: bool) -> void:
	if _driver == null:
		return
	var altered := false
	for logical_id in _records.keys():
		var entry: Dictionary = _records[logical_id]
		var identity: Dictionary = entry.identity
		var current: Dictionary = _driver.lookup(logical_id)
		if entry.confirmed_close and current.is_empty():
			_records.erase(logical_id)
			_targets.erase(logical_id)
			altered = true
			continue
		var state := "unavailable"
		var reason := "superseded"
		if _host_current(identity) and _valid(current) and _identity(current) == identity:
			state = current.state
			reason = current.last_error
		elif not _active or (_host != null and not _host.active):
			reason = "background"
		if entry.state != state or entry.reason != reason:
			entry.state = state
			entry.reason = reason
			_targets.erase(logical_id)
			altered = true
		if _targets.has(logical_id):
			var captured: Dictionary = _targets[logical_id]
			if captured.scope != _scope() or (captured.purpose == "retry" and not _host_current(identity)) \
				or (captured.purpose == "dismiss" and not _dismissable(logical_id, identity)):
				_targets.erase(logical_id)
				altered = true
	if notify and altered:
		_emit_changed()

func _result(result: Dictionary) -> void:
	if not _id(result.get("request_id")) or result.get("operation") != "close":
		return
	for logical_id in _records.keys():
		var entry: Dictionary = _records[logical_id]
		var identity: Dictionary = entry.identity
		if entry.pending_request != result.request_id:
			continue
		if result.get("epoch") != identity.epoch or result.get("backend_id") != identity.backend_id \
			or result.get("app_ref") != identity.app_ref or result.get("instance_id") != identity.instance_id:
			continue
		entry.pending_request = 0
		entry.confirmed_close = result.get("status") == "confirmed"
		_refresh(false)
		_emit_changed()
		return

func _host_current(identity: Dictionary) -> bool:
	return _driver != null and _host != null and _driver.host == _host and _host.active and not _host.transitioning \
		and _host.capabilities.available and _host.epoch == identity.epoch \
		and _host.capabilities.backend_id == identity.backend_id and _host.capabilities.revision == identity.capability_revision

func _valid(record: Dictionary) -> bool:
	return _id(record.get("logical_id")) and _id(record.get("serial")) and _id(record.get("capability_revision")) \
		and Contract.Text.valid_epoch(record.get("epoch")) and Contract.token(record.get("backend_id"), 48) \
		and Contract.token(record.get("app_ref")) and record.get("key") is String \
		and record.key == Registry.external_key(record.backend_id, record.app_ref) \
		and record.get("instance_id") is String and (record.instance_id.is_empty() or Contract.token(record.instance_id)) \
		and typeof(record.get("request_id")) == TYPE_INT and record.request_id >= 0 and record.request_id <= Contract.MAX_COUNTER \
		and record.get("operation") is String and record.operation in ["", "launch", "close"] \
		and record.get("state") is String and record.state in ["launching", "ready", "closing", "error", "unavailable"] \
		and record.get("last_error") is String and (record.last_error.is_empty() or record.last_error in Contract.REASONS)

func _identity(record: Dictionary) -> Dictionary:
	if not _valid(record):
		return {}
	return {"logical_id": record.logical_id, "serial": record.serial, "epoch": record.epoch, "key": record.key,
		"instance_id": record.instance_id, "backend_id": record.backend_id, "app_ref": record.app_ref,
		"capability_revision": record.capability_revision}

func _id(value: Variant) -> bool:
	return typeof(value) == TYPE_INT and value >= 1 and value <= Contract.MAX_COUNTER

func _busy() -> bool:
	return _dispatching or _checking or _notifying

func _emit_changed() -> void:
	if _notifying:
		return
	_notifying = true
	changed.emit()
	_notifying = false

func _disconnect() -> void:
	if _driver != null:
		for pair in [["ready", _ready_slot], ["failed", _failed_slot], ["closed", _closed_slot]]:
			if pair[1].is_valid() and _driver.is_connected(pair[0], pair[1]):
				_driver.disconnect(pair[0], pair[1])
	if _host != null:
		if _changed_slot.is_valid() and _host.changed.is_connected(_changed_slot):
			_host.changed.disconnect(_changed_slot)
		if _result_slot.is_valid() and _host.request_completed.is_connected(_result_slot):
			_host.request_completed.disconnect(_result_slot)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		# GDScript helper dispatch is unavailable during RefCounted predelete;
		# member data remains accessible for this inline connection release.
		if _driver != null:
			for pair in [["ready", _ready_slot], ["failed", _failed_slot], ["closed", _closed_slot]]:
				if pair[1].is_valid() and _driver.is_connected(pair[0], pair[1]):
					_driver.disconnect(pair[0], pair[1])
		if _host != null:
			if _changed_slot.is_valid() and _host.changed.is_connected(_changed_slot):
				_host.changed.disconnect(_changed_slot)
			if _result_slot.is_valid() and _host.request_completed.is_connected(_result_slot):
				_host.request_completed.disconnect(_result_slot)

static func refresh_weak(owner: WeakRef) -> void:
	var target: Variant = owner.get_ref()
	if is_instance_valid(target):
		target._refresh(true)

static func result_weak(owner: WeakRef, result: Dictionary) -> void:
	var target: Variant = owner.get_ref()
	if is_instance_valid(target):
		target._result(result)

func _no(reason: String) -> Dictionary:
	return {"ok": false, "status": "rejected", "reason": reason}

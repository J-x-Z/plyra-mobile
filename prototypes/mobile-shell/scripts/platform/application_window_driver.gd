# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Explicit logical-window transactions. No Model/GUI, backend injection or resume.
const Host = preload("res://scripts/platform/application_host.gd")
const Registry = preload("res://scripts/platform/application_registry.gd")
const Contract = preload("res://scripts/platform/application_contract.gd")
signal ready(logical_id: int, instance_id: String)
signal failed(logical_id: int, reason: String)
signal closed(logical_id: int)
var host: RefCounted
var registry: RefCounted
var _windows: Dictionary = {}
var _requests: Dictionary = {}
var _next_serial := 1
var _binding := false

func bind(candidate_host: RefCounted, candidate_registry: RefCounted) -> bool:
    if _binding or not candidate_host is Host or not candidate_registry is Registry: return false
    if host == candidate_host and registry == candidate_registry: return true
    # Replacing a still-owned Host requires explicit cancel/close first.
    if host != null and host != candidate_host:
        for record in _windows.values():
            if _owned_current(record) or record.request_id != 0: return false
    _binding = true
    if host != null:
        if host.request_completed.is_connected(_request_completed): host.request_completed.disconnect(_request_completed)
        if host.application_changed.is_connected(_application_changed): host.application_changed.disconnect(_application_changed)
        if host.changed.is_connected(_host_changed): host.changed.disconnect(_host_changed)
    host = candidate_host; registry = candidate_registry
    host.request_completed.connect(_request_completed)
    host.application_changed.connect(_application_changed)
    host.changed.connect(_host_changed)
    _binding = false; _host_changed(); return true

func prepare(logical_id: int, key: String, size: Vector2i, parked_only: bool=false) -> Dictionary:
    if _binding or not Contract.integer(logical_id) or not Contract.size_value([size.x,size.y]): return _refusal(logical_id,"invalid")
    if host == null or registry == null: return _refusal(logical_id,"unavailable")
    var metadata: Dictionary = registry.resolve(key)
    if not _live_metadata(metadata,key): return _refusal(logical_id,"unavailable")
    if _windows.has(logical_id):
        var existing: Dictionary = _windows[logical_id]
        if existing.key != key: return _refusal(logical_id,"invalid")
        if existing.request_id != 0: return {"status":"pending" if existing.operation == "launch" else "rejected","reason":"" if existing.operation == "launch" else "busy","logical_id":logical_id,"request_id":existing.request_id,"instance_id":existing.instance_id}
        if _owned_current(existing):
            if host.instances[existing.instance_id].state == "error": return _refusal(logical_id,host.instances[existing.instance_id].last_error)
            # Reuse only this driver's previously confirmed instance. Surface
            # owns later show/resize/focus; prepare never automatically focuses.
            ready.emit(logical_id,existing.instance_id)
            return {"status":"ready","logical_id":logical_id,"instance_id":existing.instance_id,"request_id":0,"reused":true}
    elif _windows.size() >= Contract.MAX_INSTANCES: return _refusal(logical_id,"limit")
    var serial := _next_serial; _next_serial += 1
    var request_id: int = host.next_request_id
    if parked_only and (host.backend==null or not host.backend.has_method("associate_parked") or not host.backend.associate_parked(request_id,host.epoch,logical_id,metadata.app_ref)):
        return _refusal(logical_id,"unavailable")
    var record := {"logical_id":logical_id,"key":key,"backend_id":metadata.backend_id,"app_ref":metadata.app_ref,"epoch":host.epoch,"capability_revision":int(host.capabilities.revision),"state":"launching","instance_id":"","request_id":request_id,"operation":"launch","size":[size.x,size.y],"serial":serial,"cancel_requested":false,"last_error":""}
    _windows[logical_id] = record
    _requests[request_id] = {"logical_id":logical_id,"serial":serial,"epoch":record.epoch,"backend_id":record.backend_id,"app_ref":record.app_ref,"operation":"launch","instance_id":""}
    # Host allocates its next ID before backend/user callbacks. Register the
    # expected ID first, so a synchronous ACK/cancel cannot outrun this owner.
    if not parked_only and host.backend!=null and host.backend.has_method("associate_window"):
        host.backend.associate_window(request_id,record.epoch,logical_id,metadata.app_ref)
    var result: Dictionary = host.request_launch(metadata.app_ref,size)
    _consume_return(result,request_id,logical_id,serial)
    return _action_result(logical_id,result)

func request_close(logical_id: int, wait_for_surface := false) -> Dictionary:
    if not _windows.has(logical_id): return _refusal(logical_id,"not_found")
    var record: Dictionary = _windows[logical_id]
    if record.request_id != 0: return _refusal(logical_id,"busy")
    if not _owned_current(record): return _refusal(logical_id,"unavailable")
    if wait_for_surface:
        # One in-flight operation per instance. A close gesture can arrive on
        # the very frame that shows, resizes or focuses the new surface.
        for entry in host.pending.values():
            var prior: Dictionary = entry.request
            if prior.instance_id != record.instance_id or prior.operation not in ["show","resize","focus"]: continue
            # Observe the existing ACK without claiming or cancelling that
            # request. Repeated gestures on this surface share one intent.
            _requests[prior.request_id] = {"logical_id":logical_id, "serial":record.serial,
                "epoch":record.epoch, "backend_id":record.backend_id, "app_ref":record.app_ref,
                "operation":prior.operation, "instance_id":record.instance_id, "close_after":true}
            return {"status":"pending","logical_id":logical_id,"request_id":0,"instance_id":record.instance_id,"reason":""}
    return _start_close(logical_id,record)

func cancel(logical_id: int) -> Dictionary:
    if not _windows.has(logical_id): return _refusal(logical_id,"not_found")
    var record: Dictionary = _windows[logical_id]
    record.cancel_requested = true
    if record.operation == "launch" and record.request_id != 0:
        var request_id: int = record.request_id
        if host != null and host.cancel_launch_request(request_id,record.epoch):
            return {"status":"cancelled","logical_id":logical_id,"request_id":request_id,"instance_id":""}
        if _windows.has(logical_id) and not _owned_current(_windows[logical_id]): _forget(logical_id)
        return {"status":"cancelled","logical_id":logical_id,"request_id":request_id,"instance_id":""}
    if record.request_id != 0: return _refusal(logical_id,"busy")
    if _owned_current(record): return _start_close(logical_id,record)
    _forget(logical_id)
    return {"status":"cancelled","logical_id":logical_id,"request_id":0,"instance_id":""}

func _start_close(logical_id: int, record: Dictionary) -> Dictionary:
    # Do not invalidate a logical window merely because submit was accepted.
    var serial: int = record.serial
    var request_id: int = host.next_request_id
    record.request_id = request_id; record.operation = "close"; record.state = "closing"
    _requests[request_id] = {"logical_id":logical_id,"serial":serial,"epoch":record.epoch,"backend_id":record.backend_id,"app_ref":record.app_ref,"operation":"close","instance_id":record.instance_id}
    var result: Dictionary = host.request_close(record.instance_id)
    _consume_return(result,request_id,logical_id,serial)
    return _action_result(logical_id,result)

func _consume_return(result: Dictionary, expected_id: int, logical_id: int, serial: int) -> void:
    if not _requests.has(expected_id): return # Synchronous signal already settled.
    if result.status == "pending" and int(result.request_id) == expected_id: return
    if int(result.request_id) == expected_id: _request_completed(result); return
    # A pre-dispatch refusal has request_id=0 and no completion signal.
    _requests.erase(expected_id)
    if _windows.has(logical_id) and _windows[logical_id].serial == serial:
        var record: Dictionary = _windows[logical_id]
        record.request_id = 0; record.operation = ""
        record.state = "error"; record.last_error = result.get("reason","backend_error")
        failed.emit(logical_id,record.last_error)

func _request_completed(result: Dictionary) -> void:
    for field in ["epoch","backend_id","app_ref","operation","instance_id","status","reason"]:
        if not result.get(field) is String: return
    if not Contract.integer(result.get("request_id")) or not _requests.has(int(result.request_id)): return
    var owner: Dictionary = _requests[int(result.request_id)]
    if result.get("epoch") != owner.epoch or result.get("backend_id") != owner.backend_id or result.get("app_ref") != owner.app_ref or result.get("operation") != owner.operation: return
    if owner.operation != "launch" and result.get("instance_id") != owner.instance_id: return
    var logical_id: int = owner.logical_id
    _requests.erase(int(result.request_id))
    if not _windows.has(logical_id) or _windows[logical_id].serial != owner.serial: return
    var record: Dictionary = _windows[logical_id]
    if owner.get("close_after",false):
        # Only a matching surface completion may issue the first close.
        # A refusal from the app itself must never cause an automatic retry.
        if record.request_id != 0 or record.instance_id != owner.instance_id or not _owned_current(record): return
        if result.status == "confirmed": _start_close(logical_id,record)
        else: failed.emit(logical_id,result.reason)
        return
    record.request_id = 0; record.operation = ""
    if result.status != "confirmed":
        if record.cancel_requested and owner.operation == "launch": _forget(logical_id); return
        record.state = "error" if _owned_current(record) else "unavailable"
        if owner.operation=="close" and result.reason=="busy" and _owned_current(record):
            record.cancel_requested=false
            record.state="ready"
        record.last_error = result.reason; failed.emit(logical_id,result.reason); return
    if owner.operation == "close": _forget(logical_id); return
    if not result.get("instance_id") is String or not host.instances.has(result.instance_id): _withdraw(logical_id,"superseded"); return
    var item: Dictionary = host.instances[result.instance_id]
    if not _host_identity(record) or item.epoch != record.epoch or item.app_ref != record.app_ref: _withdraw(logical_id,"superseded"); return
    record.instance_id = result.instance_id; record.state = "ready"; record.last_error = ""
    if record.cancel_requested: _start_close(logical_id,record)
    else: ready.emit(logical_id,record.instance_id)

func _application_changed(item: Dictionary) -> void:
    if not item.get("instance_id") is String or not item.get("epoch") is String or not item.get("state") is String: return
    for logical_id in _windows.keys():
        if not _windows.has(logical_id): continue
        var record: Dictionary = _windows[logical_id]
        if record.instance_id.is_empty() or item.instance_id != record.instance_id or item.get("epoch") != record.epoch: continue
        match item.get("state",""):
            "closed": _forget(logical_id)
            "revoked": _withdraw(logical_id,item.get("reason","superseded"))
            "error":
                # Host may repeat an existing error item while submitting close.
                # Pending close owns the closing state until its ACK/refusal.
                if record.operation != "close" or record.request_id == 0: record.state = "error"
                record.last_error = item.get("last_error","backend_error")

func _host_changed() -> void:
    for logical_id in _windows.keys():
        if not _windows.has(logical_id): continue
        var record: Dictionary = _windows[logical_id]
        if not _host_identity(record):
            if record.state not in ["unavailable"] or not record.instance_id.is_empty() or record.request_id != 0:
                _withdraw(logical_id,"background" if host != null and not host.active else "superseded")
        elif not record.instance_id.is_empty() and not host.instances.has(record.instance_id): _withdraw(logical_id,"closed")

func _live_metadata(metadata: Dictionary, key: String) -> bool:
    if metadata.is_empty() or metadata.get("kind") != "external" or not metadata.get("available",false) or not metadata.get("launchable",false) or metadata.get("persisted_only",false) or host == null or not host.active or host.transitioning or not host.capabilities.available: return false
    return metadata.key == key and Registry.external_key(metadata.backend_id,metadata.app_ref) == key and metadata.backend_id == host.capabilities.backend_id and metadata.host_epoch == host.epoch and int(metadata.capability_revision) == int(host.capabilities.revision)

func _host_identity(record: Dictionary) -> bool:
    return host != null and host.active and not host.transitioning and host.capabilities.available and host.epoch == record.epoch and host.capabilities.backend_id == record.backend_id and int(host.capabilities.revision) == int(record.capability_revision)

func _owned_current(record: Dictionary) -> bool:
    if not _host_identity(record) or record.instance_id.is_empty() or not host.instances.has(record.instance_id): return false
    var item: Dictionary = host.instances[record.instance_id]
    return item.epoch == record.epoch and item.app_ref == record.app_ref and item.state not in ["closed","revoked"]

func _withdraw(logical_id: int, reason: String) -> void:
    if not _windows.has(logical_id): return
    var record: Dictionary = _windows[logical_id]
    if record.request_id != 0: _requests.erase(record.request_id)
    record.request_id = 0; record.operation = ""; record.instance_id = ""; record.state = "unavailable"; record.last_error = reason
    if record.cancel_requested: _forget(logical_id)
    else: failed.emit(logical_id,reason) # Logical window remains a placeholder.

func _forget(logical_id: int) -> void:
    if not _windows.has(logical_id): return
    if _windows[logical_id].request_id != 0: _requests.erase(_windows[logical_id].request_id)
    _windows.erase(logical_id); closed.emit(logical_id)

func lookup(logical_id: int) -> Dictionary:
    return _windows[logical_id].duplicate(true) if _windows.has(logical_id) else {}

func _refusal(logical_id: int, reason: String) -> Dictionary:
    return {"status":"rejected","logical_id":logical_id,"request_id":0,"instance_id":"","reason":reason}

func _action_result(logical_id: int, result: Dictionary) -> Dictionary:
    var answer := result.duplicate(true); answer.logical_id = logical_id
    if _windows.has(logical_id): answer.state = _windows[logical_id].state; answer.instance_id = _windows[logical_id].instance_id
    return answer

# FVPROV1 15006 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkYzIxN2VhNDQzZDcxNTg5ODQwNzE2NmE3ZDY3Mjc4YThmZWI0N2U0OTcyYzY3ZTFlM2MxY2ZkNmY4NGU4YWJkIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NjcmlwdHMvcGxhdGZvcm0vYXBwbGljYXRpb25fd2luZG93X2RyaXZlci5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImJjOGUzZWFkODEyNjU3MzA2NzI1MmExMTExNDAxYjQ1MWJlOGZhNTFkNTkwNTQwZjM1NWU2NTBmOGY3NzFmNjg5MGFmOGEyNWNkMmMzMmM5ZDQ3Y2RkYzY0MmMxY2IxMDVmZTk4MDA5YjhhZjQ2NmM0NTIwMTM3YmRlMzc5NTA2In1dfV0= FVPROV1-END

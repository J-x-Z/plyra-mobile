# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Explicit repair helpers only. Never auto-recover, decode/rewrite originals,
## remove unknown/live-owner locks, or promise adversarial openat/fsync safety.
const StrictJSON = preload("res://scripts/shared/strict_json.gd")
const Store = preload("res://scripts/storage/mobile_store.gd")
const Text = preload("res://scripts/shared/chat_contract.gd")
const App = preload("res://scripts/platform/application_contract.gd")
const MAX_RAW_BYTES := 1048576
const MAX_OWNER_BYTES := 1024
const LOCK_SCHEMA := "plyra.mobile.storage-lock"

static func _hash(bytes: PackedByteArray) -> String:
    var context := HashingContext.new(); context.start(HashingContext.HASH_SHA256)
    if not bytes.is_empty(): context.update(bytes)
    return context.finish().hex_encode()

static func _expected(value: String) -> bool:
    if value == Store.MISSING: return true
    if value.length() != 64: return false
    for ch in value:
        if not ch in "0123456789abcdef": return false
    return true

static func _raw_snapshot(path: String, limit: int) -> Dictionary:
    var result := {"ok":false,"error":ERR_INVALID_PARAMETER,"exists":false,"fingerprint":"","bytes":0,"data":PackedByteArray()}
    if not Store.safe_path(path) or limit < 1 or limit > MAX_RAW_BYTES: return result
    if not FileAccess.file_exists(path):
        result.ok = true; result.error = OK; result.fingerprint = Store.MISSING; return result
    result.exists = true
    var file := FileAccess.open(path,FileAccess.READ)
    if file == null: result.error = FileAccess.get_open_error(); return result
    var length := file.get_length()
    if length > limit: file.close(); result.error = ERR_OUT_OF_MEMORY; return result
    var bytes := file.get_buffer(length)
    var error := file.get_error()
    var stable := file.get_length() == length and bytes.size() == length
    file.close()
    if error != OK: result.error = error; return result
    if not stable: result.error = ERR_BUSY; return result
    result.ok = true; result.error = OK; result.fingerprint = _hash(bytes)
    result.bytes = length; result.data = bytes
    return result

static func raw_fingerprint(path: String, limit := MAX_RAW_BYTES) -> Dictionary:
    var result := _raw_snapshot(path,limit)
    result.erase("data") # Raw bytes stay private; no UTF8 conversion is attempted.
    return result

static func owner_metadata(value: Variant) -> bool:
    if not App.exact(value,["schema","version","pid","nonce","created_at"]): return false
    if not value.schema is String or value.schema != LOCK_SCHEMA or not App.integer(value.version,1,1) or not App.integer(value.pid) or not Text.valid_epoch(value.nonce): return false
    var created: Variant = value.created_at
    return (created is int or created is float) and is_finite(float(created)) and created > 0 and created <= 253402300799.0

static func _read_owner(path: String) -> Dictionary:
    var read := _raw_snapshot(path,MAX_OWNER_BYTES)
    if not read.ok or not read.exists: return {}
    var decoded:=StrictJSON.decode_json(read.data,MAX_OWNER_BYTES)
    if decoded.error != OK or not owner_metadata(decoded.value): return {}
    return {"metadata":decoded.value,"fingerprint":read.fingerprint}

static func _lock_path_safe(path: String) -> bool:
    if not Store.safe_path(path): return false
    var directory := DirAccess.open("user://")
    return directory != null and not directory.is_link((path+".lock").trim_prefix("user://")) and Store.safe_path(path+".lock/owner")

static func process_state(pid: int) -> String:
    if not App.integer(pid): return "unknown"
    if pid == OS.get_process_id(): return "alive"
    # Godot is_process_running accepts spawned child PIDs, not arbitrary lock
    # owners. Never treat its foreign-PID false/error as proof of death.
    if not OS.get_name() in ["macOS","Linux"] or not FileAccess.file_exists("/bin/ps"): return "unknown"
    var output: Array = []
    # Fixed executable/options plus a validated numeric PID. No caller-supplied
    # shell text, environment, command line or arbitrary flags are accepted.
    var status := OS.execute("/bin/ps",PackedStringArray(["-p",str(pid),"-o","pid="]),output,true)
    if output.size() != 1 or not output[0] is String or output[0].to_utf8_buffer().size() > 64: return "unknown"
    var text: String = output[0].strip_edges()
    if status == 0 and text == str(pid): return "alive"
    if status == 1 and text.is_empty(): return "dead"
    return "unknown"

static func recover_dead_lock(path: String) -> Dictionary:
    var result := {"ok":false,"error":ERR_INVALID_PARAMETER,"preserved_lock":""}
    if not Store.safe_path(path): return result
    var lock_path := path+".lock"
    var directory := DirAccess.open("user://")
    if directory == null or directory.is_link(lock_path.trim_prefix("user://")): return result
    if not DirAccess.dir_exists_absolute(lock_path):
        if FileAccess.file_exists(lock_path): return result
        result.ok = true; result.error = OK; return result
    if not _lock_path_safe(path): return result
    var owner := _read_owner(lock_path+"/owner")
    if owner.is_empty(): result.error = ERR_FILE_CORRUPT; return result
    var metadata: Dictionary = owner.metadata
    var state := process_state(int(metadata.pid))
    if state != "dead": result.error = ERR_BUSY if state == "alive" else ERR_UNAVAILABLE; return result
    var preserved: String = path+".preserved-lock-"+metadata.nonce
    if not Store.safe_path(preserved): return result
    if FileAccess.file_exists(preserved) or DirAccess.dir_exists_absolute(preserved): result.error = ERR_ALREADY_EXISTS; return result
    # Recheck identity and OS liveness immediately before the atomic directory
    # rename. We retain the entire owner/extra-file directory, never delete it.
    var current := _read_owner(lock_path+"/owner")
    if current.is_empty() or current.fingerprint != owner.fingerprint or process_state(int(metadata.pid)) != "dead": result.error = ERR_BUSY; return result
    result.error = DirAccess.rename_absolute(lock_path,preserved)
    if result.error == OK:
        result.ok = true; result.preserved_lock = preserved
    return result

static func _create_copy_lock(path: String) -> Dictionary:
    var result := {"error":ERR_BUSY,"nonce":""}
    if path.length()+11 > 240 or path.get_file().length()+5 > 96:
        result.error = ERR_INVALID_PARAMETER; return result
    if DirAccess.make_dir_absolute(path+".lock") != OK: return result
    var nonce := Text.new_epoch()
    var owner_path := path+".lock/owner"
    var file := FileAccess.open(owner_path,FileAccess.WRITE)
    if file == null: result.error = FileAccess.get_open_error(); return result
    var permissions := FileAccess.set_unix_permissions(owner_path,FileAccess.UNIX_READ_OWNER|FileAccess.UNIX_WRITE_OWNER)
    if permissions != OK and OS.get_name() in ["macOS","Linux","iOS"]:
        file.close(); result.error = permissions; return result
    file.store_string(JSON.stringify({"schema":LOCK_SCHEMA,"version":1,"pid":OS.get_process_id(),"nonce":nonce,"created_at":Time.get_unix_time_from_system()}))
    file.flush(); result.error = file.get_error(); file.close()
    if result.error == OK: result.nonce = nonce
    return result

static func _release_copy_lock(path: String, nonce: String) -> Error:
    var owner_path := path+".lock/owner"
    var owner := _read_owner(owner_path)
    if owner.is_empty() or owner.metadata.nonce != nonce or int(owner.metadata.pid) != OS.get_process_id(): return ERR_BUSY
    var directory := DirAccess.open(path+".lock")
    if directory == null or directory.get_files() != PackedStringArray(["owner"]) or not directory.get_directories().is_empty(): return ERR_BUSY
    var error := DirAccess.remove_absolute(owner_path)
    if error != OK: return error
    return DirAccess.remove_absolute(path+".lock")

static func _finish_copy(path: String, nonce: String, result: Dictionary) -> Dictionary:
    var release := _release_copy_lock(path,nonce)
    if release != OK and result.error == OK: result.error = release
    result.ok = result.error == OK
    return result

static func preserve_copy(path: String, expected: String, limit := MAX_RAW_BYTES) -> Dictionary:
    var result := {"ok":false,"error":ERR_INVALID_PARAMETER,"fingerprint":expected,"backup":"","bytes":0}
    if not Store.safe_path(path) or not _expected(expected) or limit < 1 or limit > MAX_RAW_BYTES: return result
    var backup := path+".preserved-"+Text.new_epoch()
    # Refuse an over-budget generated pathname before acquiring any lock.
    if not Store.safe_path(backup): return result
    var lock := _create_copy_lock(path)
    if lock.error != OK: result.error = lock.error; return result
    var read := _raw_snapshot(path,limit)
    if not read.ok: result.error = read.error; return _finish_copy(path,lock.nonce,result)
    if read.fingerprint != expected: result.error = ERR_BUSY; return _finish_copy(path,lock.nonce,result)
    if not read.exists: result.error = OK; return _finish_copy(path,lock.nonce,result)
    if not Store.safe_path(backup) or FileAccess.file_exists(backup) or DirAccess.dir_exists_absolute(backup): return _finish_copy(path,lock.nonce,result)
    var file := FileAccess.open(backup,FileAccess.WRITE)
    if file == null: result.error = FileAccess.get_open_error(); return _finish_copy(path,lock.nonce,result)
    result.backup = backup # Keep even a failed copy; never remove original evidence.
    var permissions := FileAccess.set_unix_permissions(backup,FileAccess.UNIX_READ_OWNER|FileAccess.UNIX_WRITE_OWNER)
    if permissions != OK and OS.get_name() in ["macOS","Linux","iOS"]:
        file.close(); result.error = permissions; return _finish_copy(path,lock.nonce,result)
    file.store_buffer(read.data); file.flush(); result.error = file.get_error(); file.close()
    if result.error == OK:
        var copied := raw_fingerprint(backup,limit)
        var current := raw_fingerprint(path,limit)
        if not copied.ok or copied.fingerprint != expected: result.error = ERR_FILE_CORRUPT
        elif not current.ok or current.fingerprint != expected: result.error = ERR_BUSY
        else: result.fingerprint = copied.fingerprint; result.bytes = copied.bytes
    return _finish_copy(path,lock.nonce,result)

static func repair_request(path: String, expected := "", limit := MAX_RAW_BYTES) -> Dictionary:
    # Intended only for an explicit GUI action. This performs no rewrite. Caller
    # may re-save edited data only after success, using the returned fingerprint.
    var result := {"ok":false,"error":ERR_INVALID_PARAMETER,"fingerprint":"","backup":"","preserved_lock":"","bytes":0}
    var read := raw_fingerprint(path,limit)
    if not read.ok: result.error = read.error; return result
    if not expected.is_empty() and (not _expected(expected) or expected != read.fingerprint): result.error = ERR_BUSY; return result
    result.fingerprint = read.fingerprint; result.bytes = read.bytes
    var recovered := recover_dead_lock(path)
    result.preserved_lock = recovered.preserved_lock
    if not recovered.ok: result.error = recovered.error; return result
    var preserved := preserve_copy(path,read.fingerprint,limit)
    result.error = preserved.error; result.backup = preserved.backup; result.ok = preserved.ok
    return result

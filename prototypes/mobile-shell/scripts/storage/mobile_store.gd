# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
const Utf8=preload("res://scripts/shared/chat_contract.gd") # Pure byte validator; no transport.
## Bounded private-profile storage. Atomic replacement plus cooperative writer
## lock and fingerprint prevent stale writers from silently discarding edits.
## Flush/rename do not claim power-loss durability or adversarial openat safety.
const MISSING:="missing"
static func safe_path(path: String) -> bool:
    if not path.begins_with("user://") or path.length()>240: return false
    var tail:=path.trim_prefix("user://")
    if tail.is_empty() or tail.contains("\\"): return false
    var directory:=DirAccess.open("user://")
    if directory==null: return false
    var prefix:=""
    var components:=tail.split("/")
    for i in range(components.size()):
        var part:=components[i]
        if part.is_empty() or part in [".",".."] or part.length()>96: return false
        for ch in part:
            if not ch in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.": return false
        prefix+=part
        if directory.is_link(prefix): return false
        if i<components.size()-1:
            if not directory.dir_exists(prefix): return false
            prefix+="/"
    return not DirAccess.dir_exists_absolute(path)
static func read_text(path: String,limit: int=65536) -> Dictionary:
    var result:={"ok":false,"error":ERR_INVALID_PARAMETER,"text":"","fingerprint":"","exists":false}
    if limit<1 or limit>1048576 or not safe_path(path): return result
    result.exists=FileAccess.file_exists(path)
    if not result.exists:
        result.ok=true;result.error=OK;result.fingerprint=MISSING;return result
    var file:=FileAccess.open(path,FileAccess.READ)
    if file==null: result.error=FileAccess.get_open_error();return result
    var length:=file.get_length()
    if length>limit: file.close();result.error=ERR_OUT_OF_MEMORY;return result
    var bytes:=file.get_buffer(length)
    if file.get_error()!=OK: result.error=file.get_error();file.close();return result
    if bytes.size()!=length or file.get_length()!=length: file.close();result.error=ERR_BUSY;return result
    file.close()
    var hash:=HashingContext.new();hash.start(HashingContext.HASH_SHA256)
    if not bytes.is_empty(): hash.update(bytes)
    result.fingerprint=hash.finish().hex_encode()
    # Reject before native decoding: handled corruption must not emit engine
    # Unicode diagnostics or truncate NUL-containing originals.
    if bytes.has(0) or not Utf8._valid_utf8(bytes): result.error=ERR_FILE_CORRUPT;return result
    var text:=bytes.get_string_from_utf8()
    if text.to_utf8_buffer()!=bytes: result.error=ERR_FILE_CORRUPT;return result
    result.ok=true;result.error=OK;result.text=text
    return result
static func _fingerprint(path: String) -> String:
    if not safe_path(path): return ""
    if not FileAccess.file_exists(path): return MISSING
    var file:=FileAccess.open(path,FileAccess.READ)
    if file==null or file.get_length()>1048576: return ""
    file.close()
    return FileAccess.get_sha256(path)
static func write_text(path: String,text: String,limit: int,expected: String) -> Dictionary:
    var result:={"error":ERR_INVALID_PARAMETER,"fingerprint":expected}
    if not safe_path(path) or limit<1 or limit>1048576 or expected.is_empty(): return result
    var bytes:=text.to_utf8_buffer()
    if bytes.size()>limit: result.error=ERR_OUT_OF_MEMORY;return result
    var lock_path:=path+".lock"
    # Make directory is the only acquisition step; never remove an unknown lock.
    if DirAccess.make_dir_absolute(lock_path)!=OK: result.error=ERR_BUSY;return result
    var lock_permissions:=FileAccess.set_unix_permissions(lock_path,FileAccess.UNIX_READ_OWNER|FileAccess.UNIX_WRITE_OWNER|FileAccess.UNIX_EXECUTE_OWNER)
    if lock_permissions!=OK and OS.get_name() in ["macOS","Linux","iOS"]:
        result.error=lock_permissions;DirAccess.remove_absolute(lock_path);return result
    var token:=Crypto.new().generate_random_bytes(16).hex_encode()
    var owner_path:=lock_path+"/owner"
    var owner:=FileAccess.open(owner_path,FileAccess.WRITE)
    if owner==null:
        result.error=FileAccess.get_open_error();DirAccess.remove_absolute(lock_path);return result
    var owner_permissions:=FileAccess.set_unix_permissions(owner_path,FileAccess.UNIX_READ_OWNER|FileAccess.UNIX_WRITE_OWNER)
    if owner_permissions!=OK and OS.get_name() in ["macOS","Linux","iOS"]:
        owner.close();DirAccess.remove_absolute(owner_path);DirAccess.remove_absolute(lock_path);result.error=owner_permissions;return result
    owner.store_string(JSON.stringify({"schema":"plyra.mobile.storage-lock","version":1,"pid":OS.get_process_id(),"nonce":token,"created_at":Time.get_unix_time_from_system()}));owner.flush();var owner_error:=owner.get_error();owner.close()
    if owner_error!=OK:
        result.error=owner_error;_release(lock_path,token);return result
    if _fingerprint(path)!=expected:
        result.error=ERR_BUSY;_release(lock_path,token);return result
    var temporary:=path+".tmp-"+token
    var file:=FileAccess.open(temporary,FileAccess.WRITE)
    if file==null:
        result.error=FileAccess.get_open_error();_release(lock_path,token);return result
    # Restrict the empty temporary before putting private contents into it.
    var permissions:=FileAccess.set_unix_permissions(temporary,FileAccess.UNIX_READ_OWNER|FileAccess.UNIX_WRITE_OWNER)
    if permissions!=OK and OS.get_name() in ["macOS","Linux","iOS"]:
        file.close();DirAccess.remove_absolute(temporary);result.error=permissions;_release(lock_path,token);return result
    file.store_buffer(bytes);file.flush();result.error=file.get_error();file.close()
    if result.error==OK:
        if _fingerprint(path)!=expected: result.error=ERR_BUSY
        else: result.error=DirAccess.rename_absolute(temporary,path)
    if result.error==OK: result.fingerprint=_fingerprint(path)
    else: DirAccess.remove_absolute(temporary)
    _release(lock_path,token)
    return result
static func _release(lock_path: String,token: String) -> void:
    var file:=FileAccess.open(lock_path+"/owner",FileAccess.READ)
    if file==null or file.get_length()>1024: return
    var bytes:=file.get_buffer(file.get_length());file.close()
    if bytes.has(0) or not Utf8._valid_utf8(bytes): return
    var parser:=JSON.new()
    if parser.parse(bytes.get_string_from_utf8())!=OK: return
    var data=parser.data
    if not data is Dictionary or data.get("schema")!="plyra.mobile.storage-lock" or data.get("nonce")!=token: return
    DirAccess.remove_absolute(lock_path+"/owner")
    DirAccess.remove_absolute(lock_path)
static func preserve_original(path: String,expected: String) -> Dictionary:
    var result:={"error":ERR_INVALID_PARAMETER,"backup":""}
    if not safe_path(path) or expected.is_empty() or _fingerprint(path)!=expected: return result
    if expected==MISSING: result.error=OK;return result
    var suffix:=Crypto.new().generate_random_bytes(8).hex_encode()
    var backup:=path+".preserved-"+suffix
    if FileAccess.file_exists(backup): result.error=ERR_ALREADY_EXISTS;return result
    result.error=DirAccess.copy_absolute(path,backup,FileAccess.UNIX_READ_OWNER|FileAccess.UNIX_WRITE_OWNER)
    if result.error==OK:
        if FileAccess.get_sha256(backup)!=expected:
            result.error=ERR_FILE_CORRUPT
        else: result.backup=backup
    # The original is kept too. Caller chooses a recovery action separately.
    return result

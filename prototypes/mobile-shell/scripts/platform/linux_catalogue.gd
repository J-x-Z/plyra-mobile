# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Offline display projection only. No package install, Exec or image path load.
const Contract=preload("res://scripts/platform/application_contract.gd")
const StrictJson=preload("res://scripts/shared/strict_json.gd")
const MAX_BYTES:=32768
var _entries: Array=[]
var _status:="not_loaded"
var _reason:=""
var _fingerprint:=""

func entries() -> Array:
    return _entries.duplicate(true)

func snapshot() -> Dictionary:
    return {"status":_status,"reason":_reason,"count":_entries.size(),"launch_authority":false,"fingerprint":_fingerprint}

func reject(reason: String) -> void:
    _status="rejected";_reason=reason

func load_path(path: String) -> bool:
    if path.is_empty() or path.length()>4096 or not path.ends_with(".json"):
        reject("invalid_path");return false
    var file:=FileAccess.open(path,FileAccess.READ)
    if file==null: reject("unreadable");return false
    var length: int=file.get_length()
    if length<=0 or length>MAX_BYTES: file.close();reject("file_budget");return false
    var bytes:=file.get_buffer(length)
    var error:=file.get_error();file.close()
    if bytes.size()!=length or error!=OK: reject("read_failed");return false
    return decode(bytes)

func decode(bytes: PackedByteArray) -> bool:
    var decoded:=StrictJson.decode_json(bytes,MAX_BYTES)
    if decoded.error!=OK: reject("invalid_json");return false
    var value: Variant=decoded.value
    if not Contract.exact(value,["schema","version","backend_id","registry_ready","registry_catalogue"]): reject("projection_shape");return false
    if not value.schema is String or value.schema!="plyra.mobile.linux-desktop-catalog" or not Contract.integer(value.version,1,1) or not value.backend_id is String or value.backend_id!="linux-desktop" or not value.registry_ready is bool:
        reject("projection_version");return false
    if not value.registry_ready or not Contract.catalogue(value.registry_catalogue): reject("projection_not_ready");return false
    # Keep the previously accepted entries until the complete next file passes.
    var hash:=HashingContext.new()
    if hash.start(HashingContext.HASH_SHA256)!=OK or hash.update(bytes)!=OK: reject("fingerprint_failed");return false
    var fingerprint:=hash.finish().hex_encode()
    _entries=value.registry_catalogue.duplicate(true);_status="ready";_reason="";_fingerprint=fingerprint;return true

# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Single-owner, bounded private ciphertext sidecar. Explicit opt-in only.
## Godot preflight + CAS, not O_NOFOLLOW, process locking or fsync durability.
const MAX_BYTES := 524288
var path := ""
var previous_hash := ""
var had_file := false
var loaded := false
var validate: Callable
const Format = preload("res://scripts/grove-network/envelope_format.gd")

func configure(relative_name: String, validator: Callable) -> Error:
    if not relative_name.begins_with("user://grove-envelope/") or relative_name.get_base_dir() != "user://grove-envelope" or not relative_name.get_file().ends_with(".json") or relative_name.get_file().length() > 150 or ".." in relative_name or 0 in relative_name.to_utf8_buffer() or not validator.is_valid(): return ERR_INVALID_PARAMETER
    for character in relative_name.get_file().trim_suffix(".json"):
        if not character in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-": return ERR_INVALID_PARAMETER
    path = ProjectSettings.globalize_path(relative_name)
    validate = validator
    var directory := path.get_base_dir()
    if not _safe_parents(directory): return ERR_FILE_CANT_OPEN
    if not DirAccess.dir_exists_absolute(directory):
        var error := DirAccess.make_dir_recursive_absolute(directory)
        if error != OK: return error
        if OS.get_name() in ["Linux", "macOS"] and FileAccess.set_unix_permissions(directory, 448) != OK: return ERR_FILE_CANT_WRITE
    if OS.get_name() in ["Linux", "macOS"] and FileAccess.get_unix_permissions(directory) & 63 != 0: return ERR_UNAUTHORIZED
    return OK

func _link(at: String) -> bool:
    var directory := DirAccess.open(at.get_base_dir())
    return directory != null and directory.is_link(at.get_file())

func _safe_parents(directory: String) -> bool:
    var current := directory
    while current != "/" and not current.is_empty():
        if _link(current): return false
        current = current.get_base_dir()
    return true

func _bytes(at: String) -> Dictionary:
    if _link(at) or DirAccess.dir_exists_absolute(at): return {"error": ERR_UNAUTHORIZED}
    if not FileAccess.file_exists(at): return {"error": ERR_FILE_NOT_FOUND}
    if OS.get_name() in ["Linux", "macOS"] and FileAccess.get_unix_permissions(at) & 63 != 0: return {"error": ERR_UNAUTHORIZED}
    var file := FileAccess.open(at, FileAccess.READ)
    if file == null: return {"error": FileAccess.get_open_error()}
    var length := file.get_length()
    if length > MAX_BYTES: file.close(); return {"error": ERR_INVALID_DATA}
    var data := file.get_buffer(length) # Never allocate using a second, possibly grown length.
    var error := file.get_error()
    if data.size() != length or file.get_length() != length: error = ERR_FILE_CANT_READ
    file.close()
    return {"error": error, "bytes": data}

func read() -> Dictionary:
    if path.is_empty() or not validate.is_valid() or not _safe_parents(path.get_base_dir()): return {"error": ERR_UNCONFIGURED}
    var source := _bytes(path)
    if source.error == ERR_FILE_NOT_FOUND:
        loaded = true; had_file = false; previous_hash = ""
        return {"error": OK, "value": {}}
    if source.error != OK: return source
    var bytes: PackedByteArray = source.bytes
    var parsed := Format.decode_json(bytes, MAX_BYTES)
    if parsed.error != OK or not validate.call(parsed.value): return {"error": ERR_INVALID_DATA}
    loaded = true; had_file = true; previous_hash = Format.hash_bytes(bytes)
    return {"error": OK, "value": parsed.value}

func commit(document: Dictionary) -> Error:
    if not loaded or not validate.is_valid() or not validate.call(document) or not _safe_parents(path.get_base_dir()): return ERR_UNCONFIGURED
    var data := JSON.stringify(document).to_utf8_buffer()
    if data.size() > MAX_BYTES: return ERR_OUT_OF_MEMORY
    var old := _bytes(path)
    if had_file:
        if old.error != OK: return old.error
        if Format.hash_bytes(old.bytes) != previous_hash: return ERR_BUSY
    elif old.error != ERR_FILE_NOT_FOUND: return ERR_ALREADY_IN_USE
    var staged := path + ".pending-" + Crypto.new().generate_random_bytes(8).hex_encode()
    if _link(staged) or FileAccess.file_exists(staged) or DirAccess.dir_exists_absolute(staged): return ERR_ALREADY_IN_USE
    var file := FileAccess.open(staged, FileAccess.WRITE)
    if file == null: return FileAccess.get_open_error()
    var error: Error = OK
    if OS.get_name() in ["Linux", "macOS"]: error = FileAccess.set_unix_permissions(staged, 384)
    if error == OK:
        file.store_buffer(data); file.flush(); error = file.get_error()
    file.close()
    if error == OK:
        var check := _bytes(staged)
        if check.error != OK or check.bytes != data: error = ERR_FILE_CANT_WRITE
    if error == OK:
        var current := _bytes(path)
        if had_file and (current.error != OK or Format.hash_bytes(current.bytes) != previous_hash): error = ERR_BUSY
        elif not had_file and current.error != ERR_FILE_NOT_FOUND: error = ERR_ALREADY_IN_USE
    if error == OK: error = DirAccess.rename_absolute(staged, path)
    if error != OK:
        if FileAccess.file_exists(staged) and not _link(staged): DirAccess.remove_absolute(staged)
        return error
    had_file = true; previous_hash = Format.hash_bytes(data)
    return OK

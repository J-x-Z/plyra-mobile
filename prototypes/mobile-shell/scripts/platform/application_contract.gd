# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Application metadata only. No argv, process IDs, executable paths or remote commands.
const Text = preload("res://scripts/shared/chat_contract.gd")
const VERSION := 1
const INPUT_VERSION := 2
const MAX_REQUESTS := 32
const MAX_INSTANCES := 32
const MAX_CATALOG := 64
const MAX_COUNTER := 2147483647
const OPERATIONS := ["launch","focus","show","resize","close","touch","text"]
const FLAGS := ["available","catalog","launch","focus","show","resize","close","surface","touch","text"]
const V2_OPERATIONS := ["pointer","key","preedit"]
const V2_FLAGS := ["pointer","key","preedit"]
const INPUT_OPERATIONS := ["touch","text","pointer","key","preedit"]
const MAX_HELD_KEYS := 64
const MAX_INPUT_QUEUE := 32
const REASONS := ["unavailable","unsupported","invalid","not_catalogued","background","busy","limit","backend_error","permission_denied","not_found","cancelled","timeout","closed","superseded","backend_replaced","capability_changed"]

static func exact(value: Variant, fields: Array) -> bool:
    return value is Dictionary and Text.exact_keys(value,fields)

static func _literal(value: Variant, expected: String) -> bool:
    return value is String and value == expected

static func _enum(value: Variant, allowed: Array) -> bool:
    return value is String and value in allowed

static func integer(value: Variant, low := 1, high := MAX_COUNTER) -> bool:
    return (value is int or value is float) and is_finite(float(value)) and float(value) == floor(float(value)) and value >= low and value <= high

static func token(value: Variant, limit := 96) -> bool:
    if not value is String or value.is_empty() or value.length() > limit or value in [".",".."]: return false
    for ch in value:
        if not ch in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-": return false
    return true

static func size_value(value: Variant) -> bool:
    return value is Array and value.size() == 2 and integer(value[0],1,8192) and integer(value[1],1,8192)

static func capabilities(value: Variant) -> bool:
    if not value is Dictionary or not integer(value.get("version"),VERSION,INPUT_VERSION): return false
    var flags: Array = FLAGS + V2_FLAGS if int(value.version)==INPUT_VERSION else FLAGS
    if not exact(value,["schema","version","backend_id","revision"] + flags) or not _literal(value.schema,"plyra.mobile.application-capabilities") or not token(value.backend_id,48) or not integer(value.revision): return false
    for flag in flags:
        if not value[flag] is bool: return false
    for flag in flags:
        if not value.available and flag != "available" and value[flag]: return false
    if value.launch and not value.catalog: return false
    if value.surface and not value.show: return false
    if (value.touch or value.text) and (not value.surface or not value.focus): return false
    for flag in V2_FLAGS:
        if value.get(flag,false) and (not value.surface or not value.focus): return false
    return true

static func operation_version(value: Variant, operation: Variant) -> bool:
    if operation is String and operation in V2_OPERATIONS: return integer(value,INPUT_VERSION,INPUT_VERSION)
    return operation is String and operation in OPERATIONS and integer(value,VERSION,VERSION)

static func catalogue(value: Variant) -> bool:
    if not value is Array or value.size() > MAX_CATALOG: return false
    var refs: Dictionary = {}
    for item in value:
        if not exact(item,["app_ref","title","kind"]) or not token(item.app_ref) or not Text.valid_text(item.title,80,320) or not _literal(item.kind,"external") or refs.has(item.app_ref): return false
        refs[item.app_ref] = true
    return true

static func request(value: Variant) -> bool:
    if not exact(value,["schema","version","request_id","epoch","backend_id","capability_revision","operation","app_ref","instance_id","instance_generation","payload"]): return false
    if not _literal(value.schema,"plyra.mobile.application-request") or not operation_version(value.version,value.operation) or not integer(value.request_id) or not Text.valid_epoch(value.epoch) or not token(value.backend_id,48) or not integer(value.capability_revision) or not token(value.app_ref) or not value.instance_id is String: return false
    if value.operation == "launch":
        return _literal(value.instance_id,"") and integer(value.instance_generation,0,0) and exact(value.payload,["size"]) and size_value(value.payload.size)
    if not token(value.instance_id) or not integer(value.instance_generation): return false
    match value.operation:
        "focus","close": return exact(value.payload,[])
        "show": return exact(value.payload,["visible","generation"]) and value.payload.visible is bool and integer(value.payload.generation) and value.payload.generation == value.instance_generation + 1
        "resize": return exact(value.payload,["size","generation"]) and size_value(value.payload.size) and integer(value.payload.generation) and value.payload.generation == value.instance_generation + 1
        "touch","text","pointer","key","preedit":
            return input_payload(value.operation,value.payload) and value.payload.frame.backend_id == value.backend_id and value.payload.frame.epoch == value.epoch and value.payload.frame.capability_revision == value.capability_revision and value.payload.frame.instance_id == value.instance_id and value.payload.frame.generation == value.instance_generation
    return false

static func result(value: Variant) -> bool:
    if not exact(value,["schema","version","kind","backend_id","epoch","capability_revision","request_id","operation","app_ref","instance_id","instance_generation","ok","reason","payload"]): return false
    if not _literal(value.schema,"plyra.mobile.application-event") or not operation_version(value.version,value.operation) or not _literal(value.kind,"result") or not token(value.backend_id,48) or not Text.valid_epoch(value.epoch) or not integer(value.capability_revision) or not integer(value.request_id) or not token(value.app_ref) or not integer(value.instance_generation,0) or not value.instance_id is String or not value.ok is bool or not value.reason is String or not value.payload is Dictionary: return false
    if value.operation == "launch":
        if value.instance_generation != 0 or (value.ok and not token(value.instance_id)) or (not value.ok and value.instance_id != ""): return false
    elif not token(value.instance_id): return false
    if not value.ok: return _enum(value.reason,REASONS) and exact(value.payload,[])
    if value.reason != "": return false
    match value.operation:
        "launch": return exact(value.payload,["size","generation"]) and size_value(value.payload.size) and integer(value.payload.generation,1,1)
        "focus","close": return exact(value.payload,[])
        "show": return exact(value.payload,["visible","generation"]) and value.payload.visible is bool and integer(value.payload.generation)
        "resize": return exact(value.payload,["size","generation"]) and size_value(value.payload.size) and integer(value.payload.generation)
        "touch","text","pointer","key","preedit": return input_payload(value.operation,value.payload)
    return false

static func lifecycle(value: Variant) -> bool:
    if not exact(value,["schema","version","kind","backend_id","epoch","capability_revision","instance_id","event_sequence","event","payload"]): return false
    if not _literal(value.schema,"plyra.mobile.application-event") or not integer(value.version,VERSION,VERSION) or not _literal(value.kind,"lifecycle") or not token(value.backend_id,48) or not Text.valid_epoch(value.epoch) or not integer(value.capability_revision) or not token(value.instance_id) or not integer(value.event_sequence) or not value.event is String: return false
    match value.event:
        "closed": return exact(value.payload,[])
        "error": return exact(value.payload,["reason"]) and _enum(value.payload.reason,REASONS)
        "focus": return exact(value.payload,["focused"]) and value.payload.focused is bool
        "visibility": return exact(value.payload,["visible","generation"]) and value.payload.visible is bool and integer(value.payload.generation)
        "resized": return exact(value.payload,["size","generation"]) and size_value(value.payload.size) and integer(value.payload.generation)
    return false

static func frame(value: Variant) -> bool:
    return exact(value,["schema","version","backend_id","epoch","capability_revision","instance_id","generation","frame_sequence","size"]) and _literal(value.schema,"plyra.mobile.application-frame") and integer(value.version,VERSION,VERSION) and token(value.backend_id,48) and Text.valid_epoch(value.epoch) and integer(value.capability_revision) and token(value.instance_id) and integer(value.generation) and integer(value.frame_sequence) and size_value(value.size)

static func committed_text(value: Variant) -> bool:
    if not value is String or value.is_empty() or value.length() > 2048 or value.to_utf8_buffer().size() > 4096: return false
    for ch in value:
        var code: int = ch.unicode_at(0)
        if (code < 32 and code not in [9,10]) or (code >= 127 and code <= 159) or code in [0x202a,0x202b,0x202c,0x202d,0x202e,0x2066,0x2067,0x2068,0x2069]: return false
    return true

static func input_payload(operation: Variant, value: Variant) -> bool:
    if not operation is String: return false
    if operation == "text": return exact(value,["frame","text"]) and frame(value.frame) and committed_text(value.text)
    if operation == "pointer":
        if not exact(value,["frame","phase","pointer_id","button","position","scroll"]) or not frame(value.frame) or not _enum(value.phase,["move","down","up","cancel","scroll"]) or not integer(value.pointer_id) or not integer(value.button,0,3) or not _coordinates(value.position,0,1) or not _coordinates(value.scroll,-32,32): return false
        # Godot Array equality distinguishes int 0 from float 0.0. Both are
        # valid numeric wire coordinates; compare validated scalars instead.
        var zero_scroll: bool=float(value.scroll[0])==0.0 and float(value.scroll[1])==0.0
        if value.phase in ["down","up","cancel"]: return value.button in [1,2,3] and zero_scroll
        if value.phase=="move": return value.button==0 and zero_scroll
        return value.button==0 and not zero_scroll
    if operation == "key":
        if not exact(value,["frame","phase","key_id","keycode","physical_keycode","unicode","location","modifiers"]) or not frame(value.frame) or not _enum(value.phase,["down","repeat","up","cancel"]) or not integer(value.key_id) or not integer(value.keycode,0,33554431) or not integer(value.physical_keycode,0,33554431) or not integer(value.unicode,0,1114111) or not integer(value.location,0,2) or not integer(value.modifiers,0,15): return false
        return (value.keycode!=0 or value.physical_keycode!=0) and not (value.unicode>=55296 and value.unicode<=57343)
    if operation == "preedit":
        if not exact(value,["frame","phase","composition_id","text","cursor","anchor"]) or not frame(value.frame) or not _enum(value.phase,["update","clear"]) or not integer(value.composition_id) or not value.text is String or not integer(value.cursor,0,value.text.length()) or not integer(value.anchor,0,value.text.length()): return false
        if value.phase=="clear": return value.text.is_empty() and value.cursor==0 and value.anchor==0
        return committed_text(value.text)
    if operation != "touch" or not exact(value,["frame","phase","contact_id","position"]) or not frame(value.frame) or not _enum(value.phase,["begin","update","end","cancel"]) or not integer(value.contact_id) or not value.position is Array or value.position.size() != 2: return false
    for coordinate in value.position:
        if not (coordinate is int or coordinate is float) or not is_finite(float(coordinate)) or coordinate < 0 or coordinate > 1: return false
    return true

static func _coordinates(value: Variant, low: float, high: float) -> bool:
    if not value is Array or value.size()!=2: return false
    for coordinate in value:
        if not (coordinate is int or coordinate is float) or not is_finite(float(coordinate)) or coordinate<low or coordinate>high: return false
    return true

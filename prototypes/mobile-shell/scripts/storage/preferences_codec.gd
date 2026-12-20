# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Pure bounded JSON metadata codec. Unknown fields remain inert data. No I/O,
## executable/config interpretation, paths, network, lifecycle or app authority.
## Historical mote_template values remain inert extension metadata, never UI settings.
const QuickPanel=preload("res://scripts/quick_panel_layout.gd")
const Field=preload("res://scripts/veil_field.gd")
const VERSION := 1
const LOCALE_VERSION := 2 # Only an explicit language update upgrades the document.
const MAX_BYTES := 49152 # 80 bounded identities with sizes, positions and pin state.
const MAX_DEPTH := 8
const MAX_NODES := 896 # Full Home maps plus up to 40 bounded groups with anchor, title and members.
const MAX_KEY_CHARS := 160 # external:<48-byte backend>:<96-byte app_ref>
const MAX_STRING_CHARS := 1024
const MAX_SAFE_NUMBER := 9007199254740991 # Integer spelling avoids float-literal rounding.
const DEFAULTS := {"quality":"high","reduce_motion":false,"reduce_transparency":false,"dark":false,"keyboard_mode":"local","glass_transparency":65,"glass_blur":10,"glass_tint":"#ffffff","locale":"zh_CN","screen_idle_seconds":300,"wallpaper":"silk","display_size":100}
const Gallery=preload("res://scripts/aether/gallery.gd")
const WALLPAPERS:=Gallery.TITLES
# Older releases reject the entire document on an unknown wallpaper value.
# Keep their known base and store only a bounded, inert extension identifier.
const FIELD_KEY:="plyra_wallpaper_field"
const FIELD_ID:="veil-v1"
const FIELD_IDS:={"veil":FIELD_ID,"ink":"ink-v1"}
const MAX_HOME_TILE_SIZES := 80 # 16 built-ins and a 64-item Host catalogue
const MAX_HOME_TILE_POSITIONS := MAX_HOME_TILE_SIZES
const MAX_HOME_COLUMN := 4*MAX_HOME_TILE_POSITIONS-1
const MAX_HOME_ROW := 9
const LOCAL_KEYS := ["builtin:notes","builtin:chat","builtin:settings","builtin:files","builtin:terminal","builtin:clock","builtin:calculator","builtin:photos","builtin:calendar","builtin:converter","builtin:performance","builtin:weather","builtin:phone","builtin:messages","builtin:contacts","builtin:camera","legacy:terminal","legacy:browser"]

static func _field_token(key:Variant)->String:
    if Gallery.has(key):return key+"-v1"
    return FIELD_IDS.get(key,"") if key is String else ""

static func _field_name(token:Variant)->String:
    if not token is String:return ""
    if token in FIELD_IDS.values():return FIELD_IDS.find_key(token)
    if not token.ends_with("-v1"):return ""
    var key:String=token.trim_suffix("-v1")
    return key if Gallery.has(key) else ""

static func defaults() -> Dictionary:
    return DEFAULTS.duplicate(true)

static func default_document() -> Dictionary:
    return {"version":VERSION,"preferences":defaults()}

static func _failure(reason: String, error: Error = ERR_FILE_CORRUPT) -> Dictionary:
    return {"ok":false,"error":error,"reason":reason,"document":{},"preferences":defaults(),"text":""}

static func _number(value: Variant) -> bool:
    return (value is int or value is float) and is_finite(float(value)) and absf(float(value))<=MAX_SAFE_NUMBER

static func _string(value: Variant, max_chars := MAX_STRING_CHARS) -> bool:
    if not value is String or value.length()>max_chars: return false
    for index in value.length():
        var scalar: int=value.unicode_at(index)
        if scalar==0 or scalar>0x10ffff or (scalar>=0xd800 and scalar<=0xdfff): return false
    return value.to_utf8_buffer().size()<=MAX_BYTES

static func _known(key: String, value: Variant) -> bool:
    if key=="veil_qubits":return Field.valid_count(value)
    if key=="locale": return preload("res://scripts/localization.gd").valid_locale(value)
    if key=="animation_speed": return _number(value) and float(value)==floor(float(value)) and int(value) in preload("res://scripts/phone_motion.gd").SPEEDS
    if key=="display_size": return _number(value) and float(value)==floor(float(value)) and int(value) in preload("res://scripts/gui_metrics.gd").DISPLAY_SIZES
    if key=="screen_idle_seconds": return _number(value) and float(value)==floor(float(value)) and int(value) in [0,30,60,120,300,600,900,1800]
    if key=="wallpaper": return value is String and (WALLPAPERS.has(value) or (value.begins_with("photo:") and preload("res://scripts/storage/photo_store.gd").valid_id(value.trim_prefix("photo:"))))
    if key=="quality": return value is String and value in ["high","low"]
    if key=="keyboard_mode": return value is String and value in ["system","local"]
    if key=="quick_panel": return QuickPanel.valid(value)
    if key=="home_unpinned": return _unpinned(value)
    if key=="home_tile_sizes": return _home_sizes(value)
    if key=="home_tile_positions": return home_positions(value)
    if key=="home_folders":return _folders(value)
    if key in ["glass_transparency","glass_blur"]: return _glass_percentage(value)
    if key=="glass_tint": return _glass_tint(value)
    return key in ["reduce_motion","reduce_transparency","dark","tap_sound"] and value is bool

static func _glass_percentage(value: Variant) -> bool:
    # JSON may decode an integral number as float. Never coerce strings/bools,
    # clamp invalid input, or round a fractional percentage into a valid value.
    return _number(value) and float(value)>=0.0 and float(value)<=100.0 and float(value)==floor(float(value))

static func _glass_tint(value: Variant) -> bool:
    if not value is String or value.length()!=7 or value[0]!="#": return false
    for index in range(1,7):
        if not value[index] in "0123456789abcdef": return false
    return true

static func _token(value: String, limit: int) -> bool:
    if value.is_empty() or value.length()>limit or value in [".",".."]: return false
    for ch in value:
        if not ch in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-": return false
    return true

static func canonical_application_key(key: Variant) -> bool:
    if not key is String: return false
    if key in LOCAL_KEYS: return true
    var parts: PackedStringArray=key.split(":")
    return parts.size()==3 and parts[0]=="external" and _token(parts[1],48) and _token(parts[2],96)

static func _unpinned(value: Variant) -> bool:
    if not value is Array or value.size()>MAX_HOME_TILE_POSITIONS: return false
    var seen: Dictionary={}
    for identity in value:
        if not canonical_application_key(identity) or seen.has(identity): return false
        seen[identity]=true
    return true

static func _folders(value:Variant) -> bool:
    if not value is Dictionary or value.size()!=2 or not value.get("groups") is Array or not value.get("separate") is Array:return false
    if value.groups.size()>MAX_HOME_TILE_POSITIONS/2:return false
    var members:Array=value.separate.duplicate()
    for group in value.groups:
        if not group is Dictionary or group.size()!=(3 if group.has("anchor") else 2) or not group.get("title") is String or not group.get("members") is Array:return false
        if group.has("anchor") and (not group.anchor is String or not group.members.has(group.anchor)):return false
        if not _string(group.title,36) or group.title.strip_edges().is_empty() or group.title!=group.title.strip_escapes():return false
        if group.members.is_empty() or group.members.size()+members.size()>MAX_HOME_TILE_POSITIONS:return false
        members.append_array(group.members)
    return _unpinned(members)

static func _home_sizes(value: Variant) -> bool:
    if not value is Dictionary or value.size()>MAX_HOME_TILE_SIZES: return false
    for key in value:
        var size: Variant=value[key]
        if not canonical_application_key(key) or not _number(size) or not float(size) in [1.0,2.0,4.0]: return false
    return true

static func home_positions(value: Variant) -> bool:
    # Shape only: registered identity, span, overlap and current screen capacity
    # are evaluated by HomeGrid. Unknown canonical identities remain inert data.
    if not value is Dictionary or value.size()>MAX_HOME_TILE_POSITIONS: return false
    for key in value:
        if not canonical_application_key(key): return false
        var point: Variant=value[key]
        if not point is Dictionary or point.size()!=2 or not point.has("column") or not point.has("row"): return false
        for field in point:
            if not field is String or not field in ["column","row"]: return false
        if not _home_coordinate(point.column,MAX_HOME_COLUMN) or not _home_coordinate(point.row,MAX_HOME_ROW): return false
    return true

static func _home_coordinate(value: Variant, high: int) -> bool:
    return _number(value) and float(value)>=0.0 and float(value)<=high and float(value)==floor(float(value))

static func _charge(state: Dictionary, cost: int) -> bool:
    state.bytes+=cost
    return state.bytes<=MAX_BYTES

static func _wire_numbers(value: Variant) -> Variant:
    # Godot scientific float spelling can round an exact large integer during
    # JSON reparse. Emit integral JSON numbers as decimal integers instead.
    if value is float and value==floor(value): return int(value)
    if value is Array:
        var next: Array=[]
        for item in value: next.append(_wire_numbers(item))
        return next
    if value is Dictionary:
        var next: Dictionary={}
        for key in value: next[key]=_wire_numbers(value[key])
        return next
    return value

static func _tree(value: Variant, state: Dictionary, depth: int) -> bool:
    state.nodes+=1
    if state.nodes>MAX_NODES or depth>MAX_DEPTH: return false
    if value==null or value is bool: return _charge(state,JSON.stringify(value).length())
    if value is int or value is float: return _number(value) and _charge(state,JSON.stringify(_wire_numbers(value),"",true,true).length())
    if value is String: return _string(value) and _charge(state,JSON.stringify(value).to_utf8_buffer().size())
    if value is Array:
        if value.size()>MAX_NODES or not _charge(state,2+maxi(0,value.size()-1)): return false
        for item in value:
            if not _tree(item,state,depth+1): return false
        return true
    if value is Dictionary:
        if value.size()>MAX_NODES or not _charge(state,2+value.size()+maxi(0,value.size()-1)): return false
        for key in value:
            if not _string(key,MAX_KEY_CHARS) or not _charge(state,JSON.stringify(key).to_utf8_buffer().size()) or not _tree(value[key],state,depth+1): return false
        return true
    return false

static func _document_reason(data: Variant) -> String:
    if not data is Dictionary: return "invalid_document"
    if not _tree(data,{"nodes":0,"bytes":0},0): return "metadata_limit_or_type"
    var version: Variant=data.get("version")
    if not _number(version) or float(version) not in [float(VERSION),float(LOCALE_VERSION)]: return "invalid_version"
    if not data.get("preferences") is Dictionary: return "invalid_preferences"
    for key in DEFAULTS:
        # locale did not belong to the original v1 contract. Retain any bounded
        # old JSON value as inert extension metadata, never as a live language.
        if key=="locale" and float(version)==VERSION: continue
        if data.preferences.has(key) and not _known(key,data.preferences[key]): return "invalid_known_preference"
    if data.preferences.has("home_unpinned") and not _unpinned(data.preferences.home_unpinned): return "invalid_home_unpinned"
    if data.preferences.has("home_tile_sizes") and not _home_sizes(data.preferences.home_tile_sizes): return "invalid_home_tile_sizes"
    if data.preferences.has("home_tile_positions") and not home_positions(data.preferences.home_tile_positions): return "invalid_home_tile_positions"
    return ""

static func _known_values(data: Dictionary) -> Dictionary:
    var known:=defaults()
    for key in DEFAULTS:
        if key=="locale" and float(data.version)==VERSION and data.preferences.has(key) and not _known(key,data.preferences[key]): continue
        if data.preferences.has(key): known[key]=data.preferences[key]
    # Dictionary dot insertion creates a StringName key, which is not a JSON
    # String key and would make this known snapshot fail update_known on reuse.
    # A pre-existing extension with a different shape stays inert and does
    # not block recovery of unrelated user choices.
    if _known("animation_speed",data.preferences.get("animation_speed")):known["animation_speed"]=int(data.preferences.animation_speed)
    if _known("tap_sound",data.preferences.get("tap_sound")):known["tap_sound"]=data.preferences.tap_sound
    # Optional extension. Preserve unknown data without activating a circuit
    # for malformed or out-of-range values. Old profiles default to four.
    if _known("veil_qubits",data.preferences.get("veil_qubits")):known["veil_qubits"]=int(data.preferences.veil_qubits)
    var field:=_field_name(data.preferences.get(FIELD_KEY))
    if known.wallpaper=="silk" and not field.is_empty():known["wallpaper"]=field
    if QuickPanel.valid(data.preferences.get("quick_panel")): known["quick_panel"]=data.preferences.quick_panel.duplicate(true)
    if _folders(data.preferences.get("home_folders")):known["home_folders"]=data.preferences.home_folders.duplicate(true)
    if data.preferences.has("home_unpinned"): known["home_unpinned"]=data.preferences.home_unpinned.duplicate()
    if data.preferences.has("home_tile_sizes"): known["home_tile_sizes"]=data.preferences.home_tile_sizes.duplicate(true)
    if data.preferences.has("home_tile_positions"): known["home_tile_positions"]=data.preferences.home_tile_positions.duplicate(true)
    return known

static func _numeric_roundtrip(source: Variant, parsed: Variant, state: Dictionary, depth: int) -> bool:
    state.nodes+=1
    if depth>MAX_DEPTH or state.nodes>MAX_NODES: return false
    if source is int or source is float:
        if not _number(parsed): return false
        # JSON numbers have no int/float subtype, and signed zero is emitted as
        # zero by _wire_numbers. Other values must retain the exact double bits.
        if float(source)==0.0 and float(parsed)==0.0: return true
        return PackedFloat64Array([source]).to_byte_array()==PackedFloat64Array([parsed]).to_byte_array()
    if source is Array:
        if not parsed is Array or source.size()!=parsed.size(): return false
        for index in source.size():
            if not _numeric_roundtrip(source[index],parsed[index],state,depth+1): return false
        return true
    if source is Dictionary:
        if not parsed is Dictionary or source.size()!=parsed.size(): return false
        for key in source:
            if not parsed.has(key) or not _numeric_roundtrip(source[key],parsed[key],state,depth+1): return false
        return true
    return typeof(source)==typeof(parsed) and source==parsed

static func encode(data: Variant) -> Dictionary:
    var reason:=_document_reason(data)
    if not reason.is_empty(): return _failure(reason,ERR_INVALID_PARAMETER)
    var token:=_field_token(data.preferences.get("wallpaper"))
    if not token.is_empty():
        data=data.duplicate(true)
        data.preferences[FIELD_KEY]=token
        data.preferences["wallpaper"]="silk"
        if not _document_reason(data).is_empty():return _failure("metadata_limit_or_type",ERR_INVALID_PARAMETER)
    # Full precision alone is insufficient on engines whose number reader can
    # underflow or round this spelling differently. Reject the entire document
    # when exact nonzero numeric values cannot survive the actual native reader.
    # Formatting, numeric spelling, int/float subtype and signed zero are not kept.
    var text:=JSON.stringify(_wire_numbers(data),"",true,true)
    if text.to_utf8_buffer().size()>MAX_BYTES: return _failure("serialization_over_budget",ERR_OUT_OF_MEMORY)
    if not _raw_valid(text): return _failure("numeric_roundtrip_unsupported",ERR_INVALID_PARAMETER)
    var parser:=JSON.new()
    if parser.parse(text)!=OK or not _numeric_roundtrip(data,parser.data,{"nodes":0},0):
        return _failure("numeric_roundtrip_unsupported",ERR_INVALID_PARAMETER)
    return {"ok":true,"error":OK,"reason":"ok","document":data.duplicate(true),"preferences":_known_values(data),"text":text}

static func update_known(data: Variant, changes: Variant) -> Dictionary:
    var reason:=_document_reason(data)
    if not reason.is_empty(): return _failure(reason,ERR_INVALID_PARAMETER)
    if not changes is Dictionary or changes.size()>DEFAULTS.size()+6: return _failure("invalid_changes",ERR_INVALID_PARAMETER)
    for key in changes:
        if not key is String or not _known(key,changes[key]): return _failure("invalid_known_update",ERR_INVALID_PARAMETER)
    var next: Dictionary=data.duplicate(true)
    for key in changes: next.preferences[key]=changes[key]
    if changes.has("wallpaper") and _field_token(changes.wallpaper).is_empty() and not _field_name(next.preferences.get(FIELD_KEY)).is_empty():
        next.preferences.erase(FIELD_KEY)
    # Callers must omit locale from an unrelated full-settings save. Supplying
    # it explicitly is user language intent, not permission to reinterpret v1.
    if changes.has("locale"): next["version"]=LOCALE_VERSION
    return encode(next)

static func decode(raw: Variant) -> Dictionary:
    if not _string(raw,MAX_BYTES) or raw.to_utf8_buffer().size()>MAX_BYTES: return _failure("input_limit_or_type")
    if not _raw_valid(raw): return _failure("invalid_or_duplicate_json")
    var parser:=JSON.new()
    if parser.parse(raw)!=OK: return _failure("invalid_json")
    var reason:=_document_reason(parser.data)
    if not reason.is_empty(): return _failure(reason)
    return encode(parser.data)

static func decode_bytes(raw: Variant) -> Dictionary:
    if not raw is PackedByteArray or raw.size()>MAX_BYTES or not _utf8(raw): return _failure("input_limit_or_encoding")
    return decode(raw.get_string_from_utf8())

static func _utf8(bytes: PackedByteArray) -> bool:
    var index:=0
    while index<bytes.size():
        var head: int=bytes[index]
        if head<0x80:
            if head==0: return false
            index+=1;continue
        var width:=2 if head>=0xc2 and head<=0xdf else (3 if head>=0xe0 and head<=0xef else (4 if head>=0xf0 and head<=0xf4 else 0))
        if width==0 or width>bytes.size()-index: return false
        for offset in range(1,width):
            if bytes[index+offset]<0x80 or bytes[index+offset]>0xbf: return false
        var second: int=bytes[index+1]
        if (head==0xe0 and second<0xa0) or (head==0xed and second>=0xa0) or (head==0xf0 and second<0x90) or (head==0xf4 and second>0x8f): return false
        index+=width
    return true

static func _space(raw: String, state: Dictionary) -> void:
    while state.at<raw.length() and raw[state.at] in [" ","\t","\r","\n"]: state.at+=1

static func _hex4(raw: String, at: int) -> int:
    if at+4>raw.length(): return -1
    var value:=0
    for index in range(at,at+4):
        var digit: int="0123456789abcdef".find(raw[index].to_lower())
        if digit<0: return -1
        value=value*16+digit
    return value

static func _scan_string(raw: String, state: Dictionary) -> Dictionary:
    if state.at>=raw.length() or raw[state.at]!='"': return {"ok":false}
    var start: int=state.at
    state.at+=1
    while state.at<raw.length():
        var scalar: int=raw.unicode_at(state.at)
        var ch: String=raw[state.at]
        if ch=='"':
            state.at+=1
            var decoded: Variant=JSON.parse_string(raw.substr(start,state.at-start))
            return {"ok":_string(decoded),"value":decoded}
        if scalar<32 or (scalar>=0xd800 and scalar<=0xdfff): return {"ok":false}
        if ch=="\\":
            state.at+=1
            if state.at>=raw.length(): return {"ok":false}
            var escape: String=raw[state.at]
            if escape=="u":
                var code:=_hex4(raw,state.at+1)
                if code<0 or code==0 or (code>=0xdc00 and code<=0xdfff): return {"ok":false}
                state.at+=4
                if code>=0xd800 and code<=0xdbff:
                    if state.at+6>=raw.length() or raw.substr(state.at+1,2)!="\\u": return {"ok":false}
                    var low:=_hex4(raw,state.at+3)
                    if low<0xdc00 or low>0xdfff: return {"ok":false}
                    state.at+=6
            elif not escape in ['"',"\\","/","b","f","n","r","t"]: return {"ok":false}
        state.at+=1
    return {"ok":false}

static func _scan_number(raw: String, state: Dictionary) -> bool:
    var start: int=state.at
    if raw[state.at]=="-": state.at+=1
    if state.at>=raw.length(): return false
    if raw[state.at]=="0": state.at+=1
    elif raw[state.at] in "123456789":
        while state.at<raw.length() and raw[state.at] in "0123456789": state.at+=1
    else: return false
    if state.at<raw.length() and raw[state.at]==".":
        state.at+=1
        var fraction: int=state.at
        while state.at<raw.length() and raw[state.at] in "0123456789": state.at+=1
        if fraction==state.at: return false
    if state.at<raw.length() and raw[state.at] in ["e","E"]:
        state.at+=1
        if state.at<raw.length() and raw[state.at] in ["+","-"]: state.at+=1
        var exponent: int=state.at
        while state.at<raw.length() and raw[state.at] in "0123456789": state.at+=1
        if exponent==state.at: return false
        var exponent_digits:=raw.substr(exponent,state.at-exponent).trim_prefix("0")
        if exponent_digits.length()>3 or exponent_digits.to_int()>308: return false
    var token:=raw.substr(start,state.at-start)
    var number:=token.to_float()
    # Reject unsafe values before the full native parser can emit overflow noise.
    if not _number(number): return false
    if number==0.0:
        var mantissa:=token.to_lower().get_slice("e",0)
        for digit in mantissa:
            if digit in "123456789": return false
    return _number(number)

static func _scan_value(raw: String, state: Dictionary, depth: int) -> bool:
    _space(raw,state);state.nodes+=1
    if depth>MAX_DEPTH or state.nodes>MAX_NODES or state.at>=raw.length(): return false
    var ch: String=raw[state.at]
    if ch=='"': return _scan_string(raw,state).ok
    if ch=="{" or ch=="[":
        var object:=ch=="{"
        var close: String="}" if object else "]"
        var keys: Dictionary={}
        state.at+=1;_space(raw,state)
        if state.at<raw.length() and raw[state.at]==close: state.at+=1;return true
        while state.at<raw.length():
            if object:
                var key:=_scan_string(raw,state)
                if not key.ok or not _string(key.value,MAX_KEY_CHARS) or keys.has(key.value): return false
                keys[key.value]=true;_space(raw,state)
                if state.at>=raw.length() or raw[state.at]!=":": return false
                state.at+=1
            if not _scan_value(raw,state,depth+1): return false
            _space(raw,state)
            if state.at>=raw.length(): return false
            if raw[state.at]==close: state.at+=1;return true
            if raw[state.at]!=",": return false
            state.at+=1;_space(raw,state)
        return false
    for literal in ["true","false","null"]:
        if raw.substr(state.at,literal.length())==literal: state.at+=literal.length();return true
    return _scan_number(raw,state)

static func _raw_valid(raw: String) -> bool:
    var state: Dictionary={"at":0,"nodes":0}
    if not _scan_value(raw,state,0): return false
    _space(raw,state)
    return state.at==raw.length()

# FVPROV1 23442 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJlNzIxMzUxOGE2Zjc3MzFiZmE1MTZmNzVmOTZhMzdiMzkyMDc2NGIxNjljYjg3ZTAxNTRlNDMxMzNjMWUzOTc4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3N0b3JhZ2UvcHJlZmVyZW5jZXNfY29kZWMuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJjMjc0ZDI4ZjljZTRhMWIwN2I1YjJkZmMwODVjMjQ3NmNkM2M1ZjRiZmJiZmVmYzk2YjVjYTc3NjYzOTgzMTkzYWNlNTlhNDI1N2Q5MzRiMWJhMzA1Y2M5MmY3NTMzMjU2NzU5ZTYzZmQ3MmU2YzkwYzJkZmIzMmViNzE3YTIwNCJ9XX1d FVPROV1-END

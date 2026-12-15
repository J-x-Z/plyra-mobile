# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Pure bounded JSON reader, extracted from frozen mainline 7d0a20e292ff87154f035eee59779d1c7d4ddd54.
## No Envelope crypto, transport, discovery, I/O or application authority is imported.
## Parser functions remain byte-identical; the Mobile maximum is 32 KiB.
const MAX_JSON_BYTES := 32768
const MAX_JSON_DEPTH := 16
const MAX_JSON_VALUES := 8192
const MAX_JSON_KEY_CHARACTERS := 256
const MAX_JSON_DECIMAL_ORDER := 300

static func strict_utf8(bytes: PackedByteArray, limit: int) -> bool:
    # RFC 3629 scalar encoding, before native decoding can emit diagnostics.
    # NUL is outside this data plane, even though it is a Unicode scalar.
    if limit < 0 or limit > MAX_JSON_BYTES or bytes.size() > limit: return false
    # Godot silently consumes a leading BOM. Preserve exact byte semantics.
    if bytes.size() >= 3 and bytes[0] == 239 and bytes[1] == 187 and bytes[2] == 191: return false
    var i := 0
    while i < bytes.size():
        var first: int = bytes[i]
        if first < 128:
            if first == 0: return false
            i += 1; continue
        var count := 0
        var low := 128
        var high := 191
        if first >= 194 and first <= 223: count = 2
        elif first >= 224 and first <= 239:
            count = 3
            if first == 224: low = 160
            elif first == 237: high = 159
        elif first >= 240 and first <= 244:
            count = 4
            if first == 240: low = 144
            elif first == 244: high = 143
        else: return false
        if i + count > bytes.size() or bytes[i + 1] < low or bytes[i + 1] > high: return false
        for offset in range(2, count):
            if bytes[i + offset] < 128 or bytes[i + offset] > 191: return false
        i += count
    return true

static func _json_space(state: Dictionary) -> void:
    var text: String = state.text
    while state.index < text.length() and text.unicode_at(state.index) in [9, 10, 13, 32]: state.index += 1

static func _json_take(state: Dictionary, code: int) -> bool:
    var text: String = state.text
    if state.index >= text.length() or text.unicode_at(state.index) != code: return false
    state.index += 1
    return true

static func _json_hex4(state: Dictionary) -> int:
    var text: String = state.text
    if state.index + 4 > text.length(): return -1
    var value := 0
    for ignored in range(4):
        var code := text.unicode_at(state.index)
        state.index += 1
        var digit := code - 48 if code >= 48 and code <= 57 else (code - 65 + 10 if code >= 65 and code <= 70 else (code - 97 + 10 if code >= 97 and code <= 102 else -1))
        if digit < 0: return -1
        value = (value << 4) | digit
    return value

static func _json_string(state: Dictionary, key := false) -> Dictionary:
    if not _json_take(state, 34): return {"ok": false}
    var text: String = state.text
    var decoded := ""
    while state.index < text.length():
        var code := text.unicode_at(state.index)
        state.index += 1
        if code == 34: return {"ok": true, "key": decoded}
        if code < 32: return {"ok": false}
        if code == 92:
            if state.index >= text.length(): return {"ok": false}
            var escape := text.unicode_at(state.index)
            state.index += 1
            if escape == 117:
                code = _json_hex4(state)
                if code < 1: return {"ok": false}
                if code >= 55296 and code <= 56319:
                    if not _json_take(state, 92) or not _json_take(state, 117): return {"ok": false}
                    var low := _json_hex4(state)
                    if low < 56320 or low > 57343: return {"ok": false}
                    code = 65536 + ((code - 55296) << 10) + low - 56320
                elif code >= 56320 and code <= 57343: return {"ok": false}
            elif escape in [34, 47, 92]: code = escape
            elif escape in [98, 102, 110, 114, 116]: code = {98: 8, 102: 12, 110: 10, 114: 13, 116: 9}[escape]
            else: return {"ok": false}
        if key:
            if decoded.length() >= MAX_JSON_KEY_CHARACTERS: return {"ok": false}
            decoded += String.chr(code)
    return {"ok": false}

static func _json_digit(state: Dictionary) -> bool:
    var text: String = state.text
    return state.index < text.length() and text.unicode_at(state.index) >= 48 and text.unicode_at(state.index) <= 57

static func _json_number(state: Dictionary) -> bool:
    var text: String = state.text
    var start: int = state.index
    _json_take(state, 45)
    var mantissa_start: int = state.index
    if _json_take(state, 48): pass
    elif state.index < text.length() and text.unicode_at(state.index) >= 49 and text.unicode_at(state.index) <= 57:
        while _json_digit(state): state.index += 1
    else: return false
    var integer_end: int = state.index
    if _json_take(state, 46):
        if not _json_digit(state): return false
        while _json_digit(state): state.index += 1
    var mantissa_end: int = state.index
    var exponent := 0
    if _json_take(state, 101) or _json_take(state, 69):
        var negative := false
        if not _json_take(state, 43): negative = _json_take(state, 45)
        if not _json_digit(state): return false
        while _json_digit(state):
            exponent = exponent * 10 + text.unicode_at(state.index) - 48
            if exponent > MAX_JSON_DECIMAL_ORDER: return false
            state.index += 1
        if negative: exponent = -exponent
    var length: int = state.index - start
    if length > 128: return false
    var digit_position := 0
    var first_nonzero := -1
    for index in range(mantissa_start, mantissa_end):
        var code := text.unicode_at(index)
        if code == 46: continue
        if first_nonzero < 0 and code != 48: first_nonzero = digit_position
        digit_position += 1
    if first_nonzero >= 0:
        var decimal_order := exponent + integer_end - mantissa_start - first_nonzero - 1
        if absi(decimal_order) > MAX_JSON_DECIMAL_ORDER: return false
    return is_finite(text.substr(start, length).to_float())

static func _json_value(state: Dictionary, depth: int) -> bool:
    if depth > MAX_JSON_DEPTH or state.values >= MAX_JSON_VALUES: return false
    state.values += 1
    _json_space(state)
    var text: String = state.text
    if state.index >= text.length(): return false
    var code := text.unicode_at(state.index)
    if code == 34: return _json_string(state).ok
    if code == 123:
        state.index += 1; _json_space(state)
        if _json_take(state, 125): return true
        var keys := {}
        while true:
            var key := _json_string(state, true)
            if not key.ok or keys.has(key.key): return false
            keys[key.key] = true
            _json_space(state)
            if not _json_take(state, 58) or not _json_value(state, depth + 1): return false
            _json_space(state)
            if _json_take(state, 125): return true
            if not _json_take(state, 44): return false
            _json_space(state)
    if code == 91:
        state.index += 1; _json_space(state)
        if _json_take(state, 93): return true
        while true:
            if not _json_value(state, depth + 1): return false
            _json_space(state)
            if _json_take(state, 93): return true
            if not _json_take(state, 44): return false
    for literal in ["true", "false", "null"]:
        if text.substr(state.index, literal.length()) == literal:
            state.index += literal.length(); return true
    return _json_number(state)

static func decode_json(bytes: PackedByteArray, limit: int) -> Dictionary:
    # Bounded complete grammar scan, including unescaped duplicate keys and
    # paired Unicode escapes, precedes Godot's permissive native JSON parser.
    if bytes.is_empty() or not strict_utf8(bytes, limit): return {"error": ERR_INVALID_DATA}
    var text := bytes.get_string_from_utf8()
    var state := {"text": text, "index": 0, "values": 0}
    if not _json_value(state, 0): return {"error": ERR_INVALID_DATA}
    _json_space(state)
    if state.index != text.length(): return {"error": ERR_INVALID_DATA}
    var parser := JSON.new()
    if parser.parse(text) != OK: return {"error": ERR_INVALID_DATA}
    return {"error": OK, "value": parser.data}


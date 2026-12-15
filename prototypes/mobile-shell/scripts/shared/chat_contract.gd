# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Bounded plain-text contract adapted from Grove chat_router, baseline d504beb.
## No message carries application commands, resource paths, scripts or actor authority.
const StrictJSON = preload("res://scripts/shared/strict_json.gd")
const VERSION := 1
const MAX_CHARS := 160
const MAX_BYTES := 640
const MAX_PACKET_BYTES := 2048
const MAX_PEERS := 8
const MAX_HISTORY := 64
const MIN_INTERVAL_MS := 1000
const DELIVERY_TIMEOUT_MS := 3000
const MAX_SEQUENCE := 2147483647
const RESULT_REASONS := ["accepted", "rate", "invalid", "inactive", "disconnected", "timeout", "send_failed", "busy"]

static func exact_keys(value: Dictionary, allowed: Array) -> bool:
    if value.size() != allowed.size(): return false
    for key in value:
        if not key is String or not key in allowed: return false
    return true

static func valid_text(value: Variant, max_chars := MAX_CHARS, max_bytes := MAX_BYTES) -> bool:
    if not value is String or value.strip_edges().is_empty() or value.length() > max_chars or value.to_utf8_buffer().size() > max_bytes: return false
    for ch in value:
        var code: int = ch.unicode_at(0)
        if code < 32 or (code >= 127 and code <= 159) or code in [0x2028,0x2029,0x202a,0x202b,0x202c,0x202d,0x202e,0x2068,0x2069,0x2066,0x2067]: return false
    return true

static func valid_name(value: Variant) -> bool:
    return valid_text(value,24,96)

static func valid_room(value: Variant) -> bool:
    if not value is String or value.is_empty() or value.length() > 32: return false
    for ch in value:
        if not ch in "abcdefghijklmnopqrstuvwxyz0123456789_-": return false
    return true

static func valid_epoch(value: Variant) -> bool:
    if not value is String or value.length() != 32: return false
    for ch in value:
        if not ch in "0123456789abcdef": return false
    return true

static func valid_sequence(value: Variant) -> bool:
    # JSON numbers arrive as floats; only finite, exact bounded integers qualify.
    return (value is int or value is float) and is_finite(float(value)) and float(value) == floor(float(value)) and value >= 1 and value <= MAX_SEQUENCE

static func private_address(value: String) -> bool:
    if value == "::1": return true
    if not value.is_valid_ip_address() or value.contains(":"): return false
    var parts := value.split(".")
    if parts.size() != 4: return false
    var a := int(parts[0]); var b := int(parts[1])
    return a == 127 or a == 10 or (a == 192 and b == 168) or (a == 172 and b >= 16 and b <= 31)

static func new_epoch() -> String:
    return Crypto.new().generate_random_bytes(16).hex_encode()

static func decode(bytes: PackedByteArray) -> Dictionary:
    # Complete bounded grammar/Unicode/number scan runs before native JSON.
    var decoded:=StrictJSON.decode_json(bytes,MAX_PACKET_BYTES)
    if decoded.error != OK: return {}
    var value: Variant=decoded.value
    if not value is Dictionary or not valid_sequence(value.get("v")) or value.v != VERSION or not value.get("kind") is String: return {}
    return value

static func _unique_object_keys(raw: String) -> bool:
    # Compatibility helper now validates the whole strict JSON grammar, not
    # just duplicate keys. Storage UTF8 helper below retains its larger budget.
    return StrictJSON.decode_json(raw.to_utf8_buffer(),StrictJSON.MAX_JSON_BYTES).error == OK

static func _valid_utf8(bytes: PackedByteArray) -> bool:
    var index := 0
    while index < bytes.size():
        var head: int = bytes[index]
        if head < 0x80: index += 1; continue
        var length := 0
        if head >= 0xc2 and head <= 0xdf: length = 2
        elif head >= 0xe0 and head <= 0xef: length = 3
        elif head >= 0xf0 and head <= 0xf4: length = 4
        else: return false
        if index + length > bytes.size(): return false
        for offset in range(1,length):
            if bytes[index + offset] < 0x80 or bytes[index + offset] > 0xbf: return false
        var second: int = bytes[index + 1]
        if (head == 0xe0 and second < 0xa0) or (head == 0xed and second >= 0xa0) or (head == 0xf0 and second < 0x90) or (head == 0xf4 and second > 0x8f): return false
        index += length
    return true

static func chat_packet(value: Dictionary, epoch: String) -> bool:
    return exact_keys(value,["v","kind","epoch","seq","text"]) and valid_sequence(value.v) and value.v == VERSION and value.kind is String and value.kind == "chat" and valid_epoch(value.epoch) and value.epoch == epoch and valid_sequence(value.seq) and valid_text(value.text)

static func delivery(status: String, request: int, text: String, reason: String) -> Dictionary:
    return {"status":status,"request":request,"text":text,"reason":reason}

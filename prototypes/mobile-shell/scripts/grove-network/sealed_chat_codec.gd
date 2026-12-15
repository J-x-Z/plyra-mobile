# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Explicit pre-shared pair keys, never passwords or network-supplied key material.
## RFC 7518 A128CBC-HS256 content encryption; not a JWE/BitChat/Noise protocol.
const Format = preload("res://scripts/grove-network/envelope_format.gd")
var peer_secrets: Dictionary = {}

func set_peer_secret(peer_id: String, secret: PackedByteArray) -> bool:
    if not Format.hex_string(peer_id, 64) or secret.size() != 32: return false
    peer_secrets[peer_id] = secret.duplicate()
    return true

func clear() -> void:
    # Godot does not promise secure erasure of prior copies or the process heap.
    peer_secrets.clear()

static func hkdf(ikm: PackedByteArray, salt: PackedByteArray, info: PackedByteArray, length: int) -> PackedByteArray:
    if length < 1 or length > 64: return PackedByteArray()
    var crypto := Crypto.new()
    var prk := crypto.hmac_digest(HashingContext.HASH_SHA256, salt, ikm)
    var first := crypto.hmac_digest(HashingContext.HASH_SHA256, prk, info + PackedByteArray([1]))
    var second := crypto.hmac_digest(HashingContext.HASH_SHA256, prk, first + info + PackedByteArray([2]))
    return (first + second).slice(0, length)

func _key(message: Dictionary, peer_id: String) -> PackedByteArray:
    if not peer_secrets.has(peer_id): return PackedByteArray()
    var info := JSON.stringify(["PlyraChatContent:1", message.author, message.recipient]).to_utf8_buffer()
    return hkdf(peer_secrets[peer_id], message.scope.hex_decode(), info, 32)

static func _al(aad: PackedByteArray) -> PackedByteArray:
    var bits := aad.size() * 8
    var result := PackedByteArray()
    for shift in [56, 48, 40, 32, 24, 16, 8, 0]: result.append((bits >> shift) & 255)
    return result

static func encrypt(key: PackedByteArray, iv: PackedByteArray, aad: PackedByteArray, plain: PackedByteArray) -> PackedByteArray:
    if key.size() != 32 or iv.size() != 16 or plain.size() > Format.MAX_TEXT_BYTES: return PackedByteArray()
    var padded := plain.duplicate()
    var padding := 16 - padded.size() % 16
    for ignored in range(padding): padded.append(padding)
    var aes := AESContext.new()
    if aes.start(AESContext.MODE_CBC_ENCRYPT, key.slice(16, 32), iv) != OK: return PackedByteArray()
    var cipher := aes.update(padded)
    aes.finish()
    var tag := Crypto.new().hmac_digest(HashingContext.HASH_SHA256, key.slice(0, 16), aad + iv + cipher + _al(aad)).slice(0, 16)
    return iv + cipher + tag

static func decrypt(key: PackedByteArray, aad: PackedByteArray, sealed: PackedByteArray) -> PackedByteArray:
    if key.size() != 32 or sealed.size() < 48 or sealed.size() > Format.MAX_BODY_BYTES or sealed.size() % 16 != 0: return PackedByteArray()
    var iv := sealed.slice(0, 16)
    var cipher := sealed.slice(16, sealed.size() - 16)
    var tag := Crypto.new().hmac_digest(HashingContext.HASH_SHA256, key.slice(0, 16), aad + iv + cipher + _al(aad)).slice(0, 16)
    if not Crypto.new().constant_time_compare(tag, sealed.slice(sealed.size() - 16)): return PackedByteArray()
    # Authenticate before decrypting, checking padding or decoding UTF-8.
    var aes := AESContext.new()
    if aes.start(AESContext.MODE_CBC_DECRYPT, key.slice(16, 32), iv) != OK: return PackedByteArray()
    var padded := aes.update(cipher)
    aes.finish()
    if padded.is_empty(): return PackedByteArray()
    var padding: int = padded[padded.size() - 1]
    if padding < 1 or padding > 16 or padding > padded.size(): return PackedByteArray()
    for i in range(padded.size() - padding, padded.size()):
        if padded[i] != padding: return PackedByteArray()
    return padded.slice(0, padded.size() - padding)

func seal(message: Dictionary, text: String) -> String:
    if not Format.valid_text(text): return ""
    var key := _key(message, message.recipient)
    var iv := Crypto.new().generate_random_bytes(16)
    return encrypt(key, iv, Format.header(message), text.to_utf8_buffer()).hex_encode()

func open(message: Dictionary) -> Dictionary:
    var plain := decrypt(_key(message, message.author), Format.header(message), message.body.hex_decode())
    if plain.is_empty() or not Format.strict_utf8(plain, Format.MAX_TEXT_BYTES): return {"error": ERR_INVALID_DATA}
    var text := plain.get_string_from_utf8()
    if text.to_utf8_buffer() != plain or not Format.valid_text(text): return {"error": ERR_INVALID_DATA}
    return {"error": OK, "text": text}

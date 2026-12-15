# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Signed ciphertext and signed commit receipts; never world actions or raw input.
const Format = preload("res://scripts/grove-network/envelope_format.gd")
const MemoryStore = preload("res://scripts/grove-network/envelope_memory_store.gd")
const MAX_RECORDS := 128
const MAX_PEERS := 8
const RETRY_SECONDS := 2
const MAX_ATTEMPTS_PER_LINK := 8
const MAX_FRAMES_PER_TICK := 8
signal received(message: Dictionary)
signal delivery_changed(id: String, state: String, reason: String)
signal changed()
var enabled := false
var relay_enabled := false
var configured := false
var identity := ""
var scope := ""
var private_key: CryptoKey
var pins: Dictionary = {}
var codec: RefCounted
var store: RefCounted
var records: Dictionary = {}
var peers: Dictionary = {}
var attempts: Dictionary = {}
var rates: Dictionary = {}
var clock := 0
var last_error := ""
var last_tick := -1
var flush_needed := true
var peer_cursor := 0
var counters := {"accepted": 0, "duplicates": 0, "rejected": 0, "sent_frames": 0, "received_messages": 0}

func configure(key: CryptoKey, trusted_public_keys: Array, scope_id: String, content_codec: RefCounted = null, storage: RefCounted = null) -> Error:
    if configured or enabled or key == null or key.is_public_only() or not Format.hex_string(scope_id, 64) or trusted_public_keys.size() > 32: return ERR_INVALID_PARAMETER
    var own := Format.fingerprint(key)
    if not Format.hex_string(own, 64) or not Format.valid_public_key(key): return ERR_INVALID_DATA
    var proof := Crypto.new().sign(HashingContext.HASH_SHA256, "PlyraEnvelopeIdentity:1".sha256_buffer(), key)
    if proof.size() != 256: return ERR_INVALID_DATA
    var next_pins := {}
    for public_key in trusted_public_keys:
        if not public_key is CryptoKey or not public_key.is_public_only() or not Format.valid_public_key(public_key): return ERR_INVALID_DATA
        var id := Format.fingerprint(public_key)
        if not Format.hex_string(id, 64) or next_pins.has(id): return ERR_INVALID_DATA
        next_pins[id] = public_key
    var own_public := CryptoKey.new()
    if own_public.load_from_string(key.save_to_string(true), true) != OK: return ERR_INVALID_DATA
    next_pins[own] = own_public
    private_key = key; identity = own; pins = next_pins; scope = scope_id; codec = content_codec
    store = storage if storage != null else MemoryStore.new()
    if not store.has_method("read") or not store.has_method("commit"): return ERR_INVALID_PARAMETER
    var source: Dictionary = store.read()
    if source.get("error", ERR_INVALID_DATA) != OK: last_error = "store_read"; return source.error
    if not source.value.is_empty():
        if not valid_document(source.value): last_error = "store_invalid"; return ERR_INVALID_DATA
        clock = int(source.value.clock)
        for record in source.value.records: records[Format.identity_key(record.message)] = record.duplicate(true)
    configured = true
    return OK

func valid_document(value: Variant) -> bool:
    if not Format.exact_fields(value, ["v", "plane", "scope", "identity", "clock", "records"]): return false
    if not Format.integer(value.v, Format.VERSION, Format.VERSION) or not Format.string_equal(value.plane, Format.PLANE) or not Format.string_equal(value.scope, scope) or not Format.string_equal(value.identity, identity) or not Format.integer(value.clock, 0, Format.MAX_TIME): return false
    if not value.records is Array or value.records.size() > MAX_RECORDS: return false
    var seen := {}
    for record in value.records:
        if not Format.exact_fields(record, ["message", "hops", "received", "receipt"]) or not record.received is bool or not Format.integer(record.hops, 0, Format.MAX_HOPS): return false
        if not _valid_message(record.message, 0, false) or record.hops > record.message.hop_limit: return false
        var id := Format.identity_key(record.message)
        if seen.has(id): return false
        seen[id] = true
        if not record.receipt is Dictionary: return false
        if not record.receipt.is_empty() and not _matching_receipt(record.receipt, record.message, 0, false): return false
        if record.received and (record.message.recipient != identity or record.receipt.is_empty()): return false
    return JSON.stringify(value).to_utf8_buffer().size() <= 524288

func _document(next: Dictionary, now: int) -> Dictionary:
    return {"v": Format.VERSION, "plane": Format.PLANE, "scope": scope, "identity": identity, "clock": now, "records": next.values().duplicate(true)}

func _commit(next: Dictionary, now: int) -> bool:
    var error: Error = store.commit(_document(next, now))
    if error != OK: last_error = "store_write:" + str(error); changed.emit(); return false
    records = next; clock = maxi(clock, now); last_error = ""; flush_needed = true
    changed.emit()
    return true

func _now(at: int) -> int:
    return maxi(clock, int(Time.get_unix_time_from_system()) if at < 0 else at)

func set_enabled(value: bool) -> bool:
    if value and not configured: return false
    enabled = value
    if not value: peers.clear(); attempts.clear(); rates.clear()
    changed.emit()
    return true

func set_relay_enabled(value: bool) -> void:
    relay_enabled = value
    flush_needed = true
    changed.emit()

func queue_text(recipient: String, text: String, ttl := 3600, at := -1) -> Dictionary:
    if not enabled or not configured: return {"ok": false, "reason": "disabled"}
    if codec == null or not pins.has(recipient) or recipient == identity or not Format.valid_text(text) or ttl < 1 or ttl > Format.MAX_TTL: return {"ok": false, "reason": "invalid"}
    var now := _now(at)
    _expire(now)
    if records.size() >= MAX_RECORDS: return {"ok": false, "reason": "quota"}
    var id := Crypto.new().generate_random_bytes(16).hex_encode()
    var message := {"v": Format.VERSION, "plane": Format.PLANE, "scope": scope, "id": id, "author": identity, "recipient": recipient, "issued": now, "expires": now + ttl, "hop_limit": Format.MAX_HOPS, "kind": Format.CHAT_KIND, "body": "", "signature": ""}
    message.body = codec.seal(message, text)
    if message.body.is_empty() or not Format.sign(message, private_key) or not _valid_message(message, now): return {"ok": false, "reason": "seal"}
    var next := records.duplicate(true)
    next[Format.identity_key(message)] = {"message": message, "hops": 0, "received": false, "receipt": {}}
    if not _commit(next, now): return {"ok": false, "reason": "store_write"}
    delivery_changed.emit(id, "queued", "")
    return {"ok": true, "id": id, "state": "queued"} # Not delivery, even if a socket is live.

func _valid_message(value: Variant, now: int, check_time := true) -> bool:
    return Format.valid_message(value, scope, now, check_time) and pins.has(value.author) and pins.has(value.recipient) and Format.verify(value, pins[value.author])

func _matching_receipt(receipt: Variant, message: Dictionary, now: int, check_time := true) -> bool:
    return Format.valid_receipt(receipt, scope, now, check_time) and receipt.id == message.id and receipt.author == message.recipient and receipt.recipient == message.author and receipt.expires == message.expires and receipt.issued >= message.issued - 60 and receipt.digest == Format.digest(message) and pins.has(receipt.author) and Format.verify(receipt, pins[receipt.author])

func add_peer(peer_id: String, send: Callable) -> bool:
    # Only an authenticated provider calls this; the real provider proves nonce possession.
    if not enabled or not pins.has(peer_id) or peer_id == identity or not send.is_valid() or peers.has(peer_id) or peers.size() >= MAX_PEERS: return false
    peers[peer_id] = send
    flush_needed = true
    changed.emit()
    return true

func remove_peer(peer_id: String) -> void:
    peers.erase(peer_id); rates.erase(peer_id)
    flush_needed = true
    for id in attempts.keys():
        if id.begins_with(peer_id + ":"): attempts.erase(id)
    changed.emit()

func ingest(peer_id: String, frame: Variant, at := -1) -> Dictionary:
    if not enabled or not peers.has(peer_id): return _reject("peer")
    var now := _now(at)
    var rate: Dictionary = rates.get(peer_id, {"time": now, "count": 0})
    if now > int(rate.time): rate = {"time": now, "count": 0}
    rate.count += 1; rates[peer_id] = rate
    if rate.count > 32: return _reject("rate")
    if not Format.exact_fields(frame, ["v", "plane", "hops", "item"]) or not Format.integer(frame.v, Format.VERSION, Format.VERSION) or not Format.string_equal(frame.plane, Format.PLANE) or not Format.integer(frame.hops, 0, Format.MAX_HOPS) or not frame.item is Dictionary or JSON.stringify(frame).to_utf8_buffer().size() > Format.MAX_PACKET: return _reject("frame")
    _expire(now)
    var item: Dictionary = frame.item
    if Format.string_equal(item.get("kind"), "receipt"): return _receive_receipt(item, now)
    if not _valid_message(item, now) or frame.hops > item.hop_limit: return _reject("message")
    if item.recipient != identity and item.author != identity and not relay_enabled: return _reject("relay_disabled")
    var id := Format.identity_key(item)
    if records.has(id):
        if Format.digest(records[id].message) != Format.digest(item): return _reject("id_collision")
        counters.duplicates += 1
        # Retry a lost receipt, while never emitting a second live message.
        if not records[id].receipt.is_empty(): _send_receipt(peer_id, records[id].receipt)
        return {"ok": true, "reason": "duplicate"}
    if records.size() >= MAX_RECORDS: return _reject("quota")
    var receipt := {}
    var plain := {}
    if item.recipient == identity:
        if codec == null: return _reject("content_unavailable")
        plain = codec.open(item)
        if plain.get("error", ERR_INVALID_DATA) != OK: return _reject("content_invalid")
        receipt = {"v": Format.VERSION, "plane": Format.PLANE, "scope": scope, "id": item.id, "author": identity, "recipient": item.author, "issued": now, "expires": item.expires, "kind": "receipt", "digest": Format.digest(item), "signature": ""}
        if not Format.sign(receipt, private_key): return _reject("sign")
    var next := records.duplicate(true)
    next[id] = {"message": item.duplicate(true), "hops": int(frame.hops), "received": item.recipient == identity, "receipt": receipt}
    if not _commit(next, now): return _reject("store_write")
    counters.accepted += 1
    if item.recipient == identity:
        counters.received_messages += 1
        received.emit({"id": item.id, "author": item.author, "text": plain.text, "issued": int(item.issued), "expires": int(item.expires)})
        _send_receipt(peer_id, receipt)
    return {"ok": true, "reason": "received" if item.recipient == identity else "stored"}

func _receive_receipt(receipt: Dictionary, now: int) -> Dictionary:
    if not Format.valid_receipt(receipt, scope, now): return _reject("receipt")
    var id: String = receipt.recipient + ":" + receipt.id
    if not records.has(id) or not _matching_receipt(receipt, records[id].message, now): return _reject("receipt_owner")
    if not records[id].receipt.is_empty(): return {"ok": true, "reason": "duplicate_receipt"}
    var next := records.duplicate(true)
    next[id].receipt = receipt.duplicate(true)
    if not _commit(next, now): return _reject("store_write")
    if receipt.recipient == identity: delivery_changed.emit(receipt.id, "delivered", "")
    return {"ok": true, "reason": "delivered"}

func _send_receipt(peer_id: String, receipt: Dictionary) -> bool:
    return bool(peers[peer_id].call({"v": Format.VERSION, "plane": Format.PLANE, "hops": 0, "item": receipt.duplicate(true)})) if peers.has(peer_id) else false

func tick(at := -1) -> void:
    if not enabled or not configured: return
    var now := _now(at)
    if now == last_tick and not flush_needed: return
    last_tick = now; flush_needed = false
    _expire(now)
    var budget := MAX_FRAMES_PER_TICK
    var peer_order := peers.keys()
    var cursor := peer_cursor
    peer_cursor += 1
    for offset in range(peer_order.size()):
        var peer_id: String = peer_order[(cursor + offset) % peer_order.size()]
        for id in records.keys():
            if budget <= 0: return
            var record: Dictionary = records[id]
            if record.message.expires <= now: continue # Failed expiry writes cannot extend network lifetime.
            if record.message.author != identity and record.message.recipient != identity and not relay_enabled: continue
            var receipt: Dictionary = record.receipt
            if receipt.is_empty() and record.message.author != identity and not relay_enabled: continue
            if receipt.is_empty() and record.message.author == identity and peer_id != record.message.recipient and not relay_enabled: continue
            var hops: int = int(record.hops) + 1
            if receipt.is_empty() and (hops > record.message.hop_limit or peer_id == record.message.author): continue
            if not receipt.is_empty() and peer_id == record.message.recipient: continue
            var token: String = peer_id + ":" + id + (":ack" if not receipt.is_empty() else ":data")
            var attempt: Dictionary = attempts.get(token, {"count": 0, "next": 0})
            if attempt.count >= MAX_ATTEMPTS_PER_LINK or now < attempt.next: continue
            var frame := {"v": Format.VERSION, "plane": Format.PLANE, "hops": 0 if not receipt.is_empty() else hops, "item": (receipt if not receipt.is_empty() else record.message).duplicate(true)}
            budget -= 1 # Failed/backpressured callbacks also consume the bounded budget.
            if peers[peer_id].call(frame):
                attempts[token] = {"count": int(attempt.count) + 1, "next": now + RETRY_SECONDS}
                counters.sent_frames += 1

func _expire(now: int) -> void:
    var expired_keys: Array = []
    for id in records.keys():
        if records[id].message.expires <= now: expired_keys.append(id)
    if expired_keys.is_empty(): return
    var next := records.duplicate(true)
    var expired: Array[String] = []
    for id in expired_keys:
        if next[id].message.author == identity and next[id].receipt.is_empty(): expired.append(next[id].message.id)
        next.erase(id)
    if next.size() != records.size() and _commit(next, now):
        for id in expired: delivery_changed.emit(id, "expired", "ttl")
        # Bound ephemeral retry maps as stored envelopes expire.
        attempts.clear()

func _reject(reason: String) -> Dictionary:
    counters.rejected += 1; last_error = reason
    return {"ok": false, "reason": reason}

func status() -> Dictionary:
    var queued := 0; var delivered := 0; var received_count := 0; var relaying := 0
    var states := {}
    for record in records.values():
        var item: Dictionary = record.message
        if item.author == identity:
            var state := "delivered" if not record.receipt.is_empty() else "queued"
            states[item.id] = state
            if state == "delivered": delivered += 1
            else: queued += 1
        elif record.received: received_count += 1
        else: relaying += 1
    return {"version": Format.VERSION, "plane": Format.PLANE, "enabled": enabled, "relay_enabled": relay_enabled, "identity": identity, "scope": scope, "peers": peers.keys(), "queued": queued, "delivered": delivered, "received": received_count, "relaying": relaying, "records": records.size(), "states": states, "last_error": last_error, "counters": counters.duplicate()}

func inbox() -> Array[Dictionary]:
    var result: Array[Dictionary] = []
    if codec == null: return result
    for record in records.values():
        if record.received and record.message.expires > _now(-1):
            var plain: Dictionary = codec.open(record.message)
            if plain.get("error", ERR_INVALID_DATA) == OK: result.append({"id": record.message.id, "author": record.message.author, "text": plain.text, "issued": int(record.message.issued), "expires": int(record.message.expires)})
    return result

# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Explicit private-IP TCP adapter. No discovery, BLE, TLS or public-IP dialing.
const Format = preload("res://scripts/grove-network/envelope_format.gd")
const MAX_LINKS := 8
const MAX_WIRE := 4608
const MAX_QUEUE_BYTES := 65536
const MAX_RX := 32768
const HANDSHAKE_MS := 5000
var router: RefCounted
var server: TCPServer
var links: Dictionary = {}
var next_link := 0
var last_error := ""
var rejected_links := 0
var listen_address := ""
var listen_port := 0

static func private_address(value: String) -> bool:
    if value == "::1": return true
    if not value.is_valid_ip_address() or ":" in value: return false
    var parts := value.split(".")
    if parts.size() != 4: return false
    var first := int(parts[0]); var second := int(parts[1])
    return first == 127 or first == 10 or (first == 172 and second >= 16 and second <= 31) or (first == 192 and second == 168)

func configure(value: RefCounted) -> bool:
    if router != null or value == null or not value.configured: return false
    router = value
    return true

func listen(port: int, address := "127.0.0.1") -> Error:
    if router == null or not router.enabled or server != null or not private_address(address) or port < 1024 or port > 65535: return ERR_INVALID_PARAMETER
    var candidate := TCPServer.new()
    var error := candidate.listen(port, address)
    if error != OK: return error
    server = candidate
    listen_address = address; listen_port = port
    return OK

func connect_peer(port: int, address := "127.0.0.1") -> Error:
    if router == null or not router.enabled or not private_address(address) or port < 1024 or port > 65535 or links.size() >= MAX_LINKS: return ERR_INVALID_PARAMETER
    var stream := StreamPeerTCP.new()
    var error := stream.connect_to_host(address, port)
    if error != OK: return error
    _add(stream)
    return OK

func _add(stream: StreamPeerTCP) -> void:
    next_link += 1
    links[next_link] = {"stream": stream, "started": Time.get_ticks_msec(), "nonce": Crypto.new().generate_random_bytes(16).hex_encode(), "remote_nonce": "", "peer": "", "authenticated": false, "hello_sent": false, "rx": PackedByteArray(), "tx": PackedByteArray()}

func _push(token: int, value: Dictionary) -> bool:
    if not links.has(token): return false
    var bytes := JSON.stringify(value).to_utf8_buffer()
    var link: Dictionary = links[token]
    if bytes.is_empty() or bytes.size() > MAX_WIRE or link.tx.size() + bytes.size() + 4 > MAX_QUEUE_BYTES: return false
    var framed := PackedByteArray()
    for shift in [24, 16, 8, 0]: framed.append((bytes.size() >> shift) & 255)
    link.tx = link.tx + framed + bytes
    return true

func _send_data(frame: Dictionary, token: int) -> bool:
    return links.has(token) and links[token].authenticated and _push(token, {"kind": "data", "frame": frame})

func _proof_bytes(value: Dictionary) -> PackedByteArray:
    return JSON.stringify(["PlyraEnvelopeLink:1", value.scope, value.author, value.sender_nonce, value.receiver_nonce]).to_utf8_buffer()

func _receive(token: int, packet: Variant) -> bool:
    if not packet is Dictionary or not packet.get("kind") is String: return false
    var link: Dictionary = links[token]
    match packet.kind:
        "hello":
            if link.authenticated or not link.peer.is_empty() or not Format.exact_fields(packet, ["v", "kind", "scope", "identity", "nonce"]): return false
            if not Format.integer(packet.v, Format.VERSION, Format.VERSION) or not Format.string_equal(packet.scope, router.scope) or not Format.hex_string(packet.identity, 64) or packet.identity == router.identity or not router.pins.has(packet.identity) or not Format.hex_string(packet.nonce, 32): return false
            link.peer = packet.identity; link.remote_nonce = packet.nonce
            var proof := {"v": Format.VERSION, "kind": "proof", "scope": router.scope, "author": router.identity, "sender_nonce": link.nonce, "receiver_nonce": link.remote_nonce, "signature": ""}
            var sig := Crypto.new().sign(HashingContext.HASH_SHA256, _proof_bytes(proof).get_string_from_utf8().sha256_buffer(), router.private_key)
            if sig.size() != 256: return false
            proof.signature = sig.hex_encode()
            return _push(token, proof)
        "proof":
            if link.authenticated or link.peer.is_empty() or not Format.exact_fields(packet, ["v", "kind", "scope", "author", "sender_nonce", "receiver_nonce", "signature"]): return false
            if not Format.integer(packet.v, Format.VERSION, Format.VERSION) or not Format.string_equal(packet.scope, router.scope) or not Format.string_equal(packet.author, link.peer) or not Format.string_equal(packet.sender_nonce, link.remote_nonce) or not Format.string_equal(packet.receiver_nonce, link.nonce) or not Format.hex_string(packet.signature, 512): return false
            if not Crypto.new().verify(HashingContext.HASH_SHA256, _proof_bytes(packet).get_string_from_utf8().sha256_buffer(), packet.signature.hex_decode(), router.pins[link.peer]): return false
            if not router.add_peer(link.peer, _send_data.bind(token)): return false
            link.authenticated = true
            return true
        "data":
            if not link.authenticated or not Format.exact_fields(packet, ["kind", "frame"]): return false
            # Content rejections do not turn local write failure into socket destruction.
            router.ingest(link.peer, packet.frame)
            return true
    return false

func _drop(token: int) -> void:
    if not links.has(token): return
    var link: Dictionary = links[token]
    if link.authenticated: router.remove_peer(link.peer)
    link.stream.disconnect_from_host()
    links.erase(token)

func poll() -> void:
    if router == null: return
    if not router.enabled: stop(); return
    if server != null:
        var accepted := 0
        while server.is_connection_available() and accepted < 4:
            var stream := server.take_connection()
            accepted += 1
            if links.size() >= MAX_LINKS: stream.disconnect_from_host(); rejected_links += 1
            else: _add(stream)
    for token in links.keys():
        var link: Dictionary = links[token]
        var stream: StreamPeerTCP = link.stream
        stream.poll()
        if stream.get_status() in [StreamPeerTCP.STATUS_NONE, StreamPeerTCP.STATUS_ERROR]: _drop(token); continue
        if not link.authenticated and Time.get_ticks_msec() - int(link.started) > HANDSHAKE_MS: rejected_links += 1; _drop(token); continue
        if stream.get_status() != StreamPeerTCP.STATUS_CONNECTED: continue
        if not link.hello_sent:
            link.hello_sent = true
            _push(token, {"v": Format.VERSION, "kind": "hello", "scope": router.scope, "identity": router.identity, "nonce": link.nonce})
        var available := mini(stream.get_available_bytes(), 8192)
        if available > 0:
            var data := stream.get_partial_data(available)
            if data[0] != OK: _drop(token); continue
            link.rx = link.rx + data[1]
            if link.rx.size() > MAX_RX: rejected_links += 1; _drop(token); continue
        var frames := 0
        var failed := false
        while link.rx.size() >= 4 and frames < 8:
            var length := 0
            for i in range(4): length = (length << 8) | int(link.rx[i])
            if length < 1 or length > MAX_WIRE: failed = true; break
            if link.rx.size() < length + 4: break
            var bytes: PackedByteArray = link.rx.slice(4, length + 4)
            link.rx = link.rx.slice(length + 4)
            var parsed := Format.decode_json(bytes, MAX_WIRE)
            if parsed.error != OK or not _receive(token, parsed.value): failed = true; break
            frames += 1
        if failed: rejected_links += 1; _drop(token); continue
        if not link.tx.is_empty():
            var written := stream.put_partial_data(link.tx.slice(0, 8192))
            if written[0] != OK: _drop(token); continue
            link.tx = link.tx.slice(int(written[1]))

func stop() -> void:
    for token in links.keys(): _drop(token)
    if server != null: server.stop()
    server = null
    listen_address = ""; listen_port = 0

func status() -> Dictionary:
    var authenticated := 0
    var queued := 0
    for link in links.values():
        if link.authenticated: authenticated += 1
        queued += link.tx.size()
    return {"provider": "manual-private-tcp", "listening": server != null, "address": listen_address, "port": listen_port, "links": links.size(), "authenticated": authenticated, "queued_bytes": queued, "rejected_links": rejected_links, "last_error": last_error}

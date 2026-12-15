# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Owns all network/crypto/filesystem work off the UI thread. No Node/SceneTree use.
## The caller drains events on its main thread, and explicitly stops/joins ownership.
const Format = preload("res://scripts/grove-network/envelope_format.gd")
const Router = preload("res://scripts/grove-network/envelope_router.gd")
const Codec = preload("res://scripts/grove-network/sealed_chat_codec.gd")
const Disk = preload("res://scripts/grove-network/envelope_file_store.gd")
const Transport = preload("res://scripts/grove-network/envelope_tcp_transport.gd")
const MAX_COMMANDS := 32
const MAX_EVENTS := 128
signal event(value: Dictionary)
var thread: Thread
var mutex := Mutex.new()
var requests: Array[Dictionary] = []
var events: Array[Dictionary] = []
var cached := {"running": false, "ready": false}
var closing := false
var running := false
var next_token := 0
var dropped_events := 0
var outstanding_commands := 0
var started_once := false

func start(options: Dictionary) -> Error:
    if started_once or thread != null or not Format.exact_fields(options, ["private_key_pem", "public_keys", "scope", "peer_secrets", "store_name"]): return ERR_INVALID_PARAMETER
    if not options.private_key_pem is String or options.private_key_pem.length() > 4096 or not options.public_keys is Array or options.public_keys.size() > 32 or not Format.hex_string(options.scope, 64) or not options.peer_secrets is Dictionary or options.peer_secrets.size() > 32 or not options.store_name is String or options.store_name.length() > 150: return ERR_INVALID_DATA
    for public_key in options.public_keys:
        if not public_key is String or public_key.length() > 1024: return ERR_INVALID_DATA
    for id in options.peer_secrets:
        if not Format.hex_string(id, 64) or not options.peer_secrets[id] is PackedByteArray or options.peer_secrets[id].size() != 32: return ERR_INVALID_DATA
    # Serialized copies cross the boundary; no shared mutable CryptoKey/resources.
    mutex.lock(); closing = false; running = true; started_once = true; mutex.unlock()
    thread = Thread.new()
    var error := thread.start(_run.bind(options.duplicate(true)))
    if error != OK:
        mutex.lock(); running = false; started_once = false; mutex.unlock(); thread = null
    return error

func _valid_request(operation: String, arguments: Dictionary) -> bool:
    match operation:
        "set_enabled", "set_relay": return Format.exact_fields(arguments, ["value"]) and arguments.value is bool
        "listen", "connect": return Format.exact_fields(arguments, ["port", "address"]) and Format.integer(arguments.port, 1024, 65535) and arguments.address is String and Transport.private_address(arguments.address)
        "queue_text": return Format.exact_fields(arguments, ["recipient", "text", "ttl"]) and Format.hex_string(arguments.recipient, 64) and Format.valid_text(arguments.text) and Format.integer(arguments.ttl, 1, Format.MAX_TTL)
        "status", "inbox", "stop_transport": return arguments.is_empty()
    return false

func request(operation: String, arguments: Dictionary = {}) -> Dictionary:
    if not _valid_request(operation, arguments): return {"ok": false, "reason": "invalid"}
    mutex.lock()
    if not running or closing or outstanding_commands >= MAX_COMMANDS:
        var reason := "closing" if closing else ("queue_full" if running else "stopped")
        mutex.unlock(); return {"ok": false, "reason": reason}
    next_token += 1
    outstanding_commands += 1
    var token := next_token
    requests.append({"token": token, "operation": operation, "arguments": arguments.duplicate(true)})
    mutex.unlock()
    return {"ok": true, "token": token, "state": "submitted"} # Command enqueue, not message submission/delivery.

func _push(value: Dictionary) -> void:
    mutex.lock()
    if events.size() >= MAX_EVENTS:
        # <=32 outstanding command results plus one ready/stopped lifecycle pair.
        # Keep those until the UI drains them; only replayable notifications drop.
        for i in range(events.size()):
            if events[i].get("kind") not in ["command_result", "ready", "stopped"]:
                events.remove_at(i); dropped_events += 1; break
    events.append(value.duplicate(true))
    mutex.unlock()

func poll_events(budget := 32) -> Array[Dictionary]:
    var result: Array[Dictionary] = []
    mutex.lock()
    for ignored in range(clampi(budget, 0, MAX_EVENTS)):
        if events.is_empty(): break
        var value: Dictionary = events.pop_front()
        if value.get("kind") == "command_result": outstanding_commands = maxi(0, outstanding_commands - 1)
        result.append(value)
    mutex.unlock()
    for value in result: event.emit(value) # This method is called on the UI owner's thread.
    return result

func status() -> Dictionary:
    mutex.lock()
    var result := cached.duplicate(true)
    result.running = running; result.closing = closing; result.pending_commands = requests.size(); result.outstanding_commands = outstanding_commands; result.pending_events = events.size(); result.dropped_events = dropped_events
    mutex.unlock()
    return result

func stop() -> void:
    mutex.lock(); closing = true; mutex.unlock() # Does not block waiting for I/O.

func _is_closing() -> bool:
    mutex.lock(); var value := closing; mutex.unlock()
    return value

func join_if_stopped() -> bool:
    if thread == null: return true
    if thread.is_alive(): return false
    thread.wait_to_finish(); thread = null
    return true

func _finish(reason: String) -> void:
    mutex.lock()
    var pending := requests.duplicate(true)
    requests.clear(); running = false; cached.ready = false
    mutex.unlock()
    for request_value in pending:
        _push({"kind": "command_result", "token": request_value.token, "operation": request_value.operation, "result": {"ok": false, "reason": "cancelled"}})
    _push({"kind": "stopped", "reason": reason})

func _run(options: Dictionary) -> void:
    var key := CryptoKey.new()
    if key.load_from_string(options.private_key_pem) != OK: _finish("identity_invalid"); return
    var pins: Array = []
    for pem in options.public_keys:
        var public_key := CryptoKey.new()
        if public_key.load_from_string(pem, true) != OK: _finish("pin_invalid"); return
        pins.append(public_key)
    var codec: RefCounted
    if not options.peer_secrets.is_empty():
        codec = Codec.new()
        for id in options.peer_secrets: codec.set_peer_secret(id, options.peer_secrets[id])
    var router := Router.new()
    var disk: RefCounted
    if not options.store_name.is_empty():
        disk = Disk.new()
        if disk.configure("user://grove-envelope/" + options.store_name, router.valid_document) != OK: _finish("store_configure"); return
    var error: Error = router.configure(key, pins, options.scope, codec, disk)
    if error != OK: _finish("configure:" + str(error)); return
    var transport := Transport.new()
    transport.configure(router)
    router.received.connect(func(message: Dictionary): _push({"kind": "received", "message": message}))
    router.delivery_changed.connect(func(id: String, state: String, reason: String): _push({"kind": "delivery", "id": id, "state": state, "reason": reason}))
    _push({"kind": "ready", "identity": router.identity, "scope": router.scope})
    var next_snapshot := 0
    while true:
        mutex.lock()
        var should_close := closing
        var batch: Array = []
        for ignored in range(8):
            if requests.is_empty(): break
            batch.append(requests.pop_front())
        mutex.unlock()
        if should_close:
            for request_value in batch: _push({"kind": "command_result", "token": request_value.token, "operation": request_value.operation, "result": {"ok": false, "reason": "cancelled"}})
            break
        for request_value in batch:
            if _is_closing():
                _push({"kind": "command_result", "token": request_value.token, "operation": request_value.operation, "result": {"ok": false, "reason": "cancelled"}})
                continue
            var args: Dictionary = request_value.arguments
            var result := {}
            match request_value.operation:
                "set_enabled": result = {"ok": router.set_enabled(args.value)}
                "set_relay": router.set_relay_enabled(args.value); result = {"ok": true}
                "listen": result = {"ok": false, "error": transport.listen(int(args.port), args.address)}; result.ok = result.error == OK
                "connect": result = {"ok": false, "error": transport.connect_peer(int(args.port), args.address)}; result.ok = result.error == OK
                "queue_text": result = router.queue_text(args.recipient, args.text, int(args.ttl))
                "inbox": result = {"ok": true, "messages": router.inbox()}
                "status": result = {"ok": true, "router": router.status(), "transport": transport.status()}
                "stop_transport": transport.stop(); result = {"ok": true}
            _push({"kind": "command_result", "token": request_value.token, "operation": request_value.operation, "result": result})
        if _is_closing(): break
        transport.poll(); router.tick()
        if Time.get_ticks_msec() >= next_snapshot or not batch.is_empty():
            mutex.lock(); cached = {"ready": true, "router": router.status(), "transport": transport.status()}; mutex.unlock()
            next_snapshot = Time.get_ticks_msec() + 200
        OS.delay_msec(25)
    transport.stop(); router.set_enabled(false)
    if codec != null: codec.clear()
    _finish("requested")

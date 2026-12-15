# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Explicit private ENet prototype. No authentication, encryption or public service.
## Network identities are connection-owned; payload cannot select a speaker.
const Contract = preload("res://scripts/shared/chat_contract.gd")
signal message_received(entry: Dictionary)
signal delivery_changed(result: Dictionary)
signal changed()
var capability := "private_prototype"
var role := "offline"
var status := "disconnected"
var active := true
var local_name := "Mote"
var room := "lobby"
var peer: ENetMultiplayerPeer
var roster: Dictionary = {}
var pending: Dictionary = {}
var history: Array[Dictionary] = []
var local_epoch := ""
var client_nonce := ""
var sent_hello := false
var outgoing_sequence := 0
var incoming_sequence := 0
var host_sequence := 0
var last_sent_ms := -1000
var delivery: Dictionary = {}
var delivery_deadline_ms := 0
var connect_deadline_ms := 0
var close_after_poll := false
var rejected_packets := 0

func configure(name_value: String, room_value := "lobby") -> bool:
    if role != "offline" or not Contract.valid_name(name_value) or not Contract.valid_room(room_value): return false
    local_name = name_value.strip_edges(); room = room_value; return true

func start_host(requested_port := 24873, address := "127.0.0.1") -> Error:
    if role != "offline": return ERR_ALREADY_IN_USE
    if not active or not Contract.private_address(address) or requested_port < 1024 or requested_port > 65535: return ERR_INVALID_PARAMETER
    var candidate := ENetMultiplayerPeer.new(); candidate.set_bind_ip(address)
    var result := candidate.create_server(requested_port,Contract.MAX_PEERS - 1,1,65536,65536)
    if result != OK: candidate.close(); return result
    peer = candidate; role = "host"; status = "hosting"; local_epoch = Contract.new_epoch()
    roster[1] = {"name":local_name,"epoch":local_epoch,"seq":0,"last_ms":-1000,"out_seq":0}
    _connect_signals(); changed.emit(); return OK

func join_host(address: String, requested_port := 24873) -> Error:
    if role != "offline": return ERR_ALREADY_IN_USE
    if not active or not Contract.private_address(address) or requested_port < 1024 or requested_port > 65535: return ERR_INVALID_PARAMETER
    var candidate := ENetMultiplayerPeer.new()
    var result := candidate.create_client(address,requested_port,1,65536,65536)
    if result != OK: candidate.close(); return result
    peer = candidate; role = "client"; status = "connecting"; client_nonce = Contract.new_epoch()
    connect_deadline_ms = Time.get_ticks_msec() + 8000
    _connect_signals(); changed.emit(); return OK

func _connect_signals() -> void:
    peer.peer_connected.connect(_connected); peer.peer_disconnected.connect(_disconnected)

func _connected(id: int) -> void:
    if role == "host":
        if id <= 1 or roster.size() + pending.size() >= Contract.MAX_PEERS: peer.disconnect_peer(id,true); return
        pending[id] = Time.get_ticks_msec() + 5000

func _disconnected(id: int) -> void:
    if role == "client" and id == 1:
        close_after_poll = true; return # ENet host cannot be closed from inside poll.
    roster.erase(id); pending.erase(id)
    if role == "host": _broadcast_roster()
    changed.emit()

func set_active(value: bool) -> void:
    active = value
    if not value: disconnect_network()
    changed.emit()

func disconnect_network() -> void:
    if peer != null: peer.close()
    peer = null; role = "offline"; status = "disconnected"
    roster.clear(); pending.clear(); local_epoch = ""; client_nonce = ""; sent_hello = false
    outgoing_sequence = 0; incoming_sequence = 0; host_sequence = 0; last_sent_ms = -1000; close_after_poll = false
    if delivery.get("status") == "pending": _finish_delivery(false,"disconnected")
    changed.emit()

func poll(_delta: float) -> void:
    if peer == null: return
    var now := Time.get_ticks_msec()
    var polling_peer := peer
    polling_peer.poll()
    if close_after_poll: disconnect_network(); status = "host_left"; changed.emit(); return
    if peer == null: return
    if role == "client":
        if peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED: disconnect_network(); status = "connection_lost"; changed.emit(); return
        if peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and not sent_hello:
            sent_hello = true
            _send(1,{"v":Contract.VERSION,"kind":"hello","name":local_name,"room":room,"nonce":client_nonce})
        if status == "connecting" and now >= connect_deadline_ms: disconnect_network(); status = "connection_timeout"; changed.emit(); return
    var consumed := 0
    while peer != null and peer.get_available_packet_count() > 0 and consumed < 64:
        var sender := peer.get_packet_peer(); var bytes := peer.get_packet(); consumed += 1
        var packet := Contract.decode(bytes)
        if packet.is_empty(): rejected_packets += 1; continue
        if role == "host": _server_receive(sender,packet,now)
        elif sender == 1: _client_receive(packet)
        else: rejected_packets += 1
    if role == "host":
        for id in pending.keys():
            if now >= pending[id]: peer.disconnect_peer(id,true); pending.erase(id)
    if delivery.get("status") == "pending" and now >= delivery_deadline_ms: _finish_delivery(false,"timeout")

func _server_receive(sender: int, packet: Dictionary, now: int) -> void:
    if packet.kind == "hello":
        if not pending.has(sender) or not Contract.exact_keys(packet,["v","kind","name","room","nonce"]) or not Contract.valid_name(packet.name) or not Contract.valid_room(packet.room) or packet.room != room or not Contract.valid_epoch(packet.nonce):
            rejected_packets += 1; return
        var assigned := Contract.new_epoch()
        roster[sender] = {"name":packet.name.strip_edges(),"epoch":assigned,"seq":0,"last_ms":-1000,"out_seq":0}
        pending.erase(sender)
        _send(sender,{"v":Contract.VERSION,"kind":"welcome","epoch":assigned,"nonce":packet.nonce,"room":room,"id":sender})
        _broadcast_roster()
        changed.emit(); return
    if not roster.has(sender): rejected_packets += 1; return
    var record: Dictionary = roster[sender]
    if not Contract.chat_packet(packet,record.epoch) or int(packet.seq) <= int(record.seq): rejected_packets += 1; return
    record.seq = int(packet.seq)
    if now - int(record.last_ms) < Contract.MIN_INTERVAL_MS:
        _reply(sender,int(packet.seq),false,"rate"); return
    record.last_ms = now
    _publish(sender,String(packet.text).strip_edges())
    _reply(sender,int(packet.seq),true,"accepted")

func _client_receive(packet: Dictionary) -> void:
    if packet.kind == "welcome":
        if status != "connecting" or not Contract.exact_keys(packet,["v","kind","epoch","nonce","room","id"]) or not Contract.valid_epoch(packet.epoch) or packet.nonce != client_nonce or packet.room != room or not Contract.valid_sequence(packet.id) or int(packet.id) <= 1:
            rejected_packets += 1; return
        local_epoch = packet.epoch; status = "connected"; changed.emit(); return
    if status != "connected" or packet.get("epoch") != local_epoch: rejected_packets += 1; return
    if packet.kind == "roster":
        if not Contract.exact_keys(packet,["v","kind","epoch","players"]) or not packet.players is Array or packet.players.size() < 2 or packet.players.size() > Contract.MAX_PEERS:
            rejected_packets += 1; return
        var staged: Dictionary = {}
        for player in packet.players:
            if not player is Dictionary or not Contract.exact_keys(player,["speaker","name"]) or not Contract.valid_sequence(player.speaker) or staged.has(int(player.speaker)) or not Contract.valid_name(player.name):
                rejected_packets += 1; return
            staged[int(player.speaker)] = {"name":player.name}
        if not staged.has(1) or not staged.has(peer.get_unique_id()): rejected_packets += 1; return
        roster = staged; changed.emit()
    elif packet.kind == "message":
        if not Contract.exact_keys(packet,["v","kind","epoch","seq","speaker","name","text","room"]) or not Contract.valid_sequence(packet.seq) or int(packet.seq) <= incoming_sequence or not Contract.valid_sequence(packet.speaker) or not Contract.valid_name(packet.name) or not Contract.valid_text(packet.text) or packet.room != room:
            rejected_packets += 1; return
        if not roster.has(int(packet.speaker)) or roster[int(packet.speaker)].name != packet.name: rejected_packets += 1; return
        incoming_sequence = int(packet.seq)
        _remember(int(packet.speaker),packet.name,packet.text,incoming_sequence,"local" if int(packet.speaker) == peer.get_unique_id() else "remote")
    elif packet.kind == "result":
        if not Contract.exact_keys(packet,["v","kind","epoch","request","accepted","reason"]) or not Contract.valid_sequence(packet.request) or not packet.accepted is bool or not packet.reason in ["accepted","rate"] or packet.accepted != (packet.reason == "accepted"):
            rejected_packets += 1; return
        if delivery.get("status") == "pending" and int(packet.request) == int(delivery.request): _finish_delivery(packet.accepted,packet.reason)
    else: rejected_packets += 1

func _broadcast_roster() -> void:
    var players: Array = []
    for id in roster: players.append({"speaker":id,"name":roster[id].name})
    for id in roster:
        if id != 1: _send(id,{"v":Contract.VERSION,"kind":"roster","epoch":roster[id].epoch,"players":players})

func _publish(speaker: int, text: String) -> void:
    host_sequence += 1
    var name_value: String = roster[speaker].name
    var entry := _remember(speaker,name_value,text,host_sequence,"local" if speaker == 1 else "remote",false)
    for id in roster:
        if id == 1: continue
        var record: Dictionary = roster[id]; record.out_seq += 1
        _send(id,{"v":Contract.VERSION,"kind":"message","epoch":record.epoch,"seq":record.out_seq,"speaker":speaker,"name":name_value,"text":text,"room":room})
    # Publish the accepted network event before letting UI callbacks submit a
    # reply or disconnect. A callback cannot reorder its reply ahead of ingress.
    message_received.emit(entry)

func _remember(speaker: int, name_value: String, text: String, seq: int, source: String, emit_message := true) -> Dictionary:
    var entry := {"id":"%s:%d" % [local_epoch,seq],"speaker":"peer-%d" % speaker,"name":name_value,"text":text,"room":room,"source":source,"epoch":local_epoch,"sequence":seq}
    history.append(entry)
    if history.size() > Contract.MAX_HISTORY: history.pop_front()
    if emit_message: message_received.emit(entry.duplicate(true))
    return entry.duplicate(true)

func send_chat(text: String) -> Dictionary:
    var now := Time.get_ticks_msec()
    var result: Dictionary
    if not active: result = Contract.delivery("rejected",0,text,"inactive")
    elif not Contract.valid_text(text): result = Contract.delivery("rejected",0,text,"invalid")
    elif not status in ["hosting","connected"]: result = Contract.delivery("rejected",0,text,"disconnected")
    elif delivery.get("status") == "pending": result = Contract.delivery("rejected",0,text,"busy")
    elif now - last_sent_ms < Contract.MIN_INTERVAL_MS: result = Contract.delivery("rejected",0,text,"rate")
    elif outgoing_sequence >= Contract.MAX_SEQUENCE: result = Contract.delivery("rejected",0,text,"disconnected")
    else:
        outgoing_sequence += 1
        if role == "host":
            last_sent_ms = now; _publish(1,text.strip_edges())
            result = Contract.delivery("accepted",outgoing_sequence,text,"accepted")
        else:
            result = Contract.delivery("pending",outgoing_sequence,text,"")
            if _send(1,{"v":Contract.VERSION,"kind":"chat","epoch":local_epoch,"seq":outgoing_sequence,"text":text.strip_edges()}) != OK: result = Contract.delivery("rejected",outgoing_sequence,text,"send_failed")
            else: last_sent_ms = now; delivery_deadline_ms = now + Contract.DELIVERY_TIMEOUT_MS
    if result.status != "rejected" or delivery.get("status") != "pending": delivery = result.duplicate(true)
    delivery_changed.emit(result.duplicate(true)); return result

func _reply(target: int, request: int, accepted: bool, reason: String) -> void:
    if peer == null or not roster.has(target): return
    _send(target,{"v":Contract.VERSION,"kind":"result","epoch":roster[target].epoch,"request":request,"accepted":accepted,"reason":reason})

func _finish_delivery(accepted: bool, reason: String) -> void:
    delivery.status = "accepted" if accepted else "rejected"; delivery.reason = reason
    delivery_changed.emit(delivery.duplicate(true))

func _send(target: int, packet: Dictionary) -> Error:
    if peer == null: return ERR_UNCONFIGURED
    var bytes := JSON.stringify(packet).to_utf8_buffer()
    if bytes.size() > Contract.MAX_PACKET_BYTES: return ERR_INVALID_DATA
    peer.set_target_peer(target); peer.set_transfer_channel(0); peer.set_transfer_mode(MultiplayerPeer.TRANSFER_MODE_RELIABLE)
    return peer.put_packet(bytes)

func snapshot() -> Dictionary:
    return {"capability":capability,"role":role,"status":status,"active":active,"room":room,"name":local_name,"players":roster.size(),"history":history.duplicate(true),"delivery":delivery.duplicate(true),"rejected_packets":rejected_packets}

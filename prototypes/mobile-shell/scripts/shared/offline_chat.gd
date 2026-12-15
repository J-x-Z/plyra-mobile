# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Local confirmation is local only; it is never presented as remote delivery.
const Contract = preload("res://scripts/shared/chat_contract.gd")
signal message_received(entry: Dictionary)
signal delivery_changed(result: Dictionary)
signal changed()
var capability := "offline"
var role := "offline"
var status := "local"
var active := true
var local_name := "Mote"
var room := "lobby"
var epoch := Contract.new_epoch()
var sequence := 0
var last_sent_ms := -1000
var history: Array[Dictionary] = []

func configure(name_value: String, room_value := "lobby") -> bool:
    if not Contract.valid_name(name_value) or not Contract.valid_room(room_value): return false
    local_name = name_value.strip_edges(); room = room_value; changed.emit(); return true

func send_chat(text: String) -> Dictionary:
    var result: Dictionary
    var now := Time.get_ticks_msec()
    if not active: result = Contract.delivery("rejected",0,text,"inactive")
    elif not Contract.valid_text(text): result = Contract.delivery("rejected",0,text,"invalid")
    elif sequence >= Contract.MAX_SEQUENCE: result = Contract.delivery("rejected",0,text,"invalid")
    elif now - last_sent_ms < Contract.MIN_INTERVAL_MS: result = Contract.delivery("rejected",0,text,"rate")
    else:
        sequence += 1; last_sent_ms = now
        var entry := {"id":"local:%d" % sequence,"speaker":"local","name":local_name,"text":text.strip_edges(),"room":room,"source":"local","epoch":epoch,"sequence":sequence}
        history.append(entry)
        if history.size() > Contract.MAX_HISTORY: history.pop_front()
        result = Contract.delivery("accepted",sequence,text,"accepted")
        message_received.emit(entry.duplicate(true))
    delivery_changed.emit(result.duplicate(true)); return result

func poll(_delta: float) -> void:
    pass

func set_active(value: bool) -> void:
    active = value; changed.emit()

func disconnect_network() -> void:
    pass

func snapshot() -> Dictionary:
    return {"capability":capability,"role":role,"status":status,"active":active,"room":room,"name":local_name,"players":1,"history":history.duplicate(true)}

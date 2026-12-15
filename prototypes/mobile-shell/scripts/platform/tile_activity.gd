# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Private to one live ApplicationView. A publisher cannot name its tile,
## request a launch, send UI or provide an executable/asset path.
signal changed
const FIELDS:=["version","sequence","lifetime_ms","title","detail","progress","count"]
var _sequence:=-1
var _expires:=-1
var _data:Dictionary={}

static func _text(value:Variant,limit:int) -> bool:
    if not value is String or value.length()>limit:return false
    for i in value.length():
        var u:int=value.unicode_at(i)
        if u<32 or (u>=127 and u<=159) or (u>=0x2028 and u<=0x202e) or (u>=0x2066 and u<=0x2069):return false
    return true

func publish(message:Dictionary) -> bool:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id() or message.size()>FIELDS.size():return false
    for key in message:
        if not key is String or key not in FIELDS:return false
    if not message.get("version") is int or message.version!=1:return false
    var sequence:Variant=message.get("sequence")
    var ttl:Variant=message.get("lifetime_ms",60000)
    if not sequence is int or sequence<=_sequence or not ttl is int or ttl<500 or ttl>3600000:return false
    if not _text(message.get("title",""),40) or not _text(message.get("detail",""),84):return false
    for name in ["progress","count"]:
        if not message.has(name):continue
        if not message[name] is int or message[name]<0 or message[name]>(100 if name=="progress" else 9999):return false
    var next:Dictionary={}
    for key in ["title","detail","progress","count"]:
        if message.has(key):next[key]=message[key]
    _sequence=sequence
    _expires=Time.get_ticks_msec()+ttl
    if _data!=next:
        _data=next
        changed.emit()
    return true

func read(now_ms:int) -> Dictionary:
    return {} if now_ms>=_expires else _data.duplicate()

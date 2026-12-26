# SPDX-License-Identifier: GPL-3.0-only
extends "res://scripts/platform/system_status_provider.gd"
## A readback, never a successful pipe write, confirms a control. Commands
## carry the sequence of the exact list from which the user made a selection.
const Status=preload("res://scripts/system_chrome_model.gd")
const MAX_LINE:=32768
var _adapter:RefCounted
var _child:Dictionary={}
var _epoch:=""
var _packet:=PackedByteArray()
var _next_check:=0
var _next_deadline:=0
var _pending:Dictionary={}

func _init(adapter:RefCounted) -> void:
    _adapter=adapter

func begin(epoch:String) -> bool:
    if OS.get_name()!="Linux" or not _child.is_empty() or not Status._epoch_valid(epoch):return false
    var path:String=_adapter.system_helper()
    if path.is_empty():return false
    var child:=OS.execute_with_pipe("/usr/bin/python3",PackedStringArray(["-I","-B",path,"--serve",epoch]),false)
    if not child.get("stdio") is FileAccess or not child.get("stderr") is FileAccess or int(child.get("pid",0))<=0:return false
    _child=child
    _epoch=epoch
    _next_deadline=Time.get_ticks_msec()+7000
    return true

func submit(request:Dictionary) -> bool:
    if _child.is_empty() or request.get("owner_epoch")!=_epoch or request.get("schema")!="plyra.mobile.system-control":return false
    if _pending.has(request.request_id) or _pending.size()>=6:return false
    var bytes:PackedByteArray=(JSON.stringify(request)+"\n").to_utf8_buffer()
    if bytes.size()>1024 or not _child.stdio.store_buffer(bytes):return false
    _pending[request.request_id]={"capability":request.capability,"request_sequence":request.request_sequence}
    return true

# Godot decodes every JSON number as a float. Only integral, bounded
# protocol counters can be converted. Values and booleans stay typed.
static func decode(raw:PackedByteArray) -> Dictionary:
    if raw.is_empty() or raw.size()>MAX_LINE:return {}
    var parser:=JSON.new()
    if parser.parse(raw.get_string_from_utf8())!=OK or not parser.data is Dictionary:return {}
    var item:Dictionary=parser.data
    var is_status:bool=item.get("schema")=="plyra.mobile.system-status"
    for key in (["version","sequence","valid_for_ms"] if is_status else ["version","request_id","request_sequence"]):
        var n:Variant=item.get(key)
        if typeof(n) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(n) or n<1 or n>2147483647 or n!=floor(n):return {}
        item[key]=int(n)
    var valid:=Status._status_valid(item) if is_status else Status._result_valid(item)
    return item if valid else {}

func poll(now:int) -> void:
    if _child.is_empty():return
    var count:=mini(8192,int(_child.stderr.get_length()))
    if count>0:_child.stderr.get_buffer(count)
    count=mini(MAX_LINE,int(_child.stdio.get_length()))
    if count>0:_packet.append_array(_child.stdio.get_buffer(count))
    var stop:=_packet.find(10)
    while stop>=0:
        var message:=decode(_packet.slice(0,stop))
        _packet=_packet.slice(stop+1)
        if message.is_empty() or message.owner_epoch!=_epoch:
            disconnected.emit("invalid");return
        if message.schema=="plyra.mobile.system-status":
            _next_deadline=now+message.valid_for_ms
            status_received.emit(message)
        else:
            var call:Dictionary=_pending.get(message.request_id,{})
            if call.get("capability")==message.capability and call.get("request_sequence")==message.request_sequence:
                _pending.erase(message.request_id)
                control_received.emit(message)
        if _child.is_empty():return
        stop=_packet.find(10)
    if _packet.size()>MAX_LINE or now>_next_deadline:
        disconnected.emit("timeout");return
    if now>=_next_check:
        _next_check=now+800
        if not OS.is_process_running(_child.pid) and _child.stdio.get_length()==0:
            disconnected.emit("disconnected")

func revoke(epoch:String,_reason:String) -> void:
    if _child.is_empty() or epoch!=_epoch:return
    # EOF retires this single reader and its pipes, never any system daemon.
    _child.stdio.close()
    _child.stderr.close()
    _adapter.retire_provider(_child.pid)
    _child.clear()
    _packet.clear()
    _epoch=""
    _pending.clear()

# FVPROV1 4222 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJmN2I4YzJiZTAwMDNkNGEzMjRkMzBjODkzNGNhNDVmYzdlYWY3ZTI4YmM4YjIyNWY5OTI0ZjllYTRiOTBiODc5IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3BsYXRmb3JtL2xpbnV4X3N5c3RlbV9wcm92aWRlci5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImM5ZGI4MmQyZWE5MTQ0YTIwZjIxYzhlMmNkODBhZDc3Mjc4MWE5OWZjODI4NGU4NDkxZTdiZDU0NDIxODY5ODA0YThjMzFhMmRkN2VlNTBjYjE0YjIzYjZhMTE1NjQ4OGQ0NGJkNDkwZWVmZGQyZWE2MDFjZjU1ZDFjN2EzZTA5In1dfV0= FVPROV1-END

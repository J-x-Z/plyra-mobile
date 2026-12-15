# SPDX-License-Identifier: GPL-3.0-only
extends "res://scripts/platform/data_access_provider.gd"
## One volatile text selection for this desktop. Linux clients own their
## bytes until a paste. Only the foreground view can receive an offer.
## No connection to the enclosing compositor's clipboard or selection.
const Data=preload("res://scripts/data_access_model.gd")
const MAX_WAIT_MS:=2100
const MAX_READERS:=4
var _epoch:=""
var _target:Callable
var _write:Callable
var _serial:=0
var _offer:=0
var _recipient:=""
var _source:=""
var _version:=0
var _local:=""
var _ticket:=0
var _expires:=0
var _readers:Array[Dictionary]=[]

func _init(active_view:Callable,send_message:Callable) -> void:
    _target=active_view
    _write=send_message

func capabilities() -> Dictionary:
    var result:=super.capabilities()
    result.operations.clipboard_read=true
    result.operations.clipboard_write=true
    return result

func begin(owner_epoch:String) -> bool:
    if not _epoch.is_empty() or owner_epoch.is_empty():return false
    _epoch=owner_epoch
    return true

func revoke(owner_epoch:String,_reason:String) -> void:
    if _epoch!=owner_epoch:return
    _epoch=""
    _readers.clear()
    _reset()

func _next() -> int:
    _serial+=1
    return _serial

func _focused() -> String:
    if _epoch.is_empty() or not _target.is_valid():return ""
    return _target.call()

func _send(id:String,packet:Dictionary) -> bool:
    return not id.is_empty() and _write.is_valid() and _write.call(id,packet)==true

func _reset() -> void:
    var old:=_recipient
    _recipient=""
    if not old.is_empty():_send(old,{"op":"clip_offer","offer":0})
    _stop_read()
    _offer=0;_version=0
    _source="";_local=""
    _complete_read(null,"canceled")

func _stop_read() -> void:
    if _ticket!=0:_send(_source,{"op":"clip_cancel","ticket":_ticket})
    _ticket=0

func _sync() -> void:
    var next:=_focused() if _offer!=0 else ""
    if next==_source:next=""
    if next==_recipient:return
    if not _recipient.is_empty():
        _send(_recipient,{"op":"clip_offer","offer":0})
        for i in range(_readers.size()-1,-1,-1):
            if _readers[i].target==_recipient:_readers.remove_at(i)
        if _readers.is_empty():_stop_read()
    _recipient=""
    if not next.is_empty() and _send(next,{"op":"clip_offer","offer":_offer}):
        _recipient=next

func poll(now_ms:int) -> void:
    if _ticket!=0 and now_ms>=_expires:
        _stop_read()
        _complete_read(null,"timeout")
    if _offer!=0:_sync()

func retire(id:String) -> void:
    if id.is_empty():return
    if _source==id:_reset()
    elif _recipient==id:
        _recipient=""
        for i in range(_readers.size()-1,-1,-1):
            if _readers[i].target==id:_readers.remove_at(i)
        if _readers.is_empty():_stop_read()

func _result(id:int,operation:String,reason:String,payload:Dictionary={}) -> void:
    if _epoch.is_empty():return
    result_received.emit({"schema":"plyra.mobile.data-access-result","version":1,"owner_epoch":_epoch,
        "request_id":id,"operation":operation,"ok":reason.is_empty(),"reason":reason,"payload":payload})

func _valid(value:Variant) -> bool:
    return Data._text(value,Data.MAX_TEXT,true,true)

func submit(request:Dictionary) -> bool:
    if _epoch.is_empty() or request.owner_epoch!=_epoch:return false
    var id:int=request.request_id
    match request.operation:
        "clipboard_write":
            var value:Variant=request.payload.get("text")
            if not _valid(value):return false
            if not value.is_empty():
                _reset()
                _local=value
                _offer=_next()
                _sync()
            _result(id,"clipboard_write","")
        "clipboard_read":_read({"target":"","id":id})
        _:return false
    return true

func cancel(request_id:int,owner_epoch:String) -> void:
    if _epoch!=owner_epoch:return
    for i in range(_readers.size()-1,-1,-1):
        if _readers[i].target=="" and _readers[i].id==request_id:_readers.remove_at(i)
    if _readers.is_empty():_stop_read()

func receive(id:String,packet:Dictionary) -> void:
    if _epoch.is_empty() or id.is_empty():return
    var ticket:=int(packet.get("ticket",0))
    var offer:=int(packet.get("offer",0))
    match packet.get("event"):
        "clip_changed":
            if id!=_focused() or offer<=0:return
            _reset()
            if packet.get("available")==true:
                _offer=_next()
                _source=id
                _version=offer
        "clip_request":
            if ticket<=0 or offer<=0 or _offer!=offer or id!=_recipient or _focused()!=id:return
            _read({"target":id,"id":ticket})
        "clip_text":
            if ticket<=0 or ticket!=_ticket or _source!=id:return
            _ticket=0
            var value:Variant=packet.get("text")
            if Time.get_ticks_msec()>=_expires:_complete_read(null,"timeout")
            elif not _valid(value):_complete_read(null,"invalid")
            else:_complete_read(value,"")

func _read(reader:Dictionary) -> void:
    reader.offer=_offer
    if _readers.size()>=MAX_READERS:
        _deliver(reader,null,"busy")
        return
    if _source.is_empty():
        _deliver(reader,_local,"")
        return
    _readers.append(reader)
    if _ticket!=0:return
    _ticket=_next()
    _expires=Time.get_ticks_msec()+MAX_WAIT_MS
    if not _send(_source,{"op":"clip_fetch","ticket":_ticket,"offer":_version}):
        _ticket=0
        _complete_read(null,"disconnected")

func _complete_read(value:Variant,reason:String) -> void:
    var queue:=_readers
    _readers=[]
    for entry in queue:_deliver(entry,value,reason)

func _deliver(reader:Dictionary,value:Variant,reason:String) -> void:
    if _epoch.is_empty():return
    if reader.offer!=_offer:reason="canceled"
    if reader.target=="":
        _result(reader.id,"clipboard_read",reason,{"text":value} if reason.is_empty() else {})
    elif reader.offer==_offer and _recipient==reader.target and _focused()==reader.target:
        _send(_recipient,{"op":"clip_deliver","offer":_offer,"ticket":reader.id,"text":value if reason.is_empty() else null})

# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Only the explicitly enabled Linux launch entry can acquire the bus name.
## Keep bus IDs, action tokens and revisions separate from the shell model.
const SOURCE:="linux-notifications"
const MAX_PACKET:=8192
var _owner:RefCounted
var _model:RefCounted
var _child:Dictionary={}
var _buffer:=PackedByteArray()
var _routes:Dictionary={}
var _by_remote:Dictionary={}
var _dirty:=false
var _next_check:=0
var _alive_until:=0
var ready:=false
signal banner(id:int,caption:String)

func start(adapter:RefCounted,model:RefCounted) -> bool:
    if OS.get_name()!="Linux" or not _child.is_empty() or not "--plyra-notifications" in OS.get_cmdline_user_args():return false
    if not OS.get_environment("DBUS_SESSION_BUS_ADDRESS").begins_with("unix:"):return false
    var path:String=adapter.notification_helper()
    if path.is_empty():return false
    var command:=OS.execute_with_pipe("/usr/bin/python3",PackedStringArray(["-I","-B",path,"--serve"]),false)
    if not command.get("stdio") is FileAccess or not command.get("stderr") is FileAccess or int(command.get("pid",0))<=0:return false
    _model=model
    _owner=adapter
    _child=command
    _alive_until=Time.get_ticks_msec()+5000
    _model.changed.connect(_changed)
    _model.action_requested.connect(_activated)
    return true

func _changed() -> void:
    # activate() consumes its record before emitting action_requested.
    # Defer generic dismissal reconciliation until that signal has run.
    _dirty=true

func _forget(local:int) -> void:
    if not _routes.has(local):return
    _by_remote.erase(_routes[local].id)
    _routes.erase(local)

func _send(event:String,record:Dictionary,action:String="") -> void:
    if _child.is_empty():return
    var response:={"event":event,"id":record.id,"serial":record.serial,"action":action}
    if not _child.stdio.store_buffer((JSON.stringify(response)+"\n").to_utf8_buffer()):
        stop()

func _activated(event:Dictionary) -> void:
    if event.source_id!=SOURCE:return
    var route:Dictionary=_routes.get(event.id,{})
    if route.is_empty() or route.revision!=event.revision:return
    _forget(event.id)
    _send("action",route,event.action_id)

func _reconcile() -> void:
    if not _dirty:return
    _dirty=false
    var live:Dictionary={}
    for item in _model.snapshot().items:live[item.id]=true
    for id in _routes.keys():
        if not live.has(id):
            var old:Dictionary=_routes[id]
            _forget(id)
            _send("dismiss",old)
            if _child.is_empty():return

static func _counter(value:Variant) -> bool:
    return typeof(value) in [TYPE_INT,TYPE_FLOAT] and value>=1 and value<=2147483647 and int(value)==value

func _accept(packet:Dictionary) -> bool:
    if packet.get("event")=="ready" and not ready:
        ready=true
        return true
    if not ready or not _counter(packet.get("id")) or not _counter(packet.get("serial")):return false
    var remote:=int(packet.id)
    var serial:=int(packet.serial)
    var local:int=_by_remote.get(remote,0)
    if packet.get("event")=="remove":
        if local!=0 and _routes[local].serial==serial:
            _forget(local)
            _model.dismiss(local)
        return true
    if packet.get("event")!="post" or not packet.get("actions") is Array or packet.actions.size()>3:return false
    if local!=0 and serial<=_routes[local].serial:return false
    var urgency:Variant=packet.get("urgency")
    if typeof(urgency) not in [TYPE_INT,TYPE_FLOAT] or int(urgency)!=urgency or int(urgency) not in [0,1,2]:return false
    for button in packet.actions:
        if not button is Dictionary:return false
        if button.get("label")=="":button.label=TranslationServer.translate("打开")
    var result:Dictionary=_model.publish({
        "source":{"id":SOURCE,"name":packet.get("name")},
        "title":packet.get("title"),"body":packet.get("body"),"replaces_id":local,
        "timestamp_ms":int(Time.get_unix_time_from_system()*1000),
        "actions":packet.actions,"urgency":int(urgency),"privacy":"private"})
    if not result.accepted:return false
    _by_remote[remote]=result.id
    _routes[result.id]={"id":remote,"serial":serial,"revision":result.revision}
    var state:Dictionary=_model.snapshot()
    if urgency>0 and state.active and not state.locked and local==0:
        banner.emit(result.id,packet.name+" · "+packet.title)
    return true

func poll() -> void:
    if _child.is_empty():return
    _reconcile()
    if _child.is_empty():return
    var now:=Time.get_ticks_msec()
    if not ready and now>_alive_until:
        stop()
        return
    var count:=mini(MAX_PACKET,int(_child.stderr.get_length()))
    if count>0:_child.stderr.get_buffer(count)
    count=mini(MAX_PACKET,int(_child.stdio.get_length()))
    if count>0:_buffer.append_array(_child.stdio.get_buffer(count))
    var delimiter:=_buffer.find(10)
    while delimiter>=0:
        var message:Variant=JSON.parse_string(_buffer.slice(0,delimiter).get_string_from_utf8())
        _buffer=_buffer.slice(delimiter+1)
        if delimiter>MAX_PACKET or not message is Dictionary or not _accept(message):
            stop()
            return
        if _child.is_empty():return
        _reconcile()
        if _child.is_empty():return
        delimiter=_buffer.find(10)
    if _buffer.size()>MAX_PACKET:
        stop()
        return
    if now>=_next_check:
        _next_check=now+1000
        if not OS.is_process_running(_child.pid) and _child.stdio.get_length()==0:stop()

func stop() -> void:
    if _child.is_empty():return
    ready=false
    _model.changed.disconnect(_changed)
    _model.action_requested.disconnect(_activated)
    _child.stdio.close()
    _child.stderr.close()
    _owner.retire_provider(_child.pid)
    _child.clear()
    _routes.clear()
    _by_remote.clear()
    _buffer.clear()
    _model.revoke_source(SOURCE)
    _model=null
    _owner=null

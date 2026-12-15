# SPDX-License-Identifier: GPL-3.0-only
extends Node
## One outstanding request per view. The helper exits after one packet.
## Numbers, messages and modem object IDs never appear in process arguments.
const Books=preload("res://scripts/handset/book.gd")
const Utf8=preload("res://scripts/shared/strict_json.gd")
const ERRORS:=["UNAVAILABLE","NO_SIM","MULTIPLE","NO_NETWORK","STALE","UNCERTAIN"]
const WRITE:=["dial","send","answer","hangup"]
const MAX_RESPONSE:=144000
signal finished(operation:String,response:Dictionary)
var _child:Dictionary={}
var _reply:=PackedByteArray()
var _until:=0
var _op:=""
var _owner:=Callable()
var token:=""
var registered:=false
var voice:=false
var sms:=false
var reason:="UNAVAILABLE"

func _ready()->void:set_process(not _child.is_empty())
func busy()->bool:return _op!=""

static func _helper(args:PackedStringArray)->String:
    if OS.get_name()!="Linux" or not OS.has_feature("arm64"):return ""
    if not ProjectSettings.get_setting("application/plyra/resource_pack",false) and "--verify" not in args:return ""
    var pack:=""
    var flag:=""
    for i in args.size():
        if args[i].begins_with("--plyra-pack"):
            if args[i]!="--plyra-pack" or pack!="" or i+1>=args.size():return ""
            pack=args[i+1]
        if args[i].begins_with("--plyra-radio"):
            if flag!="" or not args[i].begins_with("--plyra-radio="):return ""
            flag=args[i]
    var sha:=flag.trim_prefix("--plyra-radio=")
    if sha.length()!=64 or not sha.is_valid_hex_number(false):return ""
    if not pack.begins_with("/") or pack!=pack.simplify_path() or not FileAccess.file_exists(pack) or pack.get_file()!="plyra-mobile.pck":return ""
    var parent:=DirAccess.open(pack.get_base_dir())
    if parent==null or parent.is_link(pack.get_file()) or parent.is_link("native"):return ""
    var path:=pack.get_base_dir().path_join("native/plyra-radio")
    var dir:=DirAccess.open(path.get_base_dir())
    if dir==null or dir.is_link(path.get_file()) or not FileAccess.file_exists(path) or FileAccess.get_size(path)>262144:return ""
    return path if FileAccess.get_sha256(path)==sha else ""

func bind(guard:Callable)->void:_owner=guard

func request(op:String,arg:="",body:="")->bool:
    if busy() or not _owner.is_valid() or not _owner.call():return false
    if op not in ["probe","calls","inbox"] and op not in WRITE:return false
    if op!="probe" and token.is_empty():return false
    if op in ["dial","send"] and (arg.is_empty() or Books.number(arg)!=arg or not registered):return false
    if op=="send" and (body.strip_edges().is_empty() or body.length()>640):return false
    if op in ["answer","hangup"] and not _id(arg):return false
    if (op in ["dial","calls","answer","hangup"] and not voice) or (op in ["send","inbox"] and not sms):return false
    var args:=OS.get_cmdline_user_args()
    if "--verify" in args and op in WRITE:return false
    var helper:=_helper(args)
    _op=op
    if op=="probe":_clear()
    if helper.is_empty():
        _complete.call_deferred({"code":"UNAVAILABLE"})
        return true
    var payload:=(op+"\n"+token+"\n"+arg+"\n"+body).to_utf8_buffer()
    if payload.size()>3072:
        _op=""
        return false
    var packet:=PackedByteArray([0,0])
    packet.encode_u16(0,payload.size())
    packet.append_array(payload)
    _child=OS.execute_with_pipe(helper,PackedStringArray(),false)
    if _child.is_empty() or not _child.stdio.store_buffer(packet):
        _complete.call_deferred({"code":"UNAVAILABLE"})
        return true
    _until=Time.get_ticks_msec()+11000
    set_process(true)
    return true

func _clear()->void:
    token=""
    voice=false;sms=false;registered=false
    reason="UNAVAILABLE"

func _close()->void:
    set_process(false)
    if not _child.is_empty():
        _child.stdio.close()
        _child.stderr.close()
        OS.is_process_running(_child.pid)
        _child={}
    _reply.clear()
    _op=""

func _exit_tree()->void:_close()

static func _id(value:String)->bool:
    return not value.is_empty() and value.length()<=10 and value[0] in "0123456789" and value.is_valid_int()

static func _ticket(value:String)->bool:
    if value.length()>95 or not value.begins_with(":"):return false
    var parts:=value.substr(1).split("@")
    if parts.size()!=3 or not _id(parts[1]) or not _id(parts[2]):return false
    var address:=parts[0].split(".")
    return address.size()==2 and _id(address[0]) and _id(address[1])

static func _hex(value:String,max_bytes:int)->Variant:
    if value=="":return ""
    if value.length()>2*max_bytes or value.length()%2!=0 or value[0] in "+-" or not value.is_valid_hex_number(false):return null
    var b:=value.hex_decode()
    if b.size()*2!=value.length() or not Utf8.strict_utf8(b,max_bytes):return null
    return b.get_string_from_utf8()

static func parse(op:String,raw:PackedByteArray)->Dictionary:
    var invalid:={"code":"UNCERTAIN" if op in WRITE else "UNAVAILABLE"}
    if raw.is_empty() or raw.size()>MAX_RESPONSE or raw[-1]!=10 or raw.has(0):return invalid
    var lines:=raw.get_string_from_ascii().trim_suffix("\n").split("\n")
    if lines[-1] in ERRORS:return {"code":lines[-1]}
    if op=="probe":
        var s:=lines[0].split("\t")
        if lines.size()!=1 or s.size()!=5 or s[0]!="READY" or not _ticket(s[1]):return invalid
        if s[2] not in ["0","1"] or s[3] not in ["0","1"] or not s[4].is_valid_int():return invalid
        return {"code":"READY","token":s[1],"voice":s[2]=="1","sms":s[3]=="1","registered":int(s[4]) in [8,11]}
    if op in WRITE:
        return {"code":"ACCEPTED"} if lines.size()==1 and lines[0]=="ACCEPTED" else invalid
    if op not in ["inbox","calls"] or lines.size()>26 or lines[-1]!="DONE":return invalid
    var records:=[]
    var more:=false
    for j in range(lines.size()-1):
        if j==lines.size()-2 and lines[j]=="LIMIT":
            more=true
            continue
        var cols:=lines[j].split("\t")
        if records.size()>=24 or cols.size()!=(4 if op=="calls" else 5) or not _id(cols[1]):return invalid
        var number:Variant=_hex(cols[3 if op=="calls" else 2],96)
        if not number is String or (number!="" and not Books.safe_line(number,96)):return invalid
        if op=="calls":
            if cols[0]!="C" or not cols[2].is_valid_int() or int(cols[2]) not in range(8):return invalid
            records.append({"id":cols[1],"number":number,"state":int(cols[2])})
        else:
            var body:Variant=_hex(cols[3],2560)
            var at:Variant=_hex(cols[4],64)
            if cols[0]!="S" or not body is String or not at is String or (at!="" and not Books.safe_line(at,64)):return invalid
            records.append({"id":cols[1],"number":number,"body":body,"at":at})
    return {"code":"DONE","items":records,"more":more}

func _complete(result:Dictionary)->void:
    if _op.is_empty():return
    var action:=_op
    _close()
    if result.code=="READY":
        token=result.token;registered=result.registered
        voice=result.voice;sms=result.sms
        reason=result.code
    elif result.code in ERRORS:
        _clear()
        reason=result.code
    finished.emit(action,result)

func _process(_delta:float)->void:
    if _child.is_empty():return
    var size:=mini(4096,int(_child.stderr.get_length()))
    if size>0:_child.stderr.get_buffer(size)
    size=mini(16384,int(_child.stdio.get_length()))
    if size>0:_reply.append_array(_child.stdio.get_buffer(size))
    if _reply.size()>MAX_RESPONSE or Time.get_ticks_msec()>_until:
        _complete({"code":"UNCERTAIN" if _op in WRITE else "UNAVAILABLE"})
    elif not OS.is_process_running(_child.pid) and _child.stdio.get_length()==0:
        _complete(parse(_op,_reply))

func status(is_sms:bool)->String:
    match reason:
        "NO_SIM":return "没有可用的 SIM 卡"
        "MULTIPLE":return "有多个调制解调器，请先在系统中选择"
        "STALE":return "SIM 卡或服务已变化，请刷新"
        "UNCERTAIN":return "结果未确认，请先核实再操作"
        "NO_NETWORK":return "尚未注册蜂窝网络"
        "READY":
            if not (sms if is_sms else voice):return "系统未提供短信服务" if is_sms else "系统未提供语音通话"
            if not registered:return "尚未注册蜂窝网络"
            return "已连接蜂窝网络"
    return "短信服务不可用，仍可写草稿" if is_sms else "通话服务不可用，仍可保存号码"

# SPDX-License-Identifier: GPL-3.0-only
extends Node
## A local Shell gate, not disk encryption or an OS-session lock. No secret
## enters Settings, a LineEdit, argv, logs or the ordinary layout snapshots.
const Files=preload("res://scripts/storage/mobile_store.gd")
const PATH:="user://mobile-lock-v1"
const KDF:="pbkdf2-sha256-600000"
const SWIPE:="swipe-v1"
const LIMIT:=256
signal finished(operation:String,result:String)
var protected:=false
var damaged:=false
var failures:=0
var _until:=0
var _path:=""
var _fingerprint:=""
var _salt:=PackedByteArray()
var _verifier:=PackedByteArray()
var _next_salt:=PackedByteArray()
var _granted:=false
var _pending:=""
var _worker:Dictionary={}
var _answer:=PackedByteArray()
var _deadline:=0
var _generation:=0
var _ticket:=0
var _helper_path:=""

static func helper(args:PackedStringArray)->String:
    if OS.get_name() not in ["macOS","Linux"] or not OS.has_feature("arm64"):return ""
    if not ProjectSettings.get_setting("application/plyra/resource_pack",false) and "--verify" not in args:return ""
    var pack:=""
    var flag:=""
    for i in args.size():
        if args[i].begins_with("--plyra-pack"):
            if args[i]!="--plyra-pack" or pack!="" or i+1>=args.size():return ""
            pack=args[i+1]
        if args[i].begins_with("--plyra-pin"):
            if flag!="" or not args[i].begins_with("--plyra-pin="):return ""
            flag=args[i]
    var sha:=flag.trim_prefix("--plyra-pin=")
    if sha.length()!=64 or not sha.is_valid_hex_number(false):return ""
    if not pack.begins_with("/") or pack!=pack.simplify_path() or not FileAccess.file_exists(pack) or pack.get_file()!="plyra-mobile.pck":return ""
    var parent:=DirAccess.open(pack.get_base_dir())
    if parent==null or parent.is_link(pack.get_file()) or parent.is_link("native"):return ""
    var path:=pack.get_base_dir().path_join("native/plyra-pin")
    var dir:=DirAccess.open(path.get_base_dir())
    if dir==null or dir.is_link(path.get_file()) or not FileAccess.file_exists(path) or FileAccess.get_size(path)>262144:return ""
    return path if FileAccess.get_sha256(path)==sha else ""

func _ready()->void:set_process(false)

func configure(path:String)->void:
    _path=path
    _helper_path=helper(OS.get_cmdline_user_args())
    var f:=Files.read_text(_path,LIMIT)
    # A damaged or unsupported record never silently becomes swipe mode.
    damaged=true
    protected=true
    if not f.ok:return
    _fingerprint=f.fingerprint
    if not f.exists or f.text==SWIPE:
        damaged=false
        protected=false
        return
    var parts:PackedStringArray=f.text.split(":")
    if parts.size()!=5 or parts[0]!=KDF:return
    for i in [1,2]:
        if parts[i].length()!=32*i or not parts[i].is_valid_hex_number(false) or parts[i][0] in ["-","+"]:return
    for i in [3,4]:
        if parts[i].length()>11 or str(parts[i].to_int())!=parts[i] or parts[i].to_int()<0:return
    _salt=parts[1].hex_decode()
    _verifier=parts[2].hex_decode()
    failures=parts[3].to_int()
    if failures>16 or _salt.size()!=16 or _verifier.size()!=32:return
    var remaining:=clampi(parts[4].to_int()-int(Time.get_unix_time_from_system()),0,300)
    _until=Time.get_ticks_msec()+remaining*1000
    damaged=false

func available()->bool:return not _helper_path.is_empty() and not damaged
func busy()->bool:return not _pending.is_empty()
func wait_seconds()->int:return maxi(0,ceili((_until-Time.get_ticks_msec())/1000.))

func revoke()->void:
    _generation+=1
    _granted=false

func current()->bool:
    var f:=Files.read_text(_path,LIMIT)
    return f.ok and not damaged and f.fingerprint==_fingerprint

func submit(op:String,pin:PackedByteArray)->bool:
    if busy() or not available() or wait_seconds()>0 or pin.size()!=6:return false
    if op not in ["unlock","change","remove","save"]:return false
    if op=="save":
        if protected and not _granted:return false
    elif not protected:return false
    for byte in pin:
        if byte<48 or byte>57:return false
    if not current() or helper(OS.get_cmdline_user_args())!=_helper_path:return false
    _next_salt=Crypto.new().generate_random_bytes(16) if op=="save" else _salt
    if _next_salt.size()!=16:return false
    var packet:=pin.duplicate()
    packet.append_array(_next_salt)
    _worker=OS.execute_with_pipe(_helper_path,PackedStringArray(),false)
    var written:bool=not _worker.is_empty() and _worker.stdio.store_buffer(packet)
    packet.fill(0)
    if not written:
        _close()
        return false
    _deadline=Time.get_ticks_msec()+6500
    _pending=op
    _ticket=_generation
    _granted=false
    set_process(true)
    return true

func _close()->void:
    set_process(false)
    if not _worker.is_empty():
        _worker.stdio.close()
        _worker.stderr.close()
        OS.is_process_running(_worker.pid)
    _worker={}
    _pending=""
    _answer.fill(0)
    _answer.clear()

func _exit_tree()->void:_close()

func _process(_delta:float)->void:
    if not busy():return
    var n:=mini(33,int(_worker.stdio.get_length()))
    if n>0:_answer.append_array(_worker.stdio.get_buffer(n))
    if _answer.size()>32 or Time.get_ticks_msec()>_deadline:
        _finish(false)
    elif not OS.is_process_running(_worker.pid) and _worker.stdio.get_length()==0:
        _finish(_answer.size()==32)

func _persist(salt:PackedByteArray,hash_value:PackedByteArray,count:int,delay:int)->bool:
    var data:=SWIPE
    if not salt.is_empty():
        var until:=int(Time.get_unix_time_from_system())+delay if delay>0 else 0
        data="%s:%s:%s:%d:%d"%[KDF,salt.hex_encode(),hash_value.hex_encode(),count,until]
    var saved:=Files.write_text(_path,data,LIMIT,_fingerprint)
    if saved.error!=OK or saved.fingerprint!=data.sha256_text():return false
    _fingerprint=saved.fingerprint
    _salt=salt.duplicate()
    _verifier=hash_value.duplicate()
    protected=not salt.is_empty()
    failures=count
    _until=Time.get_ticks_msec()+delay*1000
    return true

func _finish(valid:bool)->void:
    var operation:=_pending
    var active:=_ticket==_generation
    var result:="unavailable"
    if valid and current():
        if operation=="save":
            if active and _persist(_next_salt,_answer,0,0):result="saved"
        elif not Crypto.new().constant_time_compare(_verifier,_answer):
            # Revoking the view cannot erase a wrong attempt in flight.
            var count:=mini(16,failures+1)
            var delay:=mini(300,30<<mini(4,count-5)) if count>=5 else 0
            if _persist(_salt,_verifier,count,delay):result="wrong"
            else:_until=Time.get_ticks_msec()+30000
        elif active:
            if operation=="remove":
                if _persist(PackedByteArray(),PackedByteArray(),0,0):result="removed"
            elif failures==0 or _persist(_salt,_verifier,0,0):
                _granted=operation=="change"
                result="correct"
    _close()
    if active:finished.emit(operation,result)

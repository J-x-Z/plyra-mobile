# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Optional output for the owner's evdev shortcuts. One process for all
## outputs. Only two button states from an active, unlocked desktop surface.
const STATES={114:"missing udev rule",115:"session unavailable",117:"uinput unavailable",
    100:"cannot create device",105:"udev isolation missing",103:"virtual feedback origin unavailable",
    112:"feedback node is not readable in this session"}
signal changed
var requested:=false
var running:=false
var state:=0:
    set(value):
        if value==state:return
        state=value
        changed.emit()

func description(english:bool)->String:
    match state:
        -1:return "Checking…" if english else "正在检测"
        0:return "Off" if english else "已关闭"
        43:return "Ready" if english else "已就绪"
        114:return "Missing udev rule" if english else "缺少 udev 规则"
        115:return "Session unavailable or already in use" if english else "当前会话不可用或已有实例"
        117:return "Cannot access /dev/uinput" if english else "无法访问 /dev/uinput"
        105:return "Device isolation not confirmed" if english else "设备隔离未确认"
        103:return "Loop guard unavailable" if english else "防回传不可用"
        112:return "Event node is not readable" if english else "事件节点没有读取权限"
        _:return "Unavailable" if english else "不可用"

var _pipe:FileAccess
var _pid:=0
var _deadline:=0
var _health_at:=0
var _pulse_at:=0
var _window:=-1
var _device:=-1
var _mask:=0

func start(args:PackedStringArray) -> void:
    if OS.get_name()!="Linux" or _pid!=0 or DisplayServer.get_name()=="headless":return
    var digests:=PackedStringArray()
    for arg in args:
        if arg.begins_with("--plyra-click-feedback="):digests.append(arg.get_slice("=",1))
    if digests.is_empty():return
    requested=true
    state=-2
    var i:=args.find("--plyra-pack")
    if (digests.size()!=1 or digests[0].length()!=64 or not digests[0].is_valid_hex_number(false)
            or args.count("--plyra-pack")!=1 or i+1>=args.size() or not args[i+1].is_absolute_path()):return
    var dir:=args[i+1].get_base_dir()
    var base:=DirAccess.open(dir)
    var helper:=dir.path_join("plyra-click-feedback")
    if base==null or base.is_link("plyra-click-feedback") or not FileAccess.file_exists(helper) or FileAccess.get_sha256(helper)!=digests[0]:
        push_warning("Plyra click feedback disabled: invalid helper.")
        return
    var proc:=OS.execute_with_pipe(helper,["--pipe"],false)
    if not proc.get("stdio") is FileAccess or proc.get("pid",0)<=0:
        push_warning("Plyra click feedback disabled: cannot launch the helper.")
        return
    _pipe=proc.stdio
    _pid=proc.pid
    _deadline=Time.get_ticks_msec()+4000
    state=-1

func _write(code:int) -> void:
    if _pipe==null or not _pipe.store_buffer(PackedByteArray([code])):
        # Never queue a past press to replay later. EOF also releases the pair.
        close(-2)

func release(window:int=-1) -> void:
    if _mask==0 or (window!=-1 and _window!=window):return
    _window=-1
    _device=-1
    _mask=0
    if running:_write(48)

func observe(event:InputEventMouseButton,window:int) -> void:
    if not running or event.device<0 or event.window_id!=window:return
    if event.button_index not in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:return
    if _mask and (_window!=window or _device!=event.device):return
    var bit:=1 if event.button_index==MOUSE_BUTTON_LEFT else 2
    var next:=_mask|bit if event.pressed and not event.canceled else _mask&~bit
    if next==_mask:return
    if next==0:
        release(window)
        return
    _mask=next
    _window=window
    _device=event.device
    _pulse_at=Time.get_ticks_msec()+350
    _write(48+_mask)

func tick() -> void:
    if _pid==0:return
    var now:=Time.get_ticks_msec()
    if not running:
        var reply:=_pipe.get_buffer(1) if _pipe.get_length()>0 else PackedByteArray()
        if not reply.is_empty():
            if reply[0]==43:
                running=true
                state=43
                print("PLYRA_CLICK_FEEDBACK_READY /dev/input/plyra-click-feedback")
            else:
                push_warning("Plyra click feedback disabled: "+str(STATES.get(reply[0],"unknown status")))
                close(int(reply[0]))
        elif now>=_deadline:
            push_warning("Plyra click feedback startup timed out.")
            close(-2)
        return
    if now>=_health_at:
        _health_at=now+500
        if not OS.is_process_running(_pid):
            push_warning("Plyra click feedback stopped.")
            close(-2)
            return
    if _mask!=0 and now>=_pulse_at:
        _pulse_at=now+350
        _write(46)

func close(reason:int=0) -> void:
    running=false
    _mask=0
    _device=-1
    _window=-1
    _pid=0
    if _pipe!=null:
        _pipe.close()
        _pipe=null
    state=reason

# FVPROV1 4975 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIzOWE3MWZjMDRlNTlhNWRlZmNhZTUzNjA3ZjkzMzdhYjBjMTAxMGJkM2ZiZTFiNmE5NmExMDRhY2I4MmE4MTQ3IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2NsaWNrX2ZlZWRiYWNrLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiZDVjNmE0OTE2NGQyOTEwYzMyNzFjYzJkOWMxNjU3Y2I5NzAyMGE0N2U4ODdiNjg2OTE2YmY2MTY0ZWM0MDk3OTU4YTMzOWMyYmYzZGMzOTA2YzM1NzQ4MzI3OGYzYjhhY2IyNzBmMWJjNzAyN2I0MWQwYTlkNTk4Nzg5MmUwMDkifV19XQ== FVPROV1-END

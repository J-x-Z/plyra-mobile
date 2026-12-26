# SPDX-License-Identifier: GPL-3.0-only
extends Node
## Display blanking only. Weston owns DPMS, the idle clock and native wake
## contact consumption. Neither the SceneTree nor application workers pause.
const IDLE_SECONDS := [0,30,60,120,300,600,900,1800]
const CLIENT_PATH := "res://assets/screen-power/client.py"
const CLIENT_SHA256 := "4db2414b5d8a2436f6034748d55ad9cfe1b43eb50a294f4baa0a5f77d4c25c9d"
const MAX_LINE := 4096
const MAX_PENDING := 4096
const REPLY_TIMEOUT_MS := 5000
signal changed
# Own a direct helper until its normal EOF exit is reaped, even if this
# controller leaves the tree. No worker, process group or unrelated PID is used.
class HelperReaper extends Node:
    const GROUP := "plyra_screen_power_owned_helpers_v1"
    var pids: Dictionary={}
    var delay:=0.0
    func _ready() -> void:
        add_to_group(GROUP);process_mode=Node.PROCESS_MODE_ALWAYS
    func _process(delta: float) -> void:
        delay+=delta
        if delay<0.05: return
        delay=0.0
        for pid in pids.keys():
            if not OS.is_process_running(pid): pids.erase(pid)
        if pids.is_empty(): queue_free()
var _state := {"available":false,"screen_off":false,"idle_seconds":300,"revision":0,"error":"provider_unavailable"}
var _desired_idle := 300
var _stdio: FileAccess
var _stderr: FileAccess
var _pid := -1
var _pending: Array[PackedByteArray] = []
var _pending_bytes := 0
var _output := PackedByteArray()
var _write_stalled_at := 0
var _last_reply_ms := 0
var _overlay: ColorRect
var _touches: Dictionary = {}
var _buttons: Dictionary = {}
var _keys: Dictionary = {}
var _wake_sent := false

func _ready() -> void:
    process_mode=Node.PROCESS_MODE_ALWAYS
    set_process(false)

func snapshot() -> Dictionary:
    return _state.duplicate(true)

func start(timeout_seconds: int=300,enabled: bool=true) -> bool:
    if not timeout_seconds in IDLE_SECONDS or _stdio!=null or not is_inside_tree(): return false
    _desired_idle=timeout_seconds
    _state["idle_seconds"]=timeout_seconds
    if not enabled or OS.get_name()!="Linux": return false
    var script:=_prepare_client()
    if script.is_empty() or not FileAccess.file_exists("/usr/bin/python3"): return false
    var owned:=OS.execute_with_pipe("/usr/bin/python3",PackedStringArray(["-I","-u",script]),false)
    if owned.is_empty() or not owned.get("stdio") is FileAccess or not owned.get("stderr") is FileAccess: return false
    _stdio=owned.stdio;_stderr=owned.stderr;_pid=int(owned.get("pid",-1))
    _last_reply_ms=Time.get_ticks_msec()
    var reaper: HelperReaper
    for candidate in get_tree().get_nodes_in_group(HelperReaper.GROUP):
        if candidate is HelperReaper and not candidate.is_queued_for_deletion(): reaper=candidate;break
    if reaper==null:
        reaper=HelperReaper.new();get_tree().root.add_child.call_deferred(reaper)
    if _pid>0: reaper.pids[_pid]=true
    _queue({"action":"config","idle_seconds":_desired_idle})
    set_process(true)
    return true

func set_idle_seconds(value: int) -> bool:
    if not value in IDLE_SECONDS: return false
    if value==_desired_idle: return true
    _desired_idle=value
    if _stdio==null: return false
    return _queue({"action":"config","idle_seconds":value})

func _queue(command: Dictionary) -> bool:
    if _stdio==null: return false
    var bytes: PackedByteArray=(JSON.stringify(command)+"\n").to_utf8_buffer()
    if bytes.size()>512 or _pending_bytes+bytes.size()>MAX_PENDING: return false
    _pending.append(bytes);_pending_bytes+=bytes.size()
    return true

func _process(_delta: float) -> void:
    if _stdio==null: return
    while not _pending.is_empty():
        var bytes: PackedByteArray=_pending[0]
        if not _stdio.store_buffer(bytes):
            if _write_stalled_at==0: _write_stalled_at=Time.get_ticks_msec()
            if Time.get_ticks_msec()-_write_stalled_at>3000: _unavailable()
            break
        _pending.pop_front();_pending_bytes-=bytes.size();_write_stalled_at=0
    if _stdio==null: return
    var count:=mini(int(_stdio.get_length()),16384)
    if count>0: _output.append_array(_stdio.get_buffer(count))
    if _output.size()>MAX_LINE*8: _unavailable();return
    var delivered:=0
    while delivered<16:
        var newline:=_output.find(10)
        if newline<0:
            if _output.size()>MAX_LINE: _unavailable()
            break
        if newline>MAX_LINE: _unavailable();return
        var line:=_output.slice(0,newline);_output=_output.slice(newline+1)
        if not _accept(line.get_string_from_utf8()): _unavailable();return
        delivered+=1
    if _expire_reply_if_needed(Time.get_ticks_msec()): return
    if _stderr!=null:
        count=mini(int(_stderr.get_length()),4096)
        if count>0: _stderr.get_buffer(count)
    if _pid>0 and not OS.is_process_running(_pid) and _stdio.get_length()==0:
        _unavailable()

func _expire_reply_if_needed(now_ms: int) -> bool:
    # A live but stalled child must not keep an acknowledged-off guard forever.
    # Native STATUS/heartbeats do not count as compositor input activity.
    if now_ms-_last_reply_ms<REPLY_TIMEOUT_MS: return false
    _unavailable()
    return true

func _accept(line: String) -> bool:
    var parser:=JSON.new()
    if parser.parse(line)!=OK or not parser.data is Dictionary: return false
    var value: Dictionary=parser.data
    if not value.get("available") is bool or not value.get("screen_off") is bool: return false
    var seconds: Variant=value.get("idle_seconds")
    var revision: Variant=value.get("revision")
    if not _integer(seconds) or not int(seconds) in IDLE_SECONDS or not _integer(revision) or float(revision)<0 or float(revision)>=9007199254740992.0: return false
    if value.has("error") and (not value.error is String or value.error.length()>80): return false
    var next: Dictionary={"available":value.available,"screen_off":value.available and value.screen_off,"idle_seconds":int(seconds),"revision":int(revision),"error":value.get("error","")}
    _last_reply_ms=Time.get_ticks_msec()
    if next==_state: return true
    _state=next
    if not _state.screen_off: _wake_sent=false
    _sync_overlay()
    changed.emit()
    return true

static func _integer(value: Variant) -> bool:
    return (value is int or value is float) and is_finite(float(value)) and float(value)==floor(float(value))

func is_screen_off() -> bool:
    return _state.available and _state.screen_off

func intercept_input(event: InputEvent) -> bool:
    # This guard complements the compositor's native grabs. A Down that reaches
    # the Shell while it knows the screen is off owns its complete Up as well.
    var off:=is_screen_off()
    var owned:=false
    var pressed:=false
    if event is InputEventScreenTouch:
        owned=_touches.has(event.index);pressed=event.pressed and not event.canceled
        # A touch slot can be reused after the compositor consumes the old Up.
        # A new Down on a lit display starts a new lifetime. A late drag or Up
        # alone must still be swallowed, even after the wake acknowledgement.
        if pressed and not off:
            _touches.erase(event.index)
            owned=false
        elif off and pressed: _touches[event.index]=true
        else: _touches.erase(event.index)
    elif event is InputEventScreenDrag:
        owned=_touches.has(event.index)
    elif event is InputEventMouseButton:
        owned=_buttons.has(event.button_index) or not _touches.is_empty();pressed=event.pressed
        if (off or owned) and pressed: _buttons[event.button_index]=true
        if not pressed: _buttons.erase(event.button_index)
    elif event is InputEventMouseMotion:
        owned=not _buttons.is_empty() or not _touches.is_empty()
    elif event is InputEventKey:
        var code: int=event.physical_keycode if event.physical_keycode!=KEY_NONE else event.keycode
        owned=_keys.has(code);pressed=event.pressed and not event.echo
        if off and pressed: _keys[code]=true
        if not event.pressed: _keys.erase(code)
    if off and pressed and not _wake_sent:
        _wake_sent=_queue({"action":"wake"})
    return off or owned

func _sync_overlay() -> void:
    if is_screen_off() and not is_instance_valid(_overlay):
        var layer:=CanvasLayer.new();layer.name="ScreenOffInputGuard";layer.layer=127;add_child(layer)
        _overlay=ColorRect.new();_overlay.name="AcknowledgedScreenOff";_overlay.color=Color.BLACK
        _overlay.mouse_filter=Control.MOUSE_FILTER_STOP;_overlay.focus_mode=Control.FOCUS_NONE
        layer.add_child(_overlay);_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    elif not is_screen_off() and is_instance_valid(_overlay):
        var layer:=_overlay.get_parent();_overlay=null
        remove_child(layer);layer.queue_free()

func _unavailable() -> void:
    _release_pipes()
    _state={"available":false,"screen_off":false,"idle_seconds":_desired_idle,"revision":0,"error":"provider_unavailable"}
    _sync_overlay();changed.emit()

func _release_pipes() -> void:
    if _stdio!=null: _stdio.close();_stdio=null
    if _stderr!=null: _stderr.close();_stderr=null
    _pending.clear();_pending_bytes=0;_output.clear()
    # Closing stdin requests the normal helper exit. Its reaper keeps ownership.
    _pid=-1;set_process(false)

func _exit_tree() -> void:
    _release_pipes()

static func _digest(bytes: PackedByteArray) -> String:
    var hash:=HashingContext.new()
    if hash.start(HashingContext.HASH_SHA256)!=OK or hash.update(bytes)!=OK: return ""
    return hash.finish().hex_encode()

static func _safe_absolute(path: String) -> bool:
    if not path.is_absolute_path() or path.simplify_path()!=path or path.contains("\\"): return false
    var cursor_path:="/"
    for part in path.substr(1).split("/",false):
        var directory:=DirAccess.open(cursor_path)
        if directory==null or directory.is_link(part): return false
        cursor_path=cursor_path.path_join(part)
    return true

static func _prepare_client() -> String:
    var source:=FileAccess.open(CLIENT_PATH,FileAccess.READ)
    if source==null or source.get_length()<64 or source.get_length()>32768: return ""
    var bytes:=source.get_buffer(source.get_length());source.close()
    if _digest(bytes)!=CLIENT_SHA256: return ""
    var base:=ProjectSettings.globalize_path("user://screen-power-runtime")
    for directory_path in [base,base.path_join(CLIENT_SHA256)]:
        if not _safe_absolute(directory_path): return ""
        if not DirAccess.dir_exists_absolute(directory_path) and DirAccess.make_dir_absolute(directory_path)!=OK: return ""
        if not _safe_absolute(directory_path) or FileAccess.set_unix_permissions(directory_path,448)!=OK: return ""
    var target:=base.path_join(CLIENT_SHA256).path_join("client.py")
    if not _safe_absolute(target): return ""
    if FileAccess.file_exists(target):
        if FileAccess.get_unix_permissions(target)!=384 or FileAccess.get_sha256(target)!=CLIENT_SHA256: return ""
        return target
    var output:=FileAccess.open(target,FileAccess.WRITE)
    if output==null: return ""
    if not output.store_buffer(bytes): output.close();return ""
    output.close()
    if not _safe_absolute(target) or FileAccess.set_unix_permissions(target,384)!=OK or FileAccess.get_sha256(target)!=CLIENT_SHA256: return ""
    return target

# FVPROV1 11312 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJmY2FlMzRmNmQ1OGVjNDQzMzcxM2Q0YjM4YmJhOTIyZmQ4MGIzNTFhMTFlODlkZjQwMGEwZDdiODk0MTE5OWRhIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NjcmlwdHMvc2NyZWVuX3Bvd2VyX2NvbnRyb2xsZXIuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI4Zjk4ZDBhMGY2YTlmNGJjODU4MjcwN2JkM2M5YTM2MmQ4MDI3ODY2ZTI1YTIxNWQxNjlmOTZmNmUzMmVkOTk3MWUxYjVlM2QwNDQyZDIwNTY3ODNlNjE0YWFkOWQ4NzJiOWU5ZTFmN2Q0Njg4ZmMxOWNiYTMyNGViYmU5NzMwZiJ9XX1d FVPROV1-END

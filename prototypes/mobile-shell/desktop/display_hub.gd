# SPDX-License-Identifier: GPL-3.0-only
extends Node
## One independent workspace per native Window; no desktop or touch preference
## is inferred from instruction set. A choice of primary belongs to Plyra only.
const Desk=preload("res://desktop/desktop_shell.gd")
const Phone=preload("res://scripts/shell.gd")
const Host=preload("res://desktop/desktop_host.gd")
const Form=preload("res://desktop/form_factor.gd")
const Store=preload("res://scripts/storage/mobile_store.gd")
const PREF:="user://primary-output.txt"
var host:=Host.new()
var policy:=preload("res://desktop/desktop_policy.gd").new()
var feedback:=preload("res://desktop/click_feedback.gd").new()
var outputs:Dictionary={}
var windows:Dictionary={}
var shells:Dictionary={}
var modes:Dictionary={}
var titles:Dictionary={}
var primary:=""
var root_name:=""
var override_mode:=Form.AUTO
var _fingerprint:=""
var _testing:=false
var _placed:=false
var _placing:=false
var _next_scan:=0
var _preferred:=""
var pointer_output:=""
var _adapt_at:=-1
var _routing:=0
signal primary_changed(output:String)

func _ready() -> void:
    var args:=OS.get_cmdline_user_args()
    _testing="--verify" in args
    if "--plyra-desktop" in args:override_mode=Form.DESK
    if "--plyra-handheld" in args:override_mode=Form.PHONE
    var manual:=OS.get_environment("PLYRA_UI_MODE")
    if manual in [Form.PHONE,Form.DESK,Form.AUTO]:override_mode=manual
    if "--plyra-outputs" in args and host.direct:
        outputs=host.topology()
    if outputs.is_empty():
        windows[""]=get_window()
        _install("",Form.screen(get_window(),override_mode))
    else:
        root_name=outputs.keys()[0]
        for page in host.workspaces():
            if page.focused and outputs.has(page.output):root_name=page.output
        primary=root_name
        if not _testing:
            var pref:=Store.read_text(PREF,256)
            if pref.ok:
                _fingerprint=pref.fingerprint
                _preferred=str(pref.text).strip_edges()
                if outputs.has(_preferred):primary=_preferred
        _create_output(root_name,get_window())
        for connector in outputs:
            if connector==root_name:continue
            _add_display(connector)
        call_deferred("_place_outputs")
    for connector in windows:
        var w:Window=windows[connector]
        w.size_changed.connect(_queue_adapt)
        if connector!="":
            w.mouse_entered.connect(pointer_entered.bind(connector))
            w.mouse_exited.connect(pointer_left.bind(connector))
    if modes.values().has(Form.DESK):feedback.start(args)
    print("PLYRA_DISPLAYS ",modes," selected=",primary," policy=",override_mode)
    if policy.managed:print("PLYRA_LOGIN managed=true pause=",policy.grace()," native=",host.direct)

func _add_display(connector:String) -> void:
    var panel:=Window.new()
    panel.visible=false
    panel.force_native=true
    panel.own_world_3d=true
    panel.transient=false
    panel.gui_embed_subwindows=true
    panel.size=Vector2i(outputs[connector].size)
    add_child(panel)
    panel.close_requested.connect(_request_close.bind(connector))
    _create_output(connector,panel)

# An unplugged connector retains its scene, documents and application ownership.
# The compositor hides its surface until it returns. Never overwrite a preferred
# monitor merely because a dock is missing at startup.
func _sync_displays() -> void:
    var live:=host.topology()
    if live.is_empty() or live==outputs:return
    outputs=live
    _placed=false
    if not outputs.has(pointer_output):pointer_output=""
    if not outputs.has(primary):primary=outputs.keys()[0]
    if outputs.has(_preferred):primary=_preferred
    for connector in outputs:
        if windows.has(connector):continue
        _add_display(connector)
        var panel:Window=windows[connector]
        panel.size_changed.connect(_queue_adapt)
        panel.mouse_entered.connect(pointer_entered.bind(connector))
        panel.mouse_exited.connect(pointer_left.bind(connector))
    _queue_adapt()
    _place_outputs()

func _create_output(connector:String,w:Window) -> void:
    var caption:="Plyra · %s · %d"%[connector,OS.get_process_id()]
    titles[caption]=connector
    w.title=caption
    windows[connector]=w
    if not w.visible:w.show()
    _install(connector,_mode_for(connector))

func _mode_for(connector:String) -> String:
    var prev:String=modes.get(connector,"")
    if not outputs.has(connector):return Form.screen(windows[connector],override_mode,prev)
    var info:Dictionary=outputs[connector]
    return Form.choose(Vector2(info.size)*float(info.scale),info.scale,96.,override_mode,prev)

func _install(connector:String,kind:String) -> void:
    var shell:Node3D
    if kind==Form.DESK:
        shell=Desk.new()
        shell.hub=self
        shell.connector=connector
    else:
        shell=Phone.new()
        shell.handheld_ui=true
    shell.name="PlyraShell"
    if not connector.is_empty():shell.output_profile=connector
    shell.sibling_owner=route_existing.bind(connector)
    modes[connector]=kind
    shells[connector]=shell
    if connector==root_name:add_child(shell)
    else:windows[connector].add_child(shell)

func sibling_focused(connector:String) -> bool:
    if not _placed or _placing:return false
    for key in shells:
        if key==connector or not windows[key].has_focus():continue
        var other:Node=shells[key]
        if other._foreground_available() and not other._locked() and not other.quitting and not other.screen_power.is_screen_off():return true
    return false

func front() -> Node:
    return shells.get(primary)

func _request_close(connector:String) -> void:
    if not shells.has(connector):return
    var shell:Node=shells[connector]
    if modes[connector]==Form.DESK:shell.desktop_command("quit")
    else:shell.chat_reaper.request_quit()

func _queue_adapt() -> void:
    if override_mode==Form.AUTO:_adapt_at=Time.get_ticks_msec()+450

func _exit_tree() -> void:
    feedback.close()

func _process(_delta:float) -> void:
    feedback.tick()
    if host.direct and not _placing and Time.get_ticks_msec()>=_next_scan:
        _next_scan=Time.get_ticks_msec()+750
        _sync_displays()
    if _adapt_at<0 or _adapt_at>Time.get_ticks_msec() or _placing:return
    _adapt_at=-1
    for connector in shells.keys():
        if not connector.is_empty() and not outputs.has(connector):continue
        var kind:=_mode_for(connector)
        if kind==modes[connector]:continue
        var old:Node=shells[connector]
        # Preserve unsaved work and every in-flight pointer/application owner.
        if not old.session.windows.is_empty() or not old.deployment.is_empty() or old.home_editing or old.folder_sheet.visible or old.library_open or old._locked() or old.quitting or old.pref_dirty or old.pref_restore_failed or not old.retired_documents.is_empty() or not old.chrome_panel.is_empty() or old.router.active_count()>0:
            _adapt_at=Time.get_ticks_msec()+1200
            continue
        feedback.release(windows[connector].get_window_id())
        old.get_parent().remove_child(old)
        old.queue_free()
        _install(connector,kind)

func actual_outputs() -> Dictionary:
    return host.actual_outputs(titles)

func focus_desktop(connector:String) -> bool:
    return outputs.has(connector) and host.place(titles,connector)

func _place_outputs() -> void:
    if _placing:return
    _placing=true
    for attempt in 6:
        await get_tree().create_timer(.16).timeout
        if not is_inside_tree():return
        var actual:=actual_outputs()
        _placed=actual.size()==outputs.size()
        for connector in outputs:
            if actual.get(connector,"")!=connector:_placed=false
        if _placed:break
    if _placed:
        if get_window().mode in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN]:
            for connector in outputs:
                if connector!=root_name:windows[connector].mode=Window.MODE_FULLSCREEN
            await get_tree().create_timer(.2).timeout
        host.place(titles,primary,true)
    else:push_warning("Plyra could not confirm monitor placement.")
    _placing=false
    primary_changed.emit(primary)

func set_primary(connector:String) -> bool:
    if not _placed or not windows.has(connector) or actual_outputs().get(connector,"")!=connector:return false
    if not host.place(titles,connector,true):return false
    if not _testing and not _fingerprint.is_empty() and connector!=primary:
        var result:=Store.write_text(PREF,connector,256,_fingerprint)
        if result.error!=OK:
            push_warning("Plyra primary output could not be saved.")
        else:_fingerprint=result.fingerprint
    primary=connector
    _preferred=connector
    primary_changed.emit(primary)
    return true

# Wayland exposes pointer coordinates relative to a surface. Window.current_screen
# refers to the keyboard window on some hosts and cannot identify the pointer.
func pointer_entered(connector:String) -> void:
    if windows.has(connector):pointer_output=connector

func pointer_left(connector:String) -> void:
    if pointer_output==connector:pointer_output=""

func start_target(source:String) -> String:
    if not _placed or pointer_output.is_empty() or modes.get(pointer_output)!=Form.DESK:return source
    var w:Window=windows[pointer_output]
    return pointer_output if w.visible and w.mode!=Window.MODE_MINIMIZED else source

func keep_start_here(connector:String) -> void:
    if not _placed or modes.get(connector)!=Form.DESK:return
    # A transfer only retires a previously visible Start. Other planes do
    # not pan, mirror apps, receive input, or inherit a new primary setting.
    for other in shells:
        if other==connector or modes[other]!=Form.DESK:continue
        shells[other].dismiss_sibling_start()

func route_existing(key:String,source:String) -> bool:
    for connector in shells:
        if connector==source or not outputs.has(connector):continue
        var shell:Node=shells[connector]
        for row in shell.session.windows.values():
            if row.application_key==key:
                _route(connector,"select",row.id,source)
                return true
    return false

func shortcut(source:String,action:String) -> bool:
    if not _placed or action not in ["start","search","terminal","overview"]:return false
    var target:=primary if action=="terminal" else start_target(source)
    if target==source or modes.get(target)!=Form.DESK:
        _routing+=1
        return false
    _route(target,action,-1)
    return true

func _route(connector:String,action:String,id:int,from_start:String="") -> void:
    _routing+=1
    var ticket:=_routing
    if not focus_desktop(connector):return
    for attempt in 25:
        await get_tree().process_frame
        if not is_inside_tree() or ticket!=_routing or not shells.has(connector):return
        var target:Node=shells[connector]
        if target._foreground_available() and target.get_window().has_focus() and not target._locked() and not target.quitting:
            if action=="select" and target.session.windows.has(id) and modes.get(from_start)==Form.DESK:
                shells[from_start].dismiss_sibling_start()
            if modes[connector]==Form.DESK:target.desktop_command(action,id)
            elif action=="select" and target.session.windows.has(id):target._fullscreen(id)
            return

# FVPROV1 11411 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiOTJiYzVhZGI3OGU5YTIxN2M3MzczZTQ3NjU1NWEwYzUwOGUwYWUzY2E5N2Y5NTFhNGM0ZDU2YzFiNzcwZmJiIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL2Rlc2t0b3AvZGlzcGxheV9odWIuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJkY2Y3MjdiYzQ0MjNkODYzYWFjOTYxM2YyNTI3YTYyMTQzMGFlOWYwZTQzNjNlMDA3ZGY2MTI4NzkwMWJjOGU2NTFhZjlhNzVhMDNjOWJlNGFmZmE5NTYzNjNkZTNjZmZlZTVhYTI3ZjU5OGY3ZWI1MzQwY2NkZGE0OTU0MmYwMiJ9XX1d FVPROV1-END

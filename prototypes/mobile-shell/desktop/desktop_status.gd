# SPDX-License-Identifier: GPL-3.0-only
extends HBoxContainer
## Fit one row. Host panels stay with their existing owner; no second tray,
## global shortcut daemon, clipboard log or notification service is started.
const Icons=preload("res://scripts/desktop_icons.gd")
const Host=preload("res://desktop/desktop_host.gd")
const ENTRIES={
    "wallpaper":["photo","壁纸","Wallpaper"],"workspaces":["workspace","工作区","Workspaces"],
    "outputs":["monitor","主显示器","Primary display"],"clock":["time","日历","Calendar"],
    "media":["media","媒体","Media"],"tray":["tray","系统托盘","System tray"],
    "notifications":["bell","通知","Notifications"],"clipboard":["clipboard","剪贴板","Clipboard"],
    "network":["wifi","网络","Network"],"bluetooth":["bluetooth","蓝牙","Bluetooth"],
    "volume":["volume","音量","Volume"],"brightness":["sun","亮度","Brightness"],
    "battery":["battery","电池","Battery"],"controls":["controls","控制中心","Control center"],
    "session":["session","电源与会话","Power and session"],"more":["more","更多","More"]
}
const IMPORTANT:=["outputs","workspaces","notifications","volume","battery","controls","session"]
var _shell
var _host:Host
var buttons:Dictionary={}
var menu:=PopupMenu.new()
var flyout:=preload("res://desktop/desktop_popover.gd").new()
var _labels:Dictionary={}
var _hidden:Array=[]
var _callbacks:Array[Callable]=[]
var _lang:=1
var _cached:Array=[]
var _timer:=0
var clock:Button
var _tray_worker:Thread
var _tray_open:=false

func attach(row:HBoxContainer,shell,host:Host) -> void:
    _shell=shell
    _host=host
    name="Status"
    mouse_filter=Control.MOUSE_FILTER_IGNORE
    alignment=BoxContainer.ALIGNMENT_END
    row.add_child(self)
    add_theme_constant_override("separation",0)
    for key:String in ENTRIES:
        var b:=shell.strip._create(key,-1,_on_button.bind(key)) as Button
        b.gui_input.connect(_scroll.bind(key))
        buttons[key]=b
        if key=="clock":
            clock=b
            row.add_child(b)
            row.move_child(b,1)
        else:add_child(b)
    add_child(menu)
    add_child(flyout)
    var policy=shell.hub.policy if shell.hub!=null else preload("res://desktop/desktop_policy.gd").new()
    flyout.attach(shell,policy)
    menu.id_pressed.connect(_choose)
    menu.popup_hide.connect(func():_tray_open=false)
    set_process(false)
    _shell.clock_button.hide()
    _shell.controls_button.hide()
    _shell.mode_label.hide()
    if _shell.hub!=null:
        _shell.hub.primary_changed.connect(_primary)
        _shell.hub.feedback.changed.connect(sync)
    sync()

func _primary(_connector:String) -> void:
    _cached.clear()
    sync()

func _scroll(event:InputEvent,key:String) -> void:
    if not event is InputEventMouseButton or not event.pressed or key not in ["brightness","volume"]:return
    if event.button_index not in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:return
    buttons[key].accept_event()
    var now:=Time.get_ticks_msec()
    if now-_timer>=50:
        _timer=now
        var direction:=1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -1
        var state:Dictionary=_shell.system_status.snapshot()
        if state.get("status")!="ready" or state.get("pending",{}).has(key) or not state.get("capabilities",{}).get(key,{}).get("write",false):return
        var amount:int=state.get("values",{}).get(key,{}).get("percent",-1)
        if amount>=0:_shell._request_device_control(key,clampi(amount+5*direction,1 if key=="brightness" else 0,100),state.owner_epoch,state.sequence)

func sync() -> void:
    if not is_inside_tree() or _shell.display_geometry.is_empty():return
    var dp:float=_shell.desk.unit
    var width:float=_shell.session.viewport_size.x/dp
    var state:Dictionary=_shell.system_status.snapshot()
    var values:Dictionary=state.get("values",{}) if state.get("status")=="ready" else {}
    var prefs:Dictionary=_shell.preferences
    _lang=2 if prefs.locale.begins_with("en") else 1
    var multi:bool=_shell.hub!=null and _shell.hub.outputs.size()>1
    var primary:bool=multi and _shell.hub.primary==_shell.connector
    var stream:bool=not multi and _shell.hub!=null and _shell.hub.feedback.requested
    var relay_state:int=_shell.hub.feedback.state if stream else 0
    var now:=Time.get_datetime_dict_from_system()
    var stamp:="%02d:%02d"%[now.hour,now.minute]
    if width>=1040:stamp=("%02d / %02d   "%[now.month,now.day])+stamp
    var signature:=[dp,width,_lang,primary,multi,stream,relay_state,stamp,values,_shell.strip._ink,_shell.local_notices.size(),prefs.reduce_motion]
    if _cached==signature:return
    _cached=signature.duplicate(true)
    _hidden.clear()
    size_flags_horizontal=Control.SIZE_EXPAND_FILL if width>=1020 else Control.SIZE_SHRINK_END
    for key:String in ENTRIES:
        var b:Button=buttons[key]
        var text:String=ENTRIES[key][_lang]
        var enabled:=true
        if key=="workspaces":enabled=_host.direct
        if key=="outputs":enabled=multi or stream
        if key=="tray":enabled=_host.tray
        if key=="media":enabled=_host.has_media
        if key=="bluetooth":enabled=true
        if key=="clipboard":enabled=false
        if key in ["network","volume","brightness"]:enabled=true
        if key=="battery" and not values.has(key):enabled=false
        var visible_here:=width>=1360 or (width>=790 and key in IMPORTANT) or (width>=525 and key in ["notifications","volume","outputs","controls"]) or key in ["controls","session"]
        if key=="clock":visible_here=width>405
        if key=="more":visible_here=not _hidden.is_empty()
        if enabled and not visible_here and key not in ["clock","more"]:_hidden.append(key)
        b.visible=enabled and visible_here
        var symbol:String=ENTRIES[key][0]
        b.text=""
        var item:Dictionary=values.get(key,{})
        if item.has("percent"):
            text+="   %d%%"%int(item.percent)
            if key=="battery" and width>850:b.text="%d%%"%int(item.percent)
        if key=="outputs":
            if stream:
                text=("Click feedback" if _lang==2 else "点击反馈")+" · "+_shell.hub.feedback.description(_lang==2)
                if width>=1060:b.text="evdev"
            elif width>1510:b.text=_shell.connector
            if primary:text+=("  ·  Primary" if _lang==2 else "  ·  主屏")
        if key in ["network","bluetooth"]:
            var detail:String=item.get("label","") if item.get("connected",false) else ""
            if item.is_empty() or not item.get("available",true):detail="Unavailable" if _lang==2 else "暂不可用"
            elif detail.is_empty():detail=("On" if _lang==2 else "已开启") if item.get("enabled",false) else ("Off" if _lang==2 else "已关闭")
            text+="   ·   "+detail
        if key=="volume" and item.get("muted",false):symbol="mute"
        if key=="notifications" and _shell.local_notices.size()>0:b.text=str(_shell.local_notices.size())
        if key=="clock":b.text=stamp
        _labels[key]=text
        b.tooltip_text=text
        b.accessibility_name=text
        b.icon=null if key=="clock" else Icons.symbol(symbol,roundi(18*dp))
        _shell.strip._style(b,(primary or relay_state==43) and key=="outputs",true)

func _begin_menu() -> void:
    _tray_open=false
    menu.clear()
    _callbacks.clear()

func _item(label:String,command:Callable,on:=false) -> void:
    var pos:=_callbacks.size()
    _callbacks.append(command)
    if on:menu.add_icon_item(Icons.symbol("check",16),label,pos)
    else:menu.add_item(label,pos)
    if not command.is_valid():menu.set_item_disabled(pos,true)

func _show_menu(key:String) -> void:
    var source:Button=buttons[key] if buttons[key].visible else buttons.more
    var rect:=Rect2(source.get_screen_position(),source.size)
    if menu.item_count==0:_item("No items" if _lang==2 else "暂无项目",Callable())
    menu.reset_size()
    var x:=maxf(0,rect.end.x-menu.size.x)
    menu.popup(Rect2i(Vector2i(x,rect.end.y+2),Vector2i.ZERO))

func _choose(which:int) -> void:
    if which<0 or which>=_callbacks.size():return
    var act:=_callbacks[which]
    if act.is_valid():act.call_deferred()

func _process(_delta:float) -> void:
    if _tray_worker==null or _tray_worker.is_alive():return
    var entries:Variant=_tray_worker.wait_to_finish()
    _tray_worker=null
    set_process(false)
    if not _tray_open or not menu.visible or _shell._locked() or _shell.quitting:return
    _begin_menu()
    if entries is Array:
        for row in entries:_item(row.label,_host.activate_tray.bind(row.id))
    _show_menu("tray")

func _exit_tree() -> void:
    if _tray_worker!=null and _tray_worker.is_started():_tray_worker.wait_to_finish()

func _feedback_action(enable:bool) -> void:
    if not is_inside_tree() or _shell._locked() or _shell.quitting or _shell.hub==null:return
    var relay=_shell.hub.feedback
    if not relay.requested:return
    if enable:relay.start(OS.get_cmdline_user_args())
    else:relay.close()

func _feedback_items() -> void:
    var relay=_shell.hub.feedback
    var english:=_lang==2
    var renderer:=RenderingServer.get_current_rendering_driver_name().capitalize()
    _item("%s  ·  %s"%[DisplayServer.get_name(),renderer],Callable())
    _item(("Click feedback" if english else "点击反馈")+"  ·  "+relay.description(english),Callable(),relay.running)
    if relay.running:
        _item("/dev/input/plyra-click-feedback",Callable())
    if not relay.running and relay.state!=-1:
        _item("Check again" if english else "重新检测",_feedback_action.bind(true))
    if relay.state!=0:
        _item("Disable for now" if english else "临时关闭",_feedback_action.bind(false))

func show_standby() -> void:
    if _shell._locked() or _shell.quitting or not _shell._foreground_available():return
    if not _shell.chrome_panel.is_empty():_shell._close_system_chrome()
    flyout.present("standby",buttons.session.get_global_rect())

func show_calendar() -> void:
    if _shell._locked() or _shell.quitting or not _shell._foreground_available():return
    if not _shell.chrome_panel.is_empty():_shell._close_system_chrome()
    flyout.present("calendar",clock.get_global_rect())

func _on_button(key:String) -> void:
    if _shell._locked() or _shell.quitting or not _shell._foreground_available() or not _shell.deployment.is_empty():return
    if _shell.atlas.active:_shell._leave_map(-1)
    if not _shell.chrome_panel.is_empty():_shell._close_system_chrome()
    _begin_menu()
    match key:
        "more":
            for k in _hidden:_item(_labels[k],_on_button.bind(k))
        "outputs":
            if _shell.hub.outputs.size()<=1 and _shell.hub.feedback.requested:
                _feedback_items()
            else:
                for k in _shell.hub.outputs:
                    _item(k,_shell.hub.set_primary.bind(k),_shell.hub.primary==k)
        "workspaces":
            _item("Plyra overview" if _lang==2 else "Plyra 窗口概览",_shell._show_running_windows)
            for app in _host.clients():
                _item("%s   ·   %s"%[app.name,app.output],_host.select_client.bind(app.id),app.focused)
            for page in _host.workspaces():
                _item(page.output,_shell.hub.focus_desktop.bind(page.output),page.focused)
        "media":
            if not _host.has_media:
                _host.panel(key)
                return
            _item("Previous track" if _lang==2 else "上一曲",_host.media.bind("previous"))
            _item("Play / Pause" if _lang==2 else "播放 / 暂停",_host.media.bind("play-pause"))
            _item("Next track" if _lang==2 else "下一曲",_host.media.bind("next"))
        "tray":
            if _tray_worker==null:
                _tray_worker=Thread.new()
                if _tray_worker.start(_host.tray_entries)!=OK:_tray_worker=null
            if _tray_worker!=null:
                _tray_open=true
                _item("Loading…" if _lang==2 else "正在读取…",Callable())
                set_process(true)
        "network","bluetooth","brightness","volume","battery":
            _shell.open_device_page({"network":"network","bluetooth":"bluetooth","brightness":"appearance","volume":"sound","battery":"power"}[key])
            return
        "wallpaper":
            _shell.desktop_command("settings")
            return
        "notifications":
            if _host.mako_active():
                _item("Plyra notifications" if _lang==2 else "Plyra 通知",_shell._open_system_chrome.bind("notifications"))
                _item("Restore last system notification" if _lang==2 else "恢复最近一条系统通知",_host.restore_notice)
            else:
                if _shell.local_notices.is_empty() and _host.panel(key):return
                _shell._open_system_chrome("notifications")
                return
        "controls":
            _shell._open_system_chrome("controls")
            return
        "session":
            flyout.present("session",buttons.session.get_global_rect())
            return
        "clock":
            show_calendar()
            return
        _:
            if not _host.panel(key):_shell._open_system_chrome("controls")
            return
    _show_menu(key)

# FVPROV1 13234 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI2MjkxNDRlOWFiYjMzMzhjZTA1Y2YyYmMwNmYzMDVlNGJhMTAyM2I5N2E0NWVlODAzYWY1NmJiODI2YTE4NmYyIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3Bfc3RhdHVzLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiMDhjMGJmZTQzZjMwYWViMGViMzNhN2FlNDI5MDhiMzQxMjJjYzZjZTcxYjJkMDVhZTcxMjE2OTJhODlhMzU4ODgxMzE5ZDI2OGRhMDBmMjc5N2MyNmRkYTMxODJmMTA4Y2ZmNjc5MjI2MmQ0OTNhZjU2NjRmMjg4YTU5OWNlMGUifV19XQ== FVPROV1-END

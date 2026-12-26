# SPDX-License-Identifier: GPL-3.0-only
extends PopupPanel
## Per-window calendar and session sheet. No second desktop panel process.
const Text=preload("res://scripts/start_visual_tokens.gd")
const Icon=preload("res://scripts/desktop_icons.gd")
const DateGrid=preload("res://scripts/home_face.gd")
const Policy=preload("res://desktop/desktop_policy.gd")
var shell
var policy:Policy
var page:=""
var _scroll:=ScrollContainer.new()
var _content:=VBoxContainer.new()
var _clock:Label
var _en:=false
var _dp:=1.
var _anchor:=Rect2()
var _last_date:=""
var _stamp:=-1
var _month:=0
var _year:=0
var _muted:=Color("a1b2c0")
var _accent:=Color("acdcda")
var _motion:Tween
var _on_grace:=false
var _confirm_after:=0
var _confirm_button:Button

func attach(target,controller:Policy) -> void:
    name="DeskPopover"
    shell=target
    policy=controller
    transparent_bg=true
    transparent=true
    add_child(_scroll)
    _scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    _scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
    _scroll.add_child(_content)
    _content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    popup_hide.connect(_closed)
    set_process(false)

func _closed() -> void:
    set_process(false)
    page=""
    _confirm_button=null
    if _motion!=null and _motion.is_valid():_motion.kill()
    if is_instance_valid(shell):shell.keys.reset()

func _zh(zh:String,en:String) -> String:
    return en if _en else zh

func _label(parent:Node,title:String,points:int,ink:=Color("edf4f8"),bold:=false) -> Label:
    var l:=Label.new()
    l.text=title
    l.clip_text=true
    l.mouse_filter=Control.MOUSE_FILTER_IGNORE
    l.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    l.add_theme_font_override("font",Text.emphasis_font() if bold else Text.body_font())
    l.add_theme_font_size_override("font_size",roundi(_dp*points))
    l.add_theme_color_override("font_color",ink)
    l.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    parent.add_child(l)
    return l

func _row(gap:int=6) -> HBoxContainer:
    var line:=HBoxContainer.new()
    line.add_theme_constant_override("separation",roundi(gap*_dp))
    _content.add_child(line)
    return line

func _box(color:Color,radius:int,pad:int=0) -> StyleBoxFlat:
    var style:=StyleBoxFlat.new()
    style.set_corner_radius_all(roundi(radius*_dp))
    style.bg_color=color
    style.set_content_margin_all(roundi(pad*_dp))
    return style

func _button(parent:Node,title:String,icon:String,call:Callable,selected:=false,h:=40,center:=false) -> Button:
    var b:=Button.new()
    b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    b.custom_minimum_size=Vector2(0,roundf(h*_dp))
    b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    b.clip_text=true
    b.text=title
    b.accessibility_name=title
    b.alignment=HORIZONTAL_ALIGNMENT_CENTER if center else HORIZONTAL_ALIGNMENT_LEFT
    b.add_theme_constant_override("h_separation",roundi(_dp*12))
    b.add_theme_font_override("font",Text.body_font())
    b.add_theme_font_size_override("font_size",roundi((14 if center else 15)*_dp))
    if not icon.is_empty():
        b.icon=Icon.symbol(icon,roundi(18*_dp))
        b.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER if title.is_empty() else HORIZONTAL_ALIGNMENT_LEFT
    for state in ["normal","hover","pressed","focus","disabled"]:
        var shade:=Color("456361") if selected else Color(1,1,1,.048 if not center else .026)
        if state=="hover":shade=Color("385057") if not selected else Color("587572")
        if state=="pressed":shade=Color("284246")
        if state=="disabled":shade=Color.TRANSPARENT
        var box:=_box(shade,4)
        box.content_margin_left=0. if center else roundf(_dp*13)
        box.content_margin_right=box.content_margin_left
        if state=="focus":
            box.bg_color=Color.TRANSPARENT
            box.border_color=Color(_accent,.58)
            box.set_border_width_all(maxi(1,roundi(_dp)))
        b.add_theme_stylebox_override(state,box)
    for key in ["font_color","font_focus_color","font_hover_color","font_pressed_color"]:b.add_theme_color_override(key,Color.WHITE if selected else Color("e1eaf1"))
    for key in ["icon_normal_color","icon_hover_color","icon_pressed_color"]:b.add_theme_color_override(key,_accent)
    if call.is_valid():b.pressed.connect(call)
    else:b.disabled=true
    parent.add_child(b)
    return b

func _small(parent:Node,glyph:String,hint:String,call:Callable) -> Button:
    var b:=_button(parent,"",glyph,call,false,32,true)
    b.custom_minimum_size.x=roundf(34*_dp)
    b.size_flags_horizontal=Control.SIZE_SHRINK_END
    b.tooltip_text=hint
    b.accessibility_name=hint
    return b

func _rule() -> void:
    var line:=ColorRect.new()
    line.color=Color(.79,.9,.94,.13)
    line.custom_minimum_size.y=maxf(1.,roundf(_dp))
    line.mouse_filter=Control.MOUSE_FILTER_IGNORE
    _content.add_child(line)

func present(kind:String,anchor:Rect2) -> void:
    if shell==null or shell.quitting or shell._locked() or not shell.is_inside_tree():return
    if kind not in ["calendar","session","standby"]:return
    _en=shell.preferences.locale.begins_with("en")
    _dp=clampf(shell.desk.unit,.65,3.)
    var area:Vector2=shell.get_viewport().get_visible_rect().size
    _dp=minf(_dp,maxf(.65,(area.x-16.)/330.))
    _anchor=anchor
    if kind=="calendar":
        var date:=Time.get_date_dict_from_system()
        _month=date.month
        _year=date.year
    policy.reload()
    _switch(kind)

func _switch(kind:String) -> void:
    if not is_inside_tree():return
    if kind in ["suspend","poweroff"] and not policy.managed:return
    page=kind
    _confirm_button=null
    _clock=null
    _on_grace=policy.grace()
    for c in _content.get_children():
        _content.remove_child(c)
        c.queue_free()
    _scroll.scroll_vertical=0
    _content.add_theme_constant_override("separation",roundi(_dp*(7 if page=="calendar" else 8)))
    var skin:=_box(Color("111b22") if shell.preferences.reduce_transparency else Color("101a21f4"),8,16)
    skin.border_color=Color("45595f")
    skin.set_border_width_all(1)
    add_theme_stylebox_override("panel",skin)
    var top:=_row()
    if page in ["standby","suspend","poweroff"]:_small(top,"back",_zh("返回","Back"),_switch.bind("session"))
    if page=="calendar":
        _clock=_label(top,"",31,Color("edf7fa"),true)
        _stamp=-1
        _time()
        var today:=_button(top,_zh("今天","Today"),"",_today,false,32,true)
        today.custom_minimum_size.x=roundf(66*_dp)
        today.size_flags_horizontal=Control.SIZE_SHRINK_END
    else:
        var caption:=_zh("电源与会话","Power and session")
        if page=="standby":caption=_zh("待机设置","Standby settings")
        if page=="suspend":caption=_zh("现在待机？","Suspend now?")
        if page=="poweroff":caption=_zh("关闭电脑？","Shut down?")
        _label(top,caption,20,Color("edf7fa"),true)
    _small(top,"close",_zh("关闭","Close"),hide)
    _rule()
    match page:
        "calendar":_calendar()
        "session":_session()
        "standby":_standby()
        "suspend","poweroff":
            var off:=page=="poweroff"
            if off:_note(_zh("所有应用都会关闭，请先保存工作。","Save your work first. All applications will close."))
            else:_note(_zh("设备将进入睡眠，串流和正在运行的自动化会暂停。","Suspending pauses streaming and automation."))
            var cancel:=_button(_content,_zh("取消","Cancel"),"back",_switch.bind("session"))
            cancel.name="CancelPower"
            var confirm:=_button(_content,_zh("确认关机","Shut down") if off else _zh("立即待机","Suspend now"),"session" if off else "moon",_run.bind(page),true,42)
            confirm.name="ConfirmPowerOff" if off else "ConfirmSuspend"
            # A second click or a held Enter must never confirm while the page opens.
            _confirm_after=Time.get_ticks_msec()+450
            confirm.disabled=true
            _confirm_button=confirm
            cancel.grab_focus.call_deferred()
    _place()
    if not visible:popup()
    _scroll.scroll_vertical=0
    if _motion!=null and _motion.is_valid():_motion.kill()
    _scroll.modulate.a=1.
    if not shell.preferences.reduce_motion:
        _scroll.modulate.a=.36
        _motion=create_tween()
        _motion.tween_property(_scroll,"modulate:a",1.,.13/preload("res://scripts/phone_motion.gd").speed(shell.preferences)).set_trans(Tween.TRANS_SINE)
    set_process(true)

func _place() -> void:
    var area:Vector2=shell.get_viewport().get_visible_rect().size
    var edge:=roundf(8*_dp)
    var cap:=Vector2(382 if page=="calendar" else 358,444 if page=="calendar" else (408 if page=="standby" else (238 if page in ["suspend","poweroff"] else 368)))
    if page=="calendar" and DateGrid.first_weekday(_year,_month)+DateGrid.month_length(_year,_month)<=35:cap.y-=38
    if page=="session":
        if not policy.managed:cap.y=188
        elif not _on_grace:cap.y-=35
    var top:float=shell.status_bar.get_global_rect().end.y+edge
    var extent:Vector2=(cap*_dp).round().min((area-Vector2(2*edge,top+edge)).floor()).max(Vector2(1,1))
    var x:float=_anchor.get_center().x-extent.x*.5 if page=="calendar" else _anchor.end.x-extent.x
    var corner:=Vector2(clampf(x,edge,maxf(edge,area.x-edge-extent.x)),top).round()
    if not is_embedded():corner+=Vector2(shell.get_window().position)
    size=Vector2i(extent)
    position=Vector2i(corner)

func _calendar() -> void:
    var nav:=_row()
    var month_name:="%d 年 %d 月"%[_year,_month]
    if _en:month_name="%s %d"%[["January","February","March","April","May","June","July","August","September","October","November","December"][_month-1],_year]
    _label(nav,month_name,17,Color("deeaed"),true)
    _small(nav,"back",_zh("上个月","Previous month"),_shift.bind(-1)).disabled=_year==1900 and _month==1
    _small(nav,"next",_zh("下个月","Next month"),_shift.bind(1)).disabled=_year==2100 and _month==12
    var grid:=GridContainer.new()
    grid.columns=7
    grid.name="Month"
    grid.add_theme_constant_override("h_separation",roundi(_dp*3))
    grid.add_theme_constant_override("v_separation",roundi(_dp*3))
    _content.add_child(grid)
    for i in 7:
        var l:=_label(grid,["Mo","Tu","We","Th","Fr","Sa","Su"][i] if _en else "一二三四五六日"[i],12,_muted)
        l.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        l.custom_minimum_size.y=roundf(23*_dp)
    var today:=Time.get_date_dict_from_system()
    var first:=DateGrid.first_weekday(_year,_month)
    var count:=DateGrid.month_length(_year,_month)
    for i in (42 if first+count>35 else 35):
        var d:=i-first+1
        var valid:bool=d>0 and d<=count
        var is_today:bool=valid and d==today.day and _month==today.month and _year==today.year
        var stamp:="%d-%02d-%02d"%[_year,_month,d]
        var b:=_button(grid,str(d) if valid else "","",_select.bind(d) if valid else Callable(),is_today,35,true)
        if valid:b.accessibility_name=stamp
    _rule()
    _button(_content,_zh("打开日历","Open calendar"),"calendar",_open_day, false,38).name="OpenCalendar"

func _shift(by:int) -> void:
    var months:=clampi(12*_year+_month-1+by,1900*12,2100*12+11)
    _year=floori(months/12.)
    _month=months%12+1
    _switch("calendar")

func _today() -> void:
    var today:=Time.get_date_dict_from_system()
    _month=today.month
    _year=today.year
    _switch("calendar")

func _select(day:int) -> void:
    _open_day(day)

func _open_day(day:int=0) -> void:
    hide()
    shell.open_calendar_date.call_deferred(_year,_month,day)

func _time() -> void:
    var t:=Time.get_datetime_dict_from_system()
    var stamp:int=t.hour*3600+t.minute*60+t.second
    if stamp==_stamp:return
    _stamp=stamp
    _clock.text="%02d:%02d:%02d"%[t.hour,t.minute,t.second]
    _last_date="%d-%02d-%02d"%[t.year,t.month,t.day]

func _note(message:String) -> void:
    var l:=_label(_content,message,13,_muted)
    l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    l.clip_text=false
    l.custom_minimum_size.y=roundf(27*_dp)

func _session() -> void:
    if policy.managed:
        if _on_grace:_note(_zh("暂停自动锁屏至 ","Auto-lock paused until ")+policy.date_label())
        _button(_content,_zh("立即锁屏","Lock now"),"lock",_run.bind("lock")).name="LockNow"
        _button(_content,_zh("关闭显示器","Turn off displays"),"monitor",_run.bind("blank")).name="BlankNow"
        var power:=_row(8)
        _button(power,_zh("待机…","Suspend…"),"moon",_switch.bind("suspend")).name="SuspendNow"
        _button(power,_zh("关机…","Shut down…"),"session",_switch.bind("poweroff")).name="PowerOff"
    _button(_content,_zh("待机设置","Standby settings"),"controls",_switch.bind("standby")).name="Standby"
    var exit_title:=_zh("退出到登录界面","Sign out to login screen") if policy.managed else _zh("退出桌面预览","Exit desktop preview")
    var exit_button:=_button(_content,exit_title,"logout",_quit)
    exit_button.name="ExitToLogin"
    # The sign-out path must remain visible even on short logical screens.
    if policy.managed:_content.move_child(exit_button,6 if _on_grace else 5)

func _standby() -> void:
    if not policy.managed:_note(_zh("设置在 Plyra Mobile 登录会话中生效。","Applies in a Plyra Mobile login session."))
    elif _on_grace:_note(_zh("自动锁屏将在 %s 恢复。","Auto-lock resumes %s.")%policy.date_label())
    var labels:=[_zh("关闭显示器","Display off"),_zh("系统待机","Suspend"),_zh("自动锁屏","Auto-lock")]
    var current:=policy.current()
    for i in 3:
        var row:=_row()
        _label(row,labels[i],15,Color("e6edf0"),true)
        var minutes:int=current[i]
        var info:=_zh("从不","Never") if not minutes else _zh("%d 分钟","%d min")%minutes
        if i==2 and _on_grace:info=_zh("已暂停","Paused")
        _label(row,info,13,_accent).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        var choices:=_row(4)
        for n:int in Policy.OPTIONS[i]:
            var b:=_button(choices,str(n) if n else _zh("从不","Never"),"",_pick.bind(i,n),n==minutes,36,true)
            b.name="Set%d_%d"%[i,n]
            b.accessibility_name=labels[i]+" "+(_zh("%d 分钟","%d minutes")%n if n else _zh("从不","Never"))
            b.disabled=i==2 and _on_grace
        if i<2:_rule()
    _note(_zh("单位为分钟。更改后立即保存。","Times in minutes. Changes save immediately."))

func _pick(index:int,minutes:int) -> void:
    if index==2 and policy.grace():return
    if not policy.choose(index,minutes):
        hide()
        shell._message(_zh("待机设置已变化或无法保存，请重新打开。","Settings changed or could not be saved. Reopen to retry."))
        return
    _switch("standby")

func _quit() -> void:
    hide()
    shell.desktop_command.call_deferred("quit")

func _run(action:String) -> void:
    if not visible or not policy.managed or shell.quitting or shell._locked():return
    if action in ["suspend","poweroff"] and (page!=action or not is_instance_valid(_confirm_button) or _confirm_button.disabled):return
    if action in ["lock","blank"] and page!="session":return
    hide()
    if not policy.run(action):shell._message(_zh("会话操作不可用","Session action unavailable"))

func _process(_delta:float) -> void:
    if not visible:return
    if shell.quitting or shell._locked() or shell.screen_power.is_screen_off():hide();return
    # A slow frame can advance a newly created SceneTreeTimer by its entire
    # duration. Arm the control and dispatch together on the monotonic clock.
    if is_instance_valid(_confirm_button) and _confirm_button.disabled and Time.get_ticks_msec()>=_confirm_after:
        _confirm_button.disabled=false
    if _clock!=null:
        var before:=_last_date
        _time()
        if before!=_last_date:_today()
    elif policy.grace()!=_on_grace:_switch(page)

# FVPROV1 15998 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJjZWJlZjJiNDFhYTBmOTJlNWQ5NDIxZDhhMDFmZmRhMzY3YWRkNThlY2FhMWU1MzY3Njg5ZTcwMzI2NWZmOGQ1IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL2Rlc2t0b3AvZGVza3RvcF9wb3BvdmVyLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiOThkOTNjYjhlMjIwYThmODYyNTU4ZDI0MGQzZTlmZmM4MzkyYTAyMjc5NmFiYjhmMTM5YzkyY2Y3ZWI4MGEzZjM0MWFhNTEwODhkZTIwYWRlODY2ZmQzYWJjZTIzYzQ3NzQ1ZDIzOGM4OTM1NWRmZDAxMjAzMGRkNGY4NzI1MDcifV19XQ== FVPROV1-END

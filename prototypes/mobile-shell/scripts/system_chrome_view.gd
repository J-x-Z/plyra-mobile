# SPDX-License-Identifier: GPL-3.0-only
extends Control
## Native, bounded overlay. It projects Session/provider state; owns no tasks.
const ThemeTools=preload("res://scripts/mobile_theme.gd")
const GuiMetrics=preload("res://scripts/gui_metrics.gd")
const Acrylic=preload("res://scripts/ui_acrylic.gd")
const Wallpapers=preload("res://scripts/dynamic_wallpaper.gd")
const MenuCell=preload("res://scripts/menu_cell.gd")
const SystemLevel=preload("res://scripts/system_level.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
signal desktop_time_requested()
signal desktop_standby_requested()
var desktop_mode:=false
var time_target:Button
signal quick_preference(key: String,value: Variant)
signal quick_launch(key: String)
signal close_task(id: int)
signal show_workspace
signal dismiss_requested
signal panel_requested(panel: String)
signal page_requested(key:String)
signal settings_requested
signal task_requested(id: int)
signal notification_dismissed(id: int)
signal notifications_clear_requested
signal notification_action_requested(id: int,revision: int,action_id: String,owner_epoch: String)
signal control_requested(capability: String,value: Variant,owner_epoch: String,sequence: int)
var panel: PanelContainer
var tabs: HBoxContainer
var _tab_key: Array=[]
var _interaction_key: Array=[]
var shade: ColorRect
var content: VBoxContainer
var heading: Label
var clock: Label
var date: Label
var close_button: Button
var notification_button: Button
var control_button: Button
var settings_button: Button
var task_list: VBoxContainer
var notification_list: VBoxContainer
var control_list: VBoxContainer
var scroll: ScrollContainer
var drag_handle: Control
var current_panel:=""
var dp:=1.0
var safe:=Rect2()
var signature:=0
var _tasks_stamp:Array=[]
var _notices_stamp:Array=[]
var _controls_stamp:Array=[]
var _shortcut_stamp:Array=[]
var _shortcuts:VBoxContainer
var layout_rect:=Rect2()
var presented_progress:=1.0
var refit_queued:=false
var interactive_now:=true
var material_dark:=false
var material_reduced:=false
var _material_signature: Array=[]
var _material_style: StyleBox

func _constant(control: Control,key: String,value: int) -> void:
    GuiMetrics.constant(control,key,value,dp)

func _ready() -> void:
    name="SystemChrome"
    mouse_filter=Control.MOUSE_FILTER_STOP
    shade=ColorRect.new();shade.color=Color(0,0,0,.12);shade.mouse_filter=Control.MOUSE_FILTER_IGNORE;add_child(shade)
    panel=PanelContainer.new();panel.mouse_filter=Control.MOUSE_FILTER_PASS;panel.clip_contents=false;add_child(panel)
    panel.minimum_size_changed.connect(_queue_refit)
    var margin:=MarginContainer.new();_constant(margin,"margin_left",16);_constant(margin,"margin_right",16)
    _constant(margin,"margin_top",12);_constant(margin,"margin_bottom",12);panel.add_child(margin)
    content=VBoxContainer.new();_constant(content,"separation",12);margin.add_child(content)
    drag_handle=Control.new();drag_handle.mouse_filter=Control.MOUSE_FILTER_PASS;GuiMetrics.minimum(drag_handle,Vector2(0,12),dp);content.add_child(drag_handle)
    var line:=Panel.new();line.mouse_filter=Control.MOUSE_FILTER_IGNORE;GuiMetrics.stylebox(line,"panel",ThemeTools.flat(Color(.31,.43,.47,.35),3,0),dp)
    drag_handle.add_child(line);line.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP);line.position=Vector2(-24*dp,0);line.size=Vector2(48*dp,4*dp)
    var top:=HBoxContainer.new();_constant(top,"separation",8);content.add_child(top)
    heading=_label("",29);heading.add_theme_font_override("font",Tokens.heading_font());heading.size_flags_horizontal=Control.SIZE_EXPAND_FILL;top.add_child(heading)
    close_button=_button("收起",48,"收起系统面板，返回原来的程序或主页。");close_button.name="CloseSystemChrome";top.add_child(close_button);close_button.pressed.connect(func():dismiss_requested.emit())
    var timestamp:=HBoxContainer.new();_constant(timestamp,"separation",12);content.add_child(timestamp)
    clock=_label("",24);clock.autowrap_mode=TextServer.AUTOWRAP_OFF;timestamp.add_child(clock)
    date=_label("",14);date.size_flags_horizontal=Control.SIZE_EXPAND_FILL;date.self_modulate.a=.75;timestamp.add_child(date)
    time_target=Button.new()
    time_target.name="DesktopCalendar"
    time_target.focus_mode=Control.FOCUS_ALL
    time_target.tooltip_text="打开日历"
    time_target.accessibility_name=time_target.tooltip_text
    time_target.flat=true
    time_target.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    time_target.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    time_target.hide()
    timestamp.add_child(time_target)
    time_target.pressed.connect(func():desktop_time_requested.emit())
    var capsule:=PanelContainer.new()
    GuiMetrics.stylebox(capsule,"panel",ThemeTools.flat(Color(.3,.33,.4,.17),Tokens.BAR_RADIUS,4),dp)
    content.add_child(capsule)
    tabs=HBoxContainer.new();_constant(tabs,"separation",4);capsule.add_child(tabs)
    notification_button=_button("通知与任务");notification_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL;tabs.add_child(notification_button)
    control_button=_button("控制中心");control_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL;tabs.add_child(control_button)
    notification_button.name="SystemNotificationsTab";control_button.name="SystemControlsTab"
    notification_button.pressed.connect(func():panel_requested.emit("notifications"))
    control_button.pressed.connect(func():panel_requested.emit("controls"))
    scroll=ScrollContainer.new();scroll.name="SystemChromeScroll";scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;content.add_child(scroll)
    var body:=VBoxContainer.new();body.size_flags_horizontal=Control.SIZE_EXPAND_FILL;_constant(body,"separation",14);scroll.add_child(body)
    task_list=VBoxContainer.new();task_list.name="SystemTasks";_constant(task_list,"separation",8);body.add_child(task_list)
    notification_list=VBoxContainer.new();notification_list.name="SystemNotifications";_constant(notification_list,"separation",8);body.add_child(notification_list)
    control_list=VBoxContainer.new();control_list.name="SystemControls";_constant(control_list,"separation",10);body.add_child(control_list)
    settings_button=_button("设置");settings_button.name="SystemSettings";content.add_child(settings_button)
    settings_button.pressed.connect(func():settings_requested.emit())
    content.move_child(drag_handle,content.get_child_count()-1)
    visible=false

func _label(text: String,font_size: int=16) -> Label:
    var item:=Label.new();item.add_theme_font_override("font",Tokens.body_font())
    item.text=text;item.mouse_filter=Control.MOUSE_FILTER_IGNORE
    GuiMetrics.font_size(item,"font_size",font_size,dp);item.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    return item

func _button(text: String,height: float=48,description: String="") -> Button:
    var item:=Button.new();item.add_theme_font_override("font",Tokens.body_font())
    item.text=text;item.focus_mode=Control.FOCUS_ALL;GuiMetrics.minimum(item,Vector2(0,height),dp)
    item.accessibility_name=description if text in ["+","−"] and not description.is_empty() else text
    item.accessibility_description=description if not description.is_empty() else text
    item.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    return item

func focus_first() -> bool:
    if not is_node_ready() or not visible or not interactive_now: return false
    return _focus_button(content)

func _focus_button(node: Node) -> bool:
    for child in node.get_children():
        if child is Button and child.is_visible_in_tree() and not child.disabled and child.focus_mode!=Control.FOCUS_NONE:
            child.grab_focus();return child.has_focus()
        if _focus_button(child): return true
    return false

func _restore_focus(name: String,expected_signature: int) -> void:
    if not visible or signature!=expected_signature or name.is_empty(): return
    var current:=get_viewport().gui_get_focus_owner()
    if current!=null and current.is_visible_in_tree(): return
    if not _focus_named(content,name): focus_first()

func _focus_named(node: Node,target: String) -> bool:
    for child in node.get_children():
        if child is Button and str(child.name)==target and child.is_visible_in_tree() and not child.disabled:
            child.grab_focus();return child.has_focus()
        if _focus_named(child,target): return true
    return false

func _body_interaction(node: Node) -> void:
    for child in node.get_children():
        if child is Button:
            if not interactive_now:
                if not child.has_meta("chrome_disabled"): child.set_meta("chrome_disabled",child.disabled)
                child.disabled=true
            elif child.has_meta("chrome_disabled"):
                child.disabled=child.get_meta("chrome_disabled");child.remove_meta("chrome_disabled")
        _body_interaction(child)

static func status_summary(status: Dictionary) -> Dictionary:
    # Projection of already observed model state. Empty strings are unknown,
    # never zero battery or an invented disconnected/muted device.
    var result:={"state":str(status.get("status","unavailable")),"available":false,"text":"","battery_text":"","network_text":"","audio_text":"","muted":null}
    if status.get("status","")!="ready": return result
    var values: Dictionary=status.get("values",{});var caps: Dictionary=status.get("capabilities",{})
    var parts: Array[String]=[]
    if caps.has("battery") and values.has("battery"):
        result.battery_text="%d%%" % int(values.battery.percent)
        if values.battery.charging: result.battery_text+=" · 充电"
        parts.append(result.battery_text)
    if caps.has("network") and values.has("network"):
        var network: Dictionary=values.network
        result.network_text=str(network.label) if network.connected else ("未连接" if network.enabled else "无线已关闭")
        if result.network_text.is_empty(): result.network_text="已连接"
        parts.append(result.network_text)
    if caps.has("volume") and values.has("volume"):
        result.muted=values.volume.muted
        result.audio_text="已静音" if values.volume.muted else "音量 %d%%" % int(values.volume.percent)
        parts.append(result.audio_text)
    result.available=not parts.is_empty();result.text=" · ".join(PackedStringArray(parts))
    return result

static func control_feedback(control: Dictionary) -> String:
    if control.get("status","")=="pending": return "等待设备确认…"
    if control.get("status","")=="confirmed": return "操作已确认；数值仍以设备读回为准。"
    if control.get("status","")!="rejected": return ""
    var reasons:={"permission_denied":"系统权限拒绝此操作。","timeout":"设备未及时回应，请检查系统服务后重试。",
        "expired":"设备状态已过期，请等待重新读取。","disconnected":"系统服务已断开。","provider_replaced":"设备连接已更换，旧操作已取消。",
        "unsupported":"设备目前不支持此操作。","busy":"已有操作正在处理。","invalid":"操作参数未通过检查。",
        "backend_error":"系统服务未能提交操作。","event_overflow":"系统服务事件异常，连接已撤销。","canceled":"操作已取消。"}
    return str(reasons.get(control.get("reason",""),"设备未能完成操作。"))

static func _notice_metadata(item: Dictionary) -> String:
    var parts: Array[String]=[]
    var source: Variant=item.get("source",{})
    if source is Dictionary and source.get("name") is String and not source.name.is_empty(): parts.append(source.name)
    var stamp: Variant=item.get("timestamp_ms",0)
    if stamp is int and stamp>0 and stamp<=253402300799999:
        var zone:=Time.get_time_zone_from_system()
        var local:=Time.get_datetime_dict_from_unix_time(int(stamp/1000)+int(zone.bias)*60)
        parts.append("%02d:%02d" % [local.hour,local.minute])
    var language=preload("res://scripts/localization.gd")
    if item.get("urgency",1)==2: parts.append(language.text("重要"))
    if item.get("privacy","")=="private": parts.append(language.text("私密"))
    elif item.get("privacy","")=="secret": parts.append(language.text("保密"))
    if item.get("redacted",false): parts.append(language.text("锁屏内容已隐藏"))
    return " · ".join(PackedStringArray(parts))

func _clear(node: Node) -> void:
    for child in node.get_children():
        if child==_shortcuts:continue
        node.remove_child(child)
        child.queue_free()

func _card(parent: Node) -> VBoxContainer:
    var card:=PanelContainer.new()
    # The sheet already supplies 35% transmission. Cards share that acrylic
    # surface instead of painting another 65% fill over it.
    var card_style:=ThemeTools.flat(Color.TRANSPARENT,Tokens.ROW_RADIUS,12)
    card_style.border_color=Color(.5,.5,.5,.25);card_style.set_border_width_all(1)
    GuiMetrics.stylebox(card,"panel",card_style,dp);parent.add_child(card)
    var body:=VBoxContainer.new();_constant(body,"separation",6);card.add_child(body)
    return body

func set_layout(area: Rect2,scale_value: float) -> void:
    safe=area;dp=clampf(scale_value,.5,4)
    position=Vector2.ZERO;size=get_viewport_rect().size
    if not is_node_ready(): return
    GuiMetrics.apply_tracked(self,dp)
    if drag_handle.get_child_count()>0:
        var line: Control=drag_handle.get_child(0)
        line.position=Vector2(-24*dp,0);line.size=Vector2(48*dp,4*dp)
    shade.position=Vector2.ZERO;shade.size=size
    var width:=maxf(1,minf(safe.size.x-16*dp,640*dp))
    var bounds:=Rect2(Vector2(safe.get_center().x-width*.5,safe.position.y+4*dp),Vector2(width,maxf(1,safe.size.y-12*dp)))
    if desktop_mode:
        var pad:=roundf(10*dp)
        bounds.size.x=minf(width,roundf(452*dp))
        bounds.position.x=roundf(safe.end.x-pad-bounds.size.x)
        bounds.position.y=roundf(safe.position.y+50*dp)
        bounds.size.y=maxf(1.,minf(roundf(716*dp),safe.end.y-bounds.position.y-pad))
        drag_handle.hide()
        time_target.visible=safe.size.y>=360*dp
        time_target.icon=Icons.symbol("calendar",roundi(19*dp))
        time_target.custom_minimum_size=Vector2(40,34)*dp
        for l in [clock,date]:
            l.mouse_filter=Control.MOUSE_FILTER_STOP
            l.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
            if not l.gui_input.is_connected(_clock_input):l.gui_input.connect(_clock_input)
        GuiMetrics.font_size(heading,"font_size",22,dp)
        GuiMetrics.font_size(clock,"font_size",21,dp)
    layout_rect=bounds
    # Keep short landscape scrollable instead of shrinking all targets.
    clock.visible=safe.size.y>=500*dp;date.visible=safe.size.y>=360*dp
    close_button.text="";close_button.icon=Icons.symbol("close",roundi(20*dp))
    close_button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    close_button.custom_minimum_size=Vector2(46*dp,46*dp)
    settings_button.icon=Icons.symbol("controls",roundi(19*dp))
    _constant(settings_button,"h_separation",8)
    _style_tabs()
    settings_button.custom_minimum_size.y=48*dp
    notification_button.custom_minimum_size.y=44*dp;control_button.custom_minimum_size.y=44*dp
    _refit()

func _clock_input(event:InputEvent) -> void:
    if not interactive_now or not desktop_mode:return
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        accept_event()
        if not event.pressed:desktop_time_requested.emit()

func _queue_refit() -> void:
    if refit_queued: return
    refit_queued=true;_refit.call_deferred()

func _refit() -> void:
    refit_queued=false
    if not is_node_ready() or not layout_rect.has_area(): return
    # Autowrapped labels briefly measure at their initial narrow width. Native
    # containers lower that minimum after sorting but do not shrink their own
    # previously clamped size. Reapply the actual display bounds on that change.
    panel.size=layout_rect.size
    panel.position=layout_rect.position-Vector2(0,(1-presented_progress)*minf(160*dp,safe.size.y*.25))

func drag_rect() -> Rect2:
    if desktop_mode:return Rect2()
    return Rect2(Vector2(layout_rect.position.x+16*dp,layout_rect.end.y-32*dp),Vector2(maxf(1,layout_rect.size.x-32*dp),24*dp)) if is_node_ready() and visible else Rect2()

func protected_rects() -> Array:
    var result: Array=[]
    if not is_node_ready() or not visible: return result
    for item in [close_button,settings_button,notification_button,control_button]: result.append(item.get_global_rect())
    if desktop_mode:
        for item in [clock,date,time_target]:
            if item.visible:result.append(item.get_global_rect())
    return result

func present(which: String,progress: float=1.0,interactive: bool=true) -> void:
    if not is_node_ready(): return
    if current_panel!=which: scroll.scroll_vertical=0
    current_panel=which
    interactive_now=interactive
    visible=which in ["notifications","controls"] and progress>0
    if not visible: return
    var amount:=clampf(progress,0,1)
    presented_progress=amount
    modulate.a=amount
    _refit()
    heading.text="通知与任务" if which=="notifications" else "控制中心"
    task_list.visible=which=="notifications";notification_list.visible=which=="notifications";control_list.visible=which=="controls"
    for button in [close_button,settings_button,notification_button,control_button,time_target]: button.disabled=not interactive
    if _interaction_key!=[interactive,signature]:
        for group in [task_list,notification_list,control_list]: _body_interaction(group)
        _interaction_key=[interactive,signature]
    _style_tabs()

func _section(title: String) -> Label:
    var label:=_label(title,18)
    label.add_theme_font_override("font",Tokens.emphasis_font())
    return label

func _style_tabs() -> void:
    if not is_instance_valid(tabs) or _tab_key==[current_panel,material_dark,material_reduced,dp]: return
    _tab_key=[current_panel,material_dark,material_reduced,dp]
    for item: Button in [notification_button,control_button]:
        var selected: bool=(item==notification_button)==(current_panel=="notifications")
        var ink:=Color.WHITE if material_dark else Color("151621")
        var fill:=Color("464854") if material_dark else Color.WHITE
        if not material_reduced: fill.a=.86
        item.begin_bulk_theme_override()
        for state: String in ["normal","pressed","hover","disabled"]:
            var background: Color=fill if selected else Color.TRANSPARENT
            if state=="hover" and not selected: background=Color(1,1,1,.12)
            if state=="pressed": background=Color(ink,.14)
            var style:=ThemeTools.flat(background,Tokens.CONTROL_RADIUS,4)
            if selected:
                style.shadow_size=4;style.shadow_color=Color(0,0,.08,.12)
                style.shadow_offset=Vector2(0,1)
            GuiMetrics.stylebox(item,state,style,dp)
        item.add_theme_font_override("font",Tokens.emphasis_font() if selected else Tokens.body_font())
        GuiMetrics.font_size(item,"font_size",15,dp)
        item.end_bulk_theme_override()
        item.accessibility_description="当前页面" if selected else ""
    for state in ["normal","hover","pressed","disabled"]:
        var alpha: float=.18 if material_dark else .64
        if state=="pressed": alpha*=.55
        GuiMetrics.stylebox(close_button,state,ThemeTools.flat(Color(1,1,1,alpha),Tokens.ROW_RADIUS,0),dp)

func _grid_columns() -> int:
    var minimum:=426 if TranslationServer.get_locale().begins_with("en") else 334
    return 1 if (layout_rect.size.x if desktop_mode else safe.size.x)<minimum*dp else 2

func _shortcut_grid(options: Array,preferences: Dictionary,launches: bool) -> void:
    var grid:=GridContainer.new()
    grid.columns=_grid_columns()
    _constant(grid,"h_separation",10);_constant(grid,"v_separation",10)
    _shortcuts.add_child(grid)
    var wallpaper_cycle:=Wallpapers.choices()
    var choice:=Wallpapers.displayed(preferences.get("wallpaper","silk"))
    for entry in options:
        var cell:=MenuCell.new()
        var key: String=entry[0]
        var on: bool=not launches and key!="wallpaper" and bool(preferences.get(key,false))
        var copy: String="" if launches else ("已开启" if on else "已关闭")
        if key=="wallpaper": copy=Wallpapers.WALLS.get(choice,"照片")
        if key=="standby":copy=""
        cell.name=("QuickApp_" if launches else "QuickToggle_")+key
        grid.add_child(cell)
        cell.setup(entry[1],entry[2],Color(entry[3]),dp,launches,false,copy)
        cell.set_palette(material_dark,on,dp,material_reduced)
        if launches:
            cell.pressed.connect(func(): quick_launch.emit("builtin:"+key))
        elif key=="standby":
            cell.pressed.connect(func():desktop_standby_requested.emit())
        elif key=="wallpaper":
            var next: String=wallpaper_cycle[(wallpaper_cycle.find(choice)+1)%wallpaper_cycle.size()]
            cell.pressed.connect(func(): quick_preference.emit(key,next))
            cell.accessibility_description="切换壁纸"
        else:
            cell.pressed.connect(func(): quick_preference.emit(key,not on))

func _control_state(status:Dictionary,capability:String) -> void:
    var entry:Dictionary=status.get("controls",{}).get(capability,{})
    var line:=control_feedback(entry)
    if not line.is_empty() and entry.get("status")!="confirmed":
        control_list.add_child(_label(line,14))

func _build_device_controls(status:Dictionary) -> void:
    var links:=GridContainer.new()
    links.columns=2
    _constant(links,"h_separation",8)
    _constant(links,"v_separation",6)
    control_list.add_child(links)
    for entry in [["network","Wi-Fi","wifi"],["bluetooth","蓝牙","bluetooth"],["sound","声音与输出","volume"],["appearance","显示与动效","sun"]]:
        var page:String=entry[0]
        var link:=_button(entry[1],46)
        link.name="DevicePage_"+page
        link.icon=Icons.symbol(entry[2],roundi(20*dp))
        link.pressed.connect(func():page_requested.emit(page))
        links.add_child(link)
    if status.get("status")!="ready":return
    var values:Dictionary=status.get("values",{})
    var caps:Dictionary=status.get("capabilities",{})
    var waiting:Dictionary=status.get("pending",{})
    var epoch:=str(status.get("owner_epoch",""))
    var sequence:=int(status.get("sequence",0))
    var grid:=GridContainer.new()
    grid.columns=_grid_columns()
    _constant(grid,"h_separation",10);_constant(grid,"v_separation",8)
    control_list.add_child(grid)
    for key in ["network","bluetooth","battery"]:
        if not values.has(key) or not caps.has(key):continue
        var value:Dictionary=values[key]
        var cell:=MenuCell.new()
        grid.add_child(cell)
        if key=="bluetooth":
            cell.name="SystemBluetoothToggle"
            var label_text:=str(value.label) if value.connected else ("已开启" if value.enabled else "已关闭")
            cell.setup("蓝牙","bluetooth",Color("456c95"),dp,false,false,label_text if value.available else "蓝牙服务未启动")
            if value.connected:cell.detail.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
            cell.set_palette(material_dark,value.enabled,dp,material_reduced)
            cell.disabled=not value.available or waiting.has(key) or not caps[key].get("write",false)
            cell.pressed.connect(func():control_requested.emit("bluetooth",not value.enabled,epoch,sequence))
        elif key=="network":
            var text:=str(value.label) if value.connected else ("未连接" if value.enabled else "已关闭")
            if text.is_empty():text="已连接"
            cell.name="SystemWirelessToggle"
            cell.setup("无线网络","wifi",Color("1988f5"),dp,false,false,text)
            if value.connected and not str(value.label).is_empty(): cell.detail.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
            cell.set_palette(material_dark,value.enabled,dp,material_reduced)
            cell.disabled=waiting.has(key) or not caps[key].get("write",false)
            if not cell.disabled:
                cell.accessibility_description="关闭无线网络" if value.enabled else "打开无线网络"
                cell.pressed.connect(func():control_requested.emit("network",not value.enabled,epoch,sequence))
        else:
            cell.name="SystemBattery"
            cell.setup("%d%%"%int(value.percent),"battery",Color("18ac61"),dp,false,false,"正在充电" if value.charging else "电池")
            cell.set_palette(material_dark,false,dp,material_reduced)
            cell.pressed.connect(func():page_requested.emit("power"))
    if grid.get_child_count()==0:grid.free()
    _control_state(status,"network")
    _control_state(status,"bluetooth")
    for key in ["brightness","volume"]:
        if not values.has(key) or not caps.has(key):continue
        var value:Dictionary=values[key]
        var pending:=waiting.has(key)
        var writable:bool=caps[key].get("write",false)
        var title:="亮度" if key=="brightness" else "音量"
        var row:=HBoxContainer.new()
        _constant(row,"separation",6)
        control_list.add_child(row)
        if key=="volume" and caps[key].get("write_mute",false):
            var mute:=_button("",48)
            mute.name="SystemVolumeMute";mute.disabled=pending
            mute.icon=Icons.symbol("volume" if value.muted else "mute",roundi(21*dp))
            if value.muted:
                mute.add_theme_color_override("icon_normal_color",Color("f45353"))
            mute.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
            mute.accessibility_name="取消静音" if value.muted else "静音"
            mute.tooltip_text=mute.accessibility_name
            GuiMetrics.minimum(mute,Vector2(46,48),dp)
            row.add_child(mute)
            mute.pressed.connect(func():control_requested.emit("volume",{"muted":not value.muted},epoch,sequence))
        for step in [-10,0,10]:
            if step==0:
                var level:=SystemLevel.new()
                level.setup(key,value.percent,dp,material_dark,material_reduced,value.get("muted",false))
                level.disabled=pending or not writable
                level.chosen.connect(func(amount):control_requested.emit(key,amount,epoch,sequence))
                row.add_child(level)
            elif writable:
                var button:=_button("−" if step<0 else "+",48,("降低" if step<0 else "提高")+title+" 10%")
                button.name="System_%s_%s"%[key,"decrease" if step<0 else "increase"]
                button.disabled=pending
                GuiMetrics.minimum(button,Vector2(46,48),dp)
                row.add_child(button)
                button.pressed.connect(func():control_requested.emit(key,clampf(float(value.percent)+step,1 if key=="brightness" else 0,100),epoch,sequence))
        _control_state(status,key)

func _build_output_choices(status:Dictionary) -> void:
    if status.get("status")!="ready":return
    var epoch:=str(status.get("owner_epoch",""))
    var sequence:=int(status.get("sequence",0))
    var caps:Dictionary=status.get("capabilities",{})
    for key in ["network_selection","audio_output"]:
        var value:Dictionary=status.get("values",{}).get(key,{})
        if not caps.has(key) or not value.has("items") or value.items.is_empty():continue
        control_list.add_child(_section("已保存的网络" if key=="network_selection" else "音频输出"))
        for choice in value.items:
            var selected:bool=value.selected==choice.id
            var target_id:String=choice.id
            var button:=_button(str(choice.label),48)
            button.name="SystemSelect_%s_%s"%[key,target_id.sha256_text().substr(0,16)]
            button.icon=Icons.symbol("check" if selected else ("wifi" if key=="network_selection" else "volume"),roundi(20*dp))
            button.alignment=HORIZONTAL_ALIGNMENT_LEFT
            button.disabled=selected or not caps[key].get("write",false) or status.get("pending",{}).has(key)
            if selected:button.accessibility_description="当前选择"
            button.pressed.connect(func():control_requested.emit(key,target_id,epoch,sequence))
            control_list.add_child(button)
        _control_state(status,key)

func _build_shortcuts(preferences: Dictionary) -> void:
    _shortcuts.add_child(_section("外观"))
    var secondary:=["standby","Standby settings" if TranslationServer.get_locale().begins_with("en") else "待机设置","monitor","50837f"] if desktop_mode else ["wallpaper","切换壁纸","photo","0c90bf"]
    _shortcut_grid([
        ["dark","深色模式","moon","6053d8"],secondary,
        ["reduce_motion","减少动效","motion","ed734a"],["reduce_transparency","减少透明","contrast","44838a"],
    ],preferences,false)
    _shortcuts.add_child(_section("快捷打开"))
    _shortcut_grid([
        ["clock","时钟","clock","ffffff"],["calculator","计算器","calculator","ffffff"],
        ["notes","笔记","notes","ffffff"],["photos","照片","photos","ffffff"],
    ],preferences,true)

func _build_tasks(tasks: Array) -> void:
    var head:=HBoxContainer.new()
    task_list.add_child(head)
    var title:=_section("当前任务")
    title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    head.add_child(title)
    if tasks.is_empty():
        task_list.add_child(_label("没有运行中的应用",15))
        return
    var arrange:=_button("自由平铺",44)
    arrange.name="ShowWorkspace";arrange.icon=Icons.symbol("workspace",roundi(18*dp))
    head.add_child(arrange);arrange.pressed.connect(func(): show_workspace.emit())
    for task in tasks.slice(0,32):
        var id:=int(task.id)
        var cell:=MenuCell.new()
        cell.name="Task%d"%id
        cell.setup(str(task.title),str(task.get("app","external")),Color.WHITE,dp,true,false,"当前窗口" if task.get("focused",false) else "")
        cell.set_palette(material_dark,false,dp,material_reduced)
        if task.get("app","")=="external":
            cell.heading.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
            if task.get("icon") is Texture2D:
                cell.mark.texture=task.icon
            elif task.has("key"):
                cell.mark.texture=Icons.badge(task.key)
                var initial:=_label(str(task.title).strip_edges().left(1).to_upper(),20)
                initial.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
                initial.mouse_filter=MOUSE_FILTER_IGNORE
                initial.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
                initial.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
                initial.add_theme_color_override("font_color",Color.WHITE)
                cell.badge.add_child(initial)
        cell.pressed.connect(func(): task_requested.emit(id))
        task_list.add_child(cell)
        var action:=_button("",44,"关闭窗口")
        action.name="CloseTask%d"%id
        action.accessibility_name="关闭 "+str(task.title)
        action.icon=Icons.symbol("close",roundi(18*dp))
        action.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        action.add_theme_color_override("icon_normal_color",Color(1,1,1,.87) if material_dark else Color("222936"))
        action.pressed.connect(func(): close_task.emit(id))
        cell.set_trailing_action(action,dp)

func _build_controls(status:Dictionary,preferences:Dictionary) -> void:
    _build_device_controls(status)
    prepare_shortcuts(preferences)
    _build_output_choices(status)

func prepare_shortcuts(preferences:Dictionary) -> void:
    material_dark=bool(preferences.get("dark",false))
    material_reduced=bool(preferences.get("reduce_transparency",false))
    # Quick launches and appearance toggles do not own a device sequence.
    # Keep them (and a pointer press) alive when the provider polls again.
    if _shortcuts==null:
        _shortcuts=VBoxContainer.new()
        _shortcuts.name="QuickActions"
        control_list.add_child(_shortcuts)
    else:control_list.move_child(_shortcuts,-1)
    var stamp:=[dp,material_dark,material_reduced,TranslationServer.get_locale(),_grid_columns(),
        preferences.get("reduce_motion",false),preferences.get("wallpaper","silk")]
    if stamp!=_shortcut_stamp:
        _shortcut_stamp=stamp
        _clear(_shortcuts)
        _constant(_shortcuts,"separation",10)
        _build_shortcuts(preferences)

func _time_labels(time:Dictionary) -> void:
    clock.text="%02d:%02d" % [time.hour,time.minute]
    date.text=preload("res://scripts/localization.gd").date_text(time)
func refresh(tasks: Array,notifications: Array,status: Dictionary,preferences: Dictionary,time: Dictionary) -> void:
    if not is_node_ready(): return
    _time_labels(time)
    var reduced: bool=preferences.get("reduce_transparency",false)
    material_dark=bool(preferences.get("dark",false));material_reduced=reduced
    # Keep independent views alive across unrelated changes. A notification
    # may arrive during a brightness drag, or a battery update during a tap
    # on a task. Replacing an output sequence still retires its old controls.
    var style:=[dp,material_dark,material_reduced,TranslationServer.get_locale()]
    var task_key:=[style,tasks]
    var notice_key:=[style,notifications]
    var control_key:=[style,_grid_columns(),preferences.get("reduce_motion",false),preferences.get("wallpaper","silk"),
        preferences.get("glass_transparency",65),preferences.get("glass_blur",10),preferences.get("quality","high"),
        status.get("status","unavailable"),status.get("protocol_version",1),status.get("owner_epoch",""),
        status.get("sequence",0),status.get("capabilities",{}),status.get("values",{}),
        status.get("pending",{}),status.get("controls",{})]
    var tasks_dirty:=task_key!=_tasks_stamp
    var notices_dirty:=notice_key!=_notices_stamp
    var controls_dirty:=control_key!=_controls_stamp
    var same:=not tasks_dirty and not notices_dirty and not controls_dirty
    var surface_signature: Array=[dp,material_dark,reduced]
    var surface_style:=panel.get_theme_stylebox("panel")
    var material_changed: bool=surface_signature!=_material_signature or surface_style!=_material_style
    if surface_style is StyleBoxFlat:
        var fill:=Acrylic.base_color(material_dark,true) if reduced else Color.TRANSPARENT
        material_changed=material_changed or surface_style.bg_color!=fill
    if same and not material_changed: return
    if material_changed:
        # Data/status polling must not replace a material style every half
        # second. Rebuild authored metrics only when scale/palette changes;
        # externally replaced styles keep their padding and border.
        if surface_signature!=_material_signature:
            var glass:=ThemeTools.flat(Color.TRANSPARENT,Tokens.PANEL_RADIUS,0)
            if is_instance_valid(tabs):
                glass.border_color=Color(1,1,1,.65);glass.set_border_width_all(1)
                glass.shadow_color=Color(.14,.27,.32,.15);glass.shadow_size=10
            else:glass.set_corner_radius_all(0)
            panel.add_theme_stylebox_override("panel",glass)
        Acrylic.configure(panel,material_dark,reduced,Tokens.PANEL_RADIUS if is_instance_valid(tabs) else 0,dp)
        _material_style=panel.get_theme_stylebox("panel")
        _material_signature=surface_signature
    if same: return
    var focus_name:=""
    var focused:=get_viewport().gui_get_focus_owner()
    if focused is Button and is_ancestor_of(focused): focus_name=str(focused.name)
    signature+=1
    _style_tabs()
    if tasks_dirty:
        _tasks_stamp=task_key.duplicate(true)
        _clear(task_list)
        _build_tasks(tasks)
        _body_interaction(task_list)
    if controls_dirty:
        _controls_stamp=control_key.duplicate(true)
        _clear(control_list)
        _build_controls(status,preferences)
        _body_interaction(control_list)
    if notices_dirty:
        _notices_stamp=notice_key.duplicate(true)
        _clear(notification_list)
        _build_notifications(notifications)
        _body_interaction(notification_list)
    if _interaction_key.is_empty() or _interaction_key[0]!=interactive_now:
        for group in [task_list,notification_list,control_list]: _body_interaction(group)
    _interaction_key=[interactive_now,signature]
    if not focus_name.is_empty(): _restore_focus.call_deferred(focus_name,signature)

func _build_notifications(notifications:Array) -> void:
    var notification_heading:=HBoxContainer.new();notification_list.add_child(notification_heading)
    var notification_title:=_label("通知",17);notification_title.size_flags_horizontal=Control.SIZE_EXPAND_FILL;notification_heading.add_child(notification_title)
    if not notifications.is_empty():
        var clear_all:=_button("清除全部",44,"清除本机通知列表，不关闭正在运行的程序。")
        GuiMetrics.minimum(clear_all,Vector2(98,44),dp)
        clear_all.name="ClearAllNotifications";notification_heading.add_child(clear_all);clear_all.pressed.connect(func():notifications_clear_requested.emit())
    if notifications.is_empty():
        var empty:=_card(notification_list);empty.add_child(_label("暂无通知",18));empty.add_child(_label("本机收到的消息会显示在这里。",14))
    for item in notifications.slice(0,32):
        var card:=_card(notification_list)
        var metadata:=_notice_metadata(item)
        if not metadata.is_empty(): card.add_child(_label(metadata,13))
        var remote:bool=item.get("source",{}).get("id","")=="linux-notifications" and not item.get("redacted",false)
        for field in ["title","body"]:
            var text:=str(item.get(field,""))
            if text.is_empty():continue
            var label:=_label(text,17 if field=="title" else 14)
            if remote:label.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
            card.add_child(label)
        _notice_actions(card,item,remote)
        var clear:=_button("清除",44,"清除这条通知。");clear.name="DismissNotice%d" % int(item.id);card.add_child(clear)
        clear.pressed.connect(func():notification_dismissed.emit(int(item.id)))

func _notice_actions(card:Control,item:Dictionary,remote:bool) -> void:
    var owner_epoch: String=str(item.get("owner_epoch",""));var revision: int=int(item.get("revision",0))
    if owner_epoch.length()==32 and revision>0 and not item.get("redacted",false):
        for action: Dictionary in item.get("actions",[]).slice(0,3):
            var action_id: String=str(action.id);var id: int=int(item.id)
            var action_button:=_button(str(action.label),44,"对这条通知执行："+str(action.label))
            if remote:action_button.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
            action_button.clip_text=true
            action_button.name="NoticeAction%d_%d_%s_%s" % [id,revision,owner_epoch.substr(0,8),action_id.sha256_text().substr(0,16)];card.add_child(action_button)
            action_button.pressed.connect(func():notification_action_requested.emit(id,revision,action_id,owner_epoch))

# FVPROV1 39270 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkYzU0NmUzNTVhYmY3YjMzZTYxNmIxNWI3MDQ5YWRmNmM4MDg4NDg5NTZlN2E2MTE5MDNiNzIzNWQ4YmFlMGYzIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3N5c3RlbV9jaHJvbWVfdmlldy5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImIyMmM5MmVjZTE5ZTQ3MDIyYWE4MGMyNzFhOGZjZmExOWRjMzBhMGMzYmU2Njg3ZmE2MDQyZDdmYTc3ZWZkMmFlZWFhYTlhYTkzMjRhMzFlZDVhNjM3MjgyNzJlOTljOTJmMzg1Zjc0ZDBlOWNjYTg0MDY3N2Q2MTNlNThmNDA4In1dfV0= FVPROV1-END

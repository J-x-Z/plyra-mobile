# SPDX-License-Identifier: GPL-3.0-only
extends "res://scripts/system_chrome_view.gd"

## A single phone sheet. Device controls are leased to their original
## snapshot. Editing an arrangement never invokes a hardware command.
const Facet=preload("res://scripts/phone_facet.gd")
var _speed:=1.0
const Motion=preload("res://scripts/phone_motion.gd")
const Light=preload("res://scripts/phone_feedback.gd")
const Layout=preload("res://scripts/quick_panel_layout.gd")
const Local=preload("res://scripts/localization.gd")
const SHORT_LABELS:={"减少动效":"精简动效","桌面与磁贴":"磁贴","应用与连接":"应用","屏幕与电源":"电源",
    "显示与动效":"显示","本机资料":"资料","语言与键盘":"键盘"}
const INK:=Color("17171b")
signal search_requested
var exiting:=false
var _margin:=MarginContainer.new()
var _choices:VBoxContainer
var _output_open:=false
var _slide_tween:Tween
var _header:=VBoxContainer.new()
var _time_row:=HBoxContainer.new()
var _indicators:=preload("res://scripts/desktop_indicators.gd").new()
var _body:=VBoxContainer.new()
var _animation:Tween
var _quiet:=false
var _dense:=false
var _narrow:=false
var _gap:=12
var _height:=66
var _count:=0
var _app_switcher:Button
var _header_style:Array=[]
var _sections:Dictionary={}
var _section_keys:Dictionary={}
var _performance:=Button.new()
var _trend:=preload("res://scripts/performance_graph.gd").new()
var _layout:Dictionary=Layout.FACTORY.duplicate(true)
var devices:=preload("res://scripts/phone_device_sheet.gd").new()
var power_provider:Callable
var _snapshot:Dictionary={}
var _prefs:Dictionary={}
var _held:Button
var _held_key:=""
var _start:=Vector2.ZERO
var _cancel_tap:=false
var _hold:=Timer.new()
var _deferred_links:=false
var _editor:=preload("res://scripts/quick_panel_editor.gd").new()
var _edit:=Button.new()
var _fold:Button
var _collapsed:=false
var _grid:GridContainer
var _clip:Control
var _grid_pitch:=0.0
var _fold_tween:Tween
var _did_edit:=false
var _light_next:=""

func _ready() -> void:
    name="SystemChrome"
    mouse_filter=MOUSE_FILTER_STOP
    visible=false
    presented_progress=0
    shade=ColorRect.new()
    shade.mouse_filter=MOUSE_FILTER_IGNORE
    shade.color=Color(.03,.03,.037,.28)
    add_child(shade)
    panel=PanelContainer.new()
    panel.set_meta("phone_graphite",true)
    panel.mouse_filter=MOUSE_FILTER_PASS
    panel.add_theme_stylebox_override("panel",ThemeTools.flat(Color.TRANSPARENT,0,0))
    add_child(panel)
    panel.minimum_size_changed.connect(_queue_refit)
    add_child(devices)
    devices.settings_requested.connect(func(key:String):page_requested.emit(key))
    devices.system_requested.connect(func(key:String,value:Variant,epoch:String,seq:int):
        if _detail_live() and devices.hardware.permits(key):control_requested.emit(key,value,epoch,seq))
    devices.timeout_requested.connect(func(seconds:int):
        if _detail_live() and devices.current=="power" and _power_state().get("available",false):
            quick_preference.emit("screen_idle_seconds",seconds))
    devices.dismissed.connect(_restore_panel)
    _hold.one_shot=true
    _hold.wait_time=.36
    _hold.timeout.connect(_expand_held)
    add_child(_hold)
    panel.add_child(_margin)
    content=VBoxContainer.new()
    _constant(content,"separation",0)
    _margin.add_child(content)
    content.add_child(_editor)
    _editor.applied.connect(_save_edit)
    _editor.canceled.connect(cancel_edit)
    scroll=ScrollContainer.new()
    scroll.name="SystemChromeScroll"
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER
    scroll.size_flags_vertical=SIZE_EXPAND_FILL
    scroll.follow_focus=true
    content.add_child(scroll)
    _body.size_flags_horizontal=SIZE_EXPAND_FILL
    scroll.add_child(_body)
    _body.add_child(_header)
    _constant(_header,"separation",3)
    _indicators.size_flags_horizontal=SIZE_SHRINK_END
    _header.add_child(_indicators)
    _header.add_child(_time_row)
    var stamp:=VBoxContainer.new()
    stamp.size_flags_horizontal=SIZE_EXPAND_FILL
    stamp.size_flags_vertical=SIZE_SHRINK_CENTER
    _constant(stamp,"separation",-2)
    _time_row.add_child(stamp)
    clock=Label.new()
    clock.mouse_filter=MOUSE_FILTER_IGNORE
    clock.add_theme_font_override("font",Tokens.body_font())
    clock.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    stamp.add_child(clock)
    date=Label.new()
    date.size_flags_horizontal=SIZE_EXPAND_FILL
    date.clip_text=true
    date.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    date.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    date.mouse_filter=MOUSE_FILTER_IGNORE
    date.add_theme_font_override("font",Tokens.body_font())
    stamp.add_child(date)
    _edit.name="EditQuickPanel"
    _edit.accessibility_name="编辑快捷面板"
    _edit.pressed.connect(_begin_edit)
    settings_button=_button("",44)
    settings_button.name="SystemSettings"
    settings_button.accessibility_name="设置"
    settings_button.pressed.connect(func():settings_requested.emit())
    close_button=_button("",44)
    close_button.name="CloseSystemChrome"
    close_button.accessibility_name="收起"
    close_button.pressed.connect(func():dismiss_requested.emit())
    for button in [_edit,close_button,settings_button]:
        button.size_flags_vertical=SIZE_SHRINK_CENTER
        button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        _time_row.add_child(button)
    control_list=VBoxContainer.new()
    control_list.name="SystemControls"
    _body.add_child(control_list)
    task_list=VBoxContainer.new()
    task_list.name="SystemTasks"
    _body.add_child(task_list)
    task_list.hide()
    for key:String in _layout.groups:
        var group:=VBoxContainer.new()
        group.name="Panel_"+key
        _constant(group,"separation",8)
        _sections[key]=group
        control_list.add_child(group)
    notification_list=_sections.notices
    notification_list.name="SystemNotifications"

func bind_performance(source:Node) -> void:
    _performance.name="PerformanceCard"
    _performance.accessibility_name="状态概览"
    _performance.pressed.connect(func():quick_launch.emit("builtin:performance"))
    _sections.performance.add_child(_performance)
    _performance.add_child(_trend)
    _trend.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    _trend.bind(source)

func set_layout(area:Rect2,scale_value:float) -> void:
    var shape_change:=safe!=area or not is_equal_approx(scale_value,dp)
    safe=area
    dp=clampf(scale_value,.5,4)
    position=Vector2.ZERO
    size=get_viewport_rect().size
    if not is_node_ready():return
    if shape_change and _editor.visible:
        var draft:=_editor._draft.duplicate(true)
        _editor.finish()
        _editor.begin(draft,dp,material_dark,_quiet,_speed)
    _dense=safe.size.y<655*dp
    _narrow=safe.size.x<349*dp
    _gap=7 if _narrow or _dense else 10
    _height=48 if _dense else 53 if _narrow else 58
    var inset:float=maxf((13 if _narrow else 18)*dp,(safe.size.x-540*dp)*.5)
    var pad:=[safe.position.x+inset,size.x-safe.end.x+inset,safe.position.y+(7 if _dense else 12)*dp,size.y-safe.end.y+14*dp]
    var edges:=["margin_left","margin_right","margin_top","margin_bottom"]
    for i in 4:_margin.add_theme_constant_override(edges[i],roundi(pad[i]))
    layout_rect=Rect2(Vector2.ZERO,size)
    shade.position=Vector2.ZERO
    shade.size=size
    _constant(_body,"separation",9 if _dense else 18)
    _constant(_time_row,"separation",1 if _narrow else 5)
    _constant(control_list,"separation",_gap)
    GuiMetrics.font_size(clock,"font_size",30 if _narrow or _dense else 40,dp)
    GuiMetrics.font_size(date,"font_size",13 if _narrow else 14,dp)
    for button in [_edit,close_button,settings_button]:
        button.icon=Icons.symbol("gear" if button==settings_button else "edit" if button==_edit else "up",roundi(21*dp))
        GuiMetrics.minimum(button,Vector2.ONE*44,dp)
    GuiMetrics.apply_tracked(self,dp)
    _header_style.clear()
    if shape_change:
        _forget_press()
        devices.sync(_snapshot,_prefs,_power_state(),safe,dp)
    _refit()

func _clear(node:Node) -> void:
    if node!=control_list:
        super._clear(node)
        return
    # Section owners retire only the controls which changed. A device
    # handshake or a meter update must not cancel a shortcut press or fold.

func _renew(section:String,stamp:Array) -> bool:
    if _section_keys.get(section)==stamp:return false
    _section_keys[section]=stamp.duplicate(true)
    if section=="shortcuts" and _fold_tween!=null and _fold_tween.is_valid():_fold_tween.kill()
    if section=="links" and _slide_tween!=null and _slide_tween.is_valid():_slide_tween.kill()
    super._clear(_sections[section])
    return true

func _device_key(status:Dictionary,keys:Array) -> Array:
    var key:=[]
    for device in keys:
        if _has(status,device):
            # A command is bound to this exact snapshot, even if a newer
            # owner reports the same number. An offline fallback has no lease.
            key.append([device,status.get("owner_epoch",""),status.get("sequence",0),status.values[device],status.capabilities[device],status.get("pending",{}).get(device)])
        if status.get("controls",{}).has(device):key.append([device,status.controls[device]])
    return key

func focus_first() -> bool:
    if _detail_live():return _focus_button(devices)
    return super.focus_first()

func _restore_focus(target:String,expected_signature:int) -> void:
    if not devices.visible:
        super._restore_focus(target,expected_signature)
    elif _detail_live() and signature==expected_signature and not get_viewport().gui_get_focus_owner():
        _focus_named(devices,target)

func _power_state() -> Dictionary:
    return power_provider.call() if power_provider.is_valid() else {}

func _detail_live() -> bool:
    return visible and interactive_now and not exiting and devices.visible and not devices.current.is_empty() and not _editor.visible

func native_scroll_at(at:Vector2) -> bool:
    if devices.visible:return devices.native_scroll_at(at)
    if _editor.visible or not interactive_now or not scroll.get_global_rect().has_point(at):return false
    if _body.size.y<=scroll.size.y+dp:return false
    return _sections.links.get_global_rect().has_point(at)

func _chevron(label:Label,arrow:TextureRect) -> void:
    var font:=label.get_theme_font("font")
    var px:=label.get_theme_font_size("font_size")
    var width:=font.get_string_size(Local.text(label.text),HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    arrow.visible=label.size.x>=width+18*dp
    arrow.position=Vector2(width+5*dp,(label.size.y-arrow.size.y)*.5).round()

func _bind_device(button:Button,key:String,quick:=Callable()) -> void:
    # A short press on the small action stays independent of the card body.
    if not quick.is_valid():
        button.mouse_filter=MOUSE_FILTER_PASS
        button.accessibility_description+=" · "+Local.text("轻点、长按或横滑展开")
        var arrow:=TextureRect.new()
        arrow.mouse_filter=MOUSE_FILTER_IGNORE
        arrow.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        arrow.texture=Icons.symbol("down",roundi(13*dp))
        arrow.size=Vector2.ONE*13*dp
        arrow.self_modulate=Color(Facet.COOL if material_dark else Facet.DAY,.84)
        button.heading.add_child(arrow)
        button.heading.resized.connect(_chevron.bind(button.heading,arrow))
    button.gui_input.connect(_device_input.bind(button,key))
    button.pressed.connect(_activate_device.bind(button,key,quick))
    button.button_up.connect(_release_device.bind(button),CONNECT_DEFERRED)

func _release_device(button:Button) -> void:
    if is_instance_valid(button) and button==_held and not button.is_pressed():_forget_press()

func _forget_press() -> void:
    _hold.stop()
    if _deferred_links:
        _deferred_links=false
        _controls_stamp.clear()
    _held=null
    _held_key=""
    _cancel_tap=false

func _device_input(event:InputEvent,button:Button,key:String) -> void:
    var click:bool=event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT)
    if event.get_meta("plyra_gui_retirement",false) or (click and event.canceled):
        _hold.stop()
        _cancel_tap=true
        return
    if click and event.pressed:
        if not interactive_now or exiting or button.disabled or devices.visible:return
        _held=button
        _held_key=key
        _cancel_tap=false
        _start=event.position
        _hold.start()
    elif (event is InputEventMouseMotion or event is InputEventScreenDrag) and button==_held and not devices.visible:
        var travel:Vector2=(event.position-_start)/dp
        if absf(travel.y)>10 and absf(travel.y)>=absf(travel.x):
            _hold.stop()
            _cancel_tap=true
        elif not _cancel_tap and absf(travel.x)>=22 and absf(travel.x)>absf(travel.y)*1.35:
            _expand_held()
        elif travel.length()>10:_hold.stop()

func _expand_held() -> void:
    if not is_instance_valid(_held) or _cancel_tap:return
    _open_device(_held,_held_key)

func _activate_device(button:Button,key:String,quick:Callable) -> void:
    if devices.visible or not interactive_now or exiting or button==_held and _cancel_tap:return
    if quick.is_valid():quick.call()
    else:_open_device(button,key)

func _open_device(button:Button,key:String) -> void:
    if not visible or not interactive_now or exiting or _editor.visible or devices.visible:return
    if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled or not _sections.links.is_ancestor_of(button):return
    _hold.stop()
    _cancel_tap=true
    var origin:=button.get_global_rect().get_center()
    panel.mouse_behavior_recursive=MOUSE_BEHAVIOR_DISABLED
    panel.focus_behavior_recursive=FOCUS_BEHAVIOR_DISABLED
    devices.begin(key,origin,_snapshot,_prefs,_power_state(),safe,dp,_speed)

func _restore_panel() -> void:
    _forget_press()
    panel.mouse_behavior_recursive=MOUSE_BEHAVIOR_INHERITED
    panel.focus_behavior_recursive=FOCUS_BEHAVIOR_INHERITED

func _begin_edit() -> void:
    if not visible or not interactive_now or exiting or _editor.visible or devices.visible:return
    scroll.hide()
    _editor.begin(_layout,dp,material_dark,_quiet,_speed)

func cancel_edit() -> bool:
    if not _editor.visible:return false
    _editor.finish()
    scroll.show()
    _display(presented_progress)
    return true

func _save_edit(value:Dictionary) -> void:
    if not visible or not interactive_now or exiting or not _editor.visible or not Layout.valid(value):return
    _did_edit=true
    cancel_edit()
    quick_preference.emit("quick_panel",value)
    scroll.scroll_vertical=0

func _refit() -> void:
    refit_queued=false
    if not is_node_ready() or not layout_rect.has_area():return
    panel.size=layout_rect.size
    panel.position=Vector2.ZERO
    _display(presented_progress)

func drag_rect() -> Rect2:
    if not is_node_ready() or not visible:return Rect2()
    # Keep the panel registered so side swipes can cancel editing. The
    # matching exclusion in protected_rects blocks vertical dismissals.
    if devices.visible or _editor.visible or _body.size.y<=scroll.size.y+dp:return safe
    # Long inboxes scroll normally, including on a short landscape screen.
    return Rect2(safe.position.x,safe.end.y-30*dp,safe.size.x,30*dp)

func protected_rects() -> Array:
    var out:Array=[]
    if not visible:return out
    if devices.visible or _editor.visible:return [safe]
    for button in content.find_children("*","Button",true,false):
        if not button.is_visible_in_tree():continue
        var area:Rect2=button.get_global_rect().intersection(scroll.get_global_rect())
        if area.has_area():out.append(area)
        if out.size()>=58:break
    return out

func _time_labels(time:Dictionary) -> void:
    clock.text="%02d:%02d"%[time.hour,time.minute]
    var stamp:=Local.date_text(time)
    if stamp.contains("年"):
        stamp=stamp.get_slice("年",1).replace(" · ","  ")
        if _narrow:stamp=stamp.get_slice("星",0)
    date.text=stamp.strip_edges()

func _display(fraction:float) -> void:
    var p:=clampf(fraction,0.0,1.0)
    presented_progress=p
    modulate.a=p
    var amount:=1.0 if _quiet else p
    _margin.position.y=-roundf((1.0-amount)*dp*46.0)
    # The first row arrives beneath the clock. Successive rows follow the
    # finger with short offsets, derived entirely from the same position.
    var wave:Array=[_header]
    wave.append_array(control_list.get_children())
    if _editor.visible:return
    var index:=0
    for part:Control in wave:
        if not part.visible:continue
        var phase:=smoothstep(minf(.48,index*.085),minf(1.0,.62+index*.095),amount)
        part.pivot_offset=Vector2(part.size.x*.5,-(24+index*12)*dp)
        part.scale=Vector2.ONE*(.88+.12*phase)
        part.modulate.a=phase
        if part==_sections.shortcuts and is_instance_valid(_grid):
            # Scale the icon inside a fixed cell. The clipping container owns
            # folding and pointer eligibility independently of this cascade.
            for i in _grid.get_child_count():
                var cell:=_grid.get_child(i)
                if cell.get_child_count()==0:continue
                var glyph:Control=cell.get_child(0)
                var beat:=smoothstep(.08+.035*floorf(i/4.)+.038*(i%4),.67+.042*floorf(i/4.)+.05*(i%4),phase)
                glyph.pivot_offset=Vector2(glyph.size.x*.5,-11*dp)
                glyph.scale=Vector2.ONE*(.63+.37*beat)
                glyph.modulate.a=beat
        index+=1

func _settle_step(t:float,start:float) -> void:
    _display(lerpf(start,1.0,Motion.response(t)))

func _motion_stop() -> void:
    if _animation!=null and _animation.is_valid():_animation.kill()
    _animation=null

func finish_exit() -> void:
    if not exiting:return
    exiting=false
    _motion_stop()
    visible=false
    _display(0.0)
    mouse_behavior_recursive=MOUSE_BEHAVIOR_INHERITED
    focus_behavior_recursive=FOCUS_BEHAVIOR_INHERITED

func present(which:String,progress:float=1.0,interactive:bool=true) -> void:
    if not is_node_ready():return
    var entering:=current_panel.is_empty()
    var changed:=current_panel!=which
    var was_dragging:=not interactive_now
    current_panel=which
    interactive_now=interactive
    if not which in ["notifications","controls"]:
        if exiting or not visible:return
        _motion_stop()
        _forget_press()
        devices.dismiss(true)
        cancel_edit()
        exiting=true
        mouse_behavior_recursive=MOUSE_BEHAVIOR_DISABLED
        focus_behavior_recursive=FOCUS_BEHAVIOR_DISABLED
        if _quiet or presented_progress<.025 or not is_inside_tree():
            finish_exit()
        else:
            _animation=create_tween().set_speed_scale(_speed)
            _animation.tween_method(_display,presented_progress,0.0,.15).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
            _animation.finished.connect(finish_exit)
        return
    if exiting:finish_exit()
    visible=true
    if changed and entering:
        scroll.scroll_vertical=0
    if not visible or which.is_empty():
        _output_open=false
        if is_instance_valid(_choices):_choices.hide()
    for button in [_edit,settings_button,close_button]:button.disabled=not interactive
    if _interaction_key!=[interactive,signature]:
        for group in [task_list,notification_list,control_list]:_body_interaction(group)
        _interaction_key=[interactive,signature]
    if not interactive or _quiet:
        _motion_stop()
        _display(progress)
    elif entering or was_dragging:
        _motion_stop()
        var start:=clampf(presented_progress,0.0,1.0)
        if start>=.99:_display(1.0)
        else:
            _animation=create_tween().set_speed_scale(_speed)
            _animation.tween_method(_settle_step.bind(start),0.0,1.0,.33)
    elif _animation==null or not _animation.is_valid():_display(1.0)

func refresh(tasks:Array,notifications:Array,status:Dictionary,preferences:Dictionary,time:Dictionary) -> void:
    if not is_node_ready():return
    _quiet=preferences.get("reduce_motion",false)
    _speed=Motion.speed(preferences)
    _count=tasks.size()
    _trend.set_tasks(_count)
    var desired:=Layout.from_preferences(preferences)
    if _layout!=desired or _did_edit:
        _layout=desired
        _controls_stamp.clear()
        for i in _layout.groups.size():control_list.move_child(_sections[_layout.groups[i]],i)
    var has_device:bool=status.get("status","")=="ready" and status.get("values",{}).has("battery")
    _indicators.visible=has_device and not _dense
    if _indicators.visible:_indicators.custom_minimum_size=Vector2(_indicators.sync(status,dp,false),26*dp)
    _snapshot=status
    _prefs=preferences
    super.refresh(tasks,notifications,status,preferences,time)
    if devices.visible:devices.sync(status,preferences,_power_state(),safe,dp)
    if _did_edit:
        _did_edit=false
        if not _quiet and visible:
            _motion_stop()
            _animation=create_tween().set_speed_scale(_speed)
            _animation.tween_method(_settle_step.bind(.52),0.0,1.0,.32)
    if is_instance_valid(_app_switcher):_app_switcher.accessibility_description=Local.text("%d 个后台任务")%_count
    var appearance:=[material_dark,material_reduced,dp,_quiet,_dense]
    if _header_style!=appearance:
        _header_style=appearance
        var ink:=Color("f6f6f1") if material_dark else INK
        _indicators.set_ink(ink)
        if _performance.is_inside_tree():
            _paint(_performance,false,12)
            GuiMetrics.minimum(_performance,Vector2(0,115 if _dense else 135),dp)
            _trend.configure(dp,material_dark,material_reduced,_quiet)
        clock.add_theme_color_override("font_color",ink)
        shade.color=Color(.049,.056,.058,.14) if material_dark else Color(.92,.93,.91,.42)
        date.add_theme_color_override("font_color",Color(ink,.84))
        for button in [_edit,settings_button,close_button]:_paint(button,false,7,true)

func _grid_columns() -> int:
    return 1+int(_dense)+2*int(_narrow)

func _build_tasks(tasks:Array) -> void:
    # Task previews belong only to Overview. This tile also works when
    # there are no tasks and never implies that restored apps are running.
    if is_instance_valid(_app_switcher):_app_switcher.accessibility_description=Local.text("%d 个后台任务")%tasks.size()

func _paint(button:Button,selected:bool,cut:int=8,flat:=false) -> void:
    var ink:=Color("f0f2ef") if material_dark else INK
    var lit:=Facet.COOL if material_dark else Facet.DAY
    for state in ["normal","hover","pressed","disabled","focus"]:
        var alpha:=.127 if state=="pressed" else .054 if state=="hover" else .0
        var box:=ThemeTools.flat(Color(ink,alpha),3,0)
        if button.vertical_icon_alignment==VERTICAL_ALIGNMENT_TOP:
            box.content_margin_top=4 if _dense else 6 if _narrow else 8
            box.content_margin_bottom=1
        if state=="focus":
            box.border_color=lit
            box.set_border_width_all(2)
        GuiMetrics.stylebox(button,state,box,dp)
    for state in ["font_color","font_hover_color","font_pressed_color","font_disabled_color","font_focus_color","icon_normal_color","icon_pressed_color","icon_hover_color","icon_disabled_color","icon_focus_color"]:
        button.add_theme_color_override(state,lit if selected else ink)
    if not flat:Facet.paint(button,dp,material_dark,material_reduced,_quiet,selected,cut,.68)
    Light.attach(button,3*dp,_quiet)

func _row(parent:Control,spacing:int=-1) -> HBoxContainer:
    var row:=HBoxContainer.new()
    row.size_flags_horizontal=SIZE_EXPAND_FILL
    _constant(row,"separation",_gap if spacing<0 else spacing)
    parent.add_child(row)
    return row

func _wide(parent:Control,key:String,title_text:String,detail:String,mark:String,on:bool,foreign:=false) -> Button:
    var cell:=MenuCell.new()
    cell.name=key
    cell.setup(title_text,mark,Color.TRANSPARENT,dp,false,false,detail)
    GuiMetrics.minimum(cell,Vector2(0,_height+7),dp)
    var ink:=Color.WHITE if material_dark else INK
    cell.heading.add_theme_color_override("font_color",ink)
    cell.heading.add_theme_font_override("font",Tokens.emphasis_font())
    cell.detail.add_theme_color_override("font_color",Color(ink,.75))
    if foreign:cell.detail.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
    cell.mark.self_modulate=(Facet.COOL if material_dark else Facet.DAY) if on else ink
    var badge_size:=25 if _narrow else 33
    GuiMetrics.minimum(cell.badge,Vector2.ONE*badge_size,dp)
    GuiMetrics.stylebox(cell.badge,"panel",ThemeTools.flat(Color.TRANSPARENT,0,0),dp)
    GuiMetrics.minimum(cell.mark,Vector2.ONE*(22 if _narrow else 27),dp)
    GuiMetrics.font_size(cell.heading,"font_size",15 if _narrow else 16,dp)
    GuiMetrics.font_size(cell.detail,"font_size",12 if _narrow else 13,dp)
    var margins:Control=cell.get_child(0)
    _constant(margins,"margin_left",8 if _narrow else 12)
    _constant(margins,"margin_right",7 if _narrow else 12)
    _constant(margins.get_child(0),"separation",7 if _narrow else 11)
    _paint(cell,on,11)
    parent.add_child(cell)
    return cell

func _column(parent:Control) -> VBoxContainer:
    var column:=VBoxContainer.new()
    column.size_flags_horizontal=SIZE_EXPAND_FILL
    _constant(column,"separation",5)
    parent.add_child(column)
    return column

func _caption(parent:Control,caption:String) -> Label:
    var copy:=Label.new()
    copy.mouse_filter=MOUSE_FILTER_IGNORE
    copy.text=caption
    copy.clip_text=true
    copy.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    copy.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    copy.add_theme_color_override("font_color",Color("f7f6fd") if material_dark else INK)
    GuiMetrics.font_size(copy,"font_size",12 if _narrow else 13,dp)
    parent.add_child(copy)
    return copy

func _keycap(parent:Control,key:String,title_text:String,mark:String,on:bool,inline:bool=false) -> Button:
    var side:=_height if inline else (48 if _dense else 53 if _narrow else 61)
    var button:=_button("",side)
    button.name=key
    button.accessibility_name=Local.text(title_text)
    button.tooltip_text=title_text
    button.size_flags_horizontal=SIZE_SHRINK_CENTER if inline else SIZE_EXPAND_FILL
    button.size_flags_vertical=SIZE_SHRINK_CENTER
    button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    button.icon=Icons.symbol(mark,roundi((21 if _narrow or _dense else 25)*dp))
    GuiMetrics.minimum(button,Vector2(side if inline else 0,side),dp)
    if not inline:
        # The tooltip and accessible name keep the full action on small
        # screens. Only shorten labels that exceed a quarter-row.
        var pt:=11 if _narrow or _dense else 13
        var width:=minf(safe.size.x/dp,540.)*.25-19.
        var words:=Tokens.body_font().get_string_size(Local.text(title_text),HORIZONTAL_ALIGNMENT_LEFT,-1,pt)
        button.text=SHORT_LABELS.get(title_text,title_text) if words.x>width else title_text
        button.clip_text=true
        button.vertical_icon_alignment=VERTICAL_ALIGNMENT_TOP
        button.alignment=HORIZONTAL_ALIGNMENT_CENTER
        GuiMetrics.font_size(button,"font_size",pt,dp)
        _constant(button,"v_separation",4)
    _paint(button,on,8,not inline and not on)
    parent.add_child(button)
    return button

func _level(parent:Control,status:Dictionary,prefs:Dictionary,system:String,fallback:String,icon:String,substitute:String) -> void:
    var level:=SystemLevel.new()
    var local:=not _has(status,system)
    var key:=fallback if local else system
    var sensor:Dictionary={} if local else status.values[system]
    var title_text:String={"brightness":"亮度","volume":"音量","glass_transparency":"磁贴透明度","glass_blur":"磁贴模糊度"}[key]
    if key=="volume" and status.get("interface_audio",false):title_text="界面音量"
    var reading:int=int(prefs.get(key,0) if local else sensor.percent)
    var read_only:bool=(material_reduced or (key=="glass_blur" and prefs.get("quality","high")=="low")) if local else (not _write(status,system))
    level.setup(key,reading,dp,material_dark,material_reduced,sensor.get("muted",false))
    level.gauge(Local.text(title_text),substitute if local else ("mute" if sensor.get("muted",false) else icon),read_only,_quiet)
    level.custom_minimum_size.y=_height*dp
    level.modulate.a=.58 if read_only else 1.0
    if local:level.chosen.connect(func(amount):quick_preference.emit(key,amount))
    else:
        var epoch:String=status.owner_epoch
        var seq:int=status.sequence
        level.chosen.connect(func(amount):control_requested.emit(key,amount,epoch,seq))
    parent.add_child(level)

func _has(status:Dictionary,key:String) -> bool:
    return status.get("status")=="ready" and status.get("values",{}).has(key) and status.get("capabilities",{}).has(key)

func _write(status:Dictionary,key:String,operation:="write") -> bool:
    return _has(status,key) and status.capabilities[key].get(operation,false) and not status.get("pending",{}).has(key)

func _wireless_tile(row:Control,status:Dictionary,key:String,caption:String,icon:String) -> void:
    var wifi:=key=="network"
    var data:Dictionary=status.get("values",{}).get(key,{}) if _has(status,key) else {}
    var enabled:bool=data.get("enabled",false)
    var connected:bool=data.get("connected",false)
    var detail:=str(data.get("label","")) if connected else ("未连接" if enabled else "已关闭")
    if data.is_empty():detail="暂不可用"
    elif not data.get("available",true):detail="服务未启动"
    elif data.get("connected",false) and detail.is_empty():detail="已连接"
    elif wifi and not enabled and status.values.has("wifi_nearby"):detail="未连接"
    var link:=_wide(row,"DevicePage_"+key,caption,detail,icon,enabled,connected and not str(data.get("label","")).is_empty())
    _bind_device(link,key)
    if data.is_empty() or not status.capabilities[key].get("write",false):return
    var toggle:=_button("",44)
    toggle.name="SystemWirelessToggle" if wifi else "SystemBluetoothToggle"
    toggle.icon=Icons.symbol("session",roundi(18*dp))
    toggle.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    toggle.disabled=not _write(status,key)
    toggle.accessibility_name=Local.text("断开" if enabled else "重新连接") if wifi and status.values.has("wifi_nearby") and status.values.wifi_nearby.temporary else Local.text("关闭无线网络" if enabled else "打开无线网络") if wifi else Local.text("关闭蓝牙" if enabled else "打开蓝牙")
    var epoch:String=status.owner_epoch
    _bind_device(toggle,key,func():
        if _snapshot.get("owner_epoch","")==epoch and _write(_snapshot,key) and _snapshot.values[key]==data:
            control_requested.emit(key,not enabled,epoch,int(_snapshot.sequence)))
    link.set_trailing_action(toggle,dp)
    if safe.size.x/dp<367:link.badge.hide()
    _constant(link.get_child(0).get_child(0),"separation",4)
    _constant(link.get_child(0),"margin_right",4)
    _paint(toggle,enabled,6,true)

func _build_controls(status:Dictionary,prefs:Dictionary) -> void:
    var epoch:String=status.get("owner_epoch","")
    var seq:int=status.get("sequence",0)
    var style:=[material_dark,material_reduced,_quiet,_dense,_narrow,dp,TranslationServer.get_locale()]
    var changed:=[]
    # A readback can land between Down and the hold timeout. Keep the
    # physical button under the finger, but always open the newest snapshot.
    if is_instance_valid(_held) and not devices.visible:
        _deferred_links=true
    elif _renew("links",[style,_device_key(status,["network","bluetooth","battery","network_selection","audio_output","volume"])]):
        changed.append("network")
        var top:=_row(_sections.links)
        _wireless_tile(top,status,"network","Wi-Fi","wifi")
        _wireless_tile(top,status,"bluetooth","蓝牙","bluetooth")
        var bottom:=_row(_sections.links)
        var output:="点按音效"
        var device_name:=false
        if _has(status,"volume"):
            output="界面音量" if status.get("interface_audio",false) else "音频输出"
        if _has(status,"audio_output"):
            for item in status.values.audio_output.items:
                if item.id==status.values.audio_output.selected:
                    output=item.label
                    device_name=true
                    break
        var audio:=_wide(bottom,"DevicePage_sound","声音",output,"speaker",false,device_name)
        _bind_device(audio,"sound")
        var charge:=_has(status,"battery")
        var reading:=("%d%%"%roundi(status.values.battery.percent)) if charge else "自动熄屏"
        if charge and status.values.battery.charging:reading+=Local.text(" · 充电")
        var power:=_wide(bottom,"DevicePage_power","电池与电源",reading,"battery",false,charge)
        _bind_device(power,"power")
        _add_output_list(audio,status)
        _sections.links.show()
    if _renew("shortcuts",[style,_layout.buttons,prefs.get("quality","high")]):
        _build_grid(prefs)
    if _renew("display",[style,prefs.get("glass_transparency",65),_device_key(status,["brightness"])]):
        changed.append("brightness")
        var display:=_row(_sections.display,_gap)
        _level(display,status,prefs,"brightness","glass_transparency","sun","glass")
        var night:=_keycap(display,"QuickToggle_dark","深色模式","moon",material_dark,true)
        night.pressed.connect(func():_change("dark",not material_dark,"QuickToggle_dark"))
        night.accessibility_description=Local.text("已开启" if material_dark else "已关闭")
    if _renew("sound",[style,prefs.get("glass_blur",10),prefs.get("quality","high"),_device_key(status,["volume"])]):
        changed.append("volume")
        var sound:=_row(_sections.sound,_gap)
        _level(sound,status,prefs,"volume","glass_blur","volume","blur")
        if _has(status,"volume") and status.capabilities.volume.get("write_mute",false):
            var muted:bool=status.values.volume.muted
            var mute:=_keycap(sound,"SystemVolumeMute","静音","mute",muted,true)
            mute.disabled=not _write(status,"volume","write_mute")
            mute.accessibility_description=Local.text("取消静音" if muted else "静音")
            mute.pressed.connect(func():control_requested.emit("volume",{"muted":not muted},epoch,seq))
        else:
            var volume:=_has(status,"volume")
            var tool:=_keycap(sound,"QuickDisplay","声音与输出" if volume else "显示与动效","speaker" if volume else "controls",false,true)
            tool.pressed.connect(func():page_requested.emit("sound" if volume else "appearance"))
    var parent:=control_list
    for key in changed:
        control_list=_sections[{"network":"links","brightness":"display","volume":"sound"}[key]]
        _control_state(status,key)
        if key=="network":_control_state(status,"bluetooth")
    control_list=parent
    if not _light_next.is_empty():
        var cell:=control_list.find_child(_light_next,true,false)
        _light_next=""
        if is_instance_valid(cell):_spark.call_deferred(cell)

func _spark(cell:Control) -> void:
    if not is_instance_valid(cell) or not cell.is_visible_in_tree() or _quiet:return
    var highlight:=cell.get_node_or_null("PressLight")
    if highlight!=null:
        highlight._press()
        highlight._release()

func _change(key:String,value:Variant,target:String) -> void:
    _light_next=target
    quick_preference.emit(key,value)
    if not _light_next.is_empty():_forget_light.call_deferred(target)

func _forget_light(target:String) -> void:
    if _light_next==target:_light_next=""

func _build_grid(prefs:Dictionary) -> void:
    var stack:=_column(_sections.shortcuts)
    _constant(stack,"separation",0)
    _clip=Control.new()
    _clip.clip_contents=true
    _clip.mouse_filter=MOUSE_FILTER_PASS
    stack.add_child(_clip)
    Facet.paint(_clip,dp,material_dark,material_reduced,_quiet,false,11,.57)
    _grid=GridContainer.new()
    _grid.columns=4
    _grid.name="Shortcuts"
    _constant(_grid,"h_separation",4)
    _constant(_grid,"v_separation",0)
    _clip.add_child(_grid)
    _grid.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
    _grid_pitch=roundf((56 if _dense else 64 if _narrow else 77)*dp)
    for i in maxi(_layout.buttons.size(),4):
        var slot:=MarginContainer.new()
        _constant(slot,"margin_bottom",3)
        _constant(slot,"margin_top",3)
        _constant(slot,"margin_left",3)
        _constant(slot,"margin_right",3)
        slot.custom_minimum_size=Vector2(0,_grid_pitch)
        slot.size_flags_horizontal=SIZE_EXPAND_FILL
        slot.mouse_filter=MOUSE_FILTER_PASS
        _grid.add_child(slot)
        if i<_layout.buttons.size():_add_shortcut(slot,_layout.buttons[i],prefs)
    _fold=_button("",32)
    _fold.name="ExpandQuickPanel"
    _fold.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    _fold.size_flags_horizontal=SIZE_SHRINK_CENTER
    GuiMetrics.minimum(_fold,Vector2(108,33),dp)
    _paint(_fold,false,5,true)
    stack.add_child(_fold)
    _fold.visible=_layout.buttons.size()>4
    _fold.pressed.connect(_toggle_fold)
    _fold_size(_limit())

func _limit() -> float:
    return _grid_pitch*(1 if _collapsed else ceilf(_layout.buttons.size()/4.0))

func _toggle_fold() -> void:
    if _fold_tween!=null and _fold_tween.is_valid():_fold_tween.kill()
    _collapsed=not _collapsed
    if _quiet:_fold_size(_limit())
    else:
        _fold_tween=create_tween().set_speed_scale(_speed)
        _fold_tween.tween_method(_fold_size,_clip.custom_minimum_size.y,_limit(),.27).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _fold_size(height:float) -> void:
    if not is_instance_valid(_clip):return
    _clip.custom_minimum_size.y=roundf(height)
    _fold.accessibility_name="展开快捷按钮" if _collapsed else "收起快捷按钮"
    _fold.icon=Icons.symbol("down" if _collapsed else "up",roundi(17*dp))
    _fold.self_modulate.a=.55
    for i in _grid.get_child_count():
        var slot:Control=_grid.get_child(i)
        var shown:=height>_grid_pitch*floorf(i/4.0)+1
        slot.focus_behavior_recursive=FOCUS_BEHAVIOR_INHERITED if shown else FOCUS_BEHAVIOR_DISABLED
        slot.mouse_behavior_recursive=MOUSE_BEHAVIOR_INHERITED if shown else MOUSE_BEHAVIOR_DISABLED
        slot.modulate.a=smoothstep(0,.7,height/_grid_pitch-floorf(i/4.0))

func _add_shortcut(parent:Control,key:String,prefs:Dictionary) -> void:
    var meta:Array=Layout.BUTTONS[key]
    var active:bool=prefs.get(key,false) if key in ["reduce_transparency","reduce_motion"] else key=="quality" and prefs.quality=="low"
    var app:=key in ["clock","calculator","notes","photos","files","chat","terminal"]
    var name_text:="QuickApp_"+key if app else "QuickToggle_"+key
    if key=="tasks":name_text="ShowWorkspace"
    var button:=_keycap(parent,name_text,meta[0],meta[1],active)
    if app:
        button.pressed.connect(func():quick_launch.emit("builtin:"+key))
    elif key=="tasks":
        _app_switcher=button
        button.pressed.connect(func():show_workspace.emit())
    elif key=="search":button.pressed.connect(func():search_requested.emit())
    elif key in ["quality","reduce_motion","reduce_transparency"]:
        button.accessibility_description=Local.text("已开启" if active else "已关闭")
        if key=="quality":button.pressed.connect(func():_change(key,"high" if active else "low",name_text))
        else:button.pressed.connect(func():_change(key,not active,name_text))
    else:button.pressed.connect(func():page_requested.emit(key))

func _add_output_list(cell:Button,status:Dictionary) -> void:
    var audio:bool=_has(status,"audio_output") and not status.values.audio_output.items.is_empty()
    var wifi:bool=_has(status,"network_selection") and not status.values.network_selection.items.is_empty()
    if not audio and not wifi:
        _output_open=false
        return
    var toggle:=_button("",44)
    toggle.name="PhoneOutputChoices"
    toggle.icon=Icons.symbol("swap",roundi(18*dp))
    toggle.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    toggle.accessibility_name=Local.text("网络与音频输出")
    cell.set_trailing_action(toggle,dp)
    if safe.size.x/dp<367:cell.badge.hide()
    _constant(cell.get_child(0).get_child(0),"separation",4)
    _constant(cell.get_child(0),"margin_right",4)
    _paint(toggle,false,6,true)
    _choices=_column(_sections.links)
    _choices.visible=_output_open
    _bind_device(toggle,"sound",_toggle_outputs)
    var parent:=control_list
    control_list=_choices
    _build_output_choices(status)
    control_list=parent
    for choice in _choices.get_children():
        if choice is Button:
            choice.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
            _paint(choice,false,7)

func _toggle_outputs() -> void:
    _output_open=not _output_open
    _choices.visible=_output_open
    if _slide_tween!=null and _slide_tween.is_valid():_slide_tween.kill()
    if _quiet:_choices.modulate.a=1
    elif _output_open:
        _choices.modulate.a=0
        _slide_tween=create_tween().set_speed_scale(_speed)
        _slide_tween.tween_property(_choices,"modulate:a",1.0,.18)

func _build_notifications(items:Array) -> void:
    var ink:=Color("fcfbff") if material_dark else INK
    if items.is_empty():
        var empty:=_caption(notification_list,"暂无通知")
        GuiMetrics.minimum(empty,Vector2(0,53),dp)
        GuiMetrics.font_size(empty,"font_size",14,dp)
        empty.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        empty.modulate.a=.64
        return
    var bar:=_row(notification_list)
    var header:=_section("通知")
    header.size_flags_horizontal=SIZE_EXPAND_FILL
    header.add_theme_color_override("font_color",ink)
    header.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    bar.add_child(header)
    var clear:=_button("清除全部",44)
    clear.name="ClearAllNotifications"
    GuiMetrics.minimum(clear,Vector2(90,44),dp)
    GuiMetrics.font_size(clear,"font_size",14,dp)
    _paint(clear,false,6,true)
    clear.add_theme_color_override("font_color",Facet.COOL if material_dark else Facet.DAY)
    clear.pressed.connect(func():notifications_clear_requested.emit())
    bar.add_child(clear)
    for item:Dictionary in items.slice(0,32):
        var card:=PanelContainer.new()
        var glass:=ThemeTools.flat(Color.TRANSPARENT,0,15)
        glass.border_color=Color(1,1,1,.11)
        glass.set_border_width_all(0)
        glass.content_margin_top=4
        GuiMetrics.stylebox(card,"panel",glass,dp)
        notification_list.add_child(card)
        Facet.paint(card,dp,material_dark,material_reduced,_quiet,false,10,.78)
        var column:=_column(card)
        var head:=_row(column,7)
        var icon:=TextureRect.new()
        icon.texture=Icons.symbol("bell",roundi(17*dp))
        icon.self_modulate=Color("bdd5ff") if material_dark else INK
        icon.stretch_mode=TextureRect.STRETCH_KEEP_CENTERED
        head.add_child(icon)
        var subtitle:=_label(_notice_metadata(item),13)
        subtitle.clip_text=true
        subtitle.autowrap_mode=TextServer.AUTOWRAP_OFF
        subtitle.size_flags_horizontal=SIZE_EXPAND_FILL
        subtitle.add_theme_color_override("font_color",Color(ink,.74))
        subtitle.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        subtitle.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
        head.add_child(subtitle)
        var dismiss:=_button("",44)
        var id:int=item.id
        dismiss.name="DismissNotice%d"%id
        dismiss.accessibility_name="清除这条通知。"
        GuiMetrics.minimum(dismiss,Vector2.ONE*44,dp)
        dismiss.icon=Icons.symbol("close",roundi(dp*17))
        dismiss.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        _paint(dismiss,false,4,true)
        dismiss.add_theme_stylebox_override("normal",StyleBoxEmpty.new())
        dismiss.pressed.connect(func():notification_dismissed.emit(id))
        head.add_child(dismiss)
        var remote:bool=item.get("source",{}).get("id","")=="linux-notifications" and not item.get("redacted",false)
        for key in ["title","body"]:
            var text:=str(item.get(key,""))
            if text.is_empty():continue
            var copy:=_label(text,17 if key=="title" else 15)
            copy.add_theme_color_override("font_color",Color(ink,1.0 if key=="title" else .80))
            if key=="title":copy.add_theme_font_override("font",Tokens.emphasis_font())
            if remote:copy.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
            column.add_child(copy)
        _notice_actions(column,item,remote)

# FVPROV1 44856 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIwZjViMjc5NjVlMmY1NTkwYTkwZmRmNTBlNjllNTIyZGFmYzk0M2UxZjU4ZjJlYzAyYjU2ZGY3YWMxMzc4N2IxIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6NDk6MTlaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3Bob25lX3NoYWRlLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiYTUwYWUxYTRiYjRhMjQ0ZDA2OWQ1ZDdmZmQ4YjI5MjM3ZmM0NDMyZDQyMmNhZGMzMzljMzdiYzQ4MzMwNzI5OTNkNzhmYWI2MTJjODI0ZGM4YjkzZDFkOWM0ODFjN2UyNDcwYzcyODFlNmM5MTgwZmU4YWZiZjRkNzM3NWU2MDQifV19XQ== FVPROV1-END

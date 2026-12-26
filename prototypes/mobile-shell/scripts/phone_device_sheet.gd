# SPDX-License-Identifier: GPL-3.0-only
extends Control
## A single modal detail layer inside the phone shade. No app or task is
## launched until the explicit "More settings" action.
const Hardware=preload("res://scripts/hardware_pages.gd")
const Metrics=preload("res://scripts/gui_metrics.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Styles=preload("res://scripts/mobile_theme.gd")
const Light=preload("res://scripts/phone_feedback.gd")
const Facet=preload("res://scripts/phone_facet.gd")
const Local=preload("res://scripts/localization.gd")
const SECTIONS:={"network":["Wi-Fi","wifi"],"bluetooth":["蓝牙","bluetooth"],"sound":["声音","speaker"],"power":["电池与电源","battery"]}
const IDLE:={30:"30 秒",60:"1 分钟",120:"2 分钟",300:"5 分钟",600:"10 分钟",900:"15 分钟",1800:"30 分钟",0:"从不"}
signal opened(key:String)
signal dismissed
signal settings_requested(key:String)
signal system_requested(key:String,value:Variant,epoch:String,sequence:int)
signal timeout_requested(seconds:int)
var current:=""
var pages:Dictionary={}
var shortcuts:Dictionary={}
var scroll:=ScrollContainer.new()
var hardware:=Hardware.new()
var card:=PanelContainer.new()
var _scrim:=Button.new()
var _column:=VBoxContainer.new()
var _body:=VBoxContainer.new()
var _mark:=TextureRect.new()
var _title:=Label.new()
var _close:=Button.new()
var _more:=Button.new()
var _divider:=HSeparator.new()
var _speed:=1.
var _idle:=VBoxContainer.new()
var _dp:=1.
var _quiet:=false
var _dark:=true
var _area:=Rect2()
var _anchor:=Vector2.ZERO
var _keyboard:=Rect2()
var _motion:Tween
var _appearance:Array=[]
var _idle_key:Array=[]
var _layout_queued:=false

func _ready() -> void:
    name="QuickDeviceSheet"
    hide()
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    mouse_filter=MOUSE_FILTER_STOP
    _scrim.name="QuickDeviceBackdrop"
    _scrim.focus_mode=FOCUS_NONE
    _scrim.pressed.connect(dismiss)
    add_child(_scrim)
    _scrim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    card.name="QuickDeviceCard"
    card.mouse_filter=MOUSE_FILTER_STOP
    add_child(card)
    card.add_child(_column)
    var bar:=HBoxContainer.new()
    _column.add_child(bar)
    _mark.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    _mark.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    bar.add_child(_mark)
    _title.size_flags_horizontal=SIZE_EXPAND_FILL
    _title.clip_text=true
    _title.add_theme_font_override("font",Tokens.emphasis_font())
    bar.add_child(_title)
    _close.name="QuickDeviceClose"
    _close.accessibility_name="关闭"
    _close.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    _close.pressed.connect(dismiss)
    bar.add_child(_close)
    _column.add_child(HSeparator.new())
    scroll.name="QuickDeviceScroll"
    scroll.size_flags_vertical=SIZE_EXPAND_FILL
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
    scroll.follow_focus=true
    _column.add_child(scroll)
    _body.size_flags_horizontal=SIZE_EXPAND_FILL
    scroll.add_child(_body)
    for key:String in SECTIONS:
        var pane:=VBoxContainer.new()
        pane.name="Quick_"+key
        pages[key]=pane
        _body.add_child(pane)
    var volume:=VBoxContainer.new()
    var sound:=VBoxContainer.new()
    pages.sound.add_child(volume)
    pages.sound.add_child(sound)
    pages.power.add_child(_idle)
    hardware.setup(self,null,sound,volume)
    hardware._join.visibility_changed.connect(func():
        _more.visible=not hardware._join.visible
        _divider.visible=_more.visible
        _queue_layout())
    _body.minimum_size_changed.connect(_queue_layout)
    _column.add_child(_divider)
    _more.name="QuickDeviceSettings"
    _more.text="更多设置"
    _more.alignment=HORIZONTAL_ALIGNMENT_LEFT
    _more.pressed.connect(func():
        if visible and not current.is_empty():settings_requested.emit(current))
    _column.add_child(_more)

func _style(opaque:bool) -> void:
    var key:=[_dark,opaque,_dp,_quiet,TranslationServer.get_locale()]
    if key==_appearance:return
    _appearance=key
    var accent:=Facet.COOL if _dark else Facet.DAY
    var ink:=Color("f5f6f3") if _dark else Color("171c1c")
    var base:=Color("202526") if _dark else Color("f5f7f4")
    var plate:=Styles.flat(Color(base,1. if opaque else .975),6,15)
    plate.content_margin_top=7
    plate.content_margin_bottom=7
    plate.border_color=Color(accent,.27)
    plate.set_border_width_all(1)
    plate.shadow_size=18
    plate.shadow_color=Color(0,0,0,.25)
    Metrics.stylebox(card,"panel",plate,_dp)
    Metrics.constant(_column,"separation",5,_dp)
    Metrics.constant(_mark.get_parent(),"separation",10,_dp)
    Metrics.minimum(_mark,Vector2.ONE*24,_dp)
    _mark.self_modulate=accent
    Metrics.font_size(_title,"font_size",21,_dp)
    _title.add_theme_color_override("font_color",ink)
    _close.icon=Icons.symbol("close",roundi(18*_dp))
    _more.icon=Icons.symbol("gear",roundi(19*_dp))
    Metrics.constant(_more,"h_separation",9,_dp)
    for state in ["normal","pressed","hover","focus"]:
        _scrim.add_theme_stylebox_override(state,Styles.flat(Color(.01,.018,.02,.56 if _dark else .32),0,0))
    for button in [_close,_more]:
        Metrics.font_size(button,"font_size",16,_dp)
        Metrics.minimum(button,Vector2.ONE*44,_dp)
        for state in ["normal","pressed","hover","focus"]:
            var shade:=Styles.flat(Color(ink,.13 if state=="pressed" else .06 if state=="hover" else .0),4,0)
            if state=="focus":
                shade.border_color=accent
                shade.set_border_width_all(1)
            Metrics.stylebox(button,state,shade,_dp)
        for prop in ["font_color","font_hover_color","font_pressed_color","font_focus_color","icon_normal_color","icon_pressed_color","icon_hover_color","icon_focus_color"]:
            button.add_theme_color_override(prop,accent if button==_more else ink)
        Light.attach(button,4*_dp,_quiet)

func begin(key:String,anchor:Vector2,status:Dictionary,prefs:Dictionary,power:Dictionary,safe:Rect2,dp:float,speed:float) -> void:
    if visible or not SECTIONS.has(key):return
    current=key
    _speed=speed
    _anchor=anchor
    for page:String in pages:pages[page].visible=page==key
    _title.text=SECTIONS[key][0]
    opened.emit(key)
    show()
    sync(status,prefs,power,safe,dp)
    scroll.scroll_vertical=0
    _layout()
    if _quiet:return
    card.scale=Vector2(.84,.81)
    modulate.a=0.
    _motion=create_tween().set_parallel().set_speed_scale(speed)
    _motion.tween_property(self,"modulate:a",1.,.13)
    _motion.tween_property(card,"scale",Vector2.ONE,.23).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)

func sync(status:Dictionary,prefs:Dictionary,power:Dictionary,safe:Rect2,dp:float) -> void:
    if not visible or current.is_empty():return
    _area=safe
    _dp=dp
    _dark=prefs.get("dark",false)
    _quiet=prefs.get("reduce_motion",false)
    var opaque:bool=prefs.get("reduce_transparency",false)
    _style(opaque)
    _mark.texture=Icons.symbol(SECTIONS[current][1],roundi(24*_dp))
    hardware.local_keyboard=prefs.get("keyboard_mode","local")=="local"
    hardware.sync_device(status,_dark,opaque,current)
    if current=="power":_power(power,int(prefs.get("screen_idle_seconds",300)))
    _queue_layout()

func _power(state:Dictionary,seconds:int) -> void:
    var available:bool=state.get("available",false)
    var applied:int=state.get("idle_seconds",-1)
    var failure:bool=not str(state.get("error","")).is_empty()
    var key:=[_appearance,available,seconds,applied,failure]
    if _idle_key==key:return
    _idle_key=key
    hardware._clear_section(_idle)
    if not available:
        hardware._system_label(_idle,"暂不可用：屏幕电源服务尚未连接。")
        return
    hardware._system_label(_idle,"闲置后关闭屏幕",true)
    var grid:=GridContainer.new()
    grid.columns=2
    _idle.add_child(grid)
    for duration:int in IDLE:
        var active:=seconds==duration
        var button:=hardware._system_button(grid,IDLE[duration],"check" if active else "time")
        button.name="QuickTimeout_"+str(duration)
        button.size_flags_horizontal=SIZE_EXPAND_FILL
        button.disabled=active and not failure
        var accent:=Facet.COOL if _dark else Facet.DAY
        button.add_theme_color_override("font_disabled_color",accent)
        button.add_theme_color_override("icon_disabled_color",accent)
        button.pressed.connect(_set_timeout.bind(duration))
    if failure:hardware._system_label(_idle,"未能应用熄屏时间")
    elif applied!=seconds:hardware._system_label(_idle,"正在应用熄屏时间…")

func _set_timeout(seconds:int) -> void:
    if visible and current=="power" and IDLE.has(seconds):timeout_requested.emit(seconds)

func native_scroll_at(at:Vector2) -> bool:
    if not visible or not scroll.get_global_rect().has_point(at) or not scroll.get_v_scroll_bar().visible:return false
    if is_instance_valid(hardware._secret) and hardware._secret.get_global_rect().has_point(at):return false
    # Sliders keep their mouse capture for an exact release position.
    if current=="sound":
        var meter:=scroll.find_child("SystemLevel_volume",true,false)
        if meter!=null and meter.get_global_rect().has_point(at):return false
    return true

func set_keyboard(rect:Rect2) -> void:
    if rect==_keyboard:return
    _keyboard=rect
    _queue_layout()

func _queue_layout() -> void:
    if not visible or _layout_queued:return
    _layout_queued=true
    _layout.call_deferred()

func _layout() -> void:
    _layout_queued=false
    if not visible or current.is_empty() or not _area.has_area():return
    var bounds:=_area.grow(-12*_dp)
    if _keyboard.has_area():bounds.end.y=minf(bounds.end.y,_keyboard.position.y-8*_dp)
    var width:=minf(460*_dp,bounds.size.x-8*_dp)
    var need:=_body.get_combined_minimum_size().y+card.get_combined_minimum_size().y
    var height:=minf(bounds.size.y,minf(maxf(202*_dp,need),maxf(480*_dp,_area.size.y*.76)))
    card.size=Vector2(width,height).round()
    var y:=clampf(_anchor.y-card.size.y*.32,bounds.position.y,maxf(bounds.position.y,bounds.end.y-card.size.y))
    card.position=Vector2(bounds.get_center().x-card.size.x*.5,y).round()
    card.pivot_offset=(_anchor-card.position).clamp(Vector2.ZERO,card.size)

func owns_editor(editor:Control) -> bool:
    return visible and current=="network" and is_instance_valid(editor) and editor==hardware._secret and editor.is_visible_in_tree()

func back() -> void:
    if not hardware._target.is_empty():hardware.cancel_join()
    else:dismiss()

func dismiss(immediate:=false) -> void:
    if not visible or (current.is_empty() and not immediate):return
    if _motion!=null and _motion.is_valid():_motion.kill()
    current=""
    # Never keep a live secret or a tappable device action in a fading card.
    if immediate or _quiet or not hardware._target.is_empty():
        _finish()
        return
    card.mouse_behavior_recursive=MOUSE_BEHAVIOR_DISABLED
    card.focus_behavior_recursive=FOCUS_BEHAVIOR_DISABLED
    _motion=create_tween().set_parallel().set_speed_scale(_speed)
    _motion.tween_property(self,"modulate:a",0.,.12)
    _motion.tween_property(card,"scale",Vector2(.9,.89),.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
    _motion.finished.connect(_finish)

func _finish() -> void:
    hide()
    _keyboard=Rect2()
    card.mouse_behavior_recursive=MOUSE_BEHAVIOR_INHERITED
    card.focus_behavior_recursive=FOCUS_BEHAVIOR_INHERITED
    modulate.a=1.
    card.scale=Vector2.ONE
    dismissed.emit()

# FVPROV1 11700 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI5OWE0YmEyODc1YTFlNGZmNDVkNDE4MDg1Mzk5NjJjMGNjZGQ1YjYxN2Y0ZmZjMmY2ZWIwYzc1ZTczNDhiNTM4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6NDk6MTlaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3Bob25lX2RldmljZV9zaGVldC5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImY1YzFiNjg2YzA3ZDE3MjVmMTNmOTJjYTBlODNlYjlkOTY4Y2ZiZDkwNzk2Yjc5MjM5Y2Q2NjRlYTI4ZWY0ODI4MGIyNzljNDBmYTc3MTg0MTYzMzkzOTAxNWQ3Mzk4Yjk3MzkzNTA4MzhjNDQ4NjE2ZWUwNzQ5NDNhMzBhYjBhIn1dfV0= FVPROV1-END

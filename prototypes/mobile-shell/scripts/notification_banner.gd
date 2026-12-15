# SPDX-License-Identifier: GPL-3.0-only
extends Button
## The shell owns event capture. This is a real GUI target only while a
## notification is present. Upward dismissal leaves the inbox record intact.
const Icons=preload("res://scripts/desktop_icons.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
var emblem:=Panel.new()
var bell:=TextureRect.new()
var sender:=Label.new()
var headline:=Label.new()
var stamp:=Label.new()
var _dp:=1.0
var _start:=Vector2.INF
var _motion:Tween
signal hide_requested()

func _init() -> void:
    name="SystemNotificationBanner"
    auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
    for state in ["normal","hover","pressed","disabled"]:add_theme_stylebox_override(state,StyleBoxEmpty.new())
    for item in [emblem,sender,headline,stamp]:
        item.mouse_filter=MOUSE_FILTER_IGNORE
        add_child(item)
    for label in [sender,headline,stamp]:
        label.clip_text=true
        label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        label.add_theme_font_override("font",Tokens.body_font() if label!=headline else Tokens.emphasis_font())
    stamp.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    bell.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    bell.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    bell.mouse_filter=MOUSE_FILTER_IGNORE
    emblem.add_child(bell)
    hide()

func reset() -> void:
    hide()
    _start=Vector2.INF
    sender.text=""
    headline.text=""
    stamp.text=""
    accessibility_name=""

func bind(item:Dictionary) -> void:
    sender.text=item.source.name
    headline.text=item.title
    var local:=Time.get_datetime_dict_from_unix_time(int(item.timestamp_ms/1000)+int(Time.get_time_zone_from_system().bias)*60)
    stamp.text="%02d:%02d"%[local.hour,local.minute]
    accessibility_name=sender.text+" · "+headline.text

func layout(dp:float,dark:bool,compact:bool,reduced:bool) -> void:
    _dp=dp
    var new_card:=not visible
    var ink:=Color("fafaff") if dark else Color("12131a")
    var space:=size/dp
    var edge:=minf(42,space.y-12)
    emblem.visible=not compact
    sender.visible=not compact
    stamp.visible=not compact and space.x>=236
    if not compact:
        emblem.position=Vector2(14,(space.y-edge)*.5)*dp
        emblem.size=Vector2.ONE*edge*dp
        var coat:=StyleBoxFlat.new()
        coat.bg_color=Color("ed424e") if dark else Color("ef4357")
        coat.set_corner_radius_all(roundi(Tokens.ROW_RADIUS*dp))
        emblem.add_theme_stylebox_override("panel",coat)
        bell.texture=Icons.symbol("bell",roundi(26*dp))
        bell.position=Vector2.ONE*edge*dp*.19
        bell.size=Vector2.ONE*edge*dp*.62
        sender.position=Vector2(68,space.y*.5-23)*dp
        sender.size=Vector2(maxf(2,space.x-84-(58 if stamp.visible else 0)),20)*dp
        stamp.position=Vector2(space.x-70,space.y*.5-23)*dp
        stamp.size=Vector2(54,20)*dp
        headline.position=Vector2(68,space.y*.5-4)*dp
        headline.size=Vector2(maxf(1,space.x-84),30)*dp
    else:
        headline.position=Vector2(10*dp,0)
        headline.size=Vector2(maxf(1,size.x-20*dp),size.y)
    headline.add_theme_font_size_override("font_size",roundi((15 if compact else 18)*dp))
    headline.add_theme_color_override("font_color",ink)
    for label in [sender,stamp]:
        label.add_theme_font_size_override("font_size",roundi(14*dp))
        label.add_theme_color_override("font_color",Color(ink,.76))
    show()
    if new_card:
        if _motion!=null and _motion.is_valid():_motion.kill()
        modulate.a=1.0 if reduced else .0
        if not reduced:
            _motion=create_tween()
            _motion.tween_property(self,"modulate:a",1.0,.16)

func _gui_input(event:InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        _start=event.position if event.pressed else Vector2.INF
    elif event is InputEventMouseMotion and _start.is_finite() and event.position.y<_start.y-22*_dp:
        _start=Vector2.INF
        hide_requested.emit()

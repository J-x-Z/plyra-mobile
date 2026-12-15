# SPDX-License-Identifier: GPL-3.0-only
extends Button
## Dragging previews a level without a storm of system writes. A single
## release against the same device snapshot requests the actual change.
const Text=preload("res://scripts/start_visual_tokens.gd")
const Styles=preload("res://scripts/mobile_theme.gd")
const Meter=preload("res://scripts/phone_meter_light.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
signal chosen(amount:int)
var observed:=0
var preview:=0
var held:=false
var dp:=1.0
var dark:=false
var kind:=""
var _symbol:Texture2D
var _track:StyleBoxFlat
var _fill:StyleBoxFlat
var _focus:StyleBoxFlat
var _skin:=""
var _caption:=""

func setup(key:String,amount:float,scale_factor:float,night:bool,opaque:bool,muted:=false) -> void:
    kind=key;dark=night;dp=scale_factor
    observed=clampi(roundi(amount),0,100);preview=observed
    name="SystemLevel_"+key
    custom_minimum_size=Vector2(86,50)*dp
    size_flags_horizontal=SIZE_EXPAND_FILL
    var title:="亮度" if kind=="brightness" else "音量"
    accessibility_name=title+"  %d%%"%observed
    accessibility_description="拖动或使用方向键调整"
    focus_mode=FOCUS_ALL
    _symbol=Icons.symbol("sun" if kind=="brightness" else ("mute" if muted else "volume"),roundi(dp*21))
    var radius:=roundi(dp*25)
    var base:=Color("303440") if dark else Color("a9afc2")
    base.a=1.0 if opaque else (.82 if dark else .47)
    _track=Styles.flat(base,radius,0)
    _track.border_color=Color(1,1,1,.29)
    _track.set_border_width_all(maxi(1,roundi(dp*.7)))
    _fill=Styles.flat(Color("fdfdff") if not dark else Color("76829b"),radius,0)
    _fill.shadow_color=Color(.12,.16,.26,.08)
    _fill.shadow_size=roundi(dp*4)
    _focus=Styles.flat(Color.TRANSPARENT,radius,0)
    _focus.border_color=Color("479afc");_focus.set_border_width_all(roundi(maxf(1,dp*2)))
    for state in ["normal","pressed","disabled","focus","hover","hover_pressed"]:
        add_theme_stylebox_override(state,StyleBoxEmpty.new())
    visibility_changed.connect(_release)

func gauge(title:String,mark:String,read_only:bool,quiet:bool) -> void:
    _skin="gauge"
    disabled=read_only
    _caption=title
    _focus.set_corner_radius_all(3)
    accessibility_name=title+"  %d%%"%observed
    _symbol=Icons.symbol(mark,roundi(dp*23))
    Meter.attach(self,Meter.GAUGE,dp,dark,quiet)

func rail(quiet:bool) -> void:
    _skin="rail"
    Meter.attach(self,Meter.SYSTEM,dp,dark,quiet)

func _release() -> void:
    held=false;preview=observed
    queue_redraw()

func _update_at(point:Vector2) -> void:
    var low:=1 if kind=="brightness" else 0
    var margin:=0.0 if _skin=="gauge" else 4*dp
    var start:=48*dp if _skin=="rail" else margin
    var end:=size.x-(14*dp if _skin=="rail" else margin)
    preview=clampi(roundi((point.x-start)/maxf(1,end-start)*100.0),low,100)
    queue_redraw()

func _gui_input(event:InputEvent) -> void:
    if event.get_meta("plyra_gui_retirement",false):
        _release()
        return
    if disabled or not is_visible_in_tree():return
    if event is InputEventKey and event.pressed and event.keycode in [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN]:
        var step:=5 if event.keycode in [KEY_RIGHT,KEY_UP] else -5
        accept_event()
        chosen.emit(clampi(observed+step,1 if kind=="brightness" else 0,100))
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        accept_event()
        if event.canceled:
            _release()
        elif event.pressed:
            held=true
            _update_at(event.position)
        elif held:
            var here:Vector2=event.position
            var inside:=Rect2(Vector2.ZERO,size).grow(24*dp).has_point(here)
            if inside:_update_at(here)
            var target:=preview
            _release()
            if inside and target!=observed:chosen.emit(target)
    elif event is InputEventMouseMotion and held:
        accept_event()
        _update_at(event.position)

func _draw() -> void:
    if _track==null:return
    var area:=Rect2(Vector2.ZERO,size)
    var fraction:=float(preview)*.01
    if _skin=="rail":
        _draw_rail(fraction)
        return
    if _skin=="gauge":
        _draw_gauge()
        return
    draw_style_box(_track,area)
    if fraction>0:
        var amount:=Rect2(Vector2.ZERO,Vector2(maxf(size.y*.32,size.x*fraction),size.y))
        draw_style_box(_fill,amount)
    if has_focus():draw_style_box(_focus,area)
    var ink:=Color.WHITE if dark else Color("181a25")
    if disabled:ink.a=.62
    var glyph:=21*dp
    var side:=minf(15*dp,size.x*.10)
    if size.x>=94*dp:
        draw_texture_rect(_symbol,Rect2(Vector2(side,(size.y-glyph)*.5),Vector2.ONE*glyph),false,ink)
    var font:=Text.emphasis_font()
    var pt:=roundi(dp*16)
    var baseline:=(size.y+font.get_ascent(pt)-font.get_descent(pt))*.5
    draw_string(font,Vector2(0,baseline),"%d%%"%preview,HORIZONTAL_ALIGNMENT_RIGHT,size.x-side,pt,ink)
    if held:
        var x:=clampf(size.x*fraction,5*dp,size.x-5*dp)
        draw_line(Vector2(x,5*dp),Vector2(x,size.y-5*dp),Color("368bff"),dp*2,true)

func _draw_gauge() -> void:
    var ink:=Color("fafaf6") if dark else Color("161f22")
    var tint:=Color("c3f1df") if dark else Color("15493b")
    if kind in ["volume","glass_blur"]:tint=Color("f1dcbf") if dark else Color("614122")
    var y:=size.y*.5-3*dp
    var glyph:=_symbol.get_size()
    var compact:=size.x/dp<245
    draw_texture(_symbol,(Vector2((21 if compact else 25)*dp,y)-glyph*.5).round(),tint)
    var font:=Text.emphasis_font()
    var pt:=roundi(dp*(14 if compact else 16))
    var baseline:=y+(font.get_ascent(pt)-font.get_descent(pt))*.5
    var left:=(38 if compact else 45)*dp
    var right:=size.x-(11 if compact else 16)*dp
    var reading:="%d%%"%preview
    var x:=right-font.get_string_size(reading,HORIZONTAL_ALIGNMENT_LEFT,-1,pt).x
    var width:=x-left-6*dp
    var label:=_caption
    if font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,pt).x>width:
        label=label.trim_prefix("磁贴").trim_prefix("Tile ")
    if width>=pt*2.0:draw_string(font,Vector2(left,baseline),label,HORIZONTAL_ALIGNMENT_LEFT,width,pt,ink)
    draw_string(font,Vector2(0,baseline),reading,HORIZONTAL_ALIGNMENT_RIGHT,right,pt,ink)
    if has_focus():draw_style_box(_focus,Rect2(Vector2.ZERO,size))

func _draw_rail(fraction:float) -> void:
    var y:=roundf(size.y*.5)
    var lo:=48*dp
    var hi:=maxf(lo+1,size.x-14*dp)
    var x:=lerpf(lo,hi,fraction)
    var color:=Color("9ad9c3") if dark else Color("176657")
    if disabled:color=Color("626a68")
    var glyph:=_symbol.get_size()
    draw_texture(_symbol,(Vector2(14*dp,y)-glyph*.5).round(),color if fraction>.0 else Color("8a8a92"))
    for piece in [[hi,Color("606064") if dark else Color("d4d5dc")],[x,color]]:
        var r:=6.7*dp
        draw_line(Vector2(lo,y),Vector2(piece[0],y),piece[1],2*r,true)
        draw_circle(Vector2(lo,y),r,piece[1],true,-1,true)
        draw_circle(Vector2(piece[0],y),r,piece[1],true,-1,true)
    if held or has_focus():draw_circle(Vector2(x,y),18*dp,Color(color,.22),true,-1,true)
    draw_circle(Vector2(x,y),11*dp,color,true,-1,true)
    draw_circle(Vector2(x,y),9*dp,Color.BLACK if dark else Color.WHITE,true,-1,true)

# SPDX-License-Identifier: GPL-3.0-only
extends Control
## The button underneath owns the complete touch and accessibility target.
## The strip only reflects capabilities from the current provider revision.
const Icons=preload("res://scripts/desktop_icons.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
var _dp:=1.0
var _ink:=Color.WHITE
var _level:=-1
var _charging:=false
var _connected:=false
var _silent:=false
var _compact:=false

func _init() -> void:
    name="DeviceIndicators"
    mouse_filter=MOUSE_FILTER_IGNORE
    focus_mode=FOCUS_NONE
    resized.connect(queue_redraw)

func set_ink(color:Color) -> void:
    if _ink==color: return
    _ink=color
    queue_redraw()

func sync(state:Dictionary,dp:float,compact:bool) -> float:
    var data: Dictionary=state.get("values",{}) if state.get("status")=="ready" else {}
    var caps: Dictionary=state.get("capabilities",{})
    var next_level: int=int(data.battery.percent) if caps.has("battery") and data.has("battery") else -1
    var charging: bool=next_level>=0 and data.battery.charging
    var connected: bool=caps.has("network") and data.has("network") and data.network.connected
    var silent: bool=caps.has("volume") and data.has("volume") and data.volume.muted
    if _level!=next_level or _connected!=connected or _silent!=silent or _charging!=charging or _dp!=dp or _compact!=compact:
        _dp=dp
        _compact=compact
        _silent=silent
        _connected=connected
        _level=next_level
        _charging=charging
        queue_redraw()
    var space:=37.0 if _level>=0 else 26.0
    if not _compact or _level<0:
        if _connected: space+=23
        if _silent: space+=22
    return maxf(52,space)*dp

func _symbol(key:String,at:Vector2,pixels:float) -> void:
    var rect:=Rect2((at-Vector2.ONE*pixels*.5).round(),Vector2.ONE*pixels)
    draw_texture_rect(Icons.symbol(key,roundi(pixels)),rect,false,_ink)

func _draw() -> void:
    var end:=Vector2(size.x-2*_dp,size.y*.5)
    if _level<0:
        _symbol("controls",end-Vector2(12*_dp,0),24*_dp)
        end.x-=26*_dp
    else:
        _battery(end)
        if _compact:return
        end.x-=37*_dp
    if _connected:
        _symbol("wifi",end-Vector2(10*_dp,0),20*_dp)
        end.x-=23*_dp
    if _silent: _symbol("mute",end-Vector2(9*_dp,0),18*_dp)

func _battery(end:Vector2) -> void:
    var rect:=Rect2((end-Vector2(32,8)*_dp).round(),(Vector2(29,16)*_dp).round())
    var capsule:=StyleBoxFlat.new()
    capsule.bg_color=Color(_ink,.26)
    capsule.set_corner_radius_all(roundi(5*_dp))
    capsule.corner_detail=6
    draw_style_box(capsule,rect)
    draw_line(Vector2(rect.end.x+1.8*_dp,end.y-2.4*_dp),Vector2(rect.end.x+1.8*_dp,end.y+2.4*_dp),Color(_ink,.66),2*_dp,true)
    if _level>0:
        var fill:=Rect2(rect.position,Vector2(maxf(3*_dp,rect.size.x*float(_level)*.01),rect.size.y))
        capsule.bg_color=Color("2bd865") if _charging else (Color("ff484e") if _level<=15 else _ink)
        draw_style_box(capsule,fill)
    # Two offset layers keep the numeric percentage legible on a moving
    # background even when the level crosses the middle of a glyph.
    var font:=Tokens.emphasis_font()
    var px:=maxi(8,roundi(11.5*_dp))
    var p:=rect.position+Vector2(0,(rect.size.y+font.get_ascent(px)-font.get_descent(px))*.5)
    var label:=str(_level)
    var contrast:=Color("101117") if _ink.r>.5 or _charging else Color.WHITE
    draw_string_outline(font,p.round(),label,HORIZONTAL_ALIGNMENT_CENTER,rect.size.x,px,maxi(1,roundi(_dp)),Color(_ink,.55))
    draw_string(font,p.round(),label,HORIZONTAL_ALIGNMENT_CENTER,rect.size.x,px,contrast)

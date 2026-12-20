# SPDX-License-Identifier: GPL-3.0-only
extends Control
## Screen-space controls stay legible at every canvas scale.
const Tokens=preload("res://scripts/start_visual_tokens.gd")
signal command(action:String)
var title:=Label.new()
var info:=Label.new()
var hint:=Label.new()
var empty:=Label.new()
var open:=Button.new()
var _row:=HBoxContainer.new()
var _tools:=HBoxContainer.new()
var _buttons:Dictionary={}
var _dp:=1.
var _english:=false

func _init() -> void:
    name="OverviewControls"
    visible=false
    mouse_filter=MOUSE_FILTER_IGNORE
    _row.mouse_filter=MOUSE_FILTER_IGNORE
    _tools.mouse_filter=MOUSE_FILTER_IGNORE
    add_child(_row)
    for item in [title,info,hint,empty]:
        item.mouse_filter=MOUSE_FILTER_IGNORE
        item.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        item.add_theme_font_override("font",Tokens.emphasis_font() if item in [title,empty] else Tokens.body_font())
        item.add_theme_color_override("font_color",Color("f4f8ff") if item in [title,empty] else Color("c5d3e3"))
        item.add_theme_color_override("font_shadow_color",Color(0.,0.,0.,.6))
        item.add_theme_constant_override("shadow_offset_y",1)
        if item in [title,info]:_row.add_child(item)
        else:add_child(item)
    info.size_flags_horizontal=SIZE_EXPAND_FILL
    info.clip_text=true
    hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    empty.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    _row.add_child(_tools)
    for key in ["out","fit","in","back","start"]:
        var b:=open if key=="start" else Button.new()
        b.name="Overview"+key.capitalize()
        b.focus_mode=FOCUS_NONE
        b.mouse_default_cursor_shape=CURSOR_POINTING_HAND
        b.add_theme_font_override("font",Tokens.emphasis_font())
        b.pressed.connect(command.emit.bind(key))
        if key=="start":add_child(b)
        else:_tools.add_child(b)
        _buttons[key]=b

func setup(dp:float,english:bool) -> void:
    _dp=dp
    _english=english
    title.text="Overview" if english else "窗口概览"
    empty.text="No open windows" if english else "还没有打开的窗口"
    hint.text=("Drag to tile or place freely    ·    Click empty space to move there    ·    Scroll to zoom" if english
        else "靠近窗口吸附平铺     ·     拖到空地独立摆放     ·     点空地前往     ·     滚轮缩放")
    for item in [title,info,hint,empty]:
        item.add_theme_font_size_override("font_size",roundi((21 if item in [title,empty] else 14)*dp))
    _row.add_theme_constant_override("separation",roundi(16*dp))
    _tools.add_theme_constant_override("separation",roundi(3*dp))
    var labels:=["−","100%","+","Back" if english else "返回","Open Start" if english else "打开开始菜单"]
    var tips:=["Zoom out","Fit all    Home","Zoom in","Return    Esc","Start    Super"] if english else ["缩小","显示全部    Home","放大","返回    Esc","开始    Super"]
    for i in _buttons.size():
        var key:String=_buttons.keys()[i]
        var b:Button=_buttons[key]
        b.text=labels[i]
        b.tooltip_text=tips[i]
        b.accessibility_name=tips[i]
        b.custom_minimum_size=Vector2(68 if key in ["back","fit"] else 38,36)*dp
        b.add_theme_font_size_override("font_size",roundi((19 if key in ["out","in"] else 14)*dp))
        for state in ["normal","pressed","hover","focus"]:
            var style:=StyleBoxFlat.new()
            style.set_corner_radius_all(roundi(4*dp))
            style.set_border_width_all(1)
            style.border_color=Color(1.,1.,1.,.16)
            style.bg_color=Color("253140") if key=="start" else Color("16202dee")
            if state=="hover":style.bg_color=Color("35495c")
            if state=="pressed":style.bg_color=Color("435a6c")
            style.content_margin_left=(16 if key=="start" else 6)*dp
            style.content_margin_right=style.content_margin_left
            b.add_theme_stylebox_override(state,style)
            b.add_theme_color_override("font_"+state+"_color" if state!="normal" else "font_color",Color("edf6ff"))

func refresh(count:int,rows:int,zoom:float) -> void:
    var dp:=_dp
    var inset:=roundf(minf(size.x*.04,32*dp))
    _row.position=Vector2(inset,16*dp)
    _row.size=Vector2(size.x-2*inset,38*dp)
    title.visible=size.x>=400*dp
    info.text=("%d window%s   /   %d group%s"%[count,"s" if count!=1 else "",rows,"s" if rows!=1 else ""] if _english
        else "%d 个窗口   /   %d 组"%[count,rows]) if count else ""
    _buttons.fit.text="<1%" if zoom<.01 else "%d%%"%roundi(zoom*100)
    for key in ["in","out","fit"]:_buttons[key].visible=count>0
    empty.visible=count==0
    open.visible=count==0
    if count==0:
        empty.position=Vector2(0.,size.y*.5-48*dp)
        empty.size=Vector2(size.x,36*dp)
        open.reset_size()
        open.position=Vector2((size.x-open.size.x)*.5,size.y*.5+10*dp).round()
    hint.visible=count>0 and size.x>=hint.get_minimum_size().x+2*inset and size.y>360*dp
    hint.position=Vector2(0.,size.y-48*dp)
    hint.size=Vector2(size.x,28*dp)

func hit(at:Vector2) -> bool:
    for b:Button in _buttons.values():
        if b.is_visible_in_tree() and b.get_global_rect().has_point(at):return true
    return false

# FVPROV1 5247 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI5NzU3NDRmMTQxMTQwMGQ5MTdhMGY4NDVlMWViMTc1NWQ1MTE0YzkzMWJjNDkxNjVjOTAwNmUwZDhmM2I2MmI0IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3Bfb3ZlcnZpZXdfYmFyLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiNjgxMTU5YzBjMjMwY2VlYTMyY2RiZDRhOGI5NWMxMGM0ZjhlNTY5NjBlMzQ2M2Q1MDZmOWFmYjk0NTYxNGQ3MWU3YjgzMzk2MDg4NmRkOTk2YTcwYmZhOTE3YmM4YmNkOWU5YmY4NDViNDdhMDlhMWM0YjNmOTA4ZmY4ZGM5MDQifV19XQ== FVPROV1-END

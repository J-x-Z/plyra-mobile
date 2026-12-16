# SPDX-License-Identifier: GPL-3.0-only
extends Panel
## Floating navigation lens. The real Button remains the focus and input owner.
const Lens=preload("res://shaders/chrome_lens.gdshader")
const Icons=preload("res://scripts/desktop_icons.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
var panel:=ColorRect.new()
var lens:=ShaderMaterial.new()
var dp:=1.0
var motion:=true
var radius:=float(Tokens.BAR_RADIUS)
var _response: Tween
var _energy:=0.0

func _init() -> void:
    mouse_filter=MOUSE_FILTER_IGNORE
    lens.shader=Lens
    panel.material=lens
    panel.mouse_filter=MOUSE_FILTER_IGNORE
    panel.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    add_child(panel)
    resized.connect(_layout)

func style(scale_factor: float,preferences: Dictionary,curve:float=Tokens.BAR_RADIUS) -> void:
    dp=scale_factor;radius=curve;motion=not preferences.reduce_motion
    panel.visible=not preferences.reduce_transparency
    var shadow:=StyleBoxFlat.new()
    shadow.set_corner_radius_all(roundi(dp*radius))
    shadow.shadow_size=roundi(dp*11);shadow.shadow_color=Color(0,0,.035,.22)
    shadow.shadow_offset=Vector2(0,3)*dp
    shadow.bg_color=Color.TRANSPARENT if panel.visible else Color("202538")
    add_theme_stylebox_override("panel",shadow)
    lens.set_shader_parameter("radius",radius)
    lens.set_shader_parameter("density",dp)
    _layout()

func _layout() -> void:
    lens.set_shader_parameter("extent",size/dp)
    pivot_offset=size*.5

func set_sweep(progress: float) -> void:
    if motion: lens.set_shader_parameter("sweep",progress)

func _light(value: float) -> void:
    _energy=value
    lens.set_shader_parameter("energy",value)

func _press(button: BaseButton,value: bool) -> void:
    if not is_instance_valid(button) or not is_inside_tree(): return
    if _response!=null and _response.is_valid(): _response.kill()
    if value:
        var point:=button.position+button.size*.5
        var cursor:=get_local_mouse_position()
        if Rect2(Vector2.ZERO,size).has_point(cursor): point=cursor
        lens.set_shader_parameter("origin",point/size.max(Vector2.ONE))
    if not motion:
        _light(1.0 if value else 0.0);scale=Vector2.ONE;return
    _response=create_tween().set_parallel(true)
    var duration:=.09 if value else .3
    _response.tween_method(_light,_energy,1.0 if value else 0.0,duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
    _response.tween_property(self,"scale",Vector2.ONE*(.969 if value else 1.0),duration).set_trans(Tween.TRANS_CUBIC if value else Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func add_button(identity: String,key: String,title: String,callback: Callable) -> Button:
    var button:=Button.new()
    button.name=identity;button.accessibility_name=title;button.tooltip_text=title
    button.set_meta("liquid_symbol",key)
    button.add_theme_font_override("font",Tokens.emphasis_font())
    button.pressed.connect(callback)
    button.button_down.connect(_press.bind(button,true));button.button_up.connect(_press.bind(button,false))
    add_child(button)
    update_button(button,dp)
    return button

static func update_button(button: Button,density: float) -> void:
    var key:=str(button.get_meta("liquid_symbol",""))
    if not key.is_empty(): button.icon=Icons.symbol(key,roundi(21*density))
    button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER if button.text.is_empty() else HORIZONTAL_ALIGNMENT_LEFT
    button.add_theme_font_size_override("font_size",roundi(16*density))
    button.add_theme_constant_override("h_separation",roundi(7*density))
    for state in ["normal","hover","pressed","focus","disabled","hover_pressed"]:
        var style:=StyleBoxFlat.new()
        style.bg_color=Color(1,1,1,.12 if state in ["pressed","hover_pressed"] else (.06 if state=="hover" else 0.0))
        style.set_corner_radius_all(roundi(density*Tokens.BAR_RADIUS))
        style.set_content_margin_all(0)
        if state=="focus":
            style.set_border_width_all(maxi(1,roundi(2*density)));style.border_color=Color(1,1,1,.66)
        button.add_theme_stylebox_override(state,style)
    for state in ["font_color","font_pressed_color","font_hover_color","font_focus_color","icon_normal_color","icon_pressed_color","icon_focus_color","icon_hover_color"]:
        button.add_theme_color_override(state,Color.WHITE)
    button.focus_mode=FOCUS_ALL

# FVPROV1 4363 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkNmIyMjllYTY2MzM2NjdhNDcyMWZlZmY3MWM3NTNhNDEwMzMyZGZhMTU4YzYyODk2YWNkMWQ1MDk5MWQzZGNhIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2xpcXVpZF9iYXIuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI1NGZlZmI1NjI3MDNmNDNlNWI3MTExMjZjYjE0OTUyNTUxODJiM2M3M2ZlYWYzNmVhZDUzZWE3ZjgyOTg4ODkxYTY5OTg1MjQzYjI0ODEwMGJjNTFmZjc4MjVkNDUyYTU5MzlkZjE3M2YxZjhkZjZmZWExYWNiNjIyYzgwYzIwNyJ9XX1d FVPROV1-END

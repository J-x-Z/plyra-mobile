# SPDX-License-Identifier: GPL-3.0-only
extends ColorRect
## A local, input-transparent highlight. No backbuffer capture, timer or
## shader cost on idle buttons. Button bounds never change while pressed.
const Glow=preload("res://shaders/phone_feedback.gdshader")
const ID:="PressLight"
var _motion:Tween
var _quiet:=false
var _origin:=Vector2.ZERO
var _energy:=0.0
var _phase:=0.0
var _radius:=0.0
var _down:=false

static func attach(button:Button,radius:float,quiet:bool) -> void:
    var light:=button.get_node_or_null(ID)
    if light==null:
        light=new()
        light.name=ID
        button.add_child(light,false,Node.INTERNAL_MODE_BACK)
        light.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
        button.gui_input.connect(light._contact)
        button.button_down.connect(light._press)
        button.button_up.connect(light._release)
        button.visibility_changed.connect(light._reset)
    light._radius=radius
    light._quiet=quiet
    if quiet:light._reset()

func _init() -> void:
    color=Color.WHITE
    hide()
    mouse_filter=MOUSE_FILTER_IGNORE
    focus_mode=FOCUS_NONE
    resized.connect(_geometry)

func _contact(event:InputEvent) -> void:
    if event.get_meta("plyra_gui_retirement",false) or (event is InputEventMouseButton and event.canceled):
        _reset()
        return
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
        _origin=event.position
        if visible:_geometry()
    elif event is InputEventMouseMotion and _down and not _quiet:
        _origin=event.position
        _geometry()
    elif event is InputEventKey:_origin=size*.5

func _geometry() -> void:
    if not visible or material==null:return
    material.set_shader_parameter("extent",size)
    material.set_shader_parameter("radius",_radius)
    material.set_shader_parameter("origin",_origin.clamp(Vector2.ZERO,size))

func _paint(t:float,start:float,phase:float,leaving:bool) -> void:
    _energy=lerpf(start,0.0 if leaving else 1.0,t)
    _phase=lerpf(phase,1.0 if leaving else .6,t)
    material.set_shader_parameter("energy",_energy)
    material.set_shader_parameter("wave",_phase)

func _stop() -> void:
    if _motion!=null and _motion.is_valid():_motion.kill()
    _motion=null

func _reset() -> void:
    _stop()
    _energy=0.0
    _phase=0.0
    _down=false
    hide()

func _press() -> void:
    if _quiet or not get_parent().is_visible_in_tree():return
    _stop()
    _down=true
    if material==null:
        material=ShaderMaterial.new()
        material.shader=Glow
    if _origin==Vector2.ZERO:_origin=size*.5
    show()
    _geometry()
    _paint(0.0,maxf(.44,_energy),0,false)
    _motion=create_tween()
    _motion.tween_method(_paint.bind(_energy,0.0,false),0.0,1.0,.19).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _release() -> void:
    if not _down or not visible:return
    _down=false
    _stop()
    _motion=create_tween()
    _motion.tween_method(_paint.bind(maxf(.76,_energy),_phase,true),0.0,1.0,.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
    _motion.finished.connect(_reset)

# FVPROV1 3120 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIzOWYwMWYxNjZhNWE2NjkyNDRmNTIyNGM4OGNkZjkyZWJmNjY4ODUxODliNGYwYzU5MTE3OGZmM2ZmYjQ1ZWNjIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3Bob25lX2ZlZWRiYWNrLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiYjllYWE3M2VmMjMyMjI2ODA2NTFiNTg0ZDI5MzcxMzYyNDhmMWI3YWMxM2M0MmM4NGVmZGY4MmUyZmRkMmVlN2EwYjc0ZWIzYWYzZTRiYjYyZDk1MjMyNzc5OTE3OWExZDg0NWYzNTgxYmFjOGZmMmMxMjFiMGEyOGYxMDQ2MDgifV19XQ== FVPROV1-END

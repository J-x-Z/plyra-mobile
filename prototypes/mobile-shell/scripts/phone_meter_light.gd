# SPDX-License-Identifier: GPL-3.0-only
extends ColorRect
## A non-interactive coating for a native slider, a level or the size selector.
## Reuse the control's owner, layout and value. Only a gesture, reveal or a
## committed change starts a finite sweep. A static rail owns no process loop.
const ShaderSource=preload("res://shaders/phone_meter.gdshader")
const ID:="MeterLight"
enum {NATIVE,GAUGE,SYSTEM,STEPS}
var _kind:=0
var _dp:=1.0
var _quiet:=false
var _amount:=-1.0
var _cache:Array=[]
var _sweep:Tween
var _down:=false

static func attach(widget:Control,kind:int,dp:float,dark:bool,quiet:bool) -> void:
    var layer:=widget.get_node_or_null(ID)
    if layer==null:
        layer=new()
        layer.name=ID
        layer._kind=kind
        layer.show_behind_parent=kind==GAUGE
        widget.add_child(layer,false,Node.INTERNAL_MODE_BACK)
        layer.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
        widget.draw.connect(layer._sync)
        widget.gui_input.connect(layer._contact)
        widget.visibility_changed.connect(layer._show)
    layer._dp=dp
    layer._quiet=quiet
    layer.material.set_shader_parameter("gauge",kind==GAUGE)
    if kind==GAUGE:layer.material.set_shader_parameter("sound",widget.kind in ["volume","glass_blur"])
    layer.material.set_shader_parameter("night",dark)
    layer.material.set_shader_parameter("density",dp)
    layer._sync()
    if quiet:layer._stop()
    elif layer.is_visible_in_tree() and layer._sweep==null:layer._show()

func _init() -> void:
    mouse_filter=MOUSE_FILTER_IGNORE
    focus_mode=FOCUS_NONE
    color=Color.WHITE
    material=ShaderMaterial.new()
    material.shader=ShaderSource
    resized.connect(_sync)

func _sync() -> void:
    var target:=get_parent() as Control
    if target==null or size.x<1 or size.y<1:return
    var extent:=size/_dp
    var limit:=Vector2(0,extent.x)
    var fraction:=0.0
    var inactive:=false
    match _kind:
        NATIVE:
            fraction=target.ratio
            inactive=not target.editable
            var half:float=target.get_theme_icon("grabber").get_width()*.5/_dp
            limit=Vector2(half,extent.x-half)
        STEPS:
            var edge:float=target.inset(extent.x)
            limit=Vector2(edge,extent.x-edge)
            fraction=float(target.pending)/(target.stops.size()-1)
            inactive=target.disabled
        GAUGE,SYSTEM:
            inactive=target.disabled
            fraction=float(target.preview)*.01
            if _kind==SYSTEM:limit=Vector2(48,extent.x-14)
    if _cache!=[extent,limit,inactive]:
        _cache=[extent,limit,inactive]
        material.set_shader_parameter("extent",extent)
        material.set_shader_parameter("limits",limit)
        material.set_shader_parameter("inactive",inactive)
    if is_equal_approx(_amount,fraction):return
    var changed:=_amount>=0.0
    _amount=fraction
    material.set_shader_parameter("value",fraction)
    if changed and not _quiet and not _down and not inactive and is_visible_in_tree():_play(false)

func _contact(event:InputEvent) -> void:
    if event.get_meta("plyra_gui_retirement",false) or (event is InputEventMouseButton and event.canceled):
        _stop()
        return
    if _quiet or not is_visible_in_tree() or (_cache.size()==3 and _cache[2]):return
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        _down=event.pressed
        _play(_down)

func _paint(t:float,held:bool,start:float) -> void:
    var pulse:=lerpf(start,1.0 if held else 0.0,smoothstep(0.0,.46 if held else .96,t))
    material.set_shader_parameter("pulse",pulse)
    material.set_shader_parameter("head",lerpf(-.26,1.28,1.0-pow(1.0-t,1.54)))

func _show() -> void:
    _stop()
    if not _quiet and is_visible_in_tree():_play(false)

func _stop() -> void:
    if _sweep!=null and _sweep.is_valid():_sweep.kill()
    _sweep=null
    _down=false
    material.set_shader_parameter("head",1.5)
    material.set_shader_parameter("pulse",0.0)

func _play(held:bool) -> void:
    if _sweep!=null and _sweep.is_valid():_sweep.kill()
    var start:=.36 if held else maxf(.42,float(material.get_shader_parameter("pulse")))
    _sweep=create_tween()
    _sweep.tween_method(_paint.bind(held,start),0.0,1.0,.42 if held else .66)

# FVPROV1 4261 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI0MDlmMTkwYTQ2MWUyMjY1YTcxZmY3MDFiOTc0NjljOWRhOTNlMDUxMjc3Y2Y0OWI3ZTFlYmVjMDliMWFhNzRkIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3Bob25lX21ldGVyX2xpZ2h0LmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiOWU3NDU4OGRhMThiMmFkNTUzMDVjZDEyODc5MDQyMmY3OTRlN2E4MzE2NGIzMWVjMjdmYmJkMTYzNTkwMGY2ZGE0NWEwODM2YjYxYTExNWIxMmE2ZjY2N2ZlY2YyNTE3NDg3YjMzNDYxYzdhZmNkMjc1ODI1MDU0MDBiODc4MDYifV19XQ== FVPROV1-END

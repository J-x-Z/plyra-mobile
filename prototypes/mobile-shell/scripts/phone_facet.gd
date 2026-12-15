# SPDX-License-Identifier: GPL-3.0-only
extends Node2D
## Non-layout decoration. A Node2D isolates the coating from Container child
## measurement and tab order. Insets, hit regions and focus remain native.
const Source=preload("res://shaders/phone_facet.gdshader")
const ID:="Facet"
const COOL:=Color("a7e2cf")
const DAY:=Color("146353")
var plate:=ColorRect.new()
var _dp:=1.0
var _active:=false
var _quiet:=false
var _sweep:Tween

static func paint(widget:Control,dp:float,dark:bool,opaque:bool,quiet:bool,active:=false,cut:=9.0,depth:=.72,tint:=Color.TRANSPARENT) -> void:
    var layer:=widget.get_node_or_null(ID)
    if layer==null:
        layer=new()
        layer.name=ID
        widget.add_child(layer,false,Node.INTERNAL_MODE_BACK)
        widget.resized.connect(layer._geometry)
        layer.visibility_changed.connect(layer._reveal)
    var animate:bool=layer._active!=active or layer._quiet!=quiet
    layer._quiet=quiet
    layer._active=active
    layer._dp=dp
    var surface:ShaderMaterial=layer.plate.material
    surface.set_shader_parameter("dp",dp)
    surface.set_shader_parameter("active",active)
    surface.set_shader_parameter("solid",opaque)
    surface.set_shader_parameter("night",dark)
    surface.set_shader_parameter("cut",cut)
    surface.set_shader_parameter("depth",depth)
    surface.set_shader_parameter("accent",(COOL if dark else DAY) if tint.a==0. else tint)
    layer._geometry()
    if animate:layer._reveal()

func _init() -> void:
    show_behind_parent=true
    plate.material=ShaderMaterial.new()
    plate.material.shader=Source
    plate.mouse_filter=Control.MOUSE_FILTER_IGNORE
    plate.focus_mode=Control.FOCUS_NONE
    add_child(plate)

func _ready() -> void:
    _reveal()

func _geometry() -> void:
    if get_parent()==null:return
    plate.size=get_parent().size
    plate.material.set_shader_parameter("extent",plate.size/_dp)

func _phase(value:float) -> void:
    plate.material.set_shader_parameter("glint",value)

func _reveal() -> void:
    if _sweep!=null and _sweep.is_valid():_sweep.kill()
    _sweep=null
    _phase(2.)
    if not _active or _quiet or not is_visible_in_tree():return
    _sweep=create_tween().set_loops()
    _sweep.tween_method(_phase,-.42,1.67,1.68).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
    _sweep.tween_interval(3.72)

# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Keep expensive scene passes below the budget measured on the high-density
## Wayland handset. Canvas controls and the input coordinate space stay native.
## Resize only with the output. Reallocating targets on touch causes a hitch.
const SCENE_PIXELS:=2000000.0
var _window:WeakRef
var _applied:=-1.0
var _previous_msaa:=Viewport.MSAA_DISABLED
var _yielded:=false

static func scene_scale(size:Vector2) -> float:
    if not size.is_finite() or minf(size.x,size.y)<960.0:return 1.0
    return clampf(sqrt(SCENE_PIXELS/(size.x*size.y)),.625,1.0)

func resize(window:Window,size:Vector2) -> void:
    if _yielded:return
    var factor:=scene_scale(size)
    if _window!=null:
        if _window.get_ref()!=window or not _unchanged(window):
            release()
            _yielded=true
            return
        if is_equal_approx(_applied,factor):return
    if factor>=1.0:
        release()
        return
    if _window==null:
        # A custom scale or upscaler belongs to the embedding application.
        if not is_equal_approx(window.scaling_3d_scale,1.0) or window.scaling_3d_mode!=Viewport.SCALING_3D_MODE_BILINEAR:return
        _window=weakref(window)
        _previous_msaa=window.msaa_3d
        # The transparent tile geometry already has analytic edge coverage.
        window.msaa_3d=Viewport.MSAA_DISABLED
    window.scaling_3d_scale=factor
    _applied=factor

# The window lens and settings controls are absent from Home. On the phone
# their first Vulkan pipeline compile can consume a whole animation frame.
# Render tiny samples once without copying the phone display or a live app.
func prepare_materials(parent:Node,solid:bool,field:String="") -> void:
    var stage:=SubViewport.new()
    stage.name="FirstWindowMaterials"
    stage.size=Vector2i(96,64)
    # Compile the other field shader before the first swipe between previews.
    # Reuse the same one-shot target. No second simulation or live sky is kept.
    stage.disable_3d=field not in ["ink","veil"]
    if not stage.disable_3d:
        stage.own_world_3d=true
        var camera:=Camera3D.new()
        var world:=Environment.new()
        var sky:=Sky.new()
        var material:=ShaderMaterial.new()
        material.shader=preload("res://shaders/ink.gdshader") if field=="veil" else preload("res://shaders/veil.gdshader")
        sky.radiance_size=Sky.RADIANCE_SIZE_32
        sky.process_mode=Sky.PROCESS_MODE_INCREMENTAL
        sky.sky_material=material
        world.sky=sky
        world.background_mode=Environment.BG_SKY
        world.tonemap_mode=Environment.TONE_MAPPER_ACES
        camera.environment=world
        stage.add_child(camera)
        camera.current=true
    stage.gui_disable_input=true
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE
    parent.add_child(stage)
    var shaders:Array[Shader]=[
        preload("res://shaders/phone_facet.gdshader"),
        preload("res://shaders/phone_feedback.gdshader"),
        preload("res://shaders/phone_meter.gdshader"),
        preload("res://shaders/assistantproof.gdshader"),
        preload("res://shaders/wallpaper_swatch.gdshader")]
    if not solid:shaders.append(preload("res://shaders/ui_acrylic.gdshader"))
    for i in shaders.size():
        var sample:=ColorRect.new()
        sample.size=Vector2(32,32)
        sample.position=Vector2(i%3,floorf(i/3.))*32
        var ink:=ShaderMaterial.new()
        ink.shader=shaders[i]
        ink.set_shader_parameter("surface_size" if shaders[i]==preload("res://shaders/ui_acrylic.gdshader") else "extent",sample.size)
        sample.material=ink
        stage.add_child(sample)
    RenderingServer.frame_post_draw.connect(stage.queue_free,CONNECT_ONE_SHOT)

func _unchanged(window:Window) -> bool:
    return is_equal_approx(window.scaling_3d_scale,_applied) and window.msaa_3d==Viewport.MSAA_DISABLED and window.scaling_3d_mode==Viewport.SCALING_3D_MODE_BILINEAR

func release() -> void:
    if _window==null:return
    var window:Window=_window.get_ref()
    if is_instance_valid(window) and _unchanged(window):
        window.scaling_3d_scale=1.0
        window.msaa_3d=_previous_msaa
    _window=null
    _applied=-1.0

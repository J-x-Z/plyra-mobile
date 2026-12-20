# SPDX-License-Identifier: GPL-3.0-only
extends Node3D
## A real 1.55-unit cube. The shell owns its pose and touch interaction.
## high = adjustable screen sample; low = no screen copy/blur; reduced = opaque.
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Geometry = preload("res://scripts/geometry.gd")
const GlassShader = preload("res://shaders/liquid_glass.gdshader")
const FastShader = preload("res://shaders/glass_economy.gdshader")
const TileIcon = preload("res://scripts/tile_icon.gd")
const SIDE := 1.55
const ICONS := {"notes":"≡", "chat":"···", "settings":"⚙", "files":"▱", "terminal":">_", "browser":"◎"}
static var _cubes: Dictionary = {}
var app_id := ""
var title := ""
var index := 0
var quality := "high"
var glass_transparency := 65.0
var glass_blur := 10.0
var glass_tint := "#ffffff"
var body: MeshInstance3D
var title_label: Label3D
var icon_label: Label3D
var icon_mesh: MeshInstance3D
var _icon_material: StandardMaterial3D
var _icon_outline: MultiMeshInstance3D
var _icon_outline_material: StandardMaterial3D
var _glass: ShaderMaterial
var _pressed:=false
var _energy:=0.0
var _lit_at:=Vector2(.5,.5)
var _reduced_motion:=false
var _photo:=false
var _light_photo:=false
var _lifted:=false
var _low: StandardMaterial3D
var _reduced: StandardMaterial3D
var _economy: ShaderMaterial
var _using_face:=false
var _pulse:=0.0
var _turn_side:=0.0
var _motion := Vector2.ZERO
var _inertia := Vector2.ZERO

func setup(id: String, caption: String, slot: int, canvas_face:=false) -> void:
    app_id = id
    title = caption
    index = slot
    set_meta("app_id", id)
    set_meta("index", slot)
    add_to_group("glass_tile")
    if body != null:
        set_pressed(false)
        if _using_face: return
        title_label.text = caption
        icon_label.text = ICONS.get(id, "◇")
        icon_mesh.mesh=TileIcon.mesh(id)
        return
    body = MeshInstance3D.new()
    body.name = "GlassBody"
    set_stack_contact(0)
    body.scale = Vector3.ONE * SIDE
    body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(body)
    _glass = ShaderMaterial.new()
    _glass.shader = GlassShader
    _glass.set_shader_parameter("press_feedback",1.0 if _pressed else 0.0)
    _using_face=canvas_face
    if _using_face:
        _economy=ShaderMaterial.new()
        _economy.shader=FastShader
    else:
        _build_legacy_materials()
    var hit := StaticBody3D.new()
    hit.name = "HitBody"
    hit.collision_layer = 1
    hit.collision_mask = 0
    hit.set_meta("app_id", id)
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = Vector3.ONE * SIDE
    collision.shape = shape
    hit.add_child(collision)
    add_child(hit)
    if not _using_face: _build_spatial_caption(id,caption)
    set_glass_tint(glass_tint)
    set_glass_preferences(glass_transparency,glass_blur)
    set_quality(quality)
    set_process(false)

func _build_legacy_materials() -> void:
    _low=StandardMaterial3D.new()
    _low.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    _low.albedo_color = Color(1, 1, 1, .042875)
    _low.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    _low.roughness = 0.12
    _low.metallic = 0.0
    _low.cull_mode = BaseMaterial3D.CULL_BACK
    _low.no_depth_test = false
    _reduced = StandardMaterial3D.new()
    _reduced.albedo_color = Color.WHITE
    _reduced.roughness = 0.23
    _reduced.metallic = 0.28

func _build_spatial_caption(id: String,caption: String) -> void:
    # Both pieces of text hug the perimeter, leaving the central sight line open.
    title_label = _label(caption, 30, Vector3(0, -0.57, 0.80), 0.0045)
    title_label.name = "Caption"
    title_label.modulate = Color("e9f5ef")
    icon_label = _label(ICONS.get(id, "◇"), 35, Vector3(-0.53, 0.53, 0.805), 0.0043)
    icon_label.name = "Icon"
    icon_label.modulate = Color(0.90, 0.97, 0.94, 0.76)
    icon_label.visible=false
    icon_mesh=MeshInstance3D.new();icon_mesh.name="VectorIcon";icon_mesh.mesh=TileIcon.mesh(id)
    icon_mesh.position=Vector3(-.52,.50,.805);icon_mesh.scale=Vector3.ONE*.33
    icon_mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    _icon_material=StandardMaterial3D.new();_icon_material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    _icon_material.render_priority=2
    _icon_material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA;_icon_material.cull_mode=BaseMaterial3D.CULL_DISABLED
    icon_mesh.material_override=_icon_material;add_child(icon_mesh)
    # One instanced contour follows the existing vector mesh, not the glass.
    # Keep bright symbols legible where clear glass crosses bright wallpaper.
    _icon_outline=MultiMeshInstance3D.new();_icon_outline.name="IconContrastContour"
    _icon_outline.multimesh=MultiMesh.new();_icon_outline.multimesh.transform_format=MultiMesh.TRANSFORM_3D
    _icon_outline.multimesh.mesh=icon_mesh.mesh;_icon_outline.multimesh.instance_count=8
    _icon_outline_material=StandardMaterial3D.new();_icon_outline_material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    _icon_outline_material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
    _icon_outline_material.cull_mode=BaseMaterial3D.CULL_DISABLED;_icon_outline_material.render_priority=1
    _icon_outline.material_override=_icon_outline_material;_icon_outline.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(_icon_outline);set_icon_tint(icon_label.modulate)

func set_stack_contact(mask: int) -> void:
    if body == null or mask < 0 or mask > 15: return
    if not _cubes.has(mask): _cubes[mask] = Geometry.bevelled_cube(mask)
    body.mesh = _cubes[mask]

func set_glass_preferences(transmission: Variant,blur: Variant) -> bool:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return false
    for value in [transmission,blur]:
        if not (value is int or value is float) or not is_finite(float(value)) or float(value)<0 or float(value)>100 or float(value)!=floor(float(value)): return false
    glass_transparency=float(transmission);glass_blur=float(blur)
    if _glass!=null:
        _glass.set_shader_parameter("transparency",glass_transparency*.01)
        _glass.set_shader_parameter("blur_amount",glass_blur*.01)
    if _economy!=null: _economy.set_shader_parameter("transmission",glass_transparency*.01)
    if _low!=null:
        var color:=Color(glass_tint)
        color.a=pow(1.0-glass_transparency*.01,3.0)
        _low.albedo_color=color
    return true

func set_glass_tint(value: Variant) -> bool:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id() or not value is String or value.length()!=7 or not value.begins_with("#"): return false
    for index in range(1,7):
        if not value[index] in "0123456789abcdef": return false
    var color:=Color(value)
    glass_tint=value
    if _glass!=null: _glass.set_shader_parameter("glass_tint",color)
    if _economy!=null: _economy.set_shader_parameter("tint",color)
    if _low!=null: _low.albedo_color=Color(color,pow(1.0-glass_transparency*.01,3.0))
    if _reduced!=null: _reduced.albedo_color=color
    return true

func _label(text: String, font_size: int, at: Vector3, pixels: float) -> Label3D:
    var label := Label3D.new()
    label.text = text
    label.font_size = font_size
    label.pixel_size = pixels
    label.position = at
    label.outline_size = 4
    label.outline_modulate = Color(0.03, 0.06, 0.07, 0.55)
    label.no_depth_test = false
    label.shaded = false
    label.render_priority = 2
    label.outline_render_priority = 1
    label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(label)
    return label

func set_motion(amount: Vector2, on_screen:bool=true) -> void:
    if not on_screen:
        if is_processing(): _settle_motion()
        return
    if amount.is_finite() and not _reduced_motion and quality=="high":
        _motion = amount.clamp(Vector2(-1, -1), Vector2.ONE)
        if _motion.length_squared() > 0.000001: set_process(true)

func set_lens(size_dp: Vector2,dp: float,reduced_motion: bool) -> void:
    set_motion_preference(reduced_motion)
    var curve:=Tokens.tile_radius(size_dp.y)
    _glass.set_shader_parameter("corner_radius",curve)
    if _economy!=null:
        _economy.set_shader_parameter("corner_radius",curve)
        _economy.set_shader_parameter("tile_size",size_dp)
        _economy.set_shader_parameter("density",dp)
    _glass.set_shader_parameter("tile_size",size_dp)
    _glass.set_shader_parameter("density",dp)


func turn(angle:float) -> void:
    # Rotate the solid around X. Normalize its projected YZ span so adjoining
    # cells never overlap. The grid anchor and physics owner stay in place.
    if not _using_face or not is_finite(angle):return
    var side:=signf(angle)
    if side!=_turn_side:
        _turn_side=side
        for optics in [_glass,_economy]:optics.set_shader_parameter("turn_side",side)
    var fit:=1.0/(absf(sin(angle))+absf(cos(angle)))
    var pose:=Basis(Vector3.RIGHT,angle).scaled(Vector3(1,fit,fit))
    body.basis=pose.scaled(Vector3.ONE*SIDE)

func set_motion_preference(quiet: bool) -> void:
    if quiet==_reduced_motion: return
    _reduced_motion=quiet
    if quiet: _settle_motion()

func _settle_motion() -> void:
    _energy=1.0 if _pressed else 0.0
    _inertia=Vector2.ZERO;_motion=Vector2.ZERO
    _glass.set_shader_parameter("motion",Vector2.ZERO)
    _glass.set_shader_parameter("press_feedback",_energy)
    if _economy!=null: _economy.set_shader_parameter("energy",_energy)
    set_process(false)

func set_illumination(phase: float) -> void:
    if quality!="high" or is_equal_approx(phase,_pulse): return
    _pulse=phase
    _glass.set_shader_parameter("gleam",phase)

func set_wallpaper_contrast(photo:bool,light:bool,plate:Texture2D=null) -> void:
    _photo=photo
    _light_photo=light
    if _glass!=null:
        _glass.set_shader_parameter("field_glass",plate!=null and not photo)
        _glass.set_shader_parameter("art_grain",null if photo else plate)

func wants_dark_ink(dark: bool) -> bool:
    var light:bool=not dark if quality=="reduced" else _photo and _light_photo
    return light and Color(glass_tint).get_luminance()>=.68


func illuminate(point: Vector2) -> void:
    if not point.is_finite(): return
    _lit_at=point.clamp(Vector2.ZERO,Vector2.ONE)
    _glass.set_shader_parameter("focus",_lit_at)

func reflect_pointer(value:Vector4) -> void:
    if not _using_face or _glass==null:return
    _glass.set_shader_parameter("pointer_light",value)
    _economy.set_shader_parameter("pointer_light",value)

func set_lifted(value: bool) -> void:
    if _lifted==value: return
    _lifted=value
    _glass.set_shader_parameter("lifted",1.0 if value else 0.0)
    _glass.render_priority=3 if value else 0
    if _economy!=null: _economy.render_priority=_glass.render_priority

func set_pressed(value: bool) -> void:
    # Shell owns the captured ticket. This is immediate visual acknowledgement
    # only: no pose, collision, input or application lifecycle changes.
    if _pressed==value: return
    _pressed=value
    if _glass!=null:
        if _reduced_motion: _energy=1.0 if value else 0.0
        else:
            if value: _energy=maxf(_energy,.34)
            set_process(true)
        _glass.set_shader_parameter("press_feedback",_energy)
        if _economy!=null and quality!="high": _economy.set_shader_parameter("energy",_energy)
func set_icon_tint(color: Color) -> void:
    if not is_instance_valid(icon_label): return
    icon_label.modulate=color
    if _icon_material!=null: _icon_material.albedo_color=color
    if _icon_outline_material!=null:
        var light:=color.get_luminance()>.5
        _icon_outline_material.albedo_color=Color(.015,.015,.015,.9) if light else Color(1,1,1,.8)

func set_icon_contour(width: float) -> void:
    if _icon_outline==null or not is_finite(width) or width<=0: return
    _icon_outline.multimesh.mesh=icon_mesh.mesh
    _icon_outline.position=icon_mesh.position-Vector3(0,0,.001)
    for i in range(8):
        var angle:=float(i)*TAU/8.0
        var offset:=Vector3(cos(angle),sin(angle),0)*width
        _icon_outline.multimesh.set_instance_transform(i,Transform3D(Basis.from_scale(icon_mesh.scale),offset))

func set_quality(mode: String,dark: bool=false) -> void:
    quality = "reduced" if mode in ["reduced", "reduce_transparency", "reduced_transparency", "opaque"] else ("low" if mode == "low" else "high")
    if body == null: return
    if quality!="high" and _inertia!=Vector2.ZERO:_settle_motion()
    if _economy!=null:
        _glass.set_shader_parameter("photo_mode",0 if not _photo else (1 if wants_dark_ink(dark) else -1))
        _economy.set_shader_parameter("photo",_photo)
        _economy.set_shader_parameter("solid",quality=="reduced")
        _economy.set_shader_parameter("light_face",wants_dark_ink(dark))
        body.material_override=_glass if quality=="high" else _economy
    else:
        body.material_override = _glass if quality == "high" else (_low if quality == "low" else _reduced)
    if _using_face: return
    icon_label.modulate.a = 0.96 if quality == "reduced" else 0.76
    set_icon_tint(icon_label.modulate)

func set_page_alpha(value:float) -> void:
    if not _using_face: return
    if body.material_override is ShaderMaterial:
        body.material_override.set_shader_parameter("page_alpha",value)
    if value>=1:
        # Reset both modes if an appearance change interrupted the transition.
        if _glass!=body.material_override: _glass.set_shader_parameter("page_alpha",1.0)
        if _economy!=body.material_override: _economy.set_shader_parameter("page_alpha",1.0)


func reset_pose() -> void:
    # Position belongs to the shell's carousel and is intentionally preserved.
    if _turn_side!=0:turn(0.0)
    set_pressed(false)
    rotation = Vector3.ZERO
    scale = Vector3.ONE
    _motion = Vector2.ZERO
    _inertia = Vector2.ZERO
    _energy=0.0
    set_lifted(false)
    if _glass != null:
        _glass.set_shader_parameter("motion",Vector2.ZERO)
        _glass.set_shader_parameter("press_feedback",0.0)
    set_process(false)

func _process(delta: float) -> void:
    if body == null or not visible: set_process(false);return
    var target:=1.0 if _pressed else 0.0
    if _energy!=target:
        _energy=lerpf(_energy,target,1.0-exp(-delta*(32.0 if _pressed else 15.0)))
        if _reduced_motion or absf(_energy-target)<.002: _energy=target
        _glass.set_shader_parameter("press_feedback",_energy)
        if _economy!=null and quality!="high": _economy.set_shader_parameter("energy",_energy)
    _inertia = _inertia.lerp(_motion, 1.0 - exp(-delta * 8.0))
    _motion *= exp(-delta * 5.0)
    if quality == "high": _glass.set_shader_parameter("motion", _inertia)
    if _energy==target and _motion.length_squared() + _inertia.length_squared() < 0.000001:
        _motion = Vector2.ZERO
        _inertia = Vector2.ZERO
        if _glass != null: _glass.set_shader_parameter("motion", Vector2.ZERO)
        set_process(false)

# FVPROV1 15022 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIyNjIzNjJkZjg3NTUyMGNlYjNmYTQ3MzAwZDUyYzYxMTNiYzc4MjY1NzE0NzllNzAyMjMwY2IzODY5Zjc1YzkwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2dsYXNzX3RpbGUuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI3NGY2MWIwMjBkOGFiNTdkNTI4MzcwYzFiYTZkNTIwNGQ0MGY1NzQ3NTA5ODQ2OGEwYTUyMjQ3Mzg2YjVkNjMzMjFjZmJlNTkzMzVhM2JjY2ZmYzBmZWFhMDIxZTJlMzJmZmI4MDU1MzRlOWY5NzI4NTdmNjNjMWY3NGJiZTcwZSJ9XX1d FVPROV1-END

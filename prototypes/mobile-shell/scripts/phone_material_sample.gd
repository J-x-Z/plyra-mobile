# SPDX-License-Identifier: GPL-3.0-only
extends "res://scripts/wallpaper_preview.gd"
## Share Home's sky and real glass mesh. The preview lives only on its own
## settings page. It cannot activate an app or capture a client's pixels.
const Glass=preload("res://scripts/glass_tile.gd")
var _sample:Glass
var _mark:TextureRect
var _settings:Dictionary={}
var _clock:=0.0
var _pulse:=0.0

func _init() -> void:
    super()
    name="GlassSample"
    row.hide()
    apply.hide()
    frame.accessibility_name="玻璃材质预览"

func reflect(prefs:Dictionary,unit:float) -> void:
    _settings={}
    for key in ["dark","quality","reduce_transparency","reduce_motion","glass_transparency","glass_blur","glass_tint"]:
        _settings[key]=prefs.get(key)
    sync(unit,prefs.get("reduce_motion",false),prefs.get("wallpaper","silk"),
        prefs.get("veil_qubits",Wallpaper.Field.MIN_QUBITS),prefs.get("dark",true))
    Metrics.minimum(frame,Vector2(0,144),_dp)
    _apply_sample()

func _visibility() -> void:
    super._visibility()
    if _sky==null:
        _sample=null
        _mark=null
        return
    if not is_instance_valid(_sample):
        var camera:=_viewport.get_camera_3d()
        camera.projection=Camera3D.PROJECTION_ORTHOGONAL
        camera.position=Vector3(0,0,9)
        camera.size=2.24
        _sample=Glass.new()
        _viewport.add_child(_sample)
        _sample.setup("settings","",0,true)
        _mark=TextureRect.new()
        _mark.mouse_filter=MOUSE_FILTER_IGNORE
        _mark.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        _mark.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        _viewport.add_child(_mark)
        _clock=0.0
        _pulse=0.0
    _layout()
    _apply_sample()

func _apply_sample() -> void:
    if not is_instance_valid(_sample) or _settings.is_empty():return
    _sample.set_glass_preferences(_settings.glass_transparency,_settings.glass_blur)
    _sample.set_glass_tint(_settings.glass_tint)
    _sample.set_wallpaper_contrast(shown.begins_with("photo:"),_sky.light_photo)
    _sample.set_motion_preference(_reduce)
    _sample.set_quality("reduced" if _settings.reduce_transparency else _settings.quality,_settings.dark)
    if _reduce:_pulse=0.0
    _pose()
    set_process(not _reduce)

func _layout() -> void:
    if not is_instance_valid(_viewport):return
    var extent:=frame.size.round().max(Vector2(2,2))
    mask.size=extent
    mask.position=Vector2.ZERO
    var px:=(extent*minf(1.0,720.0/extent.x)).round().max(Vector2(2,2))
    _viewport.size=Vector2i(px)
    _sky.set_view(px,0)
    _viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
    if not is_instance_valid(_sample):return
    var unit:=_dp*px.x/extent.x
    var side:=px.y*Glass.SIDE/2.24
    _sample.set_lens(Vector2.ONE*side/unit,unit,_reduce)
    _mark.size=Vector2.ONE*roundf(side*.35)
    _mark.texture=Icons.symbol("gear",roundi(_mark.size.x*1.5))
    _mark.position=((px-_mark.size)*.5).round()

func _pose() -> void:
    var turn:=0.0 if _reduce else sin(_clock*1.4)
    _sample.rotation=Vector3(-.046,.105*turn+.075*_pulse,0)
    _sample.scale=Vector3.ONE*(1.0-.064*_pulse)
    _sample.set_illumination(1.28*turn)
    _mark.modulate=Color("24242a") if _sample.wants_dark_ink(_settings.dark) else Color.WHITE
    _viewport.render_target_update_mode=SubViewport.UPDATE_ONCE

func _swipe(event:InputEvent) -> void:
    if not is_instance_valid(_sample):return
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        _sample.set_pressed(event.pressed and not event.canceled)
        _pulse=1.0 if event.pressed and not event.canceled and not _reduce else 0.0
        _pose()

func _process(delta:float) -> void:
    if _sky==null or not is_instance_valid(_sample) or not is_visible_in_tree() or not _motion_live():return
    _phase+=minf(delta,.1)
    if _phase<1.0/30.0:return
    _clock+=_phase
    _sky.advance(_phase,true,false)
    _phase=0
    _pose()

# FVPROV1 3959 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIzNGQ1OGU1ZTUyYjZjNGFmNTY1OTE0NTBiZjAzYmVmM2FlMTU5MjFjYTE1ZjFkYmI0NjIyMGIyYzk2ODEwMDgzIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3Bob25lX21hdGVyaWFsX3NhbXBsZS5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjdjNjBjMGQ5NTdkYTY4MzViODVkYjBlY2M3ZDVmYmE5MGI1NDBlYzMxODkzNzc0NWVkNGVmZWQ1M2I0NzA2ZGZhMmM1MGYxZGRiMzc2ZDAzYjkxMDM4ZTA5MDFhYzk4MmE5NTViMTZlNzNhMGQ1MzY0NmM0YTM5ZTI2NTU3NTBiIn1dfV0= FVPROV1-END

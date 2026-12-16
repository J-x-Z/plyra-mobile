# SPDX-License-Identifier: GPL-3.0-only
extends Panel
## A temporary glass outline between the tile and the application. It never
## reads the app's contents or owns focus. Only the outline changes aspect ratio.
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Acrylic=preload("res://scripts/ui_acrylic.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
var icon:=TextureRect.new()
var origin:=Rect2()
var destination:=Rect2()
var density:=1.0
var opening:=false
var _radius:=Tokens.TILE_RADIUS
var _reduced:=false
var _material: ShaderMaterial
var _opaque: StyleBoxFlat

func _init() -> void:
    name="ApplicationLens"
    mouse_filter=MOUSE_FILTER_IGNORE
    focus_mode=FOCUS_NONE
    icon.mouse_filter=MOUSE_FILTER_IGNORE
    icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    icon.texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    add_theme_stylebox_override("panel",StyleBoxFlat.new())
    add_child(icon)
    hide()

func prepare(rect:Rect2,screen:Vector2,app:String,key:String,art:Texture2D,dp:float,prefs:Dictionary,enter:bool) -> void:
    opening=enter
    density=dp
    origin=rect
    destination=Rect2(Vector2.ZERO,screen)
    _radius=minf(dp*Tokens.tile_radius(rect.size.y/dp),minf(rect.size.x,rect.size.y)*.20)
    _reduced=prefs.reduce_transparency
    var dark:bool=prefs.dark or app=="terminal"
    Acrylic.configure(self,dark,_reduced,_radius/dp,dp)
    _material=Acrylic.backdrop(self).material
    _opaque=get_theme_stylebox("panel")
    icon.texture=art if art!=null else (Icons.badge(key) if key.begins_with("external:") else Icons.app(app,dark))
    icon.visible=icon.texture!=null
    show()

# Plyra curve, normalized elapsed time. Velocity is 12t(1-t)^2, zero at
# both handoffs. Keep the steepest part away from the cold first frame.
static func response(t:float) -> float:
    var x:=clampf(t,0.0,1.0)
    return x*x*(6.0+x*(3.0*x-8.0))

func sample(fraction:float) -> void:
    var p:=clampf(fraction,0,1)
    size=origin.size.lerp(destination.size,p)
    position=origin.get_center().lerp(destination.get_center(),p)-size*.5
    var curvature:=_radius*(1.0-smoothstep(.67,1.0,p))
    if _reduced:
        _opaque.set_corner_radius_all(roundi(curvature))
    else:
        _material.set_shader_parameter("corner_radius",curvature)
    var edge:=clampf(minf(origin.size.x,origin.size.y)*.46,26*density,84*density)
    icon.size=Vector2.ONE*edge*lerpf(1.0,1.19,p)
    icon.position=(size-icon.size)*.5
    icon.modulate.a=1.0-smoothstep(.31,.79,p)
    modulate.a=smoothstep(0.0,.20,p)

func reset() -> void:
    hide()
    opening=false
    icon.texture=null
    if _material!=null: _material.set_shader_parameter("corner_radius",_radius)
    if _opaque!=null: _opaque.set_corner_radius_all(roundi(_radius))

# FVPROV1 2832 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI5MzFlYmRkN2ZmMTZiN2QxMmVjYzM3ZjFlOTY0OWM5ZTk1ZTQ2ZWM3MDdhYTJmZmYyZDYwMGFiOGVkMGNmN2RjIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2FwcGxpY2F0aW9uX2xlbnMuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiIxZTlkYzE5NjY1NjRlNWFmMGRjM2YxYmVmNjhjYjMyNGQ1ZmMwYmM0OTg3NWM2MWYxY2JiMzNiYmYyMjFiZjgwNTU2MjQyMTFkNGM0NmM3YTE0YTQ5YTJkZTFkODRiNjk0ZGQ0MDIyMjI0NjY3NjVhYTFlNDE5NmVjMjhhNGQwZCJ9XX1d FVPROV1-END

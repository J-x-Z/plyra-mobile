# SPDX-License-Identifier: GPL-3.0-only
extends SubViewport
## One private, on-demand HDR canvas per visible wallpaper. The sky reads its
## output directly. No screen capture, CPU readback or per-particle objects.
const Gallery=preload("res://scripts/aether/gallery.gd")
const API=Gallery.API
const DEVELOP=preload("res://shaders/aether/develop.gdshader")
const STROKES=preload("res://shaders/aether/strokes.gdshader")
const MAX_PIXELS:=1280.*720.
var particles:=MeshInstance2D.new()
var pen:=MultiMeshInstance2D.new()
var plate:=ColorRect.new()
var _points:=ShaderMaterial.new()
var _develop:=ShaderMaterial.new()
var _scene:=""
var _meta:Array
var _count:=0
var _pan:=0.
var _seconds:=0.
var _event:=0.
var _samples:=PackedVector4Array()
var _clock_check:=-1
var _zone_minutes:=0

func _init()->void:
    name="AetherVeilCanvas"
    gui_disable_input=true
    disable_3d=true
    world_2d=World2D.new()
    use_hdr_2d=true
    transparent_bg=true
    render_target_update_mode=SubViewport.UPDATE_DISABLED
    add_child(particles)
    particles.material=_points
    particles.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
    add_child(pen)
    pen.visible=false
    add_child(plate)
    _develop.shader=DEVELOP
    plate.material=_develop
    plate.mouse_filter=Control.MOUSE_FILTER_IGNORE

func _make_pen()->void:
    var mat:=ShaderMaterial.new()
    mat.shader=STROKES
    pen.material=mat
    var mesh:=QuadMesh.new()
    mesh.size=Vector2(2.,2.)
    var batch:=MultiMesh.new()
    batch.transform_format=MultiMesh.TRANSFORM_2D
    batch.use_custom_data=true
    batch.mesh=mesh
    pen.multimesh=batch

func configure(key:String,program:Shader)->void:
    _scene=key.trim_prefix("av_")
    _meta=Gallery.SPATIAL[key]
    _points.shader=program
    pen.visible=_scene=="sigil"
    if pen.visible and pen.multimesh==null:_make_pen()
    _count=0
    _samples.clear()

func _mesh(points:int)->void:
    # Each vertex uses its stable vertex index as the upstream photon seed.
    var positions:=PackedVector2Array()
    positions.resize(points)
    positions.fill(Vector2.ONE)
    var data:=[]
    data.resize(Mesh.ARRAY_MAX)
    data[Mesh.ARRAY_VERTEX]=positions
    var mesh:=ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS,data)
    mesh.custom_aabb=AABB(Vector3(-1.,-1.,-1.),Vector3(8194.,8194.,2.))
    particles.mesh=mesh
    _count=points

func set_view(view:Vector2,pan:float)->void:
    if view.x<=0 or view.y<=0:return
    var resolution:=Vector2i((view*minf(1.,sqrt(MAX_PIXELS/(view.x*view.y)))).round()).max(Vector2i(32,32))
    if _count>0 and resolution==size and is_equal_approx(pan,_pan):return
    var reflow:=resolution!=size or _count==0
    if reflow:
        size=resolution
        plate.size=Vector2(size)
        var density:=clampf(sqrt(float(size.x*size.y)/2073600.),.24,.68)
        var n:=roundi(float(_meta[0])*density)
        if n!=_count:_mesh(n)
    _pan=pan
    if not _samples.is_empty():_paint(reflow)

func civil_seconds()->float:
    # Keep timezone offsets, including non-whole hours, out of animation time.
    var epoch:=Time.get_unix_time_from_system()
    var minute:=floori(epoch/60.)
    if minute!=_clock_check:
        _clock_check=minute
        _zone_minutes=Time.get_time_zone_from_system().bias
    return fposmod(epoch+60.*_zone_minutes,3600.)

func sample(seconds:float,hour:float=-1.)->void:
    _seconds=seconds+float(_meta[1])
    _samples=API.sample_frame(_scene,_seconds)
    if _samples.size()!=20:return
    _event=0. if pen.visible else API.time_effect(hour)
    if _count>0:_paint(true)

func _paint(update_strokes:bool)->void:
    var density:=float(_count)/float(_meta[0])
    var canvas:=Vector4(size.x,size.y,API.KEYS.find(_scene),0.)
    var view:=Vector4(-_pan*.82,0.,1.,_meta[3])
    var tune:=Vector4(1./density,density,_meta[2],_event)
    for mat:ShaderMaterial in [_points,_develop]:
        mat.set_shader_parameter(&"av_canvas",canvas)
        mat.set_shader_parameter(&"av_view",view)
        mat.set_shader_parameter(&"av_tune",tune)
        mat.set_shader_parameter(&"veil_field",_samples)
    if pen.visible and update_strokes:
        var lines:PackedFloat32Array=ClassDB.class_call_static(API.API,&"sample_strokes",_seconds,size.x,size.y)
        var n:=floori(lines.size()/12.)
        var batch:=pen.multimesh
        if n>batch.instance_count:
            batch.instance_count=nearest_po2(n)
        lines.resize(batch.instance_count*12)
        batch.buffer=lines
        batch.visible_instance_count=n
    render_target_update_mode=SubViewport.UPDATE_ONCE

# FVPROV1 4571 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI2Y2Q2ODhkZTRhYmIzYTc5ZmVjYzAzNTM0ZjFkZWQ4Y2YyZWYwMTRhYzQ3MmVjMDFjZTQwZTg1ZTNlNWE3NmE3IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NjcmlwdHMvYWV0aGVyL3BhcnRpY2xlX2NhbnZhcy5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjY3ZjBmNzg1MGYzMzMyNGYyYjlmYjM3NWE2YTI3N2FmZjQ4MWQ1NTFjZjRhMDRkZTVjMzE4NGM4Mzk3NmFhMDBlNmExYmNmYmZjYWQxYmVkNzNlMzU2MGYxOGYxNWFlYTlkN2I0NWJiMTYyNzlhOGFhMjU5NjZkYjNiOGNmOTBlIn1dfV0= FVPROV1-END

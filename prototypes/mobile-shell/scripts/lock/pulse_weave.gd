# SPDX-License-Identifier: GPL-3.0-only
extends TextureRect
## A low-resolution optical pass with independent native-resolution
## lettering. The optical signal originates only in the local simulator.
const Field=preload("res://scripts/veil_field.gd")
const Feedback=preload("res://scripts/tap_feedback.gd")
const OPTICS=preload("res://shaders/pulse_weave.gdshader")
const HOLD_SECONDS:=1.6
var stage:=SubViewport.new()
var paint:=ShaderMaterial.new()
var canvas:=ColorRect.new()
var circuit:=Field.new()
var synth:=AudioStreamPlayer.new()
var quantum:=false
var sample:=Vector4(.2,-.61,-.3,.48)
var progress:=0.
var gather:=0.
var holding:=false
var started:=0
var point:=Vector2.ZERO
var _time:=0.
var _accum:=0.
var _style:Array=[]
var _quiet:=false
var _swell:=0.

func _init()->void:
    mouse_filter=MOUSE_FILTER_IGNORE
    expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    stretch_mode=TextureRect.STRETCH_SCALE
    texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
    # The shader writes straight RGBA. Holes in the weave are possible only
    # while the lock controller is releasing an authenticated session.
    stage.transparent_bg=true
    stage.disable_3d=true
    stage.gui_disable_input=true
    stage.render_target_update_mode=SubViewport.UPDATE_DISABLED
    add_child(stage)
    paint.shader=OPTICS
    canvas.material=paint
    stage.add_child(canvas)
    add_child(synth)
    texture=stage.get_texture()

func setup(reduced:bool)->void:
    quantum=Field.available()
    _quiet=reduced
    progress=0
    gather=0
    _swell=0
    _time=0
    _accum=0
    _style=[]
    stop(true)

func start(position:Vector2,audible:bool)->void:
    if not quantum:return
    point=position
    holding=true
    progress=0.
    started=Time.get_ticks_usec()
    if audible:
        if synth.stream==null:synth.stream=Feedback.cue(Feedback.CRYSTAL)
        synth.volume_db=-4
        synth.play()

func stop(immediate:=false)->void:
    holding=false
    if immediate:
        gather=0.
        progress=0.
        synth.stop()
        stage.render_target_update_mode=SubViewport.UPDATE_DISABLED

func update(delta:float,center:Vector2,preview:bool,lift:float,dim:bool,opening:float)->void:
    if minf(size.x,size.y)<1:return
    var dt:=minf(delta,.1)
    var prev:=progress
    if holding:
        progress=minf(1.,(Time.get_ticks_usec()-started)*.000001/HOLD_SECONDS)
    else:
        progress=maxf(0.,progress-dt*3.8)
        if synth.playing:
            synth.volume_db-=dt*560.
            if synth.volume_db < -52:synth.stop()
    if not _quiet:
        _time=fposmod(_time+dt*(.78+gather*4.),Field.INTERVAL*Field.CYCLE)
        gather=move_toward(gather,1. if holding else 0.,dt*(2.7 if holding else 3.6))
    else:gather=0.
    _swell=move_toward(_swell,1. if dim else 0.,1. if _quiet else 5.*dt)
    var key:=[size,center,preview,lift,_swell,gather,opening]
    _accum+=dt
    if key==_style and (_quiet or _accum<(.016 if holding else .033)):return
    _accum=0.
    _style=key
    var res:=Vector2i((size*minf(1.,sqrt(590000./(size.x*size.y)))).ceil())
    if stage.size!=res:
        stage.size=res
        canvas.size=res
        paint.set_shader_parameter("extent",Vector2(res))
    if quantum:
        sample=circuit.at(_time)
        paint.set_shader_parameter("uField",sample)
    var target:=center.lerp(point,gather*.84)
    paint.set_shader_parameter("target",target/size)
    paint.set_shader_parameter("preview",1. if preview else 0.)
    paint.set_shader_parameter("progress",0. if _quiet else maxf(progress,prev))
    paint.set_shader_parameter("gather",gather)
    paint.set_shader_parameter("lift",lift if not _quiet else 0.)
    paint.set_shader_parameter("shade",_swell)
    paint.set_shader_parameter("opening",opening)
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

# FVPROV1 3813 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI1YjdkZWIxYzM1MzM2ODAzMjczMGZiY2E4OGZkMDU3NzFhMWJlMTc2MmNiZTNkMDM5ZWMyMjY0MGRjNmVmNGM3IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2xvY2svcHVsc2Vfd2VhdmUuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJkNWNjZTVlZjk5ZDJjODk2MjViODU4MzgxYTU2MmEyOWY2YzVmZTNjYzQ4NzcxNDI0N2I2MWRiMWU4MGMwYjcyMmQyOWNjNTRiYzc4ZmUwZjEzZTBlNDBjY2U2ZjViNDQyYzQwNzI2MTUxZDNjMzIyNTRjNTE3OWNmOWI3MTQwZiJ9XX1d FVPROV1-END

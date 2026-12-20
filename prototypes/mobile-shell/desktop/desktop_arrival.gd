# SPDX-License-Identifier: GPL-3.0-only
extends ColorRect
## Post-login visual only. Authentication belongs to the session manager.
## Reuse the handset's field, shader and release timing, never its PIN code.
const Weave=preload("res://scripts/lock/pulse_weave.gd")
const Motion=preload("res://scripts/phone_motion.gd")
const Screen=preload("res://scripts/lock/screen_lock.gd")
var silk:=Weave.new()
var _time:=0.
var _rate:=1.
var _frames:=0
var _delay:=0.
var _shell
var _armed:=false

func reveal(shell:Node) -> void:
    if shell.preferences.reduce_motion or DisplayServer.get_name()=="headless":
        free()
        return
    _shell=shell
    _rate=Motion.speed(shell.preferences)
    name="DesktopArrival"
    # Never grab mouse focus. The first click must reach the underlying button.
    mouse_filter=Control.MOUSE_FILTER_IGNORE
    color=Color("080f14")
    z_index=99
    shell.ui.add_child(self)
    get_viewport().set_meta("plyra_arrival",true)
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    add_child(silk)
    silk.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    silk.setup(false)
    silk.update(0.,size*.5,false,0.,false,0.)

func _input(event:InputEvent) -> void:
    if event is InputEventPanGesture or ((event is InputEventMouseButton or event is InputEventKey or event is InputEventScreenTouch) and event.is_pressed()):
        finish()

func finish() -> void:
    set_process_input(false)
    get_viewport().remove_meta("plyra_arrival")
    set_process(false)
    hide()
    silk.stop(true)
    queue_free()

func _process(delta:float) -> void:
    if not visible:return
    if not is_instance_valid(_shell) or _shell.quitting or _shell.preferences.reduce_motion:
        finish()
        return
    _delay+=delta
    if _delay>2.5:
        finish()
        return
    # The empty roots occupy different monitors only after Niri placement.
    var hub:Node=_shell.hub
    if hub!=null and hub._placing and _delay<.9:return
    if _frames<2:
        _frames+=1
        silk.update(0.,size*.5,false,0.,false,0.)
        return
    if not _armed:
        _armed=true
        self_modulate.a=0.
    _time+=minf(delta,.042)*_rate
    var part:=clampf((_time-.055)/Screen.RELEASE_SECONDS,0.,1.)
    silk.update(delta,size*.5,false,.21*(1.-smoothstep(0.,.28,part)),false,part)
    if part>=1.:
        print("PLYRA_ARRIVAL complete")
        finish()

# FVPROV1 2400 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI5ZTMyNDVmNWNkOTBmNzFlYTkzNjE0YTdlNjcyMzdmNmRkYTg0NzQ0YmFmMTAxOGM5OGQ2OWVkMzYxYzg3MDQwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3BfYXJyaXZhbC5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6Ijk0ZTE3NjM5MDJiZGRmODhiZjNhOGM5OTU5ZDU0ZDQyMWY4MzIyZDYzMjI4NDhmNWViNGI5N2ZkMTM0NTFlYTc5YTBiOTgwODNmMDRkNzMxM2Q1Zjg1NmIyNWQ4N2RhZjA0MzVlYTk2MmQ1MGRiM2U1MDUzNjhiYzQ2NGNiNjBlIn1dfV0= FVPROV1-END

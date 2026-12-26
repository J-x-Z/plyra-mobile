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
    # Wait briefly for the display server to confirm the connector mapping.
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

# FVPROV1 2401 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI0MWFmYTk0YzBiNTczOWJjM2M1MmFiZWJiNWVmZTE5ZTI0ZDJmMzI0OTc2YjlhOGEwZDY0MmUxOTU4YjY2OWI3IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL2Rlc2t0b3AvZGVza3RvcF9hcnJpdmFsLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiYWFlMDZlNDQxY2E2ZWVjMmMxYjQzMjc0NTg3MGUxMzM0NmVmMWYwNDRhNWZlNzhlNDk1ODc2MTZmZDAzNzQxZDM4NDhiZDFmOTg1YjUxZmFiYzEyNTYzYjZmYzhhZGU3NDk3Yjk2YTg4ODRjNzEwNmU5MDA5MWFiODI3NzBlMDYifV19XQ== FVPROV1-END

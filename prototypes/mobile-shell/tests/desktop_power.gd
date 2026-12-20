# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Exercise the real menu with a recording policy. No system actions.
const Hub=preload("res://desktop/display_hub.gd")
class Recorder extends "res://desktop/desktop_policy.gd":
    var recorded:Array[String]=[]
    func run(action:String) -> bool:
        recorded.append(action)
        return true

var checks:=0
var failures:Array[String]=[]
var panel
var button:Button
var recorder:=Recorder.new()

func check(value:bool,label:String) -> void:
    checks+=1
    if not value:
        failures.append(label)
        print("FAIL ",label)

func wait(t:=.2) -> void:
    await create_timer(t).timeout

# The double-click interval is measured in wall time. Do not simulate a
# deliberate second click after only a fixed number of rendered frames.
func await_confirmation(key:String) -> void:
    var deadline:=Time.get_ticks_msec()+2500
    var target:=item(key)
    var guard:int=panel._confirm_after
    # An accelerated frame clock may finish the visual timer first. The
    # handler must still reject activation before the actual deadline.
    while Time.get_ticks_msec()<deadline and target.disabled:
        await process_frame
    if Time.get_ticks_msec()+5<guard:
        target.pressed.emit()
        check(panel.visible and recorder.recorded.is_empty(),"early activation refused "+key)
    while Time.get_ticks_msec()<guard:
        await process_frame
    check(not target.disabled and Time.get_ticks_msec()>=guard,"ready to confirm "+key)

func open_menu() -> void:
    button.pressed.emit()
    await wait()

func item(key:String) -> Button:
    return panel.find_child(key,true,false) as Button

func shot(label:String) -> void:
    var dir:=OS.get_environment("PLYRA_OVERVIEW_SHOTS")
    if dir.is_empty() or DisplayServer.get_name()=="headless":return
    await RenderingServer.frame_post_draw
    var image:Image=panel.get_texture().get_image()
    check(image.save_png(dir.path_join(label+".png"))==OK,"capture "+label)

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    if not "--verify" in OS.get_cmdline_user_args() or not "--plyra-desktop" in OS.get_cmdline_user_args():
        quit(2)
        return
    var hub:=Hub.new()
    root.add_child(hub)
    current_scene=hub
    await wait(.5)
    var shell=hub.front()
    button=shell.status.buttons.session
    panel=shell.status.flyout
    panel.policy=recorder
    recorder.managed=false
    await open_menu()
    check(panel.visible and panel.page=="session","status button opens menu")
    check(item("PowerOff")==null and item("SuspendNow")==null and item("LockNow")==null,"unmanaged preview has no machine controls")
    panel.hide()
    await wait()
    recorder.managed=true
    await open_menu()
    check(item("LockNow")!=null and item("BlankNow")!=null and item("Standby")!=null,"lock, blank and settings")
    if item("PowerOff")==null or item("SuspendNow")==null:
        print("FAIL managed controls missing")
        quit(1)
        return
    check(item("PowerOff").get_global_rect().position.y==item("SuspendNow").get_global_rect().position.y,"paired power controls")
    await shot("power-session")
    for key in ["SuspendNow","PowerOff"]:
        var action:String="suspend" if key=="SuspendNow" else "poweroff"
        var next:String="ConfirmSuspend" if key=="SuspendNow" else "ConfirmPowerOff"
        item(key).pressed.emit()
        check(panel.page==action and item(next).disabled,"explicit guarded confirmation "+action)
        item(next).pressed.emit()
        check(panel.visible and recorder.recorded.is_empty(),"ignore accidental second click "+action)
        await await_confirmation(next)
        await shot("power-"+action)
        item("CancelPower").pressed.emit()
        check(panel.page=="session" and recorder.recorded.is_empty(),"cancel "+action)
        item(key).pressed.emit()
        await await_confirmation(next)
        item(next).pressed.emit()
        panel._run(action)
        check(not panel.visible and recorder.recorded==[action],"single action "+action)
        recorder.recorded.clear()
        await wait()
        await open_menu()
    item("LockNow").pressed.emit()
    check(recorder.recorded==["lock"],"manual lock dispatch")
    hub.queue_free()
    await process_frame
    await process_frame
    print("DESKTOP_POWER ",checks," failed=",failures)
    quit(0 if failures.is_empty() else 1)

# FVPROV1 4413 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIwYTA0YTk1YTg4NWVjYjY1ZGRlZjAwYjEzZDQ4MDYxODc5ODEyNDMxM2E0NDRlMTk3YzQ0MjQ3MmFhYzZmOTExIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC90ZXN0cy9kZXNrdG9wX3Bvd2VyLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiODMwNDEwZTU5YTdjNWIxMWY1ZmZjOGYzMTEzMGRkNzMzNzE0NzYzZTVhODZmNjQ3MjM1MTMzODg5ODk1ZGJlMTc5ZDFmMGU2ZDVhMGRhMGMyODQwMjIzZjhmYjdjYmU4MzIxZTJlMTg2NTM3M2ExNDdjYjlkNGE1ZjMwOWFkMDkifV19XQ== FVPROV1-END

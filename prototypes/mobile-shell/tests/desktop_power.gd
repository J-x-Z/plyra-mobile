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
    while Time.get_ticks_msec()<deadline and target.disabled:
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
        shell._refresh_catalogue()
        check(shell.catalogue_waiting and panel.visible and panel.page==action,"catalogue waits for confirmation "+action)
        await await_confirmation(next)
        check(panel.visible and panel.page==action,"confirmation survived delayed scan "+action)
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
        check(not shell.catalogue_waiting,"catalogue resumes after close "+action)
        await open_menu()
    item("LockNow").pressed.emit()
    check(recorder.recorded==["lock"],"manual lock dispatch")
    hub.queue_free()
    await process_frame
    await process_frame
    print("DESKTOP_POWER ",checks," failed=",failures)
    quit(0 if failures.is_empty() else 1)

# FVPROV1 4379 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkMjNhZTllYjNmODcxZTA2Njc0YWQ5ODY5MGEyNzhjMzc3ZmNiMGVlYmY2NzBkOTAwNjVjOWZlMDgyODcwNmFlIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3Rlc3RzL2Rlc2t0b3BfcG93ZXIuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI4NzAzODdiMDIyMWE5ZmFjYmZkZWEzN2Y5MGZlM2VmNmEzMmNjZDIwZWE0NGNiNDc2NDlmYTdjMjQ1MDU5ZjVjOGVlMzZiMTlkYWY0NjVjNzM2NzZkZmE2YWZlZTE1ZDYzYzg1MzY2MmQyYWFlNjcxNzNkZmMxZDFhOTk2MzAwZCJ9XX1d FVPROV1-END

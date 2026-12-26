# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/mobile_desktop_start.gd"
## Acknowledge blanking without suspending the SceneTree or the native session.
## Exercise the same touch index again when a compositor retires a wake Up.

func _report(off:bool,revision:int) -> void:
    var line:=JSON.stringify({"available":true,"screen_off":off,"idle_seconds":300,"revision":revision})
    expect("accept power report "+str(revision),shell.screen_power._accept(line))

func _touch(index:int,down:bool) -> InputEventScreenTouch:
    var e:=InputEventScreenTouch.new()
    e.index=index
    e.position=Vector2(218,640)
    e.pressed=down
    return e

func _drag(index:int) -> InputEventScreenDrag:
    var e:=InputEventScreenDrag.new()
    e.index=index
    e.position=Vector2(218,400)
    return e

func run() -> void:
    if not expect("isolated phone","--verify" in OS.get_cmdline_user_args() and OS.get_user_data_dir().get_file().begins_with("PlyraDesktopQA-")):
        finish()
        return
    root.size=Vector2i(432,900)
    root.content_scale_size=root.size
    shell=load("res://main.tscn").instantiate()
    shell.handheld_ui=true
    root.add_child(shell)
    current_scene=shell
    await pause(.25)
    var power=shell.screen_power
    var feed=shell.performance_feed
    var view:=Control.new()
    shell.add_child(view)
    feed.watch(view)
    feed.reconsider()
    await pause()
    expect("interactive before blanking",shell._foreground_available() and not shell._locked() and shell._performance_visible() and feed.is_processing())
    serial+=1
    contact(Vector2(92,334),true)
    shell._message("first private notice")
    _report(true,1)
    await pause(.07)
    var before:float=shell.wallpaper.time
    expect("old toast retired",not shell.notice_panel.visible and shell.notice.text.is_empty())
    shell._message("private while sleeping")
    var snapshot:Dictionary=shell.notifications.snapshot()
    expect("notification view redacted",snapshot.locked and snapshot.items[0].redacted and snapshot.items[0].body.is_empty())
    expect("no queued toast on the cover",not shell.notice_panel.visible and shell.notice.text.is_empty())
    expect("off budget despite foreground focus",shell.frame_policy.snapshot().state=="display_off")
    expect("lock takes over contacts",shell._locked() and shell.lock_screen._suspended and shell.router.active_count()==0)
    expect("no hidden performance sampling",not shell._performance_visible() and not feed.is_processing())
    expect("services keep running",not paused and shell._foreground_available() and shell.is_processing())
    contact(Vector2(92,334),false)
    expect("wake gesture starts guarded",power.intercept_input(_touch(3,true)))
    expect("second waking contact guarded",power.intercept_input(_touch(4,true)))
    await pause(.08)
    expect("no hidden wallpaper ticks",shell.wallpaper.time==before)
    _report(false,2)
    await pause()
    expect("fresh budget without waiting for another event",shell.frame_policy.snapshot().state=="foreground_active")
    expect("wake keeps lock and its own clock",shell._locked() and not shell.lock_screen._suspended and not shell._performance_visible())
    expect("guard the end of the wake swipe",power.intercept_input(_drag(3)) and power.intercept_input(_touch(3,false)))
    expect("lost wake release does not steal a fresh down",not power.intercept_input(_touch(4,true)))
    expect("fresh touch stream stays together",not power.intercept_input(_drag(4)) and not power.intercept_input(_touch(4,false)))
    serial+=1
    contact(Vector2(202,737),true)
    contact(Vector2(202,310),false)
    await pause(.65)
    expect("one deliberate swipe unlocks",not shell._locked() and shell.session.windows.is_empty())
    snapshot=shell.notifications.snapshot()
    expect("unlock restores history without replaying a banner",not snapshot.locked and snapshot.items[0].body=="private while sleeping" and not shell.notice_panel.visible)
    expect("visible feed and wallpaper resume",shell._performance_visible() and feed.is_processing() and shell.wallpaper.time>before)
    _report(true,3)
    await pause()
    expect("second blank re-arms the guard",shell._locked() and shell.frame_policy.snapshot().state=="display_off")
    power._unavailable()
    await pause()
    expect("power service loss retains local cover",shell._locked() and not power.is_screen_off() and not shell.lock_screen._suspended)
    finish()

func finish() -> void:
    if is_instance_valid(shell):shell.queue_free()
    print("MOBILE_PHONE_STANDBY ",checks.size()," failed=",failures)
    quit(0 if failures.is_empty() else 1)

# FVPROV1 4629 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJhODQxOWZiY2FjNDIxOWFiODU3NzYzMjk5NTI4NTk4MTNlZTExMmFjMTI5NDE1YTY2YWZjNjcyNmNlNDgzMTQwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3Rlc3RzL21vYmlsZV9waG9uZV9zdGFuZGJ5LmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiZjEwM2JmMjJiZTY4ZjJlYmYxYTY1OTY3OWFkNjFlOTFkMGI1M2JmZWZjNzg4YmQ0MWQ3NTk5NmZjNGQ1YWFhZGI2OTIxZjZiNDRlZjNjYzc1NDc0MmIzZTc2YjYzYzczZDJlNWE5ODJjNGNkMDA1ZDY2NjI1YmQ2NGY2MmY5MDEifV19XQ== FVPROV1-END

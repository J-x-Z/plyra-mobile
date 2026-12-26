# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/mobile_desktop_start.gd"
## Actual Root, buttons, IME controls and touch packets. The dictionary gate
## is a deterministic fixture. Native Rime is tested in the exported build.

class DelayedDictionary extends "res://scripts/ime/rime_local_engine.gd":
    var ready:=false
    var published:=false
    var polls:=0
    func request_initialize() -> Dictionary:
        return {"accepted":true,"pending":true}
    func poll_initialize() -> Dictionary:
        polls+=1
        if not ready:return {"accepted":true,"pending":true}
        published=true
        return {"accepted":false,"pending":false,"reason":"fixture"}

func move(at:Vector2,delta:Vector2) -> void:
    var e:=InputEventScreenDrag.new()
    e.index=serial;e.position=at;e.relative=delta;e.screen_relative=delta
    root.push_input(e,true)

func cancel(at:Vector2) -> void:
    var e:=InputEventScreenTouch.new()
    e.index=serial;e.position=at;e.pressed=false;e.canceled=true
    root.push_input(e,true)

func pull(start:Vector2,delta:Vector2) -> void:
    serial+=1
    contact(start,true)
    move(start+delta*.5,delta*.5)
    await process_frame
    move(start+delta,delta*.5)
    contact(start+delta,false)
    await pause(.41)

func choose(key:String) -> void:
    var nav:Control=shell.home_navigation
    var label:String=key.get_slice(":",1)
    nav.search.text=label
    nav.search.text_changed.emit(label)
    await pause(.09)
    if not expect("search result "+label,nav._rows.has(key) and nav._rows[key].row.is_visible_in_tree() and nav._rows[key].open.get_global_rect().intersects(nav.scroll.get_global_rect())):return
    await tap(nav._rows[key].open)
    expect("no Start flash while opening "+label,not shell.home_contents.visible and not shell.home_semantics.visible)
    await pause(.31)

func run() -> void:
    if not expect("private test profile","--verify" in OS.get_cmdline_user_args() and OS.get_user_data_dir().get_file().begins_with("PlyraDesktopQA-")):
        finish()
        return
    root.size=Vector2i(432,900);root.content_scale_size=root.size
    var engine:=DelayedDictionary.new()
    shell=load("res://main.tscn").instantiate()
    shell.keyboard_engine=engine
    root.add_child(shell);current_scene=shell
    if DisplayServer.get_name()!="headless":DisplayServer.window_move_to_foreground()
    await pause(.36)
    var nav:Control=shell.home_navigation
    expect("no idle dock, indicators or tap interception",shell.ui.find_child("HomeIndicator",true,false)==null and nav.find_child("StartDock",true,false)==null and not nav.has_method("set_travel") and not nav.edit_bar.is_visible_in_tree() and nav.regions().is_empty())
    expect("more grid space",shell.home_grid.rows==8 and shell.home_display_rect.size.y>800)
    var band:Rect2=shell.display_geometry.gesture_rect
    var dp:float=shell.display_geometry.dp_scale
    var start:=band.get_center()-Vector2(band.size.x*.5+37*dp,9*dp)
    var up:=Vector2(3,-185)
    await pull(Vector2(124,390),up)
    expect("mid-screen lift keeps search closed",not shell._library_active() and not nav.library.visible)
    serial+=1;contact(start,true);move(start+up,up)
    await process_frame
    expect("vertical follows finger before release",nav.library.visible and not shell.library_open and not nav.search.has_focus() and absf(nav.library.position.y-(900-185))<3 and not shell.touch_keyboard.visible)
    move(start+Vector2(0,-20),Vector2(0,165));contact(start+Vector2(0,-20),false)
    await pause(.34)
    expect("reverse to cancel",not nav.library.visible and not shell.library_open and shell.session.windows.is_empty() and shell.home_semantics.modulate.a==1)
    serial+=1;contact(start,true);move(start+up,up);cancel(start+up)
    await pause()
    expect("system cancellation",not nav.library.visible and shell.home_semantics.modulate.a==1 and shell.router.active_count()==0)
    serial+=1;contact(start,true);move(start+up,up)
    serial+=1;contact(start+Vector2(70,-50),true);contact(start+Vector2(70,-50),false)
    serial-=1;contact(start+up,false);serial+=1
    await pause(.1)
    expect("second finger revokes search",not shell.library_open and not nav.library.visible and shell.session.windows.is_empty())
    await pull(Vector2(124,390),Vector2(0,106))
    expect("down from a tile never opens search",not shell.library_open and shell.session.windows.is_empty())
    await pull(Vector2(root.size.x-start.x,start.y),up)
    if not expect("bottom flank swipe edits filter",shell._library_active() and nav.search.has_focus() and shell.touch_keyboard.visible and shell.keyboard_engine_pending):
        finish()
        return
    expect("compact single header",not nav.heading.visible and nav.scroll.position.y<70 and nav.back.size.y>=44 and not nav.search.get_global_rect().intersects(nav.back.get_global_rect()))
    for key in ["backspace","enter"]:
        var point:=shell.touch_keyboard.key_buttons()[key].get_global_rect().get_center() as Vector2
        serial+=1
        contact(point,true)
        var count:=engine.polls
        await pause(.073)
        expect("loading does not interrupt "+key,shell.touch_keyboard.activation_held() and engine.polls==count)
        cancel(point)
        await pause(.073)
        expect("loading resumes after "+key,not shell.touch_keyboard.activation_held() and engine.polls>count)
    var dismiss:Button=shell.touch_keyboard.key_buttons()["hide"]
    var button_point:=dismiss.get_global_rect().get_center()
    serial+=1;contact(button_point,true);engine.ready=true
    await pause(.09)
    expect("dictionary finish cannot break Dismiss capture",shell.touch_keyboard.dismiss_held() and not engine.published)
    contact(button_point,false)
    await pause(.1)
    expect("dismiss released exactly once",not shell.touch_keyboard.visible and engine.published and shell._library_active())
    await pull(Vector2(3,251),Vector2(162,1))
    expect("edge back closes search",not shell.library_open and not nav.library.visible and shell.session.windows.is_empty())
    var labels:Array=[]
    for n in 9:labels.append({"app_ref":"desktop.demo%d"%n,"title":"Demo %02d"%n,"kind":"external"})
    expect("isolated long grid",shell.registry.import_offline_catalogue("linux-desktop",labels))
    await pause(.2)
    shell._pan_home(Vector2(-114,0))
    var before:float=shell.home_offset
    expect("partial column",before>.01 and before<shell._home_end())
    await pull(start,up)
    if not expect("search preserves partially scrolled grid",shell._library_active() and nav.search.has_focus() and is_equal_approx(shell.home_offset,before)):
        finish()
        return
    await choose("builtin:notes")
    var id:int=shell.session.focused
    if not expect("Notes launched and query retired",shell.session.mode=="fullscreen" and id>0 and shell.views[id].app_id=="notes" and not shell.library_open and nav.search.text.is_empty() and not nav.search.has_focus() and not shell.touch_keyboard.visible):
        finish()
        return
    var note:Control=shell.views[id]
    note.editor.text="Private draft"
    await pull(Vector2(3,260),Vector2(172,0))
    expect("same column on Back",shell.session.mode=="home" and is_equal_approx(shell.home_offset,before) and shell.home_semantics.visible)
    serial+=1;contact(start,true);contact(start+up,false)
    await pause(.34)
    expect("coalesced swipe opens once",shell._library_active() and shell.session.windows.size()==1)
    await choose("builtin:notes")
    expect("resuming reuses editor and document",shell.session.focused==id and shell.views[id]==note and note.editor.text=="Private draft" and shell.session.windows.size()==1)
    await pull(shell.platform_display_geometry.gesture_rect.get_center(),up)
    expect("bottom center of app opens recents",shell.session.mode=="overview" and shell.overview.visible and not nav.library.visible and not shell.touch_keyboard.visible)
    shell.session.return_home()
    await pause(.12)
    await pull(start,up)
    await tap(shell.clock_button)
    expect("tasks can replace search",shell.chrome_panel=="notifications")
    var modes:Array=[]
    var changes:=func():modes.append(shell.session.mode)
    shell.session.changed.connect(changes)
    shell._chrome_workspace()
    shell.session.changed.disconnect(changes)
    await pause(.12)
    expect("direct recents without transient fullscreen",modes==["overview"] and shell.session.mode=="overview" and shell.overview.visible and not shell.library_open and not shell.touch_keyboard.visible)
    shell.session.return_home()
    await pause()
    expect("task return clears search",not nav.library.visible and not shell.library_open and nav.search.text.is_empty() and shell.home_semantics.visible)
    await pull(start,up)
    nav.search.text="notes"
    nav.search.text_changed.emit("notes")
    shell.session.fullscreen(id)
    await pause()
    expect("model resume retires search",not shell.library_open and shell.library_lift<0 and not nav.search.has_focus() and nav.search.text.is_empty() and not shell.touch_keyboard.visible)
    shell.session.return_home()
    await pause()
    expect("model return restores uncloaked grid",not nav.library.visible and shell.home_semantics.visible and is_equal_approx(shell.home_semantics.modulate.a,1.0) and is_equal_approx(shell.home_offset,before))
    await pull(start,up)
    await choose("builtin:settings")
    var settings:int=shell.session.focused
    var view:Control=shell.views[settings]
    view.settings_nav.navigate("wallpaper")
    await pause(.38)
    var pick:Button=view.find_child("ChoosePhoto",true,false)
    if not expect("photo source visible",is_instance_valid(pick) and pick.is_visible_in_tree()):
        finish()
        return
    await tap(pick);await pause(.32)
    var photo:int=shell.session.focused
    expect("Photos follows Settings",photo!=settings and shell.views[photo].app_id=="photos")
    await pull(Vector2(3,330),Vector2(165,0))
    expect("Photos back returns to its Settings caller",shell.session.mode=="fullscreen" and shell.session.focused==settings and shell.views[settings]==view and shell.photo_caller.is_empty())
    await tap(pick);await pause(.32)
    expect("picker reuses Photos",shell.session.focused==photo)
    shell._fullscreen(id);shell._fullscreen(photo);await pause(.36)
    await pull(Vector2(3,296),Vector2(155,0))
    expect("switching tasks invalidates old caller",shell.session.mode=="home" and shell.photo_caller.is_empty())
    shell._preference_changed("reduce_motion",true)
    serial+=1;contact(start,true);move(start+up,up)
    expect("reduced motion skips preview",not nav.library.visible)
    contact(start+up,false);await pause()
    expect("reduced motion opens without flight",shell._library_active() and shell.page_motion.is_empty() and nav.search.has_focus())
    await tap(nav.back)
    expect("Back restores prior column and clears keyboard",not shell.library_open and shell.page_motion.is_empty() and is_equal_approx(before,shell.home_offset) and not shell.touch_keyboard.visible)
    finish()

func finish() -> void:
    print("MOBILE_SEARCH_GESTURE ",JSON.stringify({"checks":checks,"failures":failures,"passed":failures.is_empty(),"synthetic_dictionary":true,"phone":false}))
    quit(0 if failures.is_empty() else 1)

# FVPROV1 11269 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI4ZGM2ODhmNzdlZWFkZWNjZTI0MWQ2NWE1ZTljODI4ZjZjZWZlNzhkZjk2ZDc5M2M4Njg1MzU0NzA1YTc5NmIwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3Rlc3RzL21vYmlsZV9zZWFyY2hfZ2VzdHVyZS5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImM2MmIxMDcyNDc1NjNjMmQ0NjA3Nzg3NDNkOWZiM2MyY2IzMzRjNmMzZmJlOTEyZTI2NjBlMjU4ZjYyMzMzMWMyMzhkNDFlNmIwZDQwMGIxNGEwMGNlZmJmNjQ2ZDYwMmFlMmQ3NzMyNGY2MDYxMDU2MjkwMzhmMmE1NTk3ZDBlIn1dfV0= FVPROV1-END

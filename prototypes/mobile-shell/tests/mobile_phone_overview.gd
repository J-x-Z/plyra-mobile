# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/mobile_search_gesture.gd"
## Exercise real screen events against the phone root in an isolated profile.

func tap_at(point:Vector2) -> void:
    serial+=1
    contact(point,true)
    await process_frame
    contact(point,false)
    await pause(.29)

func frame(label:String) -> void:
    if DisplayServer.get_name()=="headless" or OS.get_environment("PLYRA_QA_CAP").is_empty():return
    # A quiescent or occluded window may skip presentation altogether.
    # Force a capture without waiting indefinitely for its next present.
    await process_frame
    RenderingServer.force_draw()
    root.get_texture().get_image().save_png(OS.get_environment("PLYRA_QA_CAP").path_join(label+".png"))

func open(key:String) -> int:
    var id:int=shell.session.launch(key)
    shell.session.finish_launch(id)
    await pause(.15)
    return id

func run() -> void:
    if not expect("isolated phone profile","--verify" in OS.get_cmdline_user_args() and OS.get_user_data_dir().get_file().begins_with("PlyraDesktopQA-")):
        finish()
        return
    root.size=Vector2i(432,900)
    root.content_scale_size=root.size
    shell=load("res://main.tscn").instantiate()
    shell.handheld_ui=true
    root.add_child(shell)
    current_scene=shell
    if DisplayServer.get_name()!="headless":DisplayServer.window_move_to_foreground()
    await pause(.38)
    var model:RefCounted=shell.session
    var deck:Control=shell.overview
    var bar:Vector2=shell.display_geometry.gesture_rect.get_center()
    var up:=Vector2(2,-166)
    expect("dark on first run",shell.preferences.dark and shell.preference_document.preferences.dark)
    expect("edge gesture without an indicator",shell.find_child("PhoneNavigation",true,false)==null and shell.display_geometry.gesture_rect.has_area() and model.display_area().end.y==shell.display_geometry.system_safe_rect.end.y and model.display_area().encloses(shell.display_geometry.gesture_rect))
    await frame("home")
    await pull(bar,up)
    expect("empty overview without launching search",deck.visible and deck.tasks.is_empty() and not shell.library_open and model.mode=="overview")
    await frame("empty")
    await tap(deck.home_button)
    expect("empty returns",model.mode=="home" and not deck.visible)
    await pull(Vector2(120,390),up)
    expect("a tall swipe in the middle never starts search",not shell._library_active())
    await pull(Vector2(60,884),up)
    expect("search starts beside the home gesture",shell._library_active())
    await tap_at(bar)
    expect("tap hides search",model.mode=="home" and not shell.library_open)
    var secret:=await open("chat")
    var calc:=await open("calculator")
    var note:=await open("notes")
    await tap_at(shell.views[note].editor.get_global_rect().get_center())
    expect("local keyboard leaves navigation",shell.touch_keyboard.visible and shell.display_geometry.gesture_enabled and shell.touch_keyboard.key_area_end()<=shell.display_geometry.gesture_rect.position.y and shell.touch_keyboard.occupied_rect().end.y==shell.display_geometry.system_safe_rect.end.y)
    for key in shell.touch_keyboard.key_buttons().values():
        if key.is_visible_in_tree() and key.get_global_rect().intersects(shell.display_geometry.gesture_rect):
            expect("keyboard hit conflict "+key.name,false)
    await frame("keyboard")
    serial+=1
    contact(bar,true)
    move(bar+up,up)
    cancel(bar+up)
    await pause(.15)
    expect("cancel restores app",model.mode=="fullscreen" and not deck.visible and shell.views[note].scale.is_equal_approx(Vector2.ONE))
    await pull(bar,Vector2(0,-26))
    expect("short pull bounces back",model.mode=="fullscreen" and shell.views[note].scale.is_equal_approx(Vector2.ONE))
    await pull(bar,up)
    expect("up opens overview, keyboard retired",model.mode=="overview" and deck.visible and model.focused==-1 and not shell.text_session.focused and not shell.touch_keyboard.visible)
    expect("recent order and transient storage",deck.tasks==[note,calc,secret] and deck.selected==note and model.snapshot().mode=="home" and model.parse_snapshot(model.snapshot()).ok)
    await frame("overview")
    await pull(Vector2(148,430),Vector2(212,2))
    expect("swipe changes card without starting app",deck.selected==calc and model.mode=="overview" and model.focused==-1)
    expect("private content never drawn",not shell.views[secret].visible and deck.cards.get(secret,{}).get("masked",false))
    await frame("next")
    await tap(deck.more)
    await frame("options")
    shell._navigate_back()
    expect("back dismisses only menu",model.mode=="overview" and not deck.sheet.visible)
    await tap(deck.name_button)
    await tap(deck.find_child("FloatTask",true,false))
    expect("only chosen task floats",model.mode=="tiling" and model.focused==calc and shell.views[calc].visible and not shell.views[note].visible and not shell.workspace_locator.visible)
    await frame("floating")
    await pull(bar,up)
    expect("floating can reenter recents",model.mode=="overview" and deck.selected==calc)
    await tap_at(Vector2(213,429))
    expect("tap card resumes fullscreen",model.mode=="fullscreen" and model.focused==calc)
    await tap_at(bar)
    expect("tap goes home, preserves tasks",model.mode=="home" and model.windows.size()==3)
    await pull(bar,up)
    await pull(Vector2(221,521),Vector2(3,-226))
    expect("flick dismisses one task",not model.windows.has(calc) and model.windows.has(note) and model.mode=="overview")
    await tap(deck.more)
    await tap(deck.find_child("CloseTask",true,false))
    await pause(.34)
    expect("close command retains privacy card",deck.selected==secret and not shell.views[secret].visible)
    await frame("hidden")
    await pull(Vector2(4,384),Vector2(150,2))
    expect("back restores origin home",model.mode=="home")
    await pull(bar,up)
    await tap(deck.name_button)
    await tap(deck.find_child("FloatTask",true,false))
    expect("private task may explicitly float",model.focused==secret and model.mode=="tiling")
    shell._close_window(secret)
    expect("last float close returns to home",model.mode=="home" and model.windows.is_empty())
    await open("notes")
    await open("calculator")
    await pull(bar,up)
    await frame("pair")
    await tap(deck.close_all)
    await pause(.3)
    expect("close all returns home after guarded closes",model.mode=="home" and model.windows.is_empty())
    finish()

func finish() -> void:
    print("MOBILE_PHONE_OVERVIEW ",JSON.stringify({"checks":checks,"failures":failures,"passed":failures.is_empty()}))
    quit(0 if failures.is_empty() else 1)

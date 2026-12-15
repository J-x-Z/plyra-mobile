# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/mobile_phone_shade.gd"
## Replay contacts through Root. Test animation geometry separately from wall
## clock sampling, so a loaded host cannot manufacture a high refresh result.
const Motion=preload("res://scripts/phone_motion.gd")

func sample_curve(hz:int) -> Array:
    var samples:Array=[]
    var box:=Rect2(0,42,432,832)
    for i in range(hz+1):
        var t:=float(i)/hz
        var arc:=sin(t*.5*PI)
        var pull:=Motion.card_pull(box,arc*210,-36*t)
        var values:=[Motion.response(t),Motion.cascade(t,2),Motion.shade_pull(arc*420,900),pull]
        if i*30%hz==0:samples.append(values)
    return samples

func interrupt(start:Vector2,by:Vector2) -> void:
    serial+=1
    contact(start,true)
    await process_frame
    move(start+by,by)
    await process_frame
    serial+=1
    contact(start+Vector2(26,-12),true)
    contact(start+Vector2(26,-12),false)
    serial-=1
    contact(start+by,false)
    serial+=1
    await pause(.48)

func run() -> void:
    if not expect("isolated profile","--verify" in OS.get_cmdline_user_args() and OS.get_user_data_dir().get_file().begins_with("PlyraDesktopQA-")):
        finish()
        return
    var policy:=preload("res://scripts/platform/phone_render_budget.gd").new()
    var full:=Vector2(1280,2772)
    var handheld:=Vector2(432,900)
    var scene_factor:=policy.scene_scale(full)
    expect("portrait and landscape share the same 3D budget",scene_factor>.74 and scene_factor<.76 and scene_factor==policy.scene_scale(Vector2(full.y,full.x)) and policy.scene_scale(handheld)==1.0)
    var isolated:=Window.new()
    isolated.size=Vector2i(full)
    isolated.msaa_3d=Viewport.MSAA_4X
    policy.resize(isolated,full)
    expect("only change scene targets",isolated.size==Vector2i(full) and is_equal_approx(isolated.scaling_3d_scale,scene_factor) and isolated.msaa_3d==Viewport.MSAA_DISABLED)
    policy.resize(isolated,handheld)
    expect("resize restores native target",isolated.scaling_3d_scale==1.0 and isolated.msaa_3d==Viewport.MSAA_4X)
    policy.resize(isolated,full)
    isolated.scaling_3d_scale=.85
    policy.release()
    expect("respect external resolution owner",is_equal_approx(isolated.scaling_3d_scale,.85))
    isolated.free()
    var previous:=0.0
    var largest_step:=0.0
    for i in range(1,17):
        var pos:=preload("res://scripts/application_lens.gd").response(i/16.)
        largest_step=maxf(largest_step,pos-previous)
        previous=pos
    expect("opening and departure keep a gentle fastest step",largest_step<.112 and previous==1.0)
    expect("one ambient wave in 36 seconds",is_zero_approx(Motion.home_wave(0.0,false)) and is_equal_approx(Motion.home_wave(9.0,false),.78) and is_equal_approx(Motion.home_wave(27.0,false),-.78) and is_zero_approx(Motion.home_wave(36.0,false)))
    expect("quiet glass has no sweep",is_zero_approx(Motion.home_wave(9.0,true)) and is_zero_approx(Motion.home_wave(27.0,true)))
    var prefs:=preload("res://scripts/storage/preferences_codec.gd")
    var original:=prefs.default_document()
    var untouched:=original.duplicate(true)
    var roundtrip:=true
    for percent in Motion.SPEEDS:
        var change:=prefs.update_known(original,{"animation_speed":percent})
        var decoded:=prefs.decode(change.text)
        roundtrip=roundtrip and decoded.ok and is_equal_approx(Motion.speed(decoded.preferences),percent/100.0)
    expect("persist speed as an optional preference",roundtrip and original==untouched and is_equal_approx(Motion.speed(prefs.defaults()),1.25))
    var rejects:=true
    for invalid in [0,99,125.5,"150",true,null,NAN,INF]:
        rejects=rejects and not prefs.update_known(original,{"animation_speed":invalid}).ok
    original.preferences["animation_speed"]="legacy"
    var older:=prefs.update_known(original,{"dark":true})
    expect("unrecognized extension stays inert",rejects and older.ok and older.document.preferences.animation_speed=="legacy" and Motion.speed(older.preferences)==1.25)
    var baseline:=sample_curve(30)
    for rate in [60,90,120]:
        expect("same position and spring at %d Hz"%rate,sample_curve(rate)==baseline and baseline.size()==31)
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
    var chat:=await open("chat")
    var other:=await open("notes")
    var active:=await open("calculator")
    var source:Control=shell.views[active]
    var resting:=source.get_global_rect()
    serial+=1
    contact(bar,true)
    move(bar-Vector2(0,96),Vector2(0,-96))
    await process_frame
    var drawn:=source.get_global_rect()
    await frame("lift")
    expect("real page follows finger",deck.shade.visible and drawn.size.x<resting.size.x*.95 and drawn.size.x>resting.size.x*.63)
    cancel(bar-Vector2(0,96))
    await pause(.44)
    expect("cancellation restores",not deck.shade.visible and source.get_global_rect().is_equal_approx(resting) and model.focused==active)
    await pull(bar,Vector2(0,-201))
    var start:=Vector2(141,445)
    var half:=Vector2(deck._step*.5,0)
    serial+=1
    contact(start,true)
    move(start+half,half)
    await process_frame
    await frame("cross")
    if not expect("z order switches between separated cards",deck.cards.has(active) and deck.cards.has(other) and not deck.cards[active].rect.intersects(deck.cards[other].rect)):
        print("cross ",deck._step," ",deck._drag," ",deck.cards)
    cancel(start+half)
    await pause(.37)
    expect("canceled page",deck.selected==active and deck._drag.is_zero_approx())
    await interrupt(Vector2(233,454),Vector2(-13,-231))
    expect("two fingers cannot close",model.windows.has(active) and deck.selected==active and deck._drag.is_zero_approx() and deck._gesture.is_empty() and shell.router.active_count()==0)
    # Interrupt a spring in flight. A new press must preserve the drawn frame.
    serial+=1
    contact(start,true)
    move(start+half,half)
    contact(start+half,false)
    var before:Vector2=deck._drag
    serial+=1
    contact(start,true)
    expect("re-grab preserves offset",deck._drag.is_equal_approx(before) and deck.selected==other)
    move(start+Vector2(-123,0),Vector2(-123,0))
    contact(start+Vector2(-123,0),false)
    await pause(.4)
    expect("reverse selects previous",deck.selected==active and deck._drag.is_zero_approx())
    await pull(start,Vector2(-119,0))
    expect("elastic end",deck.selected==active and deck._drag.is_zero_approx())
    var at:Vector2=deck.close_all.get_global_rect().get_center()
    serial+=1
    contact(at,true)
    await pause(.13)
    var light:Control=deck.close_all.get_node("PressLight")
    expect("local highlight",light.visible and light.material!=null and light._energy>.5 and light.mouse_filter==Control.MOUSE_FILTER_IGNORE)
    await frame("shine")
    cancel(at)
    await pause(.46)
    expect("cancel clears glow and never closes",not light.visible and model.windows.size()==3 and model.mode=="overview")
    var sheet:Control=shell.system_chrome
    serial+=1
    var edge:=Vector2(342,16)
    contact(edge,true)
    move(edge+Vector2(0,91),Vector2(0,91))
    await process_frame
    await frame("shade-drag")
    expect("interactive shade",sheet.visible and sheet.presented_progress>0.0 and sheet.presented_progress<.99 and not sheet.interactive_now)
    cancel(edge+Vector2(0,91))
    await pause(.32)
    expect("interrupted shade returns to selected page",not sheet.visible and deck.selected==active and shell.chrome_panel.is_empty())
    await pull(edge,Vector2(0,244))
    var level:Button=sheet.find_child("SystemLevel_glass_transparency",true,false)
    if not expect("local control",level!=null):
        finish()
        return
    var initial:int=shell.preferences.glass_transparency
    await interrupt(level.get_global_rect().get_center(),Vector2(-78,0))
    expect("no phone slider write from second finger",shell.preferences.glass_transparency==initial and shell.router.active_count()==0)
    await tap(sheet.find_child("QuickToggle_reduce_motion",true,false))
    shell._close_system_chrome()
    await pause(.15)
    await pull(start,Vector2(152,0))
    expect("reduced motion no lingering spring",deck.selected==other and deck._drag.is_zero_approx() and (deck._settle==null or not deck._settle.is_valid()) and not light.visible)
    await pull(start,Vector2(153,0))
    expect("hidden page stays masked",deck.selected==chat and not shell.views[chat].visible)
    finish()

func finish() -> void:
    print("MOBILE_PHONE_MOTION ",JSON.stringify({"checks":checks,"failures":failures,"passed":failures.is_empty()}))
    quit(0 if failures.is_empty() else 1)

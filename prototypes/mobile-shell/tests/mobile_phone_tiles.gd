# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/mobile_phone_motion.gd"
## Local application state only. No IPC, real documents, camera or device.
const Feed=preload("res://scripts/platform/tile_activity.gd")

func panel(key:String) -> Control:
    for card in shell.home_turns:
        if card.front.app==key:return card
    return null

func center(item:Control) -> Vector2:
    return item.get_parent().get_global_rect().get_center()

func points(key:String,dy:float) -> void:
    await pull(center(panel(key)),Vector2(0,dy))

func protocol() -> void:
    var channel:=Feed.new()
    var message:={"version":1,"sequence":1,"title":"示例","detail":"演示进度","progress":34,"count":7,"lifetime_ms":1500}
    var start:=Time.get_ticks_msec()
    expect("public fields only",channel.publish(message))
    var copy:=channel.read(start)
    copy.progress=9
    message.progress=7
    expect("isolated reads, monotonic sequence",channel.read(start).progress==34 and not channel.publish(message))
    expect("expires",channel.read(start+1600).is_empty())
    for invalid in [{"sequence":0},{"sequence":1},{"title":"前\n后"},{"count":-1},{"progress":101},{"progress":true},{"version":2},{"detail":"x".repeat(85)},{"lifetime_ms":0},{"app_id":"clock"},{"action":"launch"}]:
        var proposed:=message.duplicate()
        proposed.sequence=2
        proposed.merge(invalid,true)
        expect("reject "+str(invalid.keys()[0]),not channel.publish(proposed))

func run() -> void:
    if not expect("isolated profile","--verify" in OS.get_cmdline_user_args() and OS.get_user_data_dir().get_file().begins_with("PlyraDesktopQA-")):
        finish()
        return
    protocol()
    root.size=Vector2i(432,900)
    root.content_scale_size=root.size
    shell=load("res://main.tscn").instantiate()
    shell.handheld_ui=true
    root.add_child(shell)
    current_scene=shell
    if DisplayServer.get_name()!="headless":DisplayServer.window_move_to_foreground()
    await pause(.45)
    var model:RefCounted=shell.session
    var clock:=panel("clock")
    if not expect("each tile connected",shell.home_turns.size()==shell.tiles.size() and clock!=null):
        finish()
        return
    var initial:Rect2=clock.get_parent().get_global_rect()
    var from:=center(clock)
    var e:=Vector2(0,-36)
    serial+=1
    contact(from,true)
    move(from+e,e)
    await pause(.08)
    var mesh:Basis=clock.solid.body.basis
    if not expect("3D turn with stable hit area",clock._moving and absf(mesh.y.z)>.45 and clock.get_parent().get_global_rect().is_equal_approx(initial)):
        print("gesture ",clock._moving," ",clock.amount," ",clock.back," ",shell.router.contacts)
        finish()
        return
    expect("faces stay within projected height",is_equal_approx(absf(mesh.y.y)+absf(mesh.z.y),1.55) and is_equal_approx(clock.scale.y+clock.front.scale.y,1.0))
    await frame("rolling")
    cancel(from+e)
    await pause(.31)
    expect("cancel restores single face",not clock.back and not clock._moving and not clock.visible and clock.front.visible and clock.solid._turn_side==0)
    await points("clock",15)
    expect("short slip settles",not clock.back and model.mode=="home")
    await points("clock",64)
    await frame("clock")
    if not expect("downward turn opens tile only",clock.back and clock.visible and model.windows.is_empty() and not shell.library_open):
        finish()
        return
    await points("clock",-69)
    expect("upward turn returns",not clock.back and model.mode=="home")
    await interrupt(from,Vector2(0,67))
    expect("multi-touch retires turn",not clock.back and not clock._moving and shell.router.active_count()==0)
    await points("notes",-177)
    expect("large swipe outside the search strips only flips",not shell._library_active() and panel("notes").back)
    await points("notes",62)
    expect("flip back without opening search",not panel("notes").back and not shell._library_active())
    shell._phone_home()
    await pause(.47)
    var note:=await open("notes")
    var app:Control=shell.views[note]
    app.editor.text="a\nb"
    shell._phone_home()
    await pause(.48)
    var form:=panel("notes")
    expect("note count without contents",form.front.info.get("title")=="2 行" and not str(form.front.info).contains("a\\nb"))
    var data:={"version":1,"sequence":8,"title":"今日阅读","detail":"第 3 章","progress":63,"count":2,"lifetime_ms":2100}
    expect("live view can publish",app.publish_tile(data))
    await pause(.18)
    expect("bound activity",form.front.info.get("progress")==63 and panel("chat").front.info.is_empty())
    await frame("activity-fixture")
    await points("notes",60)
    await frame("back-fixture")
    await pause(2.1)
    expect("expiring display returns to local summary",not form.front.info.has("progress") and form.front.info.get("title")=="2 行")
    shell._close_window(note)
    await pause(.24)
    expect("no record kept on close",form.front.info.is_empty() and not model.windows.has(note))
    var calc:=panel("calculator")
    await points("calculator",-57)
    await frame("small")
    expect("small tile stays legible",calc.back and calc._calculator==null)
    shell._preference_changed("home_tile_sizes",{"builtin:calculator":2})
    await pause(.48)
    calc=panel("calculator")
    if not calc.back:await points("calculator",61)
    if not expect("full keypad on medium tile",calc.visible and is_instance_valid(calc._calculator) and calc._calculator.is_visible_in_tree() and calc.front.span==2):
        print("calculator visible ",calc.visible," ",calc.front.span," ",calc.size," ",calc.back," ",calc.position)
        finish()
        return
    await frame("keypad")
    for key in ["7","×","6","="]:
        await tap(calc._calculator.buttons[key])
        if model.mode!="home":break
    await frame("inline")
    if not expect("same arithmetic without a window",model.windows.is_empty() and model.mode=="home" and calc._calculator.entry=="42"):
        print("key result ",calc._calculator.entry," ",model.mode," ",calc.get_global_rect())
        finish()
        return
    await tap_at(calc._calculator.display.get_global_rect().get_center())
    await pause(.52)
    if not expect("readout resumes same calculation",model.mode=="fullscreen" and model.focused>=0 and shell.views[model.focused].utility.calculation==calc._calculator.calculation and calc._calculator.entry=="42"):
        finish()
        return
    var id:int=model.focused
    await tap(shell.views[id].utility.buttons["="])
    shell._phone_home()
    await pause(.44)
    expect("app key reflected on tile",calc._calculator.entry=="252")
    shell._close_window(id)
    await pause(.35)
    expect("calculator closure clears result",calc._calculator.entry=="0")
    var clock_id:=await open("clock")
    var timer:Control=shell.views[clock_id].utility
    timer.choose(2)
    timer.toggle_tile_timer()
    shell._phone_home()
    await pause(.47)
    await points("clock",-66)
    await pause(.22)
    expect("flip reveals missing columns",shell.home_display_rect.grow(2).encloses(clock.get_global_rect()))
    await frame("countdown")
    var target:Vector2=clock.global_position+clock._toggle.get_center()
    await tap_at(target)
    expect("inline timer pauses real deadline",timer.deadline<0 and timer.remaining>0 and model.mode=="home")
    await tap_at(target)
    expect("resume from tile",timer.deadline>Time.get_ticks_msec() and model.mode=="home")
    shell._close_window(clock_id)
    shell._set_home_editing(true)
    await pause(.25)
    expect("editing restores all fronts",not clock.back and not calc.back and calc.front.visible)
    shell._set_home_editing(false)
    shell._preference_changed("reduce_motion",true)
    await pause(.17)
    shell._home_keyboard_focus(panel("settings").solid.index)
    await pause(.08)
    await points("settings",62)
    var setting:=panel("settings")
    expect("quiet immediate turn",setting.back and not setting._moving and setting.solid._turn_side==0)
    finish()

func finish() -> void:
    print("MOBILE_PHONE_TILES ",JSON.stringify({"checks":checks,"failures":failures,"passed":failures.is_empty()}))
    quit(0 if failures.is_empty() else 1)

# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Run against a handheld --quantum preview with --verify, --plyra-pack
## and the launcher's --plyra-veil argument. No desktop or device input.
const Wallpaper=preload("res://scripts/dynamic_wallpaper.gd")
var serial:=0
var shell
var checks:=0
var failures:Array[String]=[]

func expect(label:String,ok:bool)->bool:
    checks+=1
    if not ok:failures.append(label)
    return ok

func _initialize()->void:
    run.call_deferred()

func touch(point:Vector2,down:bool,cancel:=false)->void:
    if down:serial+=1
    var e:=InputEventScreenTouch.new()
    e.index=serial;e.pressed=down;e.canceled=cancel;e.position=point
    root.push_input(e,true)

func tap(point:Vector2)->void:
    touch(point,true)
    await process_frame
    touch(point,false)
    await create_timer(.38).timeout

func swipe(start:Vector2,delta:Vector2)->void:
    touch(start,true)
    await process_frame
    for step in range(1,9):
        var e:=InputEventScreenDrag.new()
        e.index=serial;e.position=start+delta*step/8.
        e.relative=delta/8.;e.screen_relative=e.relative
        root.push_input(e,true)
        await process_frame
    touch(start+delta,false)
    await create_timer(.42).timeout

func run()->void:
    var args:=OS.get_cmdline_user_args()
    if not expect("isolated gallery","--verify" in args and "--plyra-handheld" in args and Wallpaper.Gallery.available()):
        finish();return
    root.size=Vector2i(432,900)
    root.content_scale_size=root.size
    shell=load("res://main.tscn").instantiate()
    shell.handheld_ui=true
    root.add_child(shell)
    current_scene=shell
    await create_timer(.5).timeout
    if shell._locked():await swipe(Vector2(225,744),Vector2(0,-377))
    shell._preference_changed("reduce_motion",true)
    var id:int=shell.session.launch("settings")
    shell.session.finish_launch(id)
    await create_timer(.4).timeout
    if not expect("settings",shell.views.has(id) and shell.views[id].settings_nav!=null):
        finish();return
    var nav=shell.views[id].settings_nav
    nav.navigate("wallpaper")
    await create_timer(.25).timeout
    if not expect("collection",nav.collections!=null and nav.covers.has("av_shoal")):
        finish();return
    await tap(nav.collections.get_child(1).get_global_rect().get_center())
    var orig:String=shell.wallpaper.kind
    var first:Button=nav.covers.av_roses.action
    var last:Button=nav.covers.av_shoal.action
    if not expect("open",first.is_visible_in_tree() and not nav.covers.silk.action.visible):
        finish();return
    var pos:=first.get_global_rect().get_center()
    touch(pos,true)
    await process_frame
    touch(pos,false,true)
    await process_frame
    expect("cancel is inert",shell.wallpaper.kind==orig)
    # A release still inside the original button must not activate it.
    await swipe(pos,Vector2(2,-45))
    expect("drag inside tile",nav.scroll.scroll_vertical>0 and shell.wallpaper.kind==orig)
    for i in 5:
        if nav.scroll.get_global_rect().encloses(last.get_global_rect()):break
        await swipe(Vector2(279,740),Vector2(-2,-502))
    expect("reach last row",nav.scroll.get_global_rect().encloses(last.get_global_rect()))
    expect("no selection during scroll",shell.wallpaper.kind==orig)
    await tap(last.get_global_rect().get_center())
    expect("apply last wallpaper",shell.wallpaper.kind=="av_shoal")
    expect("header and tiles",shell.wallpaper.light_photo and not shell.wallpaper.light_header())
    expect("input released",shell.router.gui_primary.is_empty() and shell.router.active_count()==0 and not shell.gui_scroll_retirement._native_touch)
    finish()

func finish()->void:
    print("MOBILE_AETHER_VEIL_TOUCH ",JSON.stringify({"checks":checks,"failures":failures}))
    quit(0 if failures.is_empty() else 1)

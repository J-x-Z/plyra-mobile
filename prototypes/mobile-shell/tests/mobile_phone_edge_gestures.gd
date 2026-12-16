# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/mobile_phone_overview.gd"
## Replay through the real shell at 3x. No external client or device required.
const Router = preload("res://scripts/touch_router.gd")

func _packet(p: Vector2, down: bool) -> InputEventScreenTouch:
    var e := InputEventScreenTouch.new()
    e.position = p
    e.pressed = down
    return e

func _handoff() -> void:
    var r := Router.new()
    var size := Vector2(432, 900)
    var rect := Rect2(Vector2.ZERO, size)
    var region := {"id": 1, "role": "app_content", "rect": rect}
    var config := {"phone_edges": true, "back_enabled": true, "back_rect": rect, "back_threshold": 40.0}
    r.configure("fullscreen", size, [region], config)
    var p := Vector2(18, 225)
    expect("edge down is reserved", r.feed(_packet(p, true), 0).gui_events.is_empty())
    expect("hold does not focus prematurely", r.advance(80).gui_events.is_empty())
    var held: Array = r.advance(220).gui_events
    expect("hold hands off once", held.size()==1 and held[0].pressed and r.advance(350).gui_events.is_empty())
    var up := r.feed(_packet(p+Vector2(76, 0), false), 380)
    expect("selection cannot become back", up.actions.is_empty() and up.gui_events.size()==1 and not up.gui_event.pressed)
    r.feed(_packet(p, true), 400)
    var drag := InputEventScreenDrag.new()
    drag.position = p + Vector2(2, 19)
    var scroll: Array = r.feed(drag, 435).gui_events
    expect("vertical scroll receives origin and full motion", scroll.size()==2 and scroll[0].position==p and scroll[0].pressed and scroll[1].relative==drag.position-p)
    r.feed(_packet(drag.position, false), 500)
    r.feed(_packet(p, true), 510)
    var second := _packet(p+Vector2(80, 40), true)
    second.index = 1
    var interrupted := r.feed(second, 520)
    second.pressed = false
    r.feed(second, 530)
    var last := r.feed(_packet(p, false), 540)
    expect("second finger discards a reservation without a phantom tap", interrupted.gui_events.is_empty() and last.gui_events.is_empty() and r.gui_primary.is_empty() and r.active_count()==0)
    r.feed(_packet(p, true), 550)
    region.id = 2
    r.configure("fullscreen", size, [region], config)
    expect("replacement app cannot inherit a reserved press", r.active_count()==0 and r.advance(820).gui_events.is_empty() and r.take_gui_releases().is_empty())

func _path(start: Vector2, offsets: Array, release: Vector2, aborted := false) -> void:
    serial += 1
    contact(start, true)
    var previous := Vector2.ZERO
    for by: Vector2 in offsets:
        move(start+by, by-previous)
        previous = by
        await process_frame
    if aborted: cancel(start+release)
    else: contact(start+release, false)
    await pause(.4)

# The page uses monotonic time even during fixed-fps replay. Keyboard focus
# is published after the settle, on the following input synchronization.
func _settled(expect_keyboard := false) -> void:
    var deadline := Time.get_ticks_msec()+1000
    while Time.get_ticks_msec()<deadline:
        if shell.page_motion.is_empty() and (not expect_keyboard or shell.touch_keyboard.visible): return
        await process_frame
    expect("page settled before next contact", false)

func run() -> void:
    if not expect("isolated profile", "--verify" in OS.get_cmdline_user_args() and OS.get_user_data_dir().get_file().begins_with("PlyraDesktopQA-")):
        finish()
        return
    _handoff()
    root.size = Vector2i(1280, 2772)
    root.content_scale_size = root.size
    shell = load("res://main.tscn").instantiate()
    shell.handheld_ui = true
    shell.keyboard_engine = DelayedDictionary.new()
    root.add_child(shell)
    current_scene = shell
    await pause(.42)
    var dp: float = shell.display_geometry.dp_scale
    var band: Rect2 = shell.display_geometry.gesture_rect
    var model: RefCounted = shell.session
    var up := Vector2.UP*121*dp
    var left := band.get_center() - Vector2(band.size.x*.5+37*dp, 9*dp)
    var right := Vector2(root.size.x-left.x, left.y)
    expect("dense layout", dp>2.9 and band.has_area())
    await pull(left-Vector2(0, 52*dp), up)
    expect("above the strip never searches", not shell._library_active())
    await pull(Vector2(6*dp, left.y), up)
    expect("corner never searches", not shell._library_active())
    await pull(left, Vector2.UP*42*dp)
    await _settled()
    expect("short lift settles", not shell._library_active() and shell.page_motion.is_empty())
    await _path(left, [], up)
    expect("coalesced left search", shell._library_active())
    shell._show_library(false, false, 0.0, true)
    await pause(.25)
    await pull(right, up)
    await _settled(true)
    expect("right search", shell._library_active() and shell.touch_keyboard.visible)
    var list_edge := Vector2(19, 330)*dp
    var scroll = shell.home_navigation.scroll
    var first: int = scroll.scroll_vertical
    await pull(list_edge, Vector2(1, -83)*dp)
    expect("library edge keeps vertical scrolling", shell._library_active() and scroll.scroll_vertical>first)
    await pull(Vector2(root.size.x-list_edge.x, list_edge.y), Vector2(-56, 3)*dp)
    expect("right library edge hides IME", shell._library_active() and not shell.touch_keyboard.visible)
    await pull(list_edge, Vector2(56, 3)*dp)
    expect("left library edge closes list", not shell._library_active())
    await _settled()
    await pull(band.get_center(), up)
    expect("center keeps overview", model.mode=="overview" and not shell._library_active())
    shell._phone_home()
    await pause(.4)
    var top := Vector2(260, 17)*dp
    await _path(top, [Vector2(8, 6)*dp, Vector2(7, 42)*dp], Vector2(7, 33)*dp)
    expect("noisy short pull and slight recoil open shade", shell.chrome_panel=="controls")
    shell._close_system_chrome()
    await pause(.35)
    await _path(Vector2(120, 48)*dp, [], Vector2(0, 47)*dp)
    expect("first sample under status row can open notifications", shell.chrome_panel=="notifications")
    shell._close_system_chrome()
    await pause(.35)
    await _path(top, [Vector2.DOWN*50*dp], Vector2.DOWN*9*dp)
    expect("retracted shade stays closed", shell.chrome_panel.is_empty() and shell.chrome_preview.is_empty())
    var id := await open("notes")
    var edge := Vector2(19, 340)*dp
    expect("start inside actual editor", shell.views[id].editor.get_global_rect().has_point(edge))
    await _path(edge, [Vector2(45, 1)*dp], Vector2(50, 1)*dp, true)
    expect("system cancel never taps editor", model.mode=="fullscreen" and not shell.touch_keyboard.visible and not shell.back_hint.visible)
    serial += 1
    contact(edge, true)
    move(edge+Vector2.RIGHT*28*dp, Vector2.RIGHT*28*dp)
    expect("preview stays dim below threshold", shell.back_hint.visible and shell.back_hint.modulate.a<.7)
    move(edge+Vector2.RIGHT*46*dp, Vector2.RIGHT*18*dp)
    expect("ready to return at full brightness", shell.back_hint.visible and is_equal_approx(shell.back_hint.modulate.a, 1.0))
    move(edge+Vector2.RIGHT*12*dp, Vector2.LEFT*34*dp)
    expect("retreat disarms the arrow", shell.back_hint.modulate.a<.7)
    contact(edge+Vector2.RIGHT*12*dp, false)
    await pause(.23)
    expect("back can be deliberately retracted", model.mode=="fullscreen" and not shell.touch_keyboard.visible)
    await _path(edge, [Vector2(11, 10)*dp, Vector2(43, 3)*dp], Vector2(34, 4)*dp)
    expect("armed back survives release recoil without IME", model.mode=="home" and not shell.touch_keyboard.visible)
    shell._fullscreen(id)
    await pause(.4)
    await tap_at(edge)
    expect("edge tap still edits", shell.touch_keyboard.visible)
    var other := Vector2(root.size.x-edge.x, edge.y)
    await _path(other, [Vector2(-48, 7)*dp], Vector2(-47, 37)*dp)
    expect("diagonal finish dismisses only IME", model.mode=="fullscreen" and not shell.touch_keyboard.visible)
    await _path(other, [], Vector2(-51, 5)*dp)
    expect("next coalesced back returns home", model.mode=="home" and not shell.touch_keyboard.visible)
    expect("no orphaned pointer or preview", shell.router.active_count()==0 and shell.router.gui_primary.is_empty() and not shell.back_hint.visible and shell.chrome_preview.is_empty())
    finish()

func finish() -> void:
    print("MOBILE_PHONE_EDGE_GESTURES ", JSON.stringify({"checks": checks, "failures": failures, "passed": failures.is_empty()}))
    quit(0 if failures.is_empty() else 1)

# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
const Insets = preload("res://scripts/display_insets.gd")
const Router = preload("res://scripts/touch_router.gd")
var cases: Array[Dictionary] = []
var failures := 0
var native_renderer := false
var source_hashes: Dictionary = {}
func _initialize() -> void:
    create_timer(25).timeout.connect(func(): check("D99_deadline", false); report(); quit(1))
    _run.call_deferred()
func check(id: String, ok: bool, data: Dictionary = {}, layer: String = "pure_geometry") -> void:
    cases.append({"case":id,"passed":ok,"layer":layer,"observation":data.duplicate(true)})
    if not ok:
        failures += 1
        push_error("MOBILE_INSETS_CASE_FAILED " + id)
func near_rect(first: Rect2, second: Rect2) -> bool:
    return first.position.is_equal_approx(second.position) and first.size.is_equal_approx(second.size)
func screen_rect(rect: Rect2, transform: Transform2D) -> Rect2:
    var points: Array[Vector2] = [transform*rect.position,transform*Vector2(rect.end.x,rect.position.y),transform*rect.end,transform*Vector2(rect.position.x,rect.end.y)]
    var low := points[0]; var high := low
    for point in points: low = low.min(point); high = high.max(point)
    return Rect2(low, high-low)
func safe_corners(rect: Rect2, transform: Transform2D, safe: Rect2) -> bool:
    for point in [rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)]:
        var mapped: Vector2 = transform*point
        if not safe.grow(0.001).has_point(mapped): return false
    return true
func settle(frames: int = 4) -> void:
    for step in range(frames): await process_frame
func _run() -> void:
    native_renderer = "--native-renderer" in OS.get_cmdline_user_args()
    check("D00_requested_renderer_layer", not native_renderer or DisplayServer.get_name() != "headless", {"display_server":DisplayServer.get_name()}, "runtime")
    for path in ["scripts/display_insets.gd","tests/mobile_display_insets.gd"]:
        var script: Script = load("res://" + path)
        source_hashes[path] = script.get_source_code().sha256_text()
    var model := Insets.new()
    var size := Vector2(432,900)
    var state: Dictionary = model.update(size,Transform2D.IDENTITY,Rect2(100,40,1200,820))
    check("D01_desktop_usable_area_not_notch", state.valid and state.safe_source == "viewport_fallback" and state.system_insets == {"left":0.0,"top":0.0,"right":0.0,"bottom":0.0})
    check("D02_separate_shell_chrome", near_rect(state.status_rect,Rect2(0,0,432,44)) and near_rect(state.gesture_rect,Rect2(0,872,432,28)) and near_rect(state.content_rect,Rect2(0,44,432,828)))
    var first_epoch: int = state.epoch
    state = model.update(size,Transform2D.IDENTITY,Rect2(100,40,1200,820))
    check("D03_identical_sample_stable", state.epoch == first_epoch and not state.cancel_gestures)
    size = Vector2(360,800)
    var transform := Transform2D(Vector2(3,0),Vector2(0,3),Vector2(120,60))
    var safe := Rect2(12,24,336,740)
    var physical_safe := screen_rect(safe,transform)
    state = model.update(size,transform,physical_safe,Rect2(),{"mobile_safe_area":true})
    check("D04_physical_density_inverse", state.valid and near_rect(state.system_safe_rect,safe) and state.system_insets == {"left":12.0,"top":24.0,"right":12.0,"bottom":36.0})
    check("D05_bottom_swipe_above_system_navigation", state.gesture_rect.end.y == safe.end.y and state.gesture_rect.size.y == 28 and not state.gesture_rect.intersects(Rect2(0,safe.end.y,size.x,size.y-safe.end.y)))
    check("D06_resize_invalidates_capture", state.cancel_gestures and state.reset_avoidance and state.epoch > first_epoch)
    state = model.update(size*2,Transform2D.IDENTITY,Rect2(24,48,672,1480),Rect2(),{"mobile_safe_area":true,"dp_scale":2.0})
    check("D07_explicit_dp_scale", state.valid and state.status_rect.size.y == 88 and state.gesture_rect.size.y == 56)
    transform = Transform2D(Vector2(0,2),Vector2(-2,0),Vector2(1600,100))
    safe = Rect2(10,30,330,720)
    state = model.update(size,transform,screen_rect(safe,transform),Rect2(),{"mobile_safe_area":true})
    check("D08_quarter_rotation_inverse", state.valid and near_rect(state.system_safe_rect,safe))
    transform = Transform2D(0.2,Vector2(180,70))
    physical_safe = screen_rect(Rect2(Vector2.ZERO,Vector2(432,900)),transform).grow(-50)
    state = model.update(Vector2(432,900),transform,physical_safe,Rect2(),{"mobile_safe_area":true})
    check("D09_arbitrary_rotation_has_safe_corners", state.valid and safe_corners(state.system_safe_rect,transform,physical_safe))
    transform = Transform2D(Vector2(1,0.15),Vector2(0.25,1),Vector2(200,-50))
    physical_safe = Rect2(220,0,400,800)
    state = model.update(Vector2(432,900),transform,physical_safe,Rect2(),{"mobile_safe_area":true})
    check("D10_shear_is_conservative", state.valid and safe_corners(state.system_safe_rect,transform,physical_safe))
    transform = Transform2D(Vector2(3,0),Vector2(0,3),Vector2(0,200))
    state = model.update(Vector2(360,600),transform,Rect2(0,0,1080,2200),Rect2(),{"mobile_safe_area":true})
    check("D11_letterbox_area_clips_to_viewport", state.valid and near_rect(state.system_safe_rect,Rect2(0,0,360,600)))
    transform = Transform2D(Vector2(2,0),Vector2(0,2),Vector2(-800,10))
    safe = Rect2(8,16,374,788)
    state = model.update(Vector2(390,844),transform,screen_rect(safe,transform),Rect2(),{"mobile_safe_area":true})
    check("D12_negative_screen_origin", state.valid and near_rect(state.system_safe_rect,safe))
    var invalid: Array[Dictionary] = [
        {"name":"D13_empty_mobile_safe","size":size,"transform":Transform2D.IDENTITY,"safe":Rect2(),"keyboard":Rect2(),"options":{"mobile_safe_area":true}},
        {"name":"D14_empty_viewport","size":Vector2.ZERO,"transform":Transform2D.IDENTITY,"safe":Rect2(),"keyboard":Rect2(),"options":{}},
        {"name":"D15_nan_size","size":Vector2(NAN,800),"transform":Transform2D.IDENTITY,"safe":Rect2(),"keyboard":Rect2(),"options":{}},
        {"name":"D16_singular_transform","size":size,"transform":Transform2D(Vector2.ZERO,Vector2(0,1),Vector2.ZERO),"safe":Rect2(),"keyboard":Rect2(),"options":{}},
        {"name":"D17_nan_transform","size":size,"transform":Transform2D(Vector2(1,0),Vector2(0,1),Vector2(NAN,0)),"safe":Rect2(),"keyboard":Rect2(),"options":{}},
        {"name":"D18_infinite_safe","size":size,"transform":Transform2D.IDENTITY,"safe":Rect2(0,0,INF,800),"keyboard":Rect2(),"options":{"mobile_safe_area":true}},
        {"name":"D19_empty_keyboard","size":size,"transform":Transform2D.IDENTITY,"safe":Rect2(),"keyboard":Rect2(),"options":{"keyboard_visible":true}},
        {"name":"D20_negative_rect","size":size,"transform":Transform2D.IDENTITY,"safe":Rect2(0,0,-1,800),"keyboard":Rect2(),"options":{}},
        {"name":"D21_offscreen_safe","size":size,"transform":Transform2D.IDENTITY,"safe":Rect2(900,900,50,50),"keyboard":Rect2(),"options":{"mobile_safe_area":true}},
        {"name":"D22_nan_dp","size":size,"transform":Transform2D.IDENTITY,"safe":Rect2(),"keyboard":Rect2(),"options":{"dp_scale":NAN}},
    ]
    for fixture in invalid:
        state = model.update(fixture.size,fixture.transform,fixture.safe,fixture.keyboard,fixture.options)
        check(fixture.name,not state.valid and not state.gesture_enabled and not state.reason.is_empty())
    size = Vector2(360,800)
    transform = Transform2D(Vector2(3,0),Vector2(0,3),Vector2(120,60))
    safe = Rect2(12,24,336,740)
    physical_safe = screen_rect(safe,transform)
    state = model.update(size,transform,physical_safe,Rect2(),{"mobile_safe_area":true})
    var base_content: Rect2 = state.content_rect
    var base_editor := Rect2(30,690,280,48)
    var keyboard := Rect2(0,520,360,280)
    state = model.update(size,transform,physical_safe,screen_rect(keyboard,transform),{"mobile_safe_area":true,"keyboard_visible":true})
    check("D23_keyboard_screen_inverse", near_rect(state.keyboard_rect,keyboard) and state.keyboard_docked and not state.gesture_enabled and state.cancel_gestures)
    check("D24_keyboard_preserves_baseline_content", near_rect(state.content_rect,base_content) and state.available_rect.end.y == 520)
    var avoidance: Dictionary = model.layout_for_focus(base_content,base_editor)
    check("D25_focus_avoids_docked_keyboard", avoidance.valid and avoidance.avoiding and not avoidance.blocked and not avoidance.editor_target_rect.intersects(keyboard) and avoidance.window_rect.end.y <= keyboard.position.y)
    var repeated: Dictionary = model.layout_for_focus(base_content,base_editor)
    check("D26_base_recompute_no_accumulated_shift", repeated == avoidance)
    state = model.update(size,transform,physical_safe,Rect2(),{"mobile_safe_area":true})
    avoidance = model.layout_for_focus(base_content,base_editor)
    check("D27_keyboard_hide_restores_base", state.cancel_gestures and state.reset_avoidance and state.gesture_enabled and not avoidance.avoiding and near_rect(avoidance.window_rect,base_content) and near_rect(avoidance.editor_target_rect,base_editor))
    state = model.update(size,transform,physical_safe,screen_rect(Rect2(0,0,360,800),transform),{"mobile_safe_area":true,"keyboard_visible":true})
    avoidance = model.layout_for_focus(base_content,base_editor)
    check("D28_full_occlusion_keeps_content", state.content_rect == base_content and not state.gesture_enabled and state.available_rect.size.y == 0 and avoidance.blocked and avoidance.window_rect == base_content)
    model.update(size,Transform2D.IDENTITY,Rect2(),Rect2(100,340,160,140),{"keyboard_visible":true})
    avoidance = model.layout_for_focus(Rect2(0,44,360,728),Rect2(120,365,120,48))
    check("D29_floating_keyboard_chooses_clear_region", avoidance.avoiding and not avoidance.blocked and not avoidance.editor_target_rect.intersects(Rect2(100,340,160,140)))
    avoidance = model.layout_for_focus(Rect2(0,44,360,728),Rect2(20,100,120,48))
    check("D30_unoccluded_editor_not_moved", not avoidance.avoiding and avoidance.scroll_delta == Vector2.ZERO)
    state = model.update(Vector2(800,360),Transform2D(Vector2(0,2),Vector2(-2,0),Vector2(900,0)),Rect2())
    check("D31_rotation_resets_old_keyboard_avoidance", state.cancel_gestures and state.reset_avoidance and not state.keyboard_visible and state.gesture_enabled)
    state = model.snapshot(); state.system_insets.left = 900
    check("D32_snapshot_isolated", model.snapshot().system_insets.left == 0)
    await gui_fixture()
    report()
    if failures == 0: print("MOBILE_DISPLAY_INSETS_PASS cases=",cases.size()," layer=","native_renderer" if native_renderer else "headless")
    quit(0 if failures == 0 else 1)

func gui_fixture() -> void:
    root.size = Vector2i(600,720); root.content_scale_size = Vector2i(600,720)
    var host := SubViewportContainer.new(); host.position = Vector2(20,30); host.size = Vector2(360,600); host.stretch = true
    root.add_child(host)
    var viewport := SubViewport.new(); viewport.size = Vector2i(360,600); viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    host.add_child(viewport)
    var panel := Panel.new(); viewport.add_child(panel)
    var field := LineEdit.new(); field.placeholder_text = ""; panel.add_child(field)
    field.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
    field.offset_left = 16; field.offset_right = -16; field.offset_top = -64; field.offset_bottom = -16
    await settle(6)
    var layout := Insets.new()
    var screen_transform: Transform2D = viewport.get_screen_transform()
    # A rendered SubViewport uses local geometry and never injects a phone
    # display safe area as if the texture were a native mobile root Window.
    var state: Dictionary = layout.update(Vector2(viewport.size),screen_transform,Rect2(80,50,100,200))
    check("D33_subviewport_fallback_not_notch", state.valid and state.system_insets == {"left":0.0,"top":0.0,"right":0.0,"bottom":0.0}, {}, "native_Control_SubViewport")
    var base: Rect2 = state.content_rect
    panel.position = base.position; panel.size = base.size
    await settle(5)
    field.grab_focus(); await settle(2)
    var original_field: Rect2 = field.get_global_rect()
    var occlusion := Rect2(0,350,360,250)
    state = layout.update(Vector2(viewport.size),screen_transform,Rect2(),screen_rect(occlusion,screen_transform),{"keyboard_visible":true})
    var avoidance: Dictionary = layout.layout_for_focus(base,original_field)
    panel.position = avoidance.window_rect.position; panel.size = avoidance.window_rect.size
    await settle(5)
    check("D34_native_editor_reflows_above_keyboard", avoidance.avoiding and not field.get_global_rect().intersects(occlusion) and viewport.gui_get_focus_owner() == field, {}, "native_Control_SubViewport")
    state = layout.update(Vector2(viewport.size),screen_transform)
    avoidance = layout.layout_for_focus(base,original_field)
    panel.position = avoidance.window_rect.position; panel.size = avoidance.window_rect.size
    await settle(5)
    check("D35_native_editor_hide_restores_rect_focus", state.cancel_gestures and near_rect(field.get_global_rect(),original_field) and viewport.gui_get_focus_owner() == field, {}, "native_Control_SubViewport")
    var router := Router.new()
    router.configure("fullscreen",Vector2(360,600),[{"id":1,"role":"app_content","rect":Rect2(0,0,360,600)}])
    var touch := InputEventScreenTouch.new(); touch.index = 41; touch.pressed = true; touch.position = original_field.get_center()
    var down: Dictionary = router.feed(touch)
    for event in down.gui_events: viewport.push_input(event,true)
    state = layout.update(Vector2(600,360),Transform2D.IDENTITY)
    if state.cancel_gestures:
        router.cancel_all("display_geometry_changed")
        for event in router.take_gui_releases(): viewport.push_input(event,true)
    touch = touch.duplicate(); touch.pressed = false
    var up: Dictionary = router.feed(touch)
    check("D36_display_change_drains_native_capture", router.active_count() == 0 and up.actions.is_empty() and up.gui_events.is_empty(), {}, "native_Control_SubViewport")
    if native_renderer:
        await RenderingServer.frame_post_draw
        var native_layout := Insets.new()
        var root_transform: Transform2D = root.get_screen_transform()
        var root_viewport_size: Vector2 = root.get_visible_rect().size
        var root_safe := Rect2(Vector2.ZERO,root_viewport_size)
        var sample: Dictionary = native_layout.update(root_viewport_size,root_transform,DisplayServer.get_display_safe_area())
        check("D37_native_root_fallback_geometry", sample.valid and sample.system_safe_rect == root_safe, {"display_server":DisplayServer.get_name(),"transform":[root_transform.x.x,root_transform.x.y,root_transform.y.x,root_transform.y.y,root_transform.origin.x,root_transform.origin.y]}, "native_renderer_root_Window")
        var injected := Rect2(8,18,root_viewport_size.x-16,root_viewport_size.y-36)
        sample = native_layout.update(root_viewport_size,root_transform,screen_rect(injected,root_transform),Rect2(),{"mobile_safe_area":true})
        check("D38_native_root_injected_inverse", sample.valid and near_rect(sample.system_safe_rect,injected), {}, "native_renderer_root_Window")
    host.queue_free(); await settle(4)

func report() -> void:
    var directory := ProjectSettings.globalize_path("res://../../docs/mobile/evidence/insets")
    DirAccess.make_dir_recursive_absolute(directory)
    var layer := "native" if native_renderer else "headless"
    var result := {"engine":Engine.get_version_info().string,"display_server":DisplayServer.get_name(),"passed":failures == 0,"failure_count":failures,"cases":cases,"source_sha256":source_hashes,"limitations":["Injected safe/keyboard rectangles","No Android or iOS hardware safe-area API acceptance","No actual screen keyboard","No system IME preedit"],"layer":layer}
    var file := FileAccess.open(directory.path_join(layer+".json"),FileAccess.WRITE)
    if file != null: file.store_string(JSON.stringify(result,"  ")); file.close()

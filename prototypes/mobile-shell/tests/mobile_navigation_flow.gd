# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Real Root/native fields/raw touch and explicit offline fixture projection.
const LinuxCatalogue=preload("res://scripts/platform/linux_catalogue.gd")
const Registry=preload("res://scripts/platform/application_registry.gd")
const Defaults=preload("res://scripts/home_tile_defaults.gd")
const Grid=preload("res://scripts/home_grid.gd")
var shell: Node3D
var checks: Array=[]
var failures:=0
var finished:=false
var serial:=97400
var notes: Control

func _initialize() -> void:
    create_timer(28.0).timeout.connect(func():
        if not finished: check("bounded_deadline",false);finish())
    run.call_deferred()
func check(label: String,passed: bool) -> bool:
    checks.append({"case":label,"passed":passed})
    if not passed: failures+=1;print("FAIL MOBILE_NAVIGATION ",label)
    return passed
func require(label: String,passed: bool) -> bool:
    if check(label,passed): return true
    finish();return false
func settle(frames: int=5) -> void:
    for _frame in frames:
        if finished: return
        await process_frame
func touch(at: Vector2,id: int,pressed: bool,canceled: bool=false) -> void:
    var e:=InputEventScreenTouch.new();e.position=at;e.index=id;e.pressed=pressed;e.canceled=canceled
    root.push_input(e,true)
func drag(at: Vector2,delta: Vector2,id: int) -> void:
    var e:=InputEventScreenDrag.new();e.position=at;e.relative=delta;e.index=id
    root.push_input(e,true)
func tap(at: Vector2) -> void:
    serial+=1;touch(at,serial,true);await process_frame
    touch(at,serial,false);await settle()
func swipe(start: Vector2,end: Vector2,canceled: bool=false) -> void:
    serial+=1;touch(start,serial,true);await process_frame
    drag(end,end-start,serial);await process_frame
    touch(end,serial,false,canceled);await settle(8)
func key(code: Key) -> void:
    for down in [true,false]:
        var e:=InputEventKey.new();e.keycode=code;e.physical_keycode=code;e.pressed=down
        root.push_input(e,true);await process_frame
    await settle()
func reopen_notes() -> void:
    shell.session.fullscreen(notes.window_id)
    await settle(8)
func projection(records: Array) -> PackedByteArray:
    return JSON.stringify({"schema":"plyra.mobile.linux-desktop-catalog","version":1,"backend_id":"linux-desktop","registry_ready":true,"registry_catalogue":records}).to_utf8_buffer()
func run() -> void:
    Engine.max_fps=240;root.size=Vector2i(432,900);root.content_scale_size=Vector2i(432,900);root.gui_embed_subwindows=true
    if not require("private_profile_and_explicit_fixture",OS.get_user_data_dir().get_file().begins_with("PlyraMobileNavigation-") and "--linux-catalog" in OS.get_cmdline_user_args()): return
    shell=load("res://scripts/shell.gd").new();root.add_child(shell);await settle(16)
    if not require("actual_startup_linux_projection_loaded",shell.linux_catalogue.snapshot().status=="ready" and shell.linux_catalogue.snapshot().count==2): return
    check("settings_compact_next_to_terminal",shell.home_tile_spans.get("builtin:settings")==1 and shell.home_tile_spans.get("builtin:terminal")==1)
    check("settings_real_builtin_launchable",shell.registry.resolve("builtin:settings").launchable)
    var old_positions: Dictionary={"builtin:notes":{"column":0,"row":0},"builtin:chat":{"column":0,"row":2},"builtin:settings":{"column":0,"row":4},"builtin:files":{"column":1,"row":4}}
    var old_prefs: Dictionary={"home_tile_positions":old_positions,"home_tile_sizes":{}}
    var before_prefs:=old_prefs.duplicate(true)
    var old_spans:=Defaults.spans(old_prefs)
    check("position_only_old_settings_keeps_small",old_spans["builtin:settings"]==1 and old_prefs==before_prefs)
    var old_entries: Array=[]
    for app in Registry.BUILTIN_IDS: old_entries.append({"key":"builtin:"+app,"span":old_spans.get("builtin:"+app,2)})
    var old_grid:=Grid.new()
    check("position_only_old_layout_has_no_anchor_fallback",old_grid.configure(old_entries,Rect2(0,44,432,800),1,old_positions,false))
    var new_prefs: Dictionary={"home_tile_positions":old_positions,"home_tile_sizes":Defaults.sizes_for_layout_save({},Defaults.SPANS)}
    check("compact_settings_and_wide_clock_stable_after_position_save",Defaults.spans(new_prefs)["builtin:settings"]==1 and Defaults.spans(new_prefs)["builtin:clock"]==4)
    old_prefs.home_tile_sizes={"builtin:settings":2}
    check("explicit_user_size_wins",Defaults.spans(old_prefs)["builtin:settings"]==2)
    var home_keys: Array=[]
    for home_tile in shell.tiles: home_keys.append(home_tile.get_meta("app"))
    check("offline_apps_join_real_home_tiles",home_keys.size()==Registry.BUILTIN_IDS.size()+2
        and home_keys.has("external:linux-desktop:desktop.fixture_firefox")
        and home_keys.has("external:linux-desktop:desktop.fixture_terminal"))
    for ref in ["desktop.fixture_firefox","desktop.fixture_terminal"]:
        var meta: Dictionary=shell.registry.resolve("external:linux-desktop:"+ref)
        check("offline_not_launchable_"+ref,not meta.is_empty() and not meta.available and not meta.launchable and meta.host_epoch.is_empty())
        check("model_refuses_offline_launch_"+ref,shell.session.launch(meta.key)==-1)
    var catalog:=LinuxCatalogue.new()
    var entries: Array=[{"app_ref":"desktop.fixture_test","title":"Fixture [b]文字[/b]","kind":"external"}]
    check("literal_metadata_projection",catalog.decode(projection(entries)))
    var before:=catalog.entries()
    check("duplicate_json_rejected",not catalog.decode('{"schema":"a","schema":"b"}'.to_utf8_buffer()) and catalog.entries()==before)
    var injected: Dictionary=JSON.parse_string(projection(entries).get_string_from_utf8())
    injected.exec_raw="ignored authority"
    check("exec_key_refused",not catalog.decode(JSON.stringify(injected).to_utf8_buffer()) and catalog.entries()==before)
    injected.erase("exec_raw");injected.version=2
    check("unknown_version_refused",not catalog.decode(JSON.stringify(injected).to_utf8_buffer()) and catalog.entries()==before)
    var oversized:=PackedByteArray();oversized.resize(32769);oversized.fill(65)
    check("bounded_file_projection",not catalog.decode(oversized))
    var registry:=Registry.new()
    check("offline_atomic_metadata_import",registry.import_offline_catalogue("linux-desktop",entries))
    var registry_before:=registry.entries()
    check("duplicate_app_refs_refuse_keep_registry",not registry.import_offline_catalogue("linux-desktop",entries+entries) and registry.entries()==registry_before)
    var tile: Node3D=shell.tiles[0]
    await tap(shell._tile_hit_rect(tile).get_center())
    var deadline:=Time.get_ticks_msec()+6500
    while not finished and (shell.session.mode!="fullscreen" or not shell.deployment.is_empty() or shell.expanding_id>=0) and Time.get_ticks_msec()<deadline: await process_frame
    await settle(10)
    if not require("natural_raw_notes_launch",shell.session.mode=="fullscreen" and shell.deployment.is_empty() and shell.expanding_id<0): return
    notes=shell.views.get(shell.session.focused)
    if not require("actual_native_notes_control",is_instance_valid(notes) and is_instance_valid(notes.editor)): return
    await tap(notes.editor.get_global_rect().get_center());await settle(8)
    if not require("automatic_keyboard_precondition",shell.touch_keyboard.visible and shell.text_session.editor==notes.editor): return
    # A cold pack checks the Rime tables on a worker. Frame counts are not a
    # readiness signal, especially on the headless renderer with no vsync.
    deadline=Time.get_ticks_msec()+5000
    while not finished and shell.keyboard_engine_pending and shell.text_session.editor==notes.editor and Time.get_ticks_msec()<deadline:
        await process_frame
    var engine: Dictionary=shell.keyboard_controller.view()
    if not require("chinese_engine_ready_for_focused_notes",not shell.keyboard_engine_pending and shell.text_session.editor==notes.editor and engine.get("engine_available",false) and engine.get("authorized",false)): return
    for letter in "ni":
        var button: Button=shell.touch_keyboard.key_buttons().get("letter-"+letter)
        if not require("actual_key_visible_"+letter,is_instance_valid(button) and button.is_visible_in_tree()): return
        await tap(button.get_global_rect().get_center())
    if not require("actual_chinese_composition_precondition",shell.keyboard_controller.has_composition()): return
    var native_before: String=notes.editor.text
    var area: Rect2=shell.session.display_area()
    var y: float=area.position.y+150
    await swipe(Vector2(area.position.x+2,y),Vector2(area.position.x+90,y))
    check("left_back_cancels_preedit_hides_keyboard_keeps_window",not shell.keyboard_controller.has_composition() and not shell.touch_keyboard.visible and shell.session.mode=="fullscreen" and notes.editor.text==native_before)
    check("edge_feedback_retires_after_release",not shell.back_hint.visible and shell.router.active_count()==0)
    await swipe(Vector2(area.end.x-2,y),Vector2(area.end.x-90,y))
    check("right_back_returns_home_retains_notes",shell.session.mode=="home" and shell.session.windows.has(notes.window_id) and notes.editor.text==native_before)
    await swipe(Vector2(430,240),Vector2(342,240))
    check("home_horizontal_gesture_stays_home",shell.session.mode=="home" and shell.session.windows.size()==1)
    await reopen_notes()
    check("model_resume_retires_horizontal_list",not shell.library_open and shell.page_motion.is_empty() and shell.home_offset<=shell._home_end())
    await swipe(Vector2(2,y),Vector2(90,y),true)
    check("canceled_edge_cannot_return_home",shell.session.mode=="fullscreen" and not shell.back_hint.visible)
    serial+=2;touch(Vector2(2,y),serial,true);await process_frame
    drag(Vector2(90,y),Vector2(88,0),serial);await process_frame
    touch(Vector2(200,y),serial+1,true);await process_frame
    touch(Vector2(90,y),serial,false);touch(Vector2(200,y),serial+1,false);await settle()
    check("multiple_contacts_cancel_back",shell.session.mode=="fullscreen" and shell.router.active_count()==0 and not shell.back_hint.visible)
    await key(KEY_BACK)
    if shell.session.mode!="home": await key(KEY_BACK)
    check("android_back_key_uses_same_navigation",shell.session.mode=="home" and shell.session.windows.has(notes.window_id))
    check("android_default_quit_on_back_disabled",not ProjectSettings.get_setting("application/config/quit_on_go_back",true))
    await reopen_notes()
    shell.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
    shell.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
    await settle()
    check("injected_platform_back_notification_retains_window",shell.session.mode=="home" and shell.session.windows.has(notes.window_id))
    await reopen_notes()
    var bottom: Rect2=shell.display_geometry.get("gesture_rect",Rect2())
    await swipe(bottom.get_center(),bottom.get_center()-Vector2(0,90))
    check("bottom_center_opens_recents",shell.session.mode=="overview" and shell.overview.visible)
    await swipe(Vector2(2,y),Vector2(90,y))
    check("recents_back_restores_origin",shell.session.mode=="fullscreen" and shell.session.focused==notes.window_id)
    await swipe(Vector2(2,y),Vector2(90,y))
    check("second_back_keeps_window_returns_home",shell.session.mode=="home" and shell.session.windows.has(notes.window_id))
    await key(KEY_E)
    check("home_edit_precondition",shell.home_editing)
    await swipe(Vector2(2,y),Vector2(90,y))
    check("home_edit_edge_back_cancels_without_launch",not shell.home_editing and shell.session.mode=="home" and shell.session.windows.size()==1)
    var id: int=shell.session.launch("settings");shell.session.finish_launch(id);await settle(10)
    var settings: Control=shell.views.get(id)
    check("actual_settings_view_with_catalogue_summary",is_instance_valid(settings) and settings.linux_catalogue_status.get("count")==2 and settings.body.get_child_count()>0)
    shell.session.resize(Vector2(844,390));root.size=Vector2i(844,390);await settle(12)
    area=shell.session.display_area();y=area.position.y+minf(100,area.size.y*.5)
    await swipe(Vector2(area.end.x-2,y),Vector2(area.end.x-90,y))
    check("landscape_right_back",shell.session.mode=="home")
    finish()
func finish() -> void:
    if finished: return
    finished=true
    print("MOBILE_NAVIGATION_FLOW "+JSON.stringify({"suite":"mobile_navigation_flow","checks":checks,"failures":failures,"passed":failures==0,"actual_root":true,"raw_injected_touch":true,"offline_catalogue_fixture":true,"linux_installed_packages":false,"external_launch":false,"hardware_touch":false,"phone":false}))
    quit(0 if failures==0 else 1)

# FVPROV1 12636 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIyMWRiNDU3ZDVhZDM3ZmM2ZDBlMmE0ZGU3YzU1ZDJmMjJlYzUxNDY4NTE4ZTNhMWI0NzI5Y2Q0NjRjNzFjOGVjIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3Rlc3RzL21vYmlsZV9uYXZpZ2F0aW9uX2Zsb3cuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI5ZWE3YmY2NjJlOTBhYzI3MTQ1ZTllOTQyZGJiZDYyNDM0YWUwOGE2NjE5MmE5OWQ5ZGFiZWQzNzVjYzdjNjZlMmRlMjQxMDEzZGE0YzE4MjEzZjJiMTA3NGQ2NzgzZjkwNzQyNzJiZjMwZWExOWU1ZGMyMmU5ZWRjMjI1MTAwOCJ9XX1d FVPROV1-END

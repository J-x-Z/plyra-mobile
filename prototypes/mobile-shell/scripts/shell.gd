# SPDX-License-Identifier: GPL-3.0-only
extends Node3D
const PhoneMotion=preload("res://scripts/phone_motion.gd")
const Model=preload("res://scripts/session_model.gd")
const AppView=preload("res://scripts/application_view.gd")
const Geometry=preload("res://scripts/geometry.gd")
const TextSession=preload("res://scripts/text_input_session.gd")
const ChatSession=preload("res://scripts/shared/chat_session.gd")
const ChatReaper=preload("res://scripts/shared/chat_worker_reaper.gd")
const MobileTheme=preload("res://scripts/mobile_theme.gd")
const GuiMetrics=preload("res://scripts/gui_metrics.gd")
const StartVisualTokens=preload("res://scripts/start_visual_tokens.gd")
const Store=preload("res://scripts/storage/mobile_store.gd")
const ApplicationHost=preload("res://scripts/platform/application_host.gd")
const LinuxViews=preload("res://scripts/platform/linux_view_backend.gd")
const LinuxSystem=preload("res://scripts/platform/linux_system_provider.gd")
const ComputerScene=preload("res://scripts/platform/computer_scene_session.gd")
const Insets=preload("res://scripts/display_insets.gd")
const Recovery=preload("res://scripts/storage/storage_recovery.gd")
const InputMethod=preload("res://scripts/ime/input_method_broker.gd")
const CandidateStrip=preload("res://scripts/ime/candidate_strip.gd")
const TouchKeyboard=preload("res://scripts/ime/mobile_keyboard.gd")
const KeyboardController=preload("res://scripts/ime/mobile_keyboard_controller.gd")
const RimeEngine=preload("res://scripts/ime/rime_local_engine.gd")
const KeyboardDispatcher=preload("res://scripts/ime/mobile_keyboard_dispatcher.gd")
const HomeNavigation=preload("res://scripts/home_navigation.gd")
const LaunchCard=preload("res://scripts/launch_card.gd")
const TileTurn=preload("res://scripts/home_tile_turn.gd")
const Calculation=preload("res://scripts/calculation.gd")
const HomeFace=preload("res://scripts/home_face.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const HomeGrid=preload("res://scripts/home_grid.gd")
const HomeManipulation=preload("res://scripts/home_manipulation.gd")
const HomeInputHistory=preload("res://scripts/home_input_history_policy.gd")
const DynamicWallpaper=preload("res://scripts/dynamic_wallpaper.gd")
const Acrylic=preload("res://scripts/ui_acrylic.gd")
const PopupAcrylicBridge=preload("res://scripts/popup_acrylic_bridge.gd")
const HomeTileDefaults=preload("res://scripts/home_tile_defaults.gd")
const HomeHitResolver=preload("res://scripts/home_hit_resolver.gd")
const Registry=preload("res://scripts/platform/application_registry.gd")
const PreferencesCodec=preload("res://scripts/storage/preferences_codec.gd")
const ApplicationWindows=preload("res://scripts/platform/application_window_driver.gd")
const ApplicationCleanup=preload("res://scripts/platform/retired_application_cleanup.gd")
const ScenePresentation=preload("res://scripts/platform/computer_scene_presentation.gd")
const SceneCameraFit=preload("res://scripts/platform/scene_camera_fit.gd")
const NoticeLayout=preload("res://scripts/notification_layout.gd")
const LinuxCatalogue=preload("res://scripts/platform/linux_catalogue.gd")
const SystemChromeModel=preload("res://scripts/system_chrome_model.gd")
const SystemChromeView=preload("res://scripts/system_chrome_view.gd")
const SessionActivity=preload("res://scripts/platform/session_activity_model.gd")
const Notifications=preload("res://scripts/notification_model.gd")
const FramePolicy=preload("res://scripts/platform/process_frame_policy.gd")
const IdleRenderScheduler=preload("res://scripts/platform/idle_render_scheduler.gd")
const Localization=preload("res://scripts/localization.gd")
const DataAccess=preload("res://scripts/data_access_model.gd")
const ExternalApplicationSurface=preload("res://scripts/platform/external_application_surface.gd")
const ScreenPowerController=preload("res://scripts/screen_power_controller.gd")
const SideKeys=preload("res://scripts/platform/side_keys.gd")
const SideSheet=preload("res://scripts/side_sheet.gd")
var side_keys:=SideKeys.new()
var side_sheet:SideSheet
const TapFeedback=preload("res://scripts/tap_feedback.gd")
var tap_feedback:TapFeedback
const ScreenLock=preload("res://scripts/lock/screen_lock.gd")
var lock_screen:ScreenLock
const WorkspacePresentation=preload("res://scripts/workspace_gesture_presentation.gd")
const GuiScrollRetirement=preload("res://scripts/gui_scroll_retirement.gd")
var workspace_presentation:=WorkspacePresentation.new()
var gui_scroll_retirement: Node
var workspace_handoff:=Rect2()
var workspace_regrab: Dictionary={}
var session:=Model.new()
var screen_power:ScreenPowerController
var registry:=session.application_registry
var linux_catalogue:=LinuxCatalogue.new()
var system_status:=SystemChromeModel.new()
var interface_audio:=preload("res://scripts/platform/interface_audio.gd").new()
var platform_session:=SessionActivity.new()
var notifications:=Notifications.new()
var linux_notices:=preload("res://scripts/platform/linux_notifications.gd").new()
var banner_id:=0
var notification_handlers: Dictionary={}
var frame_policy:=FramePolicy.new()
var idle_render_scheduler:=IdleRenderScheduler.new()
var phone_render_budget:=preload("res://scripts/platform/phone_render_budget.gd").new()
var frame_budget_handler: Callable
var data_access:=DataAccess.new()
var data_intents: Dictionary={}
var data_provider_factory: Callable
var data_factory_revision:=0
var data_factory_calling:=false
var data_reconnect_due:=0.0
var foreground_transitioning:=false
var foreground_pending: Variant=null
var system_provider_factory: Callable
var system_reconnect_due:=0.0
var system_reconnect_attempt:=0
var system_factory_revision:=0
var system_factory_calling:=false
var geometry_provider: Callable
var geometry_polling:=false
var geometry_activity_revision:=0
var system_chrome: Control
var chrome_panel:=""
var chrome_preview:=""
var chrome_progress:=1.0
var chrome_drag_rect:=Rect2()
var chrome_protected_rects: Array=[]
var chrome_refresh_queued:=false
var chrome_poll_due:=0.0
var local_notices: Array[Dictionary]=[]
var next_notice_id:=1
var clock_button: Button
@onready var device_indicators:=preload("res://scripts/desktop_indicators.gd").new()
@onready var notification_mark:=Panel.new()
var controls_button: Button
var home_keyboard_index:=-1
var home_semantics: Control
var launch_card: LaunchCard
var home_semantic_buttons: Array[Button]=[]
var home_turns:Array[TileTurn]=[]
const LiveFolders=preload("res://scripts/live_folders.gd")
var live_folders:=LiveFolders.new()
var folder_sheet:=preload("res://scripts/folder_sheet.gd").new()
var folder_target:=-1
var folder_since:=0
const FOLDER_WAIT:=270
var turn_owner:TileTurn
var tile_calculation:=Calculation.new()
var tile_calculator_id:=-1
var catalogue_queued:=false
var catalogue_waiting:=false
var router: RefCounted
var text_session:=TextSession.new()
var keyboard_controller:=KeyboardController.new()
var keyboard_engine:=RimeEngine.new()
var keyboard_engine_attempted:=false
var keyboard_engine_pending:=false
var _input_depth:=0
var keyboard_engine_owner: WeakRef
var _keyboard_plan_frame:=-1
var keyboard_dispatcher:=KeyboardDispatcher.new()
var chat_session:=ChatSession.new()
var application_host:=ApplicationHost.new()
var linux_views:=LinuxViews.new()
var manual_rescan:=false
var application_windows:=ApplicationWindows.new()
var application_cleanup:=ApplicationCleanup.new()
var application_cleanup_refresh_queued:=false
var window_retirement_depth:=0
var window_restack_queued:=false
var driver_suppressed_id:=-1
var shutting_down:=false
var quitting:=false
var chat_reaper: Node
var computer_scene:=ComputerScene.new()
var scene_presentation: Node3D
var scene_owned:=false
var scene_displayed:=false
var scene_syncing:=false
var stage_floor: MeshInstance3D
var wallpaper: RefCounted
var scene_return: Button
var scene_notice: Label
var display_insets:=Insets.new()
var input_method:=InputMethod.new()
var candidate_strip: Control
var touch_keyboard: Control
var keyboard_fallback: PanelContainer
var keyboard_fallback_text: Label
var keyboard_fallback_dismiss: Button
var keyboard_fallback_system: Button
var keyboard_fallback_epoch:=-1
var keyboard_fallback_geometry: Array=[]
var platform_display_geometry: Dictionary={}
var keyboard_dismissed_epoch:=-1
var local_keyboard_signature: Array=[]
var applied_keyboard_mode:="system"
var display_geometry: Dictionary={}
var platform_geometry_override: Dictionary={}
var platform_poll_due:=0.0
var keyboard_bases: Dictionary={}
var keyboard_focus_epoch:=-1
var backgrounded:=false
var application_paused:=false
var application_unfocused:=false
var foreground_activity_epoch:=0
var window_unfocused:=false
var window_focus_epoch:=0
var window_input_retiring:=false
var window_input_releases: Array[InputEvent]=[]
var last_clock_minute:=-1
var live_clock_on_screen:=false
var popup_bridges: Dictionary={}
var popup_visuals: Node
var base_tile_yaw:=0.0
var layout_queued:=false
var layout_focus_owner_id:=0
var expanding_id:=-1
var expansion_tween: Tween
const AppLens=preload("res://scripts/application_lens.gd")
var application_lens: Panel
var departure_tween: Tween
var transition_epoch:=0
var transition_mode:=""
var transition_rect:=Rect2()
var pref_restore_failed:=false
var pref_fingerprint:=Store.MISSING
var pref_recovery_fingerprint:=""
var pref_save_error: Error=OK
var pref_dirty:=false
var pref_save_deadline_ms:=-1
const LIVE_PREFERENCE_DELAY_MS:=250
var workspace_geometry_depth:=0
var workspace_geometry_focus:=-1
var workspace_geometry_owner:=-1
var quit_layout_baseline: Dictionary={}
var camera: Camera3D
var home_camera_near:=0.05
var home_camera_far:=4000.0
var environment: Environment
var home_contents: Node3D
var tiles: Array[Node3D]=[]
var views: Dictionary={}
var _first_layouts:Dictionary={}
var retired_documents: Dictionary={}
var ui: Control
var windows_layer: Control
var application_wash: Panel
var status_bar: PanelContainer
var clock_label: Label
var mode_label: Label
@onready var workspace_locator:=preload("res://scripts/workspace_locator.gd").new()
var workspace_flight:Tween
var notice: Label
var notice_panel: Panel
@onready var notice_banner:=preload("res://scripts/notification_banner.gd").new()
var notice_epoch:=0
var notice_layout_queued:=false
var notice_layout_signature: Array=[]
var notice_layout_state: Dictionary={}
var hint: Label
var back_hint: PanelContainer
var back_hint_arrow: Label
var last_platform_back_frame:=-1
var deployment: Dictionary={}
var home_grid:=HomeGrid.new()
var home_hit_resolver:=HomeHitResolver.new()
var home_display_rect:=Rect2()
var home_world_width:=1.0
var home_origin:=0.0
const DEFAULT_HOME_TILE_SPANS=HomeTileDefaults.SPANS
var home_tile_spans:=DEFAULT_HOME_TILE_SPANS.duplicate(true)
var home_offset:=0.0
var home_velocity:=0.0
var home_press_ticket: Dictionary={}
var home_press_index:=-1
var home_manipulation:=HomeManipulation.new()
var home_input_history: Node
const MAX_RETIRED_HOME_MOUSE:=64
var home_retired_native_mouse: Dictionary={}
var home_native_mouse_overflow:=false
var home_motion_world_per_dp:=1.0
var home_motion_render_dirty:=false
var home_editing:=false
var home_selection:=""
var home_navigation: Control
var library_open:=false
# Search is a temporary vertical presentation of the same app index. The
# horizontal world coordinate never travels to the end of a long Start grid.
var library_lift:=-1.0
var library_dimmed:=false
# Only an explicit Settings → Photos handoff can return to that caller.
# No app history, document or query is written to the layout.
var photo_caller:Dictionary={}
var _handset_chain:Array=[]
var _handset_changing:=false
var library_focus_due:=false
var page_motion: Dictionary={}
var page_start:=0.0
var allow_library_pull:=true
var library_return_offset:=-1.0
var home_drag: Dictionary={}
var home_edit_done: Button
var home_edit_overlay: Control
var elapsed:=0.0
var save_due:=-1.0
var gui_dispatch:=false
var preferences:=PreferencesCodec.defaults()
var preference_document:=PreferencesCodec.default_document()
var pref_path:="user://mobile-settings-v1.json"
var isolation:=false
var applied_gui_scale:=-1.0
var _pull_return:Tween
const PerformanceFeed=preload("res://scripts/performance_feed.gd")
var performance_feed:PerformanceFeed
var handheld_ui:=OS.get_name() in ["Android","iOS"]
var desktop_tiles:=false
var output_profile:=""
var sibling_owner:Callable

func _live_tiles() -> bool:
    return handheld_ui or desktop_tiles
@onready var overview:=preload("res://scripts/phone_overview.gd").new()
func _ready() -> void:
    if screen_power==null:screen_power=ScreenPowerController.new()
    add_to_group("plyra_mobile_shells")
    _ensure_chat_reaper()
    chat_session.worker_owner_available.connect(_keep_chat_owner)
    for argument in OS.get_cmdline_user_args():
        if argument=="--verify": isolation=true
        if argument=="--plyra-handheld": handheld_ui=true
    session.handheld=handheld_ui
    performance_feed=PerformanceFeed.new()
    performance_feed.allowed=_performance_visible
    add_child(performance_feed)
    if isolation:
        session.storage_path="user://verification-layout-%d.json" % OS.get_process_id()
        pref_path="user://verification-settings-%d.json" % OS.get_process_id()
    if not output_profile.is_empty():
        var suffix:="-"+output_profile.sha256_text().left(16)+".json"
        session.storage_path=session.storage_path.get_basename()+suffix
        pref_path=pref_path.get_basename()+suffix
    system_status.changed.connect(_queue_system_chrome_refresh)
    platform_session.changed.connect(_platform_session_changed)
    notifications.changed.connect(_notification_cache_changed)
    notifications.action_requested.connect(_notification_action)
    frame_policy.budget_requested.connect(_frame_budget_requested)
    idle_render_scheduler.bind(self)
    # On Wayland, unbuffered input can reach _input from inside Godot's
    # process_events(), before its emulated VSync checks for a frame callback.
    # Switching off dirty gating there skips the idle surface commit and can
    # stall until the next input. _process applies the same latest budget after
    # event dispatch, still before this frame draws. Keep input itself immediate.
    if DisplayServer.get_name().to_lower()!="wayland":
        frame_policy.changed.connect(idle_render_scheduler.update)
    data_access.changed.connect(_data_access_changed)
    data_access.request_completed.connect(_data_access_completed)
    if handheld_ui:
        # Seed the same known in-memory fields as the first write. A stored
        # explicit light theme still wins when preferences are loaded.
        preferences["dark"]=true
        preference_document.preferences["dark"]=true
        if DynamicWallpaper.Field.available():
            preferences["wallpaper"]="veil"
            preference_document.preferences["wallpaper"]="veil"
    _load_preferences()
    Localization.activate(preferences.get("locale","zh_CN"))
    interface_audio.start(handheld_ui and OS.get_name()=="Linux" and AudioServer.get_driver_name()=="ALSA")
    _load_linux_catalogue_arguments()
    # Install before the UI so it outlives native fields during reverse tree
    # teardown. A held key can still retire while a parent has locked children.
    gui_scroll_retirement=GuiScrollRetirement.new()
    add_child(gui_scroll_retirement)
    _build_stage()
    _build_interface()
    add_child(screen_power)
    screen_power.changed.connect(_screen_power_changed)
    screen_power.start(int(preferences.get("screen_idle_seconds",300)),not isolation)
    scene_presentation=ScenePresentation.new();add_child(scene_presentation)
    computer_scene.changed.connect(_computer_scene_changed)
    scene_presentation.changed.connect(_computer_scene_changed)
    scene_presentation.bind_session(computer_scene)
    application_windows.bind(application_host,registry)
    application_windows.ready.connect(_external_ready)
    application_windows.failed.connect(_external_failed)
    application_windows.closed.connect(_external_closed)
    application_cleanup.bind(application_windows,Callable(self,"_application_owner_retired"))
    application_cleanup.changed.connect(_queue_application_cleanup_refresh)
    registry.changed.connect(_queue_catalogue_refresh)
    registry.sync_host(application_host)
    if linux_views.start(LiveFolders.preferred_apps(preferences)):
        linux_views.icon_ready.connect(_linux_icon_ready)
        linux_views.artwork_ready.connect(_queue_catalogue_refresh)
        linux_views.scan_finished.connect(_linux_scan_done)
        application_host.request_timeout_ms=14000
        linux_views.density=maxf(applied_gui_scale,1.0)
        inject_application_backend(linux_views)
        if "--no-session-clipboard" not in OS.get_cmdline_user_args():
            install_data_access_factory(func():return linux_views.session_clipboard(_clipboard_focused_view))
        if linux_notices.start(linux_views,notifications):
            linux_notices.banner.connect(_linux_banner)
    # Catalogue discovery can fail independently of a verified controls
    # helper. A failed application scan must not remove the device pages.
    if "--plyra-system-controls" in OS.get_cmdline_user_args() and not linux_views.system_helper().is_empty():
        install_system_status_factory(func():return LinuxSystem.new(linux_views))
    if ResourceLoader.exists("res://scripts/touch_router.gd"):
        router=load("res://scripts/touch_router.gd").new()
        # Home motion observes context retirement without changing any Host,
        # native Window, GUI-release or IME lifecycle consumer.
        router.home_context_canceled.connect(_cancel_home_motion)
        router.home_context_canceled.connect(_home_press_canceled)
        router.workspace_context_canceled.connect(_cancel_workspace_preview)
    session.changed.connect(_session_changed)
    session.window_removed.connect(_remove_view)
    if not session.restore(): _message("布局文件无法读取，原文件已保留。")
    _resize()
    get_viewport().size_changed.connect(_resize)
    get_window().focus_exited.connect(_window_focus_exited)
    get_window().focus_entered.connect(_window_focus_entered)
    _session_changed()
    if handheld_ui and lock_screen.pin.protected:_lock("lock")
    quit_layout_baseline=session.snapshot().duplicate(true)
    call_deferred("_resolve_window_focus",window_focus_epoch)
    # This independent Home-only policy owns a reversible process input lease.
    # It drains old queued packets on a later process frame while this Shell
    # refuses Home pointers, never inside Session/Window registration callbacks.
    home_input_history=HomeInputHistory.new();add_child(home_input_history)
    home_input_history.home_input_unavailable.connect(_home_input_history_unavailable)
    home_input_history.bind_shell(self,session)
    if handheld_ui and _native_wayland_touch_activation_available() and get_viewport()==get_tree().root and get_tree().get_nodes_in_group("plyra_mobile_shells").size()==1:
        _prepare_first_layouts()
        if RenderingServer.get_current_rendering_method()=="mobile":
            phone_render_budget.prepare_materials(self,preferences.reduce_transparency,wallpaper.kind)
            lock_screen.prepare_optics()
    print("MOBILE_SHELL_READY touch_first=true external_backend=%s scene_transport=unavailable"%("unavailable" if linux_views.launch_status=="disabled" else linux_views.launch_status))
# Density-scaled native controls can take several frames to build on the
# handset. Do that bounded work once, before Home is interactive. No model
# record, launch, owner subscription, PTY or document is created here.
func _prepare_first_layouts() -> void:
    var dp:=float(display_geometry.get("dp_scale",1.0))
    for tile in tiles:
        var key:String=tile.app_id
        if key not in AppView.FIRST_LAYOUTS or _first_layouts.has(key):continue
        if session.windows.values().any(func(record):return record.app==key):continue
        var view:=AppView.new()
        view.hide()
        view.set_gui_scale(dp)
        windows_layer.add_child(view)
        view.prepare_phone_layout(key,preferences)
        view.size=session.display_area().size
        _first_layouts[key]=view

func _discard_first_layouts() -> void:
    for frame in _first_layouts.values():
        if is_instance_valid(frame):frame.queue_free()
    _first_layouts.clear()

func _new_window_view(record:Dictionary) -> AppView:
    var dp:=float(display_geometry.get("dp_scale",1.0))
    var key:String=record.app
    if record.get("kind","builtin")=="builtin" and _first_layouts.has(key):
        var frame:AppView=_first_layouts[key]
        _first_layouts.erase(key)
        if _node_live(frame) and frame.get_parent()==windows_layer and is_equal_approx(frame.gui_scale,dp):
            return frame
        if is_instance_valid(frame):frame.queue_free()
    var view:=AppView.new()
    view.set_gui_scale(dp)
    windows_layer.add_child(view)
    return view

func _ui_live() -> bool:
    if not is_inside_tree() or shutting_down: return false
    var ancestor: Node=self
    while ancestor!=null:
        if ancestor.is_queued_for_deletion(): return false
        ancestor=ancestor.get_parent()
    return true
func _performance_visible() -> bool:
    if not _foreground_available() or quitting or _locked() or screen_power.is_screen_off():return false
    if handheld_ui and not chrome_panel.is_empty():return true
    if _live_tiles() and session.mode==Model.HOME:return _node_live(home_semantics) and home_semantics.visible and not library_open and not home_editing and not scene_owned and computer_scene.role!="client"
    return session.mode in [Model.FULLSCREEN,Model.TILING] and session.windows.has(session.focused) and session.windows[session.focused].app=="performance"

func _foreground_available() -> bool:
    return not backgrounded and not window_unfocused and not window_input_retiring and not application_paused and not application_unfocused and _platform_session_available()
func _platform_session_available() -> bool:
    if application_paused: return false
    var context:=platform_session.snapshot()
    if context.attached: return context.available
    return not application_paused and not application_unfocused and not window_unfocused
func _external_input_available(id: int) -> bool:
    # The platform session can keep native application instances alive while
    # their seat owns the keyboard. Godot frontend input still needs this exact
    # window's foreground lease; a Host focus token must not revive a retired
    # physical press captured by a previous Shell focus.
    return not _locked() and not _side_open() and session.mode in [Model.FULLSCREEN,Model.TILING] and _foreground_available() and chrome_panel.is_empty() and session.focused==id and not quitting and _view_live(id)
func _clipboard_focused_view() -> String:
    var id:int=session.focused
    if session.mode==Model.HOME or application_host.backend!=linux_views or not _external_input_available(id):return ""
    var view:Control=views[id]
    if view.application_kind!="external" or not _node_live(view.external_surface):return ""
    return view.external_surface.instance_id

func _platform_session_changed() -> void:
    if not is_node_ready() or not _ui_live(): return
    foreground_activity_epoch+=1
    geometry_activity_revision+=1
    var context:=platform_session.snapshot()
    _sync_notice_lock()
    if context.attached and not context.available:
        application_host.set_active(false);input_method.set_foreground(false)
        if text_session.focused: text_session.end("session_revoked")
    _sync_foreground_reasons();_sync_external_input_focus()
func attach_session_activity_provider(provider: RefCounted) -> bool:
    if quitting or not _ui_live(): return false
    return platform_session.attach(provider)
func detach_session_activity_provider() -> void: platform_session.detach()
func _node_live(value: Variant) -> bool:
    if typeof(value)!=TYPE_OBJECT or not is_instance_valid(value) or not value is Node or not value.is_inside_tree(): return false
    var ancestor: Node=value
    while ancestor!=null:
        if ancestor.is_queued_for_deletion(): return false
        ancestor=ancestor.get_parent()
    return true
func _window_ui_live() -> bool:
    return _ui_live() and _node_live(ui) and _node_live(windows_layer) and _node_live(status_bar) and _node_live(candidate_strip) and _node_live(touch_keyboard)
func _view_live(id: int) -> bool:
    return views.has(id) and _node_live(views[id])
func _live_views() -> Array:
    var result: Array=[]
    for value in views.values():
        if _node_live(value): result.append(value)
    return result
func _on_timer_elapsed(id: int,owner: WeakRef) -> void:
    if not _window_ui_live() or not _view_live(id) or views[id]!=owner.get_ref() or views[id].app_id!="clock" or quitting: return
    if _foreground_available(): _message("计时结束","时钟")
    else: post_local_notice("时钟","计时结束")

func _settings_motion_live(id:int,owner:WeakRef) -> bool:
    return session.focused==id and chrome_panel.is_empty() and chrome_preview.is_empty() and not screen_power.is_screen_off() and _view_command_live(id,owner)

func _view_preference_changed(key: String,value: Variant,id: int,owner: WeakRef) -> void:
    if not _view_command_live(id,owner):
        # A native Range may have changed before command authority was revoked.
        # Cosmetic mirroring belongs only to this exact retained View; it cannot
        # reauthorize input or replace a newer View that reused the same id.
        if key in ["glass_transparency","glass_blur","glass_tint"] and OS.get_thread_caller_id()==OS.get_main_thread_id() and _view_live(id):
            var target: Variant=owner.get_ref()
            if is_instance_valid(target) and target==views[id] and target.has_method("sync_glass_controls"): target.sync_glass_controls(preferences)
        return
    if key=="veil_qubits":
        var editor:Variant=owner.get_ref()
        if editor.app_id!="settings" or not chrome_panel.is_empty():return
        var preview:Control=editor.settings_nav.preview
        if not preview.is_visible_in_tree() or not DynamicWallpaper.is_field(preview.shown) or preview.qubits!=value or preview.rail.held:return
        _preference_changed(key,value,preview.shown)
        return
    if key=="home_tile_sizes":
        var target: Variant=owner.get_ref()
        if target.app_id!="settings" or not PreferencesCodec._known(key,value) or not chrome_panel.is_empty(): return
        var changed: Array=[]
        for identity in value:
            if int(value[identity])!=int(home_tile_spans.get(identity,2)): changed.append(identity)
        if changed.size()==1 and not changed[0] in preferences.get("home_unpinned",[]):
            _apply_home_change(changed[0],int(value[changed[0]]))
        if _view_live(id): views[id].sync_settings(preferences)
        return
    _preference_changed(key,value)
func _handset_route(app:String,value:String,origin:Rect2,id:int,owner:WeakRef)->void:
    if not _settings_motion_live(id,owner) or not deployment.is_empty() or not origin.has_area():return
    var source:String=views[id].app_id
    var allowed:={"camera":["photos"],"phone":["contacts","messages"],"contacts":["phone","messages"],"messages":["contacts"]}
    if app not in allowed.get(source,[]):return
    var mode:String=session.mode
    _handset_changing=true
    _launch(-1,false,"builtin:"+app,origin)
    _handset_changing=false
    var target:int=session.focused
    if session.mode!=Model.FULLSCREEN or target==id or not _view_live(id) or not _view_live(target) or views[target].app_id!=app:return
    # Only a nominated handset peer can receive a local prefill. No route
    # opens a transport or gives the destination permission to send.
    if app=="photos":views[target].utility.reveal_capture(value)
    else:views[target].utility.receive(value)
    for i in _handset_chain.size():
        if _handset_chain[i].source==target:
            _handset_chain.resize(i)
            return
    _handset_chain.append({"source":id,"target":target,"mode":mode})

func _return_handset()->bool:
    if _handset_chain.is_empty() or session.mode!=Model.FULLSCREEN or session.focused!=_handset_chain.back().target:return false
    var caller:Dictionary=_handset_chain.pop_back()
    if not _view_live(caller.source):return false
    _cancel_input("handset_return")
    _cancel_expansion()
    return session.show_workspace(caller.source) if caller.mode==Model.TILING else session.fullscreen(caller.source)

func _view_choose_photo(id: int,owner: WeakRef) -> void:
    if not _view_command_live(id,owner) or session.focused!=id or not chrome_panel.is_empty(): return
    if views[id].app_id!="settings" or not deployment.is_empty(): return
    var source_mode:=session.mode
    var origin: Rect2=views[id].get_global_rect()
    var edge:=Vector2.ONE*48*float(display_geometry.get("dp_scale",1))
    _launch(-1,false,"builtin:photos",Rect2(origin.get_center()-edge*.5,edge))
    var target:=session.focused
    if session.mode==Model.FULLSCREEN and target!=id and _view_live(id) and _view_live(target) and views[target].app_id=="photos":
        photo_caller={"source":id,"target":target,"mode":source_mode}

func _return_from_photos() -> bool:
    if photo_caller.is_empty() or session.mode!=Model.FULLSCREEN or session.focused!=photo_caller.target:return false
    var id:int=photo_caller.source
    var mode:String=photo_caller.mode
    photo_caller.clear()
    if not _view_live(id) or views[id].app_id!="settings":return false
    _cancel_input("photo_return")
    _cancel_expansion()
    if mode==Model.TILING:return session.show_workspace(id)
    return session.fullscreen(id)

func _view_popup_area(id: int,owner: WeakRef) -> Rect2:
    # Geometry-only query, not input authority. An embedded Popup can briefly
    # retire a contact while its deferred layout still needs the same bounds.
    if not _window_ui_live() or quitting or not _view_live(id) or not session.windows.has(id): return Rect2()
    var target: Variant=owner.get_ref()
    if not is_instance_valid(target) or target!=views[id] or not target.is_visible_in_tree() or session.mode==Model.HOME: return Rect2()
    return session.display_area()
func _view_desktop_exit_requested(id:int,owner:WeakRef) -> void:
    if not _view_command_live(id,owner) or session.focused!=id or views[id].app_id!="settings":return
    if get_viewport()!=get_tree().root or get_tree().get_nodes_in_group("plyra_mobile_shells").size()!=1:return
    if not deployment.is_empty() or expanding_id>=0 or not chrome_panel.is_empty() or not chrome_preview.is_empty():return
    if views[id].settings_nav.current!="exit" or _has_visible_popup(get_tree().root):return
    chat_reaper.request_quit()

func _view_recovery_requested(key: String,id: int,owner: WeakRef) -> void:
    if not _view_command_live(id,owner): return
    repair_storage(key)
func _view_application_cleanup_requested(target: RefCounted,id: int,owner: WeakRef) -> void:
    if not _view_command_live(id,owner): return
    var result: Dictionary=application_cleanup.retry(target)
    var messages:={"pending":"正在等待应用关闭确认。","closed":"应用已确认关闭。","cancelled":"已取消启动请求。"}
    _message(messages.get(result.get("status",""),"关闭未完成，原记录已保留。"))
    _queue_application_cleanup_refresh()
func _view_application_cleanup_dismiss_requested(target: RefCounted,id: int,owner: WeakRef) -> void:
    if not _view_command_live(id,owner): return
    var result: Dictionary=application_cleanup.dismiss(target)
    _message("已清除旧连接的本机记录，不代表应用已经关闭。" if result.ok and result.get("metadata_only",false) else "未清除记录，请检查当前连接状态。")
    _queue_application_cleanup_refresh()
func _application_owner_retired(id: int) -> bool:
    return _ui_live() and not session.windows.has(id) and not _view_live(id)
func _application_cleanup_status() -> Array:
    if not _ui_live(): return []
    var entries: Array=application_cleanup.status()
    for entry in entries:
        entry["target"]=application_cleanup.capture_retry(entry.logical_id) if entry.retryable else null
        entry["dismiss_target"]=application_cleanup.capture_dismiss(entry.logical_id) if entry.dismissable else null
    return entries
func _queue_application_cleanup_refresh() -> void:
    if not _window_ui_live() or quitting or application_cleanup_refresh_queued: return
    application_cleanup_refresh_queued=true
    call_deferred("_refresh_application_cleanup")
func _refresh_application_cleanup() -> void:
    application_cleanup_refresh_queued=false
    if not _window_ui_live() or quitting: return
    for view in _live_views():
        if view.app_id=="settings": view.refresh_application_cleanup()
func _view_close_requested(requested: int,id: int,owner: WeakRef) -> void:
    if requested==id and _view_command_live(id,owner): _close_window(id)
func _view_fullscreen_requested(requested: int,id: int,owner: WeakRef) -> void:
    if requested==id and _view_command_live(id,owner): _fullscreen(id)
func _view_resize_requested(requested: int,factor: float,id: int,owner: WeakRef) -> void:
    if requested!=id or not _view_command_live(id,owner) or session.mode!=Model.TILING or factor not in [.85,1.15]: return
    _cancel_expansion();_cancel_input("window_resize")
    var extent:=_window_rect(id).size*factor
    session.resize_window(id,extent.clamp(Vector2(120,120),Vector2(8192,8192)))
func _view_new_instance_requested(requested: int,id: int,owner: WeakRef) -> void:
    if requested!=id or not _view_command_live(id,owner) or session.windows[id].kind!="external": return
    var key: String=session.windows[id].application_key
    for index in range(tiles.size()):
        if str(tiles[index].get_meta("app"))==key:
            _cancel_input("new_instance");session.return_home();_launch(index,true);return
    # Unpinning an application removes its tile but not the running app.
    var origin:Rect2=views[id].get_global_rect()
    _cancel_input("new_instance")
    session.return_home()
    _launch(-1,true,key,origin)

func _parked_window(id:int) -> bool:
    if application_host.backend!=linux_views or not session.windows.has(id) or session.windows[id].kind!="external":return false
    var record:=application_windows.lookup(id)
    return record.get("key")==session.windows[id].application_key and linux_views.has_parked(id,record.get("app_ref",""))

func _resume_parked(id:int) -> bool:
    if not _foreground_available() or not _view_live(id) or not _parked_window(id):return false
    var result:=application_windows.prepare(id,session.windows[id].application_key,Vector2i(session.display_area().size),true)
    if result.status=="rejected" or application_windows.lookup(id).get("instance_id","").is_empty():
        _message("暂时无法恢复连接，原窗口已保留。")
        return false
    return true

func _view_resume_requested(requested:int,id:int,owner:WeakRef) -> void:
    if requested!=id or not _view_command_live(id,owner) or not chrome_panel.is_empty() or not deployment.is_empty():return
    if _parked_window(id):
        _resume_parked(id)
    elif views[id].application_kind=="external":
        views[id].set_external_message("应用已退出\n可从所有应用重新打开")
func install_data_access_factory(factory: Callable) -> bool:
    if not factory.is_valid() or quitting or not _ui_live() or data_factory_calling: return false
    # Replacement is immediate. Keep the same guard while retiring the old
    # owner: revoke()/changed callbacks cannot install another factory halfway
    # through this transaction, including a callback outside a polling attach.
    data_factory_calling=true
    var previous_revision: int=data_factory_revision
    var retired: bool=data_access.detach("provider_replaced")
    if not retired or previous_revision!=data_factory_revision or quitting or not _ui_live():
        data_factory_calling=false;return false
    data_provider_factory=factory;data_factory_revision+=1;data_reconnect_due=0
    data_factory_calling=false
    return _poll_data_provider(0)
func _poll_data_provider(delta: float) -> bool:
    if not data_provider_factory.is_valid() or data_factory_calling or quitting or not _ui_live(): return false
    if backgrounded or not _platform_session_available(): return true
    if data_access.snapshot().status=="ready": return true
    data_reconnect_due-=delta
    if data_reconnect_due>0: return false
    data_factory_calling=true
    var revision: int=data_factory_revision
    var provider: Variant=data_provider_factory.call()
    data_reconnect_due=2
    var accepted:=false
    if revision==data_factory_revision and not backgrounded and not quitting and _ui_live() and _platform_session_available():
        accepted=provider is RefCounted and data_access.attach(provider)
    # attach() invokes begin(), queued replies and changed callbacks. The guard
    # must cover all of them, and retirement must run after model mutation ends.
    if revision!=data_factory_revision or backgrounded or quitting or not _ui_live() or not _platform_session_available():
        data_access.detach("canceled")
        data_factory_calling=false;return false
    data_factory_calling=false
    return accepted
func attach_data_access_provider(provider: RefCounted) -> bool:
    if quitting or not _ui_live() or not _platform_session_available(): return false
    return data_access.attach(provider)
func _data_access_changed() -> void:
    if not _ui_live(): return
    var state:=data_access.snapshot()
    for view in _live_views(): view.update_system_data(state)
func _native_clipboard_stamp(field: TextEdit) -> Array:
    if not _node_live(field): return []
    var stamp: Array=[field.text.sha256_text(),field.get_caret_count(),field.get_caret_line(),field.get_caret_column(),field.has_selection(),field.editable,field.has_ime_text()]
    if field.has_selection(): stamp.append_array([field.get_selection_from_line(),field.get_selection_from_column(),field.get_selection_to_line(),field.get_selection_to_column()])
    return stamp
func _view_data_requested(requested: int,operation: String,payload: Dictionary,id: int,owner: WeakRef) -> void:
    if requested!=id or not _view_command_live(id,owner) or not operation in DataAccess.OPERATIONS: return
    if operation!="select_file" and data_intents.size()>=DataAccess.MAX_REQUESTS: return
    var view: Variant=views[id]
    var intent:={"id":id,"owner":owner,"operation":operation,"owner_epoch":data_access.snapshot().owner_epoch}
    var request_payload:=payload.duplicate(true)
    if operation in ["clipboard_read","clipboard_write"]:
        if view.app_id!="notes" or not _node_live(view.editor) or _local_composition_busy(): return
        var field: TextEdit=view.editor
        field.grab_focus();_sync_text_input()
        if not InputMethod.NativeEdit.availability(field).is_empty() or not text_session.focused or text_session.editor!=field: return
        intent.field=weakref(field);intent.field_epoch=text_session.epoch;intent.stamp=_native_clipboard_stamp(field)
        if operation=="clipboard_write":
            var selected:=field.get_selected_text()
            if selected.is_empty():_message("请先选择文字");return
            if not DataAccess._text(selected,DataAccess.MAX_TEXT,true,false):
                _message("只能复制 4096 个字符以内的纯文本")
                return
            request_payload={"text":selected}
    elif view.app_id!="files" or operation not in ["select_file","open_file"]: return
    elif operation=="select_file":
        # Supersede only this exact View's chooser. Retire its UI intent before
        # cancel() can synchronously publish a callback or retire the platform.
        for previous_id in data_intents.keys():
            if not data_intents.has(previous_id): continue
            var previous: Dictionary=data_intents[previous_id]
            if previous.id==id and previous.operation=="select_file" and previous.owner.get_ref()==view:
                data_intents.erase(previous_id);view.expect_system_file_request(0,"");data_access.cancel(previous_id)
                if not _view_command_live(id,owner): return
        if not _view_command_live(id,owner): return
        intent.owner_epoch=data_access.snapshot().owner_epoch
    if data_intents.size()>=DataAccess.MAX_REQUESTS: return
    var response:=data_access.request(operation,request_payload)
    var request_id: int=int(response.get("request_id",0))
    if request_id>0:
        if not _view_command_live(id,owner) or data_access.snapshot().owner_epoch!=intent.owner_epoch:
            data_access.cancel(request_id);return
        data_intents[request_id]=intent
        if operation=="select_file": view.expect_system_file_request(request_id,intent.owner_epoch)
    else: _message("系统数据操作不可用："+str(response.get("reason","unsupported")))
func _data_access_completed(event: Dictionary) -> void:
    # Provider replies can be synchronous. The intent is registered after the
    # public request returns, before this deferred UI application runs.
    _apply_data_access_result.call_deferred(event.duplicate(true))
func _apply_data_access_result(event: Dictionary) -> void:
    if not data_intents.has(event.request_id): return
    var intent: Dictionary=data_intents[event.request_id];data_intents.erase(event.request_id)
    if quitting or not _ui_live() or not _platform_session_available() or intent.owner_epoch!=event.owner_epoch or intent.operation!=event.operation or not _view_live(intent.id) or intent.owner.get_ref()!=views[intent.id]: return
    if data_access.snapshot().owner_epoch!=event.owner_epoch: return
    var view: Variant=views[intent.id]
    if event.operation=="clipboard_read" and event.status=="confirmed":
        var field: Variant=intent.field.get_ref()
        if not _foreground_available() or session.focused!=intent.id or session.mode==Model.HOME or not _node_live(field) or view.editor!=field or text_session.editor!=field or not text_session.accepts(intent.field_epoch) or _local_composition_busy() or _native_clipboard_stamp(field)!=intent.stamp or not InputMethod.NativeEdit.availability(field).is_empty(): return
        var text: String=event.payload.text
        # Empty OS clipboard text is a successful no-op. TextEdit's insertion
        # deletes a selection even for "", so it must not run for this result.
        if not text.is_empty():
            var replaced: String=field.get_selected_text(0) if field.has_selection(0) else ""
            var final_bytes: int=field.text.to_utf8_buffer().size()-replaced.to_utf8_buffer().size()+text.to_utf8_buffer().size()
            if final_bytes>65536: _message("粘贴内容超出笔记资料限制，原笔记保留。");return
            field.insert_text_at_caret(text,0)
    elif event.status=="rejected": _message("系统数据操作未完成："+str(event.reason))
    view.system_data_result(event,data_access.snapshot())
func _view_command_live(id: int,owner: WeakRef) -> bool:
    if _locked() or _side_open():return false
    if not _foreground_available() or quitting or not _window_ui_live() or not _view_live(id) or not session.windows.has(id): return false
    var target: Variant=owner.get_ref()
    return is_instance_valid(target) and target==views[id] and target.is_visible_in_tree() and session.mode in [Model.FULLSCREEN,Model.TILING]
func _terminal_input_live(id: int,owner: WeakRef) -> bool:
    return session.focused==id and _view_command_live(id,owner) and chrome_panel.is_empty() and deployment.is_empty() and expanding_id<0
func _sync_external_input_focus() -> void:
    # Input authority can be revoked before a deferred background transition.
    # Preserve rendered visibility while retiring old contacts and queued ACKs.
    for id in views.keys():
        if not _ui_live(): return
        if not _view_live(id): continue
        var view: Variant=views[id]
        if view.application_kind=="external":
            view.set_external_state(view.visible and not backgrounded and application_host.active,_external_input_available(id))
func _capture_retired_documents(target: Variant) -> void:
    if not is_instance_valid(target): return
    target.flush()
    for document in target.pending_documents():
        var key: String="retired:%d:%s" % [target.get_instance_id(),document.kind]
        retired_documents[key]=document.duplicate(true)
func _view_document_saved(path: String,prior_fingerprint: String,content_hash: String,new_fingerprint: String,owner: WeakRef) -> void:
    # Saves are allowed during Node exit, unlike GUI commands. Only the exact
    # original View's successful CAS write can retire its matching snapshot.
    var target: Variant=owner.get_ref()
    if not is_instance_valid(target) or new_fingerprint!=content_hash: return
    var prefix: String="retired:%d:" % target.get_instance_id()
    for key in retired_documents.keys():
        if not key.begins_with(prefix): continue
        var document: Dictionary=retired_documents[key]
        if document.path==path and document.fingerprint==prior_fingerprint and document.text.sha256_text()==content_hash:
            retired_documents.erase(key)
func _view_native_field_retiring(id: int,owner: WeakRef) -> void:
    var target: Variant=owner.get_ref()
    if not is_instance_valid(target) or views.get(id)!=target: return
    _capture_retired_documents(target)
    if not _ui_live(): return
    if text_session.focused and (text_session.editor==target.editor or text_session.editor==target.compose):
        _cancel_input("field_retired")
        text_session.end("field_retired");input_method.revoke("field_retired")
func _retire_view_data_requests(id: int,target: Variant,defer_callbacks: bool=false) -> void:
    # Detach every exact UI intent before a provider's cancel callback can
    # reenter window creation/removal. Other views retain their own requests.
    var pending: Array[int]=[]
    for request_id in data_intents.keys():
        var intent: Dictionary=data_intents[request_id]
        if intent.id==id and intent.owner.get_ref()==target:
            data_intents.erase(request_id);pending.append(request_id)
    var model:=data_access
    var parent_retiring:=defer_callbacks or window_retirement_depth>0
    for request_id in pending:
        # A provider may synchronously retire another view while DataAccess
        # is canceling this batch. Finish that nested cancellation after its
        # mutation guard clears; request ids are monotonic within this model.
        # tree_exiting holds the native parent's child array locked. An OS
        # dialog callback must not try to create its next View inside it.
        if parent_retiring: model.cancel.call_deferred(request_id)
        elif not model.cancel(request_id): model.cancel.call_deferred(request_id)
func _cancel_retired_application(id: int,target: Variant) -> void:
    var original: Dictionary=application_windows.lookup(id)
    if target.application_kind!="external" or original.is_empty(): return
    var prior: int=driver_suppressed_id
    driver_suppressed_id=id
    var result: Dictionary=application_cleanup.retire(id)
    # A full diagnostic ledger must not disable the original owner's cleanup.
    # Only refusals before dispatch may fall back; a rejected close itself is
    # retained for explicit user retry rather than submitted a second time.
    if not result.ok and result.get("reason","") in ["limit","busy","not_retired","owner_changed","invalid","not_found"] and _application_owner_retired(id):
        var current: Dictionary=application_windows.lookup(id)
        var same_owner:=not current.is_empty()
        for field in ["logical_id","serial","epoch","key","instance_id","backend_id","app_ref","capability_revision"]:
            if not original.has(field) or not current.has(field) or typeof(original[field])!=typeof(current[field]) or original[field]!=current[field]: same_owner=false
        if same_owner:
            application_windows.cancel(id)
            if result.reason=="limit": _message("关闭状态记录已满，已尝试关闭当前应用。")
    driver_suppressed_id=prior
func _view_exiting(id: int,owner: WeakRef) -> void:
    var target: Variant=owner.get_ref()
    if not is_instance_valid(target) or views.get(id)!=target: return
    # Erase before signals reenter: no deferred callback may convert this
    # retiring Control after the engine frees it at the end of the frame.
    views.erase(id)
    _capture_retired_documents(target)
    if not _ui_live() or quitting:
        _retire_view_data_requests(id,target,true)
        return
    if id==expanding_id: _cancel_expansion()
    _cancel_input("view_retired")
    if text_session.focused and (text_session.editor==target.editor or text_session.editor==target.compose):
        text_session.end("view_retired");input_method.revoke("view_retired")
    window_retirement_depth+=1
    if session.windows.has(id): session.close(id)
    _retire_view_data_requests(id,target,true)
    if is_instance_valid(target): _cancel_retired_application(id,target)
    if not deployment.is_empty() and deployment.id==id: _cancel_deployment()
    window_retirement_depth-=1
func _field_shaders() -> Dictionary:
    return {}

func _build_stage() -> void:
    environment=Environment.new()
    environment.background_mode=Environment.BG_SKY
    wallpaper=DynamicWallpaper.new(self)
    wallpaper.native_fields=_field_shaders()
    var sky:=Sky.new()
    sky.radiance_size=Sky.RADIANCE_SIZE_32
    sky.process_mode=Sky.PROCESS_MODE_INCREMENTAL
    sky.sky_material=wallpaper.material;environment.sky=sky
    environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    environment.ambient_light_color=Color("e1eef5");environment.ambient_light_energy=.44
    environment.tonemap_mode=Environment.TONE_MAPPER_ACES
    var world_environment:=WorldEnvironment.new();world_environment.environment=environment;add_child(world_environment)
    var sun:=DirectionalLight3D.new();sun.rotation_degrees=Vector3(-35,-32,0);sun.light_color=Color("f7fbff");sun.light_energy=.70;sun.shadow_enabled=true;sun.directional_shadow_max_distance=18;add_child(sun)
    var fill:=OmniLight3D.new();fill.position=Vector3(3,4,4);fill.light_color=Color("bbe4fa");fill.omni_range=20;fill.light_energy=.35;add_child(fill)
    camera=Camera3D.new();camera.projection=Camera3D.PROJECTION_ORTHOGONAL;camera.size=6.2
    camera.position=Vector3(0,3.05,10);add_child(camera);camera.look_at(Vector3(0,2.45,0));camera.current=true
    home_camera_near=camera.near;home_camera_far=camera.far
    stage_floor=MeshInstance3D.new();var plane:=PlaneMesh.new();plane.size=Vector2(200,20);stage_floor.mesh=plane
    stage_floor.material_override=Geometry.solid(Color("a8bec4"),0,.05);stage_floor.visible=false;add_child(stage_floor)
    home_contents=Node3D.new();home_contents.name="HomeContents";add_child(home_contents)
    _build_home_tiles(_pinned_entries())
    _apply_preferences()
func _build_home_tiles(entries: Array) -> void:
    _clear_home_press()
    _cancel_home_drag()
    for tile in tiles: tile.queue_free()
    tiles.clear()
    var tile_script=preload("res://scripts/glass_tile.gd")
    var index:=0
    for metadata in entries:
        var tile: Node3D=tile_script.new();home_contents.add_child(tile)
        var icon_id: String=metadata.app_id if metadata.kind in ["builtin","folder"] else "external"
        tile.setup(icon_id,metadata.title,index,true)
        tile.rotation.y=base_tile_yaw
        tile.set_meta("app",metadata.key);tile.set_meta("application_key",metadata.key);tile.set_meta("index",index);tile.set_meta("available",metadata.available)
        tiles.append(tile);index+=1
    _rebuild_home_semantics()
func _queue_catalogue_refresh() -> void:
    if catalogue_queued or not _ui_live(): return
    catalogue_queued=true;_refresh_catalogue.call_deferred()
func _keep_home_contact() -> bool:
    if desktop_tiles and session.mode==Model.HOME and router!=null and router.active_count()>0:return true
    if not _live_tiles() or session.mode!=Model.HOME or library_open or router==null or router.active_count()==0:return false
    # An old .desktop press must never carry across a replacement digest.
    if home_press_index>=0 and home_press_index<tiles.size():
        return str(tiles[home_press_index].get_meta("app")).begins_with("builtin:")
    return not _library_active() and not _search_covering_home()

func _hold_catalogue_layout() -> bool:
    return _live_tiles() and (_keep_home_contact() or home_editing or folder_sheet.visible or expanding_id>=0 or departure_tween!=null or not deployment.is_empty() or not page_motion.is_empty())

func _refresh_catalogue() -> void:
    catalogue_queued=false
    if not _ui_live(): return
    # A fresh list is immediately authoritative for launch validation. Only
    # defer rebuilding controls, so an admitted Down keeps its own Up.
    catalogue_waiting=_hold_catalogue_layout()
    if catalogue_waiting:return
    var before:=live_folders.visible.duplicate(true)
    var entries:=_pinned_entries()
    var different:=entries.size()!=tiles.size() or before!=live_folders.visible
    for index in range(mini(entries.size(),tiles.size())):
        if str(tiles[index].get_meta("app"))!=entries[index].key or tiles[index].title!=entries[index].title: different=true
        tiles[index].set_meta("available",entries[index].available)
    if different:
        _cancel_input("catalogue_changed")
        if not deployment.is_empty(): _cancel_deployment()
        _build_home_tiles(entries);_apply_preferences();_resize()
        for view in _live_views():
            if view.app_id=="settings":view.sync_settings(preferences)
    session.refresh_metadata()
func _build_interface() -> void:
    var layer:=CanvasLayer.new();layer.layer=5;add_child(layer)
    ui=Control.new();ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);ui.mouse_filter=Control.MOUSE_FILTER_IGNORE;layer.add_child(ui)
    ui.theme=MobileTheme.create_theme(preferences.dark,StartVisualTokens.DEFAULT_ACCENT,1.0,preferences.reduce_transparency)
    ui.set_meta("start_theme_dark",preferences.dark)
    ui.theme_changed.connect(_queue_notice_layout)
    application_wash=Panel.new();application_wash.name="FullScreenMaterial"
    application_wash.mouse_filter=Control.MOUSE_FILTER_IGNORE
    application_wash.add_theme_stylebox_override("panel",StyleBoxFlat.new())
    application_wash.visible=false;ui.add_child(application_wash)
    application_wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    ui.add_child(overview.shade)
    overview.shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    ui.add_child(overview.rear)
    windows_layer=preload("res://scripts/workspace_acrylic.gd").new();windows_layer.mouse_filter=Control.MOUSE_FILTER_IGNORE;windows_layer.clip_contents=true;ui.add_child(windows_layer)
    home_semantics=Control.new();home_semantics.name="HomeApplicationNavigation";home_semantics.mouse_filter=Control.MOUSE_FILTER_IGNORE;ui.add_child(home_semantics)
    ui.move_child(home_semantics,0)
    application_lens=AppLens.new()
    ui.add_child(application_lens)
    ui.move_child(application_lens,1)
    _rebuild_home_semantics()
    home_navigation=HomeNavigation.new()
    ui.add_child(home_navigation)
    home_navigation.command.connect(_home_command)
    home_navigation.requested.connect(_library_launch)
    home_navigation.pin_requested.connect(_change_home_item)
    ui.add_child(folder_sheet)
    folder_sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    folder_sheet.opened.connect(_open_folder_member)
    folder_sheet.edited.connect(_edit_folder)
    folder_sheet.dismissed.connect(_folder_dismissed)
    launch_card=LaunchCard.new()
    ui.add_child(launch_card)
    launch_card.cancelled.connect(_cancel_opening)
    _pinned_entries()
    ui.add_child(overview)
    overview.open_requested.connect(_overview_open)
    overview.close_requested.connect(_overview_close)
    overview.close_all_requested.connect(_overview_close_all)
    overview.home_requested.connect(_phone_home)
    overview.layout_changed.connect(_layout_overview)
    status_bar=PanelContainer.new();status_bar.mouse_filter=Control.MOUSE_FILTER_IGNORE;ui.add_child(status_bar)
    var glass:=StyleBoxFlat.new();glass.bg_color=Color.TRANSPARENT
    glass.content_margin_left=20;glass.content_margin_right=20;status_bar.add_theme_stylebox_override("panel",glass)
    var row:=HBoxContainer.new();row.mouse_filter=Control.MOUSE_FILTER_IGNORE;status_bar.add_child(row)
    clock_button=Button.new();clock_button.name="OpenSystemNotifications";clock_button.focus_mode=Control.FOCUS_NONE;clock_button.accessibility_name="打开通知与任务";clock_button.accessibility_description="Ctrl Alt N 打开通知与任务"
    clock_button.custom_minimum_size=Vector2(64,44);clock_button.add_theme_stylebox_override("normal",StyleBoxEmpty.new());row.add_child(clock_button)
    clock_label=Label.new();clock_label.add_theme_font_size_override("font_size",13);clock_label.mouse_filter=Control.MOUSE_FILTER_IGNORE
    clock_button.add_child(clock_label);clock_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);clock_label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    clock_button.pressed.connect(func():_open_system_chrome("notifications"))
    mode_label=Label.new();mode_label.add_theme_font_size_override("font_size",13);mode_label.text="Plyra";mode_label.size_flags_horizontal=Control.SIZE_EXPAND_FILL;row.add_child(mode_label)
    controls_button=Button.new();controls_button.name="OpenSystemControls";controls_button.text="控制";controls_button.focus_mode=Control.FOCUS_NONE;controls_button.accessibility_name="打开控制中心";controls_button.accessibility_description="Ctrl Alt C 打开控制中心"
    controls_button.add_theme_font_size_override("font_size",13);controls_button.custom_minimum_size=Vector2(52,44)
    controls_button.add_theme_stylebox_override("normal",StyleBoxEmpty.new());row.add_child(controls_button)
    controls_button.pressed.connect(func():_open_system_chrome("controls"))
    for item in [clock_button,controls_button]:
        item.add_theme_font_override("font",StartVisualTokens.emphasis_font())
        item.add_theme_stylebox_override("pressed",MobileTheme.flat(Color(1,1,1,.24),StartVisualTokens.CONTROL_RADIUS,0))
        for state in ["normal","hover","focus"]: item.add_theme_stylebox_override(state,StyleBoxEmpty.new())
        for color in ["font_color","font_hover_color","font_pressed_color","icon_normal_color","icon_pressed_color","icon_hover_color"]:
            item.add_theme_color_override(color,Color.WHITE)
    clock_button.icon_alignment=HORIZONTAL_ALIGNMENT_LEFT
    controls_button.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    controls_button.add_child(device_indicators)
    device_indicators.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    notification_mark.mouse_filter=Control.MOUSE_FILTER_IGNORE
    notification_mark.hide()
    clock_button.add_child(notification_mark)
    clock_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
    clock_label.add_theme_font_override("font",StartVisualTokens.emphasis_font())
    clock_label.add_theme_color_override("font_color",Color.WHITE)
    mode_label.add_theme_color_override("font_color",Color.WHITE);mode_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    mode_label.clip_text=true
    mode_label.size_flags_vertical=Control.SIZE_EXPAND_FILL
    mode_label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    mode_label.mouse_filter=Control.MOUSE_FILTER_IGNORE
    workspace_locator.attach(mode_label,session)
    workspace_locator.pressed.connect(_locate_workspace)
    for label in [clock_label,mode_label]:
        label.add_theme_color_override("font_shadow_color",Color(.035,.02,.08,.38));label.add_theme_constant_override("shadow_offset_y",1)
    scene_return=Button.new();scene_return.name="ReturnToLocal";scene_return.text="返回本机";scene_return.focus_mode=Control.FOCUS_NONE;scene_return.custom_minimum_size=Vector2(88,44);scene_return.visible=false;row.add_child(scene_return)
    scene_return.pressed.connect(detach_computer_scene)
    home_edit_done=home_navigation.commands.finish
    scene_notice=Label.new();scene_notice.name="ComputerSceneNotice";scene_notice.text="等待电脑确认场景…";scene_notice.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;scene_notice.mouse_filter=Control.MOUSE_FILTER_IGNORE;scene_notice.visible=false;ui.add_child(scene_notice)
    notice_panel=Panel.new();notice_panel.mouse_filter=Control.MOUSE_FILTER_IGNORE;notice_panel.clip_contents=true;notice_panel.visible=false;ui.add_child(notice_panel)
    var toast:=MobileTheme.flat(Color(.91,.97,.98,.98),StartVisualTokens.ROW_RADIUS,12);toast.shadow_color=Color(.07,.15,.2,.14);toast.shadow_size=8;notice_panel.add_theme_stylebox_override("panel",toast)
    notice=Label.new();notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;notice.clip_text=true;notice.add_theme_constant_override("line_spacing",0);notice.add_theme_color_override("font_color",Color("2f5e72"));notice.mouse_filter=Control.MOUSE_FILTER_IGNORE;notice.visible=false;notice_panel.add_child(notice)
    notice_panel.add_child(notice_banner)
    notice_banner.pressed.connect(func():
        if banner_id>0 and _foreground_available():_open_system_chrome("notifications"))
    notice_banner.hide_requested.connect(_hide_linux_banner)
    notice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    notice.offset_left=12;notice.offset_top=10;notice.offset_right=-12;notice.offset_bottom=-10
    hint=Label.new();hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;hint.add_theme_font_size_override("font_size",13);hint.add_theme_color_override("font_color",Color("dcebf2"));hint.add_theme_color_override("font_outline_color",Color(0,0,0,.8));hint.add_theme_constant_override("outline_size",1);hint.mouse_filter=Control.MOUSE_FILTER_IGNORE;ui.add_child(hint)

    home_edit_overlay=load("res://scripts/home_edit_overlay.gd").new();ui.add_child(home_edit_overlay)
    if handheld_ui:
        tap_feedback=TapFeedback.new()
        add_child(tap_feedback)
        lock_screen=ScreenLock.new()
        ui.add_child(lock_screen)
        lock_screen.configure(isolation)
        lock_screen.closed.connect(_lock_closed)
        side_sheet=SideSheet.new()
        ui.add_child(side_sheet)
        side_sheet.dismiss_requested.connect(_close_side)
        side_sheet.back_requested.connect(_side_back)
    candidate_strip=CandidateStrip.new();ui.add_child(candidate_strip);candidate_strip.bind_broker(input_method)
    keyboard_controller.bind_context(input_method,text_session)
    keyboard_controller.bind_engine(keyboard_engine)
    # A source preview can omit the native dictionaries. Start with usable
    # keys in this case and let the user change languages at any time.
    if preferences.get("locale","zh_CN")=="en" or not FileAccess.file_exists("res://assets/ime-rime/manifest.json"):
        keyboard_controller.set_language("en")
    keyboard_dispatcher.bind_context(keyboard_controller,text_session,get_viewport())
    touch_keyboard=TouchKeyboard.new();ui.add_child(touch_keyboard);touch_keyboard.bind_broker(input_method)
    touch_keyboard.bind_controller(keyboard_controller)
    touch_keyboard.dismiss_requested.connect(_dismiss_touch_keyboard)
    touch_keyboard.layout_changed.connect(_touch_keyboard_layout_changed)
    touch_keyboard.fallback_changed.connect(_keyboard_fallback_changed)
    keyboard_fallback=PanelContainer.new();keyboard_fallback.name="KeyboardNoRoom";keyboard_fallback.visible=false
    keyboard_fallback.add_theme_stylebox_override("panel",MobileTheme.flat(Color(.91,.97,.98,.98),10,6));ui.add_child(keyboard_fallback)
    var fallback_box:=VBoxContainer.new();fallback_box.add_theme_constant_override("separation",0);keyboard_fallback.add_child(fallback_box)
    keyboard_fallback_text=Label.new();keyboard_fallback_text.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;keyboard_fallback_text.add_theme_font_size_override("font_size",13);fallback_box.add_child(keyboard_fallback_text)
    var fallback_actions:=HBoxContainer.new();fallback_box.add_child(fallback_actions)
    keyboard_fallback_dismiss=Button.new();keyboard_fallback_dismiss.text="收起";keyboard_fallback_dismiss.accessibility_name="收起键盘";keyboard_fallback_dismiss.custom_minimum_size=Vector2(100,44);fallback_actions.add_child(keyboard_fallback_dismiss)
    keyboard_fallback_system=Button.new();keyboard_fallback_system.text="系统键盘";keyboard_fallback_system.custom_minimum_size=Vector2(100,44);fallback_actions.add_child(keyboard_fallback_system)
    keyboard_fallback_dismiss.focus_mode=Control.FOCUS_NONE;keyboard_fallback_system.focus_mode=Control.FOCUS_NONE
    keyboard_fallback_dismiss.pressed.connect(_keyboard_fallback_action.bind(false))
    keyboard_fallback_system.pressed.connect(_keyboard_fallback_action.bind(true))
    input_method.composition_changed.connect(_queue_view_layout)
    back_hint=PanelContainer.new();back_hint.name="EdgeBackHint";back_hint.mouse_filter=Control.MOUSE_FILTER_IGNORE;back_hint.visible=false
    var back_glass:=MobileTheme.flat(Color(.87,.96,.98,.94),StartVisualTokens.BAR_RADIUS,0)
    back_glass.border_color=Color(1,1,1,.72);back_glass.set_border_width_all(1)
    back_hint.add_theme_stylebox_override("panel",back_glass)
    back_hint_arrow=Label.new();back_hint_arrow.mouse_filter=Control.MOUSE_FILTER_IGNORE;back_hint_arrow.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    back_hint_arrow.vertical_alignment=VERTICAL_ALIGNMENT_CENTER;back_hint_arrow.add_theme_font_size_override("font_size",28)
    back_hint.add_child(back_hint_arrow);ui.add_child(back_hint)
    system_chrome=preload("res://scripts/phone_shade.gd").new() if handheld_ui else SystemChromeView.new()
    ui.add_child(system_chrome)
    if handheld_ui:
        clock_button.accessibility_name="通知"
        controls_button.accessibility_name="控制中心"
    system_chrome.dismiss_requested.connect(_close_system_chrome)
    system_chrome.panel_requested.connect(_open_system_chrome)
    system_chrome.settings_requested.connect(_chrome_settings)
    system_chrome.task_requested.connect(_chrome_task)
    if handheld_ui:
        # The phone can edit just the active Wi-Fi secret above the shade.
        # Keep the existing keyboard, fallback and edge hint above that layer.
        ui.move_child(system_chrome,touch_keyboard.get_index())
        system_chrome.power_provider=Callable(screen_power,"snapshot")
        system_chrome.devices.hardware.editor_changed.connect(_chrome_editor_changed)
        system_chrome.bind_performance(performance_feed)
        system_chrome.search_requested.connect(_chrome_search)
    system_chrome.page_requested.connect(_chrome_page)
    system_chrome.quick_preference.connect(_chrome_preference)
    system_chrome.quick_launch.connect(_chrome_launch)
    system_chrome.close_task.connect(_chrome_close_task)
    system_chrome.show_workspace.connect(_chrome_workspace)
    system_chrome.notification_dismissed.connect(_chrome_dismiss_notice)
    system_chrome.notifications_clear_requested.connect(_chrome_clear_notices)
    system_chrome.notification_action_requested.connect(_chrome_notice_action)
    system_chrome.control_requested.connect(_chrome_control)
func _resize() -> void:
    if not _window_ui_live(): return
    if not deployment.is_empty(): _cancel_deployment()
    else: _cancel_expansion()
    var size:=get_viewport().get_visible_rect().size
    if handheld_ui and _native_wayland_touch_activation_available() and get_viewport()==get_tree().root and get_tree().get_nodes_in_group("plyra_mobile_shells").size()==1 and RenderingServer.get_current_rendering_method()=="mobile":
        phone_render_budget.resize(get_window(),size)
    _sample_display_geometry(size)
    var area: Rect2=display_geometry.get("content_rect",Rect2(0,44,size.x,maxf(1,size.y-72)))
    session.resize(size,area)
    var status_rect: Rect2=display_geometry.get("status_rect",Rect2(0,0,size.x,44))
    status_bar.position=status_rect.position;status_bar.size=status_rect.size
    if _node_live(system_chrome):
        system_chrome.set_layout(display_geometry.get("system_safe_rect",Rect2(Vector2.ZERO,size)),float(display_geometry.get("dp_scale",1.0)))
        _hide_chrome_preview()
        chrome_drag_rect=system_chrome.drag_rect() if not chrome_panel.is_empty() else Rect2()
        _queue_system_chrome_refresh()
    windows_layer.position=area.position;windows_layer.size=area.size
    _queue_view_layout()
    _queue_notice_layout()
    _repack_home(area)
    _layout_home_navigation()
    _layout_computer_scene()
    _layout_hint()
func _apply_gui_metrics(value: float) -> void:
    if not _node_live(ui): return
    var dp:=GuiMetrics.density(value)
    if is_equal_approx(applied_gui_scale,dp) and ui.get_meta("start_theme_dark",null)==preferences.dark and ui.get_meta("start_theme_reduced",null)==preferences.reduce_transparency: return
    _discard_first_layouts()
    applied_gui_scale=dp
    linux_views.density=dp
    # Theme is rebuilt from authored tokens, never from already scaled values.
    # Display Insets, 3D tiles and the keyboard already own their dp geometry.
    ui.theme=MobileTheme.create_theme(preferences.dark,StartVisualTokens.DEFAULT_ACCENT,dp,preferences.reduce_transparency)
    ui.set_meta("start_theme_dark",preferences.dark)
    ui.set_meta("start_theme_reduced",preferences.reduce_transparency)
    for label in [clock_label,mode_label,controls_button]:
        if is_instance_valid(label): GuiMetrics.font_size(label,"font_size",13,dp)
    if is_instance_valid(clock_button):
        clock_button.icon=Icons.symbol("bell",roundi(19*dp));clock_button.custom_minimum_size.x=90*dp
        clock_label.offset_left=26*dp
        clock_label.add_theme_font_size_override("font_size",roundi(16*dp))
        controls_button.text=""
        notification_mark.size=Vector2.ONE*8*dp
        notification_mark.position=Vector2(12,10)*dp
        notification_mark.add_theme_stylebox_override("panel",MobileTheme.flat(Color("ff3f36"),roundi(4*dp),0))
        controls_button.add_theme_constant_override("h_separation",roundi(dp*9))
    if is_instance_valid(back_hint_arrow): GuiMetrics.font_size(back_hint_arrow,"font_size",28,dp)
    for item in [[clock_button,Vector2(88,44)],[controls_button,Vector2(52,44)],[scene_return,Vector2(88,44)]]:
        if is_instance_valid(item[0]): GuiMetrics.minimum(item[0],item[1],dp)
    for panel in [status_bar,notice_panel,back_hint]:
        if is_instance_valid(panel): panel.add_theme_stylebox_override("panel",GuiMetrics.scaled_stylebox(panel.get_theme_stylebox("panel"),dp))
    if is_instance_valid(status_bar):
        # The status Insets already reserve the full 44dp band. Its border is
        # drawn inside that band; adding it to an 44dp child's content minimum
        # would make PanelContainer exceed the reserved area by the stroke.
        var status_style:=status_bar.get_theme_stylebox("panel")
        status_style.set_content_margin(SIDE_TOP,0);status_style.set_content_margin(SIDE_BOTTOM,0)
    if is_instance_valid(status_bar) and status_bar.get_child_count()>0:
        GuiMetrics.constant(status_bar.get_child(0),"separation",4,dp)
    for view in _live_views(): view.set_gui_scale(dp)
    _apply_acrylic_surfaces()

func _apply_acrylic_surfaces() -> void:
    if not _node_live(ui): return
    var dp:=float(display_geometry.get("dp_scale",1.0))
    for entry in [[notice_panel,StartVisualTokens.ROW_RADIUS],[back_hint,StartVisualTokens.BAR_RADIUS]]:
        if _node_live(entry[0]): Acrylic.configure(entry[0],preferences.dark,preferences.reduce_transparency,entry[1],dp)
    for view in _live_views():
        if view.has_method("configure_material"): view.configure_material()
    _sync_application_surface()
    for control in [touch_keyboard,candidate_strip]:
        if _node_live(control) and control.has_method("configure_material"): control.configure_material(preferences.dark,preferences.reduce_transparency)
func _sample_display_geometry(size: Vector2) -> bool:
    var observation:=platform_geometry_override.duplicate(true)
    var mobile:=OS.get_name() in ["Android","iOS"] and get_viewport() is Window
    var fallback_transform:=get_viewport().get_screen_transform() if get_viewport() is Window else Transform2D.IDENTITY
    var transform: Transform2D=observation.get("viewport_to_screen",fallback_transform)
    var safe: Rect2=observation.get("safe_screen_rect",Rect2(DisplayServer.get_display_safe_area()) if mobile else Rect2())
    var keyboard: Rect2=observation.get("keyboard_screen_rect",Rect2())
    var visible: bool=observation.get("keyboard_visible",false)
    if observation.is_empty() and mobile and text_session.focused:
        var keyboard_height:=DisplayServer.virtual_keyboard_get_height()
        if keyboard_height>0:
            var screen_size:=Vector2(DisplayServer.screen_get_size())
            var screen_origin:=Vector2(DisplayServer.screen_get_position())
            keyboard=Rect2(screen_origin+Vector2(0,maxf(0,screen_size.y-keyboard_height)),Vector2(screen_size.x,minf(screen_size.y,keyboard_height)))
            visible=true
    var density:=1.0
    if OS.get_name()=="Linux" and get_viewport() is Window:
        density=clampf(DisplayServer.screen_get_scale(),.5,4.0)
    var effective:=GuiMetrics.ui_density(size,float(observation.get("dp_scale",density)),int(preferences.get("display_size",100)),handheld_ui and not observation.has("dp_scale"))
    var result:=display_insets.update(size,transform,safe,keyboard,{"mobile_safe_area":observation.get("mobile_safe_area",mobile),"keyboard_visible":visible,"dp_scale":effective,"edge_navigation":handheld_ui})
    if not result.valid: return false # Retain the last valid geometry.
    _adapt_display_geometry(result)
    platform_display_geometry=result.duplicate(true)
    display_geometry=result
    _apply_gui_metrics(float(result.dp_scale))
    if result.cancel_gestures: _cancel_input("display_geometry_changed")
    if result.reset_avoidance: keyboard_bases.clear();keyboard_focus_epoch=-1
    text_session.set_keyboard(result.keyboard_visible,result.keyboard_rect)
    _refresh_touch_keyboard()
    return true
func _adapt_display_geometry(_geometry:Dictionary) -> void:
    pass

func set_platform_geometry(observation: Dictionary) -> bool:
    # Trusted local adapter/test boundary, never writable through chat or config.
    for key in observation:
        if key not in ["viewport_to_screen","safe_screen_rect","keyboard_screen_rect","mobile_safe_area","keyboard_visible","dp_scale"]: return false
    if observation.has("viewport_to_screen") and not observation.viewport_to_screen is Transform2D: return false
    for key in ["safe_screen_rect","keyboard_screen_rect"]:
        if observation.has(key) and not observation[key] is Rect2: return false
    for key in ["mobile_safe_area","keyboard_visible"]:
        if observation.has(key) and not observation[key] is bool: return false
    if observation.has("dp_scale") and not observation.dp_scale is float and not observation.dp_scale is int: return false
    var before:=platform_geometry_override
    platform_geometry_override=observation.duplicate(true)
    if not _sample_display_geometry(get_viewport().get_visible_rect().size):
        platform_geometry_override=before
        _sample_display_geometry(get_viewport().get_visible_rect().size)
        return false
    _resize();return true
func clear_platform_geometry() -> void:
    platform_geometry_override.clear();_resize()
func _session_changed() -> void:
    if not _window_ui_live(): return
    performance_feed.reconsider()
    if not _handset_changing and not _handset_chain.is_empty() and (session.mode!=Model.FULLSCREEN or session.focused!=_handset_chain.back().target):
        _handset_chain.clear()
    if not photo_caller.is_empty() and (session.mode!=Model.FULLSCREEN or session.focused!=photo_caller.target or not session.windows.has(photo_caller.source)):
        photo_caller.clear()
    if workspace_presentation.active():
        # A completed short gesture has no live Up left to retire. A fresh
        # window/canvas drag may interrupt its visual return without losing
        # that new capture on its first model change.
        if workspace_presentation.returning():
            workspace_regrab.clear();workspace_presentation.cancel()
        else: _cancel_input("workspace_session_changed")
        if not _window_ui_live(): return
    if _workspace_geometry_only():
        _sync_workspace_geometry()
        return
    _stop_workspace_flight()
    # Direct model changes (task resumption, external focus) may bypass the
    # tile/command path while an app list or search is still in flight.
    if session.mode!=Model.HOME: _leave_home_navigation()
    var browsing:=session.mode==Model.OVERVIEW
    if not browsing:
        if overview.visible:
            for item in _live_views():item.queue_redraw()
        overview.hide_deck()
        if handheld_ui and session.mode in [Model.FULLSCREEN,Model.TILING] and session.launch_pending<0:
            overview.note_focus(session.focused)
    windows_layer.focus_behavior_recursive=Control.FOCUS_BEHAVIOR_DISABLED if browsing else Control.FOCUS_BEHAVIOR_INHERITED
    windows_layer.mouse_behavior_recursive=Control.MOUSE_BEHAVIOR_DISABLED if browsing else Control.MOUSE_BEHAVIOR_INHERITED
    home_contents.visible=session.mode==Model.HOME and computer_scene.role!="client"
    if session.mode!=Model.HOME:
        for tile in tiles: tile.set_process(false)
    if expanding_id>=0 and (session.mode!=transition_mode or session.focused!=expanding_id or _window_rect(expanding_id)!=transition_rect): _cancel_expansion()
    for id in session.windows:
        if not views.has(id):
            var view:=_new_window_view(session.windows[id])
            if isolation: view.note_path="user://verification-notes-%d.txt" % OS.get_process_id()
            view.text_session=text_session
            view.local_composition_busy=Callable(self,"_local_composition_busy")
            view.input_method=input_method
            view.chat_session=chat_session
            view.application_host=application_host
            view.application_registry=registry
            view.tile_choices=Callable(self,"_tile_choices")
            view.linux_catalogue_status=linux_catalogue.snapshot()
            view.recovery_provider=Callable(self,"storage_status")
            view.screen_power_provider=Callable(screen_power,"snapshot")
            view.lock_provider=_lock_status
            view.lock_requested.connect(_lock_request.bind(id,weakref(view)))
            view.application_cleanup_provider=Callable(self,"_application_cleanup_status")
            var owner: WeakRef=weakref(view)
            view.terminal_input_guard=Callable(self,"_terminal_input_live").bind(id,owner)
            view.popup_area_provider=Callable(self,"_view_popup_area").bind(id,owner)
            view.document_saved.connect(_view_document_saved.bind(owner))
            view.native_field_retiring.connect(_view_native_field_retiring.bind(id,owner))
            view.recovery_requested.connect(_view_recovery_requested.bind(id,owner))
            view.desktop_exit_requested.connect(_view_desktop_exit_requested.bind(id,owner))
            view.application_cleanup_requested.connect(_view_application_cleanup_requested.bind(id,owner))
            view.application_cleanup_dismiss_requested.connect(_view_application_cleanup_dismiss_requested.bind(id,owner))
            if isolation: view.draft_path="user://verification-chat-draft-%d.txt" % OS.get_process_id()
            view.phone_settings=handheld_ui
            view.configure(session.windows[id],preferences)
            if view.application_kind=="builtin" and view.app_id in AppView.HANDSET:
                view.utility.active_guard=_settings_motion_live.bind(id,owner)
                view.utility.route_requested.connect(_handset_route.bind(id,owner))
            if view.app_id=="settings" and _node_live(view.settings_nav):
                var allowed:=_settings_motion_live.bind(id,owner)
                view.settings_nav.preview.motion_allowed=allowed
                if handheld_ui:view.settings_nav.glass_sample.motion_allowed=allowed
            if view.app_id=="performance":view.utility.bind(performance_feed)
            if _live_tiles():
                view.tile_activity.changed.connect(_queue_system_chrome_refresh)
                if view.app_id in ["converter","calendar"]:
                    for turn in home_turns:
                        if _node_live(turn) and turn.tool!=null and turn.front.app==view.app_id and turn.back:turn.tool.hand_off(view.utility)
                if view.app_id=="calculator":
                    if tile_calculator_id>=0 and tile_calculator_id!=id:tile_calculation=Calculation.new()
                    view.utility.bind_calculation(tile_calculation)
                    tile_calculator_id=id
            if view.app_id=="settings":
                view.settings_nav.system_requested.connect(_view_system_control.bind(id,owner))
                if handheld_ui:view.settings_nav.edit_panel.connect(_view_edit_panel.bind(id,owner))
                view.settings_nav.sync_device(_device_state())
            windows_layer.watch(view)
            if handheld_ui:view.draw.connect(overview.draw_background.bind(view,id))
            _set_native_keyboard_policy(view)
            view.close_requested.connect(_view_close_requested.bind(id,owner));view.fullscreen_requested.connect(_view_fullscreen_requested.bind(id,owner))
            view.resume_requested.connect(_view_resume_requested.bind(id,owner))
            view.resize_requested.connect(_view_resize_requested.bind(id,owner));view.new_instance_requested.connect(_view_new_instance_requested.bind(id,owner))
            view.system_data_requested.connect(_view_data_requested.bind(id,owner));view.update_system_data(data_access.snapshot())
            view.preference_changed.connect(_view_preference_changed.bind(id,owner))
            view.timer_elapsed.connect(_on_timer_elapsed.bind(owner))
            view.pick_wallpaper_photo.connect(_view_choose_photo.bind(id,owner))
            view.tree_exiting.connect(_view_exiting.bind(id,owner),CONNECT_ONE_SHOT)
            view.minimum_size_changed.connect(_queue_view_layout)
            views[id]=view
        if not _view_live(id): continue
        var item: Control=views[id]
        item.visible=not browsing and session.mode!=Model.HOME and ((session.mode==Model.TILING and not handheld_ui) or session.focused==id)
        if item.visible:
            item.set_tiling(session.mode==Model.TILING)
            if id!=expanding_id:
                var rect:=_window_rect(id);item.position=rect.position-windows_layer.position;item.size=rect.size;item.scale=Vector2.ONE
        item.set_external_state(item.visible and not backgrounded,_external_input_available(id))
    # Later tree_exiting listeners still run with the same locked parent,
    # even after our own retirement callback has returned.
    if window_retirement_depth>0 or window_restack_queued: _queue_window_restack()
    else: _restack_focused_window()
    if browsing:overview.refresh(session.display_area(),float(display_geometry.get("dp_scale",1.0)),session.windows,linux_views.icons,preferences)
    mode_label.text={Model.HOME:"Plyra",Model.FULLSCREEN:"Plyra",Model.OVERVIEW:"",Model.TILING:"悬浮" if handheld_ui else "自由平铺"}[session.mode]
    _layout_home_edit_chrome()
    _layout_home_semantics()
    _tile_programs()
    _queue_view_layout()
    _sync_application_surface()
    _present_navigation()
    _sync_text_input()
    _computer_scene_changed()
    _layout_hint()
    if not is_instance_valid(popup_visuals): _connect_popup_bridges(get_tree().root)
    _configure_router()
    _queue_system_chrome_refresh()
    save_due=.8

func _workspace_geometry_only() -> bool:
    if workspace_geometry_depth<=0 or session.mode!=Model.TILING or session.focused!=workspace_geometry_focus or views.size()!=session.windows.size(): return false
    for id in session.windows:
        if not _view_live(id): return false
    return true

func _clip_window_acrylic(view:Control,rect:Rect2) -> void:
    if session.mode!=Model.TILING:return
    var holder:=view.get_node_or_null("UIAcrylicSurface") as Node2D
    # A viewport-wide BackBufferCopy executes even when all window pixels
    # lie outside the clip. Leave focus, ticking and client lifetime intact.
    if holder!=null:
        var needs_copy:=rect.intersects(session.display_area()) or expanding_id>=0
        if holder.visible!=needs_copy:holder.visible=needs_copy

func _sync_workspace_geometry() -> void:
    # A captured pan/drag changes rectangles, not application ownership. Apply
    # the current position immediately; coalesce native layout/IME avoidance at
    # the frame boundary instead of rebuilding the complete view tree per sample.
    for id in views:
        if workspace_geometry_owner>=0 and id!=workspace_geometry_owner:continue
        if not _view_live(id): continue
        var view: Control=views[id]
        if not view.visible: continue
        if workspace_presentation.contains(id): continue
        var rect:=_window_rect(id)
        view.position=rect.position-windows_layer.position
        view.size=rect.size
        view.scale=Vector2.ONE
        _clip_window_acrylic(view,rect)
    if not handheld_ui:workspace_locator.refresh_position()
    # Same owner and dimensions. New presses are hit-tested at delivery.
    # Only live text fields need position-dependent keyboard avoidance.
    if text_session.focused or display_geometry.get("keyboard_visible",false) or candidate_strip.visible:
        _queue_view_layout()
    if not chrome_panel.is_empty(): _queue_system_chrome_refresh()
    save_due=.8

func _move_workspace(kind: String,id: int,delta: Vector2) -> void:
    if handheld_ui:
        if kind!="window_move" or id!=session.focused:return
        var rect:=_window_rect(id)
        var area:=session.display_area()
        delta=(rect.position+delta).clamp(area.position,(area.end-rect.size).max(area.position))-rect.position
    if kind=="window_move" and not workspace_regrab.is_empty() and workspace_regrab.id==id and _view_live(id):
        # A title grabbed during a return keeps the same native point beneath
        # the finger. Restore the logical size around that point, then apply
        # the new drag. Never persist the preview's temporary scale/alpha.
        var capture:=workspace_regrab.duplicate();workspace_regrab.clear()
        workspace_presentation.cancel()
        var basis: Transform2D=views[id].get_global_transform()
        var position: Vector2=capture.point-basis.basis_xform(capture.local_point)
        delta+=position-_window_rect(id).position
    if expanding_id>=0 or (expansion_tween!=null and expansion_tween.is_valid()): _cancel_expansion()
    var previous_owner:=workspace_geometry_owner
    if workspace_geometry_depth==0:workspace_geometry_focus=session.focused
    workspace_geometry_owner=id if kind=="window_move" else -1
    workspace_geometry_depth+=1
    if kind=="canvas_pan": session.pan(delta)
    else: session.move_window(id,delta)
    workspace_geometry_depth-=1
    workspace_geometry_owner=previous_owner
func _queue_window_restack() -> void:
    if not _window_ui_live() or window_restack_queued: return
    window_restack_queued=true
    call_deferred("_deferred_window_restack")
func _deferred_window_restack() -> void:
    window_restack_queued=false
    if not _window_ui_live(): return
    # Node exit temporarily locks its parent's child array. Resolve the latest
    # focus after that operation, rather than retaining a soon-freed Control.
    _restack_focused_window()
    _configure_router()
func _restack_focused_window() -> void:
    if not _window_ui_live() or not _view_live(session.focused): return
    var target: Control=views[session.focused]
    if target.get_parent()==windows_layer and target.get_index()!=windows_layer.get_child_count()-1:
        windows_layer.move_child(target,-1)
func _external_callback_live(id: int) -> bool:
    if not _window_ui_live() or quitting: return false
    if not views.has(id): return true
    # AppView is a PanelContainer, not a native text editor. Validate the
    # Variant before assigning a typed Node; freed dictionary entries are valid
    # rejection cases and must not raise an argument conversion diagnostic.
    var target: Variant=views[id]
    if typeof(target)!=TYPE_OBJECT or not is_instance_valid(target): return false
    if not target is Node or not target.is_inside_tree(): return false
    var ancestor: Node=target
    while ancestor!=null:
        if ancestor.is_queued_for_deletion(): return false
        ancestor=ancestor.get_parent()
    return true
func _external_ready(id: int,instance: String) -> void:
    if not _external_callback_live(id): return
    if not session.windows.has(id) or not views.has(id) or session.windows[id].kind!="external": return
    var view: Control=views[id]
    if not view.bind_external_instance(instance):
        _external_failed(id,"superseded");return
    # Binding can invoke trusted backend callbacks. Do not write a replaced or
    # pending-deletion UI after they return synchronously.
    if not _external_callback_live(id) or views.get(id)!=view: return
    if not deployment.is_empty() and deployment.id==id: deployment.host_ready=true
    views[id].set_external_message("等待应用画面…")
    _queue_view_layout()
    _finish_deployment()
func _external_failed(id: int,_reason: String) -> void:
    if not _external_callback_live(id): return
    if id==driver_suppressed_id: return
    if _reason=="busy" and _view_live(id) and deployment.is_empty():
        _message("应用还在运行，请检查是否需要保存。")
        views[id].set_external_message("等待应用画面…")
        _queue_view_layout()
        return
    if views.has(id):
        if _parked_window(id): views[id].set_external_message("窗口已暂停",true)
        else: views[id].set_external_message("应用服务暂不可用\n从所有应用重新打开")
    if not deployment.is_empty() and deployment.id==id:
        if not session.pending_created:
            # An existing logical owner can show its error placeholder and close
            # the original instance; refusal must never create a replacement.
            deployment.existing_placeholder=true
        else: _cancel_deployment()
        _message("应用暂时无法打开，当前窗口与资料已保留。")
        _finish_deployment()
func _external_closed(id: int) -> void:
    if not _external_callback_live(id): return
    if id==driver_suppressed_id: return
    if not deployment.is_empty() and deployment.id==id:
        _cancel_deployment();return
    session.close(id)
func _queue_view_layout() -> void:
    if not _window_ui_live() or quitting: return
    if not layout_queued:
        layout_queued=true
        call_deferred("_settle_view_layout")
func _linux_docked_surface(id:int) -> Control:
    if session.mode!=Model.FULLSCREEN or session.focused!=id or application_host.backend!=linux_views or not _view_live(id):return null
    var view:Control=views[id]
    if view.application_kind!="external" or not _node_live(view.external_surface):return null
    var surface:Control=view.external_surface
    if not linux_views.supports_work_area(surface.instance_id,surface.owner_epoch):return null
    return surface

func _sync_linux_work_area(id:int) -> void:
    var surface:=_linux_docked_surface(id)
    if surface==null or expanding_id>=0 or workspace_presentation.active() or not _foreground_available():return
    if surface.has_press_in_flight() or not surface._frame_current():return
    var extent:=0
    if display_geometry.get("keyboard_visible",false) and display_geometry.get("keyboard_docked",false) and text_session.focused and text_session.editor==views[id].compose:
        var keyboard_rect:Rect2=display_geometry.keyboard_rect
        var rect:=surface.get_global_rect()
        if rect.intersects(keyboard_rect):
            extent=clampi(floori(keyboard_rect.position.y-rect.position.y),1,roundi(rect.size.y))
    linux_views.set_work_area(surface.instance_id,surface.owner_epoch,int(surface.frame.generation),extent)

func _keyboard_sized_view(id:int) -> bool:
    if id!=session.focused or not _view_live(id) or not display_geometry.get("keyboard_visible",false) or not display_geometry.get("keyboard_docked",false):return false
    var view:Control=views[id]
    if view.application_kind=="external" and _linux_docked_surface(id)!=null:return false
    # A client may revoke the text focus on Down, one dispatch before the
    # keyboard geometry updates. Keep its last docked bounds until Up.
    if view.application_kind=="external" and _node_live(view.external_surface) and view.external_surface.has_press_in_flight():return true
    if not text_session.focused or not is_instance_valid(text_session.editor):return false
    if view.app_id=="terminal" or view.application_kind=="external":return text_session.editor==view.compose
    # The editor can still have the previous keyboard's reduced size until
    # Containers sort. Derive fullscreen bounds from the new dock immediately.
    return (session.mode==Model.FULLSCREEN or view.app_id=="files") and view.is_ancestor_of(text_session.editor)

func _window_rect(id: int) -> Rect2:
    var minimum:=Vector2.ZERO
    if session.mode==Model.TILING and _view_live(id): minimum=views[id].get_combined_minimum_size()
    var rect:=session.visible_rect(id,minimum)
    if handheld_ui and session.mode==Model.TILING:
        var area:=session.display_area()
        rect.position=rect.position.clamp(area.position,(area.end-rect.size).max(area.position))
    if _keyboard_sized_view(id):
        # Resize only the presented view. Dismissal recovers the unchanged
        # session rectangle, including a terminal's transient PTY viewport.
        var available: Rect2=display_geometry.get("available_rect",rect)
        var fitted:=rect.intersection(available)
        var native_min: Vector2=views[id].get_combined_minimum_size()
        if fitted.has_area() and fitted.size.x>=native_min.x and fitted.size.y>=native_min.y: rect=fitted
    return rect
func _settle_view_layout() -> void:
    layout_queued=false
    if not _window_ui_live() or quitting: return
    if session.mode==Model.OVERVIEW:
        _layout_overview()
        _update_candidate_layout()
        return
    for id in views:
        if not _view_live(id): continue
        var view: Control=views[id]
        if not view.visible: continue
        if workspace_presentation.contains(id): continue
        var rect:=session.visible_rect(id)
        var available: Rect2=display_geometry.get("available_rect",session.display_area())
        var focus_owner:=get_viewport().gui_get_focus_owner()
        var focused_editing: bool=(focus_owner is LineEdit or focus_owner is TextEdit) and _node_live(focus_owner) and focus_owner.is_visible_in_tree() and view.is_ancestor_of(focus_owner)
        var short_chat: bool=view.app_id=="chat" and rect.size.y<view.chat_reading_minimum_height()
        var unit:float=display_geometry.get("dp_scale",1.0)
        view.set_short_reading(short_chat or (view.app_id=="calculator" and (rect.size.y<456*unit or rect.size.x>rect.size.y*1.29)))
        var editor_height:=available.size.y
        if candidate_strip.visible and display_geometry.get("keyboard_docked",false):
            editor_height-=candidate_strip.size.y
        view.set_compact_editing(focused_editing and ((display_geometry.get("keyboard_visible",false) and editor_height<280*unit) or short_chat))
        rect=_window_rect(id)
        view.size=rect.size
        if id!=expanding_id:
            view.position=rect.position-windows_layer.position;view.scale=Vector2.ONE
        _clip_window_acrylic(view,rect)
        view.set_external_state(view.visible and not backgrounded,_external_input_available(id))
    _update_candidate_layout()
    call_deferred("_apply_keyboard_layout")
func _update_candidate_layout() -> void:
    if not _window_ui_live() or not _node_live(candidate_strip): return
    var protected: Array=[status_bar.get_global_rect(),display_geometry.get("gesture_rect",Rect2())]
    for view in _live_views():
        if view.visible and view.title_bar.visible: protected.append(view.title_bar.get_global_rect())
    candidate_strip.set_layout(session.display_area(),display_geometry.get("keyboard_rect",Rect2()),protected,float(display_geometry.get("dp_scale",1.0)))
func _apply_keyboard_layout() -> void:
    _queue_notice_layout()
    if not _window_ui_live() or not _foreground_available() or quitting or expanding_id>=0 or workspace_presentation.active(): return
    _sync_text_input()
    if not is_instance_valid(text_session.editor) or _linux_docked_surface(session.focused)!=null: return
    var occupied: Rect2=display_geometry.get("keyboard_rect",Rect2()) if display_geometry.get("keyboard_visible",false) else Rect2()
    if candidate_strip!=null and candidate_strip.visible:
        occupied=occupied.merge(candidate_strip.get_global_rect()) if occupied.has_area() else candidate_strip.get_global_rect()
    if not occupied.has_area(): return
    var editing_insets:=Insets.new()
    var safe: Rect2=display_geometry.get("system_safe_rect",Rect2(Vector2.ZERO,session.viewport_size))
    editing_insets.update(session.viewport_size,Transform2D.IDENTITY,safe,occupied,{"mobile_safe_area":true,"keyboard_visible":true,"dp_scale":display_geometry.get("dp_scale",1.0),"edge_navigation":handheld_ui})
    var owner: Control=text_session.editor
    if keyboard_focus_epoch!=text_session.epoch:
        keyboard_focus_epoch=text_session.epoch;keyboard_bases.clear()
    for id in views:
        if not _view_live(id): continue
        var view: Control=views[id]
        if not view.visible or not view.is_ancestor_of(owner): continue
        var base:=_window_rect(id)
        if not keyboard_bases.has(id): keyboard_bases[id]=owner.get_global_rect()
        var avoidance:=editing_insets.layout_for_focus(base,keyboard_bases[id])
        if not avoidance.valid or not avoidance.avoiding or avoidance.blocked: return
        var rect: Rect2=avoidance.window_rect
        if rect.size.x<view.get_combined_minimum_size().x or rect.size.y<view.get_combined_minimum_size().y: return
        view.position=rect.position-windows_layer.position;view.size=rect.size
        return
func _hit_regions(pointer: Vector2 = Vector2(INF,INF)) -> Array[Dictionary]:
    var regions: Array[Dictionary]=[]
    if not _window_ui_live(): return regions
    if session.mode==Model.OVERVIEW:
        regions.append({"id":"overview","role":"app_content","rect":session.display_area(),"z_order":100000})
    elif session.mode==Model.HOME:
        if computer_scene.role=="client": regions.append({"id":"computer_scene","role":"gui","rect":session.display_area(),"z_order":100000})
        elif not _search_covering_home():
            var rectangles: Array=[]
            for tile in tiles: rectangles.append(_tile_hit_rect(tile))
            var picked:=home_hit_resolver.pick(camera,tiles,pointer,home_display_rect,rectangles)
            # A real press must keep the resolver's refusal atomic. Ordinary
            # halos are retained only for configuration without a press point.
            if not pointer.is_finite() or picked.index>=0:
                for index in range(tiles.size()):
                    var rect: Rect2=rectangles[index]
                    var selected: bool=picked.index==index
                    if selected and picked.physical: rect=_tile_rect(tiles[index]).intersection(home_display_rect)
                    regions.append({"id":index,"role":"tile","rect":rect,"z_order":1 if selected else 0})
    else:
        for item in windows_layer.get_children():
            if _node_live(item) and item.visible:
                for region in item.hit_regions():
                    region["z_order"]=item.get_index()
                    var mask:=session.display_area()
                    # A manually panned window can leave less than half of its
                    # destructive command on screen. Make the sliver draggable.
                    if region.role=="close" and not mask.has_point(region.rect.get_center()):
                        region["role"]="window_bar"
                    region["rect"]=region.rect.intersection(mask)
                    if region.rect.has_area(): regions.append(region)
    if _node_live(home_navigation): regions.append_array(home_navigation.regions())
    if banner_id>0 and _node_live(notice_banner) and notice_banner.is_visible_in_tree():
        regions.append({"id":"notification_banner","role":"gui","rect":notice_banner.get_global_rect(),"z_order":100006})
    regions.append({"id":"status","role":"gui","rect":status_bar.get_global_rect(),"z_order":100001})
    var safe: Rect2=display_geometry.get("system_safe_rect",Rect2(Vector2.ZERO,session.viewport_size))
    for rect in [Rect2(0,0,session.viewport_size.x,safe.position.y),Rect2(0,safe.end.y,session.viewport_size.x,session.viewport_size.y-safe.end.y),Rect2(0,safe.position.y,safe.position.x,safe.size.y),Rect2(safe.end.x,safe.position.y,session.viewport_size.x-safe.end.x,safe.size.y)]:
        if rect.has_area(): regions.append({"id":"system_safe","role":"gui","rect":rect,"z_order":100002})
    if display_geometry.get("keyboard_visible",false):
        var board:Rect2=display_geometry.keyboard_rect
        var local:=touch_keyboard!=null and touch_keyboard.visible
        var nav:Rect2=display_geometry.get("gesture_rect",Rect2())
        var sections:=[board]
        if handheld_ui and local and display_geometry.gesture_enabled and board.intersects(nav):
            var cut:=board.intersection(nav)
            sections=[Rect2(board.position,Vector2(board.size.x,cut.position.y-board.position.y)),
                Rect2(board.position.x,cut.position.y,cut.position.x-board.position.x,cut.size.y),
                Rect2(cut.end.x,cut.position.y,board.end.x-cut.end.x,cut.size.y)]
        for part:Rect2 in sections:
            if part.has_area():regions.append({"id":"keyboard","role":"ime" if local else "gui","rect":part,"z_order":100003})
    if candidate_strip!=null and candidate_strip.visible: regions.append({"id":"candidates","role":"ime","rect":candidate_strip.get_global_rect(),"z_order":100004})
    if _node_live(keyboard_fallback) and keyboard_fallback.visible: regions.append({"id":"keyboard_fallback","role":"gui","rect":keyboard_fallback.get_global_rect(),"z_order":100005})
    if session.mode==Model.TILING and not handheld_ui:
        regions.append({"id":"footer","role":"gui","rect":display_geometry.get("gesture_rect",Rect2()),"z_order":100001})
    if not chrome_panel.is_empty():
        regions.append({"id":"system_chrome","role":"chrome_panel","rect":display_geometry.get("system_safe_rect",Rect2(Vector2.ZERO,session.viewport_size)),"z_order":100010})
    if _has_visible_popup(get_tree().root):
        regions.append({"id":"popup","role":"modal","rect":Rect2(Vector2.ZERO,session.viewport_size),"z_order":100000})
    return regions
func _tile_hit_rect(tile: Node3D) -> Rect2:
    # Hidden rear/top vertices of touching stacks must not overlap the next
    # cube's clickable front face merely because the camera looks down slightly.
    # Project all four corners for rotated and perspective cameras too.
    # No transient arrays or per-sample loop allocations during direct motion.
    var basis:=tile.global_transform
    var a:=camera.unproject_position(basis*Vector3(-.775,-.775,.775))
    var b:=camera.unproject_position(basis*Vector3(-.775,.775,.775))
    var c:=camera.unproject_position(basis*Vector3(.775,-.775,.775))
    var d:=camera.unproject_position(basis*Vector3(.775,.775,.775))
    var at:=a.min(b).min(c).min(d)
    var target:=Rect2(at,a.max(b).max(c).max(d)-at)
    var dp:=float(display_geometry.get("dp_scale",1.0))
    var extra: Vector2=(Vector2.ONE*48*dp-target.size).max(Vector2.ZERO)*.5
    target=target.grow_individual(extra.x,extra.y,extra.x,extra.y)
    return target.intersection(home_display_rect)
func _tile_rect(tile: Node3D) -> Rect2:
    var corners: Array[Vector2]=[]
    for x in [-.78,.78]:
        for y in [-.78,.78]:
            for z in [-.78,.78]: corners.append(camera.unproject_position(tile.to_global(Vector3(x,y,z))))
    var at: Vector2=corners[0];var end: Vector2=corners[0]
    for point in corners: at=at.min(point);end=end.max(point)
    return Rect2(at,end-at)
func _update_home_timer() -> void:
    if session.mode!=Model.HOME or not _node_live(home_semantics) or not home_semantics.visible: return
    var next:=Vector2i.ZERO
    for view in _live_views():
        if view.app_id!="clock" or not _node_live(view.utility): continue
        var value: Vector2i=view.utility.home_countdown()
        if value.x>0 and (next.x==0 or value.x<next.x): next=value
    for n in mini(tiles.size(),home_semantic_buttons.size()):
        if tiles[n].app_id=="clock" and _node_live(home_semantic_buttons[n]):
            home_semantic_buttons[n].get_node("Face").update_timer(next)
            break


func _refresh_status_title() -> void:
    if not _node_live(clock_label): return
    var now:=Time.get_datetime_dict_from_system()
    var show_brand: bool=session.mode==Model.HOME and not library_open and not home_editing and computer_scene.role!="client" and live_clock_on_screen
    clock_label.text="Plyra" if show_brand else "%02d:%02d"%[now.hour,now.minute]
    if home_editing: mode_label.text="编辑桌面"
    elif session.mode==Model.TILING: mode_label.text="悬浮" if handheld_ui else "自由平铺"
    elif computer_scene.role!="client": mode_label.text=""
    if handheld_ui:workspace_locator.hide()
    else:workspace_locator.refresh(float(display_geometry.get("dp_scale",1.0)))

func _light_foreground_needed() -> bool:
    if session.mode==Model.OVERVIEW:return true
    if session.mode!=Model.FULLSCREEN or expanding_id>=0:
        return wallpaper==null or not wallpaper.light_header() or scene_displayed
    return preferences.dark or (_view_live(session.focused) and views[session.focused].app_id=="terminal")

func _sync_application_surface() -> void:
    if not _node_live(windows_layer) or not _node_live(application_wash) or not _node_live(controls_button): return
    var dp:=float(display_geometry.get("dp_scale",1.0))
    var enabled:=session.mode==Model.FULLSCREEN and _view_live(session.focused) and expanding_id<0
    var dark:=_light_foreground_needed()
    var signature: Array=[enabled,dark,dp,preferences.reduce_transparency]
    if application_wash.get_meta("appearance",[])!=signature:
        application_wash.set_meta("appearance",signature)
        application_wash.visible=enabled
        if enabled:
            # One full-screen acrylic sample. Settings groups receive the
            # filtered wallpaper through translucent fills, without re-copying it.
            Acrylic.configure(application_wash,dark,preferences.reduce_transparency,0,dp)
        var ink:=Color.WHITE if dark else Color("15161c")
        device_indicators.set_ink(ink)
        for button in [clock_button,controls_button]:
            for state in ["font_color","font_hover_color","font_pressed_color","icon_normal_color","icon_pressed_color","icon_hover_color"]:
                button.add_theme_color_override(state,ink)
        for label in [clock_label,mode_label]:
            label.add_theme_color_override("font_color",ink)
            label.add_theme_color_override("font_shadow_color",Color(.035,.02,.08,.35) if ink==Color.WHITE else Color.TRANSPARENT)
    windows_layer.group_windows(session.mode==Model.TILING and not preferences.reduce_transparency)
    # Material may cover the whole viewport while each app's content and
    # pointer clipping stay strictly inside the measured safe area.
    for item in _live_views():
        var holder: Node=item.get_node_or_null("UIAcrylicSurface")
        if holder!=null:
            if session.mode==Model.TILING: _clip_window_acrylic(item,item.get_global_rect())
            elif session.mode==Model.OVERVIEW:holder.visible=false
            else: holder.visible=not ((enabled or (_node_live(application_lens) and application_lens.opening)) and item==views.get(session.focused))

func _layout_hint() -> void:
    if not _node_live(hint): return
    var home:=session.mode==Model.HOME
    var safe: Rect2=display_geometry.get("system_safe_rect",Rect2(Vector2.ZERO,session.viewport_size))
    var rect: Rect2=display_geometry.get("gesture_rect",Rect2(0,session.viewport_size.y-session.safe_bottom,session.viewport_size.x,session.safe_bottom))
    var dp:=float(display_geometry.get("dp_scale",1.0))
    if home: rect=Rect2(Vector2(safe.position.x,safe.end.y-54*dp),Vector2(safe.size.x,34*dp))
    hint.position=rect.position;hint.size=rect.size;hint.visible=false
    hint.add_theme_font_size_override("font_size",GuiMetrics.px(13 if home else 11,dp))
func _popup_visual_context() -> Dictionary:
    return {"available":_ui_live() and not quitting and _foreground_available(),
        "dark":bool(preferences.get("dark",false)),"reduce_transparency":bool(preferences.get("reduce_transparency",false))}
func _connect_popup_bridges(node: Node) -> void:
    if not is_instance_valid(popup_visuals):
        popup_visuals=PopupAcrylicBridge.new();popup_visuals.name="PopupAcrylicBridge";add_child(popup_visuals)
        popup_visuals.bind_context(Callable(self,"_popup_visual_context"))
    # Index even internal subwindows, including a lazily created context menu.
    # Camera motion should not traverse the entire UI tree for every sample.
    if not get_tree().node_added.is_connected(_index_popup):
        get_tree().node_added.connect(_index_popup)
    _discover_popups(node)
func _discover_popups(node:Node) -> void:
    for child in node.get_children(true):
        if child is Popup:_index_popup(child)
        _discover_popups(child)
static func _passive_tooltip(popup:Popup) -> bool:
    # Godot creates a PopupPanel for native tooltips. It has no focus or
    # pointer grab. It must not turn a pending click into a modal dismissal.
    return popup is PopupPanel and popup.theme_type_variation==&"TooltipPanel" and popup.unfocusable and popup.mouse_passthrough and not popup.popup_window

func _index_popup(child:Node) -> void:
    if not child is Popup or popup_bridges.has(child.get_instance_id()) or not is_instance_valid(popup_visuals):return
    if _passive_tooltip(child):return
    popup_bridges[child.get_instance_id()]=weakref(child)
    child.window_input.connect(_popup_input.bind(child))
    child.tree_exiting.connect(_popup_bridge_removed.bind(child),CONNECT_ONE_SHOT)
    popup_visuals.track(child)
func _popup_bridge_removed(popup: Window) -> void:
    var callback:=_popup_input.bind(popup)
    if popup.window_input.is_connected(callback): popup.window_input.disconnect(callback)
    popup_bridges.erase(popup.get_instance_id())
func _popup_input(event: InputEvent,popup: Window) -> void:
    if not gui_dispatch and (not _foreground_available() or quitting or not _ui_live()):
        popup.set_input_as_handled()
        return
    if event.device==load("res://scripts/touch_router.gd").GUI_TOUCH_DEVICE: return
    if not event is InputEventScreenTouch and not event is InputEventScreenDrag: return
    var copy: InputEvent=event.duplicate()
    copy.position+=Vector2(popup.position)
    _input(copy)
    popup.set_input_as_handled()
func _has_visible_popup(node: Node) -> bool:
    if is_instance_valid(popup_visuals) and is_inside_tree() and get_tree().node_added.is_connected(_index_popup):
        for ref:WeakRef in popup_bridges.values():
            var popup:Popup=ref.get_ref()
            if is_instance_valid(popup) and popup.visible and node.is_ancestor_of(popup):return true
        return false
    for child in node.get_children(true):
        if child is Popup and child.visible and not _passive_tooltip(child): return true
        if _has_visible_popup(child): return true
    return false
func _hide_owned_popups(node: Node) -> void:
    # PopupMenu's native Window handler can consume keys before window_input
    # reaches our bridge. Remove the visible menu on lifecycle loss instead.
    for child in node.get_children(true):
        if child is Popup and child.visible: child.hide()
        _hide_owned_popups(child)
func _configure_router(pointer: Vector2 = Vector2(INF,INF)) -> void:
    if router==null or not _window_ui_live(): return
    var bottom: Rect2=display_geometry.get("gesture_rect",Rect2(0,session.viewport_size.y-28,session.viewport_size.x,28)) if display_geometry.get("gesture_enabled",true) else Rect2()
    var home_roi:=Rect2(session.display_area().position+session.display_area().size*Vector2(.15,.18),session.display_area().size*Vector2(.7,.6)) if display_geometry.get("gesture_enabled",true) else Rect2()
    var exclusions: Array=[]
    if display_geometry.get("keyboard_visible",false): exclusions.append(display_geometry.get("keyboard_rect",Rect2()))
    if candidate_strip!=null and candidate_strip.visible: exclusions.append(candidate_strip.get_global_rect())
    if _node_live(keyboard_fallback) and keyboard_fallback.visible: exclusions.append(keyboard_fallback.get_global_rect())
    var dp: float=float(display_geometry.get("dp_scale",1.0))
    # The old physical 32 px ceiling shrank the handset edge to 10.7 dp at 3x.
    var edge:=20.0*dp if handheld_ui else minf(32,16*dp)
    var back_distance:float=(40.0 if handheld_ui else 64.0)*dp
    var direction:float=1.2 if handheld_ui else 1.5
    if _side_open():
        var area:=Rect2(Vector2.ZERO,session.viewport_size)
        var regions:=[{"id":"side","role":"app_content","rect":area,"z_order":1}]
        for zone:Rect2 in exclusions:
            if zone.has_area():regions.append({"id":"keyboard","role":"ime","rect":zone,"z_order":2})
        router.configure(Model.FULLSCREEN,session.viewport_size,regions,{"bottom_rect":Rect2(),"home_roi":Rect2(),
            "phone_edges":handheld_ui,"home_dp_scale":dp,"back_axis_ratio":direction,
            "back_enabled":true,"back_rect":area,"back_edge":edge,"back_threshold":back_distance,
            "back_mouse_preview":true,"back_exclusions":exclusions})
        _push_gui_events(router.take_gui_releases())
        return
    var chrome_exclusions: Array=exclusions.duplicate()
    if _node_live(scene_return) and scene_return.visible:chrome_exclusions.append(scene_return.get_global_rect())
    # Edit feedback scales the bar. The exclusion follows the fixed status
    # row so the next pointer packet cannot invalidate the very same Down.
    if home_editing:chrome_exclusions.append(status_bar.get_global_rect())
    if _node_live(system_chrome) and not chrome_panel.is_empty():
        # Freeze captures through progress; presentation must not revoke its own
        # gesture by moving the protected controls on the next input event.
        if chrome_preview.is_empty() and pointer.is_finite() and router.active_count()==0:
            chrome_protected_rects=system_chrome.protected_rects().duplicate()
            chrome_drag_rect=system_chrome.drag_rect()
        chrome_exclusions.append_array(chrome_protected_rects)
    var mouse_preview:=OS.get_name() not in ["Android","iOS"]
    var launching:=not deployment.is_empty()
    var allow_search:=session.mode==Model.HOME and not launching and not home_editing and not library_open and page_motion.is_empty() and not scene_owned and computer_scene.role!="client" and chrome_panel.is_empty() and not _has_visible_popup(get_tree().root)
    if launching: bottom=Rect2();home_roi=Rect2()
    var phone:=handheld_ui and not home_editing and chrome_panel.is_empty() and bottom.has_area()
    if handheld_ui and not phone:bottom=Rect2()
    var results_id:=-1
    if phone and _view_live(session.focused) and views[session.focused].app_id=="settings":
        var nav:Control=views[session.focused].settings_nav
        if _node_live(nav) and nav.search.is_visible_in_tree():results_id=session.focused
    var pulling:=handheld_ui and chrome_panel.is_empty()
    var can_leave:=launching or library_open or home_editing or not chrome_panel.is_empty()
    var canceled: Array=router.configure(session.mode,session.viewport_size,[] if launching else _hit_regions(pointer),{
        "settings_results":results_id,"phone_navigation":phone,"up_threshold":54*dp if phone else 64.0,
        "phone_edges":handheld_ui,"phone_safe":display_geometry.get("system_safe_rect",Rect2()),
        "bottom_rect":bottom,"home_roi":home_roi,"home_editing":home_editing,"home_search":allow_search,
        "home_turn":_live_tiles(),"home_dp_scale":dp,"back_enabled":can_leave or session.mode!=Model.HOME,
        "back_home":can_leave,"back_rect":session.display_area(),"back_edge":edge,"back_threshold":back_distance,
        "back_axis_ratio":direction,"back_exclusions":exclusions,"back_mouse_preview":mouse_preview,
        "phone_shade":handheld_ui,"chrome_enabled":deployment.is_empty(),"chrome_open":not chrome_panel.is_empty(),
        "chrome_panel":chrome_panel if not chrome_panel.is_empty() else "notifications",
        "chrome_rect":status_bar.get_global_rect(),"chrome_split":status_bar.get_global_rect().get_center().x,
        "chrome_panel_rect":chrome_drag_rect,"chrome_threshold":(36.0 if pulling else 64.0)*dp,
        "chrome_axis_ratio":direction if pulling else 1.5,"chrome_exclusions":chrome_exclusions,"chrome_mouse_preview":mouse_preview})
    for action in canceled: _action(action)
    _push_gui_events(router.take_gui_releases())
func _native_scroll_at(position:Vector2)->bool:
    if not handheld_ui or _side_open():return false
    if not chrome_panel.is_empty():return system_chrome.native_scroll_at(position)
    if session.mode!=Model.FULLSCREEN:return false
    if not _view_live(session.focused):return false
    var view:Control=views[session.focused]
    if view.app_id!="settings" or not _node_live(view.settings_nav):return false
    var nav:Control=view.settings_nav
    return nav.current=="wallpaper" and nav.is_visible_in_tree() and nav.scroll.get_global_rect().has_point(position)

func _push_gui_events(events: Array) -> void:
    if events.is_empty(): return
    if not _node_live(self):return
    if _node_live(gui_scroll_retirement):gui_scroll_retirement.before_events(events)
    gui_dispatch=true
    for event in events:
        if handheld_ui and event is InputEventMouseButton and event.pressed:
            _reopen_local_editor(event.position)
        if event is InputEvent:
            var native_scroll:bool=event is InputEventMouseButton and event.pressed and _native_scroll_at(event.position)
            var outgoing:InputEvent=gui_scroll_retirement.scroll_event(event,native_scroll) if _node_live(gui_scroll_retirement) else event
            get_viewport().push_input(outgoing,true)
    gui_dispatch=false

# A reserved edge does not focus an editor until the touch is handed to GUI.
func _reopen_local_editor(at:Vector2) -> void:
    if keyboard_dismissed_epoch<0 or not is_instance_valid(text_session.editor):return
    var target:Control=text_session.editor
    # A client proxy covers more than the actual editor; it owns its reopen.
    if not target.has_method("take_reopen") and target.get_global_rect().has_point(at):keyboard_dismissed_epoch=-1

func _cancel_input(reason: String) -> void:
    if _node_live(overview):
        overview.cancel_gesture()
        _end_phone_pull()
    _stop_workspace_flight()
    _hide_back_hint();_hide_chrome_preview()
    if _node_live(gui_scroll_retirement): gui_scroll_retirement.retire_context()
    if is_instance_valid(touch_keyboard): touch_keyboard.cancel_pressed(reason)
    if router!=null:
        router.cancel_all(reason)
        _push_gui_events(router.take_gui_releases())
    _cancel_home_drag()
func _cancel_keyboard_engine_initialization() -> void:
    if keyboard_engine_pending:
        if _keyboard_plan_frame<0:keyboard_engine.cancel_initialize()
        keyboard_engine_attempted=false
    _keyboard_plan_frame=-1
    keyboard_engine_pending=false
    keyboard_engine_owner=null
    keyboard_controller.set_engine_loading(false)

func _sync_keyboard_engine(owner: Control,eligible: bool) -> void:
    if not eligible:
        _cancel_keyboard_engine_initialization()
        return
    if keyboard_engine_pending and (keyboard_engine_owner==null or keyboard_engine_owner.get_ref()!=owner):
        _cancel_keyboard_engine_initialization()
    if keyboard_engine_attempted: return
    # Publishing a dictionary changes the key strip and its tickets. Keep
    # Return, Delete and the other controls usable while loading.
    if keyboard_engine_pending and _node_live(touch_keyboard) and touch_keyboard.activation_held():return
    # Reserve the candidate strip on the first handheld layout, even if
    # focus arrives inside a pointer packet (including the macOS preview).
    # The next frame must still have the same eligible editor.
    if not keyboard_engine_pending and handheld_ui:
        _keyboard_plan_frame=Engine.get_process_frames()
        keyboard_engine_owner=weakref(owner)
        keyboard_engine_pending=true
        keyboard_controller.set_engine_loading(true)
        return
    # Revoke a changed owner immediately, but never inspect a receipt or
    # enter the native loader while routing a phone input packet. The next
    # process tick rechecks the owner and advances the same pending request.
    if handheld_ui and _input_depth>0:return
    if _keyboard_plan_frame==Engine.get_process_frames():return
    var polling:=keyboard_engine_pending and _keyboard_plan_frame<0
    var result: Dictionary=keyboard_engine.poll_initialize() if polling else keyboard_engine.request_initialize()
    # A transient reentrant refusal is not a permanent failed initialization.
    if not result.get("accepted",false) and result.get("reason","")=="busy": return
    _keyboard_plan_frame=-1
    keyboard_engine_pending=bool(result.get("accepted",false)) and bool(result.get("pending",false))
    keyboard_engine_owner=weakref(owner) if keyboard_engine_pending else null
    keyboard_engine_attempted=not keyboard_engine_pending
    keyboard_controller.set_engine_loading(keyboard_engine_pending)
    if not keyboard_engine_pending and result.get("accepted",false):
        keyboard_controller.bind_engine(keyboard_engine)

func _chrome_editor(owner:Control) -> bool:
    return handheld_ui and not chrome_panel.is_empty() and chrome_preview.is_empty() and _node_live(system_chrome) and system_chrome.devices.owns_editor(owner)

func _chrome_editor_changed() -> void:
    if not _ui_live() or quitting:return
    if _chrome_editor(get_viewport().gui_get_focus_owner()):
        _sync_text_input()
    elif text_session.focused:
        _dismiss_touch_keyboard()
        text_session.end("quick_device")
        input_method.revoke("quick_device")

func _sync_text_input() -> void:
    if _locked():
        if get_viewport().gui_get_focus_owner()!=null:_release_gui_editing()
        return
    if not _foreground_available() or quitting or not _ui_live():
        _cancel_keyboard_engine_initialization()
        return
    var owner:=get_viewport().gui_get_focus_owner()
    if not chrome_panel.is_empty() and not _chrome_editor(owner):
        _cancel_keyboard_engine_initialization()
        if text_session.focused:_chrome_editor_changed()
        return
    var owner_id: int=owner.get_instance_id() if _node_live(owner) else 0
    if owner_id!=layout_focus_owner_id:
        layout_focus_owner_id=owner_id
        _queue_view_layout()
    var focused_view: Variant=views.get(session.focused)
    var owned: bool=_window_ui_live() and session.mode!=Model.HOME and _node_live(focused_view) and focused_view.visible and is_instance_valid(owner) and focused_view.is_ancestor_of(owner)
    if not chrome_panel.is_empty():owned=_chrome_editor(owner)
    if _library_active() and owner==home_navigation.search: owned=true
    if folder_sheet.visible and owner==folder_sheet.title:owned=true
    if _side_open():owned=side_sheet.assistant.visible and owner==side_sheet.assistant.field
    if (owner is LineEdit or owner is TextEdit) and not InputMethod.NativeEdit.has_live_ancestry(owner): owned=false
    if (owner is LineEdit or owner is TextEdit) and owner.is_visible_in_tree() and owned:
        var sensitive: bool=owner.secret if owner is LineEdit else false
        # Validate large immutable dictionaries on a worker; only main-thread
        # native activation happens after the same eligible field is rechecked.
        var needs_chinese: bool=preferences.get("keyboard_mode","local")=="local" and keyboard_controller.language()=="zh" and not sensitive and InputMethod.NativeEdit.availability(owner).is_empty()
        _sync_keyboard_engine(owner,needs_chinese)
        text_session.begin(str(owner.get_instance_id()),owner,sensitive,owner is TextEdit)
        if keyboard_dismissed_epoch==text_session.epoch and owner.has_method("take_reopen") and owner.take_reopen():
            keyboard_dismissed_epoch=-1
        text_session.sync_from_editor()
        text_session.set_keyboard(display_geometry.get("keyboard_visible",false),display_geometry.get("keyboard_rect",Rect2()))
        input_method.begin(owner,text_session.epoch,sensitive)
        keyboard_controller.refresh()
        if keyboard_controller.has_composition(): text_session.set_composing(true,text_session.epoch)
    else:
        _cancel_keyboard_engine_initialization()
        if text_session.focused:
            text_session.end("focus_changed")
            input_method.revoke("focus_changed")
    if (owner is LineEdit or owner is TextEdit) and not owned:
        # Logical window focus owns native editing. A tap on a non-focusable
        # control in another application must not keep editing the old window.
        owner.release_focus()
    _refresh_touch_keyboard()
func _set_native_keyboard_policy(node: Node) -> void:
    if node is LineEdit or node is TextEdit:
        node.virtual_keyboard_enabled=preferences.get("keyboard_mode","local")=="system"
    if node is TextEdit:
        var reveal:=_reveal_resized_caret.bind(node.get_instance_id())
        if not node.resized.is_connected(reveal):node.resized.connect(reveal,CONNECT_DEFERRED)
    for child in node.get_children(): _set_native_keyboard_policy(child)

func _reveal_resized_caret(field_id:int) -> void:
    # A taller dock can leave the last line below the new scroll viewport.
    # Wait for native layout and only scroll the same live, focused editor.
    if not text_session.focused or not display_geometry.get("keyboard_docked",false) or not _foreground_available():return
    var field:=text_session.editor
    if not _node_live(field) or field.get_instance_id()!=field_id or not field is TextEdit:return
    if field.has_focus() and field.is_visible_in_tree():field.adjust_viewport_to_caret()

func _refresh_touch_keyboard() -> void:
    if not _node_live(touch_keyboard) or not _node_live(status_bar) or platform_display_geometry.is_empty(): return
    var local: bool=preferences.get("keyboard_mode","local")=="local"
    var editing:bool=_chrome_editor(text_session.editor) if is_instance_valid(text_session.editor) else false
    var eligible:bool=editing or (chrome_panel.is_empty() and (session.mode!=Model.HOME or _library_active() or _side_open()))
    var enabled: bool=eligible and local and text_session.focused and keyboard_dismissed_epoch!=text_session.epoch and _foreground_available() and deployment.is_empty() and expanding_id<0 and not _has_visible_popup(get_tree().root)
    var base: Rect2=platform_display_geometry.get("content_rect",session.display_area())
    var safe: Rect2=platform_display_geometry.get("system_safe_rect",Rect2(Vector2.ZERO,session.viewport_size))
    # Layout from the unoccluded baseline, never from its own reduced area.
    var usable:=Rect2(base.position,Vector2(base.size.x,safe.end.y-base.position.y))
    var protected:Array=[status_bar.get_global_rect()]
    if not handheld_ui:protected.append(platform_display_geometry.get("gesture_rect",Rect2()))
    for view in _live_views():
        if view.visible and view.title_bar.visible: protected.append(view.title_bar.get_global_rect())
    var dp:=float(platform_display_geometry.get("dp_scale",1.0))
    var editing_reserve:=96*dp
    if editing:editing_reserve=228*dp
    elif _side_open():editing_reserve=148*dp
    elif _library_active(): editing_reserve=(122 if usable.size.x>usable.size.y else 215)*dp
    if is_instance_valid(text_session.editor):
        for view in _live_views():
            if view.visible and view.is_ancestor_of(text_session.editor):
                var candidate_height:=maxf(48*dp,candidate_strip.get_combined_minimum_size().y) if candidate_strip.visible else 0.0
                editing_reserve=maxf(editing_reserve,view.editing_minimum_height(dp)+candidate_height)
                break
    touch_keyboard.set_editing_reserve(editing_reserve)
    touch_keyboard.set_layout(usable,protected,dp)
    keyboard_controller.set_active(enabled)
    keyboard_dispatcher.set_active(enabled and keyboard_controller.language()=="zh")
    touch_keyboard.set_active(enabled)
    if keyboard_fallback.visible: _layout_keyboard_fallback()
    _merge_keyboard_geometry()
func _touch_keyboard_layout_changed(_snapshot: Dictionary) -> void:
    _merge_keyboard_geometry()
func _keyboard_fallback_changed(descriptor: Dictionary) -> void:
    if not _node_live(keyboard_fallback): return
    keyboard_fallback.visible=descriptor.get("active",false) and _foreground_available() and (chrome_panel.is_empty() or _chrome_editor(get_viewport().gui_get_focus_owner()))
    keyboard_fallback_epoch=int(descriptor.get("epoch",-1))
    if not keyboard_fallback.visible: return
    keyboard_fallback_system.disabled=not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD)
    keyboard_fallback_system.tooltip_text="当前平台没有系统触屏键盘" if keyboard_fallback_system.disabled else "切换到系统键盘"
    keyboard_fallback_text.text="屏幕空间不足，请收起键盘或旋转屏幕。" if keyboard_fallback_system.disabled else str(descriptor.get("message","屏幕空间不足。"))
    _layout_keyboard_fallback()

func _layout_keyboard_fallback() -> void:
    # At precisely the time the keyboard no longer fits, applying the same
    # oversized metrics to its escape controls can push both below the screen.
    var area: Rect2=platform_display_geometry.get("content_rect",session.display_area())
    var dp:=maxf(.75,minf(float(platform_display_geometry.get("dp_scale",1.0)),minf(area.size.x/264.0,area.size.y/116.0)))
    var signature: Array=[area,dp,preferences.dark,preferences.reduce_transparency]
    if signature==keyboard_fallback_geometry: return
    keyboard_fallback_geometry=signature
    keyboard_fallback.theme=MobileTheme.create_theme(preferences.dark,StartVisualTokens.DEFAULT_ACCENT,dp,preferences.reduce_transparency)
    GuiMetrics.stylebox(keyboard_fallback,"panel",MobileTheme.flat(Color.TRANSPARENT,StartVisualTokens.BAR_RADIUS,9),dp)
    Acrylic.configure(keyboard_fallback,preferences.dark,preferences.reduce_transparency,StartVisualTokens.BAR_RADIUS,dp)
    GuiMetrics.font_size(keyboard_fallback_text,"font_size",13,dp)
    keyboard_fallback_text.size_flags_vertical=Control.SIZE_EXPAND_FILL
    keyboard_fallback_text.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    keyboard_fallback_text.max_lines_visible=2
    keyboard_fallback_text.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    var actions:=keyboard_fallback_dismiss.get_parent()
    GuiMetrics.constant(actions,"separation",6,dp)
    for button: Button in [keyboard_fallback_dismiss,keyboard_fallback_system]:
        button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        button.size_flags_stretch_ratio=1.0 if button==keyboard_fallback_dismiss else 1.6
        button.clip_text=true
        button.custom_minimum_size=Vector2(0,maxf(44,44*dp))
        GuiMetrics.font_size(button,"font_size",13,dp)
    var height:=minf(maxf(94,ceilf(110*dp)),area.size.y)
    keyboard_fallback.position=Vector2(area.position.x,area.end.y-height)
    keyboard_fallback.size=Vector2(area.size.x,height)

func _keyboard_fallback_action(system: bool) -> void:
    if not _foreground_available() or quitting or not _node_live(keyboard_fallback) or not keyboard_fallback.visible or not touch_keyboard.fallback_is_current(keyboard_fallback_epoch): return
    if system:
        if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): return
        _preference_changed("keyboard_mode","system")
    else: _dismiss_touch_keyboard()
func _merge_keyboard_geometry() -> void:
    if platform_display_geometry.is_empty() or touch_keyboard==null: return
    var next:=platform_display_geometry.duplicate(true)
    # Choosing local ignores stale platform keyboard measurements. Native
    # editors also have their system virtual keyboard disabled in this mode.
    if preferences.get("keyboard_mode","local")=="local":
        var occupied: Rect2=touch_keyboard.occupied_rect()
        next["keyboard_visible"]=occupied.has_area();next["keyboard_rect"]=occupied
        next["keyboard_docked"]=occupied.has_area()
        # An edge-to-edge keyboard has its own bottom padding. Share it with
        # the gesture without stacking another empty navigation strip below.
        var navigation: Rect2=next.get("gesture_rect",Rect2())
        if handheld_ui and navigation.intersects(occupied):
            var last_key:=ceilf(touch_keyboard.key_area_end())
            var bottom:=navigation.end.y
            navigation.position.y=maxf(last_key,navigation.position.y)
            navigation.size.y=maxf(0,bottom-navigation.position.y)
            next["gesture_rect"]=navigation
        next["gesture_enabled"]=navigation.has_area() and (handheld_ui or not navigation.intersects(occupied))
        var available: Rect2=next.content_rect
        if occupied.has_area(): available.size.y=maxf(0,occupied.position.y-available.position.y)
        next["available_rect"]=available
    var signature: Array=[next.get("keyboard_visible",false),next.get("keyboard_rect",Rect2()),next.get("available_rect",Rect2())]
    # A toolkit can disable text input on button Down. Revoke the editor
    # immediately, but changing the client's size before Up loses that click.
    # The next input sync applies the pending geometry once the contact ends.
    if signature!=local_keyboard_signature and session.mode!=Model.HOME and _view_live(session.focused) and next.content_rect==display_geometry.get("content_rect",Rect2()):
        var surface:Control=views[session.focused].external_surface
        if _node_live(surface) and surface.has_press_in_flight():return
    display_geometry=next
    if handheld_ui and not chrome_panel.is_empty() and _node_live(system_chrome) and system_chrome.devices.visible:
        system_chrome.devices.set_keyboard(next.get("keyboard_rect",Rect2()) if next.get("keyboard_visible",false) else Rect2())
    if folder_sheet.visible:folder_sheet.fit(next.available_rect,_folder_origin(folder_sheet.anchor))
    text_session.set_keyboard(next.get("keyboard_visible",false),next.get("keyboard_rect",Rect2()))
    if signature!=local_keyboard_signature:
        local_keyboard_signature=signature;keyboard_bases.clear();keyboard_focus_epoch=-1
        _queue_view_layout();_layout_hint();_layout_home_navigation()
func _dismiss_touch_keyboard() -> void:
    keyboard_controller.set_active(false);keyboard_dispatcher.set_active(false)
    keyboard_dismissed_epoch=text_session.epoch
    if is_instance_valid(text_session.editor) and text_session.editor.has_method("dismiss_keyboard"):
        text_session.editor.dismiss_keyboard()
    if touch_keyboard!=null: touch_keyboard.set_active(false)
    _merge_keyboard_geometry()
func _local_composition_busy() -> bool:
    return keyboard_controller.has_composition()
func _native_wayland_touch_activation_available() -> bool:
    return OS.get_name()=="Linux" and DisplayServer.get_name().to_lower()=="wayland"
func _reconcile_wayland_touch_focus(event: InputEvent) -> bool:
    # Wayland touch targets a surface without wl_keyboard.enter. Godot's
    # native has_focus() can therefore be true during this new Down while our
    # startup cache still says unfocused. This only reconciles that cache;
    # it never fabricates a native focus signal or revives an editing lease.
    # True means continue to the ordinary gates, not that input is authorized.
    if not window_unfocused or not _native_wayland_touch_activation_available(): return true
    var side_down:bool=handheld_ui and event is InputEventKey and SideKeys.key(event)!=KEY_NONE and event.pressed and not event.echo
    if not side_down and (not event is InputEventScreenTouch or not event.pressed or event.canceled): return true
    if quitting or application_paused or application_unfocused or window_input_retiring or not window_input_releases.is_empty() or not _window_ui_live(): return true
    var native_window:=get_window()
    if not _node_live(native_window) or not native_window.visible or event.window_id!=native_window.get_window_id() or not _window_has_native_focus(native_window): return true
    if router!=null and router.active_count()!=0: return true
    var context:=platform_session.snapshot()
    if context.attached and not context.available: return true
    window_focus_epoch+=1
    geometry_activity_revision+=1
    var expected_epoch:=window_focus_epoch
    var expected_activity_epoch:=foreground_activity_epoch
    window_unfocused=false
    _sync_foreground_reasons()
    # Provider/resume callbacks may retire or replace the owner immediately.
    # An ABA transition cannot promote this Down into a later focus generation.
    return expected_epoch==window_focus_epoch and expected_activity_epoch==foreground_activity_epoch and _window_ui_live() and get_window()==native_window
func _locked()->bool:
    return is_instance_valid(lock_screen) and lock_screen.visible

func _sync_notice_lock() -> void:
    # The platform and the phone cover can overlap. Only the final unlock
    # may expose a private notification or make its actions usable again.
    var hidden:bool=_locked() or screen_power.is_screen_off() or platform_session.snapshot().get("locked",false)
    if hidden:_hide_linux_banner(true)
    if not notifications.set_locked(hidden) and _ui_live():call_deferred("_sync_notice_lock")

func _lock_status()->Dictionary:
    if not is_instance_valid(lock_screen):return {}
    return {"pin":lock_screen.pin.protected,"can_set":lock_screen.pin.available()}

func _lock_request(operation:String,id:int,owner:WeakRef)->void:
    if not _view_command_live(id,owner) or session.focused!=id or views[id].app_id!="settings":return
    if not chrome_panel.is_empty() or views[id].settings_nav.current!="power":return
    if operation in ["setup","remove"] and not lock_screen.pin.available():return
    if operation=="remove" and not lock_screen.pin.protected:return
    _lock(operation)

func _lock_bounds()->Rect2:
    return platform_display_geometry.get("system_safe_rect",Rect2(Vector2.ZERO,session.viewport_size))

func _lock(operation:String)->void:
    if not _node_live(lock_screen) or quitting:return
    if _locked() and operation!="lock":return
    if _side_open():_close_side()
    if not deployment.is_empty():_cancel_deployment()
    _cancel_expansion()
    _close_system_chrome()
    if system_chrome.exiting:system_chrome.finish_exit()
    if overview.visible:overview.dismiss_menu()
    _hide_owned_popups(self)
    _hide_linux_banner()
    for settings_view in _live_views():
        if settings_view.app_id=="settings" and _node_live(settings_view.settings_nav):settings_view.settings_nav.hardware.cancel_join()
    _cancel_input("screen_lock")
    _release_gui_editing()
    if keyboard_controller.has_composition():keyboard_controller.cancel_composition()
    input_method.revoke("screen_lock")
    text_session.end("screen_lock")
    _dismiss_touch_keyboard()
    tap_feedback.reset()
    lock_screen.present(operation,_lock_bounds(),float(display_geometry.get("dp_scale",1.0)),preferences)
    _sync_notice_lock()
    performance_feed.reconsider()
    _sync_external_input_focus()

func _lock_closed(result:String)->void:
    if not _window_ui_live() or quitting:return
    _sync_notice_lock()
    performance_feed.reconsider()
    tap_feedback.reset()
    _sync_external_input_focus()
    _configure_router()
    if result in ["saved","removed"]:_sync_screen_power_controls()

func _side_open() -> bool:
    return is_instance_valid(side_sheet) and side_sheet.visible

func _side_bounds() -> Rect2:
    var bounds:Rect2=display_geometry.get("available_rect",session.display_area())
    if _node_live(candidate_strip) and candidate_strip.visible:
        bounds.size.y=minf(bounds.size.y,candidate_strip.get_global_rect().position.y-bounds.position.y)
    return bounds

func _side_available() -> bool:
    if quitting or screen_power.is_screen_off() or not _window_ui_live():return false
    if _foreground_available():return true
    # A handset may receive its first side key before a keyboard focus event.
    # Only local side controls are eligible. Never bring an app or editor into
    # the foreground, and never reuse this exception after actual focus loss.
    return not window_input_retiring and window_input_releases.is_empty() and (session.mode==Model.HOME or _locked()) and _mapped_kiosk_start(platform_session.snapshot())

func _show_side(which:String) -> void:
    if not _node_live(side_sheet) or not _side_available():return
    if which==SideKeys.SHORT:
        if _side_open():_close_side()
        if _locked() and lock_screen.purpose=="lock":lock_screen.relock()
        else:_lock("lock")
        return
    if _locked():
        if which!=SideKeys.POWER_MENU:return
        lock_screen.interrupt()
    side_sheet.z_index=101 if _locked() else 0
    if _side_open() and side_sheet.kind==which:return
    if not deployment.is_empty():_cancel_deployment()
    _cancel_expansion()
    _close_system_chrome()
    if system_chrome.exiting:system_chrome.finish_exit()
    if overview.visible:overview.dismiss_menu()
    _hide_owned_popups(self)
    _cancel_input("side_open")
    _hide_linux_banner()
    _release_gui_editing()
    _sync_text_input()
    if not _side_available() or not _node_live(side_sheet):return
    var dp:=float(display_geometry.get("dp_scale",1.0))
    if side_sheet.present(which,_side_bounds(),dp,preferences,PhoneMotion.speed(preferences)):
        _set_native_keyboard_policy(side_sheet)
        _sync_external_input_focus()
        _configure_router()

func _side_back() -> void:
    if not _side_open():return
    if side_sheet.assistant.visible and side_sheet.assistant.menu.visible:
        side_sheet.assistant.menu.hide()
    elif keyboard_controller.has_composition():keyboard_controller.cancel_composition()
    elif touch_keyboard.visible:_dismiss_touch_keyboard()
    else:_close_side()

func _close_side() -> void:
    if not _side_open():return
    _cancel_input("side_close")
    _release_gui_editing()
    if keyboard_controller.has_composition():keyboard_controller.cancel_composition()
    text_session.end("side_close")
    input_method.revoke("side_close")
    _dismiss_touch_keyboard()
    side_sheet.retire()
    side_sheet.z_index=0
    _sync_external_input_focus()
    _configure_router()

func _retire_side() -> void:
    side_keys.cancel()
    if _side_open():_close_side()

func _side_input(event:InputEvent) -> void:
    frame_policy.note_activity(Time.get_ticks_msec())
    if event is InputEventKey:
        if event.keycode in [KEY_ESCAPE,KEY_BACK] or event.physical_keycode==KEY_ESCAPE:
            if event.pressed and not event.echo:_side_back()
        elif side_sheet.assistant.visible and side_sheet.assistant.field.has_focus() and event.keycode!=KEY_TAB:
            _sync_text_input()
            if not keyboard_dispatcher.feed(event).get("handled",false) and not input_method.handle_key(event).get("handled",false):return
        get_viewport().set_input_as_handled()
        return
    if event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouse:
        touch_keyboard.observe_pointer(event)
        var down:bool=(event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed and not event.canceled
        if down and side_sheet.assistant.visible and side_sheet.assistant.field.get_global_rect().has_point(event.position):
            keyboard_dismissed_epoch=-1
        _sync_text_input()
        _configure_router()
        var result:Dictionary=router.feed(event)
        var events:Array=result.get("gui_events",[])
        if not events.is_empty() or result.get("handled",false):get_viewport().set_input_as_handled()
        _push_gui_events(events)
        for action in result.get("actions",[]):
            if action.get("kind","")=="navigation_back":_side_back()
        return
    get_viewport().set_input_as_handled()

func _input(event: InputEvent) -> void:
    # Internal cancellation releases must still reach the native controls.
    if gui_dispatch: return
    if is_instance_valid(tap_feedback) and not _locked() and _foreground_available() and not quitting and not screen_power.is_screen_off():
        if tap_feedback.observe(event,float(display_geometry.get("dp_scale",1.0)),Time.get_ticks_msec()) and preferences.get("tap_sound",true):
            tap_feedback.play()
    _input_depth+=1
    _route_input(event)
    _input_depth-=1

func _route_input(event:InputEvent) -> void:
    if screen_power.intercept_input(event):
        get_viewport().set_input_as_handled();return
    if event is InputEventKey and ExternalApplicationSurface.drain_retired_keys(event):
        get_viewport().set_input_as_handled();return
    if router!=null and router.drain_retired_mouse(event):
        get_viewport().set_input_as_handled();return
    if _drain_retired_home_mouse(event):
        get_viewport().set_input_as_handled();return
    # Captured physical releases drain even after focus/background revocation.
    if event is InputEventKey and keyboard_dispatcher.drain_owned_key(event).get("handled",false):
        get_viewport().set_input_as_handled();return
    if not _reconcile_wayland_touch_focus(event):
        get_viewport().set_input_as_handled();return
    if handheld_ui and event is InputEventKey and SideKeys.key(event)!=KEY_NONE:
        if _side_available() and event.window_id==get_window().get_window_id():
            var now:=Time.get_ticks_msec()
            frame_policy.note_activity(now)
            var action:=side_keys.update(SideKeys.key(event),event.pressed,event.echo,now)
            if not action.is_empty():_show_side(action)
        get_viewport().set_input_as_handled()
        return
    if not _foreground_available() or quitting or not _window_ui_live():
        # Returning alone leaves Godot's GUI dispatch active, including native
        # text editing after the quit snapshot has already been saved.
        get_viewport().set_input_as_handled()
        return
    if _side_open():
        _side_input(event)
        return
    if _locked():
        frame_policy.note_activity(Time.get_ticks_msec())
        get_viewport().set_input_as_handled()
        # First native Down can renew the lease before the next frame.
        if not screen_power.is_screen_off():lock_screen.pause(false)
        lock_screen.handle(event)
        return
    if folder_sheet.visible:
        frame_policy.note_activity(Time.get_ticks_msec())
        if event is InputEventKey and event.pressed and event.keycode in [KEY_ESCAPE,KEY_BACK]:
            _navigate_back()
            get_viewport().set_input_as_handled()
        return
    if handheld_ui and _node_live(system_chrome) and system_chrome.exiting and (event is InputEventScreenTouch or event is InputEventMouseButton or event is InputEventKey) and event.pressed:
        # A new deliberate Down finishes the departing sheet immediately.
        system_chrome.finish_exit()
    if workspace_flight!=null and (event is InputEventScreenTouch or event is InputEventMouseButton or event is InputEventKey) and event.pressed:
        # A new Down belongs to the world where the user actually sees it.
        _stop_workspace_flight()
    if _node_live(application_lens) and application_lens.visible and ((event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed) or (event is InputEventKey and event.pressed)):
        # Resolve a new contact against the destination geometry immediately.
        # Move events and releases belonging to the launcher cannot interrupt.
        if application_lens.opening: _cancel_expansion()
        else: _reset_app_lens()
    if session.mode==Model.HOME and (event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouse):
        if not _node_live(home_input_history) or not home_input_history.allows_home_pointer():
            _home_input_history_unavailable("home_input_history_unavailable")
            # Conflict may first be observed by this very Up. A signal can
            # create its release debt after the early drain already ran.
            _drain_retired_home_mouse(event)
            get_viewport().set_input_as_handled()
            return
        if not _home_mouse_capacity_available(event):
            # The denied identity has no spare ledger slot for its future Up.
            # Preserve all owed releases and quarantine this mouse stream.
            home_native_mouse_overflow=true
            _home_input_history_unavailable("home_native_mouse_budget")
            get_viewport().set_input_as_handled();return
    frame_policy.note_activity(Time.get_ticks_msec())
    if not _foreground_available() or quitting or not _window_ui_live():
        get_viewport().set_input_as_handled();return
    # Cancel an in-flight pane gesture before the editor/IME consumes Escape.
    # Its old physical release remains retired and cannot reopen the pane.
    if not chrome_preview.is_empty() and event is InputEventKey and event.pressed and not event.echo and (event.physical_keycode==KEY_ESCAPE or event.keycode in [KEY_ESCAPE,KEY_BACK]):
        _close_system_chrome();get_viewport().set_input_as_handled();return
    if _library_active() and (event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed:
        home_navigation.stop_scrolling()
    if touch_keyboard!=null: touch_keyboard.observe_pointer(event)
    # A new deliberate tap of the same editor can reopen a dismissed keyboard.
    var press: bool=(event is InputEventScreenTouch and event.pressed and not event.canceled) or (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed)
    if press and (not handheld_ui or event is InputEventMouseButton):_reopen_local_editor(event.position)
    var captured:bool=router!=null and router.mode==session.mode and router.viewport_size==session.viewport_size and router.direct_motion(event) and deployment.is_empty() and chrome_panel.is_empty() and chrome_preview.is_empty() and not home_editing and not scene_owned and not _has_visible_popup(get_tree().root)
    if not captured or text_session.focused or get_viewport().gui_get_focus_owner()!=null or keyboard_engine_pending:
        _sync_text_input()
    if session.mode==Model.OVERVIEW and chrome_panel.is_empty() and event is InputEventKey and overview.handle_key(event):
        get_viewport().set_input_as_handled();return
    if event is InputEventKey and chrome_panel.is_empty() and _shell_navigation_key(event):
        get_viewport().set_input_as_handled();return
    if event is InputEventKey and chrome_panel.is_empty() and _view_live(session.focused):
        var terminal_owner: Variant=views[session.focused]
        if session.mode!=Model.HOME and terminal_owner.app_id=="calculator" and _node_live(terminal_owner.utility) and terminal_owner.utility.handle_key(event):
            get_viewport().set_input_as_handled();return
        if session.mode!=Model.HOME and terminal_owner.app_id=="terminal" and _node_live(terminal_owner.terminal_view) and terminal_owner.terminal_view.handle_key(event,_local_composition_busy()):
            get_viewport().set_input_as_handled();return
    if event is InputEventKey and event.keycode not in [KEY_ESCAPE,KEY_BACK] and event.physical_keycode!=KEY_ESCAPE and _view_live(session.focused):
        var focused_view: Variant=views[session.focused]
        if focused_view.application_kind=="external" and _node_live(focused_view.external_surface) and _external_input_available(session.focused):
            var external_key: Dictionary=focused_view.external_surface.handle_host_key(event)
            if external_key.get("handled",false): get_viewport().set_input_as_handled();return
    if event is InputEventKey and keyboard_dispatcher.feed(event).get("handled",false):
        get_viewport().set_input_as_handled();return
    if event is InputEventKey and input_method.handle_key(event).get("handled",false):
        get_viewport().set_input_as_handled();return
    if chrome_panel.is_empty() and event is InputEventKey and event.pressed and not event.echo and session.mode==Model.HOME and not library_open and (event.physical_keycode==KEY_E or event.keycode==KEY_E):
        _set_home_editing(not home_editing);get_viewport().set_input_as_handled();return
    if event is InputEventKey and event.pressed and not event.echo and (event.physical_keycode==KEY_ESCAPE or event.keycode in [KEY_ESCAPE,KEY_BACK]):
        if event.keycode==KEY_BACK: _platform_back()
        else: _navigate_back(true)
        get_viewport().set_input_as_handled();return
    if not chrome_panel.is_empty() and event is InputEventKey:
        if _chrome_editor(get_viewport().gui_get_focus_owner()):return
        var key: int=event.physical_keycode if event.physical_keycode!=0 else event.keycode
        if key in [KEY_TAB,KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_SPACE] and not event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed:
            var focus:=get_viewport().gui_get_focus_owner()
            if not _node_live(focus) or not system_chrome.is_ancestor_of(focus): system_chrome.focus_first()
            return
        get_viewport().set_input_as_handled();return
    if router==null: return
    var launching:=not deployment.is_empty()
    if launching and _node_live(launch_card) and launch_card.handle(event):
        get_viewport().set_input_as_handled();return
    var pointer:=Vector2(INF,INF)
    if (event is InputEventScreenTouch and event.pressed and not event.canceled) or (event is InputEventMouseButton and event.pressed): pointer=event.position
    if not captured:_configure_router(pointer)
    var result: Dictionary=router.feed(event)
    _capture_return_drag(event)
    if launching:
        # The launch card owns Cancel. Only a fresh edge gesture may also
        # leave the pending state. Never replay input into the new surface.
        if event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouse: get_viewport().set_input_as_handled()
        for action in result.get("actions",[]):
            if str(action.get("kind","")) in ["navigation_back","navigation_back_progress","navigation_back_cancel"]: _action(action)
        return
    # Mark the original touch before reinjection. Only the tagged primary
    # compatibility sequence reaches native GUI, never two mouse emulators.
    var gui_events: Array=result.get("gui_events",[])
    if not gui_events.is_empty() or result.get("handled",false): get_viewport().set_input_as_handled()
    for action in result.get("actions",[]): _action(action)
    _push_gui_events(gui_events)
func _home_input_history_unavailable(reason: String) -> void:
    # Only this Home policy seam extends cancellation to ordinary physical
    # GUI mouse captures. Router's existing touch/navigation rules stay intact.
    if session.mode!=Model.HOME:return
    var native_capture:=false
    var last:=Vector2.ZERO
    var touch_cancel: bool=router!=null and not router.gui_primary.is_empty()
    var policy: Node=home_input_history
    var generation: int=int(policy.snapshot().lease_generation) if _node_live(policy) else -1
    if session.mode==Model.HOME and router!=null:
        for key in router.contacts.keys():
            var contact: Dictionary=router.contacts[key]
            if contact.get("source","")!="mouse" or contact.get("owner","")!="gui":continue
            if contact.get("back_mouse_owned",false) or contact.get("chrome_mouse_owned",false):continue
            var identity:=str(key)
            if not identity.begins_with("mouse:"):continue
            if home_retired_native_mouse.has(identity) or home_retired_native_mouse.size()<MAX_RETIRED_HOME_MOUSE:
                home_retired_native_mouse[identity]=true
            else:
                # Never evict an owed release. Home's Down budget prevents
                # this under ordinary admission; bypassed/preexisting overflow
                # remains fail-closed until this Shell is replaced.
                home_native_mouse_overflow=true
            native_capture=true
            var position: Variant=contact.get("last")
            if position is Vector2 and position.is_finite():last=position
    # Snapshot and retire first: cancellation can synchronously dispatch GUI
    # callbacks. A later physical Up must never become a fresh native click.
    _cancel_input(reason)
    if not native_capture or touch_cancel:return
    if session.mode!=Model.HOME or quitting or window_input_retiring or not _window_ui_live():return
    if generation>=0 and (not _node_live(policy) or policy!=home_input_history or int(policy.snapshot().lease_generation)!=generation):return
    var outside:=Vector2(-1000000,-1000000)
    var motion:=InputEventMouseMotion.new();motion.device=load("res://scripts/touch_router.gd").GUI_TOUCH_DEVICE
    motion.position=outside;motion.global_position=outside;motion.relative=outside-last;motion.screen_relative=motion.relative
    motion.button_mask=MOUSE_BUTTON_MASK_LEFT
    var release:=InputEventMouseButton.new();release.device=motion.device
    release.position=outside;release.global_position=outside;release.button_index=MOUSE_BUTTON_LEFT
    release.button_mask=0;release.pressed=false
    _push_gui_events([motion,release])
func _drain_retired_home_mouse(event: InputEvent) -> bool:
    # Release-only debt survives mode/focus changes, as the physical packet has
    # no generation. It cannot hit-test, capture, navigate or dispatch GUI.
    if event.device==load("res://scripts/touch_router.gd").GUI_TOUCH_DEVICE:return false
    if not event is InputEventMouseMotion:
        if not event is InputEventMouseButton or event.button_index!=MOUSE_BUTTON_LEFT:return false
    var identity:="mouse:%d" % event.device
    if home_native_mouse_overflow:return true
    if not home_retired_native_mouse.has(identity):return false
    if event is InputEventMouseButton and not event.pressed:home_retired_native_mouse.erase(identity)
    return true
func _home_mouse_capacity_available(event: InputEvent) -> bool:
    if not event is InputEventMouseButton or event.button_index!=MOUSE_BUTTON_LEFT or not event.pressed:return true
    var identity:="mouse:%d" % event.device
    if home_retired_native_mouse.has(identity):return true
    if router!=null and router.contacts.has(identity) and router.contacts[identity].get("source","")=="mouse":return true
    var reserved: Dictionary=home_retired_native_mouse.duplicate()
    if reserved.size()>=MAX_RETIRED_HOME_MOUSE:return false
    if router!=null:
        for key in router.contacts:
            if router.contacts[key].get("source","")=="mouse":
                reserved[str(key)]=true
                if reserved.size()>=MAX_RETIRED_HOME_MOUSE:return false
    return true
func _action(action: Dictionary) -> void:
    match action.get("kind",""):
        "library_scroll": home_navigation.scroll_by(action.dy,action.dt,action.initial)
        "library_scroll_end": home_navigation.finish_scroll(action.active and not preferences.reduce_motion)
        "tile_open":
            if not library_open and page_motion.is_empty() and library_lift<0 and not _program_tap(action):_launch(int(action.get("id",-1)))
        "home_contact_begin", "home_contact_end", "home_contact_cancel", "home_search_pull", "home_search_end", "home_turn_pull", "home_turn_end": _home_contact(action)
        "home_pan":
            if action.has("touch_id") and action.has("sequence"): _home_contact(action)
            elif action.get("source","")=="wheel" and not home_editing and _home_end()<.001:
                _show_library(action.delta.x<0)
            else: _pan_home(action.get("delta",Vector2.ZERO))
        "home_edit_begin": _begin_home_drag(action)
        "home_tile_move": _move_home_drag(action)
        "home_tile_drop": _drop_home_drag(action)
        "home_tile_cancel":
            if _home_drag_matches(action): _cancel_home_drag()
        "canvas_pan":
            _move_workspace("canvas_pan",-1,action.get("delta",Vector2.ZERO))
        "application_focus":
            if int(action.get("id",-1))!=session.focused: _cancel_expansion()
            session.focus(int(action.get("id",-1)))
        "window_move":
            _move_workspace("window_move",int(action.get("id",-1)),action.get("delta",Vector2.ZERO))
        "workspace_gesture_begin", "workspace_gesture_progress": _workspace_preview(action)
        "workspace_gesture_cancel":
            # A normal short release settles visually. Lifecycle cancellation
            # still restores immediately and never waits for an animation.
            var duration:=0.0 if preferences.reduce_motion else .16
            var seconds:=duration if action.get("reason","")=="threshold_not_met" else 0.0
            workspace_presentation.cancel(action,self,seconds)
            if action.get("target","")=="overview":_end_phone_pull(seconds)
        "phone_home": _phone_home()
        "enter_overview":
            var was_previewing:=workspace_presentation.active()
            var handoff:Dictionary=workspace_presentation.take_commit(action)
            if was_previewing and not handoff.get("ok",false):return
            _open_overview(handoff.get("rects",{}).get(session.focused,Rect2()))
        "enter_tiling":
            var was_previewing:=workspace_presentation.active()
            var handoff: Dictionary=workspace_presentation.take_commit(action)
            if was_previewing and not handoff.get("ok",false): return
            workspace_handoff=handoff.get("rects",{}).get(session.focused,Rect2()) if handoff.get("ok",false) else Rect2()
            _enter_tiling();workspace_handoff=Rect2()
        "return_home":
            var was_previewing:=workspace_presentation.active()
            var handoff: Dictionary=workspace_presentation.take_commit(action)
            if (was_previewing and not handoff.get("ok",false)) or not _view_live(session.focused): return
            session.return_home()
        "close_window": _close_window(int(action.get("id",-1)))
        "restore_fullscreen": _fullscreen(int(action.get("id",-1)))
        "navigation_back":
            _hide_back_hint();_navigate_back()
        "navigation_back_progress": _show_back_hint(action)
        "navigation_back_cancel": _hide_back_hint()
        "chrome_open_progress": _show_chrome_progress(action)
        "chrome_open": _open_system_chrome(str(action.get("panel","")))
        "chrome_close": _close_system_chrome()
        "chrome_cancel":
            if not action.get("handoff",false):_hide_chrome_preview()

func _cancel_workspace_preview(_reason: String="canceled") -> void:
    _end_phone_pull()
    workspace_regrab.clear()
    workspace_presentation.cancel()

func _capture_return_drag(event: InputEvent) -> void:
    if not workspace_presentation.returning():
        workspace_regrab.clear();return
    if not workspace_regrab.is_empty():
        var contact: Dictionary=router.contacts.get(workspace_regrab.key,{})
        if contact.is_empty():
            workspace_regrab.clear()
            if event is InputEventScreenTouch and event.canceled: workspace_presentation.cancel()
            else: workspace_presentation.resume_return()
        elif router.contacts.size()!=1 or contact.get("sequence")!=workspace_regrab.sequence or contact.get("state") in ["canceled","multi_blocked"]:
            workspace_regrab.clear();workspace_presentation.cancel()
        return
    var pressed: bool=(event is InputEventScreenTouch and event.pressed and not event.canceled) or (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed)
    if not pressed or router.contacts.size()!=1: return
    var key: Variant=router.contacts.keys()[0]
    var contact: Dictionary=router.contacts[key]
    if contact.role!="window_bar" or contact.state!="pending" or not contact.id is int or not _view_live(contact.id) or not workspace_presentation.contains(contact.id): return
    var view: Control=views[contact.id]
    workspace_regrab={"key":key,"id":contact.id,"sequence":contact.sequence,"point":event.position,"local_point":view.get_global_transform().affine_inverse()*event.position}
    workspace_presentation.pause_return()

func _phone_pull_sample(id:int,p:float) -> void:
    if not _node_live(overview) or overview.visible:return
    var initial:bool=not overview.shade.visible or overview.pulling!=id
    overview.pull(id,p,float(display_geometry.get("dp_scale",1.0)),preferences)
    if _node_live(application_wash):application_wash.modulate.a=1.0-p
    if _node_live(touch_keyboard):touch_keyboard.modulate.a=1.0-smoothstep(0.0,.70,p)
    if _node_live(candidate_strip):candidate_strip.modulate.a=1.0-smoothstep(0.0,.70,p)
    if initial and _view_live(id):views[id].queue_redraw()

func _end_phone_pull(seconds:float=0.0) -> void:
    if not _node_live(overview) or overview.visible or not overview.shade.visible:return
    var id:int=overview.pulling
    if _pull_return!=null and _pull_return.is_valid():_pull_return.kill()
    _pull_return=null
    if seconds>0:
        _pull_return=create_tween().set_speed_scale(PhoneMotion.speed(preferences) if handheld_ui else 1.0)
        _pull_return.tween_method(func(p:float):_phone_pull_sample(id,p),overview.pull_amount,0.0,seconds)
        _pull_return.finished.connect(_end_phone_pull)
        return
    overview.end_pull()
    for node in [application_wash,touch_keyboard,candidate_strip]:
        if _node_live(node):node.modulate.a=1.0
    if _view_live(id):views[id].queue_redraw()

func _workspace_preview(action: Dictionary) -> void:
    if not _window_ui_live() or not _foreground_available() or quitting or not deployment.is_empty() or not chrome_panel.is_empty(): return
    var target: String=str(action.get("target",""))
    if target=="overview":
        if not handheld_ui:return
        if preferences.reduce_motion or session.mode==Model.OVERVIEW:return
        if action.kind=="workspace_gesture_begin":_end_phone_pull()
        var p:=PhoneMotion.lift(action.distance_px,session.display_area().size.y)
        _phone_pull_sample(-1 if session.mode==Model.HOME else session.focused,p)
        if session.mode not in [Model.FULLSCREEN,Model.TILING]:return
    if (target=="tiling" and session.mode!=Model.FULLSCREEN) or (target=="home" and session.mode!=Model.TILING): return
    if action.kind=="workspace_gesture_begin":
        _cancel_expansion()
        var captured: Dictionary={}
        for id in views:
            if _view_live(id) and views[id].visible and (target=="home" or id==session.focused): captured[id]=views[id]
        workspace_presentation.begin(action,captured,home_contents,computer_scene.role=="offline" and not scene_owned)
    else:
        workspace_presentation.update(action)
func _navigate_back(cancel_only_composition: bool=false) -> bool:
    if not _foreground_available() or quitting or not _window_ui_live(): return false
    if _side_open():
        _side_back()
        return true
    if _locked():
        lock_screen.back()
        return true
    if folder_sheet.visible:
        folder_sheet.dismiss()
        return true
    _hide_back_hint()
    if not deployment.is_empty():
        _cancel_input("back_launch");_cancel_deployment();return true
    if not chrome_panel.is_empty() or not chrome_preview.is_empty():
        if handheld_ui and system_chrome.devices.visible:
            system_chrome.devices.back()
            return true
        if handheld_ui and system_chrome.cancel_edit():return true
        _close_system_chrome()
        return true
    if session.mode==Model.OVERVIEW:
        if overview.dismiss_menu():return true
        if session.windows.has(overview.origin_id) and overview.origin_mode in [Model.FULLSCREEN,Model.TILING]:
            _overview_open(overview.origin_id,overview.origin_mode==Model.TILING)
        else:_phone_home()
        return true
    if keyboard_controller.has_composition():
        keyboard_controller.cancel_composition()
        if cancel_only_composition: return true
        if touch_keyboard!=null and touch_keyboard.visible:
            _dismiss_touch_keyboard();return true
    if home_editing:
        _cancel_input("back_edit");_set_home_editing(false);return true
    if not text_session.composing and touch_keyboard!=null and touch_keyboard.visible:
        _dismiss_touch_keyboard();return true
    var consumed: String=text_session.consume_back()
    if consumed!="unhandled" and (cancel_only_composition or consumed!="editing_finished"): return true
    if _library_active(): _show_library(false);return true
    if (session.mode==Model.FULLSCREEN or (handheld_ui and session.mode==Model.TILING)) and _view_live(session.focused) and views[session.focused].navigate_back(): return true
    if _return_handset() or _return_from_photos():return true
    if session.mode==Model.HOME and deployment.is_empty(): return false
    _cancel_input("return_home");_cancel_expansion();_return_to_start();return true
func _platform_back() -> bool:
    if not _foreground_available() or quitting or not _ui_live(): return false
    var frame: int=Engine.get_process_frames()
    if frame==last_platform_back_frame: return false
    last_platform_back_frame=frame
    if _has_visible_popup(self):
        _cancel_input("platform_back_popup");_hide_owned_popups(self);return true
    return _navigate_back()
func _hide_back_hint() -> void:
    if is_instance_valid(back_hint): back_hint.visible=false
func _show_back_hint(action: Dictionary) -> void:
    if not _foreground_available() or not _window_ui_live() or not is_instance_valid(back_hint): return
    var progress: float=clampf(float(action.get("progress",0.0)),0,1)
    if progress<=0: _hide_back_hint();return
    var at: Variant=action.get("position",Vector2.ZERO)
    if not at is Vector2 or not at.is_finite(): _hide_back_hint();return
    var area:=session.display_area()
    var right: bool=action.get("side","")=="right"
    back_hint_arrow.text="›" if right else "‹"
    var dp:float=display_geometry.get("dp_scale",1.0) if handheld_ui else 1.0
    back_hint.size=Vector2(40,56)*dp
    var inset:=dp*6.0*progress if handheld_ui and not preferences.reduce_motion else 0.0
    var x:=area.end.x-back_hint.size.x-inset if right else area.position.x+inset
    back_hint.position=Vector2(x,clampf(at.y-back_hint.size.y*.5,area.position.y,maxf(area.position.y,area.end.y-back_hint.size.y)))
    # Only a committed edge reaches full brightness. Retraction dims it again.
    back_hint.modulate.a=(1.0 if progress>=1.0 else .2+.45*progress) if handheld_ui else .35+.65*progress
    back_hint.visible=true
func _queue_system_chrome_refresh() -> void:
    if not _ui_live() or chrome_refresh_queued: return
    chrome_refresh_queued=true;_refresh_system_chrome.call_deferred()
func _refresh_system_chrome() -> void:
    chrome_refresh_queued=false
    performance_feed.reconsider()
    if not _window_ui_live() or not _node_live(system_chrome): return
    var tasks: Array=[]
    for record in session.windows.values():
        var task:={"id":record.id,"app":record.app,"title":record.title,"focused":record.id==session.focused and session.mode!=Model.HOME}
        if record.kind=="external":
            task.app="external"
            task.key=record.application_key
            task.icon=linux_views.icons.get(record.application_key)
        tasks.append(task)
    var device_state:=_device_state()
    for view in _live_views():
        if view.app_id=="settings" and _node_live(view.settings_nav):view.settings_nav.sync_device(device_state)
    # The desktop status strip owns the collapsed projection. A new device
    # sequence may rebuild the entire controls tree. Do that only while the
    # shade is open or being revealed. Both entry paths queue this refresh.
    if not desktop_tiles or not chrome_panel.is_empty() or not chrome_preview.is_empty():
        system_chrome.refresh(tasks,local_notices,device_state,preferences,Time.get_datetime_dict_from_system())
    var summary:=SystemChromeView.status_summary(device_state)
    var dp:=float(display_geometry.get("dp_scale",1.0))
    var compact:=session.viewport_size.x/dp<350.0 or home_editing or scene_owned
    var width:=device_indicators.sync(device_state,dp,compact)
    if not is_equal_approx(width,controls_button.custom_minimum_size.x): controls_button.custom_minimum_size.x=width
    controls_button.tooltip_text=summary.text if summary.available else "打开控制中心 · 设备服务未连接"
    controls_button.accessibility_name=Localization.text("打开控制中心")+(" · "+summary.text if summary.available else "")
    notification_mark.visible=not local_notices.is_empty()
    _update_home_timer()
    if session.mode==Model.HOME and not home_editing and chrome_panel.is_empty() and home_semantics.visible:_tile_programs()
    if not chrome_preview.is_empty(): system_chrome.present(chrome_preview,chrome_progress,false)
    else: system_chrome.present(chrome_panel)
func _open_system_chrome(which: String) -> void:
    if _locked() or _side_open():return
    if not which in ["notifications","controls"] or not _foreground_available() or quitting or not _window_ui_live() or not _node_live(system_chrome): return
    if not deployment.is_empty() or _has_visible_popup(get_tree().root): return
    # Keyboard dismissal resizes the application area synchronously. Establish
    # pane ownership before those callbacks so they cannot rebind the editor.
    chrome_panel=which;chrome_preview="";chrome_progress=1
    if overview.visible:overview.dismiss_menu()
    _cancel_input("system_chrome_open")
    if keyboard_controller.has_composition(): keyboard_controller.cancel_composition()
    _hide_linux_banner()
    _dismiss_touch_keyboard();_release_gui_editing();text_session.end("system_chrome")
    _sync_external_input_focus()
    _layout_hint()
    system_chrome.present(which);chrome_drag_rect=system_chrome.drag_rect();chrome_protected_rects=system_chrome.protected_rects().duplicate()
    _queue_system_chrome_refresh();_configure_router()
func _close_system_chrome() -> void:
    if chrome_panel.is_empty() and chrome_preview.is_empty(): return
    _cancel_input("system_chrome_close")
    chrome_panel="";chrome_preview="";chrome_drag_rect=Rect2();chrome_protected_rects.clear();chrome_progress=1
    _sync_external_input_focus()
    if _node_live(system_chrome): system_chrome.present("")
    _layout_hint()
    _configure_router()
func _show_chrome_progress(action: Dictionary) -> void:
    if not _foreground_available() or not _node_live(system_chrome): return
    var which:=str(action.get("panel",""))
    if not which in ["notifications","controls"]: return
    var amount:=clampf(float(action.get("progress",0.0)),0,1)
    if handheld_ui and action.has("distance_px") and not preferences.reduce_motion:
        amount=PhoneMotion.shade_pull(action.distance_px,session.viewport_size.y)
    var entering:=chrome_preview!=which
    chrome_preview=which;chrome_progress=1-amount if action.get("direction","")=="close" else amount
    system_chrome.present(which,chrome_progress,false)
    # One preview per contact sample. Device and task changes invalidate
    # independently, never rebuild the status projection for every pixel.
    if entering or not handheld_ui:_queue_system_chrome_refresh()
func _hide_chrome_preview() -> void:
    chrome_preview="";chrome_progress=1
    if _node_live(system_chrome): system_chrome.present(chrome_panel)
func _chrome_task(id: int) -> void:
    if not _foreground_available() or chrome_panel.is_empty() or not session.windows.has(id) or not _view_live(id): return
    _close_system_chrome();_fullscreen(id)
func _chrome_live(section:String) -> bool:
    if not _foreground_available() or quitting or not chrome_preview.is_empty():return false
    if handheld_ui and system_chrome._editor.visible:return false
    # Both status buttons project the same phone sheet. Desktop tabs retain
    # their old, mutually exclusive command ownership.
    return chrome_panel==section or (handheld_ui and chrome_panel in ["controls","notifications"])

func _chrome_preference(key: String,value: Variant) -> void:
    if not _chrome_live("controls"): return
    if key=="screen_idle_seconds":
        if not handheld_ui or system_chrome.devices.current!="power" or not system_chrome.devices.visible:return
        if not screen_power.snapshot().get("available",false) or not PreferencesCodec._known(key,value):return
    elif not key in ["dark","reduce_motion","reduce_transparency","wallpaper"] and not (handheld_ui and key in ["glass_transparency","glass_blur","quick_panel","quality"]):return
    _preference_changed(key,value)
    _queue_system_chrome_refresh()

func _chrome_close_task(id: int) -> void:
    if not _foreground_available() or chrome_panel!="notifications" or not chrome_preview.is_empty(): return
    if not session.windows.has(id) or not _view_live(id): return
    _close_window(id)

func _chrome_workspace() -> void:
    if not _chrome_live("notifications") or (session.windows.is_empty() and not handheld_ui): return
    _close_system_chrome()
    _show_running_windows()

func _leave_home_navigation() -> void:
    if folder_sheet.visible:folder_sheet.dismiss()
    if home_editing:_set_home_editing(false)
    if library_open or library_lift>=0 or not page_motion.is_empty():
        _show_library(false,false,0.0,true)

func _phone_navigation_live() -> bool:
    return handheld_ui and _window_ui_live() and _foreground_available() and not quitting and deployment.is_empty() and chrome_panel.is_empty() and chrome_preview.is_empty() and not _has_visible_popup(get_tree().root)

func _retire_frontend() -> void:
    _cancel_input("phone_navigation")
    _cancel_expansion()
    _leave_home_navigation()
    _hide_linux_banner()
    if keyboard_controller.has_composition():keyboard_controller.cancel_composition()
    _dismiss_touch_keyboard()
    _release_gui_editing()
    text_session.end("phone_navigation")

func _phone_home() -> void:
    if not _phone_navigation_live():return
    _retire_frontend()
    if session.mode!=Model.HOME:_return_to_start()
    else:_present_navigation()

func _open_overview(from:Rect2=Rect2()) -> void:
    if not _phone_navigation_live() or session.mode==Model.OVERVIEW or session.launch_pending>=0:return
    var lifted:=overview.pull_amount
    _retire_frontend()
    if not from.has_area() and _view_live(session.focused) and views[session.focused].visible:
        from=views[session.focused].get_global_rect()
    overview.prepare(session.focused,session.mode,from,lifted)
    session.show_overview()

func _layout_overview() -> void:
    if session.mode!=Model.OVERVIEW or not _window_ui_live() or not overview.visible:return
    var front:int=overview.front_id
    if _view_live(front) and not overview.cards[front].masked and not window_restack_queued and window_retirement_depth==0:
        var target:Control=views[front]
        if target.get_index()!=windows_layer.get_child_count()-1:windows_layer.move_child(target,-1)
    for id in views:
        if not _view_live(id):continue
        var view:Control=views[id]
        var card:Dictionary=overview.cards.get(id,{})
        if card.is_empty() or card.masked:
            if view.visible:view.hide()
            continue
        if not view.visible:
            view.set_compact_editing(false)
            view.set_short_reading(false)
            view.set_tiling(false)
            var material_layer:=view.get_node_or_null("UIAcrylicSurface")
            if material_layer!=null:material_layer.visible=false
            view.show()
            view.queue_redraw()
        var extent:=session.display_area().size
        if view.size!=extent:view.size=extent
        var rect:Rect2=card.rect
        # Preview an entire page without changing its internal layout. The
        # root intercepts taps, so a card cannot edit a field or start a PTY.
        var ratio:=minf(rect.size.x/view.size.x,rect.size.y/view.size.y)
        view.scale=Vector2.ONE*ratio
        view.position=rect.get_center()-view.size*ratio*.5

func _overview_open(id:int,floating:bool) -> void:
    if not _phone_navigation_live() or session.mode!=Model.OVERVIEW or not _view_live(id) or not session.windows.has(id):return
    var from:Rect2=overview.cards.get(id,{}).get("rect",Rect2())
    if from.has_area():from.position+=overview.position
    _retire_frontend()
    if not (session.show_workspace(id) if floating else session.fullscreen(id)):return
    if _parked_window(id):_resume_parked(id)
    _animate_expand(id,from,session.mode)

func _overview_close(id:int) -> void:
    if not _phone_navigation_live() or session.mode!=Model.OVERVIEW or id!=overview.selected or not session.windows.has(id):return
    _close_window(id)

func _overview_close_all(ids:Array) -> void:
    if not _phone_navigation_live() or session.mode!=Model.OVERVIEW or ids!=overview.tasks:return
    # Every task keeps its own save guard. External owners can refuse or
    # acknowledge asynchronously. No system-wide process termination.
    for id in ids:
        if not _phone_navigation_live() or session.mode!=Model.OVERVIEW:break
        if session.windows.has(id) and _view_live(id):_close_window(id)
    if session.windows.is_empty() and session.mode==Model.OVERVIEW:_phone_home()

func _show_running_windows() -> void:
    if handheld_ui:
        _open_overview()
        return
    if session.windows.is_empty():return
    var id:=session.focused if session.windows.has(session.focused) else int(session.windows.keys().back())
    if session.mode==Model.FULLSCREEN:
        _enter_tiling()
        return
    if session.mode==Model.TILING:return
    _leave_home_navigation()
    _cancel_expansion()
    session.show_workspace(id)

func _chrome_settings() -> void:
    _chrome_launch("builtin:settings")

func _chrome_search() -> void:
    if not handheld_ui or not _chrome_live("controls") or scene_owned or computer_scene.role=="client":return
    _close_system_chrome()
    _retire_frontend()
    session.return_home()
    _show_library(true,true)

func _chrome_page(key:String) -> void:
    if not _chrome_live("controls"):return
    if key not in ["appearance","sound","input","wallpaper","apps","power","tiles","storage","network","bluetooth"]:return
    _chrome_settings()
    if session.mode!=Model.FULLSCREEN or not _view_live(session.focused):return
    var view:Control=views[session.focused]
    if view.app_id=="settings" and _node_live(view.settings_nav):view.settings_nav.navigate(key)

func _chrome_launch(key: String) -> void:
    if not _foreground_available() or chrome_panel.is_empty() or not chrome_preview.is_empty(): return
    if handheld_ui and not _chrome_live("controls"):return
    if key not in ["builtin:notes","builtin:photos","builtin:clock","builtin:calculator","builtin:settings"] and not (handheld_ui and key in ["builtin:files","builtin:chat","builtin:terminal","builtin:performance"]): return
    _close_system_chrome()
    for record in session.windows.values():
        if record.application_key==key: _fullscreen(int(record.id));return
    _leave_home_navigation()
    _launch(-1,false,key,controls_button.get_global_rect())
func _chrome_dismiss_notice(id: int) -> void:
    if not _chrome_live("notifications"): return
    notifications.dismiss(id)
func _chrome_clear_notices() -> void:
    if _chrome_live("notifications"): notifications.dismiss_all()
func _chrome_notice_action(id: int,revision: int,action_id: String,epoch: String) -> void:
    if _chrome_live("notifications"): notifications.activate(id,revision,action_id,epoch)
func _notification_cache_changed() -> void:
    local_notices.clear()
    var present:=false
    for item in notifications.snapshot().items:
        local_notices.append(item)
        if item.id==banner_id and not item.redacted:
            present=true
            if _node_live(notice_banner):notice_banner.bind(item)
    if banner_id>0 and (not present or not _foreground_available()):_hide_linux_banner()
    _queue_system_chrome_refresh()
func install_notification_handler(source_id: String,handler: Callable) -> bool:
    if source_id==linux_notices.SOURCE or not ApplicationHost.Contract.token(source_id,64) or not handler.is_valid() or notification_handlers.size()>=16 or quitting: return false
    notification_handlers[source_id]=handler;return true
func publish_notification(packet: Dictionary) -> Dictionary:
    var source: Variant=packet.get("source")
    if quitting or not _ui_live() or not source is Dictionary or not notification_handlers.has(source.get("id","")): return {"accepted":false,"reason":"unknown_source"}
    return notifications.publish(packet)
func _notification_action(event: Dictionary) -> void:
    if not _foreground_available() or quitting or not notification_handlers.has(event.source_id): return
    var handler: Callable=notification_handlers[event.source_id]
    if handler.is_valid(): handler.call(event.duplicate(true))
func _chrome_control(capability: String,value: Variant,epoch: String,sequence: int) -> void:
    if not _chrome_live("controls"): return
    _request_device_control(capability,value,epoch,sequence)

func _view_edit_panel(id:int,owner:WeakRef) -> void:
    if not _phone_navigation_live() or not _view_command_live(id,owner) or session.focused!=id:return
    if views[id].app_id!="settings" or not views[id].settings_nav.current.is_empty():return
    _open_system_chrome("controls")
    if chrome_panel=="controls":system_chrome._begin_edit()

func _view_system_control(capability:String,value:Variant,epoch:String,sequence:int,id:int,owner:WeakRef) -> void:
    if not _view_command_live(id,owner) or session.focused!=id or expanding_id>=0 or _locked():return
    if not chrome_panel.is_empty() or not chrome_preview.is_empty() or not deployment.is_empty():return
    var view:Control=views[id]
    if view.app_id!="settings" or not _node_live(view.settings_nav) or not view.settings_nav.permits(capability):return
    _request_device_control(capability,value,epoch,sequence)

func _device_state() -> Dictionary:
    var state:=system_status.snapshot()
    if interface_audio.active and state.status=="ready" and not state.values.has("volume"):
        state.interface_audio=true
        state.values.volume=interface_audio.state()
        state.capabilities.volume={"read":true,"write":true,"write_mute":true}
    return state

func _request_device_control(capability:String,value:Variant,epoch:String,sequence:int) -> void:
    if _locked() or screen_power.is_screen_off() or not _foreground_available() or quitting:return
    var state:=_device_state()
    if state.owner_epoch!=epoch or state.sequence!=sequence or state.status!="ready": return
    if capability=="volume" and state.get("interface_audio",false):
        if interface_audio.set_level(value):_queue_system_chrome_refresh()
        return
    system_status.request(capability,value);chrome_poll_due=0;_queue_system_chrome_refresh()
func attach_system_status_provider(provider: RefCounted) -> bool:
    # Trusted local platform adapter only; no config, chat or JSON can supply code.
    if not _platform_session_available() or quitting or not _ui_live(): return false
    return system_status.attach(provider)
func install_system_status_factory(factory: Callable) -> bool:
    if not factory.is_valid() or quitting or not _ui_live() or system_factory_calling: return false
    system_factory_calling=true
    var previous_revision: int=system_factory_revision
    var retired: bool=system_status.detach("provider_replaced")
    if not retired or previous_revision!=system_factory_revision or quitting or not _ui_live():
        system_factory_calling=false;return false
    system_provider_factory=factory;system_factory_revision+=1;system_reconnect_due=0;system_reconnect_attempt=0
    var installed_revision: int=system_factory_revision
    system_factory_calling=false
    _poll_system_provider(0.0)
    return installed_revision==system_factory_revision and not quitting and _ui_live()
func _poll_system_provider(delta: float) -> void:
    if not system_provider_factory.is_valid() or system_factory_calling or backgrounded or not _platform_session_available() or quitting or not _ui_live(): return
    if system_status.snapshot().status=="ready": system_reconnect_attempt=0;return
    system_reconnect_due-=delta
    if system_reconnect_due>0: return
    system_factory_calling=true
    var revision: int=system_factory_revision
    var candidate: Variant=system_provider_factory.call()
    var accepted:=false
    if revision==system_factory_revision and not backgrounded and _platform_session_available() and not quitting and _ui_live():
        accepted=candidate is RefCounted and system_status.attach(candidate)
    if revision!=system_factory_revision or backgrounded or not _platform_session_available() or quitting or not _ui_live():
        system_status.detach("canceled")
        system_factory_calling=false;return
    if accepted: system_reconnect_due=5.0
    else:
        system_reconnect_attempt=mini(system_reconnect_attempt+1,5)
        system_reconnect_due=minf(30.0,pow(2.0,system_reconnect_attempt))
    system_factory_calling=false
func install_geometry_provider(provider: Callable) -> bool:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return false
    if not provider.is_valid() or quitting or not _ui_live() or geometry_polling: return false
    geometry_activity_revision+=1
    geometry_provider=provider;platform_poll_due=0;return true
func _poll_geometry_provider() -> void:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return
    if geometry_polling or not geometry_provider.is_valid() or quitting or not _ui_live() or not _foreground_available(): return
    var source: Callable=geometry_provider
    var revision: int=geometry_activity_revision
    var display_epoch: int=int(platform_display_geometry.get("epoch",-1))
    geometry_polling=true
    var observed: Variant=source.call()
    geometry_polling=false
    # A callback can retire and resume the same field/window, quit, queue this
    # Shell for deletion, or publish newer geometry. Final booleans alone do
    # not authorize its old return after those changes.
    if not _ui_live() or quitting or not _foreground_available() or not source.is_valid() or source!=geometry_provider or revision!=geometry_activity_revision or display_epoch!=int(platform_display_geometry.get("epoch",-1)): return
    if observed is Dictionary and observed!=platform_geometry_override: set_platform_geometry(observed)
func detach_system_status_provider() -> bool:
    system_provider_factory=Callable();system_factory_revision+=1
    return system_status.detach()
func refresh_linux_catalogue(path: String,expected_fingerprint: String) -> bool:
    if not _foreground_available() or quitting or not _ui_live() or not deployment.is_empty() or linux_catalogue.snapshot().fingerprint!=expected_fingerprint: return false
    var candidate:=LinuxCatalogue.new()
    if not candidate.load_path(path) or not registry.replace_offline_catalogue("linux-desktop",candidate.entries()): return false
    linux_catalogue=candidate;_queue_catalogue_refresh();return true
func post_local_notice(title: String,body: String) -> bool:
    if not _ui_live(): return false
    return notifications.post_local_notice(title,body)
func install_frame_budget_handler(owner_epoch: String,capabilities: Dictionary,handler: Callable) -> bool:
    if not handler.is_valid() or quitting or not _ui_live(): return false
    var previous:=frame_budget_handler;frame_budget_handler=handler
    var result:=frame_policy.attach_host(owner_epoch,capabilities)
    if not result.accepted: frame_budget_handler=previous;return false
    return true
func _frame_budget_requested(proposal: Dictionary) -> void:
    if not frame_budget_handler.is_valid() or quitting or not _ui_live(): return
    var reply: Variant=frame_budget_handler.call(proposal.duplicate(true))
    if reply is Dictionary: frame_policy.acknowledge(reply)
func _load_linux_catalogue_arguments() -> void:
    var supplied: Array[String]=[]
    var args:=OS.get_cmdline_user_args()
    for index in range(args.size()):
        if args[index]=="--linux-catalog": supplied.append(args[index+1] if index+1<args.size() else "")
    if supplied.is_empty(): return
    if supplied.size()!=1 or supplied[0].is_empty(): linux_catalogue.reject("invalid_arguments");return
    if linux_catalogue.load_path(supplied[0]) and not registry.import_offline_catalogue("linux-desktop",linux_catalogue.entries()): linux_catalogue.reject("registry_limit")
func _pin_keys() -> Array:
    var pins:Array=[]
    for tile in tiles:
        if _node_live(tile):pins.append(str(tile.get_meta("app")))
    for identity in live_folders.records:
        if not pins.has(identity):pins.append(identity)
    for identity in LiveFolders.preferred_apps(preferences):
        if not pins.has(identity):pins.append(identity)
    return pins

func _scan_pins() -> Array:
    # Include dormant folder members as reinstall preferences.
    return _pin_keys()

func _linux_scan_done(ok:bool) -> void:
    if not _ui_live() or quitting:return
    if _node_live(home_navigation):
        home_navigation.set_reload(true,false)
        if ok and linux_views.changed_desktop:
            if session.mode==Model.HOME and router!=null and router.active_count()>0 and not _keep_home_contact():_cancel_input("catalogue_changed")
            home_navigation.invalidate_artwork()
        if manual_rescan and _foreground_available() and _library_active():
            if ok:home_navigation.confirm_reload()
            else:_show_banner(Localization.text("刷新失败，已保留原列表"),0)
    manual_rescan=false
    if ok:_queue_catalogue_refresh()

func _library_select(key:String) -> bool:
    if application_host.backend!=linux_views or not key.begins_with(LinuxViews.Index.PREFIX):return true
    if linux_views.choose(key,_pin_keys()) and registry.resolve(key).get("launchable",false):return true
    _show_banner(Localization.text("请先取消固定一个应用，或关闭不用的窗口"),0)
    return false

func _linux_icon_ready(key:String,texture:Texture2D) -> void:
    if not _ui_live():return
    if _node_live(home_navigation):home_navigation.set_artwork(key,texture)
    for view in _live_views():
        if view.app_id=="settings":view.set_tile_icon(key,texture)
    if not session.windows.is_empty():_queue_system_chrome_refresh()
    for n in mini(tiles.size(),home_semantic_buttons.size()):
        var tile:Node3D=tiles[n]
        if tile.get_meta("app")==key and tile.app_id!="folder":
            var face:Control=home_semantic_buttons[n].get_node_or_null("Face")
            if _node_live(face):face.bind(tile.app_id,tile.title,key,texture)
            return

func _tile_choices() -> Array:
    # Use exactly the pinned projection. The host's active catalogue and the
    # searchable library can contain different subsets during a live rescan.
    var result:Array=[]
    for tile in tiles:
        var key:String=tile.get_meta("app")
        result.append({"key":key,"app_id":tile.app_id,"title":tile.title,"icon":linux_views.icons.get(key),"span":home_tile_spans.get(key,2)})
    return result

func _folder_items(anchor:String) -> Array:
    var result:Array=[]
    if not live_folders.visible.has(anchor):return result
    var active:Dictionary={}
    for item in session.windows.values():active[item.application_key]=true
    for key in live_folders.visible[anchor].members:
        var record:Dictionary=live_folders.records[key]
        var ext:bool=record.kind=="external"
        var icon:Texture2D=linux_views.icons.get(key) if ext else Icons.app(record.app_id,true)
        var title:String=record.title if ext else Localization.text(record.title)
        if icon==null:icon=Icons.symbol("workspace",64)
        result.append({"title":title,"key":key,"icon":icon,"external":ext,"live":active.has(key),
            "clock":key=="builtin:clock","calendar":key=="builtin:calendar"})
    return result

func _folder_label(anchor:String) -> String:
    var name_text:String=live_folders.visible[anchor].title
    if name_text in [live_folders.OTHER,live_folders.DEFAULT_NAME]:return Localization.text(name_text)
    return name_text

func _folder_at(point:Vector2) -> int:
    if not _live_tiles() or not home_display_rect.has_point(point):return -1
    for i in mini(tiles.size(),home_semantic_buttons.size()):
        if i==home_drag.index:continue
        var b:=home_semantic_buttons[i]
        if not b.visible:continue
        var rect:=b.get_global_rect()
        # A short drop or a drop on the rim still uses the original grid move.
        if rect.grow(-minf(rect.size.x,rect.size.y)*.18).has_point(point):return i
    return -1

func _folder_hover(index:int) -> void:
    if folder_target!=index:
        if folder_target>=0 and folder_target<home_semantic_buttons.size():
            var old:Control=home_semantic_buttons[folder_target].get_node("Face")
            old.folder_target=false
            old.queue_redraw()
        folder_target=index
        folder_since=Time.get_ticks_msec()
    if index<0 or index>=home_semantic_buttons.size() or Time.get_ticks_msec()-folder_since<FOLDER_WAIT:return
    var hover:Control=home_semantic_buttons[index].get_node("Face")
    if not hover.folder_target:
        hover.folder_target=true
        hover.queue_redraw()

func _try_folder_drop() -> bool:
    if folder_target<0 or folder_target>=tiles.size() or Time.get_ticks_msec()-folder_since<FOLDER_WAIT:
        _folder_hover(-1)
        return false
    var to:String=tiles[folder_target].get_meta("app")
    var next:=live_folders.join(home_drag.key,to)
    _cancel_home_drag()
    if next.is_empty():return true
    if _write_folders(next):
        _set_home_editing(false)
        _present_folder(to)
    return true

func _write_folders(config:Dictionary) -> bool:
    if config.is_empty() or not _foreground_available() or pref_restore_failed or quitting or _locked():return false
    # PreferencesCodec validates all members and preserves unrelated fields.
    # Nothing becomes visible before the same CAS as drag/resize succeeds.
    var encoded:=PreferencesCodec.update_known(preference_document,{"home_folders":config})
    if not encoded.ok:
        _message("未能保存文件夹，已保留原布局。")
        return false
    var result:=_store_preferences(encoded.text)
    pref_save_error=result.error
    if result.error!=OK:
        _message("未能保存文件夹，已保留原布局。")
        return false
    pref_dirty=false
    pref_fingerprint=result.fingerprint
    preference_document=encoded.document
    preferences.merge(encoded.preferences,true)
    _build_home_tiles(_pinned_entries())
    _apply_preferences()
    _repack_home(session.display_area())
    _layout_home_edit_chrome()
    _configure_router()
    for view in _live_views():
        if view.app_id=="settings":view.sync_settings(preferences)
    return true

func _folder_origin(anchor:String) -> Rect2:
    for tile in tiles:
        if tile.get_meta("app")==anchor:return _tile_hit_rect(tile)
    return Rect2()

func _present_folder(anchor:String,selected:="") -> void:
    if not live_folders.visible.has(anchor) or session.mode!=Model.HOME or not _foreground_available() or home_editing or library_open or _locked():return
    var origin:=_folder_origin(anchor)
    if not origin.has_area():
        for i in tiles.size():
            if tiles[i].get_meta("app")==anchor:
                home_offset=_reveal_offset(i)
                _position_tiles()
                origin=_folder_origin(anchor)
                break
    if not origin.has_area():return
    _cancel_home_motion("folder_open")
    _clear_home_press()
    folder_sheet.present(anchor,_folder_label(anchor),_folder_items(anchor),origin,session.display_area(),
        float(display_geometry.get("dp_scale",1.0)),preferences,selected)

func _folder_dismissed() -> void:
    if not _window_ui_live():return
    _sync_text_input()
    _configure_router()

func _edit_folder(operation:String,value:String) -> void:
    if not folder_sheet.visible or not _foreground_available() or session.mode!=Model.HOME or _locked():return
    var anchor:=folder_sheet.anchor
    if not live_folders.visible.has(anchor):return
    var old:Array=live_folders.visible[anchor].members
    var next:=live_folders.change(anchor,operation,value)
    if not _write_folders(next):return
    for candidate in live_folders.visible:
        if not old.has(candidate):continue
        var focus:=value if operation in ["earlier","later"] else ""
        _present_folder(candidate,focus)
        return
    folder_sheet.dismiss(false)

func _open_folder_member(key:String,origin:Rect2) -> void:
    if not folder_sheet.visible or not _foreground_available() or session.mode!=Model.HOME or _locked():return
    var group:Dictionary=live_folders.visible.get(folder_sheet.anchor,{})
    if not group.get("members",[]).has(key) or not _library_select(key):return
    folder_sheet.dismiss(false)
    _launch(-1,false,key,origin)

func _home_app_limit() -> int:
    return HomeTileDefaults.INITIAL_DESKTOP_APPS

func _home_rows(_usable:Rect2,_dp:float,preferred:int) -> int:
    return preferred

func _pinned_entries() -> Array:
    var entries:=registry.entries()
    var live:bool=application_host.backend==linux_views
    if live and linux_views.index.complete:
        entries=entries.filter(func(entry):return entry.backend_id!=linux_views.BACKEND)
    var listing:=entries.duplicate()
    if live and linux_views.index.complete:listing.append_array(linux_views.index.library())
    var hidden:=HomeTileDefaults.hidden(listing,preferences,_home_app_limit())
    if _node_live(home_navigation):
        home_navigation.set_reload(live,live and linux_views.scanning())
        home_navigation.set_entries(listing,hidden)
        for app in linux_views.icons:home_navigation.set_artwork(app,linux_views.icons[app])
    if live and linux_views.index.complete:
        for item in listing:
            if item.kind=="external" and item.backend_id==linux_views.BACKEND and not hidden.has(item.key):
                var entry:=registry.resolve(item.key)
                if not entry.is_empty():entries.append(entry)
    var pinned:=entries.filter(func(entry): return not hidden.has(entry.key))
    return live_folders.project(pinned,preferences,linux_views.icons,linux_views.artwork_complete,live and desktop_tiles)

func _layout_home_navigation() -> void:
    if not _node_live(home_navigation) or display_geometry.is_empty(): return
    var bounds: Rect2=display_geometry.get("available_rect",session.display_area()) if _library_active() else session.display_area()
    var safe: Rect2=display_geometry.get("system_safe_rect",Rect2(Vector2.ZERO,session.viewport_size))
    home_navigation.size=session.viewport_size
    home_navigation.configure(bounds,safe,float(display_geometry.get("dp_scale",1)),preferences)
    _present_navigation()

func _home_end() -> float:
    return home_grid.max_offset(home_world_width)

func _library_width() -> float:
    return maxf(.01,camera.size*session.viewport_size.x/maxf(1,session.viewport_size.y)) if is_instance_valid(camera) else 1.0

func _library_active() -> bool:
    return library_open and session.mode==Model.HOME and _node_live(home_navigation) and home_navigation.visible and not home_editing and deployment.is_empty() and computer_scene.role!="client"

func _present_navigation() -> void:
    if not _node_live(home_navigation): return
    home_navigation.visible=session.mode==Model.HOME and not scene_owned and computer_scene.role!="client" and deployment.is_empty()
    if not home_navigation.visible: return
    var progress:=clampf((home_offset-_home_end())/_library_width(),0,1) if not home_editing else 0.0
    if library_lift>=0:
        progress=library_lift
        _fade_start(1.0-progress)
        library_dimmed=true
    elif library_dimmed:
        library_dimmed=false
        _fade_start(1.0)
    home_navigation.present(progress,home_editing,home_selection,library_open and page_motion.is_empty(),library_lift>=0)

func _search_covering_home() -> bool:
    return library_lift>=0 and (library_open or not page_motion.is_empty())

func _search_gesture(action:Dictionary,ticket:Dictionary) -> void:
    if home_manipulation.snapshot().ticket!=ticket or _search_covering_home():return
    _clear_home_press(ticket)
    var distance:=float(action.get("distance",0.0))
    var safe:Rect2=display_geometry.get("system_safe_rect",session.display_area())
    var height:=maxf(1.0,safe.end.y-session.display_area().position.y)
    library_lift=0.0 if preferences.reduce_motion else clampf(distance/height,0.0,1.0)
    if action.kind=="home_search_pull":
        _present_navigation()
        return
    var opened:=bool(action.get("open",false))
    _show_library(opened,opened)

func _settle_search(open:bool,instant:bool) -> void:
    home_velocity=0.0
    var target:=1.0 if open else 0.0
    library_lift=maxf(library_lift,0.0)
    if not open and library_return_offset>=0:
        home_offset=clampf(library_return_offset,0,_home_end())
        library_return_offset=-1.0
    if instant or preferences.reduce_motion or is_equal_approx(target,library_lift):
        library_lift=1.0 if open else -1.0
        _finish_page()
        return
    # Plyra tuning. Use the workspace's short ease-out time and elapsed
    # wall time instead of stepping a fixed number of frames.
    page_motion={"start":Time.get_ticks_msec(),"from":library_lift,"to":target,"vertical":true}
    _present_navigation()


func _finish_page() -> void:
    page_motion.clear()
    home_velocity=0.0
    if session.mode!=Model.HOME:
        # _session_changed owns routing and input. Reproject when Home returns.
        home_motion_render_dirty=true
        return
    _position_tiles()
    _refresh_status_title()
    _layout_home_navigation()
    # Check for installs when the library is visited, not on a background timer.
    if _library_active() and _foreground_available() and application_host.backend==linux_views and Time.get_ticks_msec()-linux_views.last_scan_ms>45000:
        if linux_views.scan(_scan_pins()):home_navigation.set_reload(true,true)
    if library_open and library_focus_due and _library_active() and _foreground_available() and chrome_panel.is_empty():
        library_focus_due=false
        home_navigation.search.grab_focus()
        home_navigation.search.edit()
    _configure_router()

func _show_library(open: bool,focus: bool=false,velocity: float=0.0,instant: bool=false) -> void:
    if not _node_live(home_navigation):return
    if session.mode!=Model.HOME and (open or not instant):return
    if home_editing: _set_home_editing(false)
    home_manipulation.cancel("app_library")
    page_motion.clear()
    var vertical:=library_lift>=0 or (open and focus and not library_open)
    if open and not library_open:
        library_return_offset=minf(home_offset,_home_end()) if focus else _home_end()
    library_open=open;library_focus_due=open and focus
    if not open:
        if home_navigation.search.has_focus(): home_navigation.search.release_focus()
        home_navigation.search.clear()
        home_navigation._filter("")
        if session.mode==Model.HOME:_sync_text_input()
    if vertical:
        _settle_search(open,instant)
        return
    var target:=_home_end()+(_library_width() if open else 0.0)
    if not open and library_return_offset>=0.0:
        target=clampf(library_return_offset,0,_home_end())
        library_return_offset=-1.0
    if instant or preferences.reduce_motion or is_equal_approx(target,home_offset):
        home_offset=target;_finish_page();return
    # Critically damped response uses one wall clock. Interrupted motion
    # restarts at the actual displayed offset, including on a 120 Hz output.
    var travel:=target-home_offset
    var normalized:=clampf(velocity/travel,0.0,18.0)
    page_motion={"start":Time.get_ticks_msec(),"from":home_offset,"to":target,"slope":normalized}
    _present_navigation()

func _advance_page(now: int) -> void:
    var seconds:=maxf(0,float(now-int(page_motion.start))*.001)
    if page_motion.get("vertical",false):
        # Only the settle after release, never the interactive lift.
        if handheld_ui:seconds*=PhoneMotion.speed(preferences)
        var t:=minf(1.0,seconds/.24)
        library_lift=lerpf(page_motion.from,page_motion.to,1.0-pow(1.0-t,3))
        if t>=1.0 or preferences.reduce_motion:
            library_lift=1.0 if library_open else -1.0
            _finish_page()
        else:_present_navigation()
        return
    var travel: float=page_motion.to-page_motion.from
    var frequency:=22.0
    var slope: float=frequency-page_motion.slope
    var envelope:=exp(-frequency*seconds)
    var remaining:=(1.0+slope*seconds)*envelope
    home_offset=page_motion.to-travel*remaining
    home_velocity=travel*(frequency*(1.0+slope*seconds)-slope)*envelope
    if remaining*absf(travel)<home_motion_world_per_dp*.15 or seconds>=.45 or preferences.reduce_motion:
        home_offset=page_motion.to;_finish_page()
    else: _position_tiles()

func _home_command(action: String) -> void:
    if not _foreground_available() or session.mode!=Model.HOME or not deployment.is_empty() or scene_owned or not chrome_panel.is_empty() or not home_drag.is_empty(): return
    match action:
        "back": _show_library(false)
        "search": _show_library(true,true)
        "refresh":
            if not _library_active() or application_host.backend!=linux_views or linux_views.scanning():return
            manual_rescan=linux_views.scan(_scan_pins())
            if manual_rescan:home_navigation.set_reload(true,true)
            else:_show_banner(Localization.text("刷新失败，已保留原列表"),0)
        "edit":
            if tiles.is_empty(): _show_library(true);return
            _set_home_editing(true)
        "finish": _set_home_editing(false)
        "size": _change_home_item(home_selection,true)
        "unpin": _change_home_item(home_selection,false)
        "workspace":
            if session.windows.is_empty(): _open_system_chrome("notifications");return
            _show_running_windows()

func _library_launch(key: String,origin: Rect2) -> void:
    if not _library_active() or not _foreground_available() or not chrome_panel.is_empty(): return
    if not _library_select(key):return
    var entry:=registry.resolve(key)
    if not entry.get("launchable",false): return
    _launch(-1,false,key,origin)

func _change_home_item(identity: String,resize: bool=false) -> void:
    if identity.is_empty() or not _foreground_available() or session.mode!=Model.HOME or not deployment.is_empty() or not chrome_panel.is_empty() or not home_drag.is_empty(): return
    if not home_editing and not _library_active(): return
    if resize and not home_editing: return
    if home_editing and not resize and live_folders.visible.has(identity):
        _write_folders(live_folders.change(identity,"dissolve"))
        return
    if _library_active() and not _library_select(identity):return
    var proposed: int={1:2,2:4,4:1}.get(int(home_tile_spans.get(identity,2)),2) if resize else 0
    _apply_home_change(identity,proposed)

func _apply_home_change(identity: String,proposed: int) -> void:
    # Both the Settings picker and the Start edit strip commit exactly one
    # repack, including changed positions. A failed CAS leaves both views intact.
    if not proposed in [0,1,2,4] or not home_drag.is_empty(): return
    if registry.resolve(identity).is_empty() or pref_restore_failed:
        _message("当前布局无法写入，原记录已保留。");return
    var catalog:=registry.entries()
    if application_host.backend==linux_views and linux_views.index.complete:
        catalog=catalog.filter(func(entry):return entry.backend_id!=linux_views.BACKEND or linux_views.index.hashes.has(entry.app_ref))
    var hidden:=HomeTileDefaults.hidden(catalog,preferences,_home_app_limit())
    var explicitly_hidden: Array=preferences.get("home_unpinned",[]).duplicate()
    var anchors: Dictionary=preferences.get("home_tile_positions",{}).duplicate(true)
    var sizes:=HomeTileDefaults.sizes_for_layout_save(preferences,home_tile_spans)
    for item in home_grid.slots: anchors[item.key]={"column":item.column,"row":item.row}
    var resize:=proposed!=0
    if resize:
        if hidden.has(identity) or not anchors.has(identity): return
        var new_width:=proposed
        sizes[identity]=new_width
        var pivot: Dictionary=anchors[identity]
        var col:=int(pivot.column)
        var row:=mini(int(pivot.row),home_grid.rows-mini(new_width,2))
        if new_width>int(home_tile_spans.get(identity,2)):
            col=mini(col,maxi(0,home_grid.columns-new_width))
        var target:=Rect2i(col,row,new_width,mini(new_width,2))
        for item in home_grid.slots:
            if target.intersects(Rect2i(item.column,item.row,item.span,item.height)): anchors.erase(item.key)
        anchors[identity]={"column":col,"row":row}
    elif hidden.has(identity):
        hidden.erase(identity);explicitly_hidden.erase(identity);anchors.erase(identity)
    else:
        hidden.append(identity);explicitly_hidden.append(identity);anchors.erase(identity)
    # Compute reflow before writing. The previous stored layout remains intact
    # on conflict, failure or an invalid placement, including unknown identities.
    var change:=live_folders.include_in_layout({"home_unpinned":explicitly_hidden,"home_tile_sizes":sizes,"home_tile_positions":anchors})
    var pending:=preferences.duplicate()
    pending.merge(change,true)
    var entries: Array=[]
    var next_entries:=catalog.filter(func(entry):return not hidden.has(entry.key))
    for entry in LiveFolders.new().project(next_entries,pending,{},false,false):
        entries.append({"key":entry.key,"span":sizes.get(entry.key,2)})
    var check:=HomeGrid.new()
    var scale_dp:=float(display_geometry.get("dp_scale",1.0))
    if not check.configure(entries,session.display_area(),scale_dp,anchors,false,home_grid.rows):
        _message("这里没有足够的格子。");return
    for item in check.slots: anchors[item.key]={"column":item.column,"row":item.row}
    var encoded:=PreferencesCodec.update_known(preference_document,change)
    if not encoded.ok: _message("布局资料超出限制。");return
    var result:=_store_preferences(encoded.text)
    pref_save_error=result.error
    if result.error!=OK: _message("布局写入失败，原记录已保留。");return
    pref_dirty=false;pref_fingerprint=result.fingerprint
    preference_document=encoded.document;preferences.merge(encoded.preferences,true)
    home_tile_spans=HomeTileDefaults.spans(preferences)
    if hidden.has(identity): home_selection=""
    if not resize: _build_home_tiles(_pinned_entries());_apply_preferences()
    _repack_home(session.display_area());_layout_home_edit_chrome();_configure_router()
    if library_open and not resize and not hidden.has(identity):
        var left:=float(anchors[identity].column)*HomeGrid.PITCH
        var right:=left+float(sizes.get(identity,2))*HomeGrid.PITCH
        library_return_offset=clampf(library_return_offset,maxf(0,right-home_world_width),minf(left,_home_end()))
    for view in _live_views():
        if view.app_id=="settings": view.sync_settings(preferences)
    if tiles.is_empty() and home_editing: _set_home_editing(false);_show_library(true)

func _configure_home_grid(entries:Array, usable:Rect2, dp:float, anchors:Dictionary, preferred:int) -> bool:
    return home_grid.configure(entries,usable,dp,anchors,true,preferred)

func _repack_home(area: Rect2) -> void:
    _cancel_home_motion("home_repack")
    var dp:=float(display_geometry.get("dp_scale",1.0))
    var pad:=Vector2(minf(10*dp,area.size.x*.035),minf(8*dp,area.size.y*.025))
    var usable:=Rect2(area.position+pad,(area.size-pad*2).max(Vector2.ONE))
    var entries: Array=[]
    for tile in tiles: entries.append({"key":str(tile.get_meta("app")),"span":home_tile_spans.get(str(tile.get_meta("app")),2)})
    var folded:=usable.size.x>=usable.size.y*2.1 and usable.size.y<340*dp
    # A short landscape screen gets a single full-height row of large
    # tiles. A horizontal drag then continues into additional columns.
    # Allocate whole pairs of rows first. A tall, four-column phone can
    # accommodate two more medium tiles before a new horizontal strip.
    # Allow only the existing side padding as tolerance for a near fit.
    var pitch_for_rows:=maxf(HomeGrid.MIN_CELL_DP*dp,(usable.size.x-2*pad.x)*.25)
    var fit:=2*floori(usable.size.y/(2*pitch_for_rows))
    var preferred:=_home_rows(usable,dp,2 if folded else clampi(fit,6,HomeGrid.MAX_ROWS))
    var anchors:=HomeTileDefaults.positions(preferences,folded,preferred)
    for entry in entries:
        if anchors.has(entry.key): preferred=maxi(preferred,int(anchors[entry.key].row)+mini(entry.span,2))
    if not _configure_home_grid(entries,usable,dp,anchors,preferred): return
    # Square pitch is bounded by both axes. Wide tiles share two rows and the
    # same elevation, so a 4×2 lens never stretches a square's lettering.
    var landscape:=usable.size.x>usable.size.y
    var pitch:=minf(usable.size.y/home_grid.rows,usable.size.x/4.0)
    if landscape:pitch=minf(usable.size.y/home_grid.rows,118*dp)
    var drawn_height:=home_grid.rows*pitch
    var inset:=maxf(0.0,usable.size.y-drawn_height)
    # Share small pitch remainders equally between the margins. A few
    # leftover pixels must not count as a fifth editable column.
    var size_x:=4.0*pitch if not landscape and usable.size.x-4.0*pitch<=2.0*pad.x else usable.size.x
    var origin:=Vector2(area.get_center().x-size_x*.5,usable.position.y+(inset*.5 if landscape else minf(inset*.5,12*dp)))
    home_display_rect=Rect2(origin,Vector2(size_x,drawn_height))
    area=home_display_rect
    var tilt:=0.012
    var pixels_per_unit:=pitch/HomeGrid.PITCH
    camera.size=session.viewport_size.y/pixels_per_unit
    camera.near=home_camera_near;camera.far=home_camera_far
    home_world_width=area.size.x/pixels_per_unit
    home_origin=-home_world_width*.5+HomeGrid.WORLD_MARGIN
    var target_y:=home_grid.world_height*.5+(area.get_center().y-session.viewport_size.y*.5)/pixels_per_unit/cos(tilt)
    var target_x:=(session.viewport_size.x*.5-area.get_center().x)/pixels_per_unit
    camera.position=Vector3(target_x,target_y+sin(tilt)*10,cos(tilt)*10)
    camera.look_at(Vector3(target_x,target_y,0))
    home_offset=_home_end()+_library_width() if library_open and library_lift<0 else clampf(home_offset,0,_home_end())
    for index in range(tiles.size()):
        var slot: Dictionary=home_grid.slots[index]
        var tile: Node3D=tiles[index]
        tile.set_meta("home_center",slot.center);tile.set_meta("home_scale",slot.scale);tile.set_meta("home_row",slot.row);tile.set_meta("home_column",slot.column)
        tile.set_meta("home_span",slot.span)
        tile.scale=Vector3(float(slot.span)*.5,slot.scale,slot.scale)
        tile.set_lens(Vector2(slot.span,slot.height)*pitch/dp,dp,preferences.reduce_motion)
        tile.set_stack_contact(int(slot.contact_mask))
        home_hit_resolver.prepare_contact(tile.body.mesh)
    _position_tiles()
    _update_home_edit_overlay()

func _pan_home(delta: Vector2) -> void:
    # Discrete wheel/legacy/programmatic displacement is not a finger sample.
    # It deliberately makes one bounded, non-inertial jump.
    if computer_scene.role=="client" or not delta.is_finite() or not _prepare_home_motion(): return
    var dp:=float(display_geometry.get("dp_scale",1.0))
    var offset: float=home_manipulation.snapshot().offset_dp-delta.x/dp
    if not home_editing and ((library_open and delta.x>0) or (not library_open and delta.x<0 and home_offset>=_home_end()-.0001)):
        _show_library(not library_open)
        return
    if not page_motion.is_empty() or library_open: return
    _apply_home_motion(home_manipulation.jump_to(minf(offset,_home_end()/home_motion_world_per_dp)))
func _prepare_home_motion() -> bool:
    if not is_instance_valid(camera): return false
    var dp:=float(display_geometry.get("dp_scale",1.0))
    var unit:=camera.size/maxf(1,session.viewport_size.y)*dp
    if not is_finite(dp) or dp<=0 or not is_finite(unit) or unit<=0: return false
    # Do not skip unseen tiles on a fling. The last strip owns the first
    # gesture; All Apps becomes available from a contact at its trailing end.
    var extend:=not home_editing and (allow_library_pull or library_open)
    var limit:=(_home_end()+(_library_width() if extend else 0.0))/unit
    if not is_finite(limit): return false
    var configured: Dictionary=home_manipulation.configure(Vector2(0,limit),home_offset/unit,{"inertia_enabled":not preferences.reduce_motion})
    if not configured.ok: return false
    home_motion_world_per_dp=unit
    return true
func _apply_home_motion(result: Dictionary) -> void:
    if not result.get("ok",false): return
    var offset: float=float(result.get("offset_dp",0.0))*home_motion_world_per_dp
    var speed: float=float(result.get("velocity_dp_s",0.0))*home_motion_world_per_dp
    if not is_finite(offset) or not is_finite(speed): return
    var changed: bool=not is_equal_approx(home_offset,offset) or not is_equal_approx(home_velocity,speed)
    home_offset=clampf(offset,0,_home_end()+(0.0 if home_editing else _library_width()));home_velocity=speed
    if changed or result.get("changed",false) or home_motion_render_dirty: _position_tiles()
func _cancel_home_motion(reason: String) -> void:
    _end_tile_turn()
    # Pure state retirement only: safe even when a native Window is registering
    # and its compatibility releases must remain deferred by the existing code.
    if library_lift>=0:
        library_lift=1.0 if library_open else -1.0
        page_motion.clear()
        library_focus_due=false
    elif not page_motion.is_empty():
        home_offset=float(page_motion.to);page_motion.clear();library_focus_due=false
    elif home_offset>_home_end() or library_open:
        home_offset=_home_end()+(_library_width() if library_open and not home_editing else 0.0)
    allow_library_pull=true
    home_manipulation.cancel(reason.left(128) if not reason.is_empty() else "canceled")
    home_velocity=0.0
    home_motion_render_dirty=true

func _home_press_canceled(_reason: String) -> void:
    _clear_home_press()

func _clear_home_press(ticket: Dictionary={}) -> void:
    if not ticket.is_empty() and ticket!=home_press_ticket: return
    if home_press_index>=0 and home_press_index<tiles.size() and _node_live(tiles[home_press_index]):
        tiles[home_press_index].set_pressed(false)
        if home_press_index<home_semantic_buttons.size() and _node_live(home_semantic_buttons[home_press_index]):
            home_semantic_buttons[home_press_index].get_node("Face").animate_touch(false,preferences.reduce_motion)
    home_press_index=-1;home_press_ticket.clear()

func _begin_home_press(action: Dictionary,ticket: Dictionary) -> void:
    _clear_home_press()
    var index: Variant=action.get("id")
    if action.get("role","")!="tile" or not index is int or index<0 or index>=tiles.size(): return
    if not _node_live(tiles[index]): return
    home_press_index=index;home_press_ticket=ticket.duplicate()
    var hit:=_tile_hit_rect(tiles[index])
    if hit.has_area() and action.get("position") is Vector2: tiles[index].illuminate((action.position-hit.position)/hit.size)
    tiles[index].set_pressed(true)
    if index<home_semantic_buttons.size() and _node_live(home_semantic_buttons[index]):
        home_semantic_buttons[index].get_node("Face").animate_touch(true,preferences.reduce_motion)

func _home_contact(action: Dictionary) -> void:
    var ticket: Dictionary={"touch_id":action.get("touch_id",""),"sequence":action.get("sequence",-1)}
    var kind: String=str(action.get("kind",""))
    if kind in ["home_pan","home_contact_end","home_contact_cancel"]: _clear_home_press(ticket)
    if kind=="home_contact_cancel":
        if home_manipulation.snapshot().ticket==ticket:
            _cancel_home_motion(str(action.get("reason","canceled")))
            if not home_editing and home_offset>_home_end(): _show_library(library_open)
        return
    if computer_scene.role=="client" or scene_owned or session.mode!=Model.HOME or not deployment.is_empty():
        _cancel_home_motion("home_unavailable");return
    if _search_covering_home():
        # Row drags can transfer from a native button. Only a deliberate
        # rightward return may leave this sheet, never move tiles behind it.
        if library_open and page_motion.is_empty() and kind=="home_contact_end" and action.get("panned",false):
            var delta:Vector2=action.position-action.start
            if delta.x>=64*float(display_geometry.get("dp_scale",1)) and delta.x>absf(delta.y)*1.5:_show_library(false)
        return
    if kind in ["home_turn_pull","home_turn_end"]:
        _tile_gesture(action,ticket)
        return
    if kind in ["home_search_pull","home_search_end"]:
        _end_tile_turn()
        _search_gesture(action,ticket)
        return
    if kind=="home_contact_begin":
        page_motion.clear();library_focus_due=false;page_start=home_offset
        allow_library_pull=library_open or home_offset>=_home_end()-_library_width()*.055
    if not _prepare_home_motion(): return
    var position: Variant=action.get("position")
    var time_ms: Variant=action.get("now_ms")
    if not position is Vector2 or not position.is_finite(): return
    var pointer: float=position.x/float(display_geometry.get("dp_scale",1.0))
    var result: Dictionary={}
    match kind:
        "home_contact_begin": result=home_manipulation.begin(ticket,pointer,time_ms)
        "home_pan": result=home_manipulation.update(ticket,pointer,time_ms)
        "home_contact_end": result=home_manipulation.release(ticket,pointer,time_ms)
    if not result.is_empty():
        # A terminal input may arrive behind the already presented clock. Its
        # matching owner must still retire; a foreign old ticket cannot retire
        # the newly captured gesture. Motion never grants tile-launch rights.
        if not result.get("ok",false) and kind=="home_contact_end" and home_manipulation.snapshot().ticket==ticket:
            _cancel_home_motion("rejected_home_terminal")
        else: _apply_home_motion(result)
        if kind=="home_contact_begin" and result.get("ok",false): _begin_home_press(action,ticket)
        if kind=="home_contact_end" and not home_editing and (home_offset>_home_end()+.0001 or library_open):
            var width:=_library_width()
            var fraction:=(home_offset-_home_end())/width
            var direction:=(home_offset-page_start)/width
            var predicted:=fraction+home_velocity*.115/width
            var open:=predicted>.5
            if absf(direction)>.20 and absf(home_velocity)<.01: open=direction>0
            if absf(direction)>.032 and absf(home_velocity)>width*.92: open=home_velocity>0
            _show_library(open,false,home_velocity)
func _advance_home(now_ms: int) -> void:
    if session.mode!=Model.HOME or scene_owned or computer_scene.role=="client" or not deployment.is_empty():
        _cancel_home_motion("home_unavailable");return
    if not page_motion.is_empty():
        _advance_page(now_ms);return
    if library_lift>=0:
        if home_motion_render_dirty:_position_tiles()
        return
    if not _prepare_home_motion(): return
    var result:=home_manipulation.advance(now_ms)
    _apply_home_motion(result)
    if not library_open and home_offset>_home_end()+.0001 and not home_editing and result.state not in [HomeManipulation.PRESSED,HomeManipulation.DIRECT]:
        # A fling can traverse the final column between frames. Never leave
        # part of the library blocking hits after a dropped frame at its bound.
        _show_library(home_offset>=_home_end()+_library_width()*.5 or home_velocity>_library_width()*.92,false,home_velocity)
func _position_tiles() -> void:
    home_motion_render_dirty=false
    if wallpaper!=null: wallpaper.set_view(get_viewport().get_visible_rect().size,home_offset/maxf(home_world_width,.001))
    for tile in tiles:
        var center: Vector2=tile.get_meta("home_center",Vector2.ZERO)
        # Exact XY contacts and one common rear support plane. Small cubes
        # naturally have shallower front faces, rather than a floating back.
        var half_side:=.775*float(tile.get_meta("home_scale",1.0))
        tile.position=Vector3(home_origin+center.x-home_offset,center.y,-.75+half_side)
    _update_home_edit_overlay()
    _layout_home_semantics(true)
    _present_navigation()
func _set_home_editing(value: bool) -> void:
    if value and (not _foreground_available() or session.mode!=Model.HOME or scene_owned or computer_scene.role=="client" or not deployment.is_empty()): return
    if home_editing==value: return
    if value and library_open: _show_library(false,false,0,true)
    if not value: home_selection=""
    elif home_selection.is_empty() and not tiles.is_empty(): home_selection=str(tiles[maxi(0,home_keyboard_index)].get_meta("app"))
    home_editing=value;_cancel_home_motion("home_edit_changed")
    if value:
        for turn in home_turns:
            if _node_live(turn):turn.settle(true)
    if not value: _cancel_input("home_edit_finished")
    _layout_home_edit_chrome()
    _configure_router()
    _layout_home_semantics()
    _present_navigation()
    _update_home_edit_overlay()
func _rebuild_home_semantics() -> void:
    if not is_instance_valid(home_semantics): return
    for button in home_semantic_buttons:
        if is_instance_valid(button):
            home_semantics.remove_child(button);button.queue_free()
    home_semantic_buttons.clear()
    turn_owner=null
    home_turns.clear()
    for index in range(tiles.size()):
        var tile: Node3D=tiles[index]
        var button:=Button.new();button.name="HomeApp%d" % index
        button.mouse_filter=Control.MOUSE_FILTER_IGNORE;button.focus_mode=Control.FOCUS_ALL
        button.accessibility_name=tile.title;button.accessibility_description="回车打开，方向键选择，E编辑，编辑时Ctrl加方向键移动。"
        button.tooltip_text=tile.title
        for state in ["normal","hover","pressed","disabled"]: button.add_theme_stylebox_override(state,StyleBoxEmpty.new())
        var focus:=StyleBoxFlat.new();focus.bg_color=Color(0,0,0,0);focus.border_color=Color("315562");focus.set_border_width_all(3);focus.set_corner_radius_all(5)
        button.add_theme_stylebox_override("focus",focus);home_semantics.add_child(button);home_semantic_buttons.append(button)
        var face:=HomeFace.new()
        face.name="Face"
        button.add_child(face)
        var key:String=tile.get_meta("app")
        face.bind(tile.app_id,tile.title,key,linux_views.icons.get(key))
        if tile.app_id=="folder":
            face.caption=_folder_label(key)
            face.folder_preview=_folder_items(key)
            button.accessibility_name=face.caption
        if _live_tiles():
            var flip:=TileTurn.new()
            button.add_child(flip)
            flip.bind(tile,face,performance_feed)
            home_turns.append(flip)
            button.accessibility_description=Localization.text("轻触打开，上下划翻面，长按编辑。从底部中央两侧上划搜索。")
            if desktop_tiles:button.accessibility_description=Localization.text("单击打开，上下滚轮翻面，Shift 加滚轮横向滚动。")
        button.focus_entered.connect(_home_keyboard_focus.bind(index))
        button.pressed.connect(func():
            if _foreground_available() and session.mode==Model.HOME and deployment.is_empty() and not home_editing: _launch(index))
    home_keyboard_index=clampi(home_keyboard_index,-1,tiles.size()-1)
    _layout_home_semantics()
    _tile_programs()

func _tile_programs() -> void:
    if not _live_tiles() or home_turns.is_empty() or not _node_live(home_semantics):return
    var owners:Dictionary={}
    for id in session.windows:
        if _view_live(id):
            var key:String=session.windows[id].application_key
            if not owners.has(key) or session.focused==id:owners[key]=views[id]
    # Do not leave the last calculation on the desk after closing its owner.
    if tile_calculator_id>=0 and not _view_live(tile_calculator_id):
        tile_calculation=Calculation.new()
        tile_calculator_id=-1
    var now:=Time.get_ticks_msec()
    for index in mini(tiles.size(),home_turns.size()):
        var panel:TileTurn=home_turns[index]
        if not _node_live(panel) or not _node_live(panel.solid):continue
        var key:String=panel.solid.get_meta("app")
        if panel.solid.app_id=="folder":
            var items:=_folder_items(key)
            if panel.front.folder_preview!=items:
                panel.front.folder_preview=items
                panel.front.queue_redraw()
            continue
        var source:Control=owners.get(key)
        var fields:Dictionary={}
        var clock:Control
        if source!=null:
            fields=source.tile_activity.read(now)
            if source.app_id=="clock":clock=source.utility
            if fields.is_empty() and source.app_id=="notes" and _node_live(source.editor):
                # The text itself is private. Report only a line count.
                fields={"title":Localization.text("%d 行")%source.editor.get_line_count(),"detail":Localization.text("轻触继续")}
        panel.front.content(fields,preferences.reduce_motion)
        panel.configure(preferences,tile_calculation if key=="builtin:calculator" else null,clock)
        if panel.tool!=null:panel.tool.sync(panel.front.dp,panel.front.span,preferences.reduce_transparency,preferences.reduce_motion,source.utility if source!=null else null)
        panel.tick()

func _end_tile_turn() -> void:
    if _node_live(turn_owner):turn_owner.settle()
    turn_owner=null

func _tile_gesture(action:Dictionary,ticket:Dictionary) -> void:
    var index:int=action.get("id",-1)
    if not _live_tiles() or home_manipulation.snapshot().ticket!=ticket:return
    if index<0 or index>=home_turns.size() or not _node_live(home_turns[index]) or home_editing or library_open or not page_motion.is_empty() or not chrome_panel.is_empty():
        _cancel_home_motion("tile_unavailable")
        return
    _clear_home_press(ticket)
    if tiles[index].app_id=="folder":
        home_manipulation.cancel("folder")
        return
    turn_owner=home_turns[index]
    if action.kind=="home_turn_pull":
        turn_owner.drag(action.travel)
        return
    var target:=turn_owner
    turn_owner=null
    home_manipulation.cancel("tile_turn")
    home_velocity=0.0
    _turn_tile(index,target,action.travel,action.commit)

func _turn_tile(index:int,target:TileTurn,travel:float,commit:bool) -> void:
    target.complete(travel,commit)
    if commit and target.back:
        # On a clipped 4×2 tile the live controls can be outside the display.
        # Reveal just the missing columns using the existing page spring.
        var destination:=_reveal_offset(index)
        if not is_equal_approx(destination,home_offset):
            if preferences.reduce_motion:
                home_offset=destination
                _position_tiles()
            else:page_motion={"start":Time.get_ticks_msec(),"from":home_offset,"to":destination,"slope":0.0}

func _program_tap(action:Dictionary) -> bool:
    var index:int=action.get("id",-1)
    if not _live_tiles() or index<0 or index>=home_turns.size() or not action.has("position"):return false
    if not _foreground_available() or session.mode!=Model.HOME or home_editing or not chrome_panel.is_empty() or not deployment.is_empty() or scene_owned or computer_scene.role=="client" or _has_visible_popup(get_tree().root):return true
    var panel:=home_turns[index]
    if index>=tiles.size() or not _node_live(panel) or not _node_live(panel.solid) or panel.solid!=tiles[index] or not panel.get_parent().is_visible_in_tree():return true
    return panel.hit(action.start,action.position)

func _layout_home_semantics(update_motion:bool=false) -> void:
    if not _node_live(home_semantics) or not is_instance_valid(camera): return
    home_semantics.visible=session.mode==Model.HOME and not (library_open and page_motion.is_empty() and home_offset>=_home_end()+_library_width()-.0001) and deployment.is_empty() and not scene_owned and computer_scene.role!="client"
    var running: Dictionary={}
    for view in session.windows.values(): running[view.application_key]=true
    var dp:=float(display_geometry.get("dp_scale",1.0))
    var clock_visible:=false
    var motion:=Vector2.ZERO if preferences.reduce_motion else Vector2(-home_velocity,0)
    # On a desktop, crossing each column used to hide and re-create several
    # canvas draw lists in a single frame. Keep full-size faces under one
    # scissor, retaining the clipped hit test and the separate edit projection.
    var strip:=desktop_tiles and not home_editing and home_drag.is_empty()
    if desktop_tiles:
        home_semantics.position=home_display_rect.position if strip else Vector2.ZERO
        home_semantics.size=home_display_rect.size if strip else session.viewport_size
        home_semantics.clip_contents=strip
    for index in range(mini(tiles.size(),home_semantic_buttons.size())):
        var button:=home_semantic_buttons[index]
        var tile: Node3D=tiles[index]
        var rect:=Rect2() if strip else _tile_hit_rect(tile)
        button.visible=tile.visible and (strip or rect.has_area())
        if not button.visible:
            if update_motion:tile.set_motion(motion,false)
            continue
        var face: Control=button.get_node("Face")
        var top_left:=camera.unproject_position(tile.to_global(Vector3(-.775,.775,.775)))
        var extent:=camera.unproject_position(tile.to_global(Vector3(.775,-.775,.775)))-top_left
        if strip:
            extent=extent.snapped(Vector2.ONE*.01)
            rect=Rect2(top_left,extent)
        button.position=rect.position-home_semantics.position
        button.size=rect.size.max(Vector2.ONE)
        face.position=top_left-rect.position
        face.size=extent
        if update_motion:tile.set_motion(motion,home_semantics.visible and rect.intersects(home_display_rect))
        var key:=str(tile.get_meta("app"))
        face.sync(int(tile.get_meta("home_span",2)),dp,running.has(key),home_editing,key==home_selection,bool(tile.get_meta("available",false)),tile.wants_dark_ink(preferences.dark))
        button.z_index=1 if index==home_drag.get("index",-1) else 0
        if index<home_turns.size():
            home_turns[index].position=face.position
        if tile.app_id=="clock" and face.span==4 and face.visible:
            # The numerals live on the left half. Keep time readable in the
            # status bar as soon as that part scrolls out of view.
            clock_visible=home_display_rect.encloses(Rect2(top_left+face.size*.045,face.size*Vector2(.46,.85)))
    if folder_sheet.visible:
        if session.mode!=Model.HOME or library_open or scene_owned:folder_sheet.dismiss(false)
        else:folder_sheet.fit(display_geometry.get("available_rect",session.display_area()),_folder_origin(folder_sheet.anchor))
    if live_clock_on_screen!=clock_visible:
        live_clock_on_screen=clock_visible
        _refresh_status_title()
func _home_keyboard_focus(index: int) -> void:
    if index<0 or index>=tiles.size() or session.mode!=Model.HOME: return
    home_keyboard_index=index;_cancel_home_motion("home_keyboard_focus")
    home_offset=_reveal_offset(index)
    _position_tiles()

func _reveal_offset(index:int) -> float:
    var center:Vector2=tiles[index].get_meta("home_center",Vector2.ZERO)
    var span:float=tiles[index].scale.x*1.55
    var left:=center.x-span*.5
    var offset:=home_offset
    if left<offset:offset=left
    elif left+span>offset+home_world_width:offset=left+span-home_world_width
    return clampf(offset,0,home_grid.max_offset(home_world_width))
func _shell_navigation_key(event: InputEventKey) -> bool:
    if not event.pressed or event.echo or not deployment.is_empty() or scene_owned: return false
    var key: int=event.physical_keycode if event.physical_keycode!=0 else event.keycode
    if event.ctrl_pressed and event.alt_pressed and not event.meta_pressed:
        match key:
            KEY_C: _open_system_chrome("controls");return true
            KEY_N: _open_system_chrome("notifications");return true
            KEY_H: _navigate_back();return true
            KEY_T: _show_running_windows();return true
            KEY_F:
                if session.focused>=0: _fullscreen(session.focused)
                return true
            KEY_TAB:
                if handheld_ui:
                    _open_overview()
                    return true
                if session.mode==Model.TILING:
                    _locate_workspace(event.shift_pressed)
                    return true
                if session.windows.is_empty(): return true
                var ids: Array=session.windows.keys();var at:=ids.find(session.focused)
                var next: int=int(ids[posmod(at+(-1 if event.shift_pressed else 1),ids.size())])
                _fullscreen(next);return true
            KEY_EQUAL,KEY_PLUS,KEY_MINUS:
                if session.mode==Model.TILING and _view_live(session.focused):
                    var factor:=.85 if key==KEY_MINUS else 1.15
                    session.resize_window(session.focused,(_window_rect(session.focused).size*factor).clamp(Vector2(120,120),Vector2(8192,8192)))
                return true
    if event.alt_pressed and key==KEY_F4:
        if session.mode!=Model.HOME and session.focused>=0: _close_window(session.focused)
        return true
    if session.mode==Model.HOME:
        if (event.ctrl_pressed or event.meta_pressed) and key in [KEY_F,KEY_SPACE]:
            _show_library(true,true);return true
        if key==KEY_PAGEDOWN and not library_open: _show_library(true);return true
        if key==KEY_PAGEUP and library_open: _show_library(false);return true
        if library_open: return false
    if session.mode!=Model.HOME or tiles.is_empty() or event.alt_pressed or event.meta_pressed: return false
    var owner:=get_viewport().gui_get_focus_owner()
    if _node_live(owner) and owner not in home_semantic_buttons: return false
    if key==KEY_TAB and not _node_live(owner):
        home_keyboard_index=maxi(0,home_keyboard_index);home_semantic_buttons[home_keyboard_index].grab_focus();return true
    if key not in [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]: return false
    home_keyboard_index=clampi(home_keyboard_index,0,tiles.size()-1)
    if key in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
        if not home_editing: _launch(home_keyboard_index)
        return true
    var step: Vector2i={KEY_LEFT:Vector2i(-1,0),KEY_RIGHT:Vector2i(1,0),KEY_UP:Vector2i(0,-1),KEY_DOWN:Vector2i(0,1)}[key]
    var tile: Node3D=tiles[home_keyboard_index]
    if home_editing and event.ctrl_pressed:
        var proposal:=home_grid.propose_move(str(tile.get_meta("app")),int(tile.get_meta("home_column"))+step.x,int(tile.get_meta("home_row"))+step.y)
        if proposal.get("ok",false): _save_home_positions(proposal.positions)
        else: _message("目标网格不可用。")
        return true
    if event.ctrl_pressed: return false
    var origin: Vector2=tile.get_meta("home_center",Vector2.ZERO);var best:=-1;var score:=INF
    var direction:=Vector2(step.x,-step.y)
    for index in range(tiles.size()):
        if index==home_keyboard_index: continue
        var offset: Vector2=tiles[index].get_meta("home_center",Vector2.ZERO)-origin
        var forward:=offset.dot(direction)
        if forward<=0: continue
        var candidate:=forward+absf(offset.cross(direction))*3
        if candidate<score: best=index;score=candidate
    if best>=0: home_keyboard_index=best;_home_keyboard_focus(best)
    home_semantic_buttons[home_keyboard_index].grab_focus();return true
func _save_home_positions(proposed: Dictionary) -> bool:
    if not _foreground_available() or pref_restore_failed: _message("布局未保存，请先检查资料状态。");return false
    var positions: Dictionary=preferences.get("home_tile_positions",{}).duplicate(true);positions.merge(proposed,true)
    var sizes:=HomeTileDefaults.sizes_for_layout_save(preferences,home_tile_spans)
    var encoded:=PreferencesCodec.update_known(preference_document,live_folders.include_in_layout({"home_tile_positions":positions,"home_tile_sizes":sizes}))
    if not encoded.ok: _message("布局资料超出限制。");return false
    var saved:=_store_preferences(encoded.text);pref_save_error=saved.error
    if saved.error!=OK: _message("布局未保存：资料已改变或存储暂不可用。");return false
    preference_document=encoded.document;preferences.merge(encoded.preferences,true);pref_fingerprint=saved.fingerprint;pref_dirty=false
    _repack_home(session.display_area());_layout_home_edit_chrome();return true
func _layout_home_edit_chrome() -> void:
    if not _node_live(hint) or not _node_live(mode_label): return
    if _node_live(home_edit_done):home_edit_done.visible=home_editing and session.mode==Model.HOME
    mode_label.get_parent().visible=not home_editing or session.mode!=Model.HOME
    _refresh_status_title()
    _present_navigation()
func _home_drag_matches(action: Dictionary) -> bool:
    return not home_drag.is_empty() and action.get("touch_id","")==home_drag.get("touch_id") and action.get("sequence",-1)==home_drag.get("sequence")
func _home_drag_tile() -> Node3D:
    if home_drag.is_empty(): return null
    var index: int=int(home_drag.get("index",-1))
    var owner: Variant=home_drag.get("owner")
    if index<0 or index>=tiles.size() or not owner is WeakRef: return null
    var tile: Variant=owner.get_ref()
    return tile if _node_live(tile) and tiles[index]==tile else null
func _home_point(point: Vector2,z: float) -> Vector3:
    if not point.is_finite(): return Vector3(INF,INF,INF)
    var origin:=camera.project_ray_origin(point)
    var ray:=camera.project_ray_normal(point)
    if not origin.is_finite() or not ray.is_finite() or absf(ray.z)<.000001: return Vector3(INF,INF,INF)
    return origin+ray*((z-origin.z)/ray.z)
func _begin_home_drag(action: Dictionary) -> void:
    if not _foreground_available() or session.mode!=Model.HOME or scene_owned or computer_scene.role=="client" or not deployment.is_empty(): return
    var index: int=int(action.get("id",-1))
    var point: Variant=action.get("position")
    if index<0 or index>=tiles.size() or not point is Vector2 or not point.is_finite(): return
    _cancel_home_drag();home_selection=str(tiles[index].get_meta("app"));_set_home_editing(true)
    var tile: Node3D=tiles[index]
    var front: float=tile.position.z+.775*tile.scale.z
    var world:=_home_point(point,front)
    if not world.is_finite(): return
    _cancel_home_motion("home_tile_drag");tile.set_lifted(true)
    home_drag={"index":index,"owner":weakref(tile),"touch_id":action.get("touch_id",""),"sequence":action.get("sequence",-1),
        "key":str(tile.get_meta("app")),"span":int(round(tile.scale.x*2)),"front":front,"grab":world-tile.position,"last":point,
        "original_column":int(tile.get_meta("home_column")),"original_row":int(tile.get_meta("home_row")),"proposal":{}}
    _move_home_drag(action)
func _move_home_drag(action: Dictionary) -> void:
    if not _home_drag_matches(action): return
    var tile:=_home_drag_tile()
    var point: Variant=action.get("position")
    if tile==null or not point is Vector2 or not point.is_finite(): _cancel_home_drag();return
    home_drag.last=point
    _folder_hover(_folder_at(point))
    var world:=_home_point(point,float(home_drag.front))
    if not world.is_finite(): _cancel_home_drag();return
    var center: Vector3=world-home_drag.grab
    tile.position=Vector3(center.x,center.y,tile.position.z)
    var col: float=(center.x-home_origin+home_offset)/HomeGrid.PITCH-float(home_drag.span)*.5
    var row: float=(home_grid.world_height-center.y)/HomeGrid.PITCH-minf(2,float(home_drag.span))*.5
    home_drag.proposal={};home_drag.erase("cell")
    if is_finite(col) and is_finite(row) and col>=-.5 and col<=PreferencesCodec.MAX_HOME_COLUMN+.49 and row>=-.5 and row<=float(home_grid.rows-mini(2,int(home_drag.span)))+.49:
        var column:=int(round(col));var line:=int(round(row))
        home_drag["cell"]=Vector2i(column,line)
        home_drag.proposal=home_grid.propose_move(str(home_drag.key),column,line,true)
    _layout_home_semantics()
    _update_home_edit_overlay()
func _drop_home_drag(action: Dictionary) -> void:
    if not _home_drag_matches(action): return
    _move_home_drag(action)
    if home_drag.is_empty(): return
    if _try_folder_drop():return
    var proposal: Dictionary=home_drag.get("proposal",{})
    var cell: Vector2i=home_drag.get("cell",Vector2i(-1,-1))
    if not proposal.get("ok",false):
        _cancel_home_drag();_message("请放到网格中的空位置。");return
    if cell==Vector2i(int(home_drag.original_column),int(home_drag.original_row)):
        _cancel_home_drag();return
    if not _foreground_available() or pref_restore_failed:
        _cancel_home_drag();_message("布局未保存，请先在设置中检查资料状态。");return
    var positions: Dictionary=preferences.get("home_tile_positions",{}).duplicate(true)
    positions.merge(proposal.positions,true)
    var sizes:=HomeTileDefaults.sizes_for_layout_save(preferences,home_tile_spans)
    var encoded:=PreferencesCodec.update_known(preference_document,live_folders.include_in_layout({"home_tile_positions":positions,"home_tile_sizes":sizes}))
    if not encoded.ok:
        _cancel_home_drag();_message("布局资料超出限制，本次移动未保存。");return
    var saved:=_store_preferences(encoded.text)
    pref_save_error=saved.error
    if saved.error!=OK:
        _cancel_home_drag();_message("布局未保存：资料已改变或存储暂不可用。");return
    preference_document=encoded.document;preferences.merge(encoded.preferences,true)
    pref_fingerprint=saved.fingerprint;pref_dirty=false
    if _home_drag_tile()!=null: _home_drag_tile().set_lifted(false)
    home_drag.clear();_repack_home(session.display_area());_layout_home_edit_chrome()
func _cancel_home_drag() -> void:
    _folder_hover(-1)
    if home_drag.is_empty(): return
    if _home_drag_tile()!=null: _home_drag_tile().set_lifted(false)
    home_drag.clear()
    if is_instance_valid(camera) and not tiles.is_empty():
        home_offset=clampf(home_offset,0,home_grid.max_offset(home_world_width));_position_tiles()
    _update_home_edit_overlay()
func _home_drag_edge_pan(delta: float) -> void:
    if home_drag.is_empty(): return
    var point: Vector2=home_drag.last
    _folder_hover(folder_target)
    var band:=24.0*float(display_geometry.get("dp_scale",1.0))
    var direction:=-1.0 if point.x<home_display_rect.position.x+band else (1.0 if point.x>home_display_rect.end.x-band else 0.0)
    if direction==0: return
    var virtual_columns:=mini(PreferencesCodec.MAX_HOME_COLUMN+2,maxi(home_grid.columns,int(ceil((home_offset+home_world_width)/HomeGrid.PITCH))+2))
    var limit:=maxf(0,float(virtual_columns)*HomeGrid.PITCH-home_world_width)
    var before:=home_offset
    home_offset=clampf(home_offset+direction*HomeGrid.PITCH*2.0*clampf(delta,0,.05),0,limit)
    if before!=home_offset:
        _position_tiles()
        _move_home_drag({"touch_id":home_drag.touch_id,"sequence":home_drag.sequence,"position":point})
func _update_home_edit_overlay() -> void:
    if not _node_live(home_edit_overlay): return
    if not home_editing or session.mode!=Model.HOME:
        home_edit_overlay.visible=false;return
    var lines: Array=[]
    var first:=maxi(0,int(floor(home_offset/HomeGrid.PITCH)))
    var last:=mini(PreferencesCodec.MAX_HOME_COLUMN+2,int(ceil((home_offset+home_world_width)/HomeGrid.PITCH)))
    for col in range(first,last+1):
        var x:=home_origin+float(col)*HomeGrid.PITCH-home_offset
        lines.append([camera.unproject_position(Vector3(x,0,.8))-home_display_rect.position,camera.unproject_position(Vector3(x,home_grid.world_height,.8))-home_display_rect.position])
    for row in range(home_grid.rows+1):
        var y:=home_grid.world_height-float(row)*HomeGrid.PITCH
        lines.append([camera.unproject_position(Vector3(home_origin,y,.8))-home_display_rect.position,camera.unproject_position(Vector3(home_origin+home_world_width,y,.8))-home_display_rect.position])
    var target:=PackedVector2Array()
    if home_drag.has("cell"):
        var cell: Vector2i=home_drag.cell
        var span: float=home_drag.span
        var left:=home_origin+float(cell.x)*HomeGrid.PITCH-home_offset
        var top:=home_grid.world_height-float(cell.y)*HomeGrid.PITCH
        for point in [Vector3(left,top,home_drag.front),Vector3(left+span*HomeGrid.PITCH,top,home_drag.front),Vector3(left+span*HomeGrid.PITCH,top-minf(2,span)*HomeGrid.PITCH,home_drag.front),Vector3(left,top-minf(2,span)*HomeGrid.PITCH,home_drag.front)]:
            target.append(camera.unproject_position(point)-home_display_rect.position)
    home_edit_overlay.present(home_display_rect,lines,target,home_drag.get("proposal",{}).get("ok",false))
func _launch(index: int,new_instance: bool=false,library_key: String="",origin: Rect2=Rect2()) -> void:
    var from_library:=_library_active() and not library_key.is_empty() and origin.has_area() and page_motion.is_empty()
    if home_editing or ((library_open or _search_covering_home()) and not from_library): return
    if computer_scene.role=="client": return
    if not deployment.is_empty() or not _foreground_available(): return
    if library_key.is_empty() and (index<0 or index>=tiles.size()): return
    var application_key:=str(tiles[index].get_meta("app")) if library_key.is_empty() else library_key
    if library_key.is_empty() and tiles[index].app_id=="folder":
        _present_folder(application_key)
        return
    if sibling_owner.is_valid() and not new_instance and sibling_owner.call(application_key):return
    var metadata: Dictionary=registry.resolve(application_key)
    if metadata.get("kind","")=="external":
        var already_present:=false
        var reserved: int=application_cleanup.status().size()
        for record in session.windows.values():
            if record.kind=="external": reserved+=1
            if record.application_key==application_key: already_present=true
        # A visible logical owner reserves a future cleanup slot, even before
        # its View retires. Keep expired metadata until an explicit dismissal;
        # reopening an existing canonical window needs no additional slot.
        if (new_instance or not already_present) and reserved>=ApplicationCleanup.MAX_RECORDS:
            _message("请先在设置中处理应用关闭状态，再打开新的应用。")
            return
    var retained_kind:="notes" if application_key=="builtin:notes" else ("draft" if application_key=="builtin:chat" else "")
    if not retained_kind.is_empty():
        # An unexpectedly retired editor may still own unsaved text. Opening
        # another editor on its path creates competing CAS snapshots and can
        # keep accumulating retained documents. Recovery remains available in
        # Settings; never discard or truncate an old document to admit a new one.
        for document in retired_documents.values():
            if document.kind==retained_kind:
                _message("请先在设置中恢复尚未保存的笔记。" if retained_kind=="notes" else "请先在设置中恢复尚未保存的聊天草稿。")
                return
    var id:=session.launch(application_key,new_instance)
    if id<0:
        if session.launch_pending<0: _message("此应用当前不可用，请先连接应用服务。")
        return
    # Keep the user's filtered list on admission failure. An accepted
    # launch takes keyboard ownership before any client can receive input.
    if from_library:_show_library(false,false,0.0,true)
    var external: bool=session.windows[id].kind=="external"
    deployment={"id":id,"index":index,"host_ready":not external,"origin":origin,"key":application_key,"tile_source":session.mode==Model.HOME and index>=0}
    home_velocity=0
    text_session.end("launch")
    _cancel_input("launch")
    if external:
        var size:=Vector2i(session.display_area().size)
        var result:=application_windows.prepare(id,session.windows[id].application_key,size)
        if result.status=="rejected" and not deployment.is_empty(): _external_failed(id,result.get("reason","unavailable"))
        elif not deployment.is_empty() and not deployment.host_ready and _node_live(launch_card):
            launch_card.present(session.display_area(),maxf(1.0,applied_gui_scale),preferences,application_key,metadata.get("title",""),linux_views.icons.get(application_key))
    _finish_deployment()
# A separate native desktop output may be visible while its sibling owns
# input. This hook is used by the wallpaper only, never by clients or IME.
func _sibling_backdrop() -> bool:
    return false

func _mapped_kiosk_start(context:Dictionary) -> bool:
    # A touch-only kiosk can be visible before wl_keyboard.enter. The lock
    # cover, wallpaper and side controls may appear in this initial interval.
    # Input, IME, external surfaces and services keep their foreground gates.
    return handheld_ui and window_focus_epoch==0 and foreground_activity_epoch==0 and window_unfocused and not application_unfocused and not application_paused and not quitting and not context.get("attached",false) and context.get("display_on",true) and _native_wayland_touch_activation_available() and get_viewport()==get_tree().root and get_window().visible

func _visible_kiosk_start(context:Dictionary) -> bool:
    return session.mode==Model.HOME and _mapped_kiosk_start(context)

func _process(delta: float) -> void:
    if not _ui_live(): return
    if _locked():
        var mapped_cover:bool=lock_screen.phase=="cover" and _mapped_kiosk_start(platform_session.snapshot())
        lock_screen.pause(_side_open() or (not mapped_cover and not _foreground_available()) or screen_power.is_screen_off() or quitting)
        lock_screen.fit(_lock_bounds(),float(display_geometry.get("dp_scale",1.0)))
    if handheld_ui and (side_keys.waiting() or _side_open()):
        if not _side_available():
            _retire_side()
        else:
            var side_now:=Time.get_ticks_msec()
            var side_action:=side_keys.advance(side_now)
            if not side_action.is_empty():_show_side(side_action)
            if _side_open():side_sheet.fit(_side_bounds(),float(display_geometry.get("dp_scale",1.0)))
            if side_keys.waiting() or (_side_open() and side_sheet.assistant.visible and not preferences.reduce_motion):
                frame_policy.note_activity(side_now)
    if catalogue_waiting and not _hold_catalogue_layout():
        catalogue_waiting=false
        _queue_catalogue_refresh()
    platform_session.tick(delta)
    linux_notices.poll()
    data_access.tick()
    _poll_data_provider(delta)
    var context:=platform_session.snapshot()
    # Standalone Weston can acknowledge DPMS without revoking seat focus.
    # Leave the service loop alive and stop requesting decorative redraws.
    var display_lit:bool=context.get("display_on",true) and not screen_power.is_screen_off()
    frame_policy.observe(Time.get_ticks_msec(),{"foreground":_platform_session_available() and not quitting,"display_on":display_lit})
    if not _ui_live(): return
    # Direct keeps a release-velocity estimate even while the finger is still.
    # Only a running flight needs continuing animation activity; admitted input
    # already records activity at delivery. This is not a host FPS/power claim.
    var home_flying: bool=home_manipulation.snapshot().state==HomeManipulation.INERTIA
    if not deployment.is_empty() or expanding_id>=0 or departure_tween!=null or home_flying or not home_drag.is_empty() or not page_motion.is_empty() or (handheld_ui and (_node_live(system_chrome) and system_chrome.exiting)):
        frame_policy.note_activity(Time.get_ticks_msec())
    var budget:=frame_policy.snapshot()
    var kiosk_start:=_visible_kiosk_start(context)
    var exposed_desk:=desktop_tiles and session.mode==Model.TILING and chrome_panel.is_empty() and not screen_power.is_screen_off()
    var field_visible:bool=display_lit and not _locked() and (wallpaper==null or not DynamicWallpaper.simulated(wallpaper.kind) or exposed_desk or
        (session.mode==Model.HOME and chrome_panel.is_empty() and (not library_open or not page_motion.is_empty())))
    # At 60 Hz an extra idle timer alternated 14 and 21 ms illumination
    # samples. Let the mapped animated Home use the Wayland frame clock.
    # This is local painting only. Never promote the Host or input lease.
    var live_home:bool=(handheld_ui and field_visible and session.mode==Model.HOME and chrome_panel.is_empty()
        and not quitting and not scene_displayed and not preferences.reduce_motion and preferences.quality=="high"
        and not context.get("attached",false) and context.get("display_on",true)
        and (kiosk_start or _foreground_available()) and _native_wayland_touch_activation_available()
        and get_viewport()==get_tree().root)
    # The desktop has no handset-only input lease. Its visible wallpaper
    # follows presents as well, including the gaps between live windows.
    # A suspended, covered, reduced-motion or host-budgeted surface opts out.
    var sibling_sky:bool=desktop_tiles and field_visible and not _foreground_available() and not context.get("attached",false) and _sibling_backdrop()
    var live_desktop:bool=(desktop_tiles and field_visible and (session.mode==Model.HOME or exposed_desk)
        and not library_open and chrome_panel.is_empty() and not quitting and not scene_displayed
        and not screen_power.is_screen_off() and not preferences.reduce_motion and preferences.quality=="high"
        and not context.get("attached",false) and context.get("display_on",true) and (_foreground_available() or sibling_sky))
    idle_render_scheduler.update({"state":"foreground_active"} if live_home or live_desktop else budget)
    if wallpaper!=null:
        # Only the decorative background samples at the idle budget. Real
        # application updates still dirty the renderer and remain unrestricted.
        if kiosk_start and application_host.backend==linux_views:
            linux_views.poll_discovery()
        var sample_interval:=1.0/float(budget.target_fps) if budget.get("state","")=="foreground_idle" else 0.0
        if live_home or live_desktop:sample_interval=0.0
        elif handheld_ui and session.mode==Model.HOME and (sample_interval>0 or kiosk_start) and chrome_panel.is_empty() and not context.get("attached",false):
            # A narrow moving specular band aliases at the generic idle rate.
            # Only animate the visible start surface, never a suspended task.
            sample_interval=1.0/(60.0 if preferences.quality=="high" else 30.0)
        var previous_sample: float=wallpaper.illumination
        # A settings preview owns its own field while Home is covered.
        var exposed:=field_visible and (_foreground_available() or kiosk_start or sibling_sky) and not quitting and not scene_displayed and bool(context.get("display_on",true))
        wallpaper.advance(delta,exposed,bool(preferences.get("reduce_motion",false)),sample_interval)
        if previous_sample!=wallpaper.illumination and session.mode==Model.HOME: _light_home(wallpaper.illumination)
    if not budget.get("animations_allowed",true):
        for tile in tiles: tile.set_process(false)
    chat_session.poll(delta)
    _poll_system_provider(delta)
    if not quitting and _platform_session_available(): application_host.poll(delta)
    chrome_poll_due-=delta
    if chrome_poll_due<=0:
        chrome_poll_due=.08 if _chrome_live("controls") or not system_status.snapshot().pending.is_empty() else .5
        system_status.tick()
        if chrome_panel!="controls" or handheld_ui:_queue_system_chrome_refresh()
    if pref_dirty and pref_save_deadline_ms>=0 and Time.get_ticks_msec()>=pref_save_deadline_ms:
        _flush_pending_preferences()
    if not _foreground_available() or quitting: return
    if router!=null:
        var input_ms:=Time.get_ticks_msec()
        if handheld_ui and router.gui_hold_due(input_ms): _configure_router()
        var timed: Dictionary=router.advance(input_ms)
        for action in timed.get("actions",[]): _action(action)
        if not timed.gui_events.is_empty():_push_gui_events(timed.gui_events)
    if is_instance_valid(notice) and notice.visible: _queue_notice_layout()
    elapsed+=delta
    computer_scene.poll()
    if not backgrounded and display_lit and not _locked():
        _sync_text_input()
        if _view_live(session.focused) and views[session.focused].application_kind=="external":
            _sync_linux_work_area(session.focused)
            var proxy:Variant=views[session.focused].compose
            if text_session.focused and _node_live(proxy) and proxy==text_session.editor:
                var preedit:String=touch_keyboard.preedit_label().text if touch_keyboard.visible and keyboard_controller.has_composition() else ""
                proxy.sync_preedit(preedit)
    platform_poll_due-=delta
    var geometry_due:=platform_poll_due<=0
    if geometry_due:
        platform_poll_due=.25
        _poll_geometry_provider()
        if not _ui_live() or quitting or not _foreground_available(): return
    if geometry_due and OS.get_name() in ["Android","iOS","Linux"] and platform_geometry_override.is_empty():
        if display_lit and not _locked():_sync_text_input()
        var before: int=int(display_geometry.get("epoch",0))
        _sample_display_geometry(get_viewport().get_visible_rect().size)
        if int(display_geometry.get("epoch",0))!=before: _resize()
    var clock_minute:=int(Time.get_unix_time_from_system()/60)
    if _node_live(clock_label) and clock_minute!=last_clock_minute:
        last_clock_minute=clock_minute
        var now:=Time.get_datetime_dict_from_system()
        _refresh_status_title()
        for button in home_semantic_buttons:
            if _node_live(button): button.get_node("Face").update_time(now)
    if save_due>=0:
        save_due-=delta
        if save_due<0 and not session.restore_failed and session.save()!=OK: _message("布局保存失败，请稍后重试。")
    if deployment.is_empty():
        if not home_drag.is_empty():
            _home_drag_edge_pan(delta)
            return
        if session.mode==Model.HOME: _advance_home(Time.get_ticks_msec())
        elif not home_motion_render_dirty or not page_motion.is_empty(): _cancel_home_motion("home_mode_changed")
        return
    _finish_deployment()
func _finish_deployment() -> void:
    # A tile opens its application directly. External windows still wait for
    # the same Host owner to be ready; no character or animation timer gates it.
    if deployment.is_empty(): return
    if not deployment.host_ready and not deployment.get("existing_placeholder",false): return
    if not _foreground_available() or quitting or not _window_ui_live():
        _cancel_deployment();return
    var id: int=deployment.id
    var index: int=deployment.index
    var tile_source:bool=deployment.get("tile_source",index>=0)
    var from: Rect2=deployment.get("origin",Rect2())
    if session.launch_pending!=id or not session.windows.has(id) or (not from.has_area() and (index<0 or index>=tiles.size())):
        _cancel_deployment();return
    if not from.has_area(): from=_tile_rect(tiles[index])
    if _node_live(launch_card): launch_card.dismiss()
    deployment.clear()
    if session.finish_launch(id):
        var terminal:bool=_view_live(id) and _node_live(views[id].terminal_view)
        if terminal: views[id].terminal_view.open_session()
        _animate_expand(id,from,Model.FULLSCREEN,terminal,true,tile_source)
    _reset_tiles()
func _reset_tiles() -> void:
    for index in range(tiles.size()):
        if tiles[index].has_method("reset_pose"): tiles[index].reset_pose()
        tiles[index].rotation=Vector3(0,base_tile_yaw,0);tiles[index].scale=Vector3.ONE*float(tiles[index].get_meta("home_scale",1.0))
        tiles[index].scale.x=float(tiles[index].get_meta("home_span",2))*.5
    _position_tiles()
func _cancel_opening() -> void:
    if deployment.is_empty() or not _foreground_available() or quitting:return
    _cancel_input("launch_cancel")
    _cancel_deployment()
func _cancel_deployment() -> void:
    _cancel_expansion()
    var pending:=session.launch_pending
    var launching_owner:=application_windows.lookup(pending)
    var in_flight:bool=launching_owner.get("operation")=="launch" and launching_owner.get("instance_id","").is_empty()
    var cancel_owned: bool=(session.pending_created or in_flight) and session.windows.has(pending) and session.windows[pending].kind=="external"
    var keep_created:=false
    if _node_live(launch_card): launch_card.dismiss()
    deployment.clear()
    if cancel_owned:
        driver_suppressed_id=pending;application_windows.cancel(pending)
        var owner:=application_windows.lookup(pending)
        keep_created=not owner.is_empty() and not owner.instance_id.is_empty()
    session.cancel_launch(keep_created);driver_suppressed_id=-1
    if keep_created and _view_live(pending): views[pending].set_external_message("应用正在关闭\n若未能关闭，可重新打开窗口后重试")
    _reset_tiles()
func _close_window(id: int) -> void:
    if not _window_ui_live(): return
    if _view_live(id) and views[id].app_id=="settings" and pref_dirty and not _flush_pending_preferences(): return
    if _view_live(id) and not views[id].flush():
        # A task can be closed from the shade while another app has focus.
        var errors:={"notes":"保存失败，请保留笔记窗口后重试。","chat":"保存失败，请保留聊天窗口后重试。","files":"保存失败，请保留文件窗口后重试。"}
        _message(errors.get(views[id].app_id,"保存失败，请保留当前窗口后重试。"))
        return
    if id==expanding_id: _cancel_expansion()
    if session.windows.has(id) and session.windows[id].kind=="external":
        if _parked_window(id) and not _resume_parked(id):return
        var record:=application_windows.lookup(id)
        if not record.is_empty() and not record.instance_id.is_empty():
            if record.operation=="close": return
            var result:=application_windows.request_close(id,true)
            if result.status=="rejected": _message("应用暂时无法关闭，窗口已保留。")
            elif _view_live(id): views[id].set_external_message("正在关闭应用…")
            return
        driver_suppressed_id=id;application_windows.cancel(id);driver_suppressed_id=-1
    session.close(id)
func _prepare_app_lens(id:int,from:Rect2,opening:bool) -> void:
    var record: Dictionary=session.windows[id]
    var key: String=record.application_key
    var dp:=float(display_geometry.get("dp_scale",1.0))
    application_lens.prepare(from,session.viewport_size,record.app,key,linux_views.icons.get(key),dp,preferences,opening)

func _fade_start(alpha:float) -> void:
    if computer_scene.role=="client":return
    home_contents.visible=alpha>.001
    home_semantics.visible=home_contents.visible
    home_semantics.modulate.a=alpha
    for tile in tiles:
        if _node_live(tile):tile.set_page_alpha(alpha)

func _reset_app_lens() -> void:
    if departure_tween!=null and departure_tween.is_valid(): departure_tween.kill()
    departure_tween=null
    if not _node_live(application_lens) or not application_lens.visible:return
    if application_lens.opening and _view_live(expanding_id):
        var view:Control=views[expanding_id]
        view.scale=Vector2.ONE
        view.position=transition_rect.position-windows_layer.position
    windows_layer.modulate.a=1
    application_lens.reset()
    _fade_start(1.0)
    home_contents.visible=session.mode==Model.HOME and computer_scene.role!="client"
    _layout_home_semantics()

func _sample_open(t:float,id:int,epoch:int,tile_source:bool=true) -> void:
    if epoch!=transition_epoch or id!=expanding_id or not _view_live(id) or not application_lens.opening:return
    var p:=AppLens.response(t)
    application_lens.sample(p)
    # The Start grid was not visible behind a search result or a child
    # application. Do not flash it back for one frame at the handoff.
    if tile_source:_fade_start(1.0-smoothstep(.12,.80,p))
    # The app keeps a uniform transform from the first readable frame. The
    # material can grow from any aspect ratio without stretching text or icons.
    var view: Control=views[id]
    var amount:=smoothstep(.54,.987,p)
    var screen_ratio:Vector2=application_lens.size/session.viewport_size
    var center: Vector2=application_lens.position+transition_rect.get_center()*screen_ratio
    var factor:=minf(screen_ratio.x,screen_ratio.y)
    # Fit within the visible lens. A very wide tile growing vertically can
    # otherwise paint the toolbar and last line of text outside its glass.
    view.scale=Vector2.ONE*factor
    view.position=center-transition_rect.size*factor*.5-windows_layer.position
    windows_layer.modulate.a=amount

func _return_to_start() -> void:
    var id:=session.focused
    var target:=Rect2()
    if session.mode==Model.FULLSCREEN and _view_live(id) and not preferences.reduce_motion:
        for tile in tiles:
            if tile.get_meta("app")==session.windows[id].application_key:
                target=_tile_rect(tile).intersection(home_display_rect)
                break
    session.return_home()
    if minf(target.size.x,target.size.y)<25 or not session.windows.has(id) or session.mode!=Model.HOME:return
    # Back gives input to Start synchronously. The retiring shape contains
    # public icon art only, never a live client, document or keyboard texture.
    _prepare_app_lens(id,target,false)
    _sample_departure(0)
    departure_tween=create_tween().set_speed_scale(PhoneMotion.speed(preferences) if handheld_ui else 1.0)
    departure_tween.tween_method(_sample_departure,0.0,1.0,.27)
    departure_tween.finished.connect(func():
        departure_tween=null
        _reset_app_lens())

func _sample_departure(t:float) -> void:
    if not _node_live(application_lens) or not application_lens.visible or application_lens.opening:return
    if session.mode!=Model.HOME or library_open or not deployment.is_empty():
        _reset_app_lens()
        return
    var p:=AppLens.response(t)
    _fade_start(smoothstep(.05,.86,p))
    application_lens.sample(1.0-p)


func _cancel_expansion() -> void:
    _reset_app_lens()
    transition_epoch+=1
    if expansion_tween!=null and expansion_tween.is_valid(): expansion_tween.kill()
    expansion_tween=null;expanding_id=-1;transition_mode="";transition_rect=Rect2()
    _sync_application_surface()
    if is_inside_tree(): _queue_view_layout()
func _focus_opened_terminal(id:int) -> void:
    # Only an explicit activation can move the input lease. Restoring a saved
    # task, changing focus during the animation, or rotating may not steal it.
    if not _foreground_available() or quitting or not deployment.is_empty() or not chrome_panel.is_empty() or session.mode!=Model.FULLSCREEN or session.focused!=id or not _view_live(id):return
    var terminal:Control=views[id].terminal_view
    if not _node_live(terminal) or not terminal.is_visible_in_tree() or _has_visible_popup(get_tree().root):return
    var current:=get_viewport().gui_get_focus_owner()
    if current!=null and current!=terminal.input_field and current.is_visible_in_tree():return
    terminal.focus_input()
    _sync_text_input()
func _animate_expand(id: int,from: Rect2,target_mode: String = Model.FULLSCREEN,focus_terminal:bool=false,from_home:bool=false,tile_source:bool=true) -> void:
    _cancel_expansion()
    if not _window_ui_live() or not _view_live(id) or not from.has_area() or session.mode!=target_mode or target_mode not in [Model.FULLSCREEN,Model.TILING]: return
    var view: Control=views[id];var final:=_window_rect(id)
    if not final.has_area(): return
    if preferences.reduce_motion:
        view.scale=Vector2.ONE;view.position=final.position-windows_layer.position;_sync_application_surface()
        if focus_terminal:_focus_opened_terminal(id)
        return
    expanding_id=id;transition_mode=target_mode;transition_rect=final
    _sync_application_surface()
    var epoch:=transition_epoch
    # Native controls can impose a minimum larger than the requested rectangle.
    # Start from the size the Control accepted, so the transition cannot enlarge
    # the previous window while it is supposed to shrink into the workspace.
    view.size=final.size
    expansion_tween=create_tween().set_speed_scale(PhoneMotion.speed(preferences) if handheld_ui else 1.0)
    if from_home:
        _prepare_app_lens(id,from,true)
        _sync_application_surface()
        _sample_open(0.0,id,epoch,tile_source)
        expansion_tween.tween_method(_sample_open.bind(id,epoch,tile_source),0.0,1.0,.34)
    else:
        view.position=from.position-windows_layer.position;view.scale=from.size/view.size
        var duration:=.29
        expansion_tween.set_parallel(true)
        expansion_tween.tween_property(view,"position",final.position-windows_layer.position,duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
        expansion_tween.tween_property(view,"scale",Vector2.ONE,duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
    expansion_tween.finished.connect(func():
        if transition_epoch==epoch:
            _reset_app_lens()
            expanding_id=-1;expansion_tween=null;transition_mode="";transition_rect=Rect2();_sync_application_surface();_queue_view_layout()
            if focus_terminal:_focus_opened_terminal(id))
func _stop_workspace_flight() -> void:
    if workspace_flight==null:return
    if workspace_flight.is_valid():workspace_flight.kill()
    workspace_flight=null

func _locate_workspace(reverse:bool=false) -> void:
    if not _window_ui_live() or not _foreground_available() or session.mode!=Model.TILING or quitting:return
    if not chrome_panel.is_empty() or not chrome_preview.is_empty() or not deployment.is_empty() or scene_owned:return
    if workspace_presentation.active() and not workspace_presentation.returning():return
    var ids:=session.windows.keys()
    if ids.is_empty() or not ids.has(session.focused):return
    var step:=-1 if reverse else 1
    var id:int=ids[posmod(ids.find(session.focused)+step,ids.size())]
    if not _view_live(id):return
    _stop_workspace_flight()
    _cancel_expansion()
    _cancel_workspace_preview()
    if not session.focus(id) or not _view_live(id):return
    if _parked_window(id):_resume_parked(id)
    if session.mode!=Model.TILING or session.focused!=id or not _view_live(id):return
    var target:Vector2=session.windows[id].position
    var distance:=(target-session.camera_offset)/session.display_area().size.max(Vector2.ONE)
    # Skip the flight across distant islands. A rapid sweep of many clients
    # would be disorienting and would force every intermediate surface to draw.
    if preferences.reduce_motion or distance.length()>2.75 or distance.length()<.03:
        _workspace_flight_step(target,id)
        return
    workspace_flight=create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
    workspace_flight.tween_method(_workspace_flight_step.bind(id),session.camera_offset,target,.24)
    workspace_flight.finished.connect(func():workspace_flight=null,CONNECT_ONE_SHOT)

func _workspace_flight_step(point:Vector2,id:int) -> void:
    if not _foreground_available() or session.mode!=Model.TILING or session.focused!=id or not _view_live(id):return
    _move_workspace("canvas_pan",-1,session.camera_offset-point)

func _enter_tiling() -> void:
    var id:=session.focused
    if not _window_ui_live() or not _view_live(id): return
    var from: Rect2=workspace_handoff if workspace_handoff.has_area() else (views[id].get_global_rect() if _view_live(id) else Rect2())
    _cancel_expansion()
    if session.enter_tiling(): _animate_expand(id,from,Model.TILING)
func _fullscreen(id: int) -> void:
    if not _window_ui_live() or not session.windows.has(id): return
    var resume_home:=session.mode==Model.HOME
    if resume_home:_leave_home_navigation()
    var from: Rect2=views[id].get_global_rect() if _view_live(id) else Rect2()
    if resume_home:from=clock_button.get_global_rect()
    _cancel_expansion()
    if session.fullscreen(id):
        if _parked_window(id): _resume_parked(id)
        _animate_expand(id,from,Model.FULLSCREEN,false,resume_home,false)
func _remove_view(id: int) -> void:
    if is_instance_valid(overview): overview.forget(id)
    if not views.has(id): return
    var target: Variant=views[id];views.erase(id)
    if not is_instance_valid(target): return
    _capture_retired_documents(target)
    _retire_view_data_requests(id,target)
    if is_instance_valid(target): _cancel_retired_application(id,target)
    if is_instance_valid(target):
        _hide_owned_popups(target)
        target.queue_free()
    if not deployment.is_empty() and deployment.id==id: _cancel_deployment()
func _preference_changed(key: String,value,field_wall:="veil") -> void:
    if not _foreground_available() or quitting or not _ui_live():
        if key in ["glass_transparency","glass_blur","glass_tint"]: _sync_glass_controls()
        return
    var changes:={key:value}
    if key=="veil_qubits":
        # Apply preview selection and width together. A drag cannot write
        # either field. The codec rejects invalid counts before any selection.
        if not DynamicWallpaper.Field.available() or not DynamicWallpaper.is_field(field_wall):return
        changes["wallpaper"]=field_wall
    var encoded:=PreferencesCodec.update_known(preference_document,changes)
    if not encoded.ok:
        if key in ["glass_transparency","glass_blur","glass_tint"]: _sync_glass_controls()
        return
    var sky_only:bool=changes.has("wallpaper") and not wallpaper.kind.begins_with("photo:") and not str(changes.wallpaper).begins_with("photo:")
    if changes.has("wallpaper") and not wallpaper.select(changes.wallpaper,encoded.preferences.get("veil_qubits",DynamicWallpaper.Field.MIN_QUBITS)):
        _message("壁纸无法打开，请选择另一张图片。");return
    preference_document=encoded.document
    preferences.merge(encoded.preferences,true)
    if key in ["locale","reduce_motion"]:_discard_first_layouts()
    pref_dirty=true
    if key=="display_size":_resize()
    if key=="home_tile_sizes":
        home_tile_spans=HomeTileDefaults.spans(preferences)
        _resize()
    if key in ["glass_transparency","glass_blur","glass_tint"]:
        _apply_glass_style();_sync_glass_controls()
        if key=="glass_tint": _layout_home_semantics()
    elif sky_only:
        # Both the bright Aether Veil skies and field grain affect glass contrast.
        _apply_glass_style()
        _layout_home_semantics()
        _light_home(wallpaper.illumination)
        _sync_application_surface()
        _queue_system_chrome_refresh()
    elif key in ["animation_speed","tap_sound"]:
        # Transition consumers sample the preference on entry. Do not
        # reconfigure the desktop, keyboard or live app surfaces here.
        _queue_system_chrome_refresh()
    else:
        _apply_preferences()
    if not key in ["glass_transparency","glass_blur","glass_tint"]:
        for view in _live_views():
            if view.app_id=="settings": view.sync_settings(preferences)
    if key=="screen_idle_seconds":
        screen_power.set_idle_seconds(int(preferences.screen_idle_seconds))
    if key in ["screen_idle_seconds","locale"]: _sync_screen_power_controls()
    if pref_restore_failed:
        _message("设置原文件无法读取；本次修改暂存到内存，原文件保留。")
        return
    if key in ["glass_transparency","glass_blur","glass_tint"]:
        # Native sliders and the color picker stream preview values. Rendering
        # stays immediate; a short quiet period commits only the latest value.
        pref_save_deadline_ms=Time.get_ticks_msec()+LIVE_PREFERENCE_DELAY_MS
    else:
        _flush_pending_preferences()

func _flush_pending_preferences(report_failure: bool=true) -> bool:
    pref_save_deadline_ms=-1
    if not pref_dirty: return true
    if pref_restore_failed:
        if report_failure: _message("设置原文件无法读取，请先在设置中保存原文件副本并恢复写入。")
        return false
    var written:=_write_preferences()
    if not written.ok and report_failure: _message("设置尚未保存：资料已改变或存储暂不可用。")
    return written.ok
func _screen_power_changed() -> void:
    if not _ui_live(): return
    if screen_power.is_screen_off():
        _retire_side()
        if is_instance_valid(lock_screen):_lock("lock")
        _cancel_input("screen_off")
        _hide_owned_popups(self)
    if not _locked():
        _sync_notice_lock()
        performance_feed.reconsider()
    _sync_screen_power_controls()
func _sync_screen_power_controls() -> void:
    for view in _live_views():
        if view.has_method("sync_screen_power_controls"): view.sync_screen_power_controls(preferences)
func _sync_glass_controls() -> void:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return
    for view in _live_views():
        if view.has_method("sync_glass_controls"): view.sync_glass_controls(preferences)
func _store_preferences(encoded_text:String) -> Dictionary:
    # Layout transactions commit their proposed grid before changing the live
    # UI. Regular settings retain an unsaved preview. Both use the same CAS.
    return Store.write_text(pref_path,encoded_text,PreferencesCodec.MAX_BYTES,pref_fingerprint)

func _write_preferences() -> Dictionary:
    pref_save_deadline_ms=-1
    var changes:=preferences.duplicate(true)
    # Language is a version-2 preference only after an explicit language
    # change. A routine save must preserve legacy v1's inert locale metadata.
    if int(preference_document.get("version",1))==1: changes.erase("locale")
    var encoded:=PreferencesCodec.update_known(preference_document,changes)
    if not encoded.ok:
        pref_save_error=encoded.error
        return {"ok":false,"error":encoded.error,"fingerprint":pref_fingerprint}
    preference_document=encoded.document
    var result:=_store_preferences(encoded.text)
    pref_save_error=result.error
    if result.error==OK: pref_fingerprint=result.fingerprint;pref_dirty=false
    return {"ok":result.error==OK,"error":result.error,"fingerprint":result.fingerprint}
func _load_preferences() -> void:
    var read:=Store.read_text(pref_path,PreferencesCodec.MAX_BYTES)
    if not read.ok:
        pref_recovery_fingerprint=read.fingerprint if not read.fingerprint.is_empty() else Recovery.raw_fingerprint(pref_path).fingerprint
        pref_restore_failed=true;return
    pref_fingerprint=read.fingerprint
    pref_recovery_fingerprint=read.fingerprint
    if not read.exists: return
    var decoded:=PreferencesCodec.decode(read.text)
    if not decoded.ok: pref_restore_failed=true;return
    preference_document=decoded.document
    preferences.assign(decoded.preferences)
    if handheld_ui and not preference_document.preferences.has("dark"):
        preferences["dark"]=true
        preference_document.preferences["dark"]=true
    home_tile_spans=HomeTileDefaults.spans(preferences)
func storage_status() -> Array:
    var entries: Array=[]
    if session.restore_failed or not session.persisted:
        entries.append({"key":"layout","label":"窗口布局","problem":"原文件无法读取" if session.restore_failed else "尚未保存"})
    if pref_restore_failed or pref_save_error!=OK:
        entries.append({"key":"settings","label":"显示设置","problem":"原文件无法读取" if pref_restore_failed else "尚未保存"})
    for id in views:
        if not _view_live(id): continue
        var view: Control=views[id]
        if _node_live(view.editor) and (view.note_load_failed or view.save_error!=OK):
            entries.append({"key":"notes:%d" % id,"label":"笔记","problem":"原文件无法读取" if view.note_load_failed else "尚未保存"})
        if _node_live(view.compose) and (view.draft_load_failed or view.draft_save_error!=OK):
            entries.append({"key":"draft:%d" % id,"label":"聊天草稿","problem":"原文件无法读取" if view.draft_load_failed else "尚未保存"})
    for key in retired_documents:
        var document: Dictionary=retired_documents[key]
        entries.append({"key":key,"label":{"notes":"已关闭界面的笔记","file":"已关闭界面的文档","draft":"已关闭界面的聊天草稿"}.get(document.kind,"本机资料"),"problem":"当前内容仍在内存中，尚未保存"})
    return entries
func repair_storage(key: String) -> Dictionary:
    var entry: Dictionary={}
    for candidate in storage_status():
        if candidate.key==key: entry=candidate;break
    var denied:={"ok":false,"error":ERR_INVALID_PARAMETER,"backup":"","preserved_lock":""}
    if entry.is_empty(): return denied
    if retired_documents.has(key):
        var document: Dictionary=retired_documents[key]
        if document.get("recovery_only",false):
            # Recover unencodable titles / oversized editor contents as an
            # independent plain-text copy. Leave the stored record untouched.
            var dest:="user://recovered-"+Crypto.new().generate_random_bytes(12).hex_encode()+".txt"
            var written:=Store.write_text(dest,document.text,1048576,Store.MISSING)
            if written.error==OK:
                retired_documents.erase(key)
                _message("文档已另存为 "+dest.get_file())
                for item in _live_views():
                    if item.app_id=="settings": item.refresh_recovery()
                    if item.app_id=="files": item.refresh_local_files()
            else: _message("无法恢复文档，内容仍保留在内存中。")
            return {"ok":written.error==OK,"backup":dest if written.error==OK else "","preserved_lock":"","error":written.error}
        # This explicit preserve-and-recover action reviews the current raw
        # file, not the obsolete baseline which caused the save conflict.
        # Recovery locks, preserves and rechecks that snapshot; the following
        # write still uses its returned fingerprint as the CAS condition.
        var recovered:=Recovery.repair_request(document.path)
        if recovered.ok:
            var written:=Store.write_text(document.path,document.text,document.maximum,recovered.fingerprint)
            recovered.error=written.error;recovered.ok=written.error==OK
            if recovered.ok: retired_documents.erase(key)
            else:
                document.fingerprint=recovered.fingerprint;document.load_failed=false
        _message("原文件副本已保留，已保存关闭界面的内容。" if recovered.ok else "恢复未完成，关闭界面的内容仍保留在内存中。")
        for item in _live_views():
            if item.app_id=="settings": item.refresh_recovery()
        return recovered
    var path: String
    var view: Control
    if key=="layout":
        path=session.storage_path
    elif key=="settings":
        path=pref_path
    else:
        var id:=key.get_slice(":",1).to_int()
        if not _view_live(id): return denied
        view=views[id]
        if key.begins_with("notes:"):
            path=view.note_path
        elif key.begins_with("draft:"):
            path=view.draft_path
        else: return denied
    # The GUI action authorizes backing up the file which exists now, including
    # externally changed/corrupt bytes. No conflict is auto-resolved, and neither
    # the backup identity check nor the final atomic CAS write is bypassed.
    var result:=Recovery.repair_request(path)
    if result.ok:
        if key=="layout":
            session.storage_fingerprint=result.fingerprint;session.restore_failed=false
            result.error=session.save();result.ok=result.error==OK
        elif key=="settings":
            pref_fingerprint=result.fingerprint;pref_restore_failed=false
            var written:=_write_preferences()
            result.error=written.error;result.ok=written.ok
        elif key.begins_with("notes:"):
            view.note_fingerprint=result.fingerprint;view.note_load_failed=false;view.dirty=true
            result.ok=view.flush();result.error=view.save_error
        else:
            view.draft_fingerprint=result.fingerprint;view.draft_load_failed=false;view.draft_dirty=true
            result.ok=view._flush_draft();result.error=view.draft_save_error
    _message("原文件副本已保留，当前内容已保存。" if result.ok else "恢复未完成，原文件与当前内容保留。")
    for item in _live_views():
        if item.app_id=="settings": item.refresh_recovery()
    return result
func _apply_glass_style() -> void:
    var plate:Texture2D
    if wallpaper!=null and DynamicWallpaper.simulated(wallpaper.kind):
        plate=DynamicWallpaper.ArtGrain.texture()
    for tile in tiles:
        tile.set_wallpaper_contrast(wallpaper!=null and wallpaper.protect_tile_ink(),wallpaper!=null and wallpaper.light_photo,plate)
        tile.set_glass_tint(preferences.glass_tint)
        tile.set_glass_preferences(preferences.glass_transparency,preferences.glass_blur)
        tile.set_motion_preference(preferences.reduce_motion)
        tile.set_quality("reduced" if preferences.reduce_transparency else preferences.quality,preferences.dark)

func _light_home(sample: float) -> void:
    if not _node_live(home_navigation) or not home_navigation.is_visible_in_tree() or preferences.reduce_transparency: return
    if library_open and page_motion.is_empty(): return
    var wave:=PhoneMotion.home_wave(sample/DynamicWallpaper.SPEED,preferences.reduce_motion)
    home_navigation.illuminate(.5+wave)
    if preferences.quality!="high" or not is_instance_valid(camera): return
    # All glyphs stay optically flat. A soft reflection rolls across contiguous
    # lenses in screen space, including their shared edges.
    var width:=maxf(.001,home_world_width)
    for tile in tiles:
        if not tile.visible: continue
        var x: float=tile.position.x/width+.5
        if x < -.6 or x > 1.6: continue
        tile.set_illumination(wave)

func _apply_preferences() -> void:
    if TranslationServer.get_locale()!=preferences.get("locale","zh_CN") or Localization._catalogues.is_empty():
        Localization.activate(preferences.get("locale","zh_CN"))
        # The searchable index and drawn tile faces bypass Control's built-in
        # translation notification. Rebuild only these on a language change.
        if _node_live(home_navigation): _pinned_entries()
        for button in home_semantic_buttons:
            if _node_live(button): button.get_node("Face").queue_redraw()
    if wallpaper!=null and not wallpaper.select(preferences.get("wallpaper","silk"),preferences.get("veil_qubits",DynamicWallpaper.Field.MIN_QUBITS)):
        wallpaper.select("silk")
    # Only a light/dark change replaces the Theme; glass sliders do not rebuild
    # native controls or introduce another preference/persistence format.
    _apply_gui_metrics(float(display_geometry.get("dp_scale",1.0)))
    var next_keyboard_mode: String=preferences.get("keyboard_mode","local")
    if applied_keyboard_mode!=next_keyboard_mode:
        applied_keyboard_mode=next_keyboard_mode;keyboard_dismissed_epoch=-1
        _cancel_input("keyboard_mode_changed")
        if next_keyboard_mode=="local" and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): DisplayServer.virtual_keyboard_hide()
    for view in _live_views(): _set_native_keyboard_policy(view)
    _refresh_touch_keyboard()
    if _node_live(hint):
        hint.add_theme_color_override("font_color",Color("dcebf2"))
    _apply_acrylic_surfaces()
    if preferences.reduce_motion and deployment.is_empty(): home_velocity=0.0
    _apply_glass_style()
    if wallpaper!=null: _light_home(wallpaper.illumination)
    _layout_home_semantics()
    _layout_home_navigation()
    _sync_glass_controls()
    if scene_displayed: _layout_computer_scene()
func attach_computer_scene(binding: Dictionary) -> bool:
    # Explicit trusted local adapter boundary. No discovery or transport here.
    if not _foreground_available() or computer_scene.role!="offline": return false
    if not computer_scene.attach_authority(binding): return false
    session.return_home();_computer_scene_changed();return true
func detach_computer_scene() -> void:
    computer_scene.detach("local_return")
    _computer_scene_changed()
func _computer_scene_changed() -> void:
    if shutting_down or scene_syncing or not is_instance_valid(scene_presentation) or ui==null: return
    scene_syncing=true
    if computer_scene.role=="client" and not deployment.is_empty(): _cancel_deployment()
    var state: Dictionary=scene_presentation.snapshot()
    var previous:=scene_displayed
    scene_owned=bool(state.view_owned)
    if home_editing and (scene_owned or computer_scene.role=="client"): _set_home_editing(false)
    scene_displayed=scene_owned and state.status=="confirmed_view" and session.mode==Model.HOME and not backgrounded
    scene_presentation.visible=scene_displayed
    home_contents.visible=session.mode==Model.HOME and computer_scene.role!="client"
    stage_floor.visible=false
    scene_return.visible=computer_scene.role=="client" and session.mode==Model.HOME and not backgrounded
    scene_notice.visible=scene_return.visible and not scene_displayed
    if session.mode==Model.HOME:
        mode_label.text="电脑场景" if scene_displayed else ("连接中" if computer_scene.role=="client" else "Plyra")
        hint.visible=false
        _present_navigation()
        _refresh_status_title()
    if previous and not scene_displayed:
        environment.background_mode=Environment.BG_SKY
        _repack_home(session.display_area())
    _layout_computer_scene()
    if previous!=scene_displayed: _cancel_input("computer_scene_changed")
    _configure_router()
    scene_syncing=false
func _layout_computer_scene() -> void:
    if scene_notice!=null:
        var area:=session.display_area();scene_notice.position=Vector2(area.position.x,area.get_center().y-16);scene_notice.size=Vector2(area.size.x,32)
    if not scene_displayed or not is_instance_valid(scene_presentation): return
    var state: Dictionary=scene_presentation.snapshot()
    var bounds: Variant=state.fit.get("presented_bounds")
    if not bounds is AABB: return
    var fit:=SceneCameraFit.compute(bounds,session.viewport_size,session.display_area())
    if fit.is_empty(): return
    camera.size=fit.size;camera.near=fit.near;camera.far=fit.far;camera.position=fit.position;camera.look_at(fit.target)
    environment.background_mode=Environment.BG_COLOR;environment.background_color=state.fit.background
func _notice_protected(node: Variant,mask: Rect2,result: Array) -> void:
    if not _node_live(node) or result.size()>=NoticeLayout.MAX_PROTECTED: return
    if node is Control and node.is_visible_in_tree() and (node is BaseButton or node is LineEdit or node is TextEdit or node is ItemList or node is ScrollBar):
        var rect: Rect2=node.get_global_rect().intersection(mask)
        if rect.has_area(): result.append(rect)
    for child in node.get_children(): _notice_protected(child,mask,result)
func _queue_notice_layout() -> void:
    if not _ui_live() or not is_instance_valid(notice) or not notice.visible or notice_layout_queued: return
    notice_layout_queued=true;call_deferred("_layout_notice")
func _layout_notice() -> void:
    notice_layout_queued=false
    if not _ui_live() or not is_instance_valid(notice) or not notice.visible: return
    var area:=session.display_area()
    var protected: Array=[]
    _notice_protected(windows_layer,area,protected)
    for view in _live_views():
        if is_instance_valid(view) and view.visible and is_instance_valid(view.title_bar) and view.title_bar.visible:
            var chrome: Rect2=view.title_bar.get_global_rect().intersection(area)
            if chrome.has_area(): protected.append(chrome)
    if is_instance_valid(candidate_strip) and candidate_strip.visible: protected.append(candidate_strip.get_global_rect())
    if is_instance_valid(touch_keyboard) and touch_keyboard.visible: protected.append(touch_keyboard.occupied_rect())
    elif display_geometry.get("keyboard_visible",false): protected.append(display_geometry.get("keyboard_rect",Rect2()))
    if is_instance_valid(scene_return) and scene_return.visible: protected.append(scene_return.get_global_rect())
    var status:=status_bar.get_global_rect()
    var dp:=float(display_geometry.get("dp_scale",1.0))
    var font:=notice.get_theme_font("font")
    var font_size:=notice.get_theme_font_size("font_size")
    var signature: Array=[area,status,protected,notice.text,font.get_instance_id(),font_size,dp,banner_id,preferences.dark,preferences.reduce_motion,preferences.reduce_transparency]
    if signature==notice_layout_signature: return
    notice_layout_signature=signature.duplicate(true)
    var width:=maxf(1,area.size.x-24*dp)
    var measured:=font.get_multiline_string_size(notice.text,HORIZONTAL_ALIGNMENT_LEFT,maxf(1,width-24*dp),font_size,-1,TextServer.BREAK_MANDATORY|TextServer.BREAK_WORD_BOUND|TextServer.BREAK_ADAPTIVE)
    var height:=74*dp if banner_id>0 else maxf(64*dp,ceilf(measured.y)+20*dp)
    notice_layout_state=NoticeLayout.choose(area,status,Vector2(width,height),protected,dp)
    if not notice_layout_state.valid: notice_panel.visible=false;return
    var rect: Rect2=notice_layout_state.rect
    var compact: bool=notice_layout_state.mode=="status"
    notice_panel.position=rect.position;notice_panel.size=rect.size;notice_panel.visible=true
    # Compact notices use the full band height. At enlarged fonts the native
    # fallback line can be taller than height minus two vertical paddings;
    # Label would then render zero lines despite a visible enclosing panel.
    var padding:=(Vector2(8,0) if compact else Vector2(12,10))*dp
    notice.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
    notice.position=padding;notice.custom_maximum_size=(rect.size-padding*2).max(Vector2.ONE);notice.size=notice.custom_maximum_size
    notice.autowrap_mode=TextServer.AUTOWRAP_OFF if compact else TextServer.AUTOWRAP_WORD_SMART
    notice.max_lines_visible=1 if compact else -1
    notice.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS if compact else TextServer.OVERRUN_NO_TRIMMING
    notice.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    var style:=notice_panel.get_theme_stylebox("panel") as StyleBoxFlat
    style.shadow_size=0 if compact else GuiMetrics.px(8,dp)
    var radius:=StartVisualTokens.ROW_RADIUS if compact or banner_id<=0 else StartVisualTokens.WINDOW_RADIUS
    style.set_corner_radius_all(roundi(radius*dp))
    Acrylic.configure(notice_panel,preferences.dark,preferences.reduce_transparency,radius,dp)
    notice.add_theme_color_override("font_color",Color("f1f2fa") if preferences.dark else Color("191b23"))
    if banner_id>0:
        notice_banner.position=Vector2.ZERO
        notice_banner.size=rect.size
        notice_banner.layout(dp,preferences.dark,compact,preferences.reduce_motion)
func _hide_linux_banner(include_local:bool=false) -> void:
    if banner_id<=0 and not include_local:return
    banner_id=0
    notice_epoch+=1
    if _node_live(notice) and _node_live(notice_panel):
        notice.hide();notice_panel.hide()
        notice.text="";notice.tooltip_text=""
        notice_banner.reset()

func _linux_banner(id:int,caption:String) -> void:
    if _locked() or screen_power.is_screen_off() or not _foreground_available() or not _node_live(notice_panel) or not chrome_panel.is_empty():return
    if notice_panel.visible and banner_id==0:return
    for item in local_notices:
        if item.id==id and not item.redacted:
            notice_banner.bind(item)
            _show_banner(caption,id)
            break

func _message(text: String, source: String="Plyra") -> void:
    if _node_live(self) and _node_live(notice) and _node_live(notice_panel):
        post_local_notice(source,text)
        _show_banner(text,0)

func _show_banner(text:String,id:int) -> void:
    if _locked() or screen_power.is_screen_off() or platform_session.snapshot().get("locked",false):return
    if id==0 and banner_id>0:notice_banner.reset()
    banner_id=id
    notice_banner.hide()
    notice.self_modulate.a=0 if id>0 else 1
    notice_epoch+=1
    var epoch:=notice_epoch
    notice.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED if id>0 else AUTO_TRANSLATE_MODE_INHERIT
    notice.text=text;notice.tooltip_text=text;notice.visible=true;notice_panel.visible=true;notice_layout_signature.clear();_queue_notice_layout()
    var timer:=get_tree().create_timer(5);timer.timeout.connect(func():
        if _node_live(notice) and _node_live(notice_panel) and notice_epoch==epoch:
            if banner_id>0:_hide_linux_banner()
            else:notice.visible=false;notice_panel.visible=false)
func _window_focus_exited() -> void:
    # A real leave ends the initial map interval even when the touch-only
    # window never received keyboard focus. Do not retain a pending hold.
    if window_unfocused and not (window_focus_epoch==0 and handheld_ui and _native_wayland_touch_activation_available()):return
    geometry_activity_revision+=1
    window_unfocused=true
    window_focus_epoch+=1
    if is_node_ready() and _ui_live():
        if _locked():lock_screen.interrupt()
        _retire_side()
        _retire_window_contacts()
        # Revoke editing immediately. A PopupMenu may still be registering its
        # embedded Window here, so never hide or reparent it in this signal.
        if text_session.focused: text_session.end("window_focus")
        var owner:=get_viewport().gui_get_focus_owner()
        if owner is LineEdit or owner is TextEdit: _release_gui_editing()
        input_method.set_foreground(false)
        _sync_external_input_focus()
        if _ui_live(): call_deferred("_resolve_window_focus",window_focus_epoch)
func _retire_window_contacts() -> void:
    if window_input_retiring: return
    if is_instance_valid(tap_feedback):tap_feedback.reset()
    window_input_retiring=true
    _hide_back_hint();_hide_chrome_preview()
    _cancel_home_drag()
    if router!=null:
        router.cancel_all("window_focus")
        window_input_releases.append_array(router.take_gui_releases())
    # No compatibility mouse event is dispatched inside Window registration.
    # Fresh capture stays blocked until the old outside-release pair is drained.
    call_deferred("_complete_window_contact_retirement")
func _complete_window_contact_retirement() -> void:
    if not window_input_retiring: return
    var releases:=window_input_releases.duplicate()
    window_input_releases.clear()
    if _ui_live(): _push_gui_events(releases)
    window_input_retiring=false
    if not _ui_live(): return
    input_method.set_foreground(_foreground_available())
    _sync_external_input_focus()
func _window_focus_entered() -> void:
    geometry_activity_revision+=1
    window_focus_epoch+=1
    window_unfocused=false
    _sync_foreground_reasons()
    if is_node_ready() and _ui_live() and _foreground_available():
        input_method.set_foreground(true)
        _sync_external_input_focus()
func _window_has_native_focus(window: Window) -> bool:
    # Embedded Window.has_focus is cached GUI focus. Its native ancestor must
    # also be focused; an embedded popup cannot prove OS foreground by itself.
    var current:=window
    var seen: Array[int]=[]
    for _depth in range(16):
        if not _node_live(current) or not current.visible: return false
        var identity:=current.get_instance_id()
        if seen.has(identity): return false
        seen.append(identity)
        if not current.is_embedded(): return current.has_focus()
        var parent:=current.get_parent()
        if not _node_live(parent): return false
        current=parent.get_window()
    return false
func _resolve_window_focus(expected_epoch: int) -> void:
    if expected_epoch!=window_focus_epoch or not is_node_ready() or not _ui_live(): return
    var focused_window:=Window.get_focused_window()
    var own_popup: bool=_node_live(focused_window) and is_ancestor_of(focused_window) and focused_window.visible and focused_window.has_focus() and _window_has_native_focus(focused_window)
    window_unfocused=not (_window_has_native_focus(get_window()) or own_popup)
    _sync_foreground_reasons()
    if _foreground_available(): input_method.set_foreground(true)
    _sync_external_input_focus()
func _notification(what: int) -> void:
    if what==NOTIFICATION_OS_MEMORY_WARNING:
        _discard_first_layouts()
        return
    if what==NOTIFICATION_WM_GO_BACK_REQUEST:
        if is_node_ready(): _platform_back()
        return
    if what==NOTIFICATION_APPLICATION_PAUSED:
        if is_node_ready() and is_instance_valid(lock_screen) and lock_screen.pin.protected:_lock("lock")
        if not application_paused:
            foreground_activity_epoch+=1;geometry_activity_revision+=1
        application_paused=true
    elif what==NOTIFICATION_APPLICATION_RESUMED:
        if application_paused:
            foreground_activity_epoch+=1;geometry_activity_revision+=1
        application_paused=false
    elif what==NOTIFICATION_APPLICATION_FOCUS_OUT:
        if not application_unfocused:
            foreground_activity_epoch+=1;geometry_activity_revision+=1
        application_unfocused=true
    elif what==NOTIFICATION_APPLICATION_FOCUS_IN:
        if application_unfocused:
            foreground_activity_epoch+=1;geometry_activity_revision+=1
        application_unfocused=false
    else: return
    _sync_foreground_reasons()
func _sync_foreground_reasons() -> void:
    if not is_node_ready() or not _ui_live(): return
    _set_backgrounded(not _platform_session_available())
    performance_feed.reconsider()
func _set_backgrounded(value: bool) -> void:
    if foreground_transitioning:
        foreground_pending=value;return
    foreground_transitioning=true
    _apply_backgrounded(value)
    foreground_transitioning=false
    var pending: Variant=foreground_pending;foreground_pending=null
    if pending is bool and pending!=backgrounded and _ui_live(): _sync_foreground_reasons.call_deferred()
func _apply_backgrounded(value: bool) -> void:
    if not is_node_ready() or not _ui_live() or backgrounded==value: return
    geometry_activity_revision+=1
    if value:
        backgrounded=true;home_velocity=0
        _retire_side()
        if _locked():lock_screen.interrupt()
        notifications.set_active(false)
        data_access.detach("canceled");data_intents.clear()
        if scene_presentation!=null: scene_presentation.set_active(false)
        for tile in tiles: tile.set_process(false)
        _cancel_input("background")
        chrome_panel="";chrome_preview=""
        if _node_live(system_chrome): system_chrome.present("")
        # A window may start unfocused on macOS. There is no lost device
        # connection to report if this shell never had a status provider.
        if system_status.snapshot().status!="unavailable":system_status.detach("background")
        if not deployment.is_empty(): _cancel_deployment()
        else: _cancel_expansion()
        _hide_owned_popups(self)
        _release_gui_editing()
        keyboard_controller.set_active(false);keyboard_dispatcher.set_active(false)
        text_session.end("background")
        if touch_keyboard!=null: touch_keyboard.set_active(false)
        _merge_keyboard_geometry()
        input_method.set_foreground(false)
        chat_session.set_active(false)
        application_cleanup.set_active(false)
        application_host.set_active(false);computer_scene.set_active(false)
        for view in _live_views(): view.flush();view.set_process(false)
        _flush_pending_preferences(false)
        if not session.restore_failed: session.save()
        save_due=-1
    else:
        backgrounded=false;last_clock_minute=-1
        notifications.set_active(true)
        if pref_dirty and pref_save_error!=OK: _message("设置尚未保存：资料已改变或存储暂不可用。")
        if quitting: return
        data_reconnect_due=0
        _poll_data_provider(0)
        if not _platform_session_available() or not _ui_live() or quitting: foreground_pending=true;return
        for view in _live_views():
            view.set_process(true)
            if view.visible: view.refresh_local_files()
        chat_session.set_active(true) # Never reconnect or replay on resume.
        application_host.set_active(true);computer_scene.set_active(true)
        for id in views.keys():
            if _view_live(id) and _parked_window(id):views[id].set_external_message("窗口已暂停",true)
        application_cleanup.set_active(true)
        input_method.set_foreground(_foreground_available())
        if scene_presentation!=null: scene_presentation.set_active(true)
        _computer_scene_changed()
        system_reconnect_due=0
        _poll_system_provider(0.0)
func inject_application_backend(backend: RefCounted) -> bool:
    # Trusted local adapter injection. UI and network packets cannot provide code.
    return application_host.inject_backend(backend)
func inject_input_provider(provider: RefCounted) -> bool:
    return input_method.install_provider(provider,true)
func request_input_fragment(fragment: String) -> Dictionary:
    _sync_text_input()
    return input_method.request_fragment(fragment)
func _ensure_chat_reaper() -> void:
    var tree_root:=get_tree().root
    var existing: Variant=tree_root.get_meta("plyra_mobile_chat_reaper") if tree_root.has_meta("plyra_mobile_chat_reaper") else null
    if existing is Node and is_instance_valid(existing) and not existing.is_queued_for_deletion() and existing.get_script()==ChatReaper:
        chat_reaper=existing
    else:
        chat_reaper=ChatReaper.new();chat_reaper.name="PlyraChatRetirement"
        tree_root.add_child.call_deferred(chat_reaper)
        tree_root.set_meta("plyra_mobile_chat_reaper",chat_reaper)
    if not chat_reaper.quit_refused.is_connected(_chat_quit_refused): chat_reaper.quit_refused.connect(_chat_quit_refused)
func _keep_chat_owner(owner: RefCounted) -> void:
    if not is_instance_valid(chat_reaper): _ensure_chat_reaper()
    chat_reaper.adopt(owner)
func _release_gui_editing() -> void:
    _cancel_keyboard_engine_initialization()
    # A GUI press can focus an editor before the next TextSession sync. End
    # that native lease too, rather than only releasing the tracked editor.
    var owner:=get_viewport().gui_get_focus_owner()
    if (owner is LineEdit or owner is TextEdit) and owner.has_method("cancel_ime"):
        owner.cancel_ime()
    get_viewport().gui_release_focus()
func can_end_desktop() -> bool:
    if not _ui_live():return true
    var active:=linux_views.owns_applications()
    for view in _live_views():
        var panel:Control=view.terminal_view
        if is_instance_valid(panel) and is_instance_valid(panel.terminal) and (panel.terminal.running or panel.terminal.status=="starting"):
            active=true
            break
    if not active:return true
    if _foreground_available():
        var text:=Localization.text("请先保存工作，在后台概览中关闭 Linux 应用和终端，再退出 Plyra。" if handheld_ui else "请先保存工作，在通知与任务中关闭 Linux 应用和终端，再退出 Plyra。")
        _open_system_chrome("notifications")
        if chrome_panel=="notifications":
            post_local_notice("Plyra",text)
        else:_message(text)
    return false

func prepare_chat_quit() -> bool:
    if quitting: return false
    quitting=true
    data_access.detach("canceled");data_intents.clear();notifications.set_active(false)
    chat_session.set_active(false)
    for owner in chat_session.retirement_owners(): _keep_chat_owner(owner);owner.stop("quit")
    _cancel_input("quit")
    if not deployment.is_empty(): _cancel_deployment()
    else: _cancel_expansion()
    _hide_owned_popups(self)
    _release_gui_editing()
    keyboard_controller.set_active(false);keyboard_dispatcher.set_active(false)
    text_session.end("quit")
    if touch_keyboard!=null: touch_keyboard.set_active(false)
    input_method.set_foreground(false)
    application_cleanup.set_active(false)
    application_host.set_active(false);computer_scene.set_active(false)
    var saved:=true
    for view in views.values():
        if is_instance_valid(view) and not view.flush(): saved=false
    # A remounted native field can save and reconcile its exact retained
    # snapshot during this flush. Evaluate pending ownership afterwards.
    if not retired_documents.is_empty(): saved=false
    # A corrupt startup document may stay untouched if no logical edits were
    # made. Changed in-memory layout must be recovered before normal exit.
    if session.restore_failed:
        if session.snapshot()!=quit_layout_baseline: saved=false
    elif session.save()!=OK: saved=false
    if pref_dirty:
        if pref_restore_failed or not _write_preferences().ok: saved=false
    if saved: _message("正在停止连接并保存…")
    return saved
func _chat_quit_refused() -> void:
    if not is_inside_tree() or shutting_down or not quitting: return
    quitting=false
    notifications.set_active(not backgrounded)
    data_reconnect_due=0
    chat_session.set_active(not backgrounded)
    application_host.set_active(not backgrounded);computer_scene.set_active(not backgrounded)
    application_cleanup.set_active(not backgrounded)
    input_method.set_foreground(_foreground_available())
    if chat_reaper.last_refusal=="save_failed": _message("保存失败，已保留编辑内容和原文件。请在资料中处理后重试关闭。")
    else: _message("连接线程尚未退出，已保留应用。请稍后再次关闭。")
func _exit_tree() -> void:
    if get_tree().node_added.is_connected(_index_popup):get_tree().node_added.disconnect(_index_popup)
    phone_render_budget.release()
    idle_render_scheduler.release()
    _cancel_keyboard_engine_initialization()
    _cancel_workspace_preview("removed")
    shutting_down=true
    # Removal may bypass the ordinary quit request. Retain the same atomic
    # CAS write and failure state rather than losing a debounced final preview.
    if pref_dirty and not pref_restore_failed and not _flush_pending_preferences(false):
        push_warning("Plyra settings could not be saved during removal; original file retained.")
    platform_session.detach("shell_removed")
    linux_notices.stop()
    notifications.set_active(false);notification_handlers.clear()
    data_access.detach("canceled");data_intents.clear();data_provider_factory=Callable()
    frame_budget_handler=Callable()
    system_status.detach("canceled")
    keyboard_dispatcher.set_active(false)
    keyboard_controller.shutdown()
    if scene_presentation!=null: scene_presentation.detach()
    chat_session.set_active(false)
    for owner in chat_session.retirement_owners():
        if is_instance_valid(chat_reaper): chat_reaper.adopt(owner)
        owner.stop("shell_removed")
    application_cleanup.set_active(false)
    application_host.set_active(false);computer_scene.set_active(false)
    linux_views.shutdown()
    text_session.end("shutdown")
    input_method.set_foreground(false)
    for view in views.values():
        if is_instance_valid(view): view.flush()
    if isolation:
        for path in [session.storage_path,pref_path,"user://verification-notes-%d.txt" % OS.get_process_id(),"user://verification-chat-draft-%d.txt" % OS.get_process_id()]: DirAccess.remove_absolute(path)

# FVPROV1 322250 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiMjc0N2E2N2JhZTI2NmE5MTVlYWUyMTUzMzM5MzAyZWVkMDA1NDFkODkzYzJkOTU0YTBiMGYzYjJhNGQxNzJmIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6NDk6MTlaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3NoZWxsLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiYWM3NzAzYzNmODAxNDlmNzY2MDRjZGJhYjZmOWIwMjA1NDAzNjIxMDY4ODk3MWMxMTIxNjU1OWFiMDY5ODkzY2NkNmZhZjdlNmIxZTVlNDIyM2YzYzYwOTNjMTE5YzE1MDc2MjBmN2RjZGZmY2Q5OTI4MzUxYjgyMDk4YzAzMGQifV19XQ== FVPROV1-END

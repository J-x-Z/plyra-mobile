# SPDX-License-Identifier: GPL-3.0-only
extends "res://scripts/shell.gd"
## Opt-in desktop frontend. The mobile scene never instantiates these nodes.
const Space=preload("res://desktop/desktop_space.gd")
const Keys=preload("res://desktop/desktop_keys.gd")
const Bar=preload("res://desktop/desktop_bar.gd")
const Atlas=preload("res://desktop/desktop_overview.gd")
const DesktopGrid=preload("res://desktop/desktop_grid.gd")
const DesktopStatus=preload("res://desktop/desktop_status.gd")
var status:=DesktopStatus.new()
var _app_limit:=HomeTileDefaults.INITIAL_DESKTOP_APPS
var hub:Node
var connector:=""
var desk:=Space.new()
var keys:=Keys.new()
var strip:=Bar.new()
var atlas:=Atlas.new()
var empty_desk:=true
var return_mode:=Model.TILING
var _overview_from:=Model.TILING
var _overview_blank:=false
var _flight_goal:=Vector2.ZERO
var _pan_button:=0
var _drag_id:=-1
var _old_point:=Vector2.ZERO
var start_wave:=preload("res://desktop/start_wave.gd").new()
var _exit_dialog:ConfirmationDialog
var _measure_pending:=false
var _wheel_tile:=-1
var _wheel_last:=-1000
var _wheel_units:=0.
var _next_caption:=0
var _awaiting_artwork:=false
var hover:=preload("res://desktop/desktop_hover.gd").new()

func _ready() -> void:
    desktop_tiles=true
    desk.application_registry=registry
    session=desk
    keys.fallback=OS.get_environment("PLYRA_DESKTOP_F12")=="1"
    preferences.dark=true
    preferences.keyboard_mode="system"
    if DynamicWallpaper.Field.available():preferences.wallpaper="veil"
    preference_document.preferences=preferences.duplicate(true)
    super._ready()
    # Prepare only the fixed launch grid with the other desktop controls.
    # Device status stays lazy until the first reveal.
    system_chrome.prepare_shortcuts(preferences)
    if RenderingServer.get_current_rendering_method()=="mobile" and DisplayServer.get_name()!="headless" and (hub==null or connector==hub.root_name):
        phone_render_budget.prepare_materials(self,preferences.reduce_transparency)
    get_window().mouse_exited.connect(_pointer_left)
    if not desk.windows.is_empty():
        desk.show_workspace(desk.focused,not desk.resumed_canvas)
        if desk.resumed_canvas:desk.settle_camera(desk.camera_offset)
    desk.window_removed.connect(_desk_removed)
    _sync_desktop()
    if (hub!=null and hub.policy.managed) or "--plyra-arrival" in OS.get_cmdline_user_args():
        preload("res://desktop/desktop_arrival.gd").new().reveal(self)
    print("PLYRA_DESKTOP_READY arch=",Engine.get_architecture_name()," wallpaper=",wallpaper.kind," quantum=",DynamicWallpaper.Field.available())

func _pointer_left() -> void:
    hover.leave()

func _hold_catalogue_layout() -> bool:
    # An icon batch arriving just after login must not tear down an unfolding
    # grid. The registry still validates launches against the latest snapshot.
    # Rebuilding the grid calls _resize(), which dismisses the session
    # popup. Finish an open confirmation before applying the new layout.
    return start_wave.active() or (status.is_inside_tree() and status.flyout.visible) or super._hold_catalogue_layout()

func _rebuild_home_semantics() -> void:
    start_wave.finish()
    hover.clear()
    _next_caption=0
    super._rebuild_home_semantics()

func _layout_home_semantics(update_motion:bool=false) -> void:
    super._layout_home_semantics(update_motion)
    hover.invalidate()

func _process(delta:float) -> void:
    super._process(delta)
    if not _ui_live():return
    if hub!=null and hub.feedback.running and (not _foreground_available() or _locked() or quitting or screen_power.is_screen_off() or _side_open()):
        hub.feedback.release(get_window().get_window_id())
    if (empty_desk and desk.mode==Model.HOME and _next_caption<home_semantic_buttons.size()
            and not _locked() and not quitting and not screen_power.is_screen_off()):
        # Spread first-time caption measurement across idle frames. A Win
        # press never waits for this pass and reuses any completed measurements.
        var deadline:=Time.get_ticks_usec()+480
        while _next_caption<home_semantic_buttons.size() and Time.get_ticks_usec()<deadline:
            home_semantic_buttons[_next_caption].get_node("Face").prepare_caption()
            _next_caption+=1
    if start_wave.active():
        if preferences.reduce_motion or empty_desk or desk.mode!=Model.HOME or library_open or _locked() or not home_contents.visible or not page_motion.is_empty():
            start_wave.finish()
        else:
            start_wave.advance(camera,delta*PhoneMotion.speed(preferences))
            if start_wave.active():return
    var available:bool=(not empty_desk and desk.mode==Model.HOME and not library_open
        and not home_editing and not scene_owned and not folder_sheet.visible and not atlas.active
        and chrome_panel.is_empty() and deployment.is_empty() and page_motion.is_empty()
        and _foreground_available() and not _locked() and not _side_open() and not quitting
        and not screen_power.is_screen_off() and not _exit_dialog.visible and home_press_index<0
        and home_semantics.is_visible_in_tree() and router.contacts.is_empty()
        and home_display_rect.has_point(hover.position) and not _has_visible_popup(get_window()))
    hover.advance(tiles,home_semantic_buttons,available,preferences.reduce_motion,delta*PhoneMotion.speed(preferences))

func _sibling_backdrop() -> bool:
    if hub==null or connector.is_empty() or application_paused or application_unfocused or preferences.quality!="high":return false
    var w:=get_window()
    if not w.visible or w.mode==Window.MODE_MINIMIZED or preferences.reduce_motion:return false
    return hub.sibling_focused(connector)

func _field_shaders() -> Dictionary:
    if preferences.get("quality","high")=="low":return {}
    return {"veil":preload("res://desktop/veil_native.gdshader"),"ink":preload("res://desktop/ink_native.gdshader")}

func _build_interface() -> void:
    super._build_interface()
    atlas.install(windows_layer,desk)
    atlas.bar.command.connect(_overview_tool)
    atlas.landed.connect(_land_map)
    workspace_locator.pressed.disconnect(_locate_workspace)
    workspace_locator.pressed.connect(_show_running_windows)
    var row:=status_bar.get_child(0) as HBoxContainer
    strip.attach(row)
    strip.command.connect(desktop_command)
    status.attach(row,self,hub.host if hub!=null else DesktopStatus.Host.new())
    system_chrome.desktop_mode=true
    system_chrome.desktop_time_requested.connect(status.show_calendar)
    system_chrome.desktop_standby_requested.connect(status.show_standby)
    mode_label.size_flags_horizontal=Control.SIZE_SHRINK_CENTER
    _exit_dialog=ConfirmationDialog.new()
    _exit_dialog.title="Plyra Mobile"
    _exit_dialog.exclusive=true
    _exit_dialog.confirmed.connect(func():chat_reaper.request_quit())
    ui.add_child(_exit_dialog)

func _desk_removed(_id:int) -> void:
    if desk.windows.is_empty() and desk.mode!=Model.HOME:
        empty_desk=true
        if atlas.active:atlas.leave()

func _refresh_status_title() -> void:
    super._refresh_status_title()
    if status.is_inside_tree():status.sync()
    if _node_live(clock_label) and empty_desk and desk.mode==Model.HOME:
        var time:=Time.get_datetime_dict_from_system()
        clock_label.text="%02d:%02d"%[time.hour,time.minute]

func _resize() -> void:
    if not _window_ui_live():return
    if start_wave.active() and get_viewport().get_visible_rect().size!=session.viewport_size:start_wave.finish()
    _cancel_pointer()
    if status.is_inside_tree() and status.flyout.visible:status.flyout.hide()
    super._resize()
    desk.unit=float(display_geometry.get("dp_scale",1.0))
    atlas.layout()
    _sync_desktop()
    var count:int=DesktopGrid.plan(desk.display_area().size,desk.unit).apps
    if count!=_app_limit:
        _app_limit=count
        if linux_views.index.complete and not preferences.has("home_tile_positions"):_queue_catalogue_refresh()

func _refresh_catalogue() -> void:
    super._refresh_catalogue()
    # The registry can be unchanged when the final icon arrives.
    if _awaiting_artwork and linux_views.artwork_complete and not catalogue_waiting and _window_ui_live():
        _repack_home(session.display_area())
        for view in _live_views():
            if view.app_id=="settings":view.sync_settings(preferences)

func _configure_home_grid(entries:Array, usable:Rect2, dp:float, anchors:Dictionary, preferred:int) -> bool:
    _awaiting_artwork=false
    if preferences.has("home_tile_positions") or not preferences.get("home_tile_sizes",{}).is_empty():
        return super._configure_home_grid(entries,usable,dp,anchors,preferred)
    _awaiting_artwork=linux_views.index.complete and not linux_views.artwork_complete
    var base:=HomeTileDefaults.spans(preferences)
    var layout:=DesktopGrid.compose(tiles,linux_views.icons) if not _awaiting_artwork else {}
    if not layout.is_empty() and not layout.sizes.is_empty():
        for item in entries:item.span=layout.sizes.get(item.key,base.get(item.key,2))
        var placed:=DesktopGrid.arrange(entries,layout,usable,dp,anchors,preferred)
        if not placed.is_empty() and home_grid.configure(entries,usable,dp,placed,false,preferred):
            home_tile_spans=base.merged(layout.sizes,true)
            return true
    home_tile_spans=base
    for item in entries:item.span=base.get(item.key,2)
    return super._configure_home_grid(entries,usable,dp,anchors,preferred)

func _home_app_limit() -> int:
    # Preserve launch slots for search results beyond the first catalogue.
    # A wide automatic layout must not force the user to unpin an app first.
    var cap:=DesktopGrid.Contract.MAX_CATALOG
    if linux_views.index.total>cap:cap-=LinuxViews.MAX_CONNECTIONS
    return mini(cap,_app_limit)

func _home_rows(usable:Rect2,dp:float,preferred:int) -> int:
    if usable.size.x<620*dp or usable.size.y<340*dp:return preferred
    return DesktopGrid.rows(usable.size.y/dp)

func _adapt_display_geometry(geometry:Dictionary) -> void:
    # Publish the desktop crop before the keyboard and library observe it.
    # Mutating it after that point alternates two signatures every poll.
    var safe:Rect2=geometry.system_safe_rect
    var area:Rect2=geometry.content_rect
    area.end=Vector2(area.end.x,safe.end.y)
    geometry.content_rect=area
    if not geometry.keyboard_visible:geometry.available_rect=area
    geometry.gesture_rect=Rect2()
    geometry.gesture_enabled=false
    desk.unit=float(geometry.dp_scale)

func _session_changed() -> void:
    if _workspace_geometry_only():
        super._session_changed()
        return
    if session.mode==Model.HOME and session.windows.is_empty() and desk.launch_pending<0 and not library_open and atlas.active:
        atlas.leave()
        empty_desk=true
    super._session_changed()
    if not _window_ui_live():return
    if atlas.active and not desk.windows.has(atlas.selected):
        if desk.windows.is_empty():atlas.leave()
        else:atlas.select(desk.focused)
    _sync_desktop()

func _present_navigation() -> void:
    super._present_navigation()
    if not _node_live(home_navigation):return
    if empty_desk and session.mode==Model.HOME:
        home_contents.hide()
        home_semantics.hide()
        home_navigation.hide()

func _sync_desktop() -> void:
    if not strip.is_inside_tree() or display_geometry.is_empty():return
    if desk.mode!=Model.HOME:empty_desk=desk.windows.is_empty()
    if desk.mode==Model.HOME and empty_desk:
        home_contents.hide()
        home_semantics.hide()
        home_navigation.hide()
        _refresh_status_title()
    mode_label.visible=desk.mode==Model.TILING and desk.viewport_size.x>=1150*desk.unit and desk.windows.size()>1
    mode_label.custom_minimum_size.x=132*desk.unit if mode_label.visible else 0
    if workspace_locator.visible:
        workspace_locator.tooltip_text="Overview  Super+Tab" if preferences.locale.begins_with("en") else "窗口概览  Super+Tab"
        workspace_locator.accessibility_name=workspace_locator.tooltip_text
    strip.refresh(desk,preferences,desk.unit,_light_foreground_needed(),atlas.active,empty_desk,library_open,linux_views.icons)
    status.sync()

func _linux_icon_ready(key:String,texture:Texture2D) -> void:
    super._linux_icon_ready(key,texture)
    if not _window_ui_live():return
    for entry in desk.windows.values():
        if entry.application_key==key:
            _sync_desktop()
            return

func _refresh_system_chrome() -> void:
    super._refresh_system_chrome()
    if _window_ui_live() and status.is_inside_tree():status.sync()

func _clip_window_acrylic(view:Control,rect:Rect2) -> void:
    # Parent camera transforms are not part of the model's unscaled rect.
    super._clip_window_acrylic(view,view.get_global_rect() if atlas.active or atlas.returning else rect)

func _settle_view_layout() -> void:
    super._settle_view_layout()
    if not _window_ui_live() or desk.mode!=Model.TILING:return
    var update:=false
    for id in desk.windows:
        if not _view_live(id):continue
        var term:Control=views[id].terminal_view
        if _node_live(term) and _node_live(term.controls):
            term.controls.get_parent().visible=preferences.keyboard_mode=="local"
        update=desk.measure(id,views[id].get_combined_minimum_size().ceil()) or update
    if update and not _measure_pending:
        _measure_pending=true
        call_deferred("_reflow_native")

func _reflow_native() -> void:
    _measure_pending=false
    if not _window_ui_live() or desk.mode!=Model.TILING:return
    desk._apply()
    if atlas.active:atlas.fit(true)

func _animate_expand(id:int,from:Rect2,target_mode:String=Model.FULLSCREEN,focus_terminal:bool=false,from_home:bool=false,tile_source:bool=true) -> void:
    # The mobile lens fills the display. Here only the arriving window
    # moves, so siblings never blink, inherit its opacity, or lose position.
    if desk.mode==Model.TILING and from_home:
        var final:=_window_rect(id)
        var origin:=from
        if not origin.has_area():origin=Rect2(final.get_center(),Vector2.ONE)
        var f:=clampf(minf(origin.size.x/final.size.x,origin.size.y/final.size.y),.09,.87)
        var size:=final.size*f
        origin=Rect2(origin.get_center()-size*.5,size)
        super._animate_expand(id,origin,Model.TILING,focus_terminal,false,false)
        if expansion_tween!=null and expansion_tween.is_valid():expansion_tween.set_speed_scale(1.35)
    else:
        super._animate_expand(id,from,target_mode,focus_terminal,from_home,tile_source)
    _sync_desktop()

func _focus_opened_terminal(id:int) -> void:
    if desk.mode!=Model.TILING:
        super._focus_opened_terminal(id)
        return
    if atlas.active or not _foreground_available() or quitting or not deployment.is_empty() or not chrome_panel.is_empty() or desk.focused!=id or not _view_live(id):return
    var term:Control=views[id].terminal_view
    if _node_live(term) and term.is_visible_in_tree() and not _has_visible_popup(get_tree().root):
        term.focus_input()
        _sync_text_input()

func _client_in_view(id:int) -> bool:
    return not atlas.active and (desk.mode!=Model.TILING or desk.display_area().intersects(desk.visible_rect(id)))

func _external_input_available(id:int) -> bool:
    return _client_in_view(id) and super._external_input_available(id)

func _terminal_input_live(id:int,owner:WeakRef) -> bool:
    return _client_in_view(id) and super._terminal_input_live(id,owner)

func dismiss_sibling_start() -> void:
    if not _window_ui_live() or empty_desk or desk.mode!=Model.HOME or quitting or _locked():return
    if not deployment.is_empty():return
    if not chrome_panel.is_empty():_close_system_chrome()
    _start(false)

func _return_to_start() -> void:
    if hub!=null:hub.keep_start_here(connector)
    super._return_to_start()

func _start(open:bool) -> void:
    if open and hub!=null:hub.keep_start_here(connector)
    if atlas.active or atlas.returning:atlas.leave()
    start_wave.finish()
    _retire_frontend()
    if open:
        if desk.mode!=Model.HOME:return_mode=desk.mode
        empty_desk=false
        desk.return_home()
        _present_navigation()
        _layout_home_semantics()
        _fade_start(1.)
        if not preferences.reduce_motion and home_contents.visible and not library_open and not home_editing:
            hover.clear()
            start_wave.begin(tiles,home_semantic_buttons,home_display_rect,camera)
    elif desk.windows.is_empty():
        empty_desk=true
        _present_navigation()
    else:
        var id:=desk.focused if desk.windows.has(desk.focused) else int(desk.windows.keys().front())
        _fade_start(1.)
        if return_mode==Model.FULLSCREEN:desk.fullscreen(id)
        else:desk.show_workspace(id,false)
    _sync_desktop()

func _show_library(open:bool,focus:bool=false,velocity:float=0.0,instant:bool=false) -> void:
    if open and desk.mode==Model.HOME:
        if hub!=null:hub.keep_start_here(connector)
        empty_desk=false
        start_wave.finish()
        _fade_start(1.)
    super._show_library(open,focus,velocity,instant)
    _sync_desktop()

func _launch(index:int,new_instance:bool=false,library_key:String="",origin:Rect2=Rect2()) -> void:
    start_wave.finish()
    super._launch(index,new_instance,library_key,origin)

func _navigate_back(cancel_only_composition:bool=false) -> bool:
    if folder_sheet.visible:return super._navigate_back(cancel_only_composition)
    if atlas.active:
        _leave_map(-1)
        return true
    if desk.mode==Model.HOME and not empty_desk and not home_editing and not library_open and chrome_panel.is_empty() and deployment.is_empty():
        _start(false)
        return true
    return super._navigate_back(cancel_only_composition)

func _show_running_windows() -> void:
    desktop_command("overview")

func _overview_tool(action:String) -> void:
    if not atlas.active or not _foreground_available() or _locked() or quitting:return
    match action:
        "in","out":atlas.zoom_at(desk.display_area().get_center(),1.25 if action=="in" else .8)
        "fit":atlas.fit(preferences.reduce_motion)
        "start":_start(true)
        "back":_leave_map(-1)

func _toggle_map(fit_all:=true) -> void:
    if atlas.active:
        _leave_map(atlas.selected)
        return
    start_wave.finish()
    _overview_from=desk.mode
    _overview_blank=empty_desk
    _retire_frontend()
    var id:=desk.focused
    if desk.windows.is_empty():
        empty_desk=true
        _present_navigation()
    elif desk.mode!=Model.TILING:
        if not desk.windows.has(id):id=int(desk.windows.keys().front())
        desk.show_workspace(id)
    atlas.enter(id,preferences.reduce_motion,preferences.locale.begins_with("en"),fit_all)
    _sync_external_input_focus()
    _sync_desktop()

func _land_map(world:Vector2,anchor:bool) -> void:
    if not atlas.active or desk.mode!=Model.TILING or not world.is_finite():return
    var previous:=desk.camera_offset
    desk.settle_camera(world,anchor)
    atlas.leave(true,desk.camera_offset-previous)
    _sync_external_input_focus()
    _sync_desktop()

func _leave_map(id:int) -> void:
    var before:=desk.camera_offset
    if id>=0 and desk.windows.has(id):
        # Leave input with the map until selection and reflow have finished.
        desk.show_workspace(id)
        atlas.leave(true,desk.camera_offset-before)
        if _parked_window(id):_resume_parked(id)
    elif _overview_from==Model.FULLSCREEN and desk.windows.has(desk.focused):
        atlas.leave()
        desk.fullscreen(desk.focused)
    elif _overview_from==Model.HOME:
        atlas.leave()
        _start(not _overview_blank)
    else:
        atlas.leave(true)
    _sync_external_input_focus()
    _sync_desktop()

func _finish_scroll() -> void:
    if _client_in_view(desk.focused):
        desk.placement=Vector2.INF
        return
    _release_gui_editing()
    text_session.end("canvas_pan")
    desk.settle_camera(desk.camera_offset)
    _sync_external_input_focus()

func _fly_to(point:Vector2,scroll:=false) -> void:
    _stop_workspace_flight()
    _flight_goal=point
    var distance:=(point-desk.camera_offset)/desk.display_area().size.max(Vector2.ONE)
    if preferences.reduce_motion or distance.length()>3.5 or distance.length()<.015:
        _workspace_flight_step(point,desk.focused)
        if scroll:_finish_scroll()
        return
    workspace_flight=create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
    workspace_flight.tween_method(_workspace_flight_step.bind(desk.focused),desk.camera_offset,point,.195/PhoneMotion.speed(preferences))
    workspace_flight.finished.connect(func():workspace_flight=null,CONNECT_ONE_SHOT)
    if scroll:workspace_flight.finished.connect(_finish_scroll,CONNECT_ONE_SHOT)

func _scroll_workspace(delta:Vector2) -> void:
    var base:=_flight_goal if workspace_flight!=null and workspace_flight.is_valid() else desk.camera_offset
    var target:=base+delta
    if not desk.placement.is_finite() and desk.lanes.size()<=1:target=desk.scroll_goal(target)
    _fly_to(target,true)

func _before_change() -> void:
    _cancel_input("desktop_command")
    _cancel_expansion()
    _release_gui_editing()
    text_session.end("desktop_command")

func _chrome_page(key:String) -> void:
    if _chrome_live("controls"):open_device_page(key)

func open_device_page(page:String) -> void:
    if page not in ["network","bluetooth","sound","appearance","power"]:return
    if not _foreground_available() or _locked() or quitting or not deployment.is_empty():return
    desktop_command("settings")
    # The settings window may already belong to the other output. The hub
    # moves focus there. Never create a second owner of its pending form.
    var limit:=Time.get_ticks_msec()+1400
    while is_inside_tree() and not quitting and Time.get_ticks_msec()<limit:
        var targets:Array=hub.shells.values() if hub!=null else [self]
        for target in targets:
            if target._locked() or target.quitting or not target.deployment.is_empty():continue
            if not target._view_live(target.session.focused):continue
            var view:Control=target.views[target.session.focused]
            if view.app_id=="settings" and is_instance_valid(view.settings_nav) and view.settings_nav.is_visible_in_tree():
                view.settings_nav.navigate(page)
                return
        await get_tree().process_frame

func open_calendar_date(year:int,month:int,day:int) -> void:
    desktop_command("calendar")
    if day<=0:return
    var limit:=Time.get_ticks_msec()+1400
    while is_inside_tree() and not quitting and Time.get_ticks_msec()<limit:
        var targets:Array=hub.shells.values() if hub!=null else [self]
        for target in targets:
            if target._locked() or target.quitting or not target.deployment.is_empty():continue
            for view in target._live_views():
                if view.app_id=="calendar" and is_instance_valid(view.utility):
                    view.utility.show_day(year,month,day)
                    return
        await get_tree().process_frame

func desktop_command(action:String,id:int=-1) -> void:
    if not _foreground_available() or quitting or _locked() or _side_open() or not _window_ui_live():return
    if not deployment.is_empty() or not chrome_preview.is_empty():return
    if not chrome_panel.is_empty():_close_system_chrome()
    _cancel_pointer()
    if atlas.returning:atlas.reset_plane()
    var target:=atlas.selected if atlas.active else desk.focused
    if action in ["close","fullscreen","float","preset","maximize","narrow","widen"] and not atlas.active and not _client_in_view(target):return
    var step:Vector2i=Space.DIRECTIONS.get(action.trim_prefix("move_"),Vector2i.ZERO)
    if step!=Vector2i.ZERO and desk.windows.has(target):
        var blank:=not atlas.active and desk.mode==Model.TILING and not _client_in_view(target)
        if action.begins_with("move_"):
            if desk.mode!=Model.TILING or blank:return
            _before_change()
            desk.relocate(target,step)
            if atlas.active:atlas.fit(preferences.reduce_motion)
        else:
            var neighbor:=desk.next_id_in_direction(-1 if blank else target,step)
            if neighbor<0:return
            if atlas.active:atlas.select(neighbor)
            else:desktop_command("select",neighbor)
        return
    if atlas.active and action not in ["overview","select","close","start"]:
        _leave_map(target)
        if atlas.returning:atlas.reset_plane()
    match action:
        "start":
            _start(atlas.active or desk.mode!=Model.HOME or empty_desk)
        "search":
            if library_open:_show_library(false)
            else:
                if desk.mode!=Model.HOME or empty_desk:_start(true)
                _show_library(true,true)
        "overview":_toggle_map()
        "select":
            if not desk.windows.has(id):return
            if atlas.active:
                _leave_map(id)
                return
            _retire_frontend()
            if desk.mode==Model.FULLSCREEN:desk.fullscreen(id)
            elif desk.mode==Model.TILING:
                desk.focus(id)
                _fly_to(desk.reveal_goal(id))
            else:desk.show_workspace(id)
            if _parked_window(id):_resume_parked(id)
        "terminal","settings","calendar":
            _retire_frontend()
            var from:=strip.get_global_rect().grow_individual(0,0,-maxf(0,strip.size.x-40),0)
            if action=="settings":from=status.buttons.wallpaper.get_global_rect()
            if action=="calendar":from=status.clock.get_global_rect()
            if not from.has_area():from=status.buttons.more.get_global_rect()
            _launch(-1,false,"builtin:"+action,from)
        "quit":
            var english:bool=preferences.locale.begins_with("en")
            var login:bool=hub!=null and hub.policy.managed
            _exit_dialog.dialog_text=("Sign out and return to the login screen?" if english else "退出当前会话，返回登录界面？") if login else ("Close this Plyra preview?" if english else "退出本次 Plyra 桌面预览？")
            _exit_dialog.ok_button_text=("Sign out" if english else "退出登录") if login else ("Exit" if english else "退出")
            _exit_dialog.cancel_button_text="Cancel" if english else "取消"
            _exit_dialog.popup_centered()
        "close":
            if desk.mode!=Model.HOME and desk.windows.has(target):
                _close_window(target)
                if atlas.active:atlas.fit(true)
        "fullscreen":
            if desk.mode==Model.HOME or not desk.windows.has(target):return
            _before_change()
            if desk.mode==Model.FULLSCREEN:_enter_tiling()
            else:_fullscreen(target)
        "float","preset","maximize","narrow","widen":
            if desk.mode!=Model.TILING or not desk.windows.has(target):return
            _before_change()
            if action=="float":desk.toggle_detached(target)
            else:desk.change_width(target,action)
    _sync_desktop()

func _cancel_pointer() -> void:
    if atlas.captured():atlas.cancel_pointer()
    _pan_button=0
    _drag_id=-1
    _wheel_tile=-1
    _wheel_units=0.

func _window_focus_exited() -> void:
    start_wave.finish()
    if hub!=null:hub.feedback.release(get_window().get_window_id())
    keys.reset()
    hover.leave()
    hover.clear()
    _cancel_pointer()
    if atlas.active or atlas.returning:
        atlas.leave()
        _sync_desktop()
    super._window_focus_exited()

func _move_workspace(kind:String,id:int,delta:Vector2) -> void:
    if kind=="window_move" and not desk.detached.has(id) and not delta.is_zero_approx():
        # The first drag detaches a tile. Its siblings also reflow once.
        super._move_workspace(kind,id,delta)
        _sync_workspace_geometry()
        return
    super._move_workspace(kind,id,delta)

func _desk_pointer(event:InputEvent) -> bool:
    if event is InputEventMouseMotion and _pan_button:
        var delta:Vector2=event.position-_old_point
        _old_point=event.position
        _move_workspace("window_move" if _drag_id>=0 else "canvas_pan",_drag_id,delta)
        return true
    if event is InputEventMouseButton and _pan_button and event.button_index==_pan_button:
        if not event.pressed:
            if _drag_id<0:_finish_scroll()
            _cancel_pointer()
        return true
    if desk.mode!=Model.TILING:return false
    if event is InputEventPanGesture and (keys.active() or event.meta_pressed or event.shift_pressed):
        _stop_workspace_flight()
        var travel:Vector2=event.delta*36.*desk.unit
        if event.shift_pressed:travel=Vector2(travel.x if absf(travel.x)>absf(travel.y) else travel.y,0.)
        _move_workspace("canvas_pan",-1,-travel)
        _finish_scroll()
        return true
    if event is InputEventMouseButton and event.pressed and desk.display_area().has_point(event.position):
        var mod:bool=keys.active() or event.meta_pressed
        if mod and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            if event.button_index==MOUSE_BUTTON_WHEEL_DOWN:
                _toggle_map(false)
                if atlas.active:atlas.point_event(event)
            return true
        if event.button_index not in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_RIGHT]:return false
        if not router.contacts.is_empty() or _has_visible_popup(get_tree().root):return false
        var id:=atlas.pick(event.position)
        if event.button_index==MOUSE_BUTTON_LEFT and _view_live(id) and not desk.detached.has(id):
            var caption:Control=views[id].title_caption
            if mod or (caption.is_visible_in_tree() and caption.get_global_rect().has_point(event.position)):
                _before_change()
                desk.focus(id)
                atlas.begin_tile(id,event.position)
                return true
        if mod or (id<0 and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_RIGHT]):
            _stop_workspace_flight()
            _old_point=event.position
            _pan_button=event.button_index
            if _pan_button==MOUSE_BUTTON_LEFT:
                _drag_id=id
                if _drag_id>=0:desk.focus(_drag_id)
            return true
    return false

func _route_input(event:InputEvent) -> void:
    # A press, wheel tick or touch can use its normal target from frame one.
    if start_wave.active() and (event.is_pressed() or event is InputEventGesture):
        start_wave.finish()
    if event is InputEventMouse and event.device!=InputEvent.DEVICE_ID_EMULATION:
        if hub!=null and not connector.is_empty() and event.window_id==get_window().get_window_id():
            hub.pointer_entered(connector)
        hover.move(event.position)
    elif event is InputEventScreenTouch or event is InputEventScreenDrag:
        hover.leave()
    if not _foreground_available() or quitting or not _window_ui_live() or screen_power.is_screen_off() or _locked() or _side_open():
        keys.reset()
        super._route_input(event)
        return
    if hub!=null and hub.feedback.running and event is InputEventMouseButton:
        hub.feedback.observe(event,get_window().get_window_id())
    if _exit_dialog.visible or status.flyout.visible:
        keys.reset()
        return
    if atlas.returning and (event.is_pressed() or event is InputEventGesture):atlas.reset_plane()
    var action:=keys.feed(event)
    if not action.is_empty():
        if action!=Keys.HANDLED:
            if folder_sheet.visible:folder_sheet.dismiss()
            frame_policy.note_activity(Time.get_ticks_msec())
            if hub==null or not hub.shortcut(connector,action):desktop_command(action)
        get_viewport().set_input_as_handled()
        return
    if folder_sheet.visible:
        super._route_input(event)
        return
    if atlas.active and not atlas.captured() and (event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag):
        if atlas.bar.hit(event.position) or status_bar.get_global_rect().has_point(event.position):return
    if _desktop_input(event):
        frame_policy.note_activity(Time.get_ticks_msec())
        get_viewport().set_input_as_handled()
        return
    # Pointer-only motion over Start is decorative. Do not rebuild the touch
    # hit map or synchronize IME for every high-rate mouse sample. Let native
    # controls see the event, preserving all captured streams and releases.
    if (event is InputEventMouseMotion and event.button_mask==0 and event.device!=InputEvent.DEVICE_ID_EMULATION
            and desk.mode==Model.HOME and not library_open and not home_editing and not scene_owned
            and chrome_panel.is_empty() and deployment.is_empty() and not text_session.focused
            and not window_input_retiring and router.contacts.is_empty() and home_press_index<0
            and home_display_rect.has_point(event.position)):
        return
    super._route_input(event)

func _scroll_strip(ticks:float) -> void:
    # Retarget the original page spring. Rapid wheel steps accumulate even
    # when they arrive before the first frame of the previous step.
    var base:float=page_motion.get("to",home_offset)
    var dest:=clampf(base+ticks*HomeGrid.PITCH*2.,0.,_home_end())
    if is_equal_approx(dest,base):return
    home_manipulation.cancel("desktop_wheel")
    var distance:=dest-home_offset
    if preferences.reduce_motion or absf(distance)<.001:
        home_offset=dest
        _finish_page()
        return
    page_motion={"start":Time.get_ticks_msec(),"from":home_offset,"to":dest,
        "slope":clampf(home_velocity/distance,0.,18.)}

func _desktop_wheel(event:InputEventMouseButton) -> bool:
    var horizontal:=event.button_index in [MOUSE_BUTTON_WHEEL_LEFT,MOUSE_BUTTON_WHEEL_RIGHT]
    if not horizontal and event.button_index not in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:return false
    if event.ctrl_pressed or event.alt_pressed or not desk.display_area().has_point(event.position):return false
    if (keys.active() or event.meta_pressed) and not (event.shift_pressed and desk.mode==Model.TILING):return false
    if not is_finite(event.factor) or not event.pressed or _pan_button or not router.contacts.is_empty():return false
    var down:=event.button_index in [MOUSE_BUTTON_WHEEL_RIGHT,MOUSE_BUTTON_WHEEL_DOWN]
    var ticks:=(1. if down else -1.)*clampf(absf(event.factor) if event.factor else 1.,.01,6.)
    if desk.mode==Model.TILING and (event.shift_pressed or horizontal):
        var axis:=Vector2.DOWN if (keys.active() or event.meta_pressed) else Vector2.RIGHT
        _scroll_workspace(axis*ticks*desk.unit*148)
        return true
    if desk.mode!=Model.HOME or empty_desk or library_open or scene_owned or computer_scene.role=="client":return false
    if not home_display_rect.has_point(event.position) or not home_drag.is_empty():return false
    if event.shift_pressed or horizontal or home_editing:
        _wheel_tile=-1
        _scroll_strip(ticks)
        return true
    if not page_motion.is_empty():return true
    var rectangles:Array=[]
    for tile in tiles:rectangles.append(_tile_hit_rect(tile))
    var index:int=home_hit_resolver.pick(camera,tiles,event.position,home_display_rect,rectangles).index
    if index<0 or index>=home_turns.size():
        _scroll_strip(ticks)
        return true
    if tiles[index].app_id=="folder":
        _scroll_strip(ticks)
        return true
    var turn:=home_turns[index]
    if not _node_live(turn) or not turn.get_parent().is_visible_in_tree():return true
    # A smooth/high-resolution wheel can send many fractions of a detent.
    # One gesture controls one tile; never replay the tail after the flip.
    var now:=Time.get_ticks_msec()
    if _wheel_tile!=index or now-_wheel_last>180 or ticks*_wheel_units<0.:_wheel_units=0.
    _wheel_tile=index
    _wheel_last=now
    if turn._moving:return true
    _wheel_units+=ticks
    if absf(_wheel_units)<.75:return true
    _wheel_units=0.
    _cancel_home_motion("desktop_tile")
    _turn_tile(index,turn,signf(ticks),true)
    return true

func _desktop_input(event:InputEvent) -> bool:
    if not chrome_panel.is_empty() or not deployment.is_empty():return false
    if atlas.captured() and event is InputEventKey and event.keycode==KEY_ESCAPE and event.pressed:
        atlas.cancel_pointer()
        return true
    if atlas.captured() and not atlas.active and event is InputEventMouse:
        atlas.point_event(event)
        return true
    if event is InputEventMouseButton and status_bar.get_global_rect().has_point(event.position) and not _pan_button and not atlas.captured():return false
    if atlas.active:
        if event is InputEventKey and event.pressed:
            var code:int=event.keycode if event.keycode else event.physical_keycode
            if code==KEY_ESCAPE:_leave_map(-1)
            elif code in [KEY_ENTER,KEY_KP_ENTER]:
                if desk.windows.is_empty():_start(true)
                else:_leave_map(atlas.selected)
            elif code in [KEY_EQUAL,KEY_KP_ADD]:_overview_tool("in")
            elif code in [KEY_MINUS,KEY_KP_SUBTRACT]:_overview_tool("out")
            elif code==KEY_HOME:atlas.fit(preferences.reduce_motion)
            elif code in [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN]:
                desktop_command({KEY_LEFT:"left",KEY_RIGHT:"right",KEY_UP:"up",KEY_DOWN:"down"}[code])
        else:
            var id:=atlas.point_event(event)
            if id>=0 or id==Atlas.CANCEL:_leave_map(id)
        return true
    if desk.mode==Model.TILING and event is InputEventMagnifyGesture and event.factor<1. and not _has_visible_popup(get_tree().root):
        _toggle_map(false)
        if atlas.active:atlas.point_event(event)
        return true
    if event is InputEventMouseButton and not _has_visible_popup(get_tree().root) and _desktop_wheel(event):return true
    if _desk_pointer(event):return true
    if desk.mode==Model.TILING and event is InputEventKey and event.pressed and not _client_in_view(desk.focused):
        if event.ctrl_pressed and event.alt_pressed:return false
        return true
    if desk.mode==Model.HOME and empty_desk:
        if event is InputEventMouse and status_bar.get_global_rect().has_point(event.position):return false
        if event is InputEventScreenTouch and status_bar.get_global_rect().has_point(event.position):return false
        if event is InputEventKey and event.ctrl_pressed and event.alt_pressed:return false
        return true
    if desk.mode==Model.HOME and not library_open and not home_editing and event is InputEventPanGesture:
        var axis:float=event.delta.x if absf(event.delta.x)>absf(event.delta.y) else event.delta.y
        _pan_home(Vector2(-axis*36.,0.))
        return true
    return false

# FVPROV1 38970 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI3MTE2Y2E0MDkwY2Y4YWM3ODQ0OTQ2MWI2ZGUyZTljNDllZjBjZWUxMWM1YTEzYjRkMTczYWNjNTI0NzE5ODU1IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3Bfc2hlbGwuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiIxODBmYzdjNjI3N2IxYTM3ZDRiZmU3OTU5OWY5MjE1N2I1MmYxMmQ0NjA2YTdkNzEyZWU4NDU0ZjMwYTI1MTAwZGJhNzYyMDg3YjBhMDcwMDc5NzhkOWZjYmM3YTcyZWQ3MmE3NGU3Mjc1YWNkMWZkYmMyMjNmYTU1MmNjYzQwNSJ9XX1d FVPROV1-END

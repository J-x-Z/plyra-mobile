# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/mobile_phone_overview.gd"
## The touch-only Weston kiosk maps a visible surface before keyboard focus.
## Exercise a genuine contact lifetime across first catalogue publication.
class Kiosk extends "res://scripts/shell.gd":
    var focused:=false
    func _native_wayland_touch_activation_available() -> bool:return true
    func _window_has_native_focus(window:Window) -> bool:return focused and window==get_window()

func _side_key(key:int,down:bool,foreign:=false)->void:
    var e:=InputEventKey.new()
    e.keycode=key
    e.pressed=down
    e.window_id=root.get_window_id()+(12 if foreign else 0)
    root.push_input(e,true)

func _hold_power() -> void:
    # The side-key clock is monotonic even if a headless frame accelerates.
    _side_key(KEY_STANDBY,true)
    var end:=Time.get_ticks_msec()+preload("res://scripts/platform/side_keys.gd").HOLD_MS+60
    while Time.get_ticks_msec()<end:await process_frame
    _side_key(KEY_STANDBY,false)

func _locked_start() -> void:
    shell=Kiosk.new()
    shell.handheld_ui=true
    root.add_child(shell)
    current_scene=shell
    var cover=shell.lock_screen
    await pause(.11)
    _side_key(KEY_STANDBY,true,true)
    expect("ignore another window's power key",not shell.side_keys.waiting())
    await _hold_power()
    expect("assistant as first interaction",shell._side_open() and shell.side_sheet.kind=="assistant")
    expect("no transferred seat from side key",not shell._foreground_available() and not shell.application_host.active and not shell.text_session.focused and not shell.touch_keyboard.visible)
    _side_key(KEY_VOLUMEDOWN,true)
    _side_key(KEY_STANDBY,true)
    _side_key(KEY_STANDBY,false)
    _side_key(KEY_VOLUMEDOWN,false)
    expect("initial chord replaces assistant",shell._side_open() and shell.side_sheet.kind=="power")
    cover.pin.protected=true
    _side_key(KEY_STANDBY,true)
    _side_key(KEY_STANDBY,false)
    expect("short key starts local lock",cover.visible and not shell._side_open())
    await _hold_power()
    expect("no cold assistant through lock",not shell._side_open() and cover.visible)
    await pause(.44)
    expect("cold cover drawn before seat activation",cover.visible and cover.face.intro==1. and cover.face.modulate.a==1. and not cover._suspended)
    expect("cover grants no focus",not shell._foreground_available() and not shell.application_host.active and not shell.text_session.focused)
    serial+=1
    shell.focused=true
    contact(Vector2(88,780),true)
    contact(Vector2(92,499),false)
    expect("first swipe opens only keypad",cover.visible and cover.phase=="unlock" and cover.self_modulate.a==1. and shell.router.active_count()==0)
    shell.focused=false
    shell._window_focus_exited()
    await pause(.09)
    expect("actual loss stops the cover",cover.visible and cover.phase=="cover" and cover._suspended)
    _side_key(KEY_STANDBY,true)
    expect("lost focus cannot re-arm",not shell.side_keys.waiting() and not shell._side_open())
    shell.queue_free()
    await process_frame
    await process_frame
    shell=Kiosk.new()
    shell.handheld_ui=true
    root.add_child(shell)
    current_scene=shell
    await pause(.12)
    _side_key(KEY_STANDBY,true)
    expect("cold hold armed",shell.side_keys.waiting())
    shell._window_focus_exited()
    _side_key(KEY_STANDBY,false)
    expect("native leave before first enter revokes side controls",not shell.side_keys.waiting() and not shell._side_available() and not shell._locked())
    shell.queue_free()
    await process_frame
    await process_frame

func run() -> void:
    if not expect("private profile","--verify" in OS.get_cmdline_user_args() and OS.get_user_data_dir().get_file().begins_with("PlyraDesktopQA-")):
        finish()
        return
    root.size=Vector2i(432,900)
    root.content_scale_size=root.size
    await _locked_start()
    shell=Kiosk.new()
    shell.handheld_ui=true
    root.add_child(shell)
    current_scene=shell
    await pause(.20)
    var phase:float=shell.wallpaper.illumination
    await pause(.22)
    expect("mapped home advances before keyboard focus",shell.wallpaper.illumination>phase)
    expect("unfocused input remains inactive",not shell._foreground_available() and shell.backgrounded and not shell.application_host.active and not shell.text_session.focused)
    var ready:Dictionary=shell._first_layouts
    expect("glass has no repeated particle meshes",shell.tiles.size()>1 and shell.tiles.all(func(tile):return not tile.has_node("InertialGrains")))
    var lens:Node3D=shell.tiles[0]
    lens.set_motion(Vector2(.8,.2))
    lens._process(.04)
    expect("drag still displaces the sampled background",lens._glass.get_shader_parameter("motion").length()>.04)
    lens.set_motion_preference(true)
    lens.set_motion(Vector2(.8,.2))
    expect("quiet glass retains no moving detail",not lens.is_processing() and lens._glass.get_shader_parameter("motion")==Vector2.ZERO)
    lens.set_motion_preference(false)
    var private_ui:bool=shell.views.is_empty() and shell.session.windows.is_empty() and ready.has("notes") and ready.has("settings") and ready.has("terminal") and ready.has("chat")
    for frame in ready.values():
        private_ui=private_ui and frame.window_id==-1 and not frame.visible and not frame.can_process() and frame.pending_documents().is_empty() and frame.application_host==null
    if not expect("only inactive unowned UI before launch",private_ui):
        finish()
        return
    expect("chat owns neither draft nor history before launch",ready.chat.compose.text.is_empty() and ready.chat.chat_session==null and ready.chat.transcript.text.is_empty())
    expect("handset layouts have no personal data before launch",ready.contacts.utility.book==null and
        ready.phone.utility.book==null and ready.messages.utility.book==null and ready.messages.utility.drafts==null and
        ready.weather.utility.cache==null and ready.weather.utility._http==null)
    expect("no radio request or camera subscription before launch",not ready.phone.utility.radio.busy() and
        not ready.messages.utility.radio.busy() and ready.camera.utility.sensor==null and
        not CameraServer.camera_feed_removed.is_connected(ready.camera.utility._removed))
    var monitor:Control=ready.performance
    expect("prepared graphs never start sampling",monitor.utility._graphs.size()==6 and monitor.utility._source==null and
        shell.performance_feed._users.is_empty() and not shell.performance_feed.is_processing())
    var first_note:Control=ready.notes
    var path:="user://verification-notes-%d.txt"%OS.get_process_id()
    var note:=FileAccess.open(path,FileAccess.WRITE)
    note.store_string("New after mapping")
    note.close()
    expect("no notes or PTY before launch",first_note.editor.text.is_empty() and not ready.terminal.terminal_view.terminal.running and not ready.terminal.terminal_view.input_guard.is_valid())
    var count:int=shell.tiles.size()
    var point:Vector2=shell._tile_hit_rect(shell.tiles[0]).get_center()
    var old:Node=shell.tiles[0]
    shell.focused=true
    serial+=1
    contact(point,true)
    expect("fresh native down captured",shell.router.active_count()==1 and shell.home_press_index==0)
    var records:=[{"app_ref":"desktop.fixture1","kind":"external","title":"Probe"}]
    expect("catalogue publish",shell.registry.import_offline_catalogue("linux-desktop",records))
    shell.linux_views.changed_desktop=true
    shell._linux_scan_done(true)
    await pause(.055)
    expect("no reflow on held contact",is_instance_valid(old) and shell.tiles[0]==old and shell.router.active_count()==1 and shell.home_press_index==0)
    contact(point,false)
    await pause(.57)
    var model:RefCounted=shell.session
    expect("first up opens original local app",model.mode=="fullscreen" and model.windows.size()==1 and model.windows[model.focused].app=="notes")
    expect("transfer layout exactly once and load current document",shell.views[model.focused]==first_note and not ready.has("notes") and first_note.editor.text=="New after mapping" and first_note.can_process() and not first_note.dirty)
    expect("delayed list reaches Home",shell.tiles.size()==count+1 and shell.router.active_count()==0 and not shell.catalogue_queued)
    shell._phone_home()
    await pause(.48)
    var active:float=shell.wallpaper.illumination
    shell.focused=false
    shell._window_focus_exited()
    await pause(.29)
    expect("real focus loss suspends animation",not shell._foreground_available() and is_equal_approx(active,shell.wallpaper.illumination))
    shell.focused=true
    shell._window_focus_entered()
    await pause(.14)
    var external:Node=shell.tiles.back()
    shell.home_offset=shell._home_end()
    shell._position_tiles()
    await pause(.13)
    point=shell._tile_hit_rect(external).get_center()
    serial+=1
    contact(point,true)
    expect("external press captured",shell.home_press_index==count and shell.router.active_count()==1)
    shell._linux_scan_done(true)
    expect("desktop replacement revokes external press",shell.router.active_count()==0)
    contact(point,false)
    await pause(.22)
    expect("no launch across a changed desktop file",model.mode=="home" and model.windows.size()==1)
    var chat_frame:Control=ready.chat
    var chat_id:=await open("chat")
    expect("chat binds once at launch",shell.views.get(chat_id)==chat_frame and chat_frame.chat_session==shell.chat_session and not ready.has("chat"))
    var prepared_settings:Control=ready.settings
    shell.preferences.animation_speed=150
    shell.preferences.glass_blur=29
    var settings_id:=await open("settings")
    expect("settings acquires the owner only at first open",shell.views.get(settings_id)==prepared_settings and prepared_settings.application_host==shell.application_host and prepared_settings.host_status!=null and not ready.has("settings"))
    expect("settings reconciles changes since preparation",is_equal_approx(prepared_settings.settings_nav._speed,1.5) and
        prepared_settings.glass_blur_slider.value==29 and not prepared_settings.screen_power_status.text.is_empty())
    var monitor_id:=await open("performance")
    expect("only a visible monitor owns the sampler",shell.views.get(monitor_id)==monitor and not ready.has("performance") and
        monitor.utility._source==shell.performance_feed and shell.performance_feed._users.size()==1 and
        monitor.utility._graphs.all(func(g):return g.feed==shell.performance_feed))
    var term:Control=ready.terminal
    shell._notification(Node.NOTIFICATION_OS_MEMORY_WARNING)
    await process_frame
    await process_frame
    expect("memory warning releases unused layouts only",ready.is_empty() and not is_instance_valid(term) and model.windows.size()==4 and first_note.editor.text=="New after mapping")
    finish()
func finish() -> void:
    print("MOBILE_PHONE_FIRST ",JSON.stringify({"checks":checks,"failures":failures,"synthetic":true}))
    quit(0 if failures.is_empty() else 1)

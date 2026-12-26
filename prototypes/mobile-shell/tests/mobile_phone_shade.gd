# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/mobile_phone_overview.gd"
## Gesture and device-lease tests use only a process-local simulated provider.
const Provider=preload("res://tests/system_chrome_model_test.gd").LocalFixture

func slide(control:Control,from:float,to:float,aborted:=false) -> void:
    var rect:=control.get_global_rect()
    var start:=rect.position+rect.size*Vector2(from,.5)
    var end:=rect.position+rect.size*Vector2(to,.5)
    serial+=1
    contact(start,true)
    await process_frame
    for i in range(1,6):
        move(start.lerp(end,i*.2),(end-start)*.2)
        await process_frame
    if aborted:cancel(end)
    else:contact(end,false)
    await pause(.19)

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
    var sheet:Control=shell.system_chrome
    await pull(Vector2(56,23),Vector2(2,218))
    expect("one left sheet",shell.chrome_panel=="notifications" and sheet.visible and sheet.control_list.visible and sheet.notification_list.visible and not sheet.task_list.visible)
    await frame("offline")
    expect("offline device pages remain reachable",sheet._sections.links.visible and sheet.find_child("DevicePage_bluetooth",true,false)!=null and sheet.find_child("DevicePage_network",true,false)!=null and sheet.find_child("QuickToggle_wallpaper",true,false)==null and sheet.find_child("QuickInput",true,false)==null)
    expect("status leads the panel",sheet.control_list.get_child(0)==sheet._sections.performance and sheet._performance.is_visible_in_tree() and sheet._performance.accessibility_name=="状态概览")
    var local:Button=sheet.find_child("SystemLevel_glass_transparency",true,false)
    if not expect("no simulated battery or hardware controls",local!=null and sheet.find_child("SystemLevel_brightness",true,false)==null and not sheet._indicators.visible):
        finish()
        return
    var light:Control=local.get_node("MeterLight")
    var p:=local.get_global_rect().get_center()
    serial+=1
    contact(p,true)
    await pause(.12)
    var travel:=Vector2(-42,0)
    move(p+travel,travel)
    await pause(.09)
    expect("dynamic energy under finger",light._down and light.material.get_shader_parameter("pulse")>.62 and absf(light._amount-.36)<.06)
    await frame("held")
    cancel(p+travel)
    await pause(.25)
    expect("released meter has no input ownership",not light._down and light.mouse_filter==Control.MOUSE_FILTER_IGNORE and not local.held)
    await slide(local,.51,.80,true)
    expect("cancelled drag leaves setting intact",shell.preferences.glass_transparency==65)
    await slide(local,.50,.65)
    expect("local slider updates from notifications side",absf(shell.preferences.glass_transparency-65)<=2)
    var original_grid:Node=sheet._grid
    var original_blur:Node=sheet.find_child("SystemLevel_glass_blur",true,false)
    await slide(sheet.find_child("SystemLevel_glass_transparency",true,false),.5,.21)
    expect("slider does not tear down unrelated controls",is_instance_valid(original_grid) and sheet._grid==original_grid and is_instance_valid(original_blur) and original_blur==sheet.find_child("SystemLevel_glass_blur",true,false))
    expect("left of slider lowers value",shell.preferences.glass_transparency<29)
    await tap(sheet.find_child("QuickToggle_reduce_motion",true,false))
    expect("preference reachable",shell.preferences.reduce_motion)
    var passive:Control=sheet.find_child("SystemLevel_glass_blur",true,false).get_node("MeterLight")
    expect("reduced motion stops light",passive._quiet and passive._sweep==null)
    await pull(Vector2(191,885),Vector2(3,-209))
    expect("up dismisses",not sheet.visible)
    original_grid=sheet._grid
    var provider:=Provider.new()
    if not expect("mock service attached",shell.attach_system_status_provider(provider)):
        print("device lease ",shell._foreground_available()," ",shell._platform_session_available())
        finish()
        return
    provider.status_received.emit(provider.state_v2(2))
    shell.post_local_notice("时钟","计时结束")
    await pause(.18)
    expect("unrelated device handshakes retain shortcuts",is_instance_valid(original_grid) and sheet._grid==original_grid)
    await pull(Vector2(372,18),Vector2(-2,158))
    expect("one right sheet",shell.chrome_panel=="controls" and sheet.control_list.visible and sheet.notification_list.visible)
    await frame("device-fixture")
    expect("real routes appear after the status card",sheet._sections.links.visible and sheet._sections.links.global_position.y>=sheet._performance.get_global_rect().end.y and sheet.find_child("QuickToggle_wallpaper",true,false)==null)
    var level:Control=sheet.find_child("SystemLevel_brightness",true,false)
    if not expect("reported device controls",level!=null and sheet._indicators.visible and sheet.find_child("SystemWirelessToggle",true,false)!=null):
        finish()
        return
    await slide(level,.6,.87)
    expect("one hardware request on release",provider.requests.size()==1 and provider.requests[0].capability=="brightness")
    if not provider.requests.is_empty():
        provider.control_received.emit(provider.result(provider.requests.back(),true))
        var latest:=provider.state_v2(3)
        latest.values.brightness.percent=84
        provider.status_received.emit(latest)
        await pause(.12)
        expect("lease turnover retires only device controls",not is_instance_valid(level) and is_instance_valid(original_grid) and sheet._grid==original_grid)
        expect("meter follows device readback",sheet.find_child("SystemLevel_brightness",true,false).observed==84)
    await tap(sheet.find_child("PhoneOutputChoices",true,false))
    expect("output route choices",sheet._choices.visible and sheet._choices.get_child_count()>=4)
    await tap(sheet.find_child("PhoneOutputChoices",true,false))
    await tap(sheet.find_child("ClearAllNotifications",true,false))
    expect("notification actions from controls side",shell.local_notices.is_empty())
    await tap(sheet.find_child("ShowWorkspace",true,false))
    expect("tasks route to overview",not sheet.visible and shell.overview.visible)
    await pull(Vector2(54,20),Vector2(0,137))
    await tap(sheet.settings_button)
    await pause(.32)
    expect("settings route from overview",shell.session.mode=="fullscreen" and not sheet.visible and shell.session.windows[shell.session.focused].app=="settings")
    await frame("settings")
    finish()

func finish() -> void:
    print("MOBILE_PHONE_SHADE ",JSON.stringify({"checks":checks,"failures":failures,"passed":failures.is_empty(),"provider":"local fixture only"}))
    quit(0 if failures.is_empty() else 1)

# FVPROV1 7103 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI0NTg2ZGU1OGExMTZlOTk3MzUxMjk3NDhlYWNiYjQzOTY1M2ViOWVhMTQ1MzdjYWM2MWZhYmNlYzAxOWNmZjg4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC90ZXN0cy9tb2JpbGVfcGhvbmVfc2hhZGUuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJlMTAyYmRiOTFmOWQ3YjE2ZmJmZTIyZjc0ZTRmM2FmZDZkOGQxZTRiYWQ5OTUxMWFmZDk2ZjIwY2MyNjc3ZTYzZTg3MGMyNGMyYTU3OWUwMThmZmM1N2M1YWEzM2M5N2JkM2QwYjQzYjQ2MDUxNDNjNGI5YWVhNDQzZmQ5MWIwNiJ9XX1d FVPROV1-END

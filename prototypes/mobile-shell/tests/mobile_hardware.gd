# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/mobile_phone_shade.gd"
## Local, non-radio test. All gestures travel through the live phone UI.
static func radio(provider:RefCounted,seq:int) -> Dictionary:
    var state:Dictionary=provider.state_v2(seq)
    state.version=3
    state.valid_for_ms=29000
    for key in ["wifi_nearby","bluetooth","bluetooth_devices"]:
        state.capabilities[key]={"read":true,"write":true}
    state.values.network.label="Workshop"
    state.values.network_selection.items[0].label="Workshop"
    state.values.network_selection.items[1].label="Studio"
    state.values.audio_output.items[0].label="Speakers"
    state.values.audio_output.items[1].label="USB DAC"
    state.values.wifi_nearby={"items":[{"id":"ap.one","label":"Library","security":"psk","signal":85},{"id":"ap.two","label":"Guest","security":"open","signal":54}],"temporary":true}
    state.values.bluetooth={"enabled":true,"connected":true,"available":true,"label":"Headphones"}
    state.values.bluetooth_devices={"scan":true,"items":[{"id":"bt.one","label":"Headphones","paired":true,"connected":true},{"id":"bt.two","label":"Keyboard","paired":false,"connected":false}]}
    return state

var provider:=Provider.new()

func prepare_shade() -> bool:
    if not "--verify" in OS.get_cmdline_user_args() or not OS.get_user_data_dir().get_file().begins_with("PlyraDesktopQA-"):
        quit(2)
        return false
    root.size=Vector2i(412,892)
    root.content_scale_size=root.size
    shell=load("res://main.tscn").instantiate()
    shell.handheld_ui=true
    root.add_child(shell)
    current_scene=shell
    await pause(.35)
    if not shell._foreground_available():
        shell.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
        shell._window_focus_entered()
        await pause(.13)
    expect("simulated control owner",shell.attach_system_status_provider(provider))
    provider.status_received.emit(radio(provider,1))
    await pause(.12)
    await pull(Vector2(323,20),Vector2(0,189))
    return expect("v3 snapshot",shell.system_status.snapshot().protocol_version==3)

func run() -> void:
    if not await prepare_shade():
        finish()
        return
    var sheet:Control=shell.system_chrome
    for key in ["network","bluetooth","power","sound"]:
        var tile:Control=sheet.find_child("DevicePage_"+key,true,false)
        expect("bounded "+key,tile!=null and tile.is_visible_in_tree() and tile.get_global_rect().end.x<=root.size.x+1)
    await frame("radio-shade")
    var cell:Control=sheet.find_child("DevicePage_network",true,false)
    await tap_at(cell.get_global_rect().position+cell.size*Vector2(.36,.5))
    await pause(.25)
    if not expect("Wi-Fi label opens inline without disconnect",sheet.devices.visible and sheet.devices.current=="network" and provider.requests.is_empty() and shell.session.focused<0):
        finish()
        return
    await frame("quick-wifi")
    await tap(sheet.devices.find_child("QuickDeviceSettings",true,false))
    await pause(.25)
    if not expect("more settings keeps Wi-Fi scope",shell.session.focused>=0 and provider.requests.is_empty() and not sheet.visible):
        finish()
        return
    var nav:Control=shell.views[shell.session.focused].settings_nav
    if not expect("Wi-Fi scope",nav.current=="network"):
        finish()
        return
    await frame("radio-wifi")
    var scan:Button=nav.find_child("Scan_wifi_nearby",true,false)
    await tap(scan)
    if not expect("one scan",provider.requests.size()==1 and provider.requests.back().value=="scan"):
        finish()
        return
    provider.control_received.emit(provider.result(provider.requests.pop_back(),true))
    provider.status_received.emit(radio(provider,2))
    await pause(.12)
    var access:Button=nav.find_child("AccessPoint_*",true,false)
    await tap(access)
    var password:LineEdit=nav.find_child("WirelessPassword",true,false)
    if not expect("masked field",password!=null and password.secret):
        finish()
        return
    password.text="qa-example"
    password.text_changed.emit(password.text)
    provider.status_received.emit(radio(provider,3))
    await pause(.12)
    expect("poll does not tear down credential entry",is_instance_valid(password) and password.text=="qa-example")
    nav.back()
    await pause(.12)
    expect("back clears secret only",nav.current=="network" and nav.hardware._target.is_empty() and nav.find_child("WirelessPassword",true,false)==null)
    await tap(nav.find_child("AccessPoint_*",true,false))
    password=nav.find_child("WirelessPassword",true,false)
    if not expect("second join opens",password!=null):
        finish()
        return
    password.text="qa-example"
    password.text_changed.emit(password.text)
    await pause(.44)
    var confirm=nav.find_child("JoinWireless",true,false)
    await tap(confirm)
    expect("transient request only",provider.requests.size()==1 and not str(shell.system_status._pending).contains("qa-example") and not str(shell.system_status.snapshot()).contains("qa-example"))
    if not provider.requests.is_empty():
        provider.control_received.emit(provider.result(provider.requests.pop_back(),false,"backend_error"))
    provider.status_received.emit(radio(provider,4))
    await pause(.22)
    nav.back()
    await pause(.34)
    expect("native settings index includes hardware",nav.current=="" and nav.shortcuts.bluetooth.visible and nav.shortcuts.network.visible and nav.shortcuts.sound.visible)
    await frame("radio-settings")
    nav.navigate("bluetooth")
    await pause(.3)
    await frame("radio-bt")
    await tap(nav.find_child("BluetoothDevice_*",true,false))
    if not expect("disconnect selected Bluetooth device",provider.requests.size()==1 and provider.requests.back().value=={"id":"bt.one","action":"disconnect"}):
        finish()
        return
    provider.control_received.emit(provider.result(provider.requests.pop_back(),true))
    var down:=radio(provider,5)
    down.values.bluetooth={"available":false,"enabled":false,"connected":false,"label":""}
    down.capabilities.bluetooth.write=false
    down.capabilities.erase("bluetooth_devices")
    down.values.erase("bluetooth_devices")
    provider.status_received.emit(down)
    await pause(.16)
    expect("stopped BlueZ retires device controls",nav.current=="bluetooth" and nav.find_child("BluetoothDevice_*",true,false)==null and nav.find_child("SettingsBluetoothToggle",true,false)==null)
    await frame("radio-bluez-off")
    nav.navigate("sound")
    await pause(.33)
    await frame("radio-sound")
    await tap(nav.find_child("SettingsVolumeMute",true,false))
    expect("mute uses device owner",provider.requests.size()==1 and provider.requests.back().capability=="volume")
    nav.navigate("power")
    await pause(.29)
    expect("battery in power settings",nav.hardware._battery.visible and nav.hardware._battery.get_child_count()==1)
    nav.navigate("appearance")
    await pause(.32)
    expect("brightness reachable",nav.find_child("SystemLevel_brightness",true,false).is_visible_in_tree())
    shell.detach_system_status_provider()
    await pause(.12)
    expect("offline pages remain visible without stale controls",nav.shortcuts.network.visible and nav.shortcuts.bluetooth.visible and nav.find_child("SystemLevel_brightness",true,false)==null)
    finish()

func finish() -> void:
    print("MOBILE_HARDWARE ",checks.size()," failed=",failures)
    quit(0 if failures.is_empty() else 1)

# FVPROV1 7472 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI0N2M4MGM2YmI0NmY4MzYyODM5YzJjNzQ5NzQ0MDU3MWQ4Y2JjOTc1Mjk1YzcwNjI2MzU5MjI0MWFhYzkwZmVkIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6NDk6MTlaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC90ZXN0cy9tb2JpbGVfaGFyZHdhcmUuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJiNTc3ZjNkNjJiMzc4ODI2NDU0NzBiMGI5NTQ2ZWUyNjQwOGQ5NjI3Yjk3Y2UyOWVhNGRmYzFhNzgxZmQ1YzNhODQ2MjQyNGZhNTNkNzYxNWY4NmEyMDQzMGZiNjE2Y2RmYTcyZTQzN2JmMzFjYTRmM2EzMWQwMmNjNDBkMjUwZSJ9XX1d FVPROV1-END

# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/mobile_hardware.gd"
## Handheld root with local status packets only, no wireless or audio writes.
var sheet:Control
var detail:Control

func point(key:String) -> Vector2:
    var tile:Control=sheet.find_child("DevicePage_"+key,true,false)
    return tile.get_global_rect().position+tile.size*Vector2(.39,.5)

func hold(at:Vector2) -> void:
    serial+=1
    contact(at,true)
    await pause(.50)
    expect("opens before the long press ends",detail.visible)
    contact(at,false)
    await pause(.23)

func acknowledge(seq:int) -> void:
    if not provider.requests.is_empty():
        provider.control_received.emit(provider.result(provider.requests.pop_back(),true))
    provider.status_received.emit(radio(provider,seq))
    await pause(.15)

func run() -> void:
    if not await prepare_shade():
        finish()
        return
    sheet=shell.system_chrome
    detail=sheet.devices
    await frame("device-overview")
    var at:=point("network")
    serial+=1
    contact(at,true)
    await pause(.06)
    cancel(at)
    await pause(.43)
    expect("retired contact cannot open a window",not detail.visible and provider.requests.is_empty())
    await pull(at,Vector2(2,19))
    expect("vertical motion never opens a card",not detail.visible)
    await hold(sheet.find_child("SystemWirelessToggle",true,false).get_global_rect().get_center())
    if not expect("power glyph hold suppresses the short action",detail.current=="network" and provider.requests.is_empty() and shell.session.focused<0):
        finish()
        return
    await frame("device-wifi")
    await tap(detail.find_child("Scan_wifi_nearby",true,false))
    expect("inline scan once",provider.requests.size()==1 and provider.requests[0].capability=="wifi_nearby" and provider.requests[0].value=="scan")
    await acknowledge(2)
    await tap(detail.find_child("AccessPoint_*",true,false))
    var field:LineEdit=detail.find_child("WirelessPassword",true,false)
    if not expect("inline secret owns the local keyboard",field!=null and field.secret and shell.touch_keyboard.visible and shell.text_session.editor==field):
        finish()
        return
    expect("keyboard clears detail actions",detail.card.get_global_rect().end.y<=shell.touch_keyboard.occupied_rect().position.y+1)
    await tap(shell.touch_keyboard.key_buttons()["letter-t"])
    expect("one software key reaches only the password field",field.text.to_lower()=="t" and shell.session.focused<0)
    await frame("device-join")
    provider.status_received.emit(radio(provider,3))
    await pause(.14)
    expect("heartbeat preserves masked draft",is_instance_valid(field) and field.text.length()==1)
    shell._navigate_back()
    await pause(.14)
    expect("back revokes IME and clears password first",detail.current=="network" and not shell.touch_keyboard.visible and not shell.text_session.focused and detail.find_child("WirelessPassword",true,false)==null)
    var routes:=detail.find_children("SystemRoute_network_selection_*","Button",true,false)
    await tap(routes[1])
    expect("saved network chosen inside the shade",provider.requests.size()==1 and provider.requests[0].value=="wifi-office")
    await acknowledge(4)
    await pull(Vector2(2,450),Vector2(137,0))
    expect("back edge leaves only the details",not detail.visible and sheet.visible)
    await pull(point("bluetooth"),Vector2(-46,2))
    if not expect("swipe left opens Bluetooth",detail.current=="bluetooth" and provider.requests.is_empty()):
        finish()
        return
    await frame("device-bt")
    await tap(detail.find_child("BluetoothDevice_*",true,false))
    expect("Bluetooth device action",provider.requests.size()==1 and provider.requests[0].capability=="bluetooth_devices" and provider.requests[0].value.action=="disconnect")
    await acknowledge(5)
    var unavailable:=radio(provider,6)
    unavailable.values.bluetooth={"available":false,"enabled":false,"connected":false,"label":""}
    unavailable.capabilities.bluetooth.write=false
    unavailable.capabilities.erase("bluetooth_devices")
    unavailable.values.erase("bluetooth_devices")
    provider.status_received.emit(unavailable)
    await pause(.16)
    expect("service loss removes old actions",detail.current=="bluetooth" and detail.find_child("BluetoothDevice_*",true,false)==null and detail.find_child("SettingsBluetoothToggle",true,false)==null)
    await frame("device-bt-off")
    await tap_at(Vector2(185,70))
    expect("backdrop leaves the shade in place",not detail.visible and sheet.visible)
    await pull(point("sound"),Vector2(51,-4))
    if not expect("swipe right opens sound",detail.current=="sound"):
        finish()
        return
    await frame("device-sound")
    var slider:Control=detail.find_child("SystemLevel_volume",true,false)
    await slide(slider,.3,.85,true)
    expect("aborted volume drag never writes",provider.requests.is_empty())
    await slide(slider,.3,.8)
    expect("one volume update on release",provider.requests.size()==1 and provider.requests[0].capability=="volume" and provider.requests[0].value>60)
    await acknowledge(7)
    await tap(detail.find_child("SettingsVolumeMute",true,false))
    expect("quick mute",provider.requests.size()==1 and provider.requests[0].value=={"muted":true})
    await acknowledge(8)
    await tap(detail.find_child("QuickDeviceClose",true,false))
    shell.screen_power._state={"available":true,"screen_off":false,"idle_seconds":300,"revision":1,"error":""}
    await tap_at(point("power"))
    if not expect("battery and timeout",detail.current=="power" and detail.find_child("QuickTimeout_60",true,false)!=null):
        finish()
        return
    await frame("device-power")
    await tap(detail.find_child("QuickTimeout_60",true,false))
    expect("timeout bound to the existing preference",shell.preferences.screen_idle_seconds==60 and shell.screen_power._desired_idle==60)
    await tap(detail.find_child("QuickDeviceClose",true,false))
    await tap(sheet.find_child("SystemBluetoothToggle",true,false))
    expect("short power press remains direct",provider.requests.size()==1 and provider.requests[0].capability=="bluetooth" and provider.requests[0].value==false and not detail.visible)
    await acknowledge(9)
    serial+=1
    at=point("network")
    contact(at,true)
    await pause(.13)
    provider.status_received.emit(radio(provider,10))
    await pause(.32)
    expect("a device heartbeat cannot swallow a hold",detail.current=="network")
    contact(at,false)
    await pause(.21)
    var busy:=radio(provider,11)
    for i in 14:
        busy.values.wifi_nearby.items.append({"id":"extra.%d"%i,"label":"Office %02d"%i,"security":"psk","signal":31-i})
    provider.status_received.emit(busy)
    await pause(.23)
    var near:Button=detail.find_child("AccessPoint_*",true,false)
    expect("tall list stays inside the safe area",detail.scroll.get_v_scroll_bar().visible and detail.card.get_global_rect().end.y<root.size.y)
    await frame("device-nearby")
    await pull(near.get_global_rect().get_center(),Vector2(0,-191))
    expect("touch scroll neither connects nor opens a password prompt",detail.scroll.scroll_vertical>64 and detail.hardware._target.is_empty() and provider.requests.is_empty())
    await frame("device-scrolled")
    detail.scroll.scroll_vertical=0
    await pause(.16)
    await tap(near)
    expect("rows of a scrollable list still open",shell.touch_keyboard.visible and is_instance_valid(detail.hardware._secret))
    shell._close_system_chrome()
    await pause(.21)
    expect("dismissal clears credentials and keyboard",not shell.text_session.focused and not shell.touch_keyboard.visible and detail.hardware._target.is_empty())
    expect("dismissal resets entire modal and restores panel input",not detail.visible and sheet.panel.mouse_behavior_recursive==Control.MOUSE_BEHAVIOR_INHERITED and shell.session.focused<0)
    await check_size(Vector2i(320,568),12,"en")
    await check_size(Vector2i(1280,2772),13,"zh_CN")
    finish()

func check_size(viewport:Vector2i,seq:int,language:String) -> void:
    # Resizing a native macOS test window can clamp it to the monitor height
    # and generate unrelated focus loss. Exercise the exact logical viewport.
    root.content_scale_mode=Window.CONTENT_SCALE_MODE_VIEWPORT
    root.content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP
    root.content_scale_size=viewport
    shell._preference_changed("locale",language)
    await pause(.35)
    provider.status_received.emit(radio(provider,seq))
    shell._open_system_chrome("controls")
    await pause(.42)
    var units:float=sheet.dp
    var label:=str(viewport.x)
    if not expect(label+" scaled profile",Vector2i(root.get_visible_rect().size)==viewport and shell.preferences.locale==language and shell.system_status.snapshot().status=="ready"):
        print("PROFILE ",root.get_visible_rect()," ",shell.preferences.locale," ",shell.system_status.snapshot().status," ",shell._foreground_available())
        return
    var target:=point("network")
    await pull(target,Vector2(42,2)*units)
    if not expect(label+" scaled swipe",detail.visible and detail.current=="network"):return
    var box:Rect2=detail.card.get_global_rect()
    expect(label+" fits in safe area",sheet.safe.grow(1).encloses(box) and detail._close.get_global_rect().size.x>=43*units and box.encloses(detail._more.get_global_rect()))
    await frame("device-"+label)
    var ap:Button=detail.find_child("AccessPoint_*",true,false)
    if not expect(label+" has access points",ap!=null):return
    detail.scroll.ensure_control_visible(ap)
    await pause(.1)
    await tap(ap)
    await pause(.15)
    expect(label+" password field remains reachable",is_instance_valid(detail.hardware._secret) and shell.touch_keyboard.visible and detail.card.get_global_rect().end.y<=shell.touch_keyboard.occupied_rect().position.y+1)
    var submit:Button=detail.find_child("JoinWireless",true,false)
    var cancel_button:Button=detail.find_child("CancelWireless",true,false)
    var visible_area:Rect2=detail.scroll.get_global_rect().grow(2)
    expect(label+" both join actions above IME",submit!=null and cancel_button!=null and visible_area.encloses(submit.get_global_rect()) and visible_area.encloses(cancel_button.get_global_rect()))
    await frame("device-"+label+"-join")
    if submit!=null and cancel_button!=null:
        if language=="en":
            await tap(cancel_button)
            expect(label+" cancel restores list",not shell.touch_keyboard.visible and detail.current=="network" and provider.requests.is_empty() and detail._more.visible)
        else:
            var field:LineEdit=detail.hardware._secret
            field.text="qa-example"
            field.text_changed.emit(field.text)
            await tap(submit)
            expect("compact submit is transient",provider.requests.size()==1 and provider.requests[0].capability=="wifi_nearby" and not shell.touch_keyboard.visible and not str(shell.system_status._pending).contains("qa-example"))
            await acknowledge(seq+1)
    shell._close_system_chrome()
    await pause(.21)

func finish() -> void:
    print("MOBILE_DEVICE_SHEET ",checks.size()," failed=",failures)
    quit(0 if failures.is_empty() else 1)

# FVPROV1 11257 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI2NjI3MGQ2MTAyY2NjNzQ3OTkzYTRkZGYxN2M0MDUyZWU4OWIyM2YxOTcwOTRjYWM3OTFjMzk4MzlhZWZiOGU4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6NDk6MTlaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC90ZXN0cy9tb2JpbGVfZGV2aWNlX3NoZWV0LmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiOTg1MzI1NzljMTYxN2I4NDVkZTJlYzg2NDkzMTIzYWM4MzlkNTc1Mzk4ZGRkNjMxOTU5YTBjN2EwZmI3ODE2MzA4OTk1NWY0NzViOTc1OGE3ZjU5YzIyZWM1MGJkYjhiZDIxZGE4YzIwYzI0YmY1MjYwM2FmZWFjZjAxM2NhMGYifV19XQ== FVPROV1-END

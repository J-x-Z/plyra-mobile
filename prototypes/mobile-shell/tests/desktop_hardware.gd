# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/desktop_workspace.gd"
const Fixture=preload("res://tests/mobile_hardware.gd")
const Provider=preload("res://tests/system_chrome_model_test.gd").LocalFixture

func run() -> void:
    if not "--verify" in OS.get_cmdline_user_args() or not "--plyra-desktop" in OS.get_cmdline_user_args():
        quit(2)
        return
    shots=OS.get_environment("PLYRA_OVERVIEW_SHOTS")
    if DisplayServer.get_name()=="headless":root.size=Vector2i(1920,1080)
    hub=Hub.new()
    root.add_child(hub)
    current_scene=hub
    await wait(.45)
    s=hub.front()
    if not s._foreground_available():
        s.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
        s._window_focus_entered()
        await wait(.13)
    d=s.desk
    var provider:=Provider.new()
    check(s.attach_system_status_provider(provider),"local service lease")
    provider.status_received.emit(Fixture.radio(provider,1))
    await wait(.32)
    var id:=-1
    for pair in [["network","network"],["bluetooth","bluetooth"],["volume","sound"],["brightness","appearance"],["battery","power"]]:
        var b:Button=s.status.buttons[pair[0]]
        check(b.is_visible_in_tree(),"visible "+pair[0])
        click(b.get_global_rect().get_center())
        await wait(.48)
        if d.focused<0 or not s.views.has(d.focused):
            check(false,"bar did not launch settings "+pair[0])
            continue
        var nav:Control=s.views[d.focused].settings_nav
        if id<0:id=d.focused
        check(id==d.focused and d.windows.size()==1,"one window "+pair[0])
        check(nav.current==pair[1],"route "+pair[0]+" -> "+nav.current)
        check(provider.requests.is_empty(),"navigation alone never toggles "+pair[0])
        await snap("desktop-"+pair[0])
    click(s.status.buttons.controls.get_global_rect().get_center())
    await wait(.35)
    var sheet:Control=s.system_chrome
    check(sheet.visible and s.chrome_panel=="controls","control center opens")
    await snap("desktop-controls")
    for key_name in ["network","bluetooth","sound","appearance"]:
        var button=sheet.find_child("DevicePage_"+key_name,true,false)
        check(button!=null and button.is_visible_in_tree(),"direct menu entry "+key_name)
    var radio=sheet.find_child("DevicePage_bluetooth",true,false)
    if radio!=null and radio.is_visible_in_tree():
        click(radio.get_global_rect().get_center())
        await wait(.48)
        if s.views.has(d.focused):
            var nav:Control=s.views[d.focused].settings_nav
            check(not sheet.visible and nav.current=="bluetooth","panel opens Bluetooth")
            var toggle:Button=nav.find_child("SettingsBluetoothToggle",true,false)
            if toggle!=null:
                click(toggle.get_global_rect().get_center())
                await wait(.11)
                check(provider.requests.size()==1 and provider.requests[0].capability=="bluetooth" and provider.requests[0].value==false,"Bluetooth toggle uses live settings owner")
    print("DESKTOP_HARDWARE ",checks," failed=",failures)
    quit(int(not failures.is_empty()))

# FVPROV1 3118 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiMzNjOTZiNzg0OWQyNDhkOWE3ODc3YzhlODNhZjg0OGZjNDJlZmNjMzJlMzJlMmRkNDhiNzQyZjU5ZjBhNWJkIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC90ZXN0cy9kZXNrdG9wX2hhcmR3YXJlLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiZjMyNWI4NzBmZjg1ZWY3YzllYzkyYzgwODVmNzk0MWEwZmZhN2FmMDU5OWFmZWQzOTYxYjdmMGQ3N2NlYWFiMzgxNDZjMzc5OGRmYmM1NWY4OTdiMDdhYjFlMjI3ZGFiNDA0Y2VjYzhkOThiZjU2NTkzZjg0YjgzMTYwNTQxMGIifV19XQ== FVPROV1-END

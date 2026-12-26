# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Same observed-device pages on the phone and desktop. The settings owner
## supplies native containers so the two layouts keep their own navigation.
const Metrics=preload("res://scripts/gui_metrics.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Local=preload("res://scripts/localization.gd")
const Level=preload("res://scripts/system_level.gd")
const Chrome=preload("res://scripts/system_chrome_view.gd")
const Widgets=preload("res://scripts/phone_settings_widgets.gd")
const Light=preload("res://scripts/phone_feedback.gd")
const Facet=preload("res://scripts/phone_facet.gd")
signal editor_changed
var local_keyboard:=false
var _compact:=false
var _owner:Control
var pages:Dictionary
var shortcuts:Dictionary
var _system:Dictionary={}
var _system_key:Array=[]
var _screens:Dictionary={}
var _brightness:Control
var _battery:Control
var _network:Control
var _join:VBoxContainer
var _secret:LineEdit
var _target:Dictionary={}
var _dp:=1.
var _quiet:=false
var _opaque:=false
var _dark:=true

func setup(nav:Control,brightness:Control,sound:Control,volume:Control) -> void:
    _owner=nav
    pages=nav.pages
    shortcuts=nav.shortcuts
    _brightness=brightness
    _screens={"sound":sound,"volume":volume}
    _battery=VBoxContainer.new()
    pages.power.add_child(_battery)
    pages.power.move_child(_battery,0)
    _join=VBoxContainer.new()
    _join.hide()
    pages.network.add_child(_join)
    _network=VBoxContainer.new()
    pages.network.add_child(_network)
    nav.visibility_changed.connect(_visibility)
    nav.opened.connect(func(key:String):
        if key!="network":cancel_join())

func _visibility() -> void:
    if is_instance_valid(_owner) and not _owner.is_visible_in_tree():cancel_join()

func cancel_join() -> void:
    var editing:=is_instance_valid(_secret)
    _target.clear()
    if editing:
        _secret.clear()
        if _secret.has_focus():_secret.release_focus()
    _secret=null
    if is_instance_valid(_join):
        _join.hide()
        _clear_section(_join)
        _network.show()
    if editing:editor_changed.emit()

func _describe(key:String,value:String) -> void:
    if not shortcuts.has(key):return
    var row:Control=shortcuts[key]
    row.detail.auto_translate_mode=Control.AUTO_TRANSLATE_MODE_DISABLED
    row.set_copy(row.heading.text,value)

func _clear_section(parent:Control) -> void:
    for item in parent.get_children():
        parent.remove_child(item)
        item.queue_free()

func _system_label(pane:Control,caption:String,heading:=false) -> Label:
    var info:=Label.new()
    info.text=caption
    info.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    info.add_theme_font_override("font",Tokens.emphasis_font() if heading else Tokens.body_font())
    Metrics.font_size(info,"font_size",16 if heading else 14,_dp)
    info.self_modulate.a=1 if heading else .76
    pane.add_child(info)
    return info

func _system_command(control:Control,key:String,value:Variant,epoch:String,sequence:int) -> void:
    if not is_instance_valid(control) or not control.is_visible_in_tree() or not _owner.is_ancestor_of(control):return
    if control is BaseButton and control.disabled:return
    if _system.get("owner_epoch")!=epoch or sequence>int(_system.get("sequence",0)):return
    if not permits(key):return
    _owner.system_requested.emit(key,value,epoch,int(_system.sequence))

func permits(key:String) -> bool:
    var current:String=_owner.current
    var permitted:bool=current=={"network":"network","network_selection":"network","wifi_nearby":"network","bluetooth":"bluetooth","bluetooth_devices":"bluetooth","volume":"sound","audio_output":"sound","brightness":"appearance"}.get(key,"-") or (key=="volume" and current=="volume")
    return permitted and not _system.get("pending",{}).has(key)

func _system_button(pane:Control,label:String,mark:String) -> Button:
    var button:=Button.new()
    button.text=label
    button.flat=true
    if _compact:button.mouse_filter=Control.MOUSE_FILTER_PASS
    Light.attach(button,14*_dp,_quiet)
    button.clip_text=true
    Metrics.font_size(button,"font_size",15,_dp)
    button.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    button.alignment=HORIZONTAL_ALIGNMENT_LEFT
    button.icon=Icons.symbol(mark,roundi(20*_dp))
    Metrics.constant(button,"h_separation",10,_dp)
    Metrics.minimum(button,Vector2(0,48),_dp)
    pane.add_child(button)
    return button

func _report(pane:Control,key:String) -> void:
    var entry:Dictionary=_system.get("controls",{}).get(key,{})
    if entry.get("status","") in ["rejected","pending"]:_system_label(pane,Chrome.control_feedback(entry))

func _route(pane:Control,key:String,caption:String,mark:String) -> void:
    var state:Dictionary=_system.get("values",{}).get(key,{})
    if not state.get("items",[]).size() or not _system.capabilities.has(key):return
    if pane.get_child_count()>0:pane.add_child(HSeparator.new())
    _system_label(pane,caption,true)
    for item:Dictionary in state.items:
        var active:bool=state.selected==item.id
        var row:=_system_button(pane,item.label,"check" if active else mark)
        row.name="SystemRoute_"+key+"_"+str(item.id).sha256_text().substr(0,12)
        row.auto_translate_mode=Control.AUTO_TRANSLATE_MODE_DISABLED
        row.disabled=active or not _writable(key)
        if active:
            row.accessibility_description=Local.text("当前选择")
            row.add_theme_color_override("font_disabled_color",Widgets.ACCENT if _dark else Facet.DAY)
            row.add_theme_color_override("icon_disabled_color",Widgets.ACCENT if _dark else Facet.DAY)
        row.pressed.connect(_system_command.bind(row,key,item.id,_system.owner_epoch,int(_system.sequence)))
    _report(pane,key)

func _writable(key:String,operation:="write") -> bool:
    return _system.capabilities.get(key,{}).get(operation,false) and not _system.pending.has(key)

func _meter(pane:Control,key:String,caption:String,amount:float,muted:=false) -> void:
    _system_label(pane,Local.text(caption)+"    %d%%"%int(amount),true)
    var slider:=Level.new()
    slider.setup(key,amount,_dp,_dark,_opaque,muted)
    slider.rail(_quiet)
    slider.disabled=not _writable(key)
    var epoch:String=_system.owner_epoch
    var seq:int=_system.sequence
    slider.chosen.connect(func(chosen:int):_system_command(slider,key,chosen,epoch,seq))
    pane.add_child(slider)
    _report(pane,key)

func _switch(pane:Control,key:String,heading:String,enabled:bool) -> void:
    var toggle:=Widgets.Switch.new()
    if _compact:toggle.mouse_filter=Control.MOUSE_FILTER_PASS
    toggle.text=Local.text(heading)
    toggle.name="SettingsWirelessToggle" if key=="network" else "SettingsBluetoothToggle"
    toggle.disabled=not _writable(key)
    Metrics.minimum(toggle,Vector2(0,48),_dp)
    pane.add_child(toggle)
    toggle.sample(_dp,_dark,_quiet,enabled)
    toggle.pressed.connect(_system_command.bind(toggle,key,not enabled,_system.owner_epoch,int(_system.sequence)))
    _report(pane,key)
    if not _system.capabilities[key].write:_system_label(pane,"当前会话仅可查看")

func _scan(pane:Control,key:String,caption:String) -> void:
    var scan:=_system_button(pane,caption,"search")
    scan.name="Scan_"+key
    scan.disabled=not _writable(key)
    scan.pressed.connect(_system_command.bind(scan,key,"scan",_system.owner_epoch,int(_system.sequence)))
    _report(pane,key)

func _present_item(item:Dictionary) -> bool:
    for row in _system.get("values",{}).get("wifi_nearby",{}).get("items",[]):
        if row.id==item.get("id") and row.security==item.get("security") and row.label==item.get("label"):return true
    return false

func _open_join(button:Button,item:Dictionary) -> void:
    if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled or not _network.is_ancestor_of(button):return
    if not permits("wifi_nearby") or not _present_item(item) or not _writable("wifi_nearby"):return
    cancel_join()
    _target=item.duplicate()
    _network.hide()
    _join.show()
    _owner.scroll.scroll_vertical=0
    var title:=_system_label(_join,item.label,true)
    title.auto_translate_mode=Control.AUTO_TRANSLATE_MODE_DISABLED
    if _system.values.wifi_nearby.temporary:_system_label(_join,"仅本次 Linux 会话使用，不更改开机连接。")
    if item.security!="open":
        _secret=LineEdit.new()
        _secret.name="WirelessPassword"
        _secret.secret=true
        _secret.virtual_keyboard_enabled=not local_keyboard
        _secret.context_menu_enabled=false
        _secret.shortcut_keys_enabled=false
        _secret.max_length=63
        _secret.virtual_keyboard_type=LineEdit.KEYBOARD_TYPE_PASSWORD
        _secret.placeholder_text="Wi-Fi 密码"
        _secret.accessibility_name="Wi-Fi 密码"
        Metrics.minimum(_secret,Vector2(0,52),_dp)
        Metrics.font_size(_secret,"font_size",17,_dp)
        _join.add_child(_secret)
    else:
        _system_label(_join,"此网络未加密")
    var actions:Control=_join
    if _compact:
        title.max_lines_visible=1
        title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        actions=HBoxContainer.new()
        _join.add_child(actions)
    var connect_button:=_system_button(actions,"加入网络","wifi")
    connect_button.name="JoinWireless"
    # Taking focus on finger-down would collapse the IME and retire the
    # pressed button before its release. Enter still confirms the field.
    if shortcuts.has("volume") or _compact:connect_button.focus_mode=Control.FOCUS_NONE
    connect_button.pressed.connect(_submit_join.bind(connect_button))
    if _secret!=null:
        connect_button.disabled=true
        _secret.text_changed.connect(func(value:String):
            var count:=value.to_utf8_buffer().size()
            connect_button.disabled=count>63 or count<(1 if item.security=="sae" else 8))
        _secret.text_submitted.connect(func(_text:String):_submit_join(connect_button))
        _secret.grab_focus()
        editor_changed.emit()
    var cancel:=_system_button(actions,"取消","back")
    cancel.name="CancelWireless"
    if _compact:
        actions.move_child(cancel,0)
        cancel.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        connect_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        connect_button.add_theme_color_override("font_color",Widgets.ACCENT if _dark else Facet.DAY)
    if shortcuts.has("volume") or _compact:cancel.focus_mode=Control.FOCUS_NONE
    cancel.pressed.connect(cancel_join)

func _submit_join(button:Button) -> void:
    if not is_instance_valid(button) or button.disabled or not button.is_visible_in_tree() or not _join.is_ancestor_of(button):return
    if not permits("wifi_nearby") or not _present_item(_target) or not _writable("wifi_nearby"):
        cancel_join()
        return
    var command:={"id":_target.id,"passphrase":_secret.text if _secret!=null else ""}
    cancel_join()
    _owner.system_requested.emit("wifi_nearby",command,_system.owner_epoch,int(_system.sequence))
    command.clear()

func _wifi(values:Dictionary) -> void:
    if not values.has("network"):
        _describe("network",Local.text("暂不可用"))
        _system_label(_network,"未检测到可用的 Wi-Fi 接口")
        return
    var value:Dictionary=values.network
    var nearby:Dictionary=values.get("wifi_nearby",{})
    var temporary:bool=nearby.get("temporary",false)
    var caption:String=value.label if value.connected else Local.text("未连接" if value.enabled or temporary else "已关闭")
    if caption.is_empty():caption=Local.text("已连接")
    _describe("network",caption)
    _switch(_network,"network","Wi-Fi 连接" if temporary else "Wi-Fi",value.enabled)
    var ssid:=_system_label(_network,caption)
    ssid.auto_translate_mode=Control.AUTO_TRANSLATE_MODE_DISABLED
    ssid.add_theme_color_override("font_color",Widgets.ACCENT if _dark else Facet.DAY)
    if temporary:_system_label(_network,"关闭只断开连接，不关闭无线电。")
    if not value.enabled and not temporary:return
    _route(_network,"network_selection","已配置的网络" if temporary else "已保存的网络","wifi")
    if nearby.is_empty():return
    _system_label(_network,"附近网络",true)
    _scan(_network,"wifi_nearby","刷新网络")
    for item:Dictionary in nearby.items:
        var kind:String={"open":Local.text("开放"),"psk":"WPA2","sae":"WPA3","other":Local.text("不支持")}[item.security]
        var row:=_system_button(_network,"%s  ·  %d%%   %s"%[item.label,int(item["signal"]),kind],"wifi")
        row.auto_translate_mode=Control.AUTO_TRANSLATE_MODE_DISABLED
        row.name="AccessPoint_"+str(item.id).sha256_text().left(12)
        row.disabled=item.security=="other" or not _writable("wifi_nearby")
        row.pressed.connect(_open_join.bind(row,item))

func _bluetooth(values:Dictionary) -> void:
    var pane:Control=pages.bluetooth
    var value:Dictionary=values.get("bluetooth",{})
    if not value.get("available",false):
        _describe("bluetooth",Local.text("蓝牙服务未启动" if not value.is_empty() else "暂不可用"))
        _system_label(pane,"蓝牙服务未启动" if not value.is_empty() else "未检测到可用的蓝牙适配器",true)
        if not value.is_empty():_system_label(pane,"已检测到适配器。BlueZ 就绪后可在这里连接设备。")
        return
    var caption:String=value.label if value.connected else Local.text("已开启" if value.enabled else "已关闭")
    _describe("bluetooth",caption)
    _switch(pane,"bluetooth","蓝牙",value.enabled)
    if not value.enabled or not values.has("bluetooth_devices"):return
    var devices:Dictionary=values.bluetooth_devices
    if devices.scan:_scan(pane,"bluetooth_devices","查找附近的设备")
    else:_report(pane,"bluetooth_devices")
    if devices.items.is_empty():_system_label(pane,"暂无蓝牙设备")
    var first:=""
    for item:Dictionary in devices.items:
        var group:String="已连接" if item.connected else "已配对" if item.paired else "附近设备"
        if first!=group:
            _system_label(pane,group,true)
            first=group
        var action:String="disconnect" if item.connected else "connect" if item.paired else "pair"
        var verb:String=Local.text({"disconnect":"断开","connect":"连接设备","pair":"配对"}[action])
        var row:=_system_button(pane,verb+"   ·   "+item.label,"bluetooth")
        row.name="BluetoothDevice_"+str(item.id).sha256_text().left(12)
        row.auto_translate_mode=Control.AUTO_TRANSLATE_MODE_DISABLED
        row.disabled=not _writable("bluetooth_devices")
        row.pressed.connect(_system_command.bind(row,"bluetooth_devices",{"id":item.id,"action":action},_system.owner_epoch,int(_system.sequence)))

func sync_device(status:Dictionary,dark:bool,opaque:bool,section:="") -> void:
    if not is_instance_valid(_owner):return
    _compact=not section.is_empty()
    _dp=_owner._dp
    _quiet=_owner._quiet
    _dark=dark
    _opaque=opaque
    var values:Dictionary=status.get("values",{}) if status.get("status")=="ready" else {}
    var caps:Dictionary=status.get("capabilities",{})
    var previous_epoch:String=_system.get("owner_epoch","")
    _system=status.duplicate(true)
    if not _target.is_empty() and (previous_epoch!=_system.get("owner_epoch","") or not _present_item(_target) or not _writable("wifi_nearby")):cancel_join()
    # An unchanged poll only extends the lease. Don't eat a slider drag or
    # replace an in-progress password editor on every status heartbeat.
    var next:=[_dp,_quiet,_opaque,_dark,TranslationServer.get_locale(),status.get("owner_epoch",""),section,status.get("interface_audio",false)]
    # A compact window only depends on the device being edited. A battery
    # tick must never retire an in-flight sound drag or wireless selection.
    var relevant:Dictionary={"network":["network","network_selection","wifi_nearby"],"bluetooth":["bluetooth","bluetooth_devices"],"power":["battery"],"sound":["volume","audio_output"]}
    if relevant.has(section):
        for key in relevant[section]:
            next.append([values.get(key),caps.get(key),status.get("pending",{}).get(key),status.get("controls",{}).get(key)])
    else:next.append_array([values,caps,status.get("pending",{}),status.get("controls",{})])
    if next==_system_key:return
    _system_key=next.duplicate(true)
    for node in [_network,pages.bluetooth,_brightness,_screens.sound,_screens.volume,_battery]:
        if not is_instance_valid(node):continue
        _clear_section(node)
        Metrics.constant(node,"separation",6,_dp)
    if section in ["","network"]:_wifi(values)
    if section in ["","bluetooth"]:_bluetooth(values)
    if section in ["network","bluetooth"]:return
    if section!="sound" and values.has("battery"):
        var reading:=Local.text("电池")+"   %d%%"%roundi(values.battery.percent)
        if values.battery.charging:reading+=Local.text(" · 充电")
        _system_label(_battery,reading,true)
        _battery.show()
    else:_battery.hide()
    if section=="power":return
    if section.is_empty():
        if values.has("brightness"):
            _meter(_brightness,"brightness","亮度",values.brightness.percent)
            if not caps.brightness.write:_system_label(_brightness,"当前会话仅可查看")
        else:_system_label(_brightness,"未检测到可调节的背光")
    var sound:=values.has("volume")
    if sound:
        var volume:Dictionary=values.volume
        var local:bool=status.get("interface_audio",false)
        var label_text:=Local.text("界面音量" if local else "音量")
        var reading:=label_text+" %d%%"%int(volume.percent)
        _describe("sound",Local.text("已静音") if volume.muted else reading)
        _describe("volume",reading)
        _meter(_screens.volume,"volume",label_text,volume.percent,volume.muted)
        if caps.volume.get("write_mute",false):
            var pair:=HBoxContainer.new()
            _screens.sound.add_child(pair)
            for mute in [false,true]:
                var option:=Widgets.Choice.new()
                if _compact:option.mouse_filter=Control.MOUSE_FILTER_PASS
                option.name="SettingsVolumeMute" if mute else "SettingsVolumeOn"
                option.setup("mute" if mute else "volume","静音" if mute else "声音",_dp)
                pair.add_child(option)
                option.sample(_dp,_dark,mute==volume.muted,_quiet)
                option.disabled=mute==volume.muted or not _writable("volume","write_mute")
                option.pressed.connect(_system_command.bind(option,"volume",{"muted":mute},status.owner_epoch,int(status.sequence)))
            _report(_screens.sound,"volume")
        if local:_system_label(_screens.sound,"仅调节 Plyra 界面音效，扬声器保护保持开启。")
    else:
        _describe("volume",Local.text("暂不可用"))
        _describe("sound",Local.text("点按音效"))
        _system_label(_screens.volume,"系统音量服务不可用")
        _system_label(_screens.sound,"系统音量服务不可用")
    _route(_screens.sound,"audio_output","音频输出","speaker")
    if shortcuts.has("volume"):shortcuts.volume.disabled=not sound

# FVPROV1 19370 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI3MWNkMTllNmUyMDkxY2NhNWY5OGFjZDgzYmY1NDRiMjZlMjZkZTg1MWJlMGM5MWE2ZThhNjk5OWZjMmY5ZWU5IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6NDk6MTlaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2hhcmR3YXJlX3BhZ2VzLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiZWZkMjQwMjlmZTE2YWRjOTc1ZTYzMTM2OTMwMTgzOWJhMjZmYjJlMjRkOWJjN2RkYzg2YzVkNGIzYThmMzMzYTIxN2IzZWRkYThjNTZjNDI4MzZjNWVlM2I4NzU1MjkwMWUwMzdmZGRjYzg5ZjcxNDJkNGQ4NWNiM2UzYWI1MGQifV19XQ== FVPROV1-END

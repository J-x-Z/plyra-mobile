# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## The authenticated shell and its own display server share a private control
## path. Read one bounded snapshot, never parse arbitrary user window titles.
const DBUS:="/usr/bin/busctl"
var direct:=false
var tray:=false
var has_media:=false
var _path:=""
var _control:=""

func _init() -> void:
    if OS.get_name()!="Linux" or DisplayServer.get_name().to_lower()!="wayland":return
    if OS.get_environment("PLYRA_MOBILE_LOGIN")==str(OS.get_process_id()):
        var base:=OS.get_environment("PLYRA_SESSION_DIR")
        var state:=OS.get_environment("PLYRA_STATE_DIR")
        if base.is_absolute_path() and state.is_absolute_path() and OS.get_environment("PLYRA_CONTROL")==state.path_join("control"):
            _path=state.path_join("state.json")
            _control=base.path_join("plyra-display")
            direct=FileAccess.file_exists(_control) and not _snapshot().is_empty()
        has_media=direct and FileAccess.file_exists("/usr/bin/playerctl")
    tray=FileAccess.file_exists(DBUS) and not OS.get_environment("DBUS_SESSION_BUS_ADDRESS").is_empty()

func _run(binary:String,args:Array) -> String:
    var lines:Array=[]
    var argv:Array=[binary]+args
    var status:=OS.execute("/usr/bin/timeout",PackedStringArray(["1s"]+argv),lines,false)
    if status!=0 or lines.size()!=1 or lines[0].length()>1048576:return ""
    return str(lines[0]).strip_edges()

func _snapshot() -> Dictionary:
    if _path.is_empty():return {}
    var stream:=FileAccess.open(_path,FileAccess.READ)
    if not stream or stream.get_length()>1048576:return {}
    var data:Variant=JSON.parse_string(stream.get_as_text())
    if not data is Dictionary or data.get("version")!=1 or data.get("pid")!=OS.get_process_id():return {}
    if not data.get("outputs") is Array or not data.get("windows") is Array:return {}
    return data

func topology() -> Dictionary:
    var out:Dictionary={}
    for item in _snapshot().get("outputs",[]):
        if not item is Dictionary:continue
        var name:String=item.get("name","")
        if not name.is_valid_filename() or name.begins_with("-"):continue
        var extent:=Vector2(item.get("width",0),item.get("height",0))
        if extent.x<240 or extent.y<240:continue
        out[name]={"size":extent,"origin":Vector2(item.x,item.y),"scale":float(item.get("scale",1.))}
    return out

func workspaces() -> Array:
    var pages:Array=[]
    for item in _snapshot().get("outputs",[]):
        pages.append({"output":item.name,"focused":item.focused,"primary":item.primary})
    return pages

func actual_outputs(titles:Dictionary) -> Dictionary:
    var result:Dictionary={}
    for item in _snapshot().get("windows",[]):
        if item.shell and item.visible and titles.values().has(item.output):
            result[item.output]=item.output
    return result

func place(titles:Dictionary,output:String,primary:=false) -> bool:
    if not direct or not titles.values().has(output) or not actual_outputs(titles).has(output):return false
    return OS.execute(_control,["--ctl","primary" if primary else "focus",output])==0

func clients() -> Array:
    var items:Array=[]
    for item in _snapshot().get("windows",[]):
        if item.shell or item.id<1:continue
        var name:=str(item.get("app","Wayland")).strip_escapes().get_slice("\n",0).left(44)
        items.append({"id":int(item.id),"name":name,"output":item.output,"focused":item.focused})
    return items

func select_client(id:int) -> void:
    if direct and id>0:OS.create_process(_control,["--ctl","select",str(id)])

func media(action:String) -> void:
    if has_media and action in ["previous","play-pause","next"]:
        OS.create_process("/usr/bin/playerctl",[action])

func panel(action:String) -> bool:
    return false

func _property(bus:String,path:String,iface:String,property:String) -> Variant:
    if not tray:return null
    var msg:=_run(DBUS,["--user","--auto-start=no","--timeout=300ms","--json=short","get-property",bus,path,iface,property])
    var data:Variant=JSON.parse_string(msg) if not msg.is_empty() else null
    return data.get("data") if data is Dictionary else null

func mako_active() -> bool:
    if not tray or not FileAccess.file_exists("/usr/bin/makoctl"):return false
    # Query only the notification owner's implementation, never the history.
    var service:="org.freedesktop.Notifications"
    var reply:=_run(DBUS,["--user","--auto-start=no","--timeout=250ms","--json=short","call",service,
        "/org/freedesktop/Notifications",service,"GetServerInformation"])
    var response:Variant=JSON.parse_string(reply) if not reply.is_empty() else null
    return (response is Dictionary and response.get("data") is Array
        and not response.data.is_empty() and response.data[0]=="mako")

func restore_notice() -> void:
    if mako_active():OS.create_process("/usr/bin/makoctl",["restore"])

func tray_entries() -> Array:
    # Off the UI thread. A paused application cannot hold up the panel
    # for the sum of every registered item's D-Bus timeout.
    var result:Array=[]
    var deadline:=Time.get_ticks_msec()+400
    for item in tray_items():
        var label:=tray_name(item) if Time.get_ticks_msec()<deadline else str(item.bus).right(42)
        result.append({"id":item,"label":label})
    return result

func tray_items() -> Array:
    var items:Variant=_property("org.kde.StatusNotifierWatcher","/StatusNotifierWatcher","org.kde.StatusNotifierWatcher","RegisteredStatusNotifierItems")
    var result:Array=[]
    if not items is Array:return result
    for item in items.slice(0,32):
        if not item is String or item.length()>320 or item.begins_with("-"):continue
        var offset:int=item.find("/")
        var bus:String=item.left(offset) if offset>0 else item
        var path:String=item.substr(offset) if offset>0 else "/StatusNotifierItem"
        if bus.is_empty() or not bus.contains(".") or not path.begins_with("/"):continue
        result.append({"bus":bus,"path":path})
    return result

func tray_name(item:Dictionary) -> String:
    # Only the app ID, never an active document title or tooltip.
    var id:Variant=_property(item.bus,item.path,"org.kde.StatusNotifierItem","Id")
    if id is String and id.strip_edges()!="":return id.strip_edges().left(48)
    return item.bus.get_slice("/",0).right(42)

func activate_tray(item:Dictionary) -> void:
    if not tray_items().has(item):return
    OS.create_process(DBUS,["--user","--auto-start=no","--timeout=1s","call",item.bus,item.path,"org.kde.StatusNotifierItem","Activate","ii","0","0"])

# FVPROV1 6590 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkYjFiNzVkYWQzYjczY2MyNTgwNDU4ZTU0NzdjYTg1YTc1YjcwOTJkNmJlNWJmZTBlNGFmYmVlOGVkYTZkOWNlIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3BfaG9zdC5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImE3YWE1YzBlYTNkOTQxODkyNWM3MzIyNzhmZjY5OTI0YmJmZGIzNWRmYjgwMjY0MThlZWJmMjNlMTBmNDNhNDcwYzUyNWU5Y2E5ZmM0MThlOGQ2Mjc3NzlkYzk0NTUxOTBlOTBlMWU4MGY3NTBkZmQyZjk4NGZmN2U4N2Q0NzA0In1dfV0= FVPROV1-END

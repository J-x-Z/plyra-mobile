# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Nested desktop integrations. Only window IDs matching this process and
## our exact, output-specific title may be placed or focused. No shell command,
## display configuration write, notification takeover or clipboard polling.
const NIRI:="/usr/bin/niri"
const SHELL:="/usr/bin/noctalia"
const DBUS:="/usr/bin/busctl"
const TABS:={"media":"media","volume":"audio","brightness":"monitor","network":"network",
    "bluetooth":"bluetooth","notifications":"notifications","battery":"power","clock":"calendar"}
var niri:=false
var panels:=false
var tray:=false
var has_media:=false
var has_bluetooth:=false

func _init() -> void:
    if OS.get_name()!="Linux" or DisplayServer.get_name().to_lower()!="wayland":return
    niri=not OS.get_environment("NIRI_SOCKET").is_empty() and FileAccess.file_exists(NIRI)
    # A standalone login never starts or contacts a second shell. Opt-in
    # IPC remains available when deliberately testing inside an existing Niri.
    panels=niri and OS.get_environment("PLYRA_USE_NOCTALIA")=="1" and OS.get_environment("PLYRA_MOBILE_LOGIN").is_empty() and FileAccess.file_exists(SHELL) and not _run(SHELL,["msg","config-get","bar.default.end"]).is_empty()
    if niri and OS.get_environment("PLYRA_MOBILE_LOGIN")==str(OS.get_process_id()):
        has_media=FileAccess.file_exists("/usr/bin/playerctl")
        has_bluetooth=FileAccess.file_exists("/usr/bin/kcmshell6") and FileAccess.file_exists("/usr/lib/qt6/plugins/plasma/kcms/systemsettings/kcm_bluetooth.so")
    tray=FileAccess.file_exists(DBUS) and not OS.get_environment("DBUS_SESSION_BUS_ADDRESS").is_empty()

func _run(binary:String,args:Array) -> String:
    var lines:Array=[]
    var argv:Array=[binary]+args
    var status:=OS.execute("/usr/bin/timeout",PackedStringArray(["1s"]+argv),lines,false)
    if status!=0 or lines.size()!=1 or lines[0].length()>1048576:return ""
    return str(lines[0]).strip_edges()

func _read(what:String) -> Variant:
    if not niri:return null
    var text:=_run(NIRI,["msg","--json",what])
    return null if text.is_empty() else JSON.parse_string(text)

func topology() -> Dictionary:
    var raw:Variant=_read("outputs")
    var out:Dictionary={}
    if not raw is Dictionary:return out
    for name in raw:
        var logical:Variant=raw[name].get("logical")
        if not logical is Dictionary or not name is String or not name.is_valid_filename() or name.begins_with("-"):continue
        var extent:=Vector2(logical.get("width",0),logical.get("height",0))
        if extent.x<240 or extent.y<240:continue
        out[name]={"size":extent,"origin":Vector2(logical.x,logical.y),"scale":float(logical.get("scale",1.))}
    return out

func workspaces() -> Array:
    var pages:Variant=_read("workspaces")
    if not pages is Array:return []
    var result:Array=[]
    for page in pages:
        if page is Dictionary and page.get("output") is String:
            result.append({"output":page.output,"index":int(page.idx),"id":int(page.id),"active":page.is_active,"focused":page.is_focused})
    return result

func own_windows(titles:Dictionary) -> Dictionary:
    var items:Variant=_read("windows")
    var result:Dictionary={}
    if not items is Array:return result
    for item in items:
        if item.get("pid")!=OS.get_process_id() or not item.get("title") is String:continue
        # Official editor binaries append this only to the root window.
        var caption:String=item.title.trim_suffix(" (DEBUG)") if OS.is_debug_build() else item.title
        if not titles.has(caption):continue
        var id:=int(item.id)
        if id>0:
            result[titles[caption]]={"id":id,"workspace":int(item.get("workspace_id",0)),"focused":item.get("is_focused",false)}
    return result

func place(titles:Dictionary,output:String,focus_only:=false) -> bool:
    if not niri or not titles.values().has(output):return false
    var ours:=own_windows(titles)
    if not ours.has(output):return false
    var args:=["msg","action","focus-window" if focus_only else "move-window-to-monitor","--id",str(ours[output].id)]
    if not focus_only:args.append(output)
    return OS.execute("/usr/bin/timeout",PackedStringArray(["1s",NIRI]+args))==0

func media(action:String) -> void:
    if has_media and action in ["previous","play-pause","next"]:
        OS.create_process("/usr/bin/playerctl",[action])

func panel(action:String) -> bool:
    if action=="bluetooth" and has_bluetooth:
        return OS.create_process("/usr/bin/kcmshell6",["kcm_bluetooth"])>0
    if not panels:return false
    var args:=["msg","panel-toggle"]
    if action in ["clipboard","session","control-center"]:args.append(action)
    elif TABS.has(action):args.append_array(["control-center",TABS[action]])
    else:return false
    return OS.create_process(SHELL,PackedStringArray(args))>0

func adjust(action:String,direction:int) -> bool:
    if not panels or action not in ["volume","brightness"] or not direction:return false
    return OS.create_process(SHELL,["msg",action+("-up" if direction>0 else "-down")])>0

func system_overview() -> void:
    if niri:OS.create_process(NIRI,["msg","action","toggle-overview"])

func show_workspace(index:int) -> void:
    if niri and index>0 and index<=999:OS.create_process(NIRI,["msg","action","focus-workspace",str(index)])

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

# FVPROV1 8136 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI3ODU2N2ZkOWQwMDQ2ZTk3YThkMGNhZGE1M2YwY2UxYWVkMzQ3OGRjMTE4MGI2OTliYWNhZDgyMmU0NzVmNTgwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3BfaG9zdC5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjI3Zjk4YTYwY2E3NWI1MmQxOGE1YTQwNjk4NTBhNDE2M2I5MjU4NDI3ZWM1YjVmZDJhNmFjZDk5YWQ4YTk5MTA1NDg4MzdiZDUwOWUwZjY1ZmRmOTFmYWYyODAyYjZkZDc1OWU1NTZkY2JlMmMxNWM4OTJkMTUzOTY5OGNjZTA2In1dfV0= FVPROV1-END

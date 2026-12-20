# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Run with --headless --path prototypes/mobile-shell --script res://tests/desktop_interactions.gd
const Keys=preload("res://desktop/desktop_keys.gd")
const Form=preload("res://desktop/form_factor.gd")
const Grid=preload("res://desktop/desktop_grid.gd")
const Space=preload("res://desktop/desktop_space.gd")
const Folders=preload("res://scripts/live_folders.gd")
const Codec=preload("res://scripts/storage/preferences_codec.gd")
const Hub=preload("res://desktop/display_hub.gd")
class Recorder extends "res://desktop/click_feedback.gd":
    var events:Array=[]
    func _write(code:int)->void:events.append(code-48)

var failures:Array=[]
var count:=0

func check(ok:bool,label:String)->void:
    count+=1
    if not ok:failures.append(label)

func key(code:Key,down:=true,shift:=false,echo:=false)->InputEventKey:
    var event:=InputEventKey.new()
    event.physical_keycode=code
    event.pressed=down
    event.shift_pressed=shift
    event.echo=echo
    return event

func shortcuts()->void:
    var k:=Keys.new()
    check(k.feed(key(KEY_META))==Keys.HANDLED,"no Start on press")
    check(k.feed(key(KEY_META,false))=="start","one Start on release")
    k.feed(key(KEY_META))
    check(k.feed(key(KEY_RIGHT,true,true))=="move_right","shift direction")
    check(k.feed(key(KEY_RIGHT,true,true,true))=="move_right","repeat direction")
    k.feed(key(KEY_RIGHT,false))
    check(k.feed(key(KEY_META,false))==Keys.HANDLED,"known chord suppresses Start")
    k.feed(key(KEY_META))
    check(k.feed(key(KEY_Y)).is_empty(),"other shortcuts pass through")
    k.feed(key(KEY_Y,false))
    check(k.feed(key(KEY_META,false))==Keys.HANDLED,"unknown chord suppresses Start")
    k.feed(key(KEY_META))
    k.feed(InputEventMouseButton.new())
    check(k.feed(key(KEY_META,false))==Keys.HANDLED,"mouse chord suppresses Start")
    k.feed(key(KEY_META))
    k.reset()
    check(k.feed(key(KEY_META,false))==Keys.HANDLED,"loss of focus disarms")
    check(k.feed(key(KEY_F12)).is_empty(),"fallback opt in")
    k.reset()
    k.fallback=true
    k.feed(key(KEY_F12))
    check(k.feed(key(KEY_F12,false))=="start","fallback on release")

func output_policy()->void:
    for v in [Vector2(1280,2772),Vector2(2772,1280),Vector2(430,930),Vector2(930,430)]:
        check(Form.choose(v,1.,96.)==Form.PHONE,"handset "+str(v))
    for v in [Vector2(1280,720),Vector2(1920,1080),Vector2(1080,1920),Vector2(3440,1440)]:
        check(Form.choose(v,1.,96.)==Form.DESK,"monitor "+str(v))
    check(Form.choose(Vector2(1280,2772),3.,430.)==Form.PHONE,"dense touch panel")
    check(Form.choose(Vector2(1280,655),1.,96.,Form.AUTO,Form.PHONE)==Form.PHONE,"hysteresis")
    check(Form.choose(Vector2(390,844),1.,96.,Form.DESK)==Form.DESK,"manual override")
    var wide:=Grid.plan(Vector2(1920,1080),1.)
    check(wide.apps>Grid.plan(Vector2(1280,720),1.).apps and wide.rows<=10,"adapt tile capacity")
    check(Grid.plan(Vector2(3840,2160),2.)==wide,"same effective pixels")
    var hub:=Hub.new()
    var a:=Window.new()
    var b:=Window.new()
    hub.windows={"a":a,"b":b}
    hub.modes={"a":Form.DESK,"b":Form.DESK}
    hub.primary="a"
    hub._placed=true
    a.visible=true
    b.visible=true
    hub.pointer_entered("a")
    hub.pointer_entered("b")
    hub.pointer_left("a")
    check(hub.start_target("a")=="b" and hub.primary=="a","last actual entry wins")
    hub.pointer_left("b")
    check(hub.start_target("a")=="a","unowned pointer fallback")
    hub.pointer_entered("b")
    hub.modes.b=Form.PHONE
    check(hub.start_target("a")=="a","avoid redirect to a phone UI")
    a.free()
    b.free()
    hub.free()

func spatial()->void:
    var d:=Space.new()
    d.resize(Vector2(1920,1080))
    var ids:=[]
    for app in ["notes","chat","settings"]:
        var id:=d.launch(app)
        check(id>=0 and d.finish_launch(id),"open "+app)
        ids.append(id)
    check(d.lanes==[ids] and d.camera_offset.x>0 and d.camera_offset.y==0,"third window extends row")
    var first:Vector2=d.windows[ids[0]].size
    check(first==d.windows[ids[2]].size and first.y==d.display_area().size.y-2*d._gap(),"stable first tile")
    check(d.next_id_in_direction(ids[1],Vector2i.RIGHT)==ids[2],"reach column beyond screen")
    check(d.scroll_goal(Vector2(9999,0))==d.camera_offset and d.scroll_goal(Vector2(-9999,0)).is_zero_approx(),"wheel limits")
    d.relocate(ids[2],Vector2i.DOWN)
    check(d.lanes==[[ids[0],ids[1]],[ids[2]]] and d.camera_offset.y>0,"intentional row")
    check(d.windows[ids[0]].size==first and d.windows[ids[2]].size==first,"no resize on vertical move")
    check(d.next_id_in_direction(ids[0],Vector2i.DOWN)==ids[2],"focus next row")
    check(d.next_id_in_direction(ids[1],Vector2i.RIGHT)==-1,"no wrap")
    d.relocate(ids[2],Vector2i.UP)
    check(d.lanes==[ids],"merge back into the matching column")
    d.toggle_detached(ids[1])
    check(d.detached.has(ids[1]) and d._slot(ids[1]).y==-1,"detach")
    d.toggle_detached(ids[1])
    check(d._slot(ids[1])==Vector2i(1,0),"rejoin")
    d.pan(Vector2(-153,64))
    var original:=d.camera_offset
    var active:=d.focused
    d.return_home()
    d.show_workspace(active,false)
    check(d.camera_offset==original and d.focused==active,"Start transfer preserves camera and focus")
    var restored:=d.parse_snapshot(d.snapshot())
    check(restored.ok,"desktop uses existing layout schema")
    d.change_width(active,"widen")
    var before:float=d.windows[active].size.x
    var saved:=d.parse_snapshot(d.snapshot())
    var next:=Space.new()
    next.windows=saved.windows
    next._restore_lanes()
    next._restore_lanes()
    next.resize(Vector2(1920,1080))
    check(next.lanes==d.lanes and is_equal_approx(next.windows[active].size.x,before),"restore custom width once without duplicating lanes")
    next.resize(Vector2(2560,1440))
    check(absf(next.windows[active].size.x-((2560-next._gap())*.6-next._gap()))<2.,"scale restored width on another monitor")

func canvas()->void:
    var d:=Space.new()
    d.storage_path="user://verification-test-canvas-%d.json"%OS.get_process_id()
    if FileAccess.file_exists(d.storage_path):
        check(false,"unique canvas profile")
        return
    check(d.restore(),"fresh canvas profile")
    d.resize(Vector2(1440,900))
    var ids:=[]
    for app in ["calculator","weather","clock","settings","calendar","notes"]:
        var id:=d.launch(app)
        check(id>0 and d.finish_launch(id),"canvas launch "+app)
        ids.append(id)
    var fixed:=d.windows[ids[0]].position as Vector2
    var destination:=Vector2(-177408.,-135060.)
    var p:=destination-d.camera_offset+d.display_area().get_center()
    check(d.place_tile(ids[5],d.drop_target(ids[5],p)),"place beyond former pan limit")
    check(d.windows[ids[5]].position.distance_to(destination)<1. and d.windows[ids[0]].position==fixed,"isolated position leaves first group intact")
    check(d.display_area().encloses(d.visible_rect(ids[5])),"reach negative coordinates")
    var target:=Vector2(156788.,131412.)
    d.settle_camera(target,true)
    var local:=d.launch("files")
    check(d.finish_launch(local) and d.windows[local].position.distance_to(target)<1.,"new launch at chosen location")
    var sibling:=d.launch("chat")
    d.finish_launch(sibling)
    check(d.lanes[d._slot(local).y]==[local,sibling],"next open grows local group")
    var left:Vector2=d.windows[local].position
    var delta:=Vector2(3840,1920)
    d.pan(-delta)
    check(d.windows[local].position==left and d.visible_center()==-1,"camera pans without moving a window")
    d.toggle_detached(sibling)
    d.move_window(sibling,Vector2(42,-34))
    var old_scale:=d.pitch()
    var expected:Vector2=d.camera_offset/old_scale
    var path:=d.storage_path
    check(d.save()==OK,"canvas saved atomically")
    var next:=Space.new()
    next.storage_path=path
    var valid:=next.restore()
    check(valid and next.resumed_canvas,"load saved canvas")
    if valid and next.resumed_canvas:
        next.resize(Vector2(1920,1080))
        check(next.lanes==d.lanes and next.detached.has(sibling) and next.focused==sibling,"restore group membership and floating client")
        check(expected.distance_to(next.camera_offset/next.pitch())<.002,"camera survives output resize")
        check((d.windows[local].position/old_scale).distance_to(next.windows[local].position/next.pitch())<.002,"negative and positive group positions retain scale")
        var malformed:=Space.Canvas.encode(next)
        malformed.groups.append(malformed.groups.front().duplicate())
        check(Space.Canvas.decode(next,malformed).is_empty(),"reject multiply-owned tile")
        var duplicate:=Space.Canvas.encode(next)
        duplicate.camera=[INF,0]
        check(Space.Canvas.decode(next,duplicate).is_empty(),"reject nonfinite coordinates")
        for id in next.windows:
            for other in next.windows:
                if other<=id or next.detached.has(id) or next.detached.has(other):continue
                check(not next.visible_rect(id).intersects(next.visible_rect(other)),"tiled clients never overlap")
    if FileAccess.file_exists(path):DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func legacy_canvas()->void:
    var old:=Space.new()
    var suffix:="-probe-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
    var path:="user://desktop-layout-v1"+suffix
    var dest:="user://desktop-canvas-v1"+suffix
    if FileAccess.file_exists(path) or FileAccess.file_exists(dest):
        check(false,"unique migration profile")
        return
    old.resize(Vector2(1366,768))
    for app in ["notes","chat","weather"]:
        var id:=old.launch(app)
        old.finish_launch(id)
    old.relocate(old.focused,Vector2i.DOWN)
    var text:=JSON.stringify(old.snapshot())
    var written:=Space.Store.write_text(path,text,32768,Space.Store.MISSING)
    check(written.error==OK,"create disposable legacy fixture")
    if written.error!=OK:return
    var first:=Space.new()
    first.storage_path=dest
    check(first.restore() and first.lanes==old.lanes and not first.resumed_canvas,"import prior desktop layout for this output")
    first.resize(Vector2(1366,768))
    check(first.save()==OK and first.storage_path==dest,"new canvas stores independently")
    var again:=Space.new()
    again.storage_path=dest
    check(again.restore() and again.resumed_canvas and again.lanes==old.lanes,"new file takes precedence")
    check(Space.Store.read_text(path).text==text,"legacy rollback bytes preserved")
    var broken:=Space.Store.write_text(dest,"{}",32768,again.storage_fingerprint)
    check(broken.error==OK,"stage invalid canvas")
    var corrupt:=Space.new()
    corrupt.storage_path=dest
    check(not corrupt.restore() and corrupt.save()==ERR_FILE_CORRUPT and Space.Store.read_text(dest).text=="{}","no overwrite or silent legacy fallback after corruption")
    for file in [dest,path]:
        if FileAccess.file_exists(file):DirAccess.remove_absolute(ProjectSettings.globalize_path(file))

func folders()->void:
    var f:=Folders.new()
    var prefs:=Codec.defaults()
    var items:Array=[]
    var positions:={}
    var sizes:={}
    var keys:Array=Grid.DefaultTiles.SPANS.keys()
    for i in 64:keys.append("external:linux-desktop:desktop.entry%d"%i)
    for i in keys.size():
        var id:String=keys[i]
        positions[id]={"column":i*2,"row":0}
        sizes[id]=2
        items.append({"key":id,"kind":"external" if id.begins_with("external:") else "builtin","backend_id":"linux-desktop"})
    var large:=Codec.update_known(Codec.default_document(),{"home_tile_positions":positions,"home_tile_sizes":sizes})
    check(large.ok and Codec.decode(large.text).ok,"full desktop layout roundtrip")
    var overflow:=sizes.duplicate()
    overflow["external:linux-desktop:more"]=2
    check(not Codec.update_known(Codec.default_document(),{"home_tile_sizes":overflow}).ok,"81st entry rejected")
    f.project(items,prefs,{},false,true)
    check(f.visible.is_empty(),"no grouping during discovery")
    var projected:=f.project(items,prefs,{},true,true)
    check(f.visible.size()==1 and projected.size()==Grid.DefaultTiles.SPANS.size()+1,"group unillustrated software")
    var change:=f.include_in_layout({"home_tile_positions":positions,"home_tile_sizes":sizes})
    var saved:=Codec.update_known(Codec.default_document(),change)
    check(saved.ok and Codec.decode(saved.text).ok,"layout plus folders roundtrip")
    if not saved.ok:return
    prefs=Codec.decode(saved.text).preferences
    f.project(items,prefs,{},true,true)
    prefs.home_folders=f.join("builtin:chat","builtin:notes")
    f.project(items,prefs,{},true,true)
    check(f.visible.size()==2 and f.visible.has("builtin:notes"),"manual and collected folders coexist")
    prefs.home_folders=f.change("builtin:notes","earlier","builtin:chat")
    f.project(items,prefs,{},true,true)
    check(f.visible["builtin:notes"].members[0]=="builtin:chat","reorder keeps anchor")
    prefs.home_folders=f.change("builtin:notes","extract","builtin:chat")
    projected=f.project(items,prefs,{},true,true)
    check(not f.visible.has("builtin:notes") and projected.size()==Grid.DefaultTiles.SPANS.size()+1,"extract restores pins")
    prefs.home_folders.groups[0].members.append("builtin:chat")
    check(not Codec.update_known(Codec.default_document(),{"home_folders":prefs.home_folders}).ok,"duplicate membership rejected")

func click_feedback()->void:
    var feedback:=Recorder.new()
    var e:=InputEventMouseButton.new()
    e.button_index=MOUSE_BUTTON_LEFT
    e.window_id=4
    e.device=3
    e.pressed=true
    feedback.observe(e,4)
    check(feedback.events.is_empty(),"off by default")
    feedback.running=true
    feedback.observe(e,8)
    e.device=InputEvent.DEVICE_ID_EMULATION
    feedback.observe(e,4)
    e.device=3
    e.button_index=MOUSE_BUTTON_WHEEL_DOWN
    feedback.observe(e,4)
    check(feedback.events.is_empty(),"no other window, synthesized input or wheel")
    e.button_index=MOUSE_BUTTON_LEFT
    feedback.observe(e,4)
    feedback.observe(e,4)
    e.button_index=MOUSE_BUTTON_RIGHT
    feedback.observe(e,4)
    feedback.release(8)
    e.device=7
    e.pressed=false
    feedback.observe(e,4)
    check(feedback.events==[1,3],"deduplicate and keep originating device")
    e.device=3
    feedback.observe(e,4)
    feedback.release(4)
    check(feedback.events==[1,3,1,0],"release held buttons on focus loss")
    feedback.close(114)
    check(not feedback.running and feedback.description(true)=="Missing udev rule","feedback distinguishes a missing rule")
    feedback.close(112)
    check(feedback.description(false)=="事件节点没有读取权限","feedback shows missing read access")
    feedback.close()
    check(feedback.description(true)=="Off" and feedback._mask==0,"disable retires state")

func quick_controls()->void:
    var sheet:=preload("res://scripts/system_chrome_view.gd").new()
    root.add_child(sheet)
    var prefs:=Codec.defaults()
    var status:={"status":"ready","sequence":1,"values":{"battery":{"percent":91,"charging":false}},"capabilities":{"battery":{"read":true}}}
    sheet.set_layout(Rect2(0,0,1280,720),1.)
    sheet.prepare_shortcuts(prefs)
    var button:=sheet.find_child("QuickApp_clock",true,false)
    var time:=Time.get_datetime_dict_from_system()
    check(button!=null and not sheet.visible and sheet.signature==0,"no hidden device refresh")
    sheet.present("controls")
    sheet.refresh([],[],status,prefs,time)
    var battery:=sheet.find_child("SystemBattery",true,false)
    var first:=sheet.signature
    status.sequence=2
    status.values.battery.percent=72
    sheet.refresh([],[],status,prefs,time)
    var updated:=sheet.find_child("SystemBattery",true,false)
    check(button==sheet.find_child("QuickApp_clock",true,false) and sheet.signature>first,"status does not retire a shortcut press")
    check(updated!=null and updated!=battery and updated.heading.text=="72%","device details still refresh")
    prefs.dark=not prefs.dark
    sheet.refresh([],[],status,prefs,time)
    check(button!=sheet.find_child("QuickApp_clock",true,false),"appearance change invalidates shortcut theme")
    check(sheet.find_children("QuickActions","",true,false).size()==1,"one quick grid after theme change")
    root.remove_child(sheet)
    sheet.free()

func _initialize()->void:call_deferred("run")

func login_policy()->void:
    var policy:=preload("res://desktop/desktop_policy.gd").new()
    policy.managed=false
    policy.from_time=1000
    policy.until=1000+604800
    check(not policy.grace(1000),"portable desktop never pauses automatic locking")
    policy.managed=true
    check(not policy.grace(999) and policy.grace(1000),"temporary policy start")
    check(policy.grace(605799) and not policy.grace(605800),"temporary policy deadline")
    policy.until+=1
    check(not policy.grace(1042),"an extended window is invalid")
    check(not policy.choose(2,0) and not policy.choose(-1,15),"no permanent lock bypass")
    check(not policy.run("logout-all"),"unrecognized session actions rejected")

func popup_guard()->void:
    const Shell=preload("res://scripts/shell.gd")
    var tips:=PopupPanel.new()
    tips.theme_type_variation=&"TooltipPanel"
    tips.mouse_passthrough=true
    tips.unfocusable=true
    tips.popup_window=false
    check(Shell._passive_tooltip(tips),"a Godot tooltip must not consume a tile tap")
    tips.mouse_passthrough=false
    check(not Shell._passive_tooltip(tips),"interactive popups still block underlying clicks")
    var menu:=PopupMenu.new()
    check(not Shell._passive_tooltip(menu),"context menu stays modal")
    menu.free()
    tips.free()

func run()->void:
    popup_guard()
    login_policy()
    quick_controls()
    click_feedback()
    shortcuts()
    output_policy()
    spatial()
    canvas()
    legacy_canvas()
    folders()
    print("DESKTOP_INTERACTIONS ",count," failed=",failures)
    quit(0 if failures.is_empty() else 1)

# FVPROV1 17969 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI1MjUzM2E5Y2Q4NjU0ODkxMzY0NDkwYmZlMTUxYjhjY2RmODNlMGY5NzFiMzFmNGI0OTU0ZjY1YTE5M2U1MTUwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC90ZXN0cy9kZXNrdG9wX2ludGVyYWN0aW9ucy5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjMwODBiY2ZmM2I5ODc4OWYzMjE3MzNmZDQ4NWE2MTIzOWI0M2U1N2NhOGY4MTExYThkYzBjODUzNzZhZTM0YzE2NWJiZThiN2JhMTJhMmIzNzFjZDRlMzkzZjM3Y2JjOGYwZmIxMTRiMTBmZmU4OTQ5MWU2MzhlNTVjZWZmMDA0In1dfV0= FVPROV1-END

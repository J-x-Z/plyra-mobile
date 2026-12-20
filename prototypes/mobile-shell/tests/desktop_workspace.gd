# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Desktop integration in a disposable --verify profile. Inject into this
## Window only. This exercises the real shell, not a second input dispatcher.
const Hub=preload("res://desktop/display_hub.gd")
var hub
var s
var d
var failures:Array[String]=[]
var checks:=0
var shots:=""

func _initialize() -> void:
    run.call_deferred()

func check(ok:bool,label:String) -> void:
    checks+=1
    if not ok:
        failures.append(label)
        print("FAIL ",label)

func wait(t:=.26) -> void:
    await create_timer(t).timeout

func snap(label:String) -> void:
    if shots.is_empty() or DisplayServer.get_name()=="headless":return
    await RenderingServer.frame_post_draw
    var image:=root.get_texture().get_image()
    check(image.save_png(shots.path_join(label+".png"))==OK,"capture "+label)

func key(code:Key,down:bool,meta:=false,shift:=false) -> void:
    var e:=InputEventKey.new()
    e.window_id=root.get_window_id()
    e.keycode=code
    e.physical_keycode=code
    e.pressed=down
    e.meta_pressed=meta
    e.shift_pressed=shift
    root.push_input(e,true)

func tap(code:Key) -> void:
    key(code,true)
    key(code,false)

func chord(code:Key,shift:=false) -> void:
    key(KEY_META,true,true)
    if shift:key(KEY_SHIFT,true,true,true)
    key(code,true,true,shift)
    key(code,false,true,shift)
    if shift:key(KEY_SHIFT,false,true)
    key(KEY_META,false)

func mouse(p:Vector2,down:bool,b:=MOUSE_BUTTON_LEFT,shift:=false) -> void:
    var e:=InputEventMouseButton.new()
    e.window_id=root.get_window_id()
    e.position=p
    e.global_position=p
    e.button_index=b
    e.pressed=down
    e.shift_pressed=shift
    e.button_mask=MOUSE_BUTTON_MASK_LEFT if down and b==MOUSE_BUTTON_LEFT else 0
    root.push_input(e,true)

func click(p:Vector2,b:=MOUSE_BUTTON_LEFT,shift:=false) -> void:
    mouse(p,true,b,shift)
    mouse(p,false,b,shift)

func drag(a:Vector2,b:Vector2,drop:=true) -> void:
    mouse(a,true)
    var e:=InputEventMouseMotion.new()
    e.window_id=root.get_window_id()
    e.position=b
    e.global_position=b
    e.relative=b-a
    e.button_mask=MOUSE_BUTTON_MASK_LEFT
    root.push_input(e,true)
    if drop:mouse(b,false)

func center(id:int) -> Vector2:
    return s.views[id].get_global_rect().get_center()

func pan(a:Vector2,b:Vector2) -> void:
    mouse(a,true,MOUSE_BUTTON_RIGHT)
    var e:=InputEventMouseMotion.new()
    e.window_id=root.get_window_id()
    e.position=b
    e.relative=b-a
    e.button_mask=MOUSE_BUTTON_MASK_RIGHT
    root.push_input(e,true)
    mouse(b,false,MOUSE_BUTTON_RIGHT)

func canvas_navigation() -> void:
    var area:Rect2=d.display_area()
    var pixel:Vector2=area.position+area.size*Vector2(.38,.41)
    var was:Vector2=d.point_in_world(pixel)
    key(KEY_META,true,true)
    click(pixel,MOUSE_BUTTON_WHEEL_DOWN)
    check(s.atlas.active and s.atlas.plane.scale.x>.8 and s.atlas.world_at(pixel).distance_to(was)<.3,"continuous zoom from desktop")
    click(pixel,MOUSE_BUTTON_WHEEL_UP)
    key(KEY_META,false)
    await wait()
    check(not s.atlas.active and d.point_in_world(pixel).distance_to(was)<.5 and d.mode==d.TILING,"zoom to client at same pixel")
    var fixed:Dictionary=d.snapshot().duplicate(true)
    chord(KEY_TAB)
    await wait()
    var previous:Vector2=s.atlas.world_at(area.get_center())
    pan(area.get_center(),area.get_center()-area.size*Vector2(.43,.32))
    check(previous.distance_to(s.atlas.world_at(area.get_center()))>area.size.x*.4,"free two-axis grab even over a client")
    var landing:=area.position+area.size*Vector2(.82,.72)
    check(s.atlas.pick(landing)<0,"landing in open space")
    var target:Vector2=s.atlas.world_at(landing)
    click(landing)
    await wait()
    check(not s.atlas.active and d.camera_offset.distance_to(target)<.5 and d.placement.is_finite(),"open exact viewport under pointer")
    check(d.snapshot().windows==fixed.windows,"camera gestures do not change application geometry")
    var before:int=d.windows.size()
    chord(KEY_Q)
    check(d.windows.size()==before,"cannot close an invisible owner")
    chord(KEY_LEFT,true)
    check(d.snapshot().windows==fixed.windows and d.camera_offset.distance_to(target)<.5,"cannot rearrange an invisible owner")
    check(d.next_id_in_direction(-1,Vector2i.LEFT)>0,"navigate from empty space")
    s._launch(-1,false,"builtin:notes",Rect2(40,60,80,80))
    await wait(.48)
    check(d.windows.size()==before+1 and d.windows[d.focused].position.distance_to(target)<1.,"open an app in the new group")
    var added:int=d.focused
    chord(KEY_TAB)
    await wait()
    check(s.atlas.active and area.encloses(s.views[added].get_global_rect()),"fit includes far group")
    await snap("canvas")
    var near:=area.position+area.size*Vector2(.21,.76)
    drag(center(added),near,false)
    check(s.atlas._plan.new and s.atlas._plan.mark.has_area(),"outline of snapped window")
    var predicted:Vector2=d.point_in_world(s.atlas._plan.mark.get_center())
    mouse(near,false)
    await wait()
    check(d.windows[added].position.distance_to(predicted)<1.,"release matches visible preview")
    var at:=Vector2(area.position.x+2,area.get_center().y)
    var start:Vector2=s.atlas.world_at(at)
    drag(center(added),at,false)
    await wait(.34)
    var world:Vector2=s.atlas.world_at(at)
    check(world.x<start.x-40 and is_equal_approx(world.y,start.y),"edge pan while holding a window")
    # Horizontal edge travel can still snap vertically to an existing row.
    # Compare with the visible landing outline as well as the raw pointer.
    var edge_anchor:Vector2=d.point_in_world(s.atlas._plan.mark.get_center())
    check(s.atlas._plan.new and absf(edge_anchor.x-world.x)<1. and absf(edge_anchor.y-world.y)<=maxf(32*d.unit,18*d.unit/s.atlas.plane.scale.x)+1.,"edge drop keeps horizontal position and respects row snap distance")
    mouse(at,false)
    await wait()
    check(not s.atlas.is_processing() and d.windows[added].position.distance_to(edge_anchor)<1.,"free drop beyond the previous left edge")
    tap(KEY_HOME)
    await wait()
    await snap("placed")
    var selected_center:=center(added)
    s.atlas.zoom_at(selected_center,.012)
    var near_dot:=center(added)-Vector2(11,0)
    check(not s.views[added].get_global_rect().has_point(near_dot) and s.atlas.pick(near_dot)==added,"distant tile retains a pointer hit area")
    check(s.atlas.bar._buttons.fit.text=="<1%","sub-percent zoom readout")
    tap(KEY_HOME)
    await wait()
    tap(KEY_ENTER)
    await wait()
    check(not s.atlas.active and d.focused==added and area.encloses(d.visible_rect(added)),"return from the distant group")
    var old:Vector2=d.camera_offset
    tap(KEY_META)
    await wait()
    tap(KEY_META)
    await wait()
    check(d.camera_offset.is_equal_approx(old) and d.mode==d.TILING,"Start leaves the canvas in place")

func finish() -> void:
    if s.atlas.active:s._leave_map(-1)
    for id in d.windows.keys():s._close_window(id)
    await wait(.2)
    hub.queue_free()
    await process_frame
    await process_frame
    print("DESKTOP_WORKSPACE ",checks," failed=",failures)
    quit(0 if failures.is_empty() else 1)

func run() -> void:
    if not "--verify" in OS.get_cmdline_user_args() or not "--plyra-desktop" in OS.get_cmdline_user_args():
        quit(2)
        return
    shots=OS.get_environment("PLYRA_OVERVIEW_SHOTS")
    if DisplayServer.get_name()=="headless":root.size=Vector2i(1440,900)
    hub=Hub.new()
    root.add_child(hub)
    current_scene=hub
    await wait(.5)
    s=hub.front()
    if not s._foreground_available():
        s.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
        s._window_focus_entered()
        await wait(.13)
    d=s.desk
    var map:Button=s.strip._buttons.overview
    check(s.empty_desk and d.windows.is_empty() and map.is_visible_in_tree(),"visible entry at login")
    click(map.get_global_rect().get_center())
    await wait(.1)
    check(s.atlas.active and s.atlas.bar.open.is_visible_in_tree(),"empty desktop overview")
    await snap("empty")
    click(s.atlas.bar.open.get_global_rect().get_center())
    await wait()
    check(not s.atlas.active and s.home_contents.visible,"empty action reveals Start")
    tap(KEY_META)
    await wait(.1)
    check(s.empty_desk and not s.home_contents.visible,"bare Super still dismisses Start")
    var ids:=[]
    var extent:=Vector2.ZERO
    for name in ["weather","calculator","settings","calendar","clock"]:
        s._launch(-1,false,"builtin:"+name,Rect2(36,70,94,94))
        await wait(.45)
        if d.windows.size()!=ids.size()+1:
            check(false,"open "+name)
            await finish()
            return
        ids.append(d.focused)
        if ids.size()==1:extent=d.windows[ids[0]].size
        check(d.windows[ids[0]].size==extent and d.lanes==[ids],"no auto wrap: "+name)
        check(d.display_area().grow(.5).encloses(d.visible_rect(d.focused)),"new window revealed: "+name)
    var end:Vector2=d.camera_offset
    check(end.x>0 and is_zero_approx(end.y),"scroll beyond one display")
    await snap("tiling")
    var point:Vector2=d.display_area().get_center()
    click(point,MOUSE_BUTTON_WHEEL_DOWN,true)
    await wait()
    check(d.camera_offset.is_equal_approx(end),"stop at last column")
    for i in 3:click(point,MOUSE_BUTTON_WHEEL_UP,true)
    await wait()
    check(absf(d.camera_offset.x-maxf(0,end.x-444*d.unit))<.1,"high rate Shift+wheel retargets")
    chord(KEY_TAB)
    await wait()
    check(s.atlas.active and not s.home_contents.visible,"Super+Tab")
    check(RenderingServer.frame_pre_draw.is_connected(s.windows_layer.prepare),"camera preserves render callback")
    # Dummy rendering has no frame_pre_draw tick. Run that pass explicitly.
    if DisplayServer.get_name()=="headless":s.windows_layer.prepare()
    else:await RenderingServer.frame_post_draw
    for id in ids:
        var view:Control=s.views[id]
        var box:=view.get_global_rect()
        check(d.display_area().encloses(box) and s.atlas.pick(box.get_center())==id,"mapped client "+str(id))
        var material:=view.get_node_or_null("UIAcrylicSurface")
        if material!=null:check(material.is_visible_in_tree(),"off-screen material "+str(id))
    await snap("overview")
    var anchor:=center(ids[2])
    var before:Vector2=s.atlas.plane.get_global_transform().affine_inverse()*anchor
    click(anchor,MOUSE_BUTTON_WHEEL_UP)
    var after:Vector2=s.atlas.plane.get_global_transform().affine_inverse()*anchor
    check(before.distance_to(after)<.05,"zoom preserves pointer")
    tap(KEY_HOME)
    await wait()
    var last:Rect2=s.views[ids[4]].get_global_rect()
    drag(center(ids[0]),last.get_center()+Vector2(last.size.x*.35,0),false)
    check(d.lanes==[ids] and not s.atlas._plan.is_empty(),"preview is non-mutating")
    tap(KEY_ESCAPE)
    mouse(last.get_center(),false)
    check(d.lanes==[ids] and s.atlas.active,"cancel a pending drop")
    drag(center(ids[0]),last.get_center()+Vector2(last.size.x*.35,0))
    await wait()
    check(d.lanes==[[ids[1],ids[2],ids[3],ids[4],ids[0]]] and s.atlas.active,"insert at row end")
    var target:=Vector2(point.x,last.end.y+16*d.unit)
    drag(center(ids[2]),target,false)
    await snap("drop")
    mouse(target,false)
    await wait()
    check(d.lanes==[[ids[1],ids[3],ids[4],ids[0]],[ids[2]]],"drop into a new lane")
    check(d.windows[ids[2]].size.y==extent.y,"vertical lane preserves native height")
    check(absf(center(ids[2]).x-center(ids[4]).x)<1.,"new lane stays in drop column")
    await snap("rows")
    var destination:=center(ids[1])
    click(destination)
    check(not s.atlas.active and d.focused==ids[1],"hit test selects transformed client")
    await wait()
    check(d.camera_offset.is_zero_approx() and s.atlas.plane.scale==Vector2.ONE,"restore camera at selected tile")
    chord(KEY_DOWN)
    await wait()
    check(d.focused==ids[2] and d.camera_offset.y>0,"reach lower lane")
    chord(KEY_UP)
    await wait()
    check(d.focused==ids[4] and is_zero_approx(d.camera_offset.y),"return to aligned upper column")
    chord(KEY_LEFT)
    chord(KEY_LEFT)
    await wait()
    check(d.focused==ids[1] and d.camera_offset.is_zero_approx(),"interruptible focus flight")
    chord(KEY_O)
    await wait()
    tap(KEY_RIGHT)
    var focused:int=d.focused
    check(s.atlas.selected==ids[3] and d.focused==focused,"browse without switching client input")
    tap(KEY_ESCAPE)
    await wait()
    check(not s.atlas.active and d.focused==focused and d.camera_offset.is_zero_approx(),"Escape restores prior view")
    s._show_running_windows()
    await wait()
    check(s.atlas.active,"running windows entry")
    tap(KEY_RIGHT)
    tap(KEY_ENTER)
    await wait()
    check(not s.atlas.active and d.focused==ids[3],"Enter confirms navigation")
    var caption:Control=s.views[ids[3]].title_caption
    var first:Rect2=s.views[ids[1]].get_global_rect()
    drag(caption.get_global_rect().get_center(),first.position+first.size*Vector2(.25,.5))
    await wait(.1)
    check(d.lanes[0][0]==ids[3] and d.detached.is_empty(),"caption drag retiles without detaching")
    chord(KEY_DOWN,true)
    check(is_equal_approx(d.windows[ids[3]].position.y,d.windows[ids[2]].position.y)
        and d._slot(ids[3]).y!=d._slot(ids[2]).y,"move into free space alongside another group")
    chord(KEY_F,true)
    await wait(.35)
    check(d.mode==d.FULLSCREEN,"fullscreen shortcut")
    chord(KEY_TAB)
    await wait()
    check(s.atlas.active and d.mode==d.TILING,"overview from fullscreen")
    tap(KEY_ESCAPE)
    check(not s.atlas.active and d.mode==d.FULLSCREEN,"cancel restores fullscreen")
    chord(KEY_F,true)
    await wait(.32)
    await canvas_navigation()
    await finish()

# FVPROV1 13723 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIxZjRhYjRlM2Y5MzI4MmQ2OTMyM2UzYTBhNWIxYzQ1NmNkZmVmNWRlNTdjYThjZDI4MGU0MDkwMjU0MzQyNGY4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC90ZXN0cy9kZXNrdG9wX3dvcmtzcGFjZS5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6Ijk5NjUzZDYxN2ZiYTg1M2M2ODMwMjYyZTAzNTQwMDczYjZjZTgwZDllZGQ5NDdiZjhmZTBlOTdjNDQzYjQyNDQwZDU5OWVjOGQ4ZDFkNGZmZDg3YWM2MDM3NGJmYmYwYjJiMmMzOWE0ZTY4Y2Q3NTg2YTJkNzNhNDE2ZTlkNjAyIn1dfV0= FVPROV1-END

# SPDX-License-Identifier: GPL-3.0-only
extends "res://scripts/session_model.gd"
## Tiling is spatial. Lanes can grow in any direction. A camera is never a
## second window owner. All applications still use the shell's admission,
## native minimums, close handshake and document lifecycle.
const Canvas=preload("res://desktop/desktop_canvas.gd")
const DIRECTIONS := {"left":Vector2i.LEFT,"right":Vector2i.RIGHT,"up":Vector2i.UP,"down":Vector2i.DOWN}
const PRESETS := [1.0 / 3.0,.5,2.0 / 3.0,1.0]
var lanes:Array = []
# One origin per group, independent of every other row and of the camera.
var origins:Array[Vector2]=[]
var placement:=Vector2.INF
var _restored_scale:=Vector2.ZERO
var resumed_canvas:=false
var detached := {}
var ratios := {}
var remembered := {}
var minimums := {}
var unit := 1.0

func _init() -> void:
    storage_path = "user://desktop-canvas-v1.json"
    window_removed.connect(_forget)

func _forget(id:int) -> void:
    _unlink(id)
    ratios.erase(id)
    detached.erase(id)
    remembered.erase(id)
    minimums.erase(id)
    _layout()

func _slot(id:int) -> Vector2i:
    for y in lanes.size():
        var x:int = lanes[y].find(id)
        if x >= 0: return Vector2i(x,y)
    return Vector2i(-1,-1)

func _unlink(id:int) -> Vector2i:
    var cell := _slot(id)
    if cell.y >= 0:
        lanes[cell.y].remove_at(cell.x)
        if lanes[cell.y].is_empty():
            lanes.remove_at(cell.y)
            origins.remove_at(cell.y)
    return cell

func _insert(id:int,anchor:int) -> void:
    if _slot(id).y >= 0 or detached.has(id): return
    var cell := _slot(anchor)
    # A host compositor may give us only half a 1920px output. A 400dp
    # pane still has room for its title and regular editing controls.
    var span:=display_area().size.x/unit
    var count:=3 if span>=2080 else (2 if span>=838 else 1)
    # Only width depends on the output. Opening a third window never folds
    # the first two into a grid or changes the height of an existing client.
    ratios[id] = 1.0 / count
    if placement.is_finite() or (cell.y<0 and not lanes.is_empty()):
        var focus:=placement if placement.is_finite() else camera_offset
        var run:=Vector2(_width(id)+_gap(),pitch().y)/pitch()
        var desired:=focus/pitch()+(Vector2.ONE-run)*.5
        var at:=Canvas.vacancy(desired,run,_occupied())
        _add_lane(lanes.size(),at).append(id)
    elif cell.y<0:_add_lane(lanes.size(),Vector2.ZERO).append(id)
    else:lanes[cell.y].insert(cell.x+1,id)

func _add_lane(index:int,origin:Vector2) -> Array:
    var lane:=[]
    lanes.insert(index,lane)
    origins.insert(index,origin)
    return lane

func _gap() -> float:
    return roundf(12.0 * unit)

func pitch() -> Vector2:
    var gap:=_gap()
    return (display_area().size-Vector2.ONE*gap*2.).clamp(Vector2(120,120),Vector2(8192,8192))+Vector2.ONE*gap

func _width(id:int) -> float:
    var gap:=_gap()
    var room:=pitch().x-gap
    var minimum:Vector2=minimums.get(id,Vector2.ZERO)
    return clampf(roundf((room+gap)*ratios.get(id,.5)-gap),minf(room,maxf(minimum.x,300*unit)),room)

func _run(i:int,skip:=-1) -> Rect2:
    var width:=0.
    for id in lanes[i]:
        if id!=skip:width+=_width(id)+_gap()
    return Rect2(origins[i],Vector2(width/pitch().x,1.))

func _occupied(skip:=-1) -> Array[Rect2]:
    var result:Array[Rect2]=[]
    for i in lanes.size():
        var row:=_run(i,skip)
        if row.has_area():result.append(row)
    return result

func _layout() -> void:
    var gap:=_gap()
    var stride:=pitch()
    var base:=Vector2.ONE*gap-display_area().size*.5
    var placed:Array[Rect2]=[]
    # Reflow by spatial order, independent of dictionary/launch order.
    var order:=range(lanes.size())
    order.sort_custom(func(a,b):return origins[a]<origins[b])
    for i in order:
        var row:=Canvas.clear_right(_run(i),placed)
        placed.append(row)
        origins[i]=row.position
        var at:=base+(row.position*stride).round()
        for id in lanes[i]:
            var extent:=Vector2(_width(id),stride.y-gap)
            windows[id].position=at+extent*.5
            windows[id].size=extent
            at.x+=extent.x+gap

func reveal_goal(id:int) -> Vector2:
    var point:=camera_offset
    if not windows.has(id): return point
    var box := display_area()
    var rect := visible_rect(id,minimums.get(id,Vector2.ZERO))
    for axis in 2:
        var inset := minf(_gap(),maxf(0,(box.size[axis]-rect.size[axis])*.5))
        var target := clampf(rect.position[axis],box.position[axis]+inset,box.end[axis]-rect.size[axis]-inset)
        point[axis] = camera_offset[axis]+rect.position[axis]-target
    return point

func _reveal(id:int) -> void:
    camera_offset=reveal_goal(id)

func content_bounds() -> Rect2:
    var bounds:=Rect2()
    for id in windows:
        if id==launch_pending:continue
        var rect:=visible_rect(id,minimums.get(id,Vector2.ZERO))
        bounds=rect if not bounds.has_area() else bounds.merge(rect)
    return bounds

# Wheel input stops at the last useful pixel. An explicit canvas grab can
# still roam the free plane beyond it, including detached clients.
func scroll_goal(point:Vector2) -> Vector2:
    var area:=display_area()
    var used:=content_bounds().grow(_gap())
    if windows.is_empty() or not point.is_finite():return camera_offset
    var low:=camera_offset+used.position-area.position
    var high:=camera_offset+used.end-area.end
    var goal:=point.clamp(low,high.max(low))
    for axis in 2:
        if point[axis]==camera_offset[axis]:goal[axis]=point[axis]
    return goal

func point_in_world(point:Vector2) -> Vector2:
    return camera_offset+point-display_area().get_center()

func pan(delta:Vector2) -> void:
    if mode!=TILING or not delta.is_finite() or delta.is_zero_approx():return
    camera_offset-=delta
    changed.emit()

func visible_center() -> int:
    var area:=display_area()
    var nearest:=-1
    var distance:=INF
    for id in windows:
        var tile:=visible_rect(id)
        if not area.intersects(tile):continue
        var score:=area.get_center().distance_squared_to(tile.get_center())
        if score<distance:
            nearest=id
            distance=score
    return nearest

func settle_camera(at:Vector2,anchor:=false) -> void:
    if mode!=TILING or not at.is_finite():return
    camera_offset=at
    var id:=visible_center()
    if id>=0 and (anchor or not display_area().intersects(visible_rect(focused))):focused=id
    placement=at if anchor or id<0 else Vector2.INF
    changed.emit()

func focus(id:int) -> bool:
    if windows.has(id):placement=Vector2.INF
    return super.focus(id)

func _new_group(id:int,origin:Vector2) -> Dictionary:
    var step:=pitch()
    var extent:=Vector2((_width(id)+_gap())/step.x,1.)
    var at:=Canvas.vacancy(origin,extent,_occupied(id))
    var start:=(at*step).round()+display_area().position+Vector2.ONE*_gap()-camera_offset
    var mark:=Rect2(start,extent*step-Vector2.ONE*_gap())
    return {"new":true,"row":lanes.size(),"column":0,"origin":at,"mark":mark}

# Close to a window, insert into or alongside its run. Elsewhere create a
# group at the actual world position, including above or left of the origin.
func drop_target(id:int,at:Vector2,edge:float=0.) -> Dictionary:
    if mode!=TILING or not windows.has(id) or not at.is_finite():return {}
    var gap:=_gap()
    var step:=pitch()
    var point:=point_in_world(at)/step
    var extent:=Vector2((_width(id)+gap)/step.x,1.)
    var nearest:=-1
    var distance:=INF
    var span:=Rect2()
    for i in lanes.size():
        if lanes[i].size()==1 and lanes[i][0]==id:continue
        var row:=visible_rect(lanes[i][0]).merge(visible_rect(lanes[i].back()))
        var d:=at.distance_squared_to(at.clamp(row.position,row.end))
        if d>=distance:continue
        span=row
        nearest=i
        distance=d
    var free:=point+(Vector2.ONE-extent)*.5
    if nearest<0:return _new_group(id,free)
    var rim:=minf(span.size.y*.22,maxf(32*unit,edge))
    var side:=-1 if at.y<span.position.y+rim else (1 if at.y>span.end.y-rim else 0)
    if side!=0 and distance<=pow(step.y*.61,2) and at.x>=span.position.x-rim and at.x<=span.end.x+rim:
        var x:float=origins[nearest].x
        var best:=INF
        for other in lanes[nearest]:
            var tile:=visible_rect(other)
            var dx:=absf(tile.get_center().x-at.x)
            if dx>=best:continue
            best=dx
            x=(tile.position.x+camera_offset.x-display_area().position.x-gap)/step.x
        return _new_group(id,Vector2(x,origins[nearest].y+side))
    if side!=0 or distance>pow(extent.x*step.x*.5+rim,2):
        if absf(free.y-origins[nearest].y)*step.y<=rim:free.y=origins[nearest].y
        return _new_group(id,free)
    var column:=0
    var x:=span.position.x-gap*.5
    for other in lanes[nearest]:
        if other==id:continue
        var tile:=visible_rect(other)
        if at.x<tile.get_center().x:
            x=tile.position.x-gap*.5
            break
        column+=1
        x=tile.end.x+gap*.5
    return {"new":false,"row":nearest,"column":column,"mark":Rect2(x,span.position.y,0,span.size.y)}

func place_tile(id:int,plan:Dictionary) -> bool:
    if mode!=TILING or launch_pending>=0 or not windows.has(id) or plan.is_empty():return false
    var row:int=plan.row
    if row<0 or row>=lanes.size()+int(plan.new):return false
    var before:=_slot(id)
    if before.y==row and not plan.new and before.x==plan.column:return false
    # Hold the array across removal: a singleton source can shift the row
    # index. Never mutate the real layout during a drag preview.
    var lane:Array=[]
    if not plan.new:lane=lanes[row]
    _unlink(id)
    detached.erase(id)
    if plan.new:
        var index:=0
        while index<origins.size() and origins[index].y<=plan.origin.y:index+=1
        lane=_add_lane(index,plan.origin)
    lane.insert(clampi(plan.column,0,lane.size()),id)
    focused=id
    _apply()
    return true

func finish_launch(id:int) -> bool:
    if id != launch_pending or not windows.has(id): return false
    _automatic.erase(id)
    _insert(id,pending_previous_focus)
    placement=Vector2.INF
    focused = id
    pending_created = false
    launch_pending = -1
    mode = TILING
    _layout()
    _reveal(id)
    changed.emit()
    return true

func show_workspace(id:int,reveal:bool=true) -> bool:
    if launch_pending >= 0 or not windows.has(id): return false
    mode = TILING
    focused = id
    if reveal:
        placement=Vector2.INF
        _reveal(id)
    changed.emit()
    return true

func close(id:int) -> bool:
    var was_focused:=id==focused
    if not super.close(id):return false
    if windows.is_empty():
        camera_offset=Vector2.ZERO
        placement=Vector2.INF
    elif mode==TILING and was_focused:
        var old:=camera_offset
        _reveal(focused)
        if old!=camera_offset:changed.emit()
    return true

func resize(size:Vector2,area:Rect2=Rect2()) -> void:
    var old:=_restored_scale if _restored_scale!=Vector2.ZERO else pitch()
    super.resize(size,area)
    if viewport_size!=size or windows.is_empty():return
    var scale:=pitch()/old
    camera_offset*=scale
    if placement.is_finite():placement*=scale
    for id in detached:windows[id].position*=scale
    _layout()
    if mode==TILING and not placement.is_finite() and _restored_scale==Vector2.ZERO:_reveal(focused)
    _restored_scale=Vector2.ZERO
    changed.emit()

func _apply() -> void:
    _layout()
    placement=Vector2.INF
    if mode==TILING:_reveal(focused)
    changed.emit()

func measure(id:int,minimum:Vector2) -> bool:
    if not windows.has(id) or minimums.get(id,Vector2.ZERO).is_equal_approx(minimum): return false
    minimums[id] = minimum
    var within:=minimum.min(display_area().size-Vector2.ONE*_gap()*2.0)
    return _slot(id).y>=0 and (within.x>windows[id].size.x or within.y>windows[id].size.y)

func next_id_in_direction(from:int,step:Vector2i) -> int:
    if from!=-1 and not windows.has(from):return -1
    var origin:Vector2=camera_offset if from==-1 else windows[from].position
    var cell := _slot(from)
    var best := -1
    var distance := INF
    # Strictly prefer the next tile in the lane. For uneven rows the
    # nearest projected centre wins, with no wrapping across an edge.
    if cell.y>=0 and step.x!=0:
        var x := cell.x+step.x
        if x>=0 and x<lanes[cell.y].size(): return lanes[cell.y][x]
    for id in windows:
        if id==from or id==launch_pending: continue
        var d:Vector2 = windows[id].position - origin
        var along := d.dot(Vector2(step))
        if along<=1: continue
        var cross_axis := absf(d.cross(Vector2(step)))
        if from!=-1:
            if step.x and cross_axis>along*.75:continue
            if step.y and along<minf(windows[id].size.y,windows[from].size.y)*.35:continue
        var score := along + cross_axis*1.4
        if score < distance:
            best=id
            distance=score
    return best

func relocate(id:int,step:Vector2i) -> void:
    if mode!=TILING or not windows.has(id): return
    if detached.has(id):
        move_window(id,Vector2(step)*unit*54)
        _reveal(id)
        changed.emit()
        return
    var p := _slot(id)
    if p.y<0: return
    var x:=p.x+step.x
    if step.x and x>=0 and x<lanes[p.y].size():
        lanes[p.y][p.x]=lanes[p.y][x]
        lanes[p.y][x]=id
        focused=id
        _apply()
        return
    var box:=visible_rect(id)
    var destination:=box.get_center()+Vector2(step)*(box.size+Vector2.ONE*_gap())
    var proposal:=drop_target(id,destination)
    if step.x and not proposal.new and proposal.row==p.y:
        var at:Vector2=(destination-box.size*.5+camera_offset-display_area().position-Vector2.ONE*_gap())/pitch()
        proposal=_new_group(id,at)
    place_tile(id,proposal)

func toggle_detached(id:int) -> void:
    if mode!=TILING or not windows.has(id): return
    if detached.has(id):
        var prior:Vector2i=detached[id]
        if prior.y>=0 and prior.y<lanes.size():
            place_tile(id,{"new":false,"row":prior.y,"column":prior.x})
        else:place_tile(id,drop_target(id,visible_rect(id).get_center()))
        return
    else:
        detached[id]=_unlink(id)
        windows[id].position += Vector2(28,24)*unit
    focused=id
    _apply()

func move_window(id:int,delta:Vector2) -> void:
    if mode!=TILING or not windows.has(id) or not delta.is_finite() or delta.is_zero_approx():return
    if not detached.has(id):
        detached[id]=_unlink(id)
        _layout()
    windows[id].position+=delta
    focused=id
    changed.emit()

func change_width(id:int,operation:String) -> void:
    if mode!=TILING or not windows.has(id): return
    var current:float=ratios.get(id,.5)
    var next := current
    match operation:
        "narrow": next -= .1
        "widen": next += .1
        "maximize":
            if current>=.999: next=remembered.get(id,.5)
            else:
                remembered[id]=current
                next=1
        "preset":
            next=PRESETS[0]
            for value in PRESETS:
                if value>current+.01:
                    next=value
                    break
    ratios[id]=clampf(next,.2,1.)
    if detached.has(id):
        var w := display_area().size.x
        windows[id].size.x=clampf((w-_gap())*ratios[id]-_gap(),minf(300*unit,w),minf(w,8192))
    focused=id
    _apply()

func resize_window(id:int,extent:Vector2) -> bool:
    if detached.has(id):return super.resize_window(id,extent)
    if mode!=TILING or not windows.has(id) or not extent.is_finite() or extent.x<120 or extent.y<120:return false
    ratios[id]=clampf((extent.x+_gap())/(display_area().size.x-_gap()),.2,1.)
    focused=id
    _apply()
    return true

func save() -> Error:
    if restore_failed:
        last_error=ERR_FILE_CORRUPT
        persisted=false
        return last_error
    # A pending launch does not own a position yet. The commit/cancel
    # notification schedules the next save.
    if launch_pending>=0:return OK
    var doc:=Canvas.encode(self)
    if Canvas.decode(self,doc).is_empty():
        persisted=false
        last_error=ERR_INVALID_DATA
        return last_error
    var result:=Store.write_text(storage_path,JSON.stringify(doc),32768,storage_fingerprint)
    last_error=result.error
    if last_error==OK:storage_fingerprint=result.fingerprint
    persisted=last_error==OK
    return last_error

func restore() -> bool:
    restore_failed=true
    var read:=Store.read_text(storage_path,32768)
    if not read.ok:
        recovery_fingerprint=read.fingerprint if not read.fingerprint.is_empty() else Recovery.raw_fingerprint(storage_path,1048576)
        return false
    storage_fingerprint=read.fingerprint
    if not read.exists:
        var current:=storage_path
        # Retain the old on-disk layout for rollback. Respect the output
        # suffix and never import user data into a verification profile.
        if current.begins_with("user://desktop-canvas-v1"):
            storage_path=current.replace("desktop-canvas-v1","desktop-layout-v1")
            var ok:=super.restore()
            storage_path=current
            storage_fingerprint=read.fingerprint
            if not ok:
                # Report a failed import but never repair, overwrite or keep
                # retrying a corrupt legacy profile through the new path.
                restore_failed=false
                return false
            _restore_lanes()
        restore_failed=false
        return true
    recovery_fingerprint=storage_fingerprint
    var blob:=StrictJson.decode_json(read.text.to_utf8_buffer(),32768)
    if blob.error!=OK:return false
    var saved:=Canvas.decode(self,blob.value)
    if saved.is_empty():return false
    windows=saved.windows
    next_id=saved.next_id
    lanes=saved.groups
    detached=saved.detached
    ratios=saved.ratios
    origins=saved.origins
    minimums.clear()
    remembered.clear()
    _automatic.clear()
    focused=saved.focused
    if not windows.is_empty() and not windows.has(focused):focused=windows.keys().front()
    resumed_canvas=true
    _restored_scale=saved.pitch
    camera_offset=saved.camera*_restored_scale
    mode=HOME
    launch_pending=-1
    pending_created=false
    pending_previous_focus=-1
    restore_failed=false
    changed.emit()
    return true

func _restore_lanes() -> void:
    # Reuse only approved layout records. No extra paths, commands or handles.
    lanes.clear()
    origins.clear()
    detached.clear()
    ratios.clear()
    remembered.clear()
    minimums.clear()
    var ids:=windows.keys()
    ids.sort_custom(func(a,b):
        var pa:Vector2=windows[a].position
        var pb:Vector2=windows[b].position
        return pa.y<pb.y if pa.y!=pb.y else pa.x<pb.x)
    for id in ids:
        if lanes.is_empty() or absf(windows[id].position.y-windows[lanes.back()[0]].position.y)>1:
            lanes.append([])
        lanes.back().append(id)
    # The furthest left first tile identifies the old screen width. Thus
    # lane origins and widths survive an output change with the v3 schema.
    var room:=0.
    for lane in lanes:
        var first:Dictionary=windows[lane[0]]
        room=maxf(room,first.size.x-2.*first.position.x)
    var gap:=_gap()
    for lane in lanes:
        var first:Dictionary=windows[lane[0]]
        var offset:float=first.position.x+(room-first.size.x)*.5
        origins.append(Vector2(maxf(0.,offset/(room+gap)) if room>=120 and room<=8192 else 0.,origins.size()))
        for id in lane:
            var width:float=windows[id].size.x
            ratios[id]=clampf((width+gap)/(room+gap),.2,1.) if room>=120 and room<=8192 and width>=120 and first.size.x>0 else .5
    if not ids.is_empty():focused=ids.front()

# FVPROV1 19788 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIyZGFkOGEzMTY0OGZlODBlYTFlZWUwMzEyNDNiOGIyMjJiZDVmMGQzMWVkMzgzMjhmNDQxMzA5NzZmMGU4NDZlIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3Bfc3BhY2UuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJhMmNmYWU5MWUzN2YxOTFiNzg4ODg2Mjg0NTI0N2IyOTllNGRjY2U3YWY5NWQ1YjM5ZTBhMzI0Y2FkYjkxMTVlMWZjMmIzYzhlN2Y0YmQ4MTYyYTlhYjBlOTgwNmQ5MDQxMmQwNGI5NWIzOTBhZmUzOGFlZDliOGQwMzliOTUwNiJ9XX1d FVPROV1-END

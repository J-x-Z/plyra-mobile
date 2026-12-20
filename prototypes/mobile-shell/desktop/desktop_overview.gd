# SPDX-License-Identifier: GPL-3.0-only
extends Control
## A single camera on the real application plane. Only the furniture is drawn
## in screen coordinates. The zoom never resizes a native client or sends input.
const Tokens=preload("res://scripts/start_visual_tokens.gd")
signal landed(world:Vector2,anchor:bool)
const CANCEL:=-2
const ACCENT:=Color("9cdaff")
var plane:=Control.new()
var bar:=preload("res://desktop/desktop_overview_bar.gd").new()
var _outline:=Control.new()
var _layer:Control
var _model
var _animation:Tween
var active:=false
var returning:=false
var selected:=-1
var hovered:=-1
var _press:=Vector2.INF
var _last:=Vector2.INF
var _start_offset:=Vector2.ZERO
var _dragged:=false
var _button:=0
var _touch:=-1
var _tile:=-1
var _plan:Dictionary={}
var _dp:=1.
var _instant:=false
var _aim:=Vector2.INF
var _edge_velocity:=Vector2.ZERO

func _ready() -> void:
    set_process(false)

func install(layer:Control,model) -> void:
    _layer=layer
    _model=model
    name="DesktopCamera"
    clip_contents=true
    mouse_filter=Control.MOUSE_FILTER_IGNORE
    plane.mouse_filter=Control.MOUSE_FILTER_IGNORE
    _outline.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var parent:=layer.get_parent()
    parent.add_child(self)
    parent.move_child(self,layer.get_index())
    add_child(plane)
    add_child(_outline)
    add_child(bar)
    _outline.draw.connect(_draw_frame)
    layer.reparent(plane,false)

func layout() -> void:
    var area:Rect2=_model.display_area()
    position=area.position
    size=area.size
    plane.size=_model.viewport_size
    _outline.size=size
    bar.size=size
    _dp=_model.unit
    cancel_pointer()
    if active:fit(true)
    else:reset_plane()

func _stop() -> void:
    if _animation!=null and _animation.is_valid():_animation.kill()
    _animation=null

func cancel_pointer() -> void:
    set_process(false)
    _edge_velocity=Vector2.ZERO
    _button=0
    _touch=-1
    _tile=-1
    _aim=Vector2.INF
    _press=Vector2.INF
    _dragged=false
    _plan.clear()
    _outline.queue_redraw()

func captured() -> bool:
    return _button!=0

func reset_plane() -> void:
    _stop()
    cancel_pointer()
    returning=false
    _layer.clip_contents=true
    plane.mouse_behavior_recursive=Control.MOUSE_BEHAVIOR_INHERITED
    plane.focus_behavior_recursive=Control.FOCUS_BEHAVIOR_INHERITED
    _transform(1.,-position)

func enter(id:int,instant:bool,english:=false,fit_all:=true) -> void:
    cancel_pointer()
    active=true
    returning=false
    selected=id
    hovered=-1
    _instant=instant
    _layer.clip_contents=false
    plane.mouse_behavior_recursive=Control.MOUSE_BEHAVIOR_DISABLED
    plane.focus_behavior_recursive=Control.FOCUS_BEHAVIOR_DISABLED
    bar.setup(_dp,english)
    bar.show()
    if fit_all:fit(instant)
    else:
        _stop()
        _transform(1.,-position)

func leave(animate:=false,camera_change:=Vector2.ZERO) -> void:
    active=false
    bar.hide()
    selected=-1
    hovered=-1
    cancel_pointer()
    if animate and not _instant and not _model.windows.is_empty():
        # Selecting a remote tile shifts the model origin. Counter-translate
        # here so the first frame of the flight is exactly the frame clicked.
        returning=true
        plane.position+=camera_change*plane.scale
        if not is_equal_approx(plane.scale.x,1.) or not plane.position.is_equal_approx(-position):
            _travel(1.,-position,.17)
        else:reset_plane()
    else:reset_plane()

func _travel(zoom:float,goal:Vector2,duration:float) -> void:
    _stop()
    var previous:=plane.scale.x
    var start:=plane.position
    _animation=create_tween()
    _animation.tween_method(func(t:float):_transform(lerpf(previous,zoom,t),start.lerp(goal,t)),0.,1.,duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
    if returning:_animation.tween_callback(reset_plane)

func fit(instant:bool) -> void:
    var bounds:Rect2=_model.content_bounds()
    if not bounds.has_area():
        _stop()
        _transform(1.,-position)
        return
    var room:=(size-Vector2(88.,150.)*_dp).max(size*.55)
    var zoom:=minf(minf(room.x/bounds.size.x,room.y/bounds.size.y),.78)
    var goal:=size*.5+Vector2(0,7)*_dp-bounds.get_center()*zoom
    if instant:
        _stop()
        _transform(zoom,goal)
    else:_travel(zoom,goal,.2)

func _transform(zoom:float,origin:Vector2) -> void:
    plane.scale=Vector2.ONE*zoom
    plane.position=origin
    _layer.invalidate()
    if active:bar.refresh(_model.windows.size(),_model.lanes.size(),zoom)
    queue_redraw()
    _outline.queue_redraw()

func world_at(screen:Vector2) -> Vector2:
    return _model.point_in_world((screen-position-plane.position)/plane.scale)

func zoom_at(screen:Vector2,factor:float) -> void:
    if not active or captured() or _model.windows.is_empty() or not is_finite(factor) or factor<=0:return
    _stop()
    var p:=screen-position
    var z:=clampf(plane.scale.x*factor,minf(plane.scale.x,.00001),1.)
    _aim=Vector2.INF
    _transform(z,p-(p-plane.position)*(z/plane.scale.x))
    if z>=.99999 and factor>1.:
        landed.emit(world_at(get_global_rect().get_center()),false)

func _box(id:int) -> Rect2:
    var world:Rect2=_model.visible_rect(id,_model.minimums.get(id,Vector2.ZERO))
    return Rect2(world.position*plane.scale+plane.position,world.size*plane.scale)

func _draw() -> void:
    if not active and not returning:return
    var alpha:=clampf((1.-plane.scale.x)*2.5,.22 if active else 0.,.60)
    if _model.windows.is_empty():alpha=.6
    draw_rect(Rect2(Vector2.ZERO,size),Color(.016,.033,.067,alpha))
    if not active or _model.windows.is_empty():return
    # Very quiet, world-aligned guides make a canvas pan distinct from a
    # rearrangement. They sit behind all clients, including detached ones.
    var pitch:=112.*_dp*plane.scale.x
    while pitch<54.*_dp:pitch*=2.
    var origin:Vector2=plane.position+(_model.display_area().position-_model.camera_offset)*plane.scale
    for axis in 2:
        var p:=Vector2.ZERO
        var end:=Vector2.ZERO
        end[1-axis]=size[1-axis]
        p[axis]=fposmod(origin[axis],pitch)
        while p[axis]<size[axis]:
            draw_line(p.round(),p.round()+end,Color(.69,.8,1.,.042),1.)
            p[axis]+=pitch

func _draw_frame() -> void:
    if active:
        if not _model.windows.is_empty():
            var projected:=Rect2(position*plane.scale+plane.position,size*plane.scale)
            var aiming:=_aim.is_finite() and not captured() and hovered<0
            if aiming:projected.position=_aim-position-projected.size*.5
            if aiming:_outline.draw_rect(projected,Color(ACCENT,.055))
            _outline.draw_rect(projected,Color(ACCENT,.72 if aiming else .26),false,1.*_dp)
            for corner in [projected.position,projected.end,Vector2(projected.position.x,projected.end.y),Vector2(projected.end.x,projected.position.y)]:
                var arm:Vector2=(projected.get_center()-corner).sign()*minf(13*_dp,projected.size.y*.25)
                _outline.draw_line(corner,corner+Vector2(arm.x,0),ACCENT,2*_dp)
                _outline.draw_line(corner,corner+Vector2(0,arm.y),ACCENT,2*_dp)
        var marker:=-1
        for id in _model.windows:
            var rect:=_box(id)
            if not rect.intersects(Rect2(Vector2.ZERO,size)):continue
            var chosen:bool=id==selected
            if _tiny(rect):
                # Keep distant clients discoverable beyond the scale at which
                # their actual pixels or title bars would be useful targets.
                var c:=rect.get_center().round()
                _outline.draw_circle(c,6*_dp,Color("0d1626"))
                _outline.draw_circle(c,4*_dp,ACCENT if chosen or id==hovered else Color("b2c0cf"))
                if id==hovered or (chosen and hovered<0):marker=id
                continue
            if chosen or id==hovered:
                var tone:=ACCENT if chosen else Color("f2f8ff")
                _outline.draw_rect(rect.grow(2*_dp),Color(tone,.20),false,4.*_dp)
                _outline.draw_rect(rect,tone,false,2.*_dp)
            if rect.size.x>72*_dp and rect.size.y>58*_dp:
                _caption(rect,_model.windows[id].title,chosen or id==hovered)
        if marker>=0 and not captured():
            var c:=_box(marker).get_center()
            var target:=Vector2(minf(260*_dp,size.x),48*_dp)
            var origin:=(c-Vector2(target.x*.5,58*_dp)).clamp(Vector2.ZERO,size-target)
            if c.y<70*_dp:origin.y=c.y+10*_dp
            _caption(Rect2(origin,target),_model.windows[marker].title,true)
    if not _plan.is_empty():_draw_drop()

func _caption(rect:Rect2,text:String,on:bool) -> void:
    var font:=Tokens.emphasis_font()
    var px:=roundi(14*_dp)
    var width:=minf(ceilf(font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)+26*_dp,rect.size.x-16*_dp)
    var box:=Rect2(Vector2(rect.get_center().x-width*.5,rect.end.y-40*_dp).round(),Vector2(width,29*_dp))
    _outline.draw_rect(box,Color("101925ed") if on else Color("0c121cdd"))
    _outline.draw_rect(box,Color(ACCENT,.65) if on else Color(1.,1.,1.,.16),false,1.)
    var base:=box.get_center().y+(font.get_ascent(px)-font.get_descent(px))*.5
    _outline.draw_string(font,Vector2(box.position.x+8*_dp,base).round(),text,HORIZONTAL_ALIGNMENT_CENTER,width-16*_dp,px,Color.WHITE)

func _draw_drop() -> void:
    if not _model.windows.has(_tile):return
    var mark:Rect2=_plan.mark
    var a:=plane.position+mark.position*plane.scale
    var b:=plane.position+mark.end*plane.scale
    var pad:=Vector2.ONE*5*_dp
    a=a.clamp(pad,size-pad)
    b=b.clamp(pad,size-pad)
    var card:=_box(_tile)
    _outline.draw_rect(card,Color(.02,.06,.12,.58))
    if mark.has_area() and b.x-a.x>1 and b.y-a.y>1:
        _outline.draw_rect(Rect2(a,b-a),Color(ACCENT,.17))
        _outline.draw_rect(Rect2(a,b-a),ACCENT,false,2*_dp)
    else:
        _outline.draw_line(a,b,Color(ACCENT,.22),9*_dp,true)
        _outline.draw_line(a,b,ACCENT,3*_dp,true)
        for point in [a,b]:_outline.draw_circle(point,4*_dp,ACCENT)
    var extent:=card.size.min(Vector2(222.,170.)*_dp)
    var ghost:=Rect2(_last-position-extent*.5,extent)
    _outline.draw_rect(ghost,Color(.18,.34,.50,.55))
    _outline.draw_rect(ghost,ACCENT,false,1.5*_dp)
    if extent.x>72*_dp and extent.y>42*_dp:_caption(ghost,_model.windows[_tile].title,true)

func _tiny(box:Rect2) -> bool:
    return active and minf(box.size.x,box.size.y)<34*_dp

func pick(screen:Vector2) -> int:
    if not get_global_rect().has_point(screen):return -1
    var p:=screen-position
    if _model.windows.has(_model.focused) and _box(_model.focused).has_point(p):return _model.focused
    var ids:Array=_model.windows.keys()
    ids.reverse()
    var closest:=-1
    var best:=pow(17*_dp,2)
    for id in ids:
        var box:=_box(id)
        if box.has_point(p):return id
        if not _tiny(box) or not Rect2(Vector2.ZERO,size).intersects(box):continue
        var score:=box.get_center().distance_squared_to(p)
        if score<best:
            closest=id
            best=score
    return closest

func select(id:int) -> void:
    if not _model.windows.has(id):return
    selected=id
    var box:=_box(id)
    if not Rect2(Vector2.ZERO,size).encloses(box):fit(true)
    _outline.queue_redraw()

func begin_tile(id:int,at:Vector2) -> void:
    _stop()
    _button=MOUSE_BUTTON_LEFT
    _tile=id
    _press=at
    _last=at
    _dragged=false

func _pointer(at:Vector2,pressed:bool,button:int) -> int:
    if pressed:
        if captured():return -1
        var id:=pick(at) if button==MOUSE_BUTTON_LEFT else -1
        begin_tile(id,at)
        _button=button
        _start_offset=plane.position
        if id>=0:
            selected=id
            _outline.queue_redraw()
        return -1
    if _button!=button:return -1
    if _press.distance_to(at)>5*_dp:motion(at)
    var click:=not _dragged and button==MOUSE_BUTTON_LEFT
    var id:=_tile
    var proposal:=_plan.duplicate()
    cancel_pointer()
    var before:Vector2=_model.camera_offset
    if not proposal.is_empty() and _model.place_tile(id,proposal):
        if active:
            selected=id
            # Keep the rest of the canvas still when a move changes focus.
            _transform(plane.scale.x,plane.position+(_model.camera_offset-before)*plane.scale)
            if not Rect2(Vector2.ZERO,size).encloses(_box(id)):fit(_instant)
    if click and active:
        if id<0:
            if _model.windows.is_empty():return CANCEL
            landed.emit(world_at(at),true)
            return -1
        if pick(at)==id:return id
    return -1

func motion(at:Vector2) -> void:
    if not captured():
        var id:=pick(at)
        if hovered!=id or id<0:
            _aim=at if id<0 else Vector2.INF
            hovered=id
            _outline.queue_redraw()
        return
    if _press.distance_to(at)>5*_dp:_dragged=true
    if not _dragged:return
    _last=at
    if _tile<0:
        _transform(plane.scale.x,_start_offset+at-_press)
        return
    var local:=at-position
    # A caption is already close to its top border. Reordering by its
    # handle must not accidentally split the row on a horizontal drag.
    if not active and local.y>12*_dp and local.y<size.y-12*_dp:
        local.y=clampf(local.y,48*_dp,size.y-48*_dp)
    if active:
        # Pan only under a held window. Keep the ghost at the cursor and
        # recompute the snap target in world space after each camera step.
        var rim:=minf(40*_dp,size.y*.12)
        var inset:=Vector2.ONE*rim
        var edge:=((local-local.clamp(inset,size-inset))/maxf(rim,1.)).limit_length()
        _edge_velocity=edge*edge.length()*minf(950*_dp,size.y)
        set_process(not _edge_velocity.is_zero_approx())
    _plan=_model.drop_target(_tile,(local-plane.position)/plane.scale,18*_dp/plane.scale.x)
    _outline.queue_redraw()

func _process(delta:float) -> void:
    if not active or not captured() or not _model.windows.has(_tile):
        cancel_pointer()
        return
    _transform(plane.scale.x,plane.position-_edge_velocity*minf(delta,.05))
    motion(_last)

func point_event(event:InputEvent) -> int:
    if event is InputEventMouseButton:
        if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_LEFT,MOUSE_BUTTON_WHEEL_RIGHT]:
            if not event.pressed or captured():return -1
            var ticks:float=event.factor*(1. if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_LEFT] else -1.)
            if event.shift_pressed or event.button_index in [MOUSE_BUTTON_WHEEL_LEFT,MOUSE_BUTTON_WHEEL_RIGHT]:
                _stop()
                _transform(plane.scale.x,plane.position+Vector2(88*_dp*ticks,0.))
            else:zoom_at(event.position,pow(1.15,ticks))
        elif event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_RIGHT]:
            return _pointer(event.position,event.pressed,event.button_index)
    elif event is InputEventMouseMotion:
        motion(event.position)
    elif event is InputEventPanGesture and not captured():
        _stop()
        _transform(plane.scale.x,plane.position-event.delta*36.*_dp)
    elif event is InputEventMagnifyGesture:
        zoom_at(event.position,event.factor)
    elif event is InputEventScreenTouch:
        if event.pressed and _touch<0:_touch=event.index
        if _touch!=event.index:return -1
        if event.canceled:cancel_pointer()
        else:return _pointer(event.position,event.pressed,MOUSE_BUTTON_LEFT)
    elif event is InputEventScreenDrag and _touch==event.index:
        motion(event.position)
    return -1

# FVPROV1 15634 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJmMzUyMGVjNTI5ODUzNGRiZTk1YjgwZWYxOWZiODc4NmIxNTczNjczYTIyYzhkNGI5NjZkMzEwODJmNjlkYWEyIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3Bfb3ZlcnZpZXcuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJjN2ExMjMwZDgzNzIyOTg3YzNjNTYxZDk2ODZjZWMyMTgyN2RmOTMzNTJjODQxYWVjOTc0ZmQ2OTEwYjJiYjc4YWY2NDY2NGMyYjExMjJiZjUxNzY0ZjRmYjE0ZGJkZGNlNzhiOTczMWY3YjAxMjMxM2I5MWFhMGM1OGE5NzAwYiJ9XX1d FVPROV1-END

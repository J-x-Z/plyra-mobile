# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Desktop hover is a paint effect. It never captures a press, requests focus,
## changes the Home projection, or needs a new tween for each pointer sample.
class Lens:
    var tile:Node3D
    var point:Vector2
    var level:=0.
    var velocity:=0.
    var last:=Vector4.ZERO
    func _init(node:Node3D,at:Vector2)->void:
        tile=node
        point=at
    func paint(value:Vector4)->void:
        if last==value:return
        last=value
        if is_instance_valid(tile):tile.reflect_pointer(value)
    func step(target:float,at:Vector2,dt:float,quiet:bool)->void:
        if quiet:
            level=target
            velocity=0.
            point=at
        else:
            # Closed form damped step, including a small return on release.
            # Same response from 60 to 144 Hz and no overshoot on a late frame.
            var x:=level-target
            var decay:=exp(-24.*dt)
            var c:=cos(22.*dt)
            var s:=sin(22.*dt)/22.
            level=target+decay*(x*c+(velocity+24.*x)*s)
            velocity=decay*(velocity*c-(24.*velocity+1060.*x)*s)
            if absf(level-target)<.001 and absf(velocity)<.032:
                level=target
                velocity=0.
            point=point.lerp(at,1.-exp(-48.*dt))
            if point.distance_squared_to(at)<.000001:point=at
        if level==0. and velocity==0.:paint(Vector4.ZERO)
        else:paint(Vector4(point.x,point.y,clampf(level,0.,1.),0. if quiet else level))

var position:=Vector2.INF
var index:=-1
var _dirty:=false
var _target:Lens
var _trail:Array[Lens]=[]
var _at:=Vector2.ZERO
var _enabled:=false
var _was_quiet:=false

func move(point:Vector2)->void:
    if position==point:return
    position=point
    _dirty=true

func leave()->void:
    move(Vector2.INF)

func invalidate()->void:
    _dirty=true

func clear()->void:
    for state in _trail:state.paint(Vector4.ZERO)
    _trail.clear()
    _target=null
    index=-1
    _dirty=true

func _pick(tiles:Array,buttons:Array)->void:
    index=-1
    _target=null
    # Use the already clipped, viewport-local rectangles shared with Home
    # accessibility. Fast pointer streams are coalesced to one pick per draw.
    for n in mini(tiles.size(),buttons.size()):
        var b:Button=buttons[n]
        if not b.visible or not b.get_global_rect().has_point(position):continue
        var face:Control=b.get_node("Face")
        var size:=face.size.max(Vector2.ONE)
        _at=((position-b.global_position-face.position)*2./size-Vector2.ONE).clamp(-Vector2.ONE,Vector2.ONE)
        index=n
        for state in _trail:
            if state.tile==tiles[n]:
                _target=state
                return
        _target=Lens.new(tiles[n],_at)
        _trail.append(_target)
        return

func advance(tiles:Array,buttons:Array,available:bool,quiet:bool,dt:float)->void:
    var show:=available and position.is_finite()
    if _dirty or _enabled!=show or quiet!=_was_quiet:
        _dirty=false
        _enabled=show
        _was_quiet=quiet
        _target=null
        index=-1
        if show:_pick(tiles,buttons)
    for i in range(_trail.size()-1,-1,-1):
        var state:=_trail[i]
        if not is_instance_valid(state.tile) or state.tile.is_queued_for_deletion():
            _trail.remove_at(i)
            _dirty=true
            continue
        var picked:=state==_target
        state.step(1. if picked else 0.,_at if picked else state.point,dt,quiet)
        if not picked and state.level==0. and state.velocity==0.:_trail.remove_at(i)

# FVPROV1 3579 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI1ZmQ2NWM0Zjg0NGZmNGJhZjY0ZjcyNTllNTVmOGVmZWFmNmY1ZTQ5MWUzOWUyOTY5NmRkN2E5Yzc4MWQzNTdjIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3BfaG92ZXIuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJhNmE3NmVmYTg4MmM1YjFlNDE4YjBhNmMxZDYyOTJkNDYyMTVlZjY2Yjg4YTg4NmY2YmFlNTg4Nzg0MDdmMmNmYTBhMmNjMTcyZWI0MWMzMjI2ZWU1YjVlYjgxMTBhN2MxMjE5MzRkODYwMzQwNGVhNWViMGRhZmUzNGZkZGIwZSJ9XX1d FVPROV1-END

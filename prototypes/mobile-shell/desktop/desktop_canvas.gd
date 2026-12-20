# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Geometry in output-sized units. A group is one contiguous row, not a
## desktop-wide row number. Distant groups never participate in a local edit.

const Contract=preload("res://scripts/platform/application_contract.gd")

# Move the minimum useful distance along either axis. Testing edges as well
# as corners matters when dropping into the gap between two staggered rows.
static func vacancy(at:Vector2,extent:Vector2,occupied:Array[Rect2]) -> Vector2:
    var wanted:=Rect2(at,extent)
    if _clear(wanted,occupied):return at
    var xs:=[at.x]
    var ys:=[at.y]
    for rect in occupied:
        xs.append(rect.position.x-extent.x)
        xs.append(rect.end.x)
        ys.append(rect.position.y-extent.y)
        ys.append(rect.end.y)
    var best:=at
    var cost:=INF
    for x:float in xs:
        var dx:=absf(x-at.x)
        if dx*dx>=cost:continue
        for y:float in ys:
            var candidate:=Vector2(x,y)
            var d:=at.distance_squared_to(candidate)
            if d>=cost or not _clear(Rect2(candidate,extent),occupied):continue
            best=candidate
            cost=d
    return best

static func _clear(rect:Rect2,occupied:Array[Rect2]) -> bool:
    for other in occupied:
        if other.intersects(rect.grow(-.00001)):return false
    return true

# Resolve an insertion which grew into another group. Move only the obstructed
# run, and only horizontally. A move to open space has already used vacancy().
static func clear_right(rect:Rect2,placed:Array[Rect2]) -> Rect2:
    for i in placed.size():
        var old:=rect.position.x
        for other in placed:
            if other.intersects(rect.grow(-.00001)):rect.position.x=other.end.x
        if old==rect.position.x:break
    return rect

static func vector(value:Variant) -> Vector2:
    if not value is Array or value.size()!=2:return Vector2.INF
    for n in value:
        if not (n is float or n is int) or not is_finite(float(n)):return Vector2.INF
    var result:=Vector2(value[0],value[1])
    return result if result.is_finite() else Vector2.INF

# Keep the registry-validated application records. Use output units for
# positions so an output resize or negative canvas origin is lossless.
static func encode(model) -> Dictionary:
    var layout:Dictionary=model.snapshot()
    var scale:Vector2=model.pitch()
    var gap:float=model._gap()
    for entry in layout.windows:
        var at:Vector2=model.windows[entry.id].position/scale
        entry.position=[at.x,at.y]
    var camera:Vector2=model.camera_offset/scale
    return {"schema":"plyra.desktop.canvas","version":1,"layout":layout,
        "pitch":[scale.x,scale.y],"gap":gap,"camera":[camera.x,camera.y],"groups":model.lanes.duplicate(true)}

static func decode(model,data:Variant) -> Dictionary:
    if not Contract.exact(data,["schema","version","layout","pitch","gap","camera","groups"]):return {}
    if data.schema!="plyra.desktop.canvas" or not Contract.integer(data.version,1,1):return {}
    var scale:=vector(data.pitch)
    var camera:=vector(data.camera)
    if not scale.is_finite() or not camera.is_finite() or not scale.clamp(Vector2(120,120),Vector2(8500,8500)).is_equal_approx(scale):return {}
    if not (camera*scale).is_finite():return {}
    if not Contract.integer(data.gap,0,128) or not data.groups is Array or data.groups.size()>32:return {}
    var result:Dictionary=model.parse_snapshot(data.layout)
    if not result.ok:return {}
    var groups:=[]
    var origins:Array[Vector2]=[]
    var ratios:={}
    var free:={}
    var seen:={}
    var gap:=float(data.gap)
    for id in result.windows:
        var record:Dictionary=result.windows[id]
        if record.size.x<120 or record.size.y<120:return {}
        ratios[id]=clampf((record.size.x+gap)/scale.x,.2,1.)
        record.position*=scale
        # No old row index survives a reload. Dock a floating client near
        # its current position instead of silently moving it to group zero.
        free[id]=Vector2i(-1,-1)
    for group in data.groups:
        if not group is Array or group.is_empty() or group.size()>32:return {}
        var lane:=[]
        for id in group:
            if not Contract.integer(id,1,1000000) or not result.windows.has(int(id)) or seen.has(int(id)):return {}
            lane.append(int(id))
            seen[int(id)]=true
            free.erase(int(id))
        var first:Dictionary=result.windows[lane[0]]
        origins.append((first.position+(scale-Vector2.ONE*gap-first.size)*.5)/scale)
        groups.append(lane)
    return {"groups":groups,"origins":origins,"detached":free,"ratios":ratios,
        "windows":result.windows,"next_id":result.next_id,"focused":int(data.layout.focused),
        "camera":camera,"pitch":scale}

# FVPROV1 4783 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI2MjMxYWFmMjNmMDY5MTkxMzE5ZDYxZjg5MjdiOWNkZDRhNmMyMzY3YjYyZTAwODAyYTZhMTQyMzRmOWIyNzdhIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3BfY2FudmFzLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiODIzYjIzY2I5YWVjOWQzYjQ5NDUxZGM5MjhkYzBiZjI2YjhkOTgxZWM0MjIzZjhkMDdiMjZlZmFhODkwNzkzNjVlMDFiZDJhZTgxYjBiNDI2ZjMyMzM5ZjgzNWQwYmZmZGY5MzI3MDc0YzE0NTg3NTBjZThhNDIzYzkzMWI5MDcifV19XQ== FVPROV1-END

# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Orthographic framing of confirmed geometry inside an unoccluded logical area.
## No camera, scene, session, input or persistent layout mutation.
static func compute(bounds: AABB,viewport: Vector2,area: Rect2,margin: float=1.10) -> Dictionary:
    if not bounds.is_finite() or bounds.size.x<=0 or bounds.size.y<=0 or bounds.size.z<=0 or bounds.size.length()>128: return {}
    if not viewport.is_finite() or viewport.x<=0 or viewport.y<=0 or not area.position.is_finite() or not area.size.is_finite() or area.size.x<=0 or area.size.y<=0 or not Rect2(Vector2.ZERO,viewport).encloses(area): return {}
    if not is_finite(margin) or margin<1.0 or margin>2.0: return {}
    var tilt:=.08
    var up:=Vector3(0,cos(tilt),-sin(tilt))
    var front:=Vector3(0,sin(tilt),cos(tilt))
    var first:=true
    var low:=Vector2.ZERO;var high:=Vector2.ZERO
    var depth_low:=0.0;var depth_high:=0.0
    for index in range(8):
        var point:=bounds.get_endpoint(index)
        var projected:=Vector2(point.x,point.dot(up))
        var depth:=point.dot(front)
        low=projected if first else low.min(projected);high=projected if first else high.max(projected)
        depth_low=depth if first else minf(depth_low,depth);depth_high=depth if first else maxf(depth_high,depth)
        first=false
    var span:=high-low
    var pixels_per_unit:=minf(area.size.x/span.x,area.size.y/span.y)/margin
    if not is_finite(pixels_per_unit) or pixels_per_unit<=0: return {}
    var center: Vector2=(low+high)*.5
    var x:=center.x+(viewport.x*.5-area.get_center().x)/pixels_per_unit
    var y:=center.y+(area.get_center().y-viewport.y*.5)/pixels_per_unit
    var target:=Vector3.RIGHT*x+up*y+front*(depth_low+depth_high)*.5
    var distance:=maxf(12.0,depth_high-depth_low+2.0)
    return {"size":viewport.y/pixels_per_unit,"target":target,"position":target+front*distance,"near":.01,"far":distance+(depth_high-depth_low)*.5+4.0,"pixels_per_unit":pixels_per_unit,"source_bounds":bounds}

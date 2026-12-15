# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Local notice placement only. It never resizes windows or changes input leases.
const MAX_PROTECTED := 256
static func _rect_valid(rect: Rect2) -> bool:
    return rect.position.is_finite() and rect.size.is_finite() and rect.size.x>=0 and rect.size.y>=0 and rect.size.x<=32768 and rect.size.y<=32768
static func choose(area: Rect2,status: Rect2,desired: Vector2,protected: Array,dp_scale: float=1.0) -> Dictionary:
    var rejected := {"valid":false,"mode":"hidden","rect":Rect2()}
    if not _rect_valid(area) or not _rect_valid(status) or not desired.is_finite() or desired.x<=0 or desired.y<=0 or not is_finite(dp_scale) or dp_scale<.5 or dp_scale>4 or protected.size()>MAX_PROTECTED: return rejected
    var obstacles: Array[Rect2]=[]
    for value in protected:
        if not value is Rect2 or not _rect_valid(value): return rejected
        if value.has_area(): obstacles.append(value)
    var margin := 12.0*dp_scale
    var clearance := 8.0*dp_scale
    var width := minf(desired.x,maxf(0,area.size.x-2*margin))
    var height := desired.y
    var x := area.position.x+(area.size.x-width)*.5
    var candidates: Array[float]=[area.position.y+margin,area.end.y-margin-height]
    for obstacle in obstacles:
        candidates.append(obstacle.end.y+clearance)
        candidates.append(obstacle.position.y-clearance-height)
    candidates.sort()
    if width>=48*dp_scale and height>=24*dp_scale:
        for y in candidates:
            var rect := Rect2(x,y,width,height)
            if not area.encloses(rect.grow(margin)): continue
            var clear := true
            for obstacle in obstacles:
                if rect.grow(clearance).intersects(obstacle): clear=false;break
            if clear: return {"valid":true,"mode":"card","rect":rect}
    # Preserve the interactive Return-to-local button and any other protected
    # status control. A clipped one-line status notice can replace clock text.
    var strip := status.grow_individual(-4*dp_scale,-2*dp_scale,-4*dp_scale,-2*dp_scale)
    if not strip.has_area(): return rejected
    var intervals: Array[Vector2]=[Vector2(strip.position.x,strip.end.x)]
    for obstacle in obstacles:
        if not obstacle.intersects(strip): continue
        var block := obstacle.grow(2*dp_scale)
        var next: Array[Vector2]=[]
        for interval in intervals:
            if block.end.x<=interval.x or block.position.x>=interval.y: next.append(interval);continue
            if block.position.x>interval.x: next.append(Vector2(interval.x,minf(interval.y,block.position.x)))
            if block.end.x<interval.y: next.append(Vector2(maxf(interval.x,block.end.x),interval.y))
        intervals=next
    var best := Vector2.ZERO
    for interval in intervals:
        if interval.y-interval.x>best.y-best.x: best=interval
    if best.y-best.x<48*dp_scale: return rejected
    return {"valid":true,"mode":"status","rect":Rect2(best.x,strip.position.y,best.y-best.x,strip.size.y)}

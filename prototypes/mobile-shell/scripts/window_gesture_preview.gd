# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## View-only geometry for an already captured workspace gesture. This helper
## never changes Session mode/focus, grants input ownership, launches or closes.
## Motion is calculated from total pointer travel, not frame count or a Tween.
## Preview scales/translations are Plyra presentation choices, not Windows constants.
var _ticket: Dictionary={}
var _target:=""
var _originals: Dictionary={}
var _rects: Dictionary={}
var _last_ms:=-1

func active() -> bool:
    return not _ticket.is_empty()

func snapshot() -> Dictionary:
    return {"active":active(),"ticket":_ticket.duplicate(),"target":_target,
        "originals":_originals.duplicate(),"rects":_rects.duplicate(),"last_ms":_last_ms,
        "input_authority_granted":false,"session_mutated":false}

static func _identity(action: Dictionary) -> Dictionary:
    var touch: Variant=action.get("touch_id")
    var sequence: Variant=action.get("sequence")
    if not touch is String or touch.is_empty() or not sequence is int or sequence<=0: return {}
    return {"touch_id":touch,"sequence":sequence}

static func _valid_motion(action: Dictionary) -> bool:
    var time: Variant=action.get("now_ms")
    var distance: Variant=action.get("distance_px")
    var threshold: Variant=action.get("threshold_px")
    return time is int and time>=0 and (distance is int or distance is float) and is_finite(float(distance)) and distance>=0 \
        and (threshold is int or threshold is float) and is_finite(float(threshold)) and threshold>0

func begin(action: Dictionary, originals: Dictionary) -> Dictionary:
    var identity:=_identity(action)
    if identity.is_empty() or action.get("target","") not in ["tiling","home","overview"] or not _valid_motion(action): return {"ok":false}
    if active(): return {"ok":false}
    var captured: Dictionary={}
    for id in originals:
        var rect: Variant=originals[id]
        if not id is int or not rect is Rect2 or not rect.is_finite() or not rect.has_area(): return {"ok":false}
        captured[id]=rect
    if captured.is_empty(): return {"ok":false}
    _ticket=identity;_target=action.target;_originals=captured;_rects=captured.duplicate();_last_ms=action.now_ms
    return update(action)

func matches(action: Dictionary) -> bool:
    return active() and _identity(action)==_ticket and action.get("target","")==_target

func update(action: Dictionary) -> Dictionary:
    if not matches(action) or not _valid_motion(action) or int(action.now_ms)<_last_ms: return {"ok":false}
    _last_ms=int(action.now_ms)
    var travel:=float(action.distance_px)
    var phase:=clampf(travel/maxf(1.0,float(action.threshold_px)*2.0),0.0,1.0)
    for id in _originals:
        var source: Rect2=_originals[id]
        if _target=="overview":
            var total:Vector2=action.get("total_px",Vector2.ZERO)
            _rects[id]=preload("res://scripts/phone_motion.gd").card_pull(source,travel,total.x)
            continue
        var scale:=clampf(1.0-travel/source.size.y,.86,1.0) if _target=="tiling" else 1.0-.04*phase
        # The captured bottom edge tracks the upward pointer one-for-one at
        # every viewport/density. Once the slight shrink reaches its limit,
        # further travel moves the pane instead of over-scaling its contents.
        var shift:=Vector2(0,-travel+source.size.y*(1.0-scale)*.5 if _target=="tiling" else travel)
        var size:=source.size*scale
        _rects[id]=Rect2(source.get_center()-size*.5+shift,size)
    return {"ok":true,"target":_target,"rects":_rects.duplicate(),"progress":action.get("progress",0.0)}

func cancel(action: Dictionary={}) -> Dictionary:
    if not active() or (not action.is_empty() and not matches(action)): return {"ok":false}
    var result:={"ok":true,"target":_target,"rects":_originals.duplicate()}
    _clear()
    return result

func take_commit(action: Dictionary) -> Dictionary:
    if not matches(action) or not _valid_motion(action) or int(action.now_ms)<_last_ms: return {"ok":false}
    # Router remains the only gesture decision-maker. This only releases the
    # current view transform so Session's existing transition can take over.
    var result:=update(action)
    _clear()
    return result

func _clear() -> void:
    _ticket.clear();_target="";_originals.clear();_rects.clear();_last_ms=-1

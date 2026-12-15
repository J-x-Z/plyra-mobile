# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Transient view transforms only. Router decides capture/commit; Session owns
## mode, focus and saved geometry. Cancelling never writes application state.
const Preview=preload("res://scripts/window_gesture_preview.gd")
var _preview:=Preview.new()
var _views: Dictionary={}
var _home: WeakRef
var _home_visible:=false
var _return_tween: Tween

func active() -> bool:
    return _preview.active() or returning()

func returning() -> bool:
    return _return_tween!=null and _return_tween.is_valid()

func pause_return() -> void:
    if returning(): _return_tween.pause()

func resume_return() -> void:
    if returning(): _return_tween.play()

func contains(id: int) -> bool:
    return active() and _views.has(id)

func snapshot() -> Dictionary:
    return _preview.snapshot()

static func _live(view: Variant) -> bool:
    return is_instance_valid(view) and view is Control and view.is_inside_tree() and not view.is_queued_for_deletion()

func begin(action: Dictionary, views: Dictionary, home: Node3D=null, reveal_home: bool=false) -> bool:
    if active(): cancel()
    var originals: Dictionary={}
    for id in views:
        var view: Variant=views[id]
        if not id is int or not _live(view) or not view.visible: continue
        var rect: Rect2=view.get_global_rect()
        if not rect.is_finite() or not rect.has_area(): continue
        originals[id]=rect
        _views[id]={"view":weakref(view),"rect":rect,"position":view.position,"scale":view.scale,"modulate":view.modulate}
    var result: Dictionary=_preview.begin(action,originals)
    if not result.get("ok",false):
        _views.clear();return false
    if is_instance_valid(home):
        _home=weakref(home);_home_visible=home.visible
        if reveal_home and action.target=="home": home.visible=true
    _apply(result)
    return true

func update(action: Dictionary) -> bool:
    var result: Dictionary=_preview.update(action)
    if not result.get("ok",false): return false
    _apply(result)
    return true

func _apply(result: Dictionary) -> void:
    var progress: float=clampf(float(result.get("progress",0.0)),0,1)
    for id in result.rects:
        if not _views.has(id): continue
        var captured: Dictionary=_views[id]
        var view: Variant=captured.view.get_ref()
        if not _live(view) or not view.get_parent() is CanvasItem: continue
        var parent: CanvasItem=view.get_parent()
        var rect: Rect2=result.rects[id]
        view.position=parent.get_global_transform().affine_inverse()*rect.position
        view.scale=captured.scale*rect.size/captured.rect.size
        if result.target=="home":
            var color: Color=captured.modulate
            color.a*=1.0-progress
            view.modulate=color

func cancel(action: Dictionary={}, owner: Node=null, duration: float=0.0) -> bool:
    var result: Dictionary=_preview.cancel(action)
    if not result.get("ok",false):
        if not action.is_empty() or _return_tween==null: return false
        _restore();return true
    if duration<=0 or not is_instance_valid(owner) or not owner.is_inside_tree() or owner.is_queued_for_deletion():
        _restore();return true
    for captured in _views.values():
        if not _live(captured.view.get_ref()):
            _restore();return true
    # Plyra presentation choice, not a measured Windows motion constant.
    # Keep these views owned until the short return finishes, so deferred
    # Container/layout work cannot snap over the animation.
    _return_tween=owner.create_tween().set_parallel(true)
    for captured in _views.values():
        var view: Control=captured.view.get_ref()
        _return_tween.tween_property(view,"position",captured.position,duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
        _return_tween.tween_property(view,"scale",captured.scale,duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
        _return_tween.tween_property(view,"modulate",captured.modulate,duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
    _return_tween.finished.connect(_restore)
    return true

func take_commit(action: Dictionary) -> Dictionary:
    # tree_exiting runs later than queue_free(). A release in that gap must
    # never navigate on behalf of a view which has already been retired.
    for captured in _views.values():
        if not _live(captured.view.get_ref()):
            cancel()
            return {"ok":false,"reason":"view_retired"}
    var result: Dictionary=_preview.take_commit(action)
    if not result.get("ok",false): return result
    # Preserve the final visual rectangle for the existing committed transition,
    # then restore all temporary alpha/scale before Session publishes its mode.
    _restore()
    return result

func _restore() -> void:
    if _return_tween!=null and _return_tween.is_valid(): _return_tween.kill()
    _return_tween=null
    for captured in _views.values():
        var view: Variant=captured.view.get_ref()
        if not _live(view): continue
        view.position=captured.position;view.scale=captured.scale;view.modulate=captured.modulate
    var home: Variant=_home.get_ref() if _home!=null else null
    if is_instance_valid(home) and home.is_inside_tree() and not home.is_queued_for_deletion(): home.visible=_home_visible
    _views.clear();_home=null

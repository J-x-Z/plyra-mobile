# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Geometry only: callers inject screen-space platform observations. No text,
## Control mutation, persistent window coordinates or shell navigation lives here.
const STATUS_DP := 44.0
const SWIPE_DP := 28.0
const EDGE_DP:=16.0
const EPSILON := 0.0001
const MIN_DP_SCALE := 0.5
const MAX_DP_SCALE := 4.0
var epoch := 0
var _current: Dictionary = {}
var _layout_signature: Array = []
var _keyboard_signature: Array = []

func update(logical_size: Vector2, viewport_to_screen: Transform2D, safe_screen_rect: Rect2 = Rect2(), keyboard_screen_rect: Rect2 = Rect2(), options: Dictionary = {}) -> Dictionary:
    var mobile: bool = bool(options.get("mobile_safe_area", false))
    var keyboard: bool = bool(options.get("keyboard_visible", false))
    var overlay:bool=options.get("edge_navigation",false)==true
    var dp_scale: float = float(options.get("dp_scale", 1.0))
    var reason := ""
    if not _finite_vector(logical_size) or logical_size.x <= 0 or logical_size.y <= 0:
        reason = "invalid_viewport_size"
    elif not _finite_transform(viewport_to_screen) or not is_finite(viewport_to_screen.determinant()) or absf(viewport_to_screen.determinant()) <= 1.0e-10:
        reason = "invalid_screen_transform"
    elif not _finite_rect(safe_screen_rect) or not _finite_rect(keyboard_screen_rect):
        reason = "nonfinite_screen_rect"
    elif safe_screen_rect.size.x < 0 or safe_screen_rect.size.y < 0 or keyboard_screen_rect.size.x < 0 or keyboard_screen_rect.size.y < 0:
        reason = "negative_screen_rect"
    elif not is_finite(dp_scale) or dp_scale < MIN_DP_SCALE or dp_scale > MAX_DP_SCALE:
        reason = "invalid_dp_scale"
    elif not _representable_rect(safe_screen_rect) or not _representable_rect(keyboard_screen_rect):
        reason = "unrepresentable_screen_rect"
    elif mobile and not _positive_rect(safe_screen_rect):
        reason = "empty_mobile_safe_area"
    elif keyboard and not _positive_rect(keyboard_screen_rect):
        reason = "empty_keyboard_area"
    if not reason.is_empty():
        return _publish({"valid":false,"reason":reason,"keyboard_visible":false,"gesture_enabled":false}, [false, reason], [false])

    var viewport := Rect2(Vector2.ZERO, logical_size)
    if not _representable_rect(viewport):
        return _publish({"valid":false,"reason":"unrepresentable_viewport","keyboard_visible":false,"gesture_enabled":false}, [false, "unrepresentable_viewport"], [false])
    var safe := viewport
    var polygon: Array[Vector2] = []
    if mobile:
        polygon = _screen_polygon(safe_screen_rect, viewport_to_screen.affine_inverse(), viewport)
        if polygon.is_empty():
            return _publish({"valid":false,"reason":"safe_area_outside_viewport","keyboard_visible":false,"gesture_enabled":false}, [false, "safe_area_outside_viewport"], [false])
        safe = _safe_inscribed_rect(polygon, safe_screen_rect, viewport_to_screen, viewport)
    if not _positive_rect(safe) or safe.size.y <= (STATUS_DP + (EDGE_DP if overlay else SWIPE_DP)) * dp_scale:
        return _publish({"valid":false,"reason":"insufficient_safe_area","keyboard_visible":false,"gesture_enabled":false}, [false, "insufficient_safe_area"], [false])

    var status := Rect2(safe.position, Vector2(safe.size.x, STATUS_DP * dp_scale))
    var gesture := Rect2(Vector2(safe.position.x, safe.end.y - SWIPE_DP * dp_scale), Vector2(safe.size.x, SWIPE_DP * dp_scale))
    # Handheld gestures live at the edge, not in a drawn footer. Keep the
    # corners free for app controls. Real system cutouts are still excluded.
    if overlay:
        var width:=minf(safe.size.x*.54,202*dp_scale)
        gesture=Rect2(safe.get_center().x-width*.5,safe.end.y-EDGE_DP*dp_scale,width,EDGE_DP*dp_scale)
    var content := Rect2(Vector2(safe.position.x, status.end.y), Vector2(safe.size.x, (safe.end.y if overlay else gesture.position.y) - status.end.y))
    var occlusion := Rect2()
    if keyboard:
        var keyboard_polygon := _screen_polygon(keyboard_screen_rect, viewport_to_screen.affine_inverse(), viewport)
        if not keyboard_polygon.is_empty(): occlusion = _bounds(keyboard_polygon)
    # Content remains the baseline layout even when the keyboard fills it.
    # available_rect is a separate temporary region, never a persisted size.
    var available := content
    var docked := _positive_rect(occlusion) and occlusion.position.x <= content.position.x + EPSILON and occlusion.end.x >= content.end.x - EPSILON and occlusion.end.y >= safe.end.y - EPSILON
    if keyboard and docked:
        available.size.y = maxf(0.0, minf(content.end.y, occlusion.position.y) - content.position.y)
    # Scalar inputs are doubles, while Vector2/Rect2 may use float32. Validate
    # the actual derived representation, including endpoint cancellation and
    # area overflow, before publishing it as usable input geometry.
    if not _positive_rect(status) or not _positive_rect(content) or not _positive_rect(gesture) or not _representable_rect(occlusion) or not _representable_rect(available):
        return _publish({"valid":false,"reason":"unrepresentable_derived_geometry","keyboard_visible":false,"gesture_enabled":false}, [false, "unrepresentable_derived_geometry"], [false])
    var result := {
        "valid":true,"reason":"","viewport_rect":viewport,
        "safe_source":"mobile_display" if mobile else "viewport_fallback",
        "system_safe_rect":safe,"safe_polygon":polygon,
        "system_insets":{"left":safe.position.x,"top":safe.position.y,"right":viewport.end.x-safe.end.x,"bottom":viewport.end.y-safe.end.y},
        "status_rect":status,"content_rect":content,"gesture_rect":gesture,
        "keyboard_visible":keyboard,"keyboard_rect":occlusion,"keyboard_docked":docked,
        "gesture_enabled":not keyboard,"available_rect":available,"dp_scale":dp_scale,
    }
    return _publish(result, [true, logical_size, viewport_to_screen, mobile, safe, dp_scale, overlay], [keyboard, occlusion])

func snapshot() -> Dictionary:
    return _current.duplicate(true)

func layout_for_focus(base_window_rect: Rect2, base_editor_rect: Rect2, margin_dp: float = 12.0) -> Dictionary:
    var neutral := {"valid":true,"avoiding":false,"window_rect":base_window_rect,"editor_target_rect":base_editor_rect,"scroll_delta":Vector2.ZERO,"needs_scroll":false,"blocked":false}
    if not _current.get("valid", false) or not _positive_rect(base_window_rect) or not _positive_rect(base_editor_rect) or not is_finite(margin_dp) or margin_dp < 0:
        neutral.valid = false
        return neutral
    if not _current.keyboard_visible or not _positive_rect(_current.keyboard_rect): return neutral
    var keyboard: Rect2 = _current.keyboard_rect
    var margin: float = margin_dp * _current.dp_scale
    var expanded := base_editor_rect.grow(margin)
    if not is_finite(margin) or not _representable_rect(expanded):
        neutral.valid = false
        return neutral
    if not expanded.intersects(keyboard): return neutral
    var content: Rect2 = _current.content_rect
    var overlap := content.intersection(keyboard)
    if not _positive_rect(overlap): return neutral
    var areas: Array[Rect2] = [
        Rect2(content.position, Vector2(content.size.x, maxf(0, overlap.position.y-content.position.y))),
        Rect2(Vector2(content.position.x, overlap.end.y), Vector2(content.size.x, maxf(0, content.end.y-overlap.end.y))),
        Rect2(content.position, Vector2(maxf(0, overlap.position.x-content.position.x), content.size.y)),
        Rect2(Vector2(overlap.end.x, content.position.y), Vector2(maxf(0, content.end.x-overlap.end.x), content.size.y)),
    ]
    var best: Dictionary = {}
    var best_cost := INF
    for area in areas:
        if not _positive_rect(area): continue
        var pad := minf(margin, minf(area.size.x, area.size.y) * 0.2)
        var inner := area.grow(-pad)
        var editor_size := base_editor_rect.size.min(inner.size)
        var target := Rect2(base_editor_rect.position.clamp(inner.position, inner.end-editor_size), editor_size)
        var clipped_editor := editor_size != base_editor_rect.size
        var cost := base_editor_rect.position.distance_squared_to(target.position) + (1.0e12 if clipped_editor else 0.0)
        if cost >= best_cost: continue
        var window_size := base_window_rect.size.min(area.size)
        var window := Rect2(base_window_rect.position.clamp(area.position, area.end-window_size), window_size)
        var predicted_editor := base_editor_rect.position + window.position-base_window_rect.position
        if not _positive_rect(window) or not _positive_rect(target) or not predicted_editor.is_finite() or not (predicted_editor-target.position).is_finite(): continue
        best = {"valid":true,"avoiding":true,"window_rect":window,"editor_target_rect":target,"scroll_delta":predicted_editor-target.position,"needs_scroll":clipped_editor or predicted_editor != target.position,"blocked":false,"avoidance_area":area}
        best_cost = cost
    if best.is_empty():
        # Keep baseline geometry intact. The caller can show a compact input
        # surface or wait for keyboard dismissal; this never becomes HOME.
        neutral.avoiding = true; neutral.needs_scroll = true; neutral.blocked = true
        return neutral
    return best

func _publish(value: Dictionary, layout_signature: Array, keyboard_signature: Array) -> Dictionary:
    var initialized := not _current.is_empty()
    var layout_changed := initialized and layout_signature != _layout_signature
    var keyboard_changed := initialized and keyboard_signature != _keyboard_signature
    if not initialized or layout_changed or keyboard_changed: epoch += 1
    value["epoch"] = epoch
    value["cancel_gestures"] = layout_changed or keyboard_changed
    value["reset_avoidance"] = layout_changed or keyboard_changed
    _layout_signature = layout_signature.duplicate(true)
    _keyboard_signature = keyboard_signature.duplicate(true)
    _current = value.duplicate(true)
    return snapshot()

func _finite_vector(value: Vector2) -> bool:
    return is_finite(value.x) and is_finite(value.y)
func _finite_rect(value: Rect2) -> bool:
    return _finite_vector(value.position) and _finite_vector(value.size) and _finite_vector(value.end)
func _representable_rect(value: Rect2) -> bool:
    if not _finite_rect(value) or value.size.x < 0 or value.size.y < 0 or not is_finite(value.get_area()): return false
    if value.size.x > 0 and value.end.x <= value.position.x: return false
    if value.size.y > 0 and value.end.y <= value.position.y: return false
    # Zero-height available_rect under a fully docked keyboard is legitimate.
    return true
func _positive_rect(value: Rect2) -> bool:
    return _representable_rect(value) and value.size.x > EPSILON and value.size.y > EPSILON
func _finite_transform(value: Transform2D) -> bool:
    return _finite_vector(value.x) and _finite_vector(value.y) and _finite_vector(value.origin)

func _screen_polygon(rect: Rect2, inverse: Transform2D, viewport: Rect2) -> Array[Vector2]:
    var polygon: Array[Vector2] = []
    for point in _corners(rect):
        var mapped: Vector2 = inverse * point
        if not _finite_vector(mapped): return []
        polygon.append(mapped)
    for edge in [[0, viewport.position.x, true], [0, viewport.end.x, false], [1, viewport.position.y, true], [1, viewport.end.y, false]]:
        polygon = _clip_axis(polygon, int(edge[0]), float(edge[1]), bool(edge[2]))
        if polygon.is_empty(): break
    return polygon
func _clip_axis(polygon: Array[Vector2], axis: int, limit: float, lower: bool) -> Array[Vector2]:
    var output: Array[Vector2] = []
    if polygon.is_empty(): return output
    var previous: Vector2 = polygon.back()
    var previous_in: bool = previous[axis] >= limit if lower else previous[axis] <= limit
    for current in polygon:
        var current_in := current[axis] >= limit if lower else current[axis] <= limit
        if current_in != previous_in:
            var t: float = (limit-previous[axis]) / (current[axis]-previous[axis])
            output.append(previous.lerp(current, t))
        if current_in: output.append(current)
        previous = current; previous_in = current_in
    return output
func _corners(rect: Rect2) -> Array[Vector2]:
    return [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]
func _bounds(polygon: Array[Vector2]) -> Rect2:
    var start := polygon[0]
    var end := start
    for point in polygon: start = start.min(point); end = end.max(point)
    return Rect2(start, end-start)
func _contains_inclusive(rect: Rect2, point: Vector2) -> bool:
    return point.x >= rect.position.x-EPSILON and point.y >= rect.position.y-EPSILON and point.x <= rect.end.x+EPSILON and point.y <= rect.end.y+EPSILON
func _rect_is_safe(rect: Rect2, screen_rect: Rect2, transform: Transform2D, viewport: Rect2) -> bool:
    for point in _corners(rect):
        if not _contains_inclusive(viewport, point) or not _contains_inclusive(screen_rect, transform * point): return false
    return true
func _safe_inscribed_rect(polygon: Array[Vector2], screen_rect: Rect2, transform: Transform2D, viewport: Rect2) -> Rect2:
    var bounds := _bounds(polygon)
    if _rect_is_safe(bounds, screen_rect, transform, viewport): return bounds
    # A rotated/sheared inverse is a polygon, and its bounding box can include
    # unsafe corners. Use a conservative inscribed rectangle, not that box.
    var center := Vector2.ZERO
    for point in polygon: center += point
    center /= polygon.size()
    var half := (center-bounds.position).min(bounds.end-center)
    var low := 0.0
    var high := 1.0
    for step in range(32):
        var scale := (low+high) * 0.5
        var candidate := Rect2(center-half*scale, half*scale*2.0)
        if _rect_is_safe(candidate, screen_rect, transform, viewport): low = scale
        else: high = scale
    return Rect2(center-half*low, half*low*2.0)

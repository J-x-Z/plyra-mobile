# SPDX-License-Identifier: GPL-3.0-only
extends Control
## Tiled windows at the same depth can share one background copy. A window
## touching an earlier panel in this batch starts a new copy so foreground
## acrylic sees all applications below it. Capture before the window itself
## draws its shadow, even for a single window, to keep moving glass stable.
const COPY:="WindowUnderlayCopy"
var _active:=false
var _dirty:=false

func _ready() -> void:
    item_rect_changed.connect(invalidate)
    child_order_changed.connect(invalidate)

# Reparenting under the desktop camera leaves and re-enters the tree.
# _ready runs once. Pair the renderer connection with _exit_tree instead.
func _enter_tree() -> void:
    RenderingServer.frame_pre_draw.connect(prepare)
    invalidate()

func _exit_tree() -> void:
    if RenderingServer.frame_pre_draw.is_connected(prepare):RenderingServer.frame_pre_draw.disconnect(prepare)

func watch(view:Control) -> void:
    var holder:=view.get_node_or_null("UIAcrylicSurface")
    if holder==null or view.has_node(COPY):return
    var capture:=BackBufferCopy.new()
    capture.name=COPY
    capture.copy_mode=BackBufferCopy.COPY_MODE_VIEWPORT
    capture.show_behind_parent=true
    capture.hide()
    view.add_child(capture,false,Node.INTERNAL_MODE_FRONT)
    holder.visibility_changed.connect(invalidate)
    view.item_rect_changed.connect(invalidate)
    view.visibility_changed.connect(invalidate)
    invalidate()

func group_windows(enabled:bool) -> void:
    if _active==enabled:return
    _active=enabled
    _dirty=true
    prepare()

func invalidate() -> void:
    if _active:_dirty=true

func prepare() -> void:
    if not _dirty or not is_inside_tree():return
    _dirty=false
    var batch:Array[Rect2]=[]
    # A zoomed desktop can show windows outside this layer's original size.
    # Only a clipping layer may cull those surfaces against its own bounds.
    var clip:=get_global_rect() if clip_contents else get_viewport_rect()
    for view in get_children():
        if not view is Control or view.is_queued_for_deletion():continue
        var early:=view.get_node_or_null(COPY) as BackBufferCopy
        if early==null:continue
        var holder:=view.get_node_or_null("UIAcrylicSurface") as Node2D
        var original:=view.get_node_or_null("UIAcrylicSurface/BackdropCopy") as BackBufferCopy
        var start:=false
        if _active and view.is_visible_in_tree() and is_instance_valid(holder) and is_instance_valid(original):
            # Preview transforms and cancel tweens can cross a screen edge
            # without changing the session's logical rectangle.
            var region:Rect2=view.get_global_rect().intersection(clip)
            if holder.visible!=region.has_area():holder.visible=region.has_area()
            if region.has_area() and original.copy_mode!=BackBufferCopy.COPY_MODE_DISABLED:
                for lower in batch:
                    if region.intersects(lower):
                        batch.clear()
                        break
                start=batch.is_empty()
                batch.append(region)
        if early.visible!=start:early.visible=start
        if is_instance_valid(original) and original.visible==_active:original.visible=not _active

# FVPROV1 3249 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkN2JjZjU3NjhiMTE1NjZkNzYyYjE5ZDQ5YmQ5YzgzMzhhZWYxZWU4M2E1YWNjZTRlYmEzNDdkM2Y3MGEwZGI0IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3dvcmtzcGFjZV9hY3J5bGljLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiOTNiODE1OWJiODEwMWE0ZTRiM2Q5ZDdlNWQ1NjEzYzNmZjY3ZTliNDVlMjgzZGNlNzJjMTc0Y2Q4YmVlMGQ2NjdlODViMDdkMGU2NjFjMGI0ZjBlMWI5MTYyNzQ3ZGU4MDAyNTQ1MWY1OGE5NDMwZjc5NzRhZDJjOGYzYjMwMDAifV19XQ== FVPROV1-END

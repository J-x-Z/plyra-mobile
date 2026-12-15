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
    RenderingServer.frame_pre_draw.connect(prepare)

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
    var clip:=get_global_rect()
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

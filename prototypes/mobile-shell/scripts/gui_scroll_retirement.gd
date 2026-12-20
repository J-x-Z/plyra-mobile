# SPDX-License-Identifier: GPL-3.0-only
extends Node
## Retire captured native ScrollContainers on cancellation and owned released
## inertia on context retirement. Normal motion and Up stay engine-owned.
const Router=preload("res://scripts/touch_router.gd")
const RETIREMENT_META:="plyra_gui_retirement"
var _watched: Dictionary={}
var _captured: Dictionary={}
var _retiring:=false
var _native_touch:=false

func _ready() -> void:
    get_tree().node_added.connect(_node_added)
    get_tree().node_removed.connect(_node_removed)
    _watch_existing(get_parent())

func _watch_existing(node: Node) -> void:
    _node_added(node)
    for child: Node in node.get_children(): _watch_existing(child)

func _node_added(node: Node) -> void:
    if not node is ScrollContainer or not is_instance_valid(get_parent()) \
        or not get_parent().is_ancestor_of(node) or node.get_viewport()!=get_viewport(): return
    var id: int=node.get_instance_id()
    if _watched.has(id): return
    var reference: WeakRef=weakref(node)
    var listener:=_observe_gui.bind(reference)
    _watched[id]={"owner":reference,"listener":listener}
    node.gui_input.connect(listener)

func _node_removed(node: Node) -> void:
    var id: int=node.get_instance_id()
    _captured.erase(id)
    if not _watched.has(id): return
    var listener: Callable=_watched[id].listener
    _watched.erase(id)
    if node.is_connected("gui_input",listener): node.disconnect("gui_input",listener)

# Godot 4.8 scrolls on ScreenDrag. Restore the primary touch only for
# native scroll surfaces. Never send both representations to a button.
# The router still owns edge handoff and cancellation, including on Up.
func scroll_event(event:InputEvent,over_scroll:bool)->InputEvent:
    if event.device!=Router.GUI_TOUCH_DEVICE:return event
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        if event.pressed:_native_touch=over_scroll
        if not _native_touch:return event
        _native_touch=event.pressed
        var touch:=InputEventScreenTouch.new()
        touch.device=event.device
        touch.position=event.position
        touch.pressed=event.pressed
        touch.canceled=event.canceled or event.get_meta(RETIREMENT_META,false)
        return touch
    if _native_touch and event is InputEventMouseMotion:
        var drag:=InputEventScreenDrag.new()
        drag.device=event.device
        drag.position=event.position
        drag.relative=event.relative
        drag.screen_relative=event.screen_relative
        return drag
    return event

func _observe_gui(event: InputEvent, owner: WeakRef) -> void:
    if event.device!=Router.GUI_TOUCH_DEVICE:return
    if not event is InputEventScreenTouch and not (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT):return
    var scroll: Variant=owner.get_ref()
    if not is_instance_valid(scroll): return
    var id: int=scroll.get_instance_id()
    if event.pressed: _captured[id]=owner
    else: _captured.erase(id)

func before_events(events: Array) -> void:
    for event: Variant in events:
        if event is InputEventMouse and event.device==Router.GUI_TOUCH_DEVICE \
            and event.get_meta(RETIREMENT_META,false)==true:
            _retire_native_scrolls()
            return

func _retire_native_scrolls() -> void:
    var owners: Array=_captured.values()
    _captured.clear() # Native scroll_ended callbacks may synchronously reenter.
    _retire_scrolls(owners)

func retire_context() -> void:
    # Native inertia outlives an ordinary Up. Lifecycle retirement must also
    # stop those released scrollers; ordinary Up still keeps native inertia.
    var owners: Array=[]
    for entry: Dictionary in _watched.values(): owners.append(entry.owner)
    _captured.clear()
    _retire_scrolls(owners)

func _retire_scrolls(owners: Array) -> void:
    if _retiring: return
    _retiring=true
    for reference: WeakRef in owners:
        var scroll: Variant=reference.get_ref()
        if not is_instance_valid(scroll) or not scroll is ScrollContainer \
            or not scroll.is_inside_tree() or scroll.is_queued_for_deletion() \
            or not is_instance_valid(get_parent()) or not get_parent().is_ancestor_of(scroll) \
            or scroll.get_viewport()!=get_viewport(): continue
        # Godot 6b1d9928d set_v_scroll() calls _cancel_drag() even for the same
        # rendered integer offset. This stops captured native speed using its
        # public API, without fabricating a drag or touching another owner.
        scroll.scroll_vertical=scroll.scroll_vertical
    _retiring=false

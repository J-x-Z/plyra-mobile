# SPDX-License-Identifier: GPL-3.0-only
extends LineEdit
## A native input focus target for an enabled Wayland text-input. This is not
## a copy of the other application's document. It receives only local commits.
const Native=preload("res://scripts/ime/native_edit_adapter.gd")
var surface:Control
var _serial:=0
var _context:Dictionary={}
var _armed:=false
var _preedit:=""
# Same-field taps may not cause another Wayland enable. Wait for a complete
# tap and let the client revoke text focus before resizing its surface.
const REFOCUS_MS:=60
const Router=preload("res://scripts/touch_router.gd")
var _dismissed:=false
var _origin:=Vector2.INF
var _reopen_at:=0
var _tap_device:=0

func _ready() -> void:
    name="WaylandTextInput"
    focus_mode=FOCUS_CLICK
    mouse_filter=MOUSE_FILTER_IGNORE
    accessibility_name="应用输入"
    modulate.a=0
    position=Vector2(1,1)
    max_length=1024
    context_menu_enabled=false
    select_all_on_focus=false
    middle_mouse_paste_enabled=false
    if is_instance_valid(surface):surface.gui_input.connect(_observe_tap)
    text_changed.connect(_changed)
    focus_exited.connect(_discard)
    visibility_changed.connect(_visibility)

func dismiss_keyboard() -> void:
    _dismissed=true
    _origin=Vector2.INF
    _reopen_at=0

func _observe_tap(event:InputEvent) -> void:
    if not _dismissed or not _armed or not has_focus():return
    if not (event is InputEventMouseButton or event is InputEventMouseMotion):return
    if event.device<0 and event.device!=Router.GUI_TOUCH_DEVICE:return
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
        _origin=event.position if surface.rendered_rect.has_point(event.position) else Vector2.INF
        _tap_device=event.device
        _reopen_at=0
        return
    if not _origin.is_finite() or _tap_device!=event.device:return
    var density:=clampf(surface.size.x/400.0,1.0,4.0)
    if event.position.distance_to(_origin)>Router.HOME_SLOP_DP*density:
        _origin=Vector2.INF
    elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        _origin=Vector2.INF
        if not event.canceled:_reopen_at=Time.get_ticks_msec()+REFOCUS_MS

func take_reopen() -> bool:
    if not _dismissed or _reopen_at==0 or Time.get_ticks_msec()<_reopen_at:return false
    if not _can_write() or not surface.contact.is_empty() or surface.pending_id!=0:return false
    _dismissed=false
    _reopen_at=0
    return true

func _visibility() -> void:
    if not is_visible_in_tree():retire()

func _eligible() -> bool:
    if not Native.has_live_ancestry(self) or not is_visible_in_tree() or not is_instance_valid(surface):return false
    if not surface.desired_visible or not surface.desired_focused or not surface._authority_current():return false
    var backend:RefCounted=surface.host.backend
    return backend!=null and backend.has_method("accepts_text") and backend.accepts_text(surface.instance_id,surface.owner_epoch)

func _discard() -> void:
    _serial+=1
    _dismissed=false
    _reopen_at=0
    _origin=Vector2.INF
    _context={}
    _preedit=""
    cancel_ime()
    if not text.is_empty():clear()

func retire() -> void:
    if not _armed and not has_focus():return
    _armed=false
    if has_focus():release_focus()
    else:_discard()

func sync() -> void:
    if not _eligible():
        retire()
        return
    var private_mode:bool=surface.host.backend.private_field(surface.instance_id,surface.owner_epoch)
    if _armed and (secret!=private_mode or _context.get("instance")!=surface.instance_id or _context.get("epoch")!=surface.owner_epoch):
        retire()
    if _armed or not surface._frame_current() or not surface.contact.is_empty():return
    var owner:=get_viewport().gui_get_focus_owner()
    if (owner is LineEdit or owner is TextEdit) and owner!=self:return
    secret=private_mode
    _context={"instance":surface.instance_id,"epoch":surface.owner_epoch}
    _armed=true
    grab_focus()
    if not has_focus():retire()

func _can_write() -> bool:
    return _armed and has_focus() and _eligible() and _context.get("instance")==surface.instance_id and _context.get("epoch")==surface.owner_epoch and surface._frame_current()

func _changed(value:String) -> void:
    if not value.is_empty():_commit.call_deferred(_serial)

func _commit(serial:int) -> void:
    if _serial!=serial or text.is_empty() or has_ime_text():return
    var value:=text
    clear()
    if _can_write():
        _preedit=""
        surface.commit_text(value)

func sync_preedit(value:String) -> void:
    if secret or _preedit==value or not _can_write():return
    if value.is_empty():
        surface.clear_host_preedit()
        _preedit=""
    else:
        var result:Dictionary=surface.update_host_preedit(value,value.length(),value.length())
        if result.get("status","rejected")!="rejected":_preedit=value

func _gui_input(event:InputEvent) -> void:
    if not event is InputEventKey or not event.pressed or event.echo:return
    if not Native.keyboard_action_allowed(event) or not _can_write():return
    if event.keycode not in [KEY_ENTER,KEY_BACKSPACE,KEY_DELETE,KEY_LEFT,KEY_RIGHT]:return
    _commit(_serial)
    if _can_write() and surface.soft_control(event.keycode):accept_event()

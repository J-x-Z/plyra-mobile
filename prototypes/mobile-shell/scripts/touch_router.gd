# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## One input owner per down/up sequence. This class never changes the scene tree.
## GUI compatibility events are returned to the caller, never reinjected here.
signal home_context_canceled(reason: String)
signal workspace_context_canceled(reason: String)
const GUI_TOUCH_DEVICE := -1007
const GUI_RETIREMENT_META := "plyra_gui_retirement"
const MAX_RETIRED_BACK_MOUSE := 64
# Provisional Plyra logical Home threshold, not a Windows calibrated value.
const HOME_SLOP_DP := 8.0
# Plyra defaults in logical pixels. Crossing SEARCH_DP permanently gives the
# sequence to Search, even when it reverses before the final sample.
const TURN_DP:=31.0
const SEARCH_DP:=96.0
# Handheld distances are in logical pixels. Home keeps the invisible central
# navigation band. Only the two adjacent strips may start an upward search.
const SEARCH_HEIGHT_DP := 48.0
const SEARCH_WIDTH_DP := 96.0
const SEARCH_CORNER_DP := 16.0
const SEARCH_LIFT_DP := 72.0
const EDGE_SLOP_DP := 7.0
const EDGE_DECIDE_DP := 14.0
const EDGE_HOLD_MS := 180
const EDGE_RETREAT_DP := 10.0
const SHADE_REACH_DP := 10.0
const MIN_HOME_DP_SCALE := 0.5
const MAX_HOME_DP_SCALE := 4.0
const DEFAULTS := {
    "tap_slop": 8.0, "tap_ms": 350, "axis_ratio": 1.5,
    "phone_edges": false, "phone_navigation": false, "bottom_band": 24.0, "up_threshold": 64.0,
    "down_threshold": 72.0, "gesture_ms": 900,
    "home_editing": false, "home_search": false, "home_turn":false, "long_press_ms": 500, "home_dp_scale": 1.0,
    # Opt-in client gesture. Host excludes system/status/IME/chrome geometry.
    "back_enabled": false, "back_rect": Rect2(), "back_edge": 20.0,
    "back_threshold": 64.0, "back_axis_ratio": 1.5, "back_ms": 900,
    "back_home": false, "back_exclusions": [], "back_mouse_preview": false,
    "chrome_enabled": false, "chrome_open": false, "chrome_rect": Rect2(),
    "chrome_split": 0.0, "chrome_panel_rect": Rect2(), "chrome_panel": "notifications",
    "chrome_threshold": 64.0, "chrome_axis_ratio": 1.5, "chrome_ms": 900,
    "chrome_exclusions": [], "chrome_mouse_preview": false,
}
var mode := "home"
var viewport_size := Vector2(390, 844)
var regions: Array = []
var options: Dictionary = DEFAULTS.duplicate()
var contacts: Dictionary = {}
var next_sequence := 0
var gui_primary := ""
var pending_gui_releases: Array[InputEvent] = []
var retired_back_mouse: Dictionary = {}
# Ordinary Home input keeps its own clock tombstone across contact/context
# retirement. Motion admission never decides whether a tile may launch.
var home_time_ms := -1

func configure(next_mode: String, size: Vector2, hit_regions: Array, settings: Dictionary = {}) -> Array:
    var canceled: Array = []
    var next_editing: bool = settings.get("home_editing", false) is bool and settings.get("home_editing", false)
    var next_home_scale: float = _normalized_home_scale(settings.get("home_dp_scale", 1.0))
    var home_density_changed: bool = (mode == "home" or next_mode == "home") \
        and next_home_scale != float(options.get("home_dp_scale", 1.0))
    var phone_edges: bool = settings.get("phone_edges", false) is bool and settings.get("phone_edges", false)
    var back := _back_configuration(size, settings)
    var chrome := _chrome_configuration(size, settings)
    # Enabling navigation after a normal Home hold must not retire that hold's
    # promoted tile drag. Existing non-back contacts never gain this authority.
    var back_changed: bool = _has_back_contact() and _back_signature(back) != _back_signature(options)
    var chrome_changed: bool = not contacts.is_empty() and _chrome_signature(chrome) != _chrome_signature(options) \
        and not _home_promotion_keeps_chrome(next_mode, size, next_editing, chrome)
    # Hiding the search keyboard changes only the exclusion at the bottom.
    # A captured result above both rectangles must still receive Up, even
    # when button Down takes focus from the filter and hides the keyboard.
    if chrome_changed and next_mode==mode and contacts.size()==1:
        var current: Dictionary=contacts.values()[0]
        var library:bool=mode=="home" and current.id is String and current.id in ["library","library_search"]
        var result_id:Variant=settings.get("settings_results",-1)
        var result:bool=mode in ["fullscreen","tiling"] and result_id is int and result_id>0 and current.id is int and is_same(options.get("settings_results",-1),result_id) and current.id==result_id and current.role=="app_content" and current.owner=="gui"
        if (library or result) and current.chrome_gesture=="" and current.back_side=="":
            var previous:=options.duplicate()
            previous["chrome_exclusions"]=chrome.chrome_exclusions
            if _chrome_signature(previous)==_chrome_signature(chrome):
                chrome_changed=false
                for rect in options.chrome_exclusions+chrome.chrome_exclusions:
                    if rect.has_point(current.start): chrome_changed=true;break
    var layout_changed: bool = next_mode != mode or size != viewport_size \
        or phone_edges != options.phone_edges or (phone_edges and next_home_scale != options.home_dp_scale) \
        or (bool(options.home_editing) and not next_editing) or back_changed or chrome_changed
    if layout_changed or home_density_changed:
        canceled = cancel_all("layout_changed" if layout_changed else "home_density_changed")
    mode = next_mode
    viewport_size = size.max(Vector2.ONE)
    regions = hit_regions.duplicate(true)
    options = DEFAULTS.duplicate()
    options.merge(settings, true)
    options.merge(back, true)
    options.merge(chrome, true)
    options.phone_edges = phone_edges
    options.home_editing = next_editing
    options.home_search = not next_editing and settings.get("home_search") is bool and settings.get("home_search",false)
    options.home_turn=options.home_search and settings.get("home_turn") is bool and settings.home_turn
    options.home_dp_scale = next_home_scale
    var hold: Variant = settings.get("long_press_ms", DEFAULTS.long_press_ms)
    options.long_press_ms = hold if hold is int and hold >= 250 and hold <= 1500 else DEFAULTS.long_press_ms
    if settings.has("bottom_edge"):
        options.bottom_band = float(settings.bottom_edge)
    # A newly opened popup or platform keyboard revokes the original bar.
    for contact: Dictionary in contacts.values():
        if contact.get("gui_pending",false):
            var current:=_hit(contact.start)
            if current.role != contact.role or not is_same(current.get("id", ""), contact.id):
                canceled.append_array(cancel_all("edge_target_changed"))
                break
        if contact.role=="bottom" and _hit(contact.start).role!="bottom":
            canceled.append_array(cancel_all("navigation_band_changed"))
            break
    # A popup or newly protected control can appear without changing mode or
    # size. It must retire a previously captured edge, including its GUI down.
    for contact: Dictionary in contacts.values():
        var side := str(contact.get("back_side", ""))
        if side.is_empty() and not _back_mouse_owned(contact): continue
        var hit := _hit(contact.start)
        var role := str(hit.role)
        if not side.is_empty():
            if _back_side(contact.start, role, contact.source, hit.get("id")) == side: continue
        # A yielded mouse sequence can still be canceled by a new modal.
        elif _back_role_allowed(role, hit.get("id")): continue
        canceled.append_array(cancel_all("back_region_changed"))
        break
    for contact: Dictionary in contacts.values():
        var gesture := str(contact.get("chrome_gesture", ""))
        var role := str(_hit(contact.start).role)
        if not gesture.is_empty():
            if _chrome_target(contact.start, role, contact.source) == gesture: continue
        elif _chrome_mouse_owned(contact):
            if _chrome_role_allowed(role): continue
        else: continue
        canceled.append_array(cancel_all("chrome_region_changed"))
        break
    return canceled

# A captured drag consumes deltas only. Presses, releases, a second finger,
# modal/edge captures and GUI ownership always go through fresh hit regions.
func direct_motion(event:InputEvent) -> bool:
    if contacts.size()!=1 or not gui_primary.is_empty() or event.device==GUI_TOUCH_DEVICE:return false
    var key:String
    if event is InputEventScreenDrag:
        key="touch:%d:%d"%[event.device,event.index]
    elif event is InputEventMouseMotion:
        key="mouse:%d"%event.device
    else:return false
    var item:Dictionary=contacts.get(key,{})
    if item.get("owner")!="shell" or item.get("back_side","")!="" or item.get("chrome_gesture","")!="":return false
    if mode=="tiling":return item.state in ["window_move","canvas_pan"]
    return mode=="home" and item.state in ["home_pan","home_search","tile_turn"] and not options.home_editing

func feed(event: InputEvent, now_ms: int = -1) -> Dictionary:
    if now_ms < 0:
        now_ms = Time.get_ticks_msec()
    if event.device == GUI_TOUCH_DEVICE:
        return _result(false, "gui")
    if drain_retired_mouse(event):
        return _result(true, "shell")
    # A primary touch owns the GUI mouse capture until its release/cancel.
    # Physical mouse motion must not move that capture outside a Button, and
    # another mouse driver must not press/release the same compatibility stream.
    if event is InputEventMouse and not gui_primary.is_empty():
        # A mouse that was already down before this touch must still retire
        # its own bookkeeping on up. Never release or reinject the touch's
        # native capture, and never turn that old mouse release into an action.
        if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and not event.pressed:
            contacts.erase("mouse:%d" % event.device)
        return _result(true, "gui")
    if event is InputEventScreenTouch:
        var key := "touch:%d:%d" % [event.device, event.index]
        if event.canceled:
            return _finish(key, event.position, now_ms, true)
        if event.pressed:
            return _begin(key, event.position, now_ms, "touch", event.index)
        return _finish(key, event.position, now_ms, false)
    if event is InputEventScreenDrag:
        return _move("touch:%d:%d" % [event.device, event.index], event.position, now_ms)
    if event is InputEventMouseButton:
        if event.button_index == MOUSE_BUTTON_LEFT:
            var key := "mouse:%d" % event.device
            if event.pressed:
                return _begin(key, event.position, now_ms, "mouse", -1)
            return _finish(key, event.position, now_ms, false)
        if event.pressed and contacts.is_empty():
            var hit := _hit(event.position)
            if not _external(str(hit.role)) and mode in ["home", "tiling"]:
                var delta := Vector2.ZERO
                if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_LEFT]:
                    delta.x = 48.0 * event.factor
                elif event.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_RIGHT]:
                    delta.x = -48.0 * event.factor
                if delta != Vector2.ZERO:
                    var action := {"kind": "home_pan" if mode == "home" else "canvas_pan", "delta": delta}
                    if mode == "home":
                        action.merge({"source": "wheel", "position": event.position, "now_ms": now_ms})
                    return _result(true, "shell", [action])
    if event is InputEventMouseMotion:
        return _move("mouse:%d" % event.device, event.position, now_ms)
    return _result(false, "none")

# The shell revalidates the hit target once, immediately before handoff.
func gui_hold_due(now_ms: int) -> bool:
    if gui_primary.is_empty() or not contacts.has(gui_primary): return false
    var held: Dictionary = contacts[gui_primary]
    return held.get("gui_pending", false) and now_ms >= int(held.last_ms) \
        and now_ms - int(held.started_ms) >= EDGE_HOLD_MS and held.max_distance <= EDGE_SLOP_DP * options.home_dp_scale

func advance(now_ms: int = -1) -> Dictionary:
    # The caller supplies the same monotonic millisecond clock as feed(). No
    # frame count or timer signal can promote an already retired contact.
    if now_ms < 0: now_ms = Time.get_ticks_msec()
    if gui_hold_due(now_ms):
        # Deliver stationary presses early enough for app long-press handlers.
        # Once delivered, the edge cannot recapture this scroll or selection.
        var pending: Dictionary = contacts[gui_primary]
        pending.back_side = ""
        pending.chrome_gesture = ""
        pending.last_ms = now_ms
        var held := _result(true, "gui")
        _gui_down(pending, held)
        return held
    for active_key in contacts.keys():
        var active: Dictionary = contacts[active_key]
        var workspace_direct:=bool(active.get("workspace_preview",false))
        var back_direct:=str(active.get("back_state",""))=="locked"
        var chrome_direct:=str(active.get("chrome_state",""))=="locked"
        if not workspace_direct and not back_direct and not chrome_direct: continue
        # Once vertical intent owns a direct preview, a slow drag or stationary
        # hold is not a lost touch. Context/backend cancellation retires it;
        # gesture_ms only limits an unclaimed candidate, not direct control.
        if now_ms < int(active.last_ms):
            var expired: Array=_workspace_cancel_actions(active_key,active,"clock_reversed")
            if back_direct:
                active.back_state="canceled"
                expired.append(_back_cancel_action(active_key,active,"clock_reversed"))
            if chrome_direct:
                active.chrome_state="canceled"
                expired.append(_chrome_cancel_action(active_key,active,"clock_reversed"))
            active.state="canceled"
            return _result(true,"shell",expired)
        active.last_ms=now_ms
    if mode == "home":
        if now_ms < home_time_ms:
            var clock_cancels: Array = []
            for active_key in contacts.keys():
                var active: Dictionary = contacts[active_key]
                if _home_clock_contact(active) and active.state in ["pending", "home_pan", "home_search", "tile_turn"]:
                    clock_cancels.append_array(_home_cancel_actions(active_key, active, "clock_reversed"))
                    active.state = "canceled"
            if not clock_cancels.is_empty(): return _result(true, "shell", clock_cancels)
        else:
            home_time_ms = now_ms
    if mode != "home" or contacts.size() != 1: return _result(false, "none")
    var key: String = contacts.keys()[0]
    var contact: Dictionary = contacts[key]
    if contact.owner != "shell" or contact.role != "tile" or contact.state not in ["pending", "tile_move"]:
        return _result(false, "none")
    if now_ms < int(contact.last_ms):
        var canceled: Array = _home_cancel_actions(key, contact, "clock_reversed")
        if contact.state == "tile_move": canceled.append(_tile_action("home_tile_cancel", key, contact, contact.last, "clock_reversed"))
        contact.state = "canceled"
        return _result(not canceled.is_empty(), "shell", canceled)
    contact.last_ms = now_ms
    if contact.state != "pending" or not contact.last.is_finite() or float(contact.max_distance) > _home_slop_px(contact):
        return _result(false, "none")
    if now_ms - int(contact.started_ms) < int(options.long_press_ms): return _result(false, "none")
    var actions: Array = _home_cancel_actions(key, contact, "long_press")
    contact.state = "tile_move"
    actions.append(_tile_action("home_edit_begin", key, contact, contact.last))
    return _result(true, "shell", actions)

func cancel_all(reason: String = "canceled") -> Array:
    var actions: Array = []
    for key in contacts.keys():
        var contact: Dictionary = contacts[key]
        actions.append_array(_home_cancel_actions(key, contact, reason))
        actions.append_array(_workspace_cancel_actions(key, contact, reason))
        if contact.state == "tile_move":
            actions.append(_tile_action("home_tile_cancel", key, contact, contact.last, reason))
        if not str(contact.get("back_side", "")).is_empty():
            actions.append(_back_cancel_action(key, contact, reason))
        if not str(contact.get("chrome_gesture", "")).is_empty():
            actions.append(_chrome_cancel_action(key, contact, reason))
        actions.append({"kind": "input_cancel", "id": contact.id, "owner": contact.owner, "reason": reason})
        if _retire_gui_capture(key, contact):
            pending_gui_releases.append_array(_gui_cancel_events(contact.last))
        if _navigation_mouse_owned(contact) and retired_back_mouse.size() < MAX_RETIRED_BACK_MOUSE:
            retired_back_mouse[key] = true
    contacts.clear()
    gui_primary = ""
    # Whole-context retirement also stops released Home inertia, for which no
    # live input contact remains. Subscribers only retire their pure model.
    home_context_canceled.emit(reason)
    workspace_context_canceled.emit(reason)
    return actions

func take_gui_releases() -> Array[InputEvent]:
    var result := pending_gui_releases.duplicate()
    pending_gui_releases.clear()
    return result

func active_count() -> int:
    return contacts.size()

func drain_retired_mouse(event: InputEvent) -> bool:
    # Host may call this before its foreground gate. No new capture, hit test,
    # GUI injection or navigation is permitted in this release-only lane.
    if event.device == GUI_TOUCH_DEVICE: return false
    if not event is InputEventMouseMotion:
        if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT: return false
    var key := "mouse:%d" % event.device
    if not retired_back_mouse.has(key): return false
    if event is InputEventMouseButton and not event.pressed: retired_back_mouse.erase(key)
    return true

func debug_snapshot() -> Dictionary:
    var owners: Array[String] = []
    for contact in contacts.values():
        owners.append(str(contact.owner))
    return {"mode": mode, "active_contacts": contacts.size(), "owners": owners, "home_editing": options.home_editing}

func _begin(key: String, position: Vector2, now_ms: int, source: String, index: int) -> Dictionary:
    var prior_events: Array[InputEvent] = []
    var prior_actions: Array = []
    var duplicate_back := false
    var duplicate_home_clock_invalid := false
    if contacts.has(key):
        duplicate_home_clock_invalid = _home_contact_domain(contacts[key]) and now_ms < int(contacts[key].last_ms)
        _home_retirement_time(contacts[key], position, now_ms)
        prior_actions.append_array(_home_cancel_actions(key, contacts[key], "superseded"))
        duplicate_back = _navigation_mouse_owned(contacts[key])
        if bool(contacts[key].get("workspace_preview",false)) or contacts[key].role=="bottom":
            duplicate_back=true
        prior_actions.append_array(_workspace_cancel_actions(key,contacts[key],"superseded"))
        if not str(contacts[key].get("chrome_gesture", "")).is_empty():
            duplicate_back = true
            prior_actions.append(_chrome_cancel_action(key, contacts[key], "superseded"))
        if not str(contacts[key].get("back_side", "")).is_empty():
            duplicate_back = true
            prior_actions.append(_back_cancel_action(key, contacts[key], "superseded"))
        if contacts[key].state == "tile_move":
            prior_actions.append(_tile_action("home_tile_cancel", key, contacts[key], contacts[key].last, "superseded"))
        if _retire_gui_capture(key, contacts[key]):
            prior_events = _gui_cancel_events(contacts[key].last)
        contacts.erase(key)
    var hit := _hit(position)
    var role := str(hit.role)
    var owner := "gui" if _external(role) else "shell"
    var suppressed := duplicate_back
    if not contacts.is_empty():
        # App touches may coexist. A shell gesture cannot begin while another
        # finger is acting in an app, nor can a second finger become a shell tap.
        for existing_key in contacts.keys():
            var existing: Dictionary = contacts[existing_key]
            _home_retirement_time(existing, position, now_ms)
            prior_actions.append_array(_home_cancel_actions(existing_key, existing, "multiple_contacts"))
            prior_actions.append_array(_workspace_cancel_actions(existing_key, existing, "multiple_contacts"))
            # A second finger cancels single-pointer phone commands, including
            # a half-dragged card or slider. Keep client multitouch unchanged.
            var exclusive:bool=options.get("phone_shade",false) and existing.source=="touch" and (mode=="overview" or options.get("chrome_open",false))
            if exclusive or not str(existing.get("back_side", "")).is_empty() or not str(existing.get("chrome_gesture", "")).is_empty() or _navigation_mouse_owned(existing):
                # Once a second contact exists, the old edge sequence can
                # neither navigate nor activate a still-hovered native Button.
                if not str(existing.get("back_side", "")).is_empty():
                    prior_actions.append(_back_cancel_action(existing_key, existing, "multiple_contacts"))
                if not str(existing.get("chrome_gesture", "")).is_empty():
                    prior_actions.append(_chrome_cancel_action(existing_key, existing, "multiple_contacts"))
                if _retire_gui_capture(existing_key, existing):
                    prior_events.append_array(_gui_cancel_events(existing.last))
                existing.back_state = "canceled"
                existing.chrome_state = "canceled"
                existing.owner = "shell"
            if existing.owner == "shell":
                if existing.state == "tile_move":
                    prior_actions.append(_tile_action("home_tile_cancel", existing_key, existing, existing.last, "multiple_contacts"))
                existing.state = "multi_blocked"
                suppressed = true
        if owner == "shell":
            suppressed = true
    if suppressed:
        owner = "shell"
    next_sequence += 1
    var contact := {
        "id": hit.get("id", ""), "role": role, "owner": owner,
        "source": source, "index": index, "sequence": next_sequence,
        "start": position, "last": position, "started_ms": now_ms,
        "last_ms": now_ms,
        "state": "multi_blocked" if suppressed else "pending",
        "max_distance": 0.0, "rect": hit.get("rect", Rect2()),
        "home_candidate": _home_roi().has_point(position),
        "back_side": _back_side(position, role, source, hit.get("id")) if not suppressed and contacts.is_empty() else "",
        "back_state": "pending", "edge_armed": false,
        "chrome_gesture": _chrome_target(position, role, source) if not suppressed and contacts.is_empty() else "",
        "chrome_state": "pending",
        "home_live": false, "home_retired": false,
        # A row, popup or editing contact cannot turn into a search swipe
        # after the overlay it belonged to disappears.
        "can_search": mode=="home" and owner=="shell" and not suppressed and options.home_search and role in ["tile","ground"] and _search_origin(position),
        "can_turn":mode=="home" and owner=="shell" and not suppressed and options.home_turn and role=="tile",
        "workspace_preview": false,
    }
    # Preserve the fact that a preview mouse sequence began at the edge even
    # after a failed direction yields to normal GUI dragging. Retirement must
    # still cancel its real native down and drain the eventual physical up.
    contact.back_mouse_owned = source == "mouse" and (not str(contact.back_side).is_empty() or duplicate_back)
    contact.chrome_mouse_owned = source == "mouse" and not str(contact.chrome_gesture).is_empty()
    contact.chrome_panel = ("notifications" if position.x < float(options.chrome_split) else "controls") if contact.chrome_gesture == "open" else options.chrome_panel
    if _home_clock_contact(contact) and contact.state == "pending":
        if not position.is_finite() or duplicate_home_clock_invalid or now_ms < home_time_ms:
            contact.state = "canceled"
        else:
            home_time_ms = now_ms
    contacts[key] = contact
    var result := _result(owner == "shell", owner, prior_actions)
    result.gui_events.append_array(prior_events)
    if owner == "gui" and source == "touch" and gui_primary.is_empty():
        gui_primary = key
        # Opening an editor on Down can change the IME exclusions before the
        # first drag, canceling Back. Keep only an undecided handset edge
        # press here. Never send a click to a control if navigation wins.
        var app: bool = mode in ["fullscreen", "tiling"] and role in ["app", "app_content", "text"] \
            and contact.id is int and contact.id > 0
        var row: bool = mode == "home" and is_same(contact.id, "library")
        if options.phone_edges and (app or row) and (contact.back_side != "" or contact.chrome_gesture == "open"):
            contact.gui_pending=true
            result.handled=true
        else:
            _gui_down(contact,result)
    elif owner=="gui" and source=="mouse":
        _gui_focus(contact,result)
    if mode == "home" and role == "tile" and owner == "shell" and not suppressed and bool(options.home_editing):
        contact.state = "tile_move"
        result.actions.append(_tile_action("home_edit_begin", key, contact, position))
    result.actions.append_array(_home_begin_actions(key, contact, now_ms))
    return result

func _move(key: String, position: Vector2, now_ms: int) -> Dictionary:
    if not contacts.has(key):
        return _result(false, "none")
    var contact: Dictionary = contacts[key]
    if bool(contact.get("workspace_preview",false)) and (not position.is_finite() or now_ms<int(contact.last_ms)):
        var canceled:=_workspace_cancel_actions(key,contact,"invalid_motion")
        contact.state="canceled"
        return _result(true,"shell",canceled)
    if not str(contact.get("chrome_gesture", "")).is_empty() and contact.chrome_state != "canceled":
        var chrome_result: Dictionary = _chrome_move(key, contact, position, now_ms)
        if not chrome_result.is_empty(): return chrome_result
    if not str(contact.get("back_side", "")).is_empty() and contact.back_state != "canceled":
        var edge_result: Dictionary = _back_move(key, contact, position, now_ms)
        if not edge_result.is_empty(): return edge_result
    # A list row receives native tap feedback. Once one axis wins, first
    # release that Button outside and transfer this exact contact only.
    if mode=="home" and contact.id is String and contact.id=="library" and contact.role=="gui":
        if contact.state=="library_scroll":
            var interval:=now_ms-int(contact.last_ms)
            var dy: float=position.y-contact.last.y
            if not position.is_finite() or interval<0: contact.state="canceled";return _result(true,"shell")
            contact.last=position;contact.last_ms=now_ms
            return _result(true,"shell",[{"kind":"library_scroll","dy":dy,"dt":interval,"initial":false}])
        if contact.owner=="gui" and contact.state=="pending" and contacts.size()==1 and position.is_finite() and now_ms>=int(contact.last_ms):
            var movement: Vector2=position-contact.start
            if movement.length()>HOME_SLOP_DP*float(options.home_dp_scale):
                var released: Array[InputEvent] = []
                if _retire_gui_capture(key, contact) or contact.source == "mouse":
                    released = _gui_cancel_events(contact.last)
                contact.owner="shell"
                if absf(movement.x)>absf(movement.y)*1.3:
                    contact.role="ground"
                    contact.id="ground"
                    var horizontal:=_move(key,position,now_ms)
                    horizontal.gui_events.append_array(released)
                    return horizontal
                contact.state="library_scroll"
                contact.last=position;contact.last_ms=now_ms
                var vertical:=_result(true,"shell",[{"kind":"library_scroll","dy":movement.y,"dt":now_ms-int(contact.started_ms),"initial":true}])
                vertical.gui_events.append_array(released)
                return vertical
    if mode == "home" and contact.owner == "shell" and contact.role in ["tile", "ground"] \
        and (not position.is_finite() or now_ms < int(contact.last_ms) or (_home_clock_contact(contact) and now_ms < home_time_ms)):
        var canceled: Array = _home_cancel_actions(key, contact, "invalid_motion")
        if contact.state == "tile_move":
            canceled.append(_tile_action("home_tile_cancel", key, contact, contact.last, "invalid_motion"))
        contact.state = "canceled"
        return _result(true, "shell", canceled)
    if _home_clock_contact(contact) and contact.state in ["pending", "home_pan", "home_search", "tile_turn"]:
        home_time_ms = now_ms
    # An edge candidate may yield to ordinary Home motion under its existing
    # directional rules. Start the Home lease only after that explicit yield.
    # The original position preserves accumulated displacement; the current
    # timestamp never fabricates a historical sample or a nonzero delta-time.
    var home_actions: Array = _home_begin_actions(key, contact, now_ms)
    contact.last_ms = now_ms
    var delta: Vector2 = position - contact.last
    var total: Vector2 = position - contact.start
    contact.last = position
    contact.max_distance = maxf(contact.max_distance, total.length())
    if contact.owner == "gui":
        var result := _result(false, "gui")
        if key == gui_primary and contact.source == "touch":
            if contact.get("gui_pending",false):_gui_down(contact,result)
            var mouse := InputEventMouseMotion.new()
            mouse.device = GUI_TOUCH_DEVICE
            mouse.position = position
            mouse.global_position = position
            mouse.relative = delta
            mouse.screen_relative = delta
            mouse.button_mask = MOUSE_BUTTON_MASK_LEFT
            result.gui_event = mouse
            result.gui_events.append(mouse)
        return result
    if contact.state in ["multi_blocked", "canceled"]:
        return _result(true, "shell", home_actions)
    if contact.state == "tile_move":
        return _result(true, "shell", [_tile_action("home_tile_move", key, contact, position)])
    if contact.state == "pending" and total.length() > _home_slop_px(contact):
        match contact.role:
            "close", "fullscreen", "chat":
                contact.state = "canceled"
            "window_bar":
                contact.state = "window_move"
            "bottom":
                contact.state = "edge_up"
            _:
                if mode == "home":
                    if _home_clock_contact(contact):
                        # Plyra's provisional single-axis policy: ambiguous
                        # diagonals wait. Clear upward intent can own Search.
                        # This 1.5 default is not Windows Start calibration.
                        if absf(total.x) > absf(total.y) * float(options.axis_ratio):
                            contact.state = "home_pan"
                        elif absf(total.y) > absf(total.x) * float(options.axis_ratio):
                            if _can_turn(contact,now_ms) and not _starts_search(contact,total.y,now_ms):
                                contact.state="tile_turn"
                            else:contact.state = "home_search" if total.y<0 and _can_search(contact,now_ms) else "canceled"
                    else:
                        contact.state = "home_pan" if absf(total.x) > absf(total.y) * float(options.axis_ratio) else "canceled"
                elif mode == "tiling":
                    if contact.home_candidate and total.y > absf(total.x) * float(options.axis_ratio):
                        contact.state = "return_candidate"
                    else:
                        contact.state = "canvas_pan"
                else:
                    contact.state = "canceled"
        delta = total
    if contact.state == "canceled":
        home_actions.append_array(_home_cancel_actions(key, contact, "direction_rejected"))
    if contact.state=="tile_turn":
        if not _can_turn(contact,now_ms):
            contact.state="canceled"
            home_actions.append_array(_home_cancel_actions(key,contact,"tile_unavailable"))
            return _result(true,"shell",home_actions)
        if _turn_becomes_search(contact, total.y, now_ms):
            contact.state = "home_search"
        else:
            var turn:=_home_contact_action("home_turn_pull",key,contact,position,now_ms)
            turn.travel=total.y/options.home_dp_scale
            home_actions.append(turn)
            return _result(true,"shell",home_actions)
    if contact.state=="home_search":
        if not _can_search(contact,now_ms):
            contact.state="canceled"
            home_actions.append_array(_home_cancel_actions(key,contact,"search_unavailable"))
        else:
            var lift:=_home_contact_action("home_search_pull",key,contact,position,now_ms)
            lift.distance=maxf(0,-total.y)
            home_actions.append(lift)
        return _result(true,"shell",home_actions)
    if contact.state in ["home_pan", "canvas_pan", "window_move"]:
        var action := {"kind": contact.state, "delta": delta}
        if contact.state == "home_pan":
            action.delta.y = 0.0
            if bool(contact.get("home_live", false)):
                action.merge(_home_contact_action("home_pan", key, contact, position, now_ms))
            elif _home_contact_domain(contact):
                return _result(true, "shell", home_actions)
            else:
                # Preserve undefined/legacy Home roles without letting them
                # impersonate a ticketed touch or seed touch inertia.
                action.merge({"source": "legacy_home", "legacy": true, "position": position, "now_ms": now_ms})
        if contact.state == "window_move":
            action.id = contact.id
        home_actions.append(action)
        return _result(true, "shell", home_actions)
    home_actions.append_array(_workspace_preview_actions(key,contact,position,now_ms))
    return _result(true, "shell", home_actions)

func _finish(key: String, position: Vector2, now_ms: int, canceled: bool) -> Dictionary:
    if not contacts.has(key):
        return _result(false, "none")
    var contact: Dictionary = contacts[key]
    if not str(contact.get("chrome_gesture", "")).is_empty():
        var chrome_result: Dictionary = _chrome_finish(key, contact, position, now_ms, canceled)
        if not chrome_result.is_empty():
            contacts.erase(key)
            return chrome_result
    # Release is the only place that can issue navigation_back. Evaluate the
    # captured edge before normal GUI up, tap, pan, or tile-drop processing.
    if not str(contact.get("back_side", "")).is_empty():
        var edge_result: Dictionary = _back_finish(key, contact, position, now_ms, canceled)
        if not edge_result.is_empty():
            contacts.erase(key)
            return edge_result
    contacts.erase(key)
    var result := _result(contact.owner == "shell", contact.owner)
    if contact.owner == "gui":
        if key == gui_primary:
            gui_primary = ""
            if contact.source == "touch":
                if contact.get("gui_pending",false):
                    var distance:=maxf(contact.max_distance,position.distance_to(contact.start))
                    if canceled or not _back_position_valid(position) or distance>HOME_SLOP_DP*options.home_dp_scale:
                        return _result(true,"shell")
                    _gui_down(contact,result)
                if canceled:
                    result.gui_events.append_array(_gui_cancel_events(contact.last))
                    result.gui_event = result.gui_events.back()
                else:
                    var mouse := _mouse_button(position, false)
                    result.gui_event = mouse
                    result.gui_events.append(mouse)
        return result
    if contact.state=="library_scroll":
        result.actions.append({"kind":"library_scroll_end","active":not canceled and now_ms>=int(contact.last_ms) and now_ms-int(contact.last_ms)<90})
        return result
    if contact.state == "tile_move":
        if canceled or mode != "home" or not position.is_finite() or now_ms < int(contact.last_ms):
            result.actions.append(_tile_action("home_tile_cancel", key, contact, contact.last, "canceled" if canceled else "invalid_release"))
        else:
            result.actions.append(_tile_action("home_tile_drop", key, contact, position))
        return result
    if _home_contact_domain(contact) or bool(contact.get("home_live", false)):
        if contact.state in ["canceled", "multi_blocked"] or not position.is_finite() \
            or now_ms < int(contact.last_ms) or (_home_clock_contact(contact) and now_ms < home_time_ms):
            result.actions.append_array(_home_cancel_actions(key, contact, "canceled" if canceled else "invalid_release"))
            return result
        if _home_clock_contact(contact): home_time_ms = now_ms
        if canceled:
            result.actions.append_array(_home_cancel_actions(key, contact, "canceled"))
            return result
        # The compositor may coalesce the entire swipe into Down/Up. A
        # horizontal owner must never be recast on its final sample.
        if contact.state in ["pending","tile_turn"] and _can_turn(contact,now_ms):
            var total_turn:Vector2=position-contact.start
            var signed_dp:float=total_turn.y/options.home_dp_scale
            var vertical:bool=absf(total_turn.y)>absf(total_turn.x)*float(options.axis_ratio)
            if contact.state=="tile_turn" or (vertical and absf(signed_dp)>HOME_SLOP_DP):
                if _starts_search(contact, total_turn.y, now_ms) or _turn_becomes_search(contact, total_turn.y, now_ms):
                    contact.state="home_search"
                else:
                    var flip:=_home_contact_action("home_turn_end",key,contact,position,now_ms)
                    flip.travel=signed_dp
                    flip.commit=vertical and absf(signed_dp)>=TURN_DP
                    contact.home_live=false
                    contact.home_retired=true
                    result.actions.append(flip)
                    return result
        if contact.state=="tile_turn":
            result.actions.append_array(_home_cancel_actions(key,contact,"tile_unavailable"))
            return result
        if contact.state in ["pending","home_search"] and _can_search(contact,now_ms):
            var shift:Vector2=position-contact.start
            var activation:=_search_distance(contact)
            var crossed:= -shift.y>=activation and -shift.y>absf(shift.x)*float(options.axis_ratio)
            if crossed or contact.state=="home_search":
                var finish:=_home_contact_action("home_search_end",key,contact,position,now_ms)
                finish.open=crossed
                finish.distance=maxf(0,-shift.y)
                contact.home_live=false
                contact.home_retired=true
                result.actions.append(finish)
                return result
        if contact.state=="home_search":
            result.actions.append_array(_home_cancel_actions(key,contact,"search_unavailable"))
            return result
        if _home_release_promotes(contact, position, now_ms):
            result.actions.append_array(_home_cancel_actions(key, contact, "long_press"))
            contact.state = "tile_move"
            result.actions.append(_tile_action("home_edit_begin", key, contact, position))
            result.actions.append(_tile_action("home_tile_drop", key, contact, position))
            return result
        if bool(contact.get("home_live", false)):
            var ended := _home_contact_action("home_contact_end", key, contact, position, now_ms)
            ended.panned = contact.state == "home_pan"
            ended.start=contact.start
            contact.home_live = false
            contact.home_retired = true
            result.actions.append(ended)
    if canceled or contact.state in ["canceled", "multi_blocked"]:
        result.actions.append_array(_workspace_cancel_actions(key,contact,"canceled"))
        return result
    if contact.state in ["window_move", "canvas_pan"]:
        # A backend can coalesce the final motion into Up. Only settle an
        # existing direct capture; a release never creates a new pan owner.
        if not position.is_finite() or not contact.last.is_finite() \
            or now_ms < int(contact.last_ms) or now_ms < int(contact.started_ms):
            return result
        var terminal: Vector2 = position - contact.last
        if terminal != Vector2.ZERO:
            var action := {"kind": contact.state, "delta": terminal}
            if contact.state == "window_move": action.id = contact.id
            result.actions.append(action)
        return result
    if bool(contact.get("workspace_preview",false)) and (not position.is_finite() or now_ms<int(contact.last_ms)):
        result.actions.append_array(_workspace_cancel_actions(key,contact,"invalid_release"))
        return result
    var total: Vector2 = position - contact.start
    var distance := maxf(contact.max_distance, total.length())
    var elapsed: int = now_ms - int(contact.started_ms)
    if elapsed < 0:
        result.actions.append_array(_workspace_cancel_actions(key,contact,"invalid_release"))
        return result
    var workspace_claimed:=bool(contact.get("workspace_preview",false)) and not _workspace_target(contact).is_empty()
    var candidate_or_claimed:=elapsed<=int(options.gesture_ms) or workspace_claimed
    if contact.role == "bottom" and candidate_or_claimed and total.y <= -float(options.up_threshold) and -total.y > absf(total.x) * float(options.axis_ratio):
        result.actions.append(_workspace_action("enter_overview" if options.phone_navigation else "enter_tiling",key,contact,position,now_ms))
        contact.workspace_preview=false
    elif contact.state == "return_candidate" and candidate_or_claimed and total.y >= float(options.down_threshold) and total.y > absf(total.x) * float(options.axis_ratio):
        result.actions.append(_workspace_action("return_home",key,contact,position,now_ms))
        contact.workspace_preview=false
    elif contact.state == "pending" and distance <= _home_slop_px(contact) \
        and (elapsed < int(options.long_press_ms) if _home_contact_domain(contact) and contact.role == "tile" else elapsed <= int(options.tap_ms)):
        var rect: Rect2 = contact.rect
        if rect.has_area() and not rect.has_point(position):
            return result
        var kind := ""
        match contact.role:
            "bottom": kind = "phone_home" if options.phone_navigation else ""
            "ground": kind = "phone_home" if mode=="tiling" and options.phone_navigation else ""
            "tile": kind = "tile_open" if not bool(options.home_editing) else ""
            "close": kind = "close_window"
            "fullscreen": kind = "restore_fullscreen"
            "chat": kind = "chat_open"
        if not kind.is_empty():
            var command:={"kind":kind,"id":contact.id}
            if kind=="tile_open" and contact.can_turn and options.home_turn:
                command.position=position
                command.start=contact.start
            result.actions.append(command)
    result.actions.append_array(_workspace_cancel_actions(key,contact,"threshold_not_met"))
    return result

func _workspace_target(contact: Dictionary) -> String:
    if contact.owner!="shell": return ""
    if contact.role=="bottom" and contact.state=="edge_up":
        if options.phone_navigation: return "overview"
        if mode=="fullscreen": return "tiling"
    if mode=="tiling" and contact.state=="return_candidate": return "home"
    return ""

func _workspace_action(kind: String,key: String,contact: Dictionary,position: Vector2,now_ms: int) -> Dictionary:
    var target:=_workspace_target(contact)
    if target.is_empty(): target=str(contact.get("workspace_target","tiling" if contact.role=="bottom" else "home"))
    var total: Vector2=position-contact.start
    var distance:=maxf(0.0,-total.y if target!="home" else total.y)
    var threshold:=float(options.up_threshold if target!="home" else options.down_threshold)
    return {"kind":kind,"target":target,"touch_id":key,"sequence":contact.sequence,
        "start":contact.start,"position":position,"total_px":total,"distance_px":distance,
        "threshold_px":threshold,"progress":clampf(distance/maxf(1.0,threshold),0.0,1.0),"now_ms":now_ms}

func _workspace_preview_actions(key: String,contact: Dictionary,position: Vector2,now_ms: int) -> Array:
    var target:=_workspace_target(contact)
    if target.is_empty(): return []
    if not position.is_finite() or now_ms<int(contact.started_ms) or (not bool(contact.get("workspace_preview",false)) and now_ms-int(contact.started_ms)>int(options.gesture_ms)):
        var canceled:=_workspace_cancel_actions(key,contact,"invalid_motion" if not position.is_finite() else "gesture_timeout")
        contact.state="canceled"
        return canceled
    var total: Vector2=position-contact.start
    var distance:=maxf(0.0,-total.y if target!="home" else total.y)
    var actions: Array=[]
    if not bool(contact.get("workspace_preview",false)):
        if distance<=_home_slop_px(contact) or distance<=absf(total.x)*float(options.axis_ratio): return actions
        contact.workspace_preview=true;contact.workspace_target=target
        actions.append(_workspace_action("workspace_gesture_begin",key,contact,position,now_ms))
    actions.append(_workspace_action("workspace_gesture_progress",key,contact,position,now_ms))
    return actions

func _workspace_cancel_actions(key: String,contact: Dictionary,reason: String) -> Array:
    if not bool(contact.get("workspace_preview",false)): return []
    contact.workspace_preview=false
    var action:=_workspace_action("workspace_gesture_cancel",key,contact,contact.last,int(contact.last_ms))
    action.reason=reason
    return [action]

func _search_origin(start:Vector2) -> bool:
    if not options.phone_edges: return true
    if not options.phone_navigation: return false
    var band:Rect2=options.get("bottom_rect",Rect2())
    var safe:Rect2=options.get("phone_safe",Rect2(Vector2.ZERO,viewport_size))
    var dp:=float(options.home_dp_scale)
    if not band.has_area() or not safe.has_point(start) or not safe.encloses(band):return false
    if start.y<band.end.y-SEARCH_HEIGHT_DP*dp or start.y>=band.end.y:return false
    if minf(start.x-safe.position.x,safe.end.x-start.x)<SEARCH_CORNER_DP*dp:return false
    return (start.x<band.position.x and start.x>=band.position.x-SEARCH_WIDTH_DP*dp) \
        or (start.x>=band.end.x and start.x<band.end.x+SEARCH_WIDTH_DP*dp)

func _search_distance(contact:Dictionary) -> float:
    if options.phone_edges:return SEARCH_LIFT_DP*float(options.home_dp_scale)
    if contact.can_turn:return SEARCH_DP*float(options.home_dp_scale)
    return float(options.up_threshold)*(1.0 if options.home_turn else float(options.home_dp_scale))

func _starts_search(contact:Dictionary,dy:float,now_ms:int) -> bool:
    return options.phone_edges and contact.state == "pending" and dy < 0 and _can_search(contact, now_ms)

# Desktop keeps the legacy long lift. On a phone the initial vertical
# direction decides between Search and a turn, even after a reversal.
func _turn_becomes_search(contact: Dictionary, dy: float, now_ms: int) -> bool:
    return not options.phone_edges and -dy >= _search_distance(contact) and _can_search(contact, now_ms)

func _can_search(contact:Dictionary,now_ms:int) -> bool:
    return contact.can_search and _home_vertical(contact,now_ms) and _search_origin(contact.start)

func _can_turn(contact:Dictionary,now_ms:int) -> bool:
    return contact.can_turn and options.home_turn and _home_vertical(contact,now_ms)

func _home_vertical(contact:Dictionary,now_ms:int) -> bool:
    return bool(options.home_search) and bool(contact.home_live) and _home_clock_contact(contact) \
        and (contact.state in ["home_search","tile_turn"] or now_ms-int(contact.started_ms)<=int(options.gesture_ms))

func _home_contact_domain(contact: Dictionary) -> bool:
    return mode == "home" and contact.owner == "shell" and contact.role in ["tile", "ground"] \
        and not (contact.role == "tile" and bool(options.home_editing))

func _home_promotion_keeps_chrome(next_mode: String, size: Vector2, next_editing: bool, chrome: Dictionary) -> bool:
    if mode != "home" or next_mode != "home" or size != viewport_size \
        or bool(options.home_editing) or not next_editing or contacts.size() != 1:
        return false
    var contact: Dictionary = contacts.values()[0]
    if contact.owner != "shell" or contact.role != "tile" or contact.state != "tile_move" \
        or not str(contact.get("back_side", "")).is_empty() \
        or not str(contact.get("chrome_gesture", "")).is_empty() or _navigation_mouse_owned(contact):
        return false
    if bool(options.chrome_open) or bool(chrome.chrome_open): return false
    var before: Array = _chrome_signature(options)
    var after: Array = _chrome_signature(chrome)
    before[9] = []; after[9] = []
    if before != after: return false
    var old_exclusions: Array = options.chrome_exclusions
    var next_exclusions: Array = chrome.chrome_exclusions
    if next_exclusions.size() != old_exclusions.size() + 1: return false
    for index in old_exclusions.size():
        if old_exclusions[index] != next_exclusions[index]: return false
    var added: Rect2 = next_exclusions.back()
    return added.has_area() and not added.has_point(contact.start)

func _home_clock_contact(contact: Dictionary) -> bool:
    return _home_contact_domain(contact) and str(contact.get("back_side", "")).is_empty() \
        and str(contact.get("chrome_gesture", "")).is_empty()

func _normalized_home_scale(value: Variant) -> float:
    if (value is int or value is float) and is_finite(float(value)) \
        and float(value) >= MIN_HOME_DP_SCALE and float(value) <= MAX_HOME_DP_SCALE:
        return float(value)
    # A malformed Home-only option must not overwrite the last valid scale,
    # nor prevent configure's independent mode/size/native retirement logic.
    return float(options.get("home_dp_scale", 1.0))

func _home_slop_px(contact: Dictionary) -> float:
    if _home_clock_contact(contact) or (options.phone_navigation and contact.role=="bottom"): return HOME_SLOP_DP * float(options.home_dp_scale)
    return float(options.tap_slop)

func _home_retirement_time(contact: Dictionary, position: Vector2, now_ms: int) -> void:
    if bool(contact.get("home_live", false)) and position.is_finite() \
        and now_ms >= int(contact.last_ms) and now_ms >= home_time_ms:
        home_time_ms = now_ms

func _home_release_promotes(contact: Dictionary, position: Vector2, now_ms: int) -> bool:
    if not _home_contact_domain(contact) or contact.role != "tile" or contact.state != "pending": return false
    if now_ms - int(contact.started_ms) < int(options.long_press_ms): return false
    if maxf(float(contact.max_distance), (position - contact.start).length()) > _home_slop_px(contact): return false
    var rect: Rect2 = contact.rect
    return not rect.has_area() or rect.has_point(position)

func _home_begin_actions(key: String, contact: Dictionary, now_ms: int) -> Array:
    if not _home_contact_domain(contact) or bool(contact.get("home_live", false)) or bool(contact.get("home_retired", false)):
        return []
    if contact.state not in ["pending", "home_pan"] or not contact.start.is_finite() \
        or now_ms < int(contact.last_ms) or now_ms < home_time_ms:
        return []
    if not str(contact.get("back_side", "")).is_empty() or not str(contact.get("chrome_gesture", "")).is_empty():
        return []
    contact.home_live = true
    return [_home_contact_action("home_contact_begin", key, contact, contact.start, now_ms)]

static func _home_contact_action(kind: String, key: String, contact: Dictionary, position: Vector2, now_ms: int) -> Dictionary:
    return {"kind": kind, "touch_id": key, "sequence": int(contact.sequence),
        "id":contact.id,"role":contact.role,"source": contact.source,
        "position": position, "started_ms": int(contact.started_ms), "now_ms": now_ms}

static func _home_cancel_actions(key: String, contact: Dictionary, reason: String) -> Array:
    if not bool(contact.get("home_live", false)): return []
    contact.home_live = false
    contact.home_retired = true
    var action := _home_contact_action("home_contact_cancel", key, contact, contact.last, int(contact.last_ms))
    action.reason = reason
    return [action]

func _chrome_configuration(size: Vector2, settings: Dictionary) -> Dictionary:
    var chrome := {"chrome_enabled": false, "chrome_open": false, "chrome_rect": Rect2(),
        "chrome_split": 0.0, "chrome_panel_rect": Rect2(), "chrome_panel": "notifications",
        "chrome_threshold": 64.0, "chrome_axis_ratio": 1.5, "chrome_ms": 900,
        "chrome_exclusions": [], "chrome_mouse_preview": false}
    var enabled: Variant = settings.get("chrome_enabled", false)
    if not enabled is bool or not enabled: return chrome
    if not size.is_finite() or size.x <= 0 or size.y <= 0: return chrome
    var opened: Variant = settings.get("chrome_open", false)
    var mouse: Variant = settings.get("chrome_mouse_preview", false)
    if not opened is bool or not mouse is bool: return chrome
    var area: Variant = settings.get("chrome_rect", Rect2())
    var panel_area: Variant = settings.get("chrome_panel_rect", Rect2(Vector2.ZERO, size))
    var viewport := Rect2(Vector2.ZERO, size)
    if not area is Rect2 or not _back_finite_rect(area) or not area.has_area() or not viewport.encloses(area): return chrome
    if not panel_area is Rect2 or not _back_finite_rect(panel_area) or not viewport.encloses(panel_area): return chrome
    if opened and not panel_area.has_area(): return chrome
    var split: Variant = settings.get("chrome_split", area.position.x + area.size.x * 0.5)
    var threshold: Variant = settings.get("chrome_threshold", 64.0)
    var ratio: Variant = settings.get("chrome_axis_ratio", 1.5)
    for value: Variant in [split, threshold, ratio]:
        if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)): return chrome
    if float(split) <= area.position.x or float(split) >= area.end.x: return chrome
    if float(threshold) < 16.0 or float(threshold) > minf(512.0, size.y): return chrome
    if float(ratio) < 1.0 or float(ratio) > 4.0: return chrome
    var maximum_ms: Variant = settings.get("chrome_ms", 900)
    if not maximum_ms is int or maximum_ms < 100 or maximum_ms > 2000: return chrome
    var panel: Variant = settings.get("chrome_panel", "notifications")
    if not panel is String or panel not in ["notifications", "controls"]: return chrome
    var exclusions: Variant = settings.get("chrome_exclusions", [])
    if not exclusions is Array or exclusions.size() > 64: return chrome
    for value: Variant in exclusions:
        if not value is Rect2 or not _back_finite_rect(value): return chrome
    chrome.merge({"chrome_enabled": true, "chrome_open": opened, "chrome_rect": area,
        "chrome_split": float(split), "chrome_panel_rect": panel_area, "chrome_panel": panel,
        "chrome_threshold": float(threshold), "chrome_axis_ratio": float(ratio),
        "chrome_ms": maximum_ms, "chrome_exclusions": exclusions.duplicate(), "chrome_mouse_preview": mouse}, true)
    return chrome

static func _chrome_signature(config: Dictionary) -> Array:
    return [config.get("chrome_enabled", false), config.get("chrome_open", false),
        config.get("chrome_rect", Rect2()), config.get("chrome_split", 0.0),
        config.get("chrome_panel_rect", Rect2()), config.get("chrome_panel", "notifications"),
        config.get("chrome_threshold", 64.0), config.get("chrome_axis_ratio", 1.5),
        config.get("chrome_ms", 900), config.get("chrome_exclusions", []), config.get("chrome_mouse_preview", false)]

func _chrome_role_allowed(role: String) -> bool:
    return role == "chrome_panel" if bool(options.chrome_open) else role in ["gui", "status"]

func _chrome_target(position: Vector2, role: String, source: String) -> String:
    if not options.chrome_enabled or not position.is_finite(): return ""
    var lip:bool=options.phone_edges and not options.chrome_open and not options.home_editing \
        and role in ["ground","app","app_content"]
    if not lip and not _chrome_role_allowed(role):return ""
    if mode not in ["home", "fullscreen", "tiling", "overview"]: return ""
    if source == "mouse":
        if not options.chrome_mouse_preview or retired_back_mouse.size() >= MAX_RETIRED_BACK_MOUSE: return ""
    elif source != "touch": return ""
    var area: Rect2 = options.chrome_panel_rect if options.chrome_open else options.chrome_rect
    # Accommodate first reported touches just below the status row, without
    # growing the bar or claiming controls, keyboard, tile or cutout presses.
    if lip:
        area=Rect2(area.position.x,area.end.y,area.size.x,SHADE_REACH_DP*float(options.home_dp_scale))
    if not area.has_point(position): return ""
    for excluded: Rect2 in options.chrome_exclusions:
        if excluded.has_point(position): return ""
    return "close" if options.chrome_open else "open"

# Express pull-down and Back in inward/sideways coordinates. Wait out
# noisy diagonal starts; after a definite scroll, ownership cannot be taken back.
func _edge_wait(contact:Dictionary,along:float,across:float,ratio:float,now_ms:int) -> bool:
    var dp:=float(options.home_dp_scale)
    var length:=Vector2(along,across).length()
    if length > EDGE_SLOP_DP*dp and (along > across*ratio or maxf(absf(along), across) >= EDGE_DECIDE_DP*dp):
        return false
    contact.last_ms=now_ms
    contact.max_distance=maxf(contact.max_distance,length)
    return true

func _edge_ready(contact:Dictionary,along:float,across:float,threshold:float,ratio:float,locked:bool) -> bool:
    # A slight release recoil should not undo the full arrow. Retreating
    # deliberately or changing to a predominantly cross-axis swipe disarms it.
    var armed:bool=locked and contact.edge_armed
    var limit:=threshold-minf(threshold*.3,EDGE_RETREAT_DP*float(options.home_dp_scale)) if armed else threshold
    var alignment := 1.0 / ratio if locked else ratio
    contact.edge_armed=along>=limit and along>across*alignment
    return contact.edge_armed

func _chrome_move(key: String, contact: Dictionary, position: Vector2, now_ms: int) -> Dictionary:
    if contact.state in ["canceled", "multi_blocked"] or not _back_position_valid(position) or now_ms < int(contact.last_ms):
        return _chrome_abort(key, contact, "invalid_motion")
    var elapsed: int = now_ms - int(contact.started_ms)
    if elapsed < 0 or (contact.chrome_state!="locked" and elapsed > int(options.chrome_ms)):
        if contact.chrome_state == "locked": return _chrome_abort(key, contact, "gesture_expired")
        contact.chrome_gesture = ""
        return {}
    var total: Vector2 = position - contact.start
    var travel: float = total.y if contact.chrome_gesture == "open" else -total.y
    var result: Dictionary = {}
    var pull:bool=options.phone_edges and contact.chrome_gesture=="open"
    if contact.chrome_state == "pending":
        if pull:
            if _edge_wait(contact,travel,absf(total.x),options.chrome_axis_ratio,now_ms):return _result(true,"shell")
        elif total.length() <= float(options.tap_slop): return {}
        if travel <= absf(total.x) * float(options.chrome_axis_ratio):
            contact.chrome_gesture = ""
            return {}
        result = _chrome_lock(key, contact)
    elif contact.chrome_state == "locked": result = _result(true, "shell")
    else: return {}
    contact.last = position; contact.last_ms = now_ms
    contact.max_distance = maxf(contact.max_distance, total.length())
    if pull:_edge_ready(contact,travel,absf(total.x),options.chrome_threshold,options.chrome_axis_ratio,true)
    result.actions.append({"kind": "chrome_open_progress", "panel": contact.chrome_panel,
        "direction": contact.chrome_gesture, "distance_px":maxf(0,travel), "progress": clampf(travel / float(options.chrome_threshold), 0.0, 1.0),
        "position": position, "touch_id": key, "sequence": int(contact.sequence)})
    return result

func _chrome_lock(key: String, contact: Dictionary) -> Dictionary:
    var result := _result(true, "shell")
    if _retire_gui_capture(key, contact):
        result.gui_events.append_array(_gui_cancel_events(contact.last))
        result.gui_event = result.gui_events.back()
    contact.owner = "shell"; contact.state = "chrome_drag"; contact.chrome_state = "locked"
    # The first directional owner is final. A later diagonal move cannot turn
    # the same panel-dismiss press into an edge-back press.
    contact.back_side = ""; contact.back_state = "canceled"
    return result

func _chrome_abort(key: String, contact: Dictionary, reason: String) -> Dictionary:
    var result: Dictionary = _chrome_lock(key, contact) if contact.chrome_state == "pending" else _result(true, "shell")
    contact.chrome_state = "canceled"; contact.state = "canceled"
    result.actions.append(_chrome_cancel_action(key, contact, reason))
    return result

func _chrome_finish(key: String, contact: Dictionary, position: Vector2, now_ms: int, canceled: bool) -> Dictionary:
    if contact.chrome_state == "canceled": return _result(contact.owner == "shell", contact.owner)
    if canceled or contact.state in ["canceled", "multi_blocked"] or not _back_position_valid(position) or now_ms < int(contact.last_ms):
        return _chrome_abort(key, contact, "canceled" if canceled else "invalid_release")
    var total: Vector2 = position - contact.start
    var travel: float = total.y if contact.chrome_gesture == "open" else -total.y
    var elapsed: int = now_ms - int(contact.started_ms)
    var qualifies: bool = contacts.size() == 1 and elapsed >= 0 and (contact.chrome_state=="locked" or elapsed <= int(options.chrome_ms))
    if options.phone_edges and contact.chrome_gesture=="open":
        qualifies=qualifies and _edge_ready(contact,travel,absf(total.x),options.chrome_threshold,options.chrome_axis_ratio,contact.chrome_state=="locked")
    else:
        qualifies=qualifies and travel>=float(options.chrome_threshold) and travel>absf(total.x)*float(options.chrome_axis_ratio)
    if contact.chrome_state == "pending" and not qualifies: return {}
    var result: Dictionary = _chrome_lock(key, contact) if contact.chrome_state == "pending" else _result(true, "shell")
    var ending:=_chrome_cancel_action(key, contact, "released")
    if qualifies and options.get("phone_shade",false):ending["handoff"]=true
    result.actions.append(ending)
    if qualifies:
        result.actions.append({"kind": "chrome_open" if contact.chrome_gesture == "open" else "chrome_close",
            "panel": contact.chrome_panel, "touch_id": key, "sequence": int(contact.sequence)})
    return result

static func _chrome_cancel_action(key: String, contact: Dictionary, reason: String) -> Dictionary:
    return {"kind": "chrome_cancel", "panel": contact.get("chrome_panel", "notifications"),
        "direction": contact.get("chrome_gesture", ""), "touch_id": key,
        "sequence": int(contact.sequence), "reason": reason}

func _back_configuration(size: Vector2, settings: Dictionary) -> Dictionary:
    var back := {"back_enabled": false, "back_rect": Rect2(Vector2.ZERO, size),
        "back_edge": 20.0, "back_threshold": 64.0, "back_axis_ratio": 1.5,
        "back_ms": 900, "back_home": false, "back_exclusions": [], "back_mouse_preview": false}
    var enabled: Variant = settings.get("back_enabled", false)
    if not enabled is bool or not enabled: return back
    if not size.is_finite() or size.x <= 0 or size.y <= 0: return back
    var area: Variant = settings.get("back_rect", back.back_rect)
    if not area is Rect2 or not _back_finite_rect(area) or not area.has_area() or not Rect2(Vector2.ZERO, size).encloses(area): return back
    var edge: Variant = settings.get("back_edge", 20.0)
    var threshold: Variant = settings.get("back_threshold", 64.0)
    var ratio: Variant = settings.get("back_axis_ratio", 1.5)
    for value: Variant in [edge, threshold, ratio]:
        if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)): return back
    if float(edge) <= 0 or float(edge) > minf(128.0, area.size.x * 0.25): return back
    if float(threshold) < 16.0 or float(threshold) > minf(512.0, area.size.x): return back
    if float(ratio) < 1.0 or float(ratio) > 4.0: return back
    var maximum_ms: Variant = settings.get("back_ms", 900)
    if not maximum_ms is int or maximum_ms < 100 or maximum_ms > 2000: return back
    var home: Variant = settings.get("back_home", false)
    if not home is bool: return back
    var mouse_preview: Variant = settings.get("back_mouse_preview", false)
    if not mouse_preview is bool: return back
    var exclusions: Variant = settings.get("back_exclusions", [])
    if not exclusions is Array or exclusions.size() > 64: return back
    for value: Variant in exclusions:
        if not value is Rect2 or not _back_finite_rect(value): return back
    back.merge({"back_enabled": true, "back_rect": area, "back_edge": float(edge),
        "back_threshold": float(threshold), "back_axis_ratio": float(ratio),
        "back_ms": maximum_ms, "back_home": home, "back_exclusions": exclusions.duplicate(),
        "back_mouse_preview": mouse_preview}, true)
    return back

static func _back_finite_rect(rect: Rect2) -> bool:
    return rect.position.is_finite() and rect.size.is_finite() and rect.end.is_finite() and rect.size.x >= 0 and rect.size.y >= 0

static func _back_signature(config: Dictionary) -> Array:
    return [config.get("back_enabled", false), config.get("back_rect", Rect2()),
        config.get("back_edge", 20.0), config.get("back_threshold", 64.0),
        config.get("back_axis_ratio", 1.5), config.get("back_ms", 900),
        config.get("back_home", false), config.get("back_exclusions", []), config.get("back_mouse_preview", false)]

func _has_back_contact() -> bool:
    for contact: Dictionary in contacts.values():
        if not str(contact.get("back_side", "")).is_empty() or _back_mouse_owned(contact): return true
    return false

func _back_side(position: Vector2, role: String, source: String, id: Variant) -> String:
    if not options.back_enabled or not position.is_finite(): return ""
    if source == "mouse":
        if not options.back_mouse_preview or retired_back_mouse.size() >= MAX_RETIRED_BACK_MOUSE: return ""
    elif source != "touch": return ""
    if mode not in ["home", "fullscreen", "tiling", "overview"]: return ""
    if mode == "home" and not bool(options.home_editing) and not options.back_home:
        if not (options.chrome_open and role == "chrome_panel"): return ""
    if not _back_role_allowed(role, id): return ""
    var area: Rect2 = options.back_rect
    if not area.has_point(position): return ""
    for excluded: Rect2 in options.back_exclusions:
        if excluded.has_point(position): return ""
    if position.x < area.position.x + float(options.back_edge): return "left"
    if position.x >= area.end.x - float(options.back_edge): return "right"
    return ""

func _back_role_allowed(role: String, id: Variant) -> bool:
    # The app list reaches into the handset edge. Its search field and other
    # GUI controls stay excluded, while rows can still scroll vertically.
    return role in ["ground", "app", "app_content", "text"] \
        or (options.phone_edges and mode == "home" and role == "gui" and is_same(id, "library")) \
        or (mode == "home" and bool(options.home_editing) and role == "tile") \
        or (role == "chrome_panel" and bool(options.chrome_open))

func _back_move(key: String, contact: Dictionary, position: Vector2, now_ms: int) -> Dictionary:
    if contact.state in ["canceled", "multi_blocked"] or not _back_position_valid(position) or now_ms < int(contact.last_ms):
        return _back_abort(key, contact, "invalid_motion")
    var elapsed: int = now_ms - int(contact.started_ms)
    if elapsed < 0 or (contact.back_state!="locked" and elapsed > int(options.back_ms)):
        if contact.back_state == "locked": return _back_abort(key, contact, "gesture_expired")
        contact.back_side = ""
        return {}
    var total: Vector2 = position - contact.start
    var inward: float = total.x if contact.back_side == "left" else -total.x
    var horizontal: bool = inward > absf(total.y) * float(options.back_axis_ratio)
    var result: Dictionary = {}
    if contact.back_state == "pending":
        if options.phone_edges:
            if _edge_wait(contact,inward,absf(total.y),options.back_axis_ratio,now_ms):return _result(true,"shell")
        elif total.length() <= float(options.tap_slop): return {}
        if not horizontal:
            # Failed initial direction permanently leaves ordinary native/gui
            # scrolling or Home pan ownership in place for this sequence.
            contact.back_side = ""
            return {}
        result = _back_lock(key, contact)
    elif contact.back_state == "locked":
        result = _result(true, "shell")
    else: return {}
    contact.last_ms = now_ms
    contact.last = position
    contact.max_distance = maxf(contact.max_distance, total.length())
    if options.phone_edges:_edge_ready(contact,inward,absf(total.y),options.back_threshold,options.back_axis_ratio,true)
    result.actions.append(_back_progress_action(key, contact, position, inward))
    return result

func _back_lock(key: String, contact: Dictionary) -> Dictionary:
    var result := _result(true, "shell")
    if contact.state == "tile_move":
        result.actions.append(_tile_action("home_tile_cancel", key, contact, contact.last, "edge_back"))
    if _retire_gui_capture(key, contact):
        result.gui_events.append_array(_gui_cancel_events(contact.last))
        result.gui_event = result.gui_events.back()
    contact.owner = "shell"
    contact.state = "edge_back"
    contact.back_state = "locked"
    contact.chrome_gesture = ""
    return result

func _back_abort(key: String, contact: Dictionary, reason: String) -> Dictionary:
    var result: Dictionary = _back_lock(key, contact) if contact.back_state == "pending" else _result(true, "shell")
    contact.back_state = "canceled"
    contact.state = "canceled"
    result.actions.append(_back_cancel_action(key, contact, reason))
    return result

func _back_finish(key: String, contact: Dictionary, position: Vector2, now_ms: int, canceled: bool) -> Dictionary:
    if contact.back_state == "canceled": return _result(contact.owner == "shell", contact.owner)
    if canceled or contact.state in ["canceled", "multi_blocked"] or not _back_position_valid(position) or now_ms < int(contact.last_ms):
        return _back_abort(key, contact, "canceled" if canceled else "invalid_release")
    var total: Vector2 = position - contact.start
    var inward: float = total.x if contact.back_side == "left" else -total.x
    var elapsed: int = now_ms - int(contact.started_ms)
    var qualifies: bool = contacts.size() == 1 and elapsed >= 0 and (contact.back_state=="locked" or elapsed <= int(options.back_ms))
    if options.phone_edges:
        qualifies=qualifies and _edge_ready(contact,inward,absf(total.y),options.back_threshold,options.back_axis_ratio,contact.back_state=="locked")
    else:
        qualifies=qualifies and inward>=float(options.back_threshold) and inward>absf(total.y)*float(options.back_axis_ratio)
    if contact.back_state == "pending" and not qualifies: return {}
    var result: Dictionary = _back_lock(key, contact) if contact.back_state == "pending" else _result(true, "shell")
    result.actions.append(_back_cancel_action(key, contact, "released"))
    if qualifies:
        result.actions.append({"kind": "navigation_back", "side": contact.back_side,
            "touch_id": key, "sequence": int(contact.sequence)})
    return result

func _back_position_valid(position: Vector2) -> bool:
    return position.is_finite() and Rect2(Vector2.ZERO, viewport_size).has_point(position)

static func _back_mouse_owned(contact: Dictionary) -> bool:
    return contact.source == "mouse" and bool(contact.get("back_mouse_owned", false))

static func _chrome_mouse_owned(contact: Dictionary) -> bool:
    return contact.source == "mouse" and bool(contact.get("chrome_mouse_owned", false))

static func _navigation_mouse_owned(contact: Dictionary) -> bool:
    return _back_mouse_owned(contact) or _chrome_mouse_owned(contact)

func _gui_focus(contact:Dictionary,result:Dictionary) -> void:
    if mode=="tiling" and contact.role in ["app","app_content","text","gui"] and contact.id is int and contact.id>0:
        result.actions.append({"kind":"application_focus","id":contact.id})

func _gui_down(contact:Dictionary,result:Dictionary) -> void:
    contact.erase("gui_pending")
    var mouse:=_mouse_button(contact.start,true)
    result.gui_event=mouse
    result.gui_events.append(mouse)
    _gui_focus(contact,result)

func _retire_gui_capture(key:String,contact:Dictionary) -> bool:
    if key==gui_primary and contact.source=="touch":
        gui_primary=""
        var delivered: bool = not contact.get("gui_pending", false)
        contact.erase("gui_pending")
        return delivered
    return _navigation_mouse_owned(contact) and contact.owner=="gui"

func _back_progress_action(key: String, contact: Dictionary, position: Vector2, inward: float) -> Dictionary:
    var progress:=clampf(inward/float(options.back_threshold),0.0,1.0)
    if options.phone_edges: progress = 1.0 if contact.edge_armed else minf(progress, .99)
    return {"kind": "navigation_back_progress", "side": contact.back_side,
        "progress": progress,
        "position": position, "touch_id": key, "sequence": int(contact.sequence)}

static func _back_cancel_action(key: String, contact: Dictionary, reason: String) -> Dictionary:
    return {"kind": "navigation_back_cancel", "side": contact.get("back_side", ""),
        "touch_id": key, "sequence": int(contact.sequence), "reason": reason}

static func _tile_action(kind: String, key: String, contact: Dictionary, position: Vector2, reason: String = "") -> Dictionary:
    var action := {"kind": kind, "id": contact.id, "touch_id": key, "sequence": int(contact.sequence), "position": position}
    if not reason.is_empty(): action.reason = reason
    return action

func _hit(position: Vector2) -> Dictionary:
    var best: Dictionary = {}
    var best_score := -1000000.0
    for region in regions:
        if not region is Dictionary or not bool(region.get("enabled", true)):
            continue
        var rect: Variant = region.get("rect")
        if not rect is Rect2 or not rect.has_point(position):
            continue
        var role := str(region.get("role", "app_content"))
        # Rendered window layer wins before chrome priority. A red button on
        # a covered window must not steal a touch from the foreground app.
        var priority := _priority(role)
        var score := float(region.get("z_order", 0)) * 1000.0 + float(priority)
        if priority >= 5:
            score += 1000000000000.0
        if score >= best_score:
            best = region.duplicate()
            best.role = role
            best_score = score
    # Explicit IME/GUI/shell chrome wins. A fullscreen bottom band overrides
    # app_content even when the app's region covers the complete screen.
    if (mode == "fullscreen" or options.phone_navigation) and (best.is_empty() or _priority(str(best.role)) <= 1):
        var bottom: Rect2 = options.get("bottom_rect", Rect2(0, viewport_size.y - float(options.bottom_band), viewport_size.x, float(options.bottom_band)))
        if bottom.has_point(position):
            return {"id": "bottom", "role": "bottom", "rect": bottom}
    if not best.is_empty():
        return best
    if mode == "fullscreen":
        return {"id": "app", "role": "app_content", "rect": Rect2(Vector2.ZERO, viewport_size)}
    return {"id": "ground", "role": "ground", "rect": Rect2(Vector2.ZERO, viewport_size)}

func _home_roi() -> Rect2:
    return options.get("home_roi", Rect2(viewport_size * Vector2(0.15, 0.18), viewport_size * Vector2(0.70, 0.60)))

static func _external(role: String) -> bool:
    return role in ["gui", "app", "app_content", "text", "ime", "keyboard", "modal", "status", "chrome_panel"]

static func _priority(role: String) -> int:
    match role:
        "ime", "keyboard", "modal": return 5
        "close", "fullscreen", "chat", "chrome_panel": return 4
        "window_bar": return 3
        "text", "gui", "status": return 2
        "app", "app_content": return 1
    return 0

static func _mouse_button(position: Vector2, pressed: bool) -> InputEventMouseButton:
    var mouse := InputEventMouseButton.new()
    mouse.device = GUI_TOUCH_DEVICE
    mouse.position = position
    mouse.global_position = position
    mouse.button_index = MOUSE_BUTTON_LEFT
    mouse.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
    mouse.pressed = pressed
    return mouse

static func _gui_cancel_events(_last: Vector2) -> Array[InputEvent]:
    # Native mouse release is a click when a Button is still hovered. Touch
    # cancellation first leaves all hit regions, then releases capture.
    var outside := Vector2(-1000000, -1000000)
    var motion := InputEventMouseMotion.new()
    motion.device = GUI_TOUCH_DEVICE
    motion.position = outside
    motion.global_position = outside
    # Absolute outside retires hover/click state. It is a virtual location,
    # never an actual finger displacement for a native scrolling container.
    motion.relative = Vector2.ZERO
    motion.screen_relative = Vector2.ZERO
    motion.button_mask = MOUSE_BUTTON_MASK_LEFT
    motion.set_meta(GUI_RETIREMENT_META,true)
    var release:=_mouse_button(outside,false)
    release.set_meta(GUI_RETIREMENT_META,true)
    return [motion, release]

static func _result(handled: bool, owner: String, actions: Array = []) -> Dictionary:
    return {"handled": handled, "owner": owner, "actions": actions, "gui_event": null, "gui_events": []}

# FVPROV1 78962 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI5YTcyODQ3Y2UyOTZlNGFiMDBiZjBhMjA0NWI3MGIwYTU0OTZiMzZiODM3MGI2YTI0MTE1NzI4NjI4YzI1ZGQ1IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3RvdWNoX3JvdXRlci5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImVhYzFiMDcwOTk3ODExZTRkYmEyNWMwODZmODhiOGM0ZjFkMDE2NzRiYWYzOWQwZmU1ZTRkNGM4YTY2YzQ4ZDIzNWFhYTVkMTNhZWE4ODA4ZTZkZDhlYzQzMTVkNDhmMDM5NDQzMTJkOTcwYjI5MTM4YWFjNTBkMTc3MzJhYzA2In1dfV0= FVPROV1-END

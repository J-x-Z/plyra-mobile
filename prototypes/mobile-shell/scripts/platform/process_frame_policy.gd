# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Product-owned proposals for a trusted local output host. No renderer, Node,
## timer, editor, device I/O or SceneTree mutation. FPS is never an energy claim.
signal changed(snapshot: Dictionary)
signal budget_requested(snapshot: Dictionary)
const MAX_COUNTER := 1073741823
const MAX_CLOCK := 9007199254740991
const DEFAULTS := {"active_fps": 60, "idle_fps": 15, "background_fps": 2, "display_off_fps": 1, "idle_after_ms": 2500}
var _options: Dictionary = DEFAULTS.duplicate()
var _foreground := true
var _display_on := true
var _last_time := -1
var _last_activity := -1
var _owner := ""
var _host_generation := 0
var _capabilities := {"frame_limit": false, "output_suppression": false}
var _epoch := 0
var _current: Dictionary = {}
var _signature: Array = []
var _applied := false

static func _main() -> bool:
    return OS.get_thread_caller_id() == OS.get_main_thread_id()
static func _integer(value: Variant, low: int, high: int) -> bool:
    return typeof(value) == TYPE_INT and value >= low and value <= high
static func _fixed(value: Variant, fields: Array) -> bool:
    if typeof(value) != TYPE_DICTIONARY or value.size() != fields.size(): return false
    for key: Variant in value:
        if typeof(key) != TYPE_STRING or key not in fields: return false
    return true
static func _no(reason: String) -> Dictionary:
    return {"accepted": false, "reason": reason}
static func _owner_valid(value: Variant) -> bool:
    if typeof(value) != TYPE_STRING or value.is_empty() or value.length() > 64: return false
    for index in value.length():
        var code: int = value.unicode_at(index)
        if not ((code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or code in [45, 46, 58, 95]): return false
    return true

func configure(options: Variant = {}) -> Dictionary:
    if not _main(): return _no("wrong_thread")
    if typeof(options) != TYPE_DICTIONARY: return _no("options_type")
    var next: Dictionary = _options.duplicate()
    for key: Variant in options:
        if typeof(key) != TYPE_STRING or key not in DEFAULTS: return _no("option_key")
        if not _integer(options[key], 250 if key == "idle_after_ms" else 1, 60000 if key == "idle_after_ms" else 120): return _no("option_value")
        next[key] = options[key]
    if next.idle_fps > next.active_fps or next.background_fps > next.idle_fps or next.display_off_fps > next.background_fps: return _no("budget_order")
    if _epoch >= MAX_COUNTER: return _no("epoch_exhausted")
    _options = next
    _publish()
    return {"accepted": true, "snapshot": snapshot()}

func attach_host(owner_epoch: Variant, capabilities: Variant) -> Dictionary:
    # The caller has already authenticated/selected its local platform adapter.
    # These declarations are not OS permissions and grant no input authority.
    if not _main(): return _no("wrong_thread")
    if not _owner_valid(owner_epoch): return _no("owner_epoch")
    if not _fixed(capabilities, ["frame_limit", "output_suppression"]): return _no("capability_shape")
    for key in capabilities:
        if typeof(capabilities[key]) != TYPE_BOOL: return _no("capability_type")
    if _host_generation >= MAX_COUNTER or _epoch >= MAX_COUNTER: return _no("epoch_exhausted")
    _host_generation += 1
    _owner = owner_epoch
    _capabilities = capabilities.duplicate()
    _publish()
    return {"accepted": true, "snapshot": snapshot()}

func detach_host(expected_owner: Variant, expected_generation: Variant) -> Dictionary:
    if not _main(): return _no("wrong_thread")
    if typeof(expected_owner) != TYPE_STRING or not _integer(expected_generation, 0, MAX_COUNTER) or _owner.is_empty() or expected_owner != _owner or expected_generation != _host_generation: return _no("stale_owner")
    if _host_generation >= MAX_COUNTER or _epoch >= MAX_COUNTER: return _no("epoch_exhausted")
    _host_generation += 1
    _owner = ""
    _capabilities = {"frame_limit": false, "output_suppression": false}
    _publish()
    return {"accepted": true, "snapshot": snapshot()}

func observe(now_ms: Variant, observation: Variant) -> Dictionary:
    if not _main(): return _no("wrong_thread")
    if not _integer(now_ms, 0, MAX_CLOCK) or now_ms < _last_time: return _no("clock")
    if not _fixed(observation, ["foreground", "display_on"]): return _no("observation_shape")
    if typeof(observation.foreground) != TYPE_BOOL or typeof(observation.display_on) != TYPE_BOOL: return _no("observation_type")
    if _epoch >= MAX_COUNTER: return _no("epoch_exhausted")
    var waking: bool = observation.foreground and observation.display_on and (not _foreground or not _display_on or _last_activity < 0)
    _last_time = now_ms
    _foreground = observation.foreground
    _display_on = observation.display_on
    if waking: _last_activity = now_ms
    _publish()
    return {"accepted": true, "snapshot": snapshot()}

func note_activity(now_ms: Variant) -> Dictionary:
    # Host calls for admitted interaction/ongoing animation, not background input.
    if not _main(): return _no("wrong_thread")
    if not _integer(now_ms, 0, MAX_CLOCK) or now_ms < _last_time: return _no("clock")
    if not _foreground or not _display_on: return _no("inactive")
    if _epoch >= MAX_COUNTER: return _no("epoch_exhausted")
    _last_time = now_ms
    _last_activity = now_ms
    _publish()
    return {"accepted": true, "snapshot": snapshot()}

func acknowledge(result: Variant) -> Dictionary:
    if not _main(): return _no("wrong_thread")
    if not _fixed(result, ["owner_epoch", "host_generation", "epoch", "accepted", "target_fps", "output_suppressed"]): return _no("ack_shape")
    if typeof(result.owner_epoch) != TYPE_STRING or not _integer(result.host_generation, 0, MAX_COUNTER) or not _integer(result.epoch, 0, MAX_COUNTER): return _no("ack_identity_type")
    if typeof(result.accepted) != TYPE_BOOL or typeof(result.output_suppressed) != TYPE_BOOL or not _integer(result.target_fps, 1, 120): return _no("ack_type")
    if _owner.is_empty() or not _capabilities.frame_limit or result.owner_epoch != _owner or result.host_generation != _host_generation or result.epoch != _epoch: return _no("stale_ack")
    if result.target_fps != _current.target_fps or result.output_suppressed != _current.request_output_suppression: return _no("ack_budget")
    if _applied == result.accepted: return {"accepted": true, "snapshot": snapshot()}
    _applied = result.accepted
    _current["applied"] = _applied
    changed.emit(snapshot())
    return {"accepted": true, "snapshot": snapshot()}

func snapshot() -> Dictionary:
    return _current.duplicate(true)

func _publish() -> void:
    var state := "foreground_active"
    if not _display_on: state = "display_off"
    elif not _foreground: state = "background"
    elif _last_activity >= 0 and _last_time - _last_activity >= _options.idle_after_ms: state = "foreground_idle"
    var target: int = _options[{"foreground_active": "active_fps", "foreground_idle": "idle_fps", "background": "background_fps", "display_off": "display_off_fps"}[state]]
    var suppression: bool = not _owner.is_empty() and _capabilities.frame_limit and _capabilities.output_suppression and state in ["background", "display_off"]
    var signature: Array = [state, target, suppression, _owner, _host_generation, _capabilities]
    if signature == _signature: return
    _signature = signature.duplicate(true)
    _epoch += 1
    _applied = false
    _current = {"state": state, "epoch": _epoch, "target_fps": target, "animations_allowed": state == "foreground_active",
        "request_output_suppression": suppression, "host_available": not _owner.is_empty() and _capabilities.frame_limit,
        "owner_epoch": _owner, "host_generation": _host_generation, "applied": false,
        "pause_global_renderer": false, "pause_scene_tree": false, "service_retirement": true, "service_saves": true,
        "input_authority_granted": false, "power_measured": false}
    var expected_epoch: int = _epoch
    changed.emit(snapshot())
    if expected_epoch == _epoch and _current.host_available: budget_requested.emit(snapshot())

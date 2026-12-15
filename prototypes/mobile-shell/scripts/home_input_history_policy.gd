# SPDX-License-Identifier: GPL-3.0-only
extends Node
## A process-local, cooperative Input policy for the entire live Home mode.
## It prevents future core ScreenDrag accumulation, not backend coalescing.
## Acquiring/releasing only changes the bool. A later real process_frame drains
## the old core queue while Home admission remains closed, then publishes ready.
signal home_input_unavailable(reason: String)

const INACTIVE:="inactive"
const ARMING:="arming"
const READY:="ready"
const CONFLICTED:="conflicted"
const DISPOSED:="disposed"
const MAX_GENERATION:=9007199254740991

# Shared across every instance of this script in this process. These leases
# identify cooperating policy owners, never hardware input event generations.
static var _members: Dictionary={}
static var _next_generation:=0
static var _epoch:=0
static var _baseline:=false
static var _baseline_valid:=false
static var _wrote_false:=false
static var _conflict:=false
static var _last_end: Dictionary={}

var _owner: WeakRef
var _session: RefCounted
var _bound:=false
var _disposed:=false
var _state:=INACTIVE
var _generation:=0
var _acquire_frame:=-1
var _ready_frame:=-1
var _reconciling:=false
var _reconcile_pending:=false
var _draining:=false
var _drain_evidence: Dictionary={}

static func _weak_node_live(reference: WeakRef) -> bool:
    if reference==null:return false
    var node: Object=reference.get_ref()
    return is_instance_valid(node) and node is Node and node.is_inside_tree() and not node.is_queued_for_deletion()

static func _broker_finish(reason: String) -> void:
    if not _baseline_valid:return
    var current: bool=Input.use_accumulated_input
    var restored:=false
    # Compare the observable value only. Same-value external writes and ABA
    # are indistinguishable; cooperation is required for full ownership.
    if not _conflict and _wrote_false and not current:
        Input.use_accumulated_input=_baseline
        restored=true
    _last_end={"reason":reason,"baseline":_baseline,"observed_before_restore":current,
        "restored":restored,"result":Input.use_accumulated_input,"conflicted":_conflict,"epoch":_epoch}
    _baseline_valid=false;_wrote_false=false;_conflict=false

static func _broker_poll() -> void:
    # Observe conflict before removing stale owners, so release never hides a
    # visible external true value by restoring an older baseline.
    if not _members.is_empty() and Input.use_accumulated_input:_conflict=true
    for token in _members.keys():
        var member: Dictionary=_members[token]
        if not _weak_node_live(member.owner) or not _weak_node_live(member.helper):_members.erase(token)
    if _members.is_empty():_broker_finish("last_owner_or_stale_owner")

static func _broker_acquire(owner: Node,helper: Node) -> Dictionary:
    _broker_poll()
    if not is_instance_valid(owner) or not is_instance_valid(helper) or not owner.is_inside_tree() or not helper.is_inside_tree() or owner.is_queued_for_deletion() or helper.is_queued_for_deletion():
        return {"ok":false,"generation":0,"reason":"invalid_owner"}
    if _next_generation>=MAX_GENERATION:return {"ok":false,"generation":0,"reason":"generation_exhausted"}
    if _members.is_empty():
        _epoch+=1;_baseline=Input.use_accumulated_input;_baseline_valid=true
        _wrote_false=_baseline;_conflict=false
        # Godot 6b1d9928d input.cpp:1698 only assigns this bool. It does
        # not flush existing buffered events or invoke their handlers.
        if _baseline:Input.use_accumulated_input=false
    _next_generation+=1
    _members[_next_generation]={"owner":weakref(owner),"helper":weakref(helper)}
    return {"ok":not _conflict,"generation":_next_generation,"reason":"conflicted" if _conflict else "acquired"}

static func _broker_release(token: int) -> void:
    _broker_poll()
    if token>0:_members.erase(token)
    if _members.is_empty():_broker_finish("last_owner_released")

static func _broker_valid(token: int) -> bool:
    return token>0 and _members.has(token) and not _conflict and not Input.use_accumulated_input

static func broker_snapshot() -> Dictionary:
    # Read-only: observing status itself does not restore/write Input or emit.
    return {"active_owner_count":_members.size(),"epoch":_epoch,"baseline_valid":_baseline_valid,
        "baseline":_baseline if _baseline_valid else null,"wrote_false":_wrote_false,
        "conflicted":_conflict,"observed_accumulated_input":Input.use_accumulated_input,
        "last_end":_last_end.duplicate(true),"same_value_or_ABA_detection_guaranteed":false}

func bind_shell(owner: Node,session: RefCounted) -> bool:
    if _bound or _disposed or not is_inside_tree() or not is_instance_valid(owner) or not owner.is_inside_tree() or owner.is_queued_for_deletion() or not is_instance_valid(session) or not session.has_signal("changed"):
        return false
    _owner=weakref(owner);_session=session;_bound=true
    _session.changed.connect(_on_session_changed)
    owner.tree_exiting.connect(_owner_exiting,CONNECT_ONE_SHOT)
    get_tree().process_frame.connect(_on_process_frame)
    reconcile()
    return true

func _on_session_changed() -> void:
    reconcile()

func _on_process_frame() -> void:
    reconcile()
    if _disposed or _state!=ARMING or _draining:return
    # Engine's completed frame count must actually advance. Binding during a
    # process_frame emission cannot make this ready in that same emission.
    var frame:=Engine.get_process_frames()
    if frame<=_acquire_frame or not _broker_valid(_generation) or not _drain_owner_available():return
    var token:=_generation
    var owner: Object=_owner.get_ref()
    var session: RefCounted=_session
    _draining=true
    _drain_evidence={"generation":token,"frame":frame,"began_real_us":Time.get_ticks_usec(),
        "admission_closed_before":true,"completed":false,"same_generation_after":false}
    # Godot 6b1d9928d main.cpp:5019/5101 flushes automatically only for agile input;
    # SceneTree's process_frame signal alone proves no queue drain.
    # This explicit drain executes outside bind/session.changed/setter stacks.
    # It may dispatch/reenter; the Root guard must consume Home pointer input
    # for the entire arming/draining interval, including GUI-directed touches.
    Input.flush_buffered_events()
    _draining=false
    _drain_evidence["ended_real_us"]=Time.get_ticks_usec()
    _drain_evidence["completed"]=true
    _drain_evidence["same_generation_after"]=_generation==token
    reconcile()
    var unchanged: bool=not _disposed and _generation==token and _state==ARMING and _owner.get_ref()==owner and _session==session and _mode_home() and _broker_valid(token) and _drain_owner_available()
    _drain_evidence["ready_published"]=unchanged
    if unchanged:
        _state=READY;_ready_frame=frame

func _drain_owner_available() -> bool:
    if not _owner_live():return false
    var owner: Node=_owner.get_ref()
    if not owner.is_node_ready():return false
    if owner.has_method("_ui_live") and not owner.call("_ui_live"):return false
    for field in ["window_input_retiring","quitting","shutting_down"]:
        if owner.get(field)==true:return false
    return true

func _owner_live() -> bool:
    return _bound and not _disposed and _weak_node_live(_owner)

func _mode_home() -> bool:
    return is_instance_valid(_session) and _session.get("mode")=="home"

func reconcile() -> void:
    if _disposed or not _bound:return
    if _reconciling:
        _reconcile_pending=true;return
    _reconciling=true
    var passes:=0
    while passes<4:
        _reconcile_pending=false;passes+=1
        _reconcile_once()
        if not _reconcile_pending or _disposed:break
    _reconciling=false
    if _reconcile_pending and not _disposed and is_inside_tree():reconcile.call_deferred()

func _reconcile_once() -> void:
    _broker_poll()
    if not _owner_live():
        _dispose();return
    if not _mode_home():
        # In particular, do not emit UI cancellation after a new App's mode
        # transition. This helper owns no GUI/IME/window lifecycle callbacks.
        _state=INACTIVE;_acquire_frame=-1;_ready_frame=-1
        var old:=_generation;_generation=0
        _broker_release(old)
        return
    if _generation==0:
        var acquired: Dictionary=_broker_acquire(_owner.get_ref(),self)
        _generation=int(acquired.generation);_acquire_frame=Engine.get_process_frames();_ready_frame=-1
        _state=ARMING if acquired.ok else CONFLICTED
        home_input_unavailable.emit("home_input_arming" if acquired.ok else "home_input_policy_conflict")
        return
    if not _broker_valid(_generation) and _state!=CONFLICTED:
        _state=CONFLICTED;_ready_frame=-1
        home_input_unavailable.emit("home_input_policy_conflict")

func allows_home_pointer() -> bool:
    reconcile()
    return not _reconciling and not _draining and _owner_live() and _mode_home() and _state==READY and _broker_valid(_generation)

func snapshot() -> Dictionary:
    return {"bound":_bound,"disposed":_disposed,"state":_state,
        "ready":not _disposed and not _draining and _owner_live() and _mode_home() and _state==READY and _broker_valid(_generation),
        "lease_generation":_generation,"acquire_frame":_acquire_frame,"ready_frame":_ready_frame,
        "current_process_frame":Engine.get_process_frames(),"broker":broker_snapshot(),
        "setter_flushes_or_dispatches":false,"frame_barrier_alone_proves_queue_drain":false,
        "draining":_draining,"core_drain":_drain_evidence.duplicate(true),
        "core_preacquire_queue_drained_before_ready":_state==READY and _drain_evidence.get("ready_published",false) and _drain_evidence.get("generation",-1)==_generation,
        "preacquire_history_recovered":false,"native_backend_history_guaranteed":false,
        "same_value_or_ABA_detection_guaranteed":false}

func _owner_exiting() -> void:
    _dispose()

func _exit_tree() -> void:
    _dispose()

func _dispose() -> void:
    if _disposed:return
    _disposed=true;_state=DISPOSED;_ready_frame=-1
    var old:=_generation;_generation=0
    if is_instance_valid(_session) and _session.changed.is_connected(_on_session_changed):_session.changed.disconnect(_on_session_changed)
    if is_inside_tree() and get_tree().process_frame.is_connected(_on_process_frame):get_tree().process_frame.disconnect(_on_process_frame)
    _broker_release(old)

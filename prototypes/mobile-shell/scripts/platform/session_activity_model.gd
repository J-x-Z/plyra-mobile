# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
const Provider=preload("res://scripts/platform/session_activity_provider.gd")
const Contract=preload("res://scripts/platform/application_contract.gd")
const Epoch=preload("res://scripts/shared/chat_contract.gd")
signal changed()
var provider: RefCounted
var owner_epoch:=""
var sequence:=0
var state: Dictionary={}
var deadline:=0
var clock: Callable
var transitioning:=false
func _init(time_source:=Callable()) -> void: clock=time_source
func _now() -> int: return int(clock.call()) if clock.is_valid() else Time.get_ticks_msec()
func attach(candidate: RefCounted) -> bool:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id() or transitioning or not candidate is Provider or candidate==provider: return false
    transitioning=true
    var old:=provider;var previous:=owner_epoch
    provider=null;owner_epoch="";sequence=0;state={};deadline=0
    if old!=null:
        if old.state_received.is_connected(_receive): old.state_received.disconnect(_receive)
        if old.disconnected.is_connected(_disconnected): old.disconnected.disconnect(_disconnected)
        old.revoke(previous,"provider_replaced")
    provider=candidate;owner_epoch=Epoch.new_epoch();sequence=0;state={};deadline=0
    provider.state_received.connect(_receive);provider.disconnected.connect(_disconnected)
    var expected:=owner_epoch
    transitioning=false
    if not candidate.begin(expected):
        if provider==candidate and owner_epoch==expected: detach("unavailable")
        return false
    changed.emit();return provider==candidate and owner_epoch==expected
func detach(reason: String="disconnected") -> void:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id() or transitioning: return
    transitioning=true
    var old:=provider;var previous:=owner_epoch
    provider=null;owner_epoch="";sequence=0;state={};deadline=0
    if old!=null:
        if old.state_received.is_connected(_receive): old.state_received.disconnect(_receive)
        if old.disconnected.is_connected(_disconnected): old.disconnected.disconnect(_disconnected)
        old.revoke(previous,reason)
    transitioning=false;changed.emit()
func _disconnected(_reason: String) -> void: detach()
func _receive(packet: Dictionary) -> void:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id() or transitioning or provider==null or not valid(packet) or packet.owner_epoch!=owner_epoch or int(packet.sequence)<=sequence: return
    sequence=int(packet.sequence);state=packet.duplicate(true);deadline=_now()+int(packet.valid_for_ms);changed.emit()
static func valid(packet: Variant) -> bool:
    if not Contract.exact(packet,["schema","version","owner_epoch","sequence","valid_for_ms","session_active","display_on","locked","suspended","keyboard_owner"]): return false
    if not packet.schema is String or not packet.keyboard_owner is String: return false
    if packet.schema!="plyra.mobile.session-activity" or not Contract.integer(packet.version,1,1) or not Epoch.valid_epoch(packet.owner_epoch) or not Contract.integer(packet.sequence) or not Contract.integer(packet.valid_for_ms,100,30000): return false
    for key in ["session_active","display_on","locked","suspended"]:
        if not packet[key] is bool: return false
    return packet.keyboard_owner in ["shell","none"] or Contract.token(packet.keyboard_owner)
func tick(delta: float) -> void:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id() or not is_finite(delta) or delta<0: return
    if provider!=null: provider.poll(delta)
    if not state.is_empty() and _now()>=deadline:
        state={};changed.emit()
func snapshot() -> Dictionary:
    var ready:=provider!=null and not state.is_empty() and _now()<deadline
    var result:=state.duplicate(true) if ready else {}
    result["attached"]=provider!=null;result["ready"]=ready
    result["available"]=ready and state.session_active and state.display_on and not state.locked and not state.suspended
    return result

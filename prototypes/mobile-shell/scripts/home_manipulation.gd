# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## One-dimensional Home motion only. Units: dp, dp/s and monotonic integer ms.
## No clock reads, Nodes, timers, storage, input ownership or application calls.
## All defaults are provisional Plyra policy, not calibrated Windows values.
const IDLE:="idle"
const PRESSED:="pressed"
const DIRECT:="direct"
const INERTIA:="inertia"
const DEFAULT_PROFILE:={"decay_per_s":7.0,"velocity_window_ms":120,
    "idle_release_ms":100,"min_fling_dp_s":10.0,"stop_dp_s":1.0,
    "max_dp_s":4000.0,"inertia_enabled":true}
const MAX_SAMPLES:=64
const MAX_COUNTER:=9007199254740991
const MAX_ABS_DP:=1000000000.0
# Two float32 ULPs at ordinary viewport scale, capped below 1/1000 dp.
# Only configure equivalence uses this; it never changes drag/velocity feel.
const CONFIG_ABS_EPS_DP:=0.0000001
const CONFIG_REL_EPS:=0.0000002384185791015625
const CONFIG_MAX_EPS_DP:=0.001
var _configured:=false
var _bounds:=Vector2.ZERO
var _offset:=0.0
var _velocity:=0.0
var _state:=IDLE
var _profile:Dictionary=DEFAULT_PROFILE.duplicate(true)
var _ticket:Dictionary={}
var _last_sequence:=0
var _last_time_ms:=-1
var _last_pointer_x:=0.0
var _last_motion_ms:=-1
var _last_direct_direction:=0.0
var _samples:Array[Dictionary]=[]
var _context_revision:=0
var _last_cancel_reason:=""
var _flight_start_ms:=0
var _flight_start_dp:=0.0
var _flight_velocity_dp_s:=0.0
var _flight_end_s:=0.0
var _flight_end_dp:=0.0

static func _number(value:Variant)->bool:
    return (value is int or value is float) and is_finite(float(value))

static func _coordinate(value:Variant)->bool:
    return _number(value) and absf(float(value))<=MAX_ABS_DP

static func _time(value:Variant)->bool:
    return value is int and value>=0 and value<=MAX_COUNTER

static func _same_dp(a:float,b:float)->bool:
    var scale:float=maxf(1.0,maxf(absf(a),absf(b)))
    var epsilon:float=minf(CONFIG_MAX_EPS_DP,maxf(CONFIG_ABS_EPS_DP,scale*CONFIG_REL_EPS))
    return absf(a-b)<=epsilon

static func _valid_ticket(value:Variant)->bool:
    if not value is Dictionary or value.size()!=2:return false
    for key in value:
        if not key is String or key not in ["touch_id","sequence"]:return false
    if not value.get("touch_id") is String or value.touch_id.is_empty() or value.touch_id.length()>128:return false
    # Inspect existing scalar values. Constructing String.chr(0) asks Godot to
    # decode a NUL, logs a Unicode parsing error and substitutes U+FFFD; it is
    # neither a silent NUL predicate nor a reason to reject legitimate U+FFFD.
    for index in value.touch_id.length():
        if value.touch_id.unicode_at(index)==0:return false
    return value.get("sequence") is int and value.sequence>0 and value.sequence<=MAX_COUNTER

static func _normalized_profile(value:Variant)->Dictionary:
    if not value is Dictionary:return {}
    var result:Dictionary=DEFAULT_PROFILE.duplicate(true)
    for key in value:
        if not key is String or not DEFAULT_PROFILE.has(key):return {}
        result[key]=value[key]
    for key in ["decay_per_s","min_fling_dp_s","stop_dp_s","max_dp_s"]:
        if not _number(result[key]):return {}
        result[key]=float(result[key])
    if result.decay_per_s<0.000001 or result.decay_per_s>1000000.0:return {}
    if result.stop_dp_s<0.000001 or result.max_dp_s>1000000.0:return {}
    if result.min_fling_dp_s<result.stop_dp_s or result.max_dp_s<result.min_fling_dp_s:return {}
    for key in ["velocity_window_ms","idle_release_ms"]:
        if not result[key] is int:return {}
        if result[key]<0 or result[key]>10000:return {}
    if result.velocity_window_ms<1 or not result.inertia_enabled is bool:return {}
    return result

func _signature()->Array:
    return [_configured,_bounds,_offset,_velocity,_state,_ticket.duplicate(true),
        _profile.duplicate(true),_context_revision]

func _result(ok:bool,reason:String,before:Array)->Dictionary:
    var result:Dictionary=snapshot()
    result["ok"]=ok;result["reason"]=reason;result["changed"]=before!=_signature()
    return result

func snapshot()->Dictionary:
    return {"configured":_configured,"state":_state,"bounds_dp":_bounds,
        "offset_dp":_offset,"velocity_dp_s":_velocity,"ticket":_ticket.duplicate(true),
        "last_sequence":_last_sequence,"last_time_ms":_last_time_ms,
        "sample_count":_samples.size(),"context_revision":_context_revision,
        "last_cancel_reason":_last_cancel_reason,"profile":_profile.duplicate(true),
        "release_velocity_uses_up":false}

func configure(bounds_dp:Variant,current_offset_dp:Variant,profile:Variant={})->Dictionary:
    var before:Array=_signature()
    if not bounds_dp is Vector2 or not bounds_dp.is_finite() or bounds_dp.x>bounds_dp.y:
        return _result(false,"invalid_bounds",before)
    if absf(bounds_dp.x)>MAX_ABS_DP or absf(bounds_dp.y)>MAX_ABS_DP:
        return _result(false,"invalid_bounds",before)
    if not _coordinate(current_offset_dp):return _result(false,"invalid_offset",before)
    var next:Dictionary=_normalized_profile(profile)
    if next.is_empty():return _result(false,"invalid_profile",before)
    var position:float=clampf(float(current_offset_dp),float(bounds_dp.x),float(bounds_dp.y))
    if _configured and _same_dp(_bounds.x,bounds_dp.x) and _same_dp(_bounds.y,bounds_dp.y) and _same_dp(_offset,position) and _profile==next:
        return _result(true,"unchanged",before)
    _retire("configured")
    _configured=true;_bounds=bounds_dp;_offset=position;_profile=next
    _context_revision+=1
    return _result(true,"configured",before)

func _retire(reason:String)->void:
    _state=IDLE;_velocity=0.0;_ticket.clear();_samples.clear()
    _last_pointer_x=0.0;_last_motion_ms=-1;_last_direct_direction=0.0;_last_cancel_reason=reason
    _flight_start_ms=0;_flight_start_dp=0.0;_flight_velocity_dp_s=0.0
    _flight_end_s=0.0;_flight_end_dp=0.0
    # Sequence and monotonic-clock tombstones deliberately survive retirement.

func cancel(reason:Variant="canceled")->Dictionary:
    var before:Array=_signature()
    if not reason is String or reason.is_empty() or reason.length()>128:
        return _result(false,"invalid_reason",before)
    var active:bool=_state!=IDLE or not _ticket.is_empty()
    _retire(reason)
    if active:_context_revision+=1
    return _result(true,"canceled",before)

func jump_to(offset_dp:Variant,now_ms:Variant=-1)->Dictionary:
    var before:Array=_signature()
    if not _configured:return _result(false,"unconfigured",before)
    if not _coordinate(offset_dp):return _result(false,"invalid_offset",before)
    if not now_ms is int:return _result(false,"invalid_time",before)
    if now_ms!=-1:
        if not _time(now_ms):return _result(false,"invalid_time",before)
        if int(now_ms)<_last_time_ms:return _result(false,"clock_reversed",before)
    _retire("jumped")
    _offset=clampf(float(offset_dp),_bounds.x,_bounds.y)
    if now_ms!=-1:_last_time_ms=int(now_ms)
    _context_revision+=1
    return _result(true,"jumped",before)

func begin(ticket:Variant,pointer_x_dp:Variant,now_ms:Variant)->Dictionary:
    var before:Array=_signature()
    if not _configured:return _result(false,"unconfigured",before)
    if not _valid_ticket(ticket):return _result(false,"invalid_ticket",before)
    if int(ticket.sequence)<=_last_sequence:return _result(false,"stale_sequence",before)
    if not _coordinate(pointer_x_dp):return _result(false,"invalid_pointer",before)
    if not _time(now_ms):return _result(false,"invalid_time",before)
    if int(now_ms)<_last_time_ms:return _result(false,"clock_reversed",before)
    # Bring an old released trajectory to this instant, then stop it. No old
    # velocity or samples are inherited by the new authorized press.
    _advance_valid(int(now_ms))
    _retire("new_press")
    _ticket=ticket.duplicate(true);_last_sequence=int(ticket.sequence)
    _state=PRESSED;_last_time_ms=int(now_ms);_last_motion_ms=int(now_ms)
    _last_pointer_x=float(pointer_x_dp)
    _record_sample(int(now_ms),_offset)
    return _result(true,"pressed",before)

func _contact_error(ticket:Variant,pointer_x_dp:Variant,now_ms:Variant)->String:
    if not _configured:return "unconfigured"
    if not _valid_ticket(ticket):return "invalid_ticket"
    if _state not in [PRESSED,DIRECT] or _ticket.is_empty():return "no_contact"
    if ticket!=_ticket:return "stale_ticket"
    if not _coordinate(pointer_x_dp):return "invalid_pointer"
    if not _time(now_ms):return "invalid_time"
    if int(now_ms)<_last_time_ms:return "clock_reversed"
    return ""

func update(ticket:Variant,pointer_x_dp:Variant,now_ms:Variant)->Dictionary:
    var before:Array=_signature()
    var error:String=_contact_error(ticket,pointer_x_dp,now_ms)
    if not error.is_empty():return _result(false,error,before)
    _state=DIRECT
    var old:float=_offset
    _offset=clampf(_offset-(float(pointer_x_dp)-_last_pointer_x),_bounds.x,_bounds.y)
    _last_pointer_x=float(pointer_x_dp);_last_time_ms=int(now_ms)
    if _offset!=old:
        _last_motion_ms=int(now_ms)
        _last_direct_direction=signf(_offset-old)
    _record_sample(int(now_ms),_offset)
    _velocity=_estimated_velocity()
    return _result(true,"direct",before)

func _record_sample(now_ms:int,position:float)->void:
    var sample:Dictionary={"time_ms":now_ms,"offset_dp":position}
    if not _samples.is_empty() and int(_samples.back().time_ms)==now_ms:
        _samples[_samples.size()-1]=sample
    else:_samples.append(sample)
    var cutoff:int=now_ms-int(_profile.velocity_window_ms)
    while not _samples.is_empty() and int(_samples[0].time_ms)<cutoff:_samples.pop_front()
    while _samples.size()>MAX_SAMPLES:_samples.pop_front()

func _estimated_velocity()->float:
    if _samples.size()<2:return 0.0
    # Fit offset = intercept + slope*time over distinct monotonic timestamps.
    # Relative coordinates keep large uptime/offset origins out of the sums.
    var newest:Dictionary=_samples.back()
    var sum_t:=0.0;var sum_x:=0.0
    for sample in _samples:
        sum_t+=float(int(sample.time_ms)-int(newest.time_ms))*.001
        sum_x+=float(sample.offset_dp)-float(newest.offset_dp)
    var mean_t:float=sum_t/float(_samples.size())
    var mean_x:float=sum_x/float(_samples.size())
    var variance:=0.0;var covariance:=0.0
    for sample in _samples:
        var t:float=float(int(sample.time_ms)-int(newest.time_ms))*.001-mean_t
        var x:float=float(sample.offset_dp)-float(newest.offset_dp)-mean_x
        variance+=t*t;covariance+=t*x
    if variance<=0.0:return 0.0
    var value:float=covariance/variance
    if not is_finite(value):return 0.0
    return clampf(value,-float(_profile.max_dp_s),float(_profile.max_dp_s))

func release(ticket:Variant,pointer_x_dp:Variant,now_ms:Variant)->Dictionary:
    var before:Array=_signature()
    var error:String=_contact_error(ticket,pointer_x_dp,now_ms)
    if not error.is_empty():return _result(false,error,before)
    _last_time_ms=int(now_ms)
    if _state==PRESSED:
        # No rail was claimed: a tap's final jitter is not a scroll gesture.
        _retire("press_released")
        return _result(true,"press_released",before)
    var old:float=_offset
    _offset=clampf(_offset-(float(pointer_x_dp)-_last_pointer_x),_bounds.x,_bounds.y)
    var terminal_delta:float=_offset-old
    var velocity:float=_estimated_velocity()
    # Up settles the content endpoint but is not an extra velocity sample.
    # A pause has its own explicit policy rather than inventing a zero-speed
    # sample from a repeated Up. Opposing terminal motion cannot seed a fling
    # against the newly accepted endpoint direction.
    if int(now_ms)-_last_motion_ms>=int(_profile.idle_release_ms):velocity=0.0
    if terminal_delta*velocity<0.0:velocity=0.0
    # The finite-window fit can lag a reversal. Conservatively decline a fling
    # against the latest actual Direct movement, even for a tiny final twitch.
    # This is explicit Plyra policy, not a Windows or estimator accuracy claim.
    if _last_direct_direction*velocity<0.0:velocity=0.0
    if not _profile.inertia_enabled or absf(velocity)<float(_profile.min_fling_dp_s) or absf(velocity)<=float(_profile.stop_dp_s):velocity=0.0
    if (_offset<=_bounds.x and velocity<0.0) or (_offset>=_bounds.y and velocity>0.0):velocity=0.0
    _ticket.clear();_samples.clear();_last_pointer_x=0.0;_last_motion_ms=-1;_last_direct_direction=0.0
    _velocity=velocity
    if velocity==0.0:
        _retire("released")
        return _result(true,"released",before)
    _state=INERTIA;_last_cancel_reason=""
    _flight_start_ms=int(now_ms);_flight_start_dp=_offset;_flight_velocity_dp_s=velocity
    var decay:float=_profile.decay_per_s
    var speed:float=absf(velocity)
    _flight_end_s=log(speed/float(_profile.stop_dp_s))/decay
    _flight_end_dp=_offset+(velocity-signf(velocity)*float(_profile.stop_dp_s))/decay
    var boundary:float=_bounds.y if velocity>0.0 else _bounds.x
    var bound_distance:float=absf(boundary-_offset)
    # Compute travel before adding a potentially large coordinate origin.
    # Subtracting the rounded endpoint from that origin could turn a distance
    # just below the bound into the bound itself and evaluate log(0).
    var free_distance:float=(speed-float(_profile.stop_dp_s))/decay
    if bound_distance<=free_distance:
        var fraction:float=bound_distance*decay/speed
        _flight_end_s=-log(1.0-fraction)/decay
        _flight_end_dp=boundary
    return _result(true,"inertia",before)

func advance(now_ms:Variant)->Dictionary:
    var before:Array=_signature()
    if not _configured:return _result(false,"unconfigured",before)
    if not _time(now_ms):return _result(false,"invalid_time",before)
    if int(now_ms)<_last_time_ms:return _result(false,"clock_reversed",before)
    _advance_valid(int(now_ms))
    return _result(true,"advanced",before)

func _advance_valid(now_ms:int)->void:
    _last_time_ms=now_ms
    if _state!=INERTIA:return
    var elapsed_s:float=float(now_ms-_flight_start_ms)*.001
    if elapsed_s>=_flight_end_s:
        _offset=clampf(_flight_end_dp,_bounds.x,_bounds.y)
        _retire("inertia_finished")
        return
    var decay:float=_profile.decay_per_s
    var residual:float=exp(-decay*elapsed_s)
    _offset=clampf(_flight_start_dp+_flight_velocity_dp_s/decay*(1.0-residual),_bounds.x,_bounds.y)
    _velocity=_flight_velocity_dp_s*residual

# FVPROV1 14385 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkZjQ1MDQyZTQ2NDMyNDMzYzRhNTBkYjdkMDY3MjAyOTA2ZDU5ZDMzZmRkMjljNjI5ZmQwNmU5NjIwYWQxN2ZlIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2hvbWVfbWFuaXB1bGF0aW9uLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiNzcxZmIwODYzMjgwM2RiYzU0Y2IyZWVkMzJmMWY1NTRkMDc5MmVhMjA5MzNhMDNjZDg2ZjliZmVjZGRjNTVlM2RkNTMwMWUyMzc5NDE5NDMzZGVjZDNhMTNlMzQyZTBiZGUwMzJlMzllMjk0ODRkZDZhZmI3MTcyODQ0M2NmMDQifV19XQ== FVPROV1-END

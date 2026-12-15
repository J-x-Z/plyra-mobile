# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Only events delivered to the active handheld window. No evdev reader, key
## grab, global registration or logind action. Hold time is a Plyra preference.
const HOLD_MS:=600
const ASSISTANT:="assistant"
const POWER_MENU:="power"
const SHORT:="lock"
var _power_since:=-1
var _lower:=false
var _fired:=""

static func key(event:InputEventKey) -> int:
    if event.keycode in [KEY_STANDBY,KEY_VOLUMEDOWN]:return event.keycode
    if event.physical_keycode in [KEY_STANDBY,KEY_VOLUMEDOWN]:return event.physical_keycode
    return KEY_NONE

func cancel() -> void:
    _power_since=-1
    _lower=false
    _fired=""

func update(code:int,pressed:bool,echo:bool,now:int) -> String:
    if echo or code not in [KEY_STANDBY,KEY_VOLUMEDOWN]:return ""
    if pressed:
        if code==KEY_VOLUMEDOWN:_lower=true
        elif _power_since<0:_power_since=now
        return advance(now)
    # A stalled drawing frame must not eat a completed hold. Once the chord
    # fires, neither release nor a repeat can fall through to the assistant.
    var action:=advance(now)
    if code==KEY_STANDBY and _power_since>=0 and _fired=="" and _power_since<=now:action=SHORT
    if code==KEY_STANDBY:_power_since=-1
    else:_lower=false
    if _power_since<0 and not _lower:_fired=""
    return action

func advance(now:int) -> String:
    if _power_since<0 or _fired==POWER_MENU:return ""
    if now<_power_since:
        cancel()
        return ""
    if _lower:
        _fired=POWER_MENU
        return _fired
    if _fired.is_empty() and now-_power_since>=HOLD_MS:
        _fired=ASSISTANT
        return _fired
    return ""

func waiting() -> bool:
    return _power_since>=0 and _fired.is_empty()

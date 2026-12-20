# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Plain minutes shared with the unprivileged graphical-session runner. Do not
## read the handset's unlock, display-power or PIN settings from the PC.
const Store=preload("res://scripts/storage/mobile_store.gd")
const PREF:="user://desktop-standby-v1.txt"
const OPTIONS:=[[0,5,10,15,30,60],[0,15,30,60,120],[5,10,15,30,60]]
const ACTION:="/opt/plyra-mobile/current/session/action"
const WEEK:=604800
var managed:=false
var from_time:=0
var until:=0
var values:=[10,0,15]
var configured:=false
var _fingerprint:=""

func _init() -> void:
    managed=OS.get_name()=="Linux" and OS.get_environment("PLYRA_MOBILE_LOGIN")==str(OS.get_process_id()) and not OS.get_environment("NIRI_SOCKET").is_empty() and FileAccess.file_exists(ACTION)
    if managed:
        from_time=OS.get_environment("PLYRA_UNLOCK_START").to_int()
        until=OS.get_environment("PLYRA_UNLOCK_END").to_int()
    reload()

func grace(now:int=-1) -> bool:
    if now<0:now=int(Time.get_unix_time_from_system())
    return managed and from_time>0 and until-from_time==WEEK and now>=from_time and now<until

func date_label() -> String:
    var stamp:=Time.get_datetime_dict_from_unix_time(until+60*int(Time.get_time_zone_from_system().bias))
    return "%02d/%02d %02d:%02d"%[stamp.month,stamp.day,stamp.hour,stamp.minute]

func reload() -> void:
    _fingerprint=""
    configured=false
    values=[10,0,15]
    var state:=Store.read_text(PREF,48)
    if not state.ok:return
    if state.exists:
        var parts:=str(state.text).strip_edges().split(" ")
        if parts.size()!=3:return
        var candidate:=[]
        for i in 3:
            if not parts[i].is_valid_int() or not int(parts[i]) in OPTIONS[i]:return
            candidate.append(int(parts[i]))
        values=candidate
        configured=true
    _fingerprint=state.fingerprint

func current() -> Array:
    return [0,0,15] if grace() and not configured else values.duplicate()

func choose(index:int,minutes:int) -> bool:
    if index<0 or index>=3 or minutes not in OPTIONS[index] or _fingerprint.is_empty():return false
    var updated:=values.duplicate()
    if grace() and not configured:updated[0]=0
    updated[index]=minutes
    var result:=Store.write_text(PREF,"%d %d %d\n"%updated,48,_fingerprint)
    if result.error!=OK:
        reload()
        return false
    values=updated
    configured=true
    _fingerprint=result.fingerprint
    return true

func run(action:String) -> bool:
    if not managed or action not in ["lock","blank","suspend","poweroff"]:return false
    return OS.create_process(ACTION,[action])>0

# FVPROV1 2630 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIyOGVjNGM4M2Q2Y2I4YzhmMDM0MWI1Y2Y5ZGNmOGJjYzE3NDllMjE2OGM1ZTA4NjIwMWM4MzExZTcwYTQ4NzQ5IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3BfcG9saWN5LmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiY2FkZTZkMGRkNjlhZGFjZTQzOGUyYWEwZGNhMzE3YjIyMjg0ZjFiMWJlMWNkZWM5MzVjODY5NzgxMjY0OTY5MGQwNWYyZDY1YjRiMGQ2YTQyNDQ0NzMwODU2ZjA5MTBhY2RiYTgxMzFjYjJhYjE5MmE1YjA3NWM4YWE1MjhmMDYifV19XQ== FVPROV1-END

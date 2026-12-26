# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Plain minutes shared with the unprivileged graphical-session runner. Do not
## read the handset's unlock, display-power or PIN settings from the PC.
const Store=preload("res://scripts/storage/mobile_store.gd")
const PREF:="user://desktop-standby-v1.txt"
const OPTIONS:=[[0,5,10,15,30,60],[0,15,30,60,120],[5,10,15,30,60]]
var _action:=OS.get_environment("PLYRA_SESSION_DIR").path_join("action")
const WEEK:=604800
var managed:=false
var from_time:=0
var until:=0
var values:=[10,0,15]
var configured:=false
var _fingerprint:=""

func _init() -> void:
    managed=OS.get_name()=="Linux" and OS.get_environment("PLYRA_MOBILE_LOGIN")==str(OS.get_process_id()) and _action.is_absolute_path() and not OS.get_environment("PLYRA_CONTROL").is_empty() and FileAccess.file_exists(_action)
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
    return OS.create_process(_action,[action])>0

# FVPROV1 2681 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJlZjUwYTRkYzA0MmQ3ZDc5Y2NiNDA4YTA3NDcwYjI3YTRlN2Q1MjU1YWJjZmM4NGYzNTlhZmVlYjFlZDI0YzliIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNiIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTI2VDExOjE4OjQzWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yNiIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL2Rlc2t0b3AvZGVza3RvcF9wb2xpY3kuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJkNTY5MmM1YTQ0M2FmYzc0OGRiNDI5ODU0MGU1MGRmYjY3YTdiM2IxMzlhZTM0N2E4YzliYzRjM2E2MzRkYjc3MjdhYmVjOTAwOGI0MTkzNzg1MDhhOTg0ZmJhZWRkNzYxNDUzYzJlMjJhNTIyZGFlM2ZmOGIzOGMzYTMxZTEwZiJ9XX1d FVPROV1-END

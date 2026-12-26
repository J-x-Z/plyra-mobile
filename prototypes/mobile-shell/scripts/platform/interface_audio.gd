# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Exclusive ALSA endpoints can have no writable mixer. Attenuate only
## Plyra's own bus. Never open another PCM, change the route or add gain.
const PATH:="user://interface-audio.cfg"
var active:=false
var _bus:=-1

func start(enabled:bool) -> void:
    if not enabled or AudioServer.get_driver_name()=="Dummy":return
    _bus=AudioServer.get_bus_index("Master")
    if _bus<0:return
    active=true
    var config:=ConfigFile.new()
    if config.load(PATH)!=OK:return
    var amount:Variant=config.get_value("master","level")
    var mute:Variant=config.get_value("master","mute")
    if amount is int and amount>=0 and amount<=100 and mute is bool:
        _apply(amount,mute)

func state() -> Dictionary:
    if not active or _bus<0:return {}
    var db:=AudioServer.get_bus_volume_db(_bus)
    return {"percent":clampi(roundi(db_to_linear(db)*100.),0,100),"muted":AudioServer.is_bus_mute(_bus)}

func _apply(amount:int,mute:bool) -> void:
    AudioServer.set_bus_mute(_bus,true)
    AudioServer.set_bus_volume_db(_bus,linear_to_db(float(amount)/100.) if amount>0 else -100.)
    AudioServer.set_bus_mute(_bus,mute)

func set_level(value:Variant) -> bool:
    var before:=state()
    if before.is_empty():return false
    var level:int=before.percent
    var muted:bool=before.muted
    if value is Dictionary and value.size()==1 and value.get("muted") is bool:
        muted=value.muted
    elif (value is int or value is float) and is_finite(float(value)) and value>=0 and value<=100:
        level=roundi(value)
    else:return false
    _apply(level,muted)
    var current:=state()
    if current.percent!=level or current.muted!=muted or AudioServer.get_bus_volume_db(_bus)>0.:
        _apply(before.percent,before.muted)
        return false
    var config:=ConfigFile.new()
    config.set_value("master","level",current.percent)
    config.set_value("master","mute",current.muted)
    if config.save(PATH+".new")==OK:DirAccess.rename_absolute(PATH+".new",PATH)
    return true

# FVPROV1 2048 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIyNTBjOWRlMjIzYjQwYjAxYjMzODkwOTRjNDAzNjhiZDc1ZjRiMDg4ODAyZmQzODcyMjk0MjUzYzY5ZTE0YjAzIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3BsYXRmb3JtL2ludGVyZmFjZV9hdWRpby5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImIyN2I5ZmFlMWE1YzNiMTgwMDgyMWQ3YzU1ZTk5YWIzZTNiN2M3NTRjYTViNDJhNzdlYjNmOTNjMDRlMjJiYzBjYjQ4ODg4NGEzYmI2MWY3MTdjMDdiNWY1ZWM5YTUyZmFjOTBjNmNmZDhiZDU2OTBmMDBmZDgwMzI3MDk3NjBmIn1dfV0= FVPROV1-END

# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Dummy mixer only, isolated profile. Never probe or open a real PCM.
const Audio=preload("res://scripts/platform/interface_audio.gd")
func _initialize() -> void:
    if not "--verify" in OS.get_cmdline_user_args() or not OS.get_user_data_dir().get_file().begins_with("PlyraDesktopQA-") or AudioServer.get_driver_name()!="Dummy":
        quit(2)
        return
    var volume:=Audio.new()
    if volume.set_level(42) or not volume.state().is_empty():
        quit(1)
        return
    volume._bus=AudioServer.get_bus_index("Master")
    volume.active=true
    for level in [0,35,100]:
        if not volume.set_level(level) or volume.state().percent!=level or AudioServer.get_bus_volume_db(volume._bus)>0.0:
            quit(1)
            return
    if not volume.set_level({"muted":true}) or not volume.set_level(45) or not volume.state().muted:
        quit(1)
        return
    for bad in [-1,101,INF,NAN,true,{"muted":"yes"}]:
        if volume.set_level(bad):
            quit(1)
            return
    var saved:=ConfigFile.new()
    if saved.load(Audio.PATH)!=OK or not saved.get_value("master","mute",false) or saved.get_value("master","level")!=45:
        quit(1)
        return
    if not volume.set_level({"muted":false}) or volume.state()!={"percent":45,"muted":false}:
        quit(1)
        return
    print("MOBILE_INTERFACE_AUDIO software volume, mute, persistence, maximum gain OK")
    quit(0)

# FVPROV1 1476 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJhOTgwMjE0ZDViNWFkNzNhNzU5YjYyN2VhZjhhNzNhODZmZWM4ODE2MTUzZDA0ODgxZjY2ZDM5MDk3MzI1Y2Y0IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC90ZXN0cy9tb2JpbGVfaW50ZXJmYWNlX2F1ZGlvLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiODBiYjkxMmU4NTYwMTIxMWUzMjAwYTE3ZGU1NWRlMWQ1NDQzOGQ0MTVlOGFjZjE1YzQyN2ZiZjNmOGE1ZjE5ZThjMGQ1Yzc1ZTk0NjIzMWMzZGY0ZTViMDVhZWQzYTg1NzU3MGQ4ZDE4ZjQ4NjM5YTFiNGVlOGUxYzIzNmY1MGYifV19XQ== FVPROV1-END

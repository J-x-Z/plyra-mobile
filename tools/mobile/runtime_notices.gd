# SPDX-License-Identifier: GPL-3.0-only
extends SceneTree
## Take the notices from the exact executable in this Linux preview.
func _initialize() -> void:
    var destination:=OS.get_cmdline_user_args()
    if destination.size()!=1:
        quit(2)
        return
    var output:=FileAccess.open(destination[0],FileAccess.WRITE)
    if output==null:
        quit(3)
        return
    output.store_line("Godot Engine "+str(Engine.get_version_info().string))
    output.store_line(Engine.get_license_text())
    for component in Engine.get_copyright_info():
        output.store_line("\n"+component.name)
        for part in component.parts:
            output.store_line("  "+", ".join(part.files))
            output.store_line("  "+", ".join(part.copyright))
            output.store_line("  "+part.license)
    var texts:=Engine.get_license_info()
    for name in texts:
        output.store_line("\n"+name+"\n"+texts[name])
    output.flush()
    var result:=output.get_error()
    output.close()
    quit(0 if result==OK else 4)

# FVPROV1 1034 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJjMjgwMDgyOTYyNDc2NjI5NzI0YTM1NzkyNDI3NjI5NzJlYmFjMTg3YzM5ZWFlMTRkNzY1MGU0OTJlNDA4ZWNiIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS90b29scy9tb2JpbGUvcnVudGltZV9ub3RpY2VzLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiMGQxM2VlYzI2NmVmZjljYjU5ZTU5OTdjODEyM2M0NWFjOWJlNmY1ZjQwNGRiZjkwMWQ1ZDMyMTQ4ZGI2NTY0ZDRhOTA0NWViODA0NjI5MzA4MDgyZjVkNDNiMmM0NDY1ODUzNjM4Y2NkY2QzYzUzYmVhNzlmN2E5NjNkYzkyMGMifV19XQ== FVPROV1-END

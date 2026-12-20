# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Decide from the output, not the CPU, the app window or a keyboard event.
## Measurements are effective pixels. Rotation of a handset should not turn
## it into a workstation, and a rotated monitor is still a large display.
const PHONE:="handheld"
const DESK:="desktop"
const AUTO:="auto"

static func choose(extent:Vector2,scale_factor:float,dpi:float,override_mode:String=AUTO,previous:String="") -> String:
    if override_mode in [DESK,PHONE]:return override_mode
    if not extent.is_finite() or minf(extent.x,extent.y)<200:
        return previous if previous in [DESK,PHONE] else PHONE
    var density:=scale_factor if is_finite(scale_factor) and scale_factor>=.5 else 1.
    if is_finite(dpi) and dpi>=200. and dpi<=1000.:
        density=maxf(density,dpi/160.)
    var short:=minf(extent.x,extent.y)/density
    var long:=maxf(extent.x,extent.y)/density
    var portrait:=extent.y>extent.x
    var aspect:=long/short
    if short<540. or long<880.:return PHONE
    # Some phone compositors publish a scale of one and no panel dimensions
    # (Godot then reports 96 dpi). Preserve the tall handset in both rotations.
    if (dpi<=0 or is_equal_approx(dpi,96.)) and density==1. and short<=1440. and aspect>=2.0 and aspect<=2.27:
        return PHONE
    if short>=960. and long>=1400.:return DESK
    var threshold:=810. if portrait else 640.
    if aspect>=2.04 and aspect<=2.27:threshold+=72.
    if previous==DESK:threshold-=42.
    elif previous==PHONE:threshold+=42.
    return DESK if short>=threshold else PHONE

static func screen(window:Window,override_mode:String=AUTO,previous:String="") -> String:
    var index:=window.current_screen
    if index<0 or index>=DisplayServer.get_screen_count():
        return choose(window.size,1.,96.,override_mode,previous)
    var pixels:=Vector2(DisplayServer.screen_get_size(index))
    if DisplayServer.get_name()=="headless":pixels=Vector2(window.size)
    return choose(pixels,DisplayServer.screen_get_scale(index),DisplayServer.screen_get_dpi(index),override_mode,previous)

# FVPROV1 2097 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI1YjZjYTAyODNhOTBmZjFiNTQxYmViZmM4MTQ0ZDY1NmY3YTdjMjc4NDhhYWRhZjhhZDA2YzA2NWVmNGQzMDhhIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Zvcm1fZmFjdG9yLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiODViNDczNzNjMzYyNmY4OGYxNTY1MDBmNjA2MzJlNmI1M2E2ZTU5OTkzYzdkM2YxZDlhODM2ODNmYjA3YzAwMDkxMjQ1ZWM3N2FlYTVmZTcxMzNkZGQ2NDM1ZjZlODg1ZjIyYjIzOTZlNGRhMTE1MjlkNmI4YmYxNDM3ZjkyMDYifV19XQ== FVPROV1-END

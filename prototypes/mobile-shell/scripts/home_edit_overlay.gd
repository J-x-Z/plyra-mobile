# SPDX-License-Identifier: GPL-3.0-only
extends Control
## Client-coordinate guides only. The Root owns selection and persistence.
var lines: Array=[]
var target:=PackedVector2Array()
var target_valid:=false
func _ready() -> void:
    mouse_filter=Control.MOUSE_FILTER_IGNORE
    clip_contents=true
func present(bounds: Rect2,next_lines: Array,next_target: PackedVector2Array,valid: bool) -> void:
    position=bounds.position;size=bounds.size
    lines=next_lines;target=next_target;target_valid=valid
    visible=true;queue_redraw()
func _draw() -> void:
    for line in lines:
        if line is Array and line.size()==2: draw_line(line[0],line[1],Color(.20,.45,.54,.18),1.0,true)
    if target.size()==4:
        var ink:=Color(.12,.63,.48,.85) if target_valid else Color(.85,.24,.31,.85)
        draw_colored_polygon(target,Color(ink,.12))
        var outline:=target.duplicate();outline.append(target[0])
        draw_polyline(outline,ink,2.0,true)

# FVPROV1 955 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI5ZTJmYWU4YTA4MDYwMWRiNDYyMzlhNzcxN2Y0NDgwN2FhMWZiNTJjZjM4NmQ0YTA1NmFjOTk2NWU1YTdkOWYxIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2hvbWVfZWRpdF9vdmVybGF5LmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiYmVhNWJkNDllZjY4YjEwMGYyNjJhNmRmNzg2YTljNzVlZjg2YWRjMDIxYzhiNDE0ZjA3YjJjYWMwNDEwNzY2ZjJmMjk5NDM2NjA0MDcwOTIyNGZiNWZmNjZlYzY3NTQ3ZDU2NWRjZWViODlmN2NmZjEwOTIzNmNiYjJkN2NhMDEifV19XQ== FVPROV1-END

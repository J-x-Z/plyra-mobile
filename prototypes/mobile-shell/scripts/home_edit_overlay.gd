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

# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Font-independent functional icons. The existing Button remains the only input
## target; this zero-minimum-size child never changes its parent's layout.

class Glyph extends Control:
	var kind := ""
	var owner_button: WeakRef

	func _draw() -> void:
		var button: Button = owner_button.get_ref() if owner_button != null else null
		if button == null or size.x <= 0.0 or size.y <= 0.0: return
		var color_name := "font_color"
		if button.disabled: color_name = "font_disabled_color"
		elif button.is_pressed(): color_name = "font_pressed_color"
		elif button.is_hovered(): color_name = "font_hover_color"
		var ink := button.get_theme_color(color_name)
		var side := minf(size.x, size.y) * 0.60
		var origin := (size - Vector2.ONE * side) * 0.5
		var unit := side / 24.0
		var stroke := maxf(1.0, side * 0.075)
		for path: PackedVector2Array in _paths():
			var points := PackedVector2Array()
			for point: Vector2 in path: points.append(origin + point * unit)
			draw_polyline(points, ink, stroke, true)
		if kind == "hide":
			for y in [7.0, 10.0]:
				for x in [7.0, 12.0, 17.0]:
					draw_rect(Rect2(origin + Vector2(x - 0.7, y - 0.7) * unit, Vector2.ONE * 1.4 * unit), ink)

	func _paths() -> Array[PackedVector2Array]:
		match kind:
			"shift":
				return [PackedVector2Array([Vector2(12, 3), Vector2(3, 12), Vector2(8, 12), Vector2(8, 21), Vector2(16, 21), Vector2(16, 12), Vector2(21, 12), Vector2(12, 3)])]
			"backspace":
				return [PackedVector2Array([Vector2(9, 5), Vector2(21, 5), Vector2(21, 19), Vector2(9, 19), Vector2(3, 12), Vector2(9, 5)]),
					PackedVector2Array([Vector2(11, 9), Vector2(17, 15)]), PackedVector2Array([Vector2(17, 9), Vector2(11, 15)])]
			"return":
				return [PackedVector2Array([Vector2(20, 5), Vector2(20, 13), Vector2(5, 13)]),
					PackedVector2Array([Vector2(9, 9), Vector2(5, 13), Vector2(9, 17)])]
			"hide":
				return [PackedVector2Array([Vector2(3, 4), Vector2(21, 4), Vector2(21, 14), Vector2(3, 14), Vector2(3, 4)]),
					PackedVector2Array([Vector2(8, 18), Vector2(12, 21), Vector2(16, 18)])]
			"send":
				return [PackedVector2Array([Vector2(3, 3), Vector2(21, 12), Vector2(3, 21), Vector2(7, 12), Vector2(3, 3)]),
					PackedVector2Array([Vector2(7, 12), Vector2(21, 12)])]
		return []

static func install(button: Button, kind: String) -> Control:
	if button == null or kind not in ["shift", "backspace", "return", "hide", "send"]: return null
	var glyph := Glyph.new()
	glyph.name = "FunctionKeyIcon"
	glyph.kind = kind
	glyph.owner_button = weakref(button)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.focus_mode = Control.FOCUS_NONE
	button.add_child(glyph)
	glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	button.draw.connect(glyph.queue_redraw)
	return glyph

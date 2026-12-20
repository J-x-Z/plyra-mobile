# SPDX-License-Identifier: GPL-3.0-only
extends Button
## A single native touch and accessibility target. Children only paint;
## the parent ScrollContainer can still take a vertical drag.
const Icons=preload("res://scripts/desktop_icons.gd")
const Metrics=preload("res://scripts/gui_metrics.gd")
const Styles=preload("res://scripts/mobile_theme.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
var heading: Label
var detail: Label
var badge: PanelContainer
var mark: TextureRect
var arrow: TextureRect
var tint: Color
var _app_mark:=""
var _palette: Array=[]

func setup(title: String,key: String,color: Color,dp: float,app: bool=false,disclose: bool=false,subhead: String="") -> void:
    tint=color
    _app_mark=key if app else ""
    clip_contents=true
    size_flags_horizontal=Control.SIZE_EXPAND_FILL
    Metrics.minimum(self,Vector2(0,58 if subhead.is_empty() else 68),dp)
    var margin:=MarginContainer.new()
    add_child(margin)
    margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    margin.mouse_filter=MOUSE_FILTER_IGNORE
    for side in ["left","right"]: Metrics.constant(margin,"margin_"+side,13,dp)
    var row:=HBoxContainer.new()
    margin.add_child(row)
    row.mouse_filter=MOUSE_FILTER_IGNORE
    Metrics.constant(row,"separation",12,dp)
    badge=PanelContainer.new()
    badge.mouse_filter=MOUSE_FILTER_IGNORE
    badge.size_flags_vertical=Control.SIZE_SHRINK_CENTER
    row.add_child(badge)
    Metrics.minimum(badge,Vector2.ONE*(38 if app else 32),dp)
    Metrics.stylebox(badge,"panel",Styles.flat(Color.TRANSPARENT if app else color,Tokens.CONTROL_RADIUS,0),dp)
    mark=_image(Icons.app(key) if app else Icons.symbol(key,80),38 if app else 20,dp)
    badge.add_child(mark)
    var column:=VBoxContainer.new()
    column.mouse_filter=MOUSE_FILTER_IGNORE
    column.size_flags_vertical=Control.SIZE_SHRINK_CENTER
    column.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    Metrics.constant(column,"separation",2,dp)
    row.add_child(column)
    heading=_label(16,dp)
    column.add_child(heading)
    detail=_label(13,dp)
    column.add_child(detail)
    set_copy(title,subhead)
    if disclose:
        arrow=_image(Icons.symbol("next",56),14,dp)
        row.add_child(arrow)
    set_palette(false,false,dp)

func _image(picture: Texture2D,width: float,dp: float) -> TextureRect:
    var view:=TextureRect.new()
    view.mouse_filter=MOUSE_FILTER_IGNORE
    view.texture=picture
    view.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    view.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    view.texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    view.size_flags_horizontal=Control.SIZE_SHRINK_CENTER
    view.size_flags_vertical=Control.SIZE_SHRINK_CENTER
    Metrics.minimum(view,Vector2.ONE*width,dp)
    return view

func _label(points: int,dp: float) -> Label:
    var label:=Label.new()
    # Bind the same font used by the shell before shaping detached captions.
    label.add_theme_font_override("font",Tokens.body_font())
    label.mouse_filter=MOUSE_FILTER_IGNORE
    label.clip_text=true
    label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    Metrics.font_size(label,"font_size",points,dp)
    return label

func set_copy(title: String,subhead: String="") -> void:
    heading.text=title
    detail.text=subhead
    detail.visible=not subhead.is_empty()
    accessibility_name=title
    accessibility_description=subhead

func set_palette(dark: bool,active: bool,dp: float,opaque: bool=false) -> void:
    var next: Array=[dark,active,dp,opaque]
    if next==_palette: return
    _palette=next
    var surface:=Color(1,1,1,.115 if dark else .52)
    if opaque: surface=Color("292b34") if dark else Color.WHITE
    if active: surface=Color("116ad9") if not dark else Color("195bb9")
    var ink:=Color.WHITE if active or dark else Color("14151c")
    if not _app_mark.is_empty() and mark.texture in [Icons.app(_app_mark),Icons.app(_app_mark,true)]:mark.texture=Icons.app(_app_mark,active or dark)
    heading.add_theme_color_override("font_color",ink)
    detail.add_theme_color_override("font_color",Color(ink,.83 if active else .68))
    if arrow!=null: arrow.self_modulate=Color(ink,.42)
    begin_bulk_theme_override()
    for state in ["normal","hover","pressed","disabled"]:
        var fill:=surface
        if state=="hover": fill=surface.lerp(Color(ink,.28),.19)
        if state=="pressed": fill=surface.lerp(Color(ink,.36),.37)
        var box:=Styles.flat(fill,Tokens.ROW_RADIUS,0)
        box.border_color=Color(1,1,1,.13 if dark else .42)
        box.set_border_width_all(1)
        Metrics.stylebox(self,state,box,dp)
    end_bulk_theme_override()

func set_trailing_action(action: Button,dp: float) -> void:
    var row:=get_child(0).get_child(0)
    Metrics.minimum(action,Vector2(44,44),dp)
    action.size_flags_vertical=Control.SIZE_SHRINK_CENTER
    action.mouse_filter=MOUSE_FILTER_STOP
    row.add_child(action)

# FVPROV1 4928 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJlNmNmY2FhNjE1ZGQ2OTdmMzNiMzdmMzJlNzhiM2RjZTAxMTIyZGM4NGUzZTdhZWFlZDE1MGQ0NTljZTllMzA0IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL21lbnVfY2VsbC5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImQwOTVmYmRkNmIxYzExNDViYTNjYmRkNDM3NDBmMDMwNjc3Y2VlNWM0YTZiZDdjOTFiZjNlN2Y0ZWEzYTc4MGIzNmRmMGE2YjJjNzQzMTI2NjRiZDU1OTAxNzYzYTg0MDJmZjkxNzI5ZGVkODI5OGMwZTNlOTVjMjRmODBhNTBhIn1dfV0= FVPROV1-END

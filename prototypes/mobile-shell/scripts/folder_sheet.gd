# SPDX-License-Identifier: GPL-3.0-only
extends Control
## In-place, width-aware disclosure. Only the shell resolves applications and
## persists layout edits. The sheet holds no commands or filesystem paths.
const Icons=preload("res://scripts/desktop_icons.gd")
const FontSet=preload("res://scripts/start_visual_tokens.gd")
const Local=preload("res://scripts/localization.gd")
const Acrylic=preload("res://scripts/ui_acrylic.gd")
const Motion=preload("res://scripts/phone_motion.gd")
signal opened(key:String,rect:Rect2)
signal edited(op:String,value:String)
signal dismissed
var anchor:=""
var title:=LineEdit.new()
var header:=HBoxContainer.new()
var panel:=PanelContainer.new()
var stack:=VBoxContainer.new()
var scroll:=ScrollContainer.new()
var grid:=GridContainer.new()
var footer:=HBoxContainer.new()
var _edit:=Button.new()
var _close:=Button.new()
var _prev:=Button.new()
var _next:=Button.new()
var _extract:=Button.new()
var _remove:=Button.new()
var _motion:Tween
var _selected:=""
var _label:=""
var _editing:=false
var _dp:=1.
var _hit_outside:=false
var _source:Rect2
var _area:Rect2
var _dark:=true

func _init() -> void:
    name="LiveFolder"
    hide()
    mouse_filter=MOUSE_FILTER_STOP
    add_child(panel)
    panel.add_child(stack)
    stack.add_child(header)
    header.add_child(title)
    title.size_flags_horizontal=SIZE_EXPAND_FILL
    title.name="FolderName"
    title.clear_button_enabled=false
    title.max_length=36
    title.select_all_on_focus=true
    title.accessibility_name="文件夹名称"
    title.placeholder_text="文件夹名称"
    title.add_theme_font_override("font",FontSet.heading_font())
    title.add_theme_stylebox_override("normal",StyleBoxEmpty.new())
    title.text_submitted.connect(func(_s):title.release_focus();_save_title())
    header.add_child(_edit)
    _edit.pressed.connect(func():
        if _editing:_save_title()
        _set_edit(not _editing))
    header.add_child(_close)
    _close.pressed.connect(dismiss)
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
    scroll.follow_focus=true
    scroll.size_flags_vertical=SIZE_EXPAND_FILL
    stack.add_child(scroll)
    scroll.add_child(grid)
    grid.size_flags_horizontal=SIZE_EXPAND_FILL
    stack.add_child(footer)
    for b:Button in [_prev,_next,_extract,_remove]:footer.add_child(b)
    _prev.pressed.connect(func():edited.emit("earlier",_selected))
    _next.pressed.connect(func():edited.emit("later",_selected))
    _extract.pressed.connect(func():edited.emit("extract",_selected))
    _remove.pressed.connect(func():edited.emit("dissolve",""))
    footer.hide()

func _action(b:Button,caption:String,mark:String,with_label:=false) -> void:
    b.icon=Icons.symbol(mark,roundi(19*_dp))
    b.text=caption if with_label else ""
    b.accessibility_name=caption
    b.tooltip_text=caption
    b.custom_minimum_size=Vector2.ONE*roundf(_dp*42.)
    b.mouse_default_cursor_shape=CURSOR_POINTING_HAND
    b.add_theme_font_size_override("font_size",roundi(14*_dp))
    b.flat=true

func _save_title() -> void:
    if not visible or not _editing:return
    var text:=title.text.strip_edges()
    if text.is_empty() or text==_label:
        title.text=_label
        return
    edited.emit("rename",text)

func _set_edit(editing:bool) -> void:
    _editing=editing
    title.editable=editing
    title.focus_mode=FOCUS_ALL if editing else FOCUS_NONE
    title.mouse_filter=MOUSE_FILTER_STOP if editing else MOUSE_FILTER_IGNORE
    footer.visible=editing
    _action(_edit,"完成" if editing else "编辑","check" if editing else "edit")
    if editing:
        title.grab_focus()
        title.select_all()
    elif title.has_focus():title.release_focus()
    _arrange()
    _select(_selected)

func _select(key:String) -> void:
    var i:=0
    var selected:=-1
    for b:Button in grid.get_children():
        var on:bool=b.get_meta("member")==key
        if on:selected=i
        b.set_pressed_no_signal(on and _editing)
        i+=1
    _selected=key
    _prev.disabled=selected<1
    _next.disabled=selected<0 or selected+1>=i
    _extract.disabled=selected<0

func _member_pressed(b:Button) -> void:
    if not visible or not is_instance_valid(b) or b.get_parent()!=grid:return
    var key:String=b.get_meta("member")
    if _editing:_select(key)
    else:opened.emit(key,b.get_global_rect())

func present(key:String,label:String,items:Array,origin:Rect2,area:Rect2,dp:float,prefs:Dictionary,selected:="") -> void:
    if items.is_empty() or not area.has_area():return
    var updating:=visible
    if _motion!=null and _motion.is_valid():_motion.kill()
    anchor=key
    _label=label
    _source=origin
    _area=area
    _dp=dp
    _dark=prefs.dark
    title.text=label
    title.virtual_keyboard_enabled=prefs.keyboard_mode=="system"
    title.add_theme_font_size_override("font_size",roundi(21*dp))
    _action(_close,"收起","up")
    _action(_prev,"向前移动","back")
    _action(_next,"向后移动","next")
    _action(_extract,"移出文件夹","export",area.size.x>450*dp)
    _action(_remove,"解散文件夹","library",area.size.x>510*dp)
    for child in grid.get_children():
        grid.remove_child(child)
        child.queue_free()
    var matte:=StyleBoxFlat.new()
    matte.bg_color=Color(.04,.055,.08,.34) if _dark else Color(1.,1.,1.,.33)
    matte.set_corner_radius_all(roundi(6*dp))
    matte.border_color=Color(.68,.80,.88,.28)
    matte.set_border_width_all(maxi(1,roundi(dp)))
    matte.set_content_margin_all(roundf(13*dp))
    matte.shadow_size=roundi(16*dp)
    matte.shadow_color=Color(0.,0.,.03,.30)
    panel.add_theme_stylebox_override("panel",matte)
    Acrylic.install(panel,_dark,prefs.reduce_transparency,6*dp,dp)
    for dim in ["h_separation","v_separation"]:grid.add_theme_constant_override(dim,roundi(4*dp))
    for entry in items:
        var b:=Button.new()
        b.toggle_mode=true
        b.set_meta("member",entry.key)
        b.clip_text=true
        b.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        b.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
        b.text=entry.title
        b.accessibility_name=b.text
        b.tooltip_text=b.text
        b.icon=entry.icon
        b.expand_icon=true
        b.add_theme_constant_override("icon_max_width",roundi(45*dp))
        b.add_theme_font_size_override("font_size",roundi(14*dp))
        b.vertical_icon_alignment=VERTICAL_ALIGNMENT_CENTER
        b.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        b.vertical_icon_alignment=VERTICAL_ALIGNMENT_TOP
        b.mouse_default_cursor_shape=CURSOR_POINTING_HAND
        b.custom_minimum_size=Vector2(0,roundf(dp*98))
        b.size_flags_horizontal=SIZE_EXPAND_FILL
        for state in ["normal","hover","pressed","hover_pressed"]:
            var tile:=StyleBoxFlat.new()
            tile.set_corner_radius_all(roundi(4*dp))
            tile.bg_color=Color(Color.WHITE if _dark else Color.BLACK,.09 if state=="normal" else (.16 if state=="hover" else .27))
            tile.set_content_margin_all(roundf(9*dp))
            b.add_theme_stylebox_override(state,tile)
        b.pressed.connect(_member_pressed.bind(b))
        grid.add_child(b)
    _selected=selected if selected!="" else items.front().key
    if not updating:
        _editing=false
        scroll.scroll_vertical=0
    show()
    _set_edit(_editing)
    if not updating and not prefs.reduce_motion:
        _motion=create_tween().set_parallel(true).set_speed_scale(Motion.speed(prefs))
        _motion.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
        var place:=panel.position
        var lift:=clampf(origin.get_center().y-panel.get_rect().get_center().y,-24*dp,24*dp)
        _motion.tween_property(panel,"position",place,.21).from(place+Vector2(0,lift))
        _motion.tween_property(panel,"modulate:a",1.,.16).from(.05)
    else:panel.modulate.a=1.

func fit(area:Rect2,origin:Rect2) -> void:
    if not visible or _area==area and _source==origin:return
    _area=area
    _source=origin
    if _motion!=null:_motion.kill()
    panel.modulate.a=1.
    _arrange()

func _arrange() -> void:
    var w:=minf(_area.size.x-16*_dp,clampf(grid.get_child_count(),3,6)*113*_dp+32*_dp)
    grid.columns=clampi(floori((w/_dp-26)/101),1,6)
    var rows:=ceili(float(grid.get_child_count())/grid.columns)
    var h:=minf((78+102*rows+(46 if _editing else 0))*_dp,_area.size.y-12*_dp)
    panel.size=Vector2(w,h).max(Vector2.ONE)
    var y:=_source.end.y+4*_dp
    if y+h>_area.end.y-4*_dp:y=_source.position.y-h-4*_dp
    var x:=_source.get_center().x-panel.size.x*.5
    var pt:=Vector2(x,y).min(_area.end-panel.size-Vector2.ONE*5*_dp).max(_area.position+Vector2.ONE*5*_dp)
    panel.position=pt.round()
    _close.icon=Icons.symbol("up" if y>_source.position.y else "down",roundi(19*_dp))

func _gui_input(event:InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index!=MOUSE_BUTTON_LEFT:return
    if event is InputEventMouseButton or event is InputEventScreenTouch:
        if event.pressed:_hit_outside=not panel.get_rect().has_point(event.position)
        elif _hit_outside and not panel.get_rect().has_point(event.position):dismiss()
        accept_event()

func dismiss(save:=true) -> void:
    if not visible:return
    if save:_save_title()
    if title.has_focus():title.release_focus()
    _hit_outside=false
    anchor=""
    _editing=false
    hide()
    dismissed.emit()

# FVPROV1 9470 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkZWVkNDNhNDQwZWNjZjdmNTg4OWI1NGRiZTllMzFhOTU4ZjQ1NjIzYzViZjlhODg3YTFlNzNjMmFiZDNjNTY0IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2ZvbGRlcl9zaGVldC5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjA0NjZkY2Y1M2MwOGVkOTYyN2NiMWU1ZjA4ZDU3MzYyYTg4YzU1NzdiYjA5YzkyZjJkZmZlM2UyOGJkMDU4NDIwOGI4ODViNmYyOWNmYWY1NTA2ZWVlNTM3YWNhZWZhZTI3NjJiMzdjYzczOTk2YjIyNzM5ZjliZjg2YTNmMTBjIn1dfV0= FVPROV1-END

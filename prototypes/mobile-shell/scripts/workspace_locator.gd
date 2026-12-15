# SPDX-License-Identifier: GPL-3.0-only
extends Button
## A compact map of the free canvas. The window order is stable when dragging.
## No thumbnails, second session or surrogate input targets.
const Session=preload("res://scripts/session_model.gd")
const Local=preload("res://scripts/localization.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
var _model:Session
var _dp:=1.0
var _ink:=Color.WHITE
var _shell:StyleBoxFlat
var _plate:StyleBoxFlat
var _frame:StyleBoxFlat

func _init() -> void:
    name="LocateWorkspaceWindow"
    visible=false
    focus_mode=Control.FOCUS_NONE
    mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    for state in ["normal","hover","focus","pressed","disabled"]:
        add_theme_stylebox_override(state,StyleBoxEmpty.new())
    _shell=StyleBoxFlat.new()
    _plate=StyleBoxFlat.new()
    _frame=StyleBoxFlat.new()
    _frame.draw_center=false
    _frame.border_color=Color(_ink,.9)
    resized.connect(queue_redraw)

func attach(label:Label,model:Session) -> void:
    _model=model
    label.add_child(self)
    label.get_parent_control().sort_children.connect(_resize)
    label.resized.connect(_resize)
    _resize()

func _resize() -> void:
    var label:=get_parent_control()
    var row:=label.get_parent_control()
    var space:Vector2=label.size
    size=Vector2(minf(space.x,130*_dp),space.y)
    # Center on the screen while keeping both side controls hit-testable.
    var x:=clampf((row.size.x-size.x)*.5-label.position.x,0.0,maxf(0,space.x-size.x))
    position=Vector2(roundf(x),0)

func refresh(dp:float) -> void:
    if _dp!=dp:
        _dp=dp
        _resize()
    refresh_position()
    if visible:_refresh_accessibility()

func _refresh_accessibility() -> void:
    var ids:=_model.windows.keys()
    var label:=Local.text("定位下一个窗口") if ids.size()>1 else Local.text("找回窗口")
    accessibility_name=label+" · "+str(ids.find(_model.focused)+1)+" / "+str(ids.size())
    tooltip_text=label

func refresh_position() -> void:
    var show_map:=_model.mode==Session.TILING and _model.windows.has(_model.focused)
    if show_map and _model.windows.size()==1:
        # An empty canvas must still offer a route back to the last window.
        var delta:Vector2=(_model.windows[_model.focused].position-_model.camera_offset).abs()
        var limit:=_model.display_area().size*.6
        show_map=delta.x>limit.x or delta.y>limit.y
    if visible!=show_map:
        visible=show_map
        get_parent_control().self_modulate.a=0 if visible else 1
        if visible:_refresh_accessibility()
    if visible:queue_redraw()

func _draw() -> void:
    if _model==null or _model.windows.is_empty() or not _model.windows.has(_model.focused):return
    var pixels:=roundi(maxf(9.0,13.0*_dp))
    var font:=Tokens.emphasis_font()
    var ids:=_model.windows.keys()
    var text_value:=str(ids.find(_model.focused)+1)+" / "+str(ids.size())
    var text_width:=ceilf(font.get_string_size(text_value,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x)
    var room:=size.x/_dp
    var map_width:=clampf(room-text_width/_dp-44.0,0,60)
    if map_width<26:map_width=0
    var arrow:=16.0 if room>=text_width/_dp+26 else 0.0
    var width:=minf(size.x,text_width+(map_width+arrow+18)*_dp)
    var mid:Vector2=(size*.5).round()
    var box:=Rect2(mid-Vector2(width,28*_dp)*.5,Vector2(width,28*_dp))
    _shell.bg_color=Color(.03,.045,.10,.49 if is_pressed() else .30)
    _shell.set_corner_radius_all(roundi(Tokens.ROW_RADIUS*_dp))
    draw_style_box(_shell,box)
    if map_width>0:
        _map(Rect2(box.position+Vector2(9,4)*_dp,Vector2(map_width-6,20)*_dp))
    var area:=box.size.x-(map_width+arrow)*_dp
    var start:=(box.position.x+map_width*_dp+(area-text_width)*.5)
    if text_width<=area:
        var baseline:float=mid.y+(font.get_ascent(pixels)-font.get_descent(pixels))*.5
        draw_string(font,Vector2(start,baseline).round(),text_value,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels,_ink)
    if arrow>0 or text_width>area:
        var center:=Vector2(box.end.x-12*_dp if arrow>0 else mid.x,mid.y)
        draw_polyline(PackedVector2Array([center+Vector2(-2,-4)*_dp,center+Vector2(2,0)*_dp,center+Vector2(-2,4)*_dp]),_ink,1.65*_dp,true)

func _map(panel:Rect2) -> void:
    var display:=_model.display_area().size.max(Vector2.ONE)
    var viewport:=Rect2(_model.camera_offset-display*.5,display)
    var bounds:=viewport
    for win in _model.windows.values():
        var extent:Vector2=display*Session.DEFAULT_EXTENT if win.size==Vector2.ZERO else win.size.min(display)
        bounds=bounds.merge(Rect2(win.position-extent*.5,extent))
    var scale_to_fit:=panel.size/bounds.size
    var factor:=minf(scale_to_fit.x,scale_to_fit.y)
    var origin:=panel.get_center()-bounds.get_center()*factor
    _plate.set_corner_radius_all(roundi(2.2*_dp))
    for win in _model.windows.values():
        var extent:Vector2=display*Session.DEFAULT_EXTENT if win.size==Vector2.ZERO else win.size.min(display)
        extent=(extent*factor-Vector2.ONE*1.45*_dp).max(Vector2.ONE*2*_dp)
        _plate.bg_color=Color(_ink,.96 if win.id==_model.focused else .47)
        draw_style_box(_plate,Rect2(origin+win.position*factor-extent*.5,extent))
    var camera:=Rect2(origin+viewport.position*factor,display*factor)
    _frame.set_corner_radius_all(roundi(3*_dp))
    _frame.set_border_width_all(maxi(1,roundi(_dp)))
    draw_style_box(_frame,camera.grow(.5*_dp))

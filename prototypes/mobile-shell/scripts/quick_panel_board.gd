# SPDX-License-Identifier: GPL-3.0-only
extends Control
## A bounded, local reorder surface. The screen-space grab survives scroll and
## layout updates. Native scrolling wins before a hold, including on a phone.
const Metrics=preload("res://scripts/gui_metrics.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Style=preload("res://scripts/mobile_theme.gd")
const Motion=preload("res://scripts/phone_motion.gd")
const Local=preload("res://scripts/localization.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Facet=preload("res://scripts/phone_facet.gd")
signal rearranged(keys:Array)
signal picked(key:String)
var _rows:=false
var _add:=false
var _unit:=1.0
var _pitch:=0.0
var _quiet:=false
var _speed:=1.0
var _night:=true
var _scroll:ScrollContainer
var _cols:=4
var _keys:Array=[]
var _buttons:Dictionary={}
var _gesture:Dictionary={}
var _flight:Dictionary={}
var _tween:Tween
var _ghost:=StyleBoxFlat.new()
var _plates:Dictionary={}
var _accent:=Facet.COOL

func _init() -> void:
    set_process(false)
    mouse_filter=MOUSE_FILTER_PASS
    resized.connect(_resize)
    visibility_changed.connect(func():
        if not is_visible_in_tree():cancel())

func setup(keys:Array,entries:Dictionary,kind:String,unit:float,night:bool,quiet:bool,scroller:ScrollContainer,speed:=1.0) -> void:
    _rows=kind=="groups"
    _add=kind=="available"
    _scroll=scroller
    _unit=unit
    _night=night
    _accent=Facet.COOL if night else Facet.DAY
    _quiet=quiet
    _speed=speed
    _pitch=(53 if _rows else 76)*unit
    _plates.clear()
    _ghost=Style.flat(Color(_accent,.095),roundi(5*unit),0)
    _ghost.set_border_width_all(maxi(1,roundi(unit)))
    _ghost.border_color=Color(_accent,.5)
    sync_keys(keys,entries,kind)

# Keep unchanged buttons in their original focus and accessibility tree.
# The board only lives for this draft. Finish always retires the whole board.
func sync_keys(keys:Array,entries:Dictionary,kind:String) -> void:
    cancel()
    if _keys==keys:return
    for old:String in _buttons.keys():
        if old in keys:continue
        var retired:Button=_buttons[old]
        _buttons.erase(old)
        retired.pressed.disconnect(_tap.bind(old))
        retired.gui_input.disconnect(_key.bind(old))
        remove_child(retired)
        retired.queue_free()
    _keys=keys.duplicate()
    custom_minimum_size.y=_pitch*ceilf(float(keys.size())/(1 if _rows else _cols))
    for key:String in keys:
        if _buttons.has(key):continue
        var b:=Button.new()
        _buttons[key]=b
        b.begin_bulk_theme_override()
        b.name="Move_"+kind+"_"+key
        var label:String=entries[key][0]
        b.accessibility_name=label
        b.accessibility_description="按住拖动排序" if _rows else ("添加到快捷面板" if _add else "轻点移除，按住排序")
        b.tooltip_text=label
        b.mouse_filter=MOUSE_FILTER_IGNORE
        b.clip_text=true
        b.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        b.icon=Icons.symbol(entries[key][1],roundi((21 if _rows else 24)*_unit))
        b.icon_alignment=HORIZONTAL_ALIGNMENT_LEFT if _rows else HORIZONTAL_ALIGNMENT_CENTER
        b.vertical_icon_alignment=VERTICAL_ALIGNMENT_CENTER if _rows else VERTICAL_ALIGNMENT_TOP
        b.alignment=HORIZONTAL_ALIGNMENT_LEFT if _rows else HORIZONTAL_ALIGNMENT_CENTER
        b.add_theme_constant_override("h_separation",roundi(12*_unit))
        b.add_theme_constant_override("v_separation",roundi(6*_unit))
        Metrics.font_size(b,"font_size",15 if _rows else 12,_unit)
        b.pressed.connect(_tap.bind(key))
        b.gui_input.connect(_key.bind(key))
        var mark:=TextureRect.new()
        mark.name="Handle"
        mark.texture=Icons.symbol("grip" if _rows else ("add" if _add else "minus"),roundi((21 if _rows else 14)*_unit))
        mark.self_modulate=Color.WHITE if _night else Color("292934")
        mark.mouse_filter=MOUSE_FILTER_IGNORE
        mark.stretch_mode=TextureRect.STRETCH_KEEP_CENTERED
        b.add_child(mark)
        mark.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
        mark.offset_left=(-35 if _rows else -21)*_unit
        mark.offset_right=(-14 if _rows else -7)*_unit
        mark.offset_top=(13 if _rows else 6)*_unit
        mark.offset_bottom=(34 if _rows else 20)*_unit
        b.end_bulk_theme_override()
        _paint(b,false)
        add_child(b)
        b.text=label
    _sync_order()
    _resize()

# Keyboard traversal follows the visible order after drag, reset or re-add.
func _sync_order() -> void:
    for i in _keys.size():
        var button:Button=_buttons[_keys[i]]
        if button.get_index()!=i:move_child(button,i)

func _plate(held:bool) -> StyleBoxFlat:
    if _plates.has(held):return _plates[held]
    var ink:=Color("fafafc") if _night else Color("0d0e13")
    var color:=Color("252a2b") if _night else Color("f5f6f2")
    if held:color=Color("2d4943") if _night else Color("d0e7de")
    var plate:=Style.flat(color,roundi(_unit*5),0)
    plate.set_border_width_all(maxi(1,roundi(_unit)))
    plate.border_color=Color(_accent,.85) if held else Color(ink,.09)
    if _rows:
        plate.content_margin_left=_unit*15
        plate.content_margin_right=_unit*41
    else:
        plate.content_margin_top=12*_unit
        plate.content_margin_bottom=7*_unit
    if held:
        plate.shadow_size=roundi(16*_unit)
        plate.shadow_color=Color(.03,.13,.105,.33)
    _plates[held]=plate
    return plate

func _paint(b:Button,held:bool) -> void:
    var plate:=_plate(held)
    var ink:=Color("fafafc") if _night else Color("0d0e13")
    b.begin_bulk_theme_override()
    for state in ["normal","hover","pressed"]:b.add_theme_stylebox_override(state,plate)
    for state in ["font_color","icon_normal_color","icon_focus_color","font_focus_color"]:b.add_theme_color_override(state,ink)
    b.end_bulk_theme_override()

func _slot(i:int) -> Rect2:
    var w:=size.x/_cols
    var p:=Vector2((i%_cols)*w,floorf(float(i)/_cols)*_pitch)
    return Rect2(p,Vector2(w,_pitch)).grow(-3*_unit)

func _resize() -> void:
    if _pitch<=0 or size.x<=0:return
    var count:=1 if _rows else (3 if size.x<278*_unit else 4)
    if _cols!=count:
        _cols=count
        custom_minimum_size.y=_pitch*ceilf(float(_keys.size())/count)
    if not _gesture.is_empty():cancel()
    _place(false)

func _index(where:Vector2) -> int:
    var c:=clampi(floori(where.x/maxf(1.0,size.x)*_cols),0,_cols-1)
    return clampi(floori(where.y/_pitch)*_cols+c,0,_keys.size()-1)

func _place(animate:bool=true) -> void:
    if _tween!=null and _tween.is_valid():_tween.kill()
    _flight.clear()
    var moving:=str(_gesture.get("key","")) if _gesture.get("held",false) else ""
    for i in _keys.size():
        var key:String=_keys[i]
        if key==moving:continue
        var b:Control=_buttons[key]
        var target:=_slot(i)
        b.size=target.size
        b.pivot_offset=target.size*.5
        if _quiet or not animate or b.position.distance_to(target.position)<.5:
            b.position=target.position
            b.scale=Vector2.ONE
        else:_flight[key]=[b.position,target.position,b.scale]
    if not _flight.is_empty():
        _tween=create_tween().set_speed_scale(_speed)
        _tween.tween_method(_slide,0.0,1.0,.25)
    queue_redraw()

func _slide(t:float) -> void:
    var amount:=Motion.response(t)
    for key:String in _flight:
        var b:Control=_buttons[key]
        var pair:Array=_flight[key]
        b.position=pair[0].lerp(pair[1],amount)
        b.scale=pair[2].lerp(Vector2.ONE,amount)

func _draw() -> void:
    if _gesture.get("held",false):draw_style_box(_ghost,_slot(_keys.find(_gesture.key)))

func _tap(key:String) -> void:
    if _rows or not is_visible_in_tree() or not _keys.has(key):return
    picked.emit(key)

func _key(event:InputEvent,key:String) -> void:
    if _add or not is_visible_in_tree() or key not in _keys or not event is InputEventKey or not event.pressed or not event.alt_pressed:return
    var step:int={KEY_UP:-_cols,KEY_DOWN:_cols,KEY_LEFT:-1,KEY_RIGHT:1}.get(event.keycode,0)
    if not step:return
    accept_event()
    var to:=clampi(_keys.find(key)+step,0,_keys.size()-1)
    _keys.erase(key)
    _keys.insert(to,key)
    _sync_order()
    _place()
    rearranged.emit(_keys.duplicate())

func _gui_input(event:InputEvent) -> void:
    if event.get_meta("plyra_gui_retirement",false) or (event is InputEventMouseButton and event.canceled):
        cancel()
        return
    if not is_visible_in_tree() or _keys.is_empty():return
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        if event.pressed:
            cancel()
            var key:String=_keys[_index(event.position)]
            var b:Control=_buttons[key]
            if not b.get_rect().has_point(event.position):return
            var global:Vector2=get_global_transform()*event.position
            _gesture={"start":global,"point":global,"grab":event.position-b.position,"key":key,"when":Time.get_ticks_msec(),"held":false,"keys":_keys.duplicate()}
            set_process(true)
            if _rows and event.position.x>size.x-50*_unit:
                _lift()
                accept_event()
        elif not _gesture.is_empty():
            var drag:=_gesture.duplicate()
            var at:Vector2=get_global_transform()*event.position
            if drag.held:
                _move(at)
                _finish(false)
                _sync_order()
                accept_event()
                rearranged.emit(_keys.duplicate())
            else:
                _finish(false)
                if at.distance_to(drag.start)<=9*_unit and Time.get_ticks_msec()-drag.when<440:_tap(drag.key)
    elif event is InputEventMouseMotion and not _gesture.is_empty():
        var global:Vector2=get_global_transform()*event.position
        if _gesture.held:
            _move(global)
            accept_event()
        elif global.distance_to(_gesture.start)>9*_unit:cancel()

func _lift() -> void:
    _gesture.held=true
    var b:Button=_buttons[_gesture.key]
    b.z_index=4
    _paint(b,true)
    if not _quiet:b.scale=Vector2.ONE*1.045
    _place()
    _move(_gesture.point)

func _move(at:Vector2) -> void:
    _gesture.point=at
    var local:=get_global_transform().affine_inverse()*at
    var b:Button=_buttons[_gesture.key]
    b.position=(local-_gesture.grab).clamp(Vector2.ZERO,(size-b.size).max(Vector2.ZERO))
    var slot:=_index(b.get_rect().get_center())
    if _keys[slot]==_gesture.key:return
    _keys.erase(_gesture.key)
    _keys.insert(slot,_gesture.key)
    _place()

func _process(delta:float) -> void:
    if _gesture.is_empty():return
    if not _gesture.held:
        if not _add and Time.get_ticks_msec()-_gesture.when>=265:_lift()
        return
    var bounds:=_scroll.get_global_rect()
    var edge:=minf(40*_unit,bounds.size.y*.18)
    var y:float=_gesture.point.y
    var dy:=maxf(0,y-bounds.end.y+edge)-maxf(0,bounds.position.y+edge-y)
    if absf(dy)>0:
        _scroll.scroll_vertical+=roundi(clampf(dy/edge,-1,1)*delta*330*_unit)
        _move(_gesture.point)

func _finish(restore:bool) -> void:
    set_process(false)
    if _gesture.is_empty():return
    var key:String=_gesture.key
    if restore:_keys=_gesture.keys
    var held:bool=_gesture.held
    _gesture.clear()
    if held:
        var b:Button=_buttons[key]
        b.z_index=0
        _paint(b,false)
        _place()

func cancel() -> void:
    _finish(true)

# FVPROV1 11486 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI1Y2FiMDVmMDY4MDkxYjY1NmFhNjY4MzE1MDRhNjNkNDVhZjNiMWQ2ODVmMDQzZTIyNTI1NTgwYmU0NGRjNmNkIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3F1aWNrX3BhbmVsX2JvYXJkLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiNTUyNWEzY2U5MzFiNWE2YmY1YjU3YjQ5MjdlZDZkYzE3ODdjZmRlOGMxODU0MGRiNDlkNWFiZGZiOTA1ZGUwMTAwZTg5ODM4ZDhjMzkzNmJlY2JiOTczNzJhYzEzOWNkOTlhY2I5YzAzMGQ1ZDY2NTc3ZjA1MjEwODdiZWZjMDkifV19XQ== FVPROV1-END

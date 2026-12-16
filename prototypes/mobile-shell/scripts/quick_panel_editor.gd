# SPDX-License-Identifier: GPL-3.0-only
extends VBoxContainer
## A draft has no command authority. Done is the only outward write.
const Layout=preload("res://scripts/quick_panel_layout.gd")
const Board=preload("res://scripts/quick_panel_board.gd")
const Light=preload("res://scripts/phone_feedback.gd")
const Metrics=preload("res://scripts/gui_metrics.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Local=preload("res://scripts/localization.gd")
const Motion=preload("res://scripts/phone_motion.gd")
const Facet=preload("res://scripts/phone_facet.gd")
signal applied(layout:Dictionary)
signal canceled
var _toolbar:=HBoxContainer.new()
var _scroll:=ScrollContainer.new()
var _list:=VBoxContainer.new()
var _info:=Label.new()
var _draft:Dictionary={}
var _boards:Dictionary={}
var _unit:=1.0
var _night:=true
var _quiet:=false
var _speed:=1.0
var _motion:Tween
var _generation:=0
var _next_section:=0
var _started_frame:=-1

func _init() -> void:
    name="QuickPanelEditor"
    set_process(false)
    size_flags_vertical=SIZE_EXPAND_FILL
    _scroll.name="PanelEditorScroll"
    _scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER
    _scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    _scroll.size_flags_vertical=SIZE_EXPAND_FILL
    _scroll.follow_focus=true
    _list.size_flags_horizontal=SIZE_EXPAND_FILL
    add_child(_toolbar)
    add_child(_info)
    add_child(_scroll)
    _scroll.add_child(_list)
    hide()

func _clear(parent:Node) -> void:
    for child in parent.get_children():
        parent.remove_child(child)
        child.queue_free()

func _button(key:String,caption:String,action:Callable) -> void:
    var button:=Button.new()
    button.name=key
    button.flat=true
    button.size_flags_horizontal=SIZE_EXPAND_FILL
    button.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    Metrics.minimum(button,Vector2(0,46),_unit)
    Metrics.font_size(button,"font_size",16,_unit)
    if key=="ApplyLayout":
        button.add_theme_font_override("font",Tokens.emphasis_font())
        button.add_theme_color_override("font_color",Facet.COOL if _night else Facet.DAY)
    _toolbar.add_child(button)
    button.text=caption
    Light.attach(button,4*_unit,_quiet)
    button.pressed.connect(func():
        if button.get_parent()==_toolbar and button.is_visible_in_tree():action.call())

func begin(layout:Dictionary,unit:float,night:bool,quiet:bool,speed:=1.0) -> void:
    _unit=unit
    _night=night
    _quiet=quiet
    _speed=speed
    if visible:finish()
    _draft=layout.duplicate(true)
    _clear(_toolbar)
    _button("CancelLayout","取消",canceled.emit)
    _button("ResetLayout","重置",_reset)
    _button("ApplyLayout","完成",_commit)
    Metrics.constant(self,"separation",6,unit)
    Metrics.constant(_list,"separation",5,unit)
    Metrics.font_size(_info,"font_size",13,unit)
    _info.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    _info.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    _info.modulate.a=.83
    _info.text="按住拖动排序，轻点增减按钮"
    show()
    _rebuild(false,not _quiet)
    if not _quiet:
        _arrive(0.)
        _motion=create_tween().set_speed_scale(speed)
        _motion.tween_method(_arrive,0.0,1.0,.3)

func _arrive(t:float) -> void:
    _list.pivot_offset=Vector2(_list.size.x*.68,0)
    _list.scale=Vector2.ONE*(.92+.08*Motion.response(t))
    modulate.a=smoothstep(.0,.6,t)

func finish() -> void:
    _next_section=0
    set_process(false)
    _generation+=1
    if _motion!=null and _motion.is_valid():_motion.kill()
    _motion=null
    hide()
    _list.scale=Vector2.ONE
    modulate.a=1.0
    _draft.clear()
    _boards.clear()
    _clear(_list)
    _clear(_toolbar)

func _commit() -> void:
    if not is_visible_in_tree() or not Layout.valid(_draft):return
    applied.emit(_draft.duplicate(true))

func _reset() -> void:
    _draft=Layout.FACTORY.duplicate(true)
    _info.text="按住拖动排序，轻点增减按钮"
    _rebuild(false)

func _pick(key:String,adding:bool) -> void:
    if not is_visible_in_tree() or not Layout.BUTTONS.has(key):return
    var values:Array=_draft.buttons
    if adding and key not in values:values.append(key)
    elif not adding and values.has(key):
        if values.size()==1:
            _info.text="请至少保留一个快捷按钮"
            return
        values.erase(key)
    else:return
    _info.text="按住拖动排序，轻点增减按钮"
    _rebuild(true)

func _board(key:String,caption:String,keys:Array) -> void:
    var entries:=Layout.GROUPS if key=="groups" else Layout.BUTTONS
    if _boards.has(key):
        var row:Dictionary=_boards[key]
        row.board.sync_keys(keys,entries,key)
        row.label.visible=not keys.is_empty()
        row.board.visible=row.label.visible
        return
    if keys.is_empty():return
    var label:=Label.new()
    label.text=caption
    label.add_theme_font_override("font",Tokens.emphasis_font())
    label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    Metrics.minimum(label,Vector2(0,34),_unit)
    Metrics.font_size(label,"font_size",15,_unit)
    _list.add_child(label)
    var board:=Board.new()
    board.name="Arrange_"+key
    _boards[key]={"label":label,"board":board}
    _list.add_child(board)
    board.setup(keys,entries,key,_unit,_night,_quiet,_scroll,_speed)
    if key!="available":board.rearranged.connect(func(order:Array):_draft[key]=order)
    if key!="groups":board.picked.connect(_pick.bind(key=="available"))

func _available_buttons() -> void:
    var available:=Layout.BUTTONS.keys()
    for key in _draft.buttons:available.erase(key)
    _board("available","可用按钮",available)

# Keep the first contact bounded. The full draft is valid immediately.
# Append complete sections below it during the entrance, never partial orders.
func _rebuild(retain:bool,stagger:=false) -> void:
    _generation+=1
    var old:=_scroll.scroll_vertical if retain else 0
    _next_section=1 if stagger else 0
    _started_frame=Engine.get_process_frames()
    set_process(stagger)
    _board("groups","面板顺序",_draft.groups)
    if not stagger:
        _board("buttons","快捷按钮",_draft.buttons)
        _available_buttons()
    _restore.call_deferred(old,_generation)

func _process(_delta:float) -> void:
    if not visible or _next_section==0 or Engine.get_process_frames()==_started_frame:return
    if _next_section==1:
        _next_section=2
        _board("buttons","快捷按钮",_draft.buttons)
    else:
        _next_section=0
        set_process(false)
        _available_buttons()

func _restore(position_y:int,generation:int) -> void:
    if generation==_generation and visible:_scroll.scroll_vertical=position_y

# FVPROV1 6732 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkZmRmYzVhNWE0OWU0OWMwYTU4NGUwYWI3MTFkMTQxNzk4YTg0MDhiNjM4ODQzMjcxYTJmM2U2ODM0ODkxNmE3IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3F1aWNrX3BhbmVsX2VkaXRvci5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjUzMzliYTVlZGI3ZmZiOTMwMDM1MDZkYmEyZmY0ZTMxYThjODdlOWQ4OWIyMjY4NjRlZWY3OWM2MTNmYzkxZDI4NDA2MDFiZWM4OGU1NjFhZjBiZGExZjI1MjA5OTQ3NTg5ZDE2NjQ5MjUwOWY1NzUxMzYxNGI3NDA0NzM1OTA2In1dfV0= FVPROV1-END

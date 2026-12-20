# SPDX-License-Identifier: GPL-3.0-only
extends HBoxContainer
## Reuse the existing status row so a desktop gains no second bottom bar.
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
signal command(action:String,id:int)
var _buttons:Dictionary={}
var _tasks:=HBoxContainer.new()
var _clip:=ScrollContainer.new()
var _scale_factor:=1.0
var _reduce:=false
var _ink:=Color.WHITE
var _english:=false
var _signature:Array=[]
var _active_id:=-1

func attach(row:HBoxContainer) -> void:
    row.add_child(self)
    row.move_child(self,0)
    size_flags_horizontal=Control.SIZE_EXPAND_FILL
    mouse_filter=Control.MOUSE_FILTER_IGNORE
    for action in ["start","search","overview"]:
        var button:=_create(action,-1)
        _buttons[action]=button
        add_child(button)
    _clip.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER
    _clip.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    _clip.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    add_child(_clip)
    _clip.add_child(_tasks)
    _clip.resized.connect(_fit_labels,CONNECT_DEFERRED)
    _tasks.size_flags_vertical=Control.SIZE_EXPAND_FILL
    mouse_default_cursor_shape=Control.CURSOR_ARROW

class DeskButton extends Button:
    func _get_tooltip(point:Vector2) -> String:
        if not Rect2(Vector2.ZERO,size).has_point(point):return ""
        if is_inside_tree() and get_viewport().has_meta("plyra_arrival"):return ""
        return tooltip_text

func _create(action:String,id:int,handler:=Callable()) -> Button:
    var b:=DeskButton.new()
    b.name="Desk"+action+str(id if id>=0 else "")
    b.focus_mode=Control.FOCUS_NONE
    b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    b.icon_alignment=HORIZONTAL_ALIGNMENT_LEFT
    if handler.is_valid():b.pressed.connect(handler)
    else:b.pressed.connect(func():command.emit(action,id))
    b.set_meta("action",action)
    b.set_meta("id",id)
    b.add_theme_font_override("font",Tokens.body_font())
    b.add_theme_constant_override("h_separation",6)
    b.mouse_entered.connect(_accent.bind(b,true))
    b.mouse_exited.connect(_accent.bind(b,false))
    return b

func _accent(b:Button,over:bool) -> void:
    var old=b.get_meta("motion",null) if b.has_meta("motion") else null
    if old!=null and old.is_valid():old.kill()
    var target:=Color.WHITE if over or b.get_meta("selected",false) else Color(1,1,1,.78)
    if _reduce or not b.is_inside_tree():
        b.modulate=target
        return
    var t:=b.create_tween()
    b.set_meta("motion",t)
    t.tween_property(b,"modulate",target,.115).set_trans(Tween.TRANS_SINE)

func _style(b:Button,on:bool,compact:bool=false) -> void:
    var dp:=_scale_factor
    # Each Theme change can reshape the button's full translated title.
    # Only rebuild changed states and publish one Theme notification.
    var signature:=[dp,_ink,on,compact,b.text.is_empty(),_reduce]
    if b.get_meta("desk_style",[])==signature:return
    b.set_meta("desk_style",signature)
    b.begin_bulk_theme_override()
    b.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER if b.text.is_empty() else HORIZONTAL_ALIGNMENT_LEFT
    b.set_meta("selected",on)
    b.custom_minimum_size=Vector2(roundf((35 if compact else 41)*dp),0)
    b.add_theme_font_size_override("font_size",roundi(14*dp))
    for key in ["font_color","font_hover_color","font_pressed_color","icon_normal_color","icon_hover_color","icon_pressed_color"]:
        b.add_theme_color_override(key,_ink)
    for state in ["normal","hover","pressed","focus"]:
        var style:=StyleBoxFlat.new()
        style.content_margin_left=roundf((8 if compact else 11)*dp)
        style.content_margin_right=style.content_margin_left
        style.content_margin_top=0
        style.content_margin_bottom=0
        var wash:=.09 if on else 0.
        if state=="hover":wash=.15
        if state=="pressed":wash=.24
        style.bg_color=Color(_ink,wash)
        if on:
            style.border_width_bottom=maxi(2,roundi(2*dp))
            style.border_color=Color("8ee3ff") if _ink==Color.WHITE else Color("11648e")
        b.add_theme_stylebox_override(state,style)
    b.end_bulk_theme_override()
    _accent(b,b.is_hovered())

func refresh(model,preferences:Dictionary,dp:float,light:bool,atlas:bool,desktop:bool,search:bool,artwork:Dictionary={}) -> void:
    var active:int=-1 if model.mode==model.HOME or atlas else model.focused
    var ids:Array=model.windows.keys()
    var labels:Array=[]
    for id in ids:
        var entry:Dictionary=model.windows[id]
        labels.append(entry.title)
        labels.append(artwork.get(entry.application_key))
    var english:bool=preferences.locale=="en"
    var space:float=model.viewport_size.x/dp
    var sign:=[ids,labels,active,dp,light,atlas,desktop,search,english,preferences.reduce_motion,space]
    if sign==_signature:return
    _signature=sign
    _scale_factor=dp
    _ink=Color.WHITE if light else Color("161a26")
    _reduce=preferences.reduce_motion
    _english=english
    _active_id=active
    add_theme_constant_override("separation",0)
    _tasks.add_theme_constant_override("separation",roundi(2*dp))
    var labels_zh:=["开始","搜索","概览"]
    var labels_en:=["Start","Search","Overview"]
    var icon_keys:=["library","search","workspace"]
    var active_flags:=[model.mode==model.HOME and not desktop and not search,search,atlas]
    for i in 3:
        var b:Button=_buttons.values()[i]
        var name_text:String=(labels_en if english else labels_zh)[i]
        b.tooltip_text=name_text+"  "+["Super","Super+D","Super+Tab"][i]
        b.accessibility_name=name_text
        b.text=name_text if (i==0 and space>680) or (i==2 and space>770) else ""
        b.icon=Icons.symbol(icon_keys[i],roundi(19*dp))
        b.visible=i!=1 or space>415
        _style(b,active_flags[i])
    for b in _tasks.get_children():
        if not ids.has(b.get_meta("id")):
            _tasks.remove_child(b)
            b.queue_free()
    for id in ids:
        var b:=_tasks.get_node_or_null("Deskselect"+str(id)) as Button
        if b==null:
            b=_create("select",id)
            _tasks.add_child(b)
        var item:Dictionary=model.windows[id]
        b.tooltip_text=item.title
        b.accessibility_name=item.title
        b.icon=Icons.app(item.app,light) if item.kind=="builtin" else artwork.get(item.application_key)
        if b.icon==null:b.icon=Icons.symbol("monitor",roundi(19*dp))
        b.add_theme_constant_override("icon_max_width",roundi(20*dp))
        b.set_meta("caption",item.title.left(15))
        _style(b,id==active)
    _fit_labels()

func _fit_labels() -> void:
    if not is_inside_tree():return
    # The clock, output menus and workspace map share this row. Decide
    # against the actual remaining width, including the translated labels.
    var buttons:=_tasks.get_children()
    if buttons.is_empty():return
    var dp:=_scale_factor
    var spare:=_clip.size.x-buttons.size()*ceilf(44*dp)
    var extra:=0.
    var active_cost:=0.
    for b:Button in buttons:
        var cost:=ceilf(b.get_theme_font("font").get_string_size(b.get_meta("caption",""),
            HORIZONTAL_ALIGNMENT_LEFT,-1,b.get_theme_font_size("font_size")).x)+7*dp
        extra+=cost
        if b.get_meta("id")==_active_id:active_cost=cost
    for b:Button in buttons:
        var on:bool=b.get_meta("id")==_active_id
        b.text=b.get_meta("caption","") if extra<=spare or (on and active_cost<=spare) else ""
        _style(b,on)
    if _active_id>=0:call_deferred("_seek",_active_id)

func _seek(id:int) -> void:
    var b:=_tasks.get_node_or_null("Deskselect"+str(id)) as Button
    if b!=null and _active_id==id:_clip.ensure_control_visible(b)

# FVPROV1 7740 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJmZGE5NTE5NDZlYjgwZmEzOGNiMDJlNDA2YTAxYzQxNGVlYzNjZjI1YzMwYjc1NTZhMDBjOTQ5ZWMwODI4MTJiIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2Rlc2t0b3BfYmFyLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiOThhMDNjOTJmMGI1MGQ1NzIzMThiYWE3ZWU4YWRkZGE1NmI5Yzg0YTliOGEyOGYxZmM3Mjc0OGI3NDQyZGM1OTU0NTQzODRhN2Y1NGU1MTJlNDg0YjViN2ExMTQ3N2IzMGJjMzFhNzQ1Nzc0YzQ3ZDgyZDk5NDIwNWIxOTUxMDIifV19XQ== FVPROV1-END

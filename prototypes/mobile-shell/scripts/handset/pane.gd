# SPDX-License-Identifier: GPL-3.0-only
extends ScrollContainer
## A phone utility lives inside an ApplicationView. All actions, including
## navigation between utilities, are scoped to the visible, focused view.
const Metrics=preload("res://scripts/gui_metrics.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Fonts=preload("res://scripts/start_visual_tokens.gd")
const Local=preload("res://scripts/localization.gd")
const Books=preload("res://scripts/handset/book.gd")
signal route_requested(app:String,value:String,origin:Rect2)
signal tile_requested(payload:Dictionary)
var active_guard:=Callable()
var dp:=1.
var dark:=true
var quiet:=false
var sheet:=VBoxContainer.new()
var accent:=Color("88dbbd")
var muted:=Color("a6b2be")
var ink:=Color("f1f5f6")
var warning:=Color("ffa487")
var _started:=false
var _transition:Tween
var _skin:Array=[]

func _init() -> void:
    size_flags_vertical=SIZE_EXPAND_FILL
    size_flags_horizontal=SIZE_EXPAND_FILL
    horizontal_scroll_mode=SCROLL_MODE_DISABLED
    follow_focus=true
    sheet.size_flags_horizontal=SIZE_EXPAND_FILL
    sheet.size_flags_vertical=SIZE_EXPAND_FILL
    add_child(sheet)
    resized.connect(_reveal,CONNECT_DEFERRED)

func _reveal() -> void:
    if not is_visible_in_tree():return
    var focus:=get_viewport().gui_get_focus_owner()
    if is_instance_valid(focus) and is_ancestor_of(focus) and focus.is_visible_in_tree():
        ensure_control_visible(focus)

func configure(scale_dp:float,prefs:Dictionary) -> void:
    var next:=[scale_dp,prefs.get("dark",true),prefs.get("reduce_motion",false)]
    if next==_skin:return
    _skin=next
    dp=scale_dp;dark=next[1];quiet=next[2]
    accent=Color("91dfc5") if dark else Color("006952")
    muted=Color("aab6bd") if dark else Color("475669")
    ink=Color("f4f6f8") if dark else Color("132131")
    warning=Color("ffa58c") if dark else Color("a33115")
    if not _started:
        _started=true
        Metrics.constant(sheet,"separation",12,dp)
        _build()
    else:
        Metrics.apply_tracked(self,dp)
        _palette(sheet)
        _refresh()
    if quiet:_settle()

func _build() -> void:pass
func _refresh() -> void:pass
func navigate_back() -> bool:return false
func receive(_value:String) -> void:pass

func live()->bool:
    return is_visible_in_tree() and not is_queued_for_deletion() and active_guard.is_valid() and active_guard.call()

func go(key:String,value:String,source:Control)->void:
    if live():route_requested.emit(key,value,source.get_global_rect())

func _palette(parent:Node)->void:
    for c in parent.get_children():
        if c.has_meta("app_role"):
            if c is Button:_style(c)
            elif c is Label:c.add_theme_color_override("font_color",_color(c.get_meta("app_role")))
        _palette(c)

func _color(role:String)->Color:
    match role:
        "muted":return muted
        "accent":return accent
        "warning":return warning
    return ink

func row(parent:Node,gap:=9)->HBoxContainer:
    var box:=HBoxContainer.new()
    Metrics.constant(box,"separation",gap,dp)
    parent.add_child(box)
    return box

func stack(parent:Node,gap:=8)->VBoxContainer:
    var box:=VBoxContainer.new()
    box.size_flags_horizontal=SIZE_EXPAND_FILL
    Metrics.constant(box,"separation",gap,dp)
    parent.add_child(box)
    return box

func label(parent:Node,caption:String,pixels:=16,role:="ink",wrap:=false)->Label:
    var l:=Label.new()
    l.text=caption
    l.set_meta("app_role",role)
    l.clip_text=not wrap
    l.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    l.mouse_filter=MOUSE_FILTER_IGNORE
    if wrap:l.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    else:l.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    if pixels>=30:l.add_theme_font_override("font",Fonts.heading_font())
    elif pixels>=17:l.add_theme_font_override("font",Fonts.emphasis_font())
    l.add_theme_color_override("font_color",_color(role))
    Metrics.font_size(l,"font_size",pixels,dp)
    parent.add_child(l)
    return l

func state(l:Label,caption:String,role:="muted")->void:
    l.text=caption
    l.visible=not caption.is_empty()
    l.set_meta("app_role",role)
    l.add_theme_color_override("font_color",_color(role))

func button(parent:Node,key:String,caption:String,action:Callable,symbol:="",role:="normal",height:=51)->Button:
    var b:=Button.new()
    b.name=key;b.text=caption
    b.set_meta("app_role",role);b.set_meta("symbol",symbol)
    b.accessibility_name=caption
    b.clip_text=true;b.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    b.focus_mode=FOCUS_NONE
    b.size_flags_horizontal=SIZE_EXPAND_FILL
    b.mouse_filter=MOUSE_FILTER_PASS
    Metrics.minimum(b,Vector2(46,height),dp)
    Metrics.font_size(b,"font_size",16,dp)
    Metrics.constant(b,"h_separation",8,dp)
    _style(b)
    if symbol!="" and caption!="":b.resized.connect(_fit_icon.bind(b))
    b.pressed.connect(_invoke.bind(b,action))
    parent.add_child(b)
    return b

func _invoke(b:Button,action:Callable)->void:
    if not b.disabled and b.is_visible_in_tree() and live() and action.is_valid():action.call()

func _style(b:Button)->void:
    var role:String=b.get_meta("app_role")
    var symbol:String=b.get_meta("symbol")
    var primary:=role=="primary"
    var fg:=Color("08241c") if primary and dark else Color.WHITE if primary else _color(role)
    var base:=accent if primary else Color(ink,.07) if role not in ["link","accent"] else Color.TRANSPARENT
    if symbol!="":
        _fit_icon(b)
        b.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER if b.text.is_empty() else HORIZONTAL_ALIGNMENT_LEFT
    for key in ["normal","pressed","hover","hover_pressed","disabled"]:
        var style:=StyleBoxFlat.new()
        var pressed:bool="pressed" in key
        style.bg_color=base
        if pressed:style.bg_color=base.lerp(ink,.18)
        elif key=="hover":style.bg_color=base.lerp(ink,.04)
        elif key=="disabled":style.bg_color=Color(ink,.055)
        style.set_corner_radius_all(8)
        style.content_margin_left=10;style.content_margin_right=10
        style.content_margin_top=4;style.content_margin_bottom=4
        Metrics.stylebox(b,key,style,dp)
        var shade:=Color(ink,.38) if key=="disabled" else fg
        b.add_theme_color_override("icon_"+key+"_color",shade)
        b.add_theme_color_override("font_color" if key=="normal" else "font_"+key+"_color",shade)

func _fit_icon(b:Button)->void:
    var symbol:String=b.get_meta("symbol","")
    if symbol=="":return
    var width:=b.get_theme_font("font").get_string_size(Local.text(b.text),HORIZONTAL_ALIGNMENT_LEFT,-1,b.get_theme_font_size("font_size")).x
    var affordance:=(55. if b.alignment==HORIZONTAL_ALIGNMENT_LEFT else 80.)*dp
    b.icon=Icons.symbol(symbol,roundi(21*dp)) if b.text=="" or b.size.x==0 or b.size.x>=width+affordance else null

func icon_button(parent:Node,key:String,caption:String,action:Callable,symbol:String,role:="link")->Button:
    var b:=button(parent,key,"",action,symbol,role,48)
    b.accessibility_name=caption
    b.size_flags_horizontal=SIZE_SHRINK_CENTER
    Metrics.minimum(b,Vector2.ONE*48,dp)
    return b

func edit(parent:Node,key:String,hint:String,limit:int)->LineEdit:
    var field:=LineEdit.new()
    field.name=key
    field.placeholder_text=hint
    field.accessibility_name=hint
    field.max_length=limit
    field.clear_button_enabled=true
    field.virtual_keyboard_enabled=false
    field.size_flags_horizontal=SIZE_EXPAND_FILL
    field.caret_blink=true
    Metrics.minimum(field,Vector2(0,51),dp)
    Metrics.font_size(field,"font_size",17,dp)
    parent.add_child(field)
    return field

func clear_list(parent:Node)->void:
    for item in parent.get_children():
        parent.remove_child(item)
        item.queue_free()

func _settle()->void:
    if _transition!=null and _transition.is_valid():_transition.kill()
    sheet.modulate.a=1.

func enter_page()->void:
    _settle()
    scroll_vertical=0
    if quiet or not is_visible_in_tree():return
    sheet.modulate.a=.52
    _transition=create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
    _transition.tween_property(sheet,"modulate:a",1.,.16)

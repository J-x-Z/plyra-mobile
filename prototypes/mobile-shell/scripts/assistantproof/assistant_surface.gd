# SPDX-License-Identifier: GPL-3.0-only
extends Control
## Embeddable AssistantProof view. The host owns keyboard insets and dismissal.
## The preview has no service. A future provider can handle request and respond
## with set_notice(). Draft text is exposed only to an explicit submit listener.
signal request(action:String, draft:String)
signal close_requested
const Program=preload("res://scripts/assistantproof/assistant_program.gd")
const Acrylic=preload("res://scripts/ui_acrylic.gd")
const Style=preload("res://scripts/mobile_theme.gd")
const PREVIEW:="AI 助手  ·  预览"
var program:=Program.new()
var dock:Panel
var status:Label
var field:LineEdit
var actions:Dictionary={}
var menu:Panel
var details:Button
var close:Button
var dp:=1.0
var origin:=Vector2.ZERO
var started:=0
var quiet:=false
var speed:=1.0
var _last_bounds:=Rect2()
var _ready_program:=false

func _init() -> void:
    name="AssistantProof"
    mouse_filter=MOUSE_FILTER_IGNORE
    hide()

func _ready() -> void:
    set_process(false)

func prepare() -> bool:
    if _ready_program:return true
    if not program.load_program():return false
    dock=Panel.new()
    status=Label.new()
    menu=Panel.new()
    details=Button.new()
    close=Button.new()
    var layout:=program.layout
    program.layer(self,0)
    program.layer(self,1)
    dock.name="Composer"
    dock.set_meta("phone_graphite",true)
    add_child(dock)
    program.layer(dock,2)
    status.mouse_filter=MOUSE_FILTER_IGNORE
    status.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    status.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    status.add_theme_color_override("font_color",Color(layout.ink))
    dock.add_child(status)
    for key in program.icons:
        var button:=Button.new()
        button.name=key
        button.focus_mode=FOCUS_NONE
        button.accessibility_name={"screen_scope":"使用当前屏幕","mic":"语音","arrow_up":"发送","more":"更多"}[key]
        button.icon=program.icons[key]
        button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        button.expand_icon=true
        button.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        button.pressed.connect(_action.bind(key))
        dock.add_child(button)
        actions[key]=button
    _create_editor()
    menu.name="More"
    add_child(menu)
    for button:Button in [details,close]:
        button.focus_mode=FOCUS_NONE
        menu.add_child(button)
    details.text="详情"
    details.pressed.connect(func():
        set_notice("仅供预览 · 不读取屏幕或录音")
        menu.hide())
    close.text="收起助手"
    close.pressed.connect(func():close_requested.emit())
    _ready_program=true
    return true

func _create_editor() -> void:
    field=LineEdit.new()
    var layout:=program.layout
    field.name="Task"
    field.placeholder_text=layout.hint
    field.accessibility_name=layout.hint
    field.max_length=2048
    field.virtual_keyboard_enabled=false
    field.context_menu_enabled=false
    field.drag_and_drop_selection_enabled=false
    field.add_theme_color_override("font_color",Color(layout.ink))
    field.add_theme_color_override("font_placeholder_color",Color(layout.secondary))
    field.add_theme_color_override("caret_color",Color("ffb8d9"))
    field.add_theme_color_override("selection_color",Color("76506a"))
    field.add_theme_stylebox_override("normal",StyleBoxEmpty.new())
    field.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
    field.text_submitted.connect(func(_text:String):_action("arrow_up"))
    field.text_changed.connect(func(_text:String):_highlight())
    field.focus_entered.connect(func():menu.hide())
    dock.add_child(field)

func present(scale_factor:float,reduce_motion:bool,opaque:bool,rate:float) -> bool:
    if not prepare():return false
    quiet=reduce_motion
    speed=rate
    started=Time.get_ticks_usec()
    set_notice(PREVIEW)
    menu.hide()
    _last_bounds=Rect2()
    _style(scale_factor,opaque)
    show()
    program.advance(0,quiet)
    set_process(not quiet)
    return true

func retire() -> void:
    if not visible:return
    set_process(false)
    hide()
    if not _ready_program:return
    menu.hide()
    # Retire the editing identity as well as the text. Deferred native focus
    # and IME callbacks from the old lease must never reach a new draft.
    dock.remove_child(field)
    field.queue_free()
    _create_editor()
    _highlight()
    status.text=""

func set_notice(text:String) -> void:
    status.text=text

func _action(key:String) -> void:
    if not is_visible_in_tree():return
    if key=="more":
        menu.visible=not menu.visible
        return
    menu.hide()
    var kind: String={"screen_scope":"screen","mic":"voice","arrow_up":"submit"}[key]
    var draft:=field.text.strip_edges() if kind=="submit" else ""
    if kind=="submit" and draft.is_empty():
        field.grab_focus()
        return
    set_notice({"screen":"预览 · 未读取屏幕","voice":"预览 · 未使用麦克风","submit":"预览 · 内容未发送"}[kind])
    request.emit(kind,draft)

func _highlight() -> void:
    var active:=not field.text.strip_edges().is_empty()
    var send:Button=actions.arrow_up
    send.add_theme_stylebox_override("normal",Style.flat(Color("653e58d6") if active else Color.TRANSPARENT,roundi(16*dp),0))
    send.self_modulate=Color.WHITE if active else Color(.84,.85,.9)

func _style(scale_factor:float,opaque:bool) -> void:
    dp=scale_factor
    var layout:=program.layout
    var radius:float=layout.corner
    dock.add_theme_stylebox_override("panel",Style.flat(Color(layout.control),roundi(radius*dp),0))
    Acrylic.configure(dock,true,opaque,radius,dp)
    Acrylic.backdrop(dock).material.set_shader_parameter("base_color",Color(layout.control))
    menu.add_theme_stylebox_override("panel",Style.flat(Color("191a1c"),roundi(18*dp),0))
    Acrylic.configure(menu,true,opaque,18,dp)
    status.add_theme_font_size_override("font_size",roundi(13*dp))
    field.add_theme_font_size_override("font_size",roundi(layout.font*dp))
    for button:Button in actions.values()+[details,close]:
        button.add_theme_font_size_override("font_size",roundi(15*dp))
        button.add_theme_constant_override("icon_max_width",roundi(24*dp))
        for state in ["normal","hover","pressed","hover_pressed"]:
            var fill:=Color("ffffff28") if "pressed" in state else (Color("ffffff10") if state=="hover" else Color.TRANSPARENT)
            button.add_theme_stylebox_override(state,Style.flat(fill,roundi(16*dp),0))
            button.add_theme_color_override("icon_"+state+"_color",Color(layout.ink))
            button.add_theme_color_override("font_"+state+"_color",Color(layout.ink))
        button.add_theme_color_override("font_color",Color(layout.ink))
    _highlight()

func fit(bounds:Rect2,scale_factor:float,opaque:bool) -> void:
    if bounds==_last_bounds and is_equal_approx(scale_factor,dp) and program.screen.size==size:return
    if not is_equal_approx(scale_factor,dp):_style(scale_factor,opaque)
    _last_bounds=bounds
    var layout:=program.layout
    var m:Array=layout.margins
    var width:=minf(layout.max_width*dp,bounds.size.x-(m[0]+m[2])*dp)
    var target:=minf(layout.action*dp,width/5.4)
    var height:=target+30*dp
    origin=Vector2(bounds.get_center().x-width*.5,bounds.end.y-height-m[3]*dp).round()
    dock.size=Vector2(width,height).round()
    status.position=Vector2(20,7)*dp
    status.size=Vector2(width-40*dp,19*dp)
    var pos:=Vector2(6,26)*dp
    actions.screen_scope.position=pos
    for node:Button in actions.values():node.size=Vector2.ONE*target
    var right:=width-pos.x
    for node:Button in [actions.more,actions.arrow_up,actions.mic]:
        right-=target
        node.position=Vector2(right,pos.y)
    field.position=Vector2(pos.x+target+5*dp,pos.y)
    field.size=Vector2(maxf(1,right-field.position.x-4*dp),target)
    menu.size=Vector2(144,104)*dp
    menu.position=origin+Vector2(width-menu.size.x,-menu.size.y-6*dp)
    details.position=Vector2(4,4)*dp
    close.position=Vector2(4,52)*dp
    details.size=Vector2(136,48)*dp
    close.size=details.size
    program.resize(size,bounds,dock.size,dp)
    _move(1.0 if quiet else _elapsed())

func _elapsed() -> float:
    return (Time.get_ticks_usec()-started)*.000001

func _move(elapsed:float) -> void:
    var remaining:=maxf(0.0,1.0-elapsed*speed*1000/program.layout.dock_ms)
    dock.position=origin+Vector2.DOWN*(6*dp*remaining*remaining)
    dock.modulate.a=1-.18*remaining*remaining

func _process(_delta:float) -> void:
    if not visible or not _ready_program:return
    var elapsed:=_elapsed()
    if dock.position!=origin or dock.modulate.a<1:_move(elapsed)
    program.advance(elapsed,quiet)

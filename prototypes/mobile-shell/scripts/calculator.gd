# SPDX-License-Identifier: GPL-3.0-only
extends Control
## Four-function pocket calculator. Operators are explicit; never evaluate
## an expression supplied by an editor, clipboard or system application.
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Keys=preload("res://scripts/desktop_icons.gd")
const Calculation=preload("res://scripts/calculation.gd")
const VALUES=Calculation.VALUES
var calculation:=Calculation.new()
var entry:String:
    get:return calculation.entry
var failed:bool:
    get:return calculation.failed
var display:=Label.new()
var formula:=Label.new()
const WIDE_KEYS=["AC","7","8","9","÷","±","4","5","6","×","%","1","2","3","−","erase","0",".","=","+"]
# Render at one native size per density. Shrink long results uniformly so
# an extra digit or a resize doesn't allocate a new atlas each time.
const RESULT_DP:=72
var _display_rect:=Rect2()
var _last_style: Array=[]
var buttons: Dictionary={}
var dp:=1.0
var dark:=false
var opaque:=false
var _last_dims:=Vector2(-1,-1)

func _init() -> void:
    calculation.changed.connect(_render)
    name="Calculator"
    size_flags_vertical=SIZE_EXPAND_FILL
    for field in [formula,display]:
        field.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        field.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        field.clip_text=true;field.mouse_filter=MOUSE_FILTER_IGNORE
        add_child(field)
    display.name="Result";display.accessibility_name="计算结果"
    display.add_theme_font_override("font",Tokens.heading_font())
    for row in 5:
        for column in 4:
            var key: String=VALUES[row*4+column]
            var button:=Button.new()
            button.name="CalcKey%d"%(row*4+column)
            button.size_flags_horizontal=SIZE_EXPAND_FILL
            button.clip_text=true;button.focus_mode=FOCUS_ALL
            button.accessibility_name="删除一位" if key=="erase" else key
            if key!="erase": button.text=key
            button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
            button.pressed.connect(press.bind(key))
            add_child(button);buttons[key]=button
    resized.connect(_layout)

func configure(gui_scale: float,prefs: Dictionary) -> void:
    dp=gui_scale;dark=prefs.dark;opaque=prefs.reduce_transparency
    custom_minimum_size=Vector2(174,187)*dp
    _last_dims=Vector2(-1,-1)
    _layout()
    _render()

func _layout() -> void:
    if size==_last_dims or size.y<1: return
    _last_dims=size
    # Avoid feeding child minima back into the window's natural height.
    # Landscape has its own four-row pad to the right of the expression.
    var wide:bool=size.x>size.y*1.29 and size.x>=384*dp
    var short:bool=size.y<326*dp and not wide
    var keys:Array=WIDE_KEYS if wide or short else VALUES
    var cols:=5 if wide or short else 4
    var rows:=4 if wide or short else 5
    var u:=minf(dp,minf(size.x/(384.0 if wide else 244.0),size.y/(209.0 if wide else 303.0)))
    var gap:=maxi(1,roundi((7 if wide or short else 10)*u))
    var plate:=Rect2(Vector2.ZERO,size)
    var number_area:=Rect2(Vector2.ZERO,size)
    if wide:
        var strip:=floorf(clampf(size.x*.36,94*dp,maxf(94*dp,size.x-5*48*dp-gap*5)))
        number_area.size.x=strip
        plate.position.x=strip+2*gap;plate.size.x=size.x-plate.position.x
    else:
        var height:=minf(size.y*.78,5*(size.x-3*gap)/4+4*gap)
        if short:height=minf(size.y-34*u,4*56*u+gap*3)
        plate.position.y=floorf(size.y-height)
        plate.size.y=size.y-plate.position.y
        number_area.size.y=plate.position.y-gap
    var cell:Vector2=(plate.size-Vector2(cols-1,rows-1)*gap)/Vector2(cols,rows)
    if cell.x<=0 or cell.y<=0:return
    var point:=maxi(10,roundi(19*u))
    formula.visible=number_area.size.y>=(65 if wide else 89)*u
    formula.add_theme_font_size_override("font_size",point)
    formula.add_theme_color_override("font_color",Color("d1d2de") if dark else Color("4f5165"))
    var formula_h:float=ceilf(formula.get_theme_font("font").get_height(point))+gap if formula.visible else 0.
    _display_rect=Rect2(Vector2(0,formula_h),Vector2(number_area.size.x,maxf(1,number_area.size.y-formula_h)))
    if wide:
        _display_rect.size.y=minf(90*u,_display_rect.size.y)
        _display_rect.position.y=floorf((size.y-_display_rect.size.y+formula_h)*.5)
    formula.position=Vector2(0,_display_rect.position.y-formula_h)
    formula.size=Vector2(number_area.size.x,formula_h)
    display.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    _size_number()
    for i in keys.size():
        var button:Button=buttons[keys[i]]
        var x:=i%cols;var y:=floori(i/float(cols))
        var start:=plate.position+Vector2(x,y)*(cell+Vector2.ONE*gap)
        button.position=start.round()
        button.size=(start+cell).round()-start.round()
    var key_pt:=maxf(8,minf(u*28,minf(cell.y*.55,cell.x*.46)))
    var signature:=[roundi(key_pt),roundi(dp*52),dark,opaque]
    if _last_style==signature:return
    _last_style=signature
    for key in buttons:
        var button: Button=buttons[key]
        var action: bool=key in ["÷","×","−","+","="]
        var utility: bool=key in ["AC","%","±"]
        var background: Color=Color("ff8c17") if action else (Color("4d5263") if dark else Color("fdfdff"))
        if utility: background=Color("818696") if dark else Color("c6c8d4")
        if not opaque and not action: background.a=.64
        var ink: Color=Color.WHITE if action or dark else Color("1a1b25")
        button.begin_bulk_theme_override()
        for state in ["normal","hover","pressed","focus","hover_pressed"]:
            var style:=StyleBoxFlat.new()
            style.set_content_margin_all(0);style.set_corner_radius_all(roundi(Tokens.WINDOW_RADIUS*dp))
            style.bg_color=background
            if state in ["hover","pressed","hover_pressed"]:
                style.bg_color=background.lightened(.1 if state=="hover" else .32) if dark or action else background.darkened(.06 if state=="hover" else .18)
            elif state=="focus":
                style.bg_color=Color.TRANSPARENT;style.border_color=Color(.45,.62,1,.65);style.set_border_width_all(maxi(1,roundi(u*1.5)))
            button.add_theme_stylebox_override(state,style)
        for state in ["font_color","font_hover_color","font_focus_color","font_pressed_color","icon_normal_color","icon_hover_color","icon_pressed_color","icon_focus_color"]:
            button.add_theme_color_override(state,ink)
        button.add_theme_font_size_override("font_size",maxi(9,roundi(key_pt*(1.22 if action else 1.0))))
        button.end_bulk_theme_override()
    buttons["erase"].icon=Keys.symbol("erase",roundi(key_pt))
    _size_number()

func _size_number() -> void:
    if not _display_rect.has_area():return
    var font:=Tokens.heading_font()
    var pixels:=roundi(RESULT_DP*dp)
    var width:=font.get_string_size(display.text,HORIZONTAL_ALIGNMENT_LEFT,-1,pixels).x
    var factor:=minf(1.,minf(_display_rect.size.y*.97/maxf(1.,font.get_height(pixels)),maxf(1.,_display_rect.size.x-4*dp)/maxf(1.,width)))
    if display.get_theme_font_size("font_size")!=pixels:
        display.add_theme_font_size_override("font_size",pixels)
    display.position=_display_rect.position
    display.size=_display_rect.size/factor
    display.scale=Vector2.ONE*factor

func prepare_keycaps() -> void:
    # Invisible containers start at their minimum size. Prime the actual
    # portrait glyph atlas, without rendering any entered calculation.
    var canvas:=RenderingServer.canvas_item_create()
    var face:Font=buttons["5"].get_theme_font("font")
    var key_pt:=28*dp
    face.draw_string(canvas,Vector2.ZERO,"AC0123456789±%−.",HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(key_pt))
    face.draw_string(canvas,Vector2.ZERO,"+÷×=",HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(1.22*key_pt))
    display.get_theme_font("font").draw_string(canvas,Vector2.ZERO,"0",HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(RESULT_DP*dp))
    RenderingServer.free_rid(canvas)

func bind_calculation(source:Calculation) -> void:
    if source==null or source==calculation:return
    if calculation.changed.is_connected(_render):calculation.changed.disconnect(_render)
    calculation=source
    calculation.changed.connect(_render)
    _render()

func press(key:String) -> void:
    calculation.press(key)

func _render() -> void:
    display.text=tr("无法计算") if calculation.failed else calculation.entry.replace("-","−")
    formula.text=calculation.expression
    _size_number()

func handle_key(event: InputEventKey) -> bool:
    if not event.pressed or event.alt_pressed or event.meta_pressed or event.ctrl_pressed: return false
    var key:=String.chr(event.unicode) if event.unicode>0 else ""
    key=str({"*":"×","/":"÷","-":"−",",":"."}.get(key,key))
    match event.keycode:
        KEY_ENTER,KEY_KP_ENTER: key="="
        KEY_BACKSPACE: key="erase"
        KEY_DELETE: key="AC"
    if not VALUES.has(key): return false
    press(key);return true

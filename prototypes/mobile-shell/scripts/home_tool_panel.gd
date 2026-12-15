# SPDX-License-Identifier: GPL-3.0-only
extends Control
## These views are painted inside a rotating lens. Only the parent router
## can issue an action, after checking both ends of the touch against it.
const Text=preload("res://scripts/start_visual_tokens.gd")
const Local=preload("res://scripts/localization.gd")
const Style=preload("res://scripts/mobile_theme.gd")
const Face=preload("res://scripts/home_face.gd")
const Converter=preload("res://scripts/converter_app.gd")
const Graph=preload("res://scripts/performance_graph.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Feed=preload("res://scripts/performance_feed.gd")
const TOOLS:=["calendar","performance","converter"]
var app:=""
var panel:Control
var chart:Graph
var _unit:=1.
var _compact:=false
var _quiet:=false
var _opaque:=false
var _index:=0
var _moved:=false
var _instant:=0
var _touch:=0
var _wave:Tween
var _pulse:=0.
var _detail:Array=[]
var _curve:Array[Dictionary]=[]
var _selectors:Array=[0,0,1]
var _entry:="1"
var _owned:=false

func setup(key:String,service:Feed) -> void:
    name="Tool"
    app=key
    mouse_filter=MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    resized.connect(_fit)
    visibility_changed.connect(_fit)
    if key=="performance":
        chart=Graph.new()
        add_child(chart)
        chart.bind(service)
        service.updated.connect(_samples)
        _samples()

func _samples() -> void:
    if not is_visible_in_tree():return
    _curve=chart.feed.samples.slice(-30)
    queue_redraw()

func sync(unit:float,span:int,opaque:bool,quiet:bool,owner:Control) -> void:
    var changed:=panel!=owner or (owner==null and _owned)
    panel=owner
    _owned=owner!=null
    _unit=unit
    _quiet=quiet
    _opaque=opaque
    _compact=span==1
    if changed and not _owned:
        _selectors=[0,0,1]
        _entry="1"
        _moved=false
    if app=="calendar":
        var now:=Time.get_date_dict_from_system()
        var month:int=now.year*12+now.month-1
        if _owned:month=panel.month.year*12+panel.month.month-1
        if not _moved or changed:_index=month
        _instant=now.year*10000+now.month*100+now.day
    elif app=="converter" and _owned:
        _selectors=[panel.category.selected,panel.source.selected,panel.target.selected]
        _entry=panel.entry
    var style:=[unit,span,opaque,quiet,_index,_instant,_selectors,_entry]
    if _detail!=style:
        _detail=style.duplicate(true)
        _fit()

func _fit() -> void:
    if not is_visible_in_tree() or size.x<1 or size.y<1:return
    if chart!=null:
        chart.visible=not _compact and size.x>=176*_unit
        if chart.visible:
            var u:=minf(_unit,(size.x-8*_unit)/313.)
            chart.configure(u,true,_opaque,_quiet)
            chart.size=Vector2(size.x-8*_unit,77*u)
            chart.position=Vector2(4,9)*_unit
        _samples()
    queue_redraw()

func _button_area(i:int) -> Rect2:
    var edge:=minf(46*_unit,minf(size.x/3.,size.y/3.))
    if app=="calendar":
        return Rect2((4*_unit if i==0 else size.x-edge-4*_unit),2*_unit,edge,edge)
    var w:=(size.x-24*_unit)/3.
    return Rect2(9*_unit+i*(w+3*_unit),size.y-9*_unit-edge,w,edge)

func hit(start:Vector2,end:Vector2) -> bool:
    if app=="performance" or _compact or size.x<142*_unit or size.y<137*_unit:return false
    for n in (2 if app=="calendar" else 3):
        var rect:=_button_area(n)
        if not rect.has_point(start) or not rect.has_point(end):continue
        if app=="calendar":
            _moved=true
            _index=clampi(_index+(-1 if n==0 else 1),1900*12,2100*12+11)
        elif n==1:
            _selectors=[_selectors[0],_selectors[2],_selectors[1]]
            if is_instance_valid(panel):panel.press("swap")
        else:
            var value:=_entry.to_float()+(-1 if n==0 else 1)
            var proposed:=String.num(value,9).trim_suffix(".0")
            if proposed.trim_prefix("-").length()<=11:
                _entry=proposed
                if is_instance_valid(panel):panel.set_entry(_entry)
        _flash(n)
        return true
    return false

func hand_off(view:Control) -> void:
    if app=="calendar" and _moved:
        view.month.year=floori(_index/12.)
        view.month.month=_index%12+1
        view.month.selected=mini(view.month.selected,Face.month_length(view.month.year,view.month.month))
        view.month._show_dates()
        _moved=false
    elif app=="converter":
        view.category.select(_selectors[0])
        view._set_units(_selectors[0])
        view.source.select(_selectors[1])
        view.target.select(_selectors[2])
        view.set_entry(_entry)

func _flash(n:int) -> void:
    if _wave!=null and _wave.is_valid():_wave.kill()
    _touch=n
    _pulse=0.
    if not _quiet:
        _wave=create_tween()
        _wave.tween_method(func(t:float):
            _pulse=1.-t
            queue_redraw(),0.,1.,.36)
    queue_redraw()

func _text(value:String,x:float,y:float,w:float,points:float,ink:=Color.WHITE,strong:=false) -> void:
    var font:=Text.emphasis_font() if strong else Text.body_font()
    var width:=maxf(1.,font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,100).x)
    var px:=maxi(7,roundi(minf(points*_unit,w*100./width)))
    var base:=y+(font.get_ascent(px)-font.get_descent(px))*.5
    draw_string(font,Vector2(x,base).round(),value,HORIZONTAL_ALIGNMENT_CENTER,w,px,ink)

func _draw() -> void:
    if size.x<24 or size.y<24:return
    if app=="performance":_performance()
    elif app=="calendar":_calendar()
    elif app=="converter":_converter()

func _buttons(symbols:Array) -> void:
    if _compact or size.x<142*_unit or size.y<137*_unit:return
    for i in symbols.size():
        var area:=_button_area(i)
        var energy:=_pulse if i==_touch else 0.
        var style:=Style.flat(Color(.27,.64,.98,.13+.40*energy),roundi(4*_unit),0)
        style.shadow_color=Color(.2,.69,1.,.42*energy)
        style.shadow_size=roundi(7*_unit*energy)
        draw_style_box(style,area)
        var width:=roundi(20*_unit)
        var icon:=Icons.symbol(symbols[i],width)
        draw_texture_rect(icon,Rect2(area.get_center()-Vector2.ONE*width*.5,Vector2.ONE*width),false,Color("a5edff"))

func _calendar() -> void:
    var year:=floori(_index/12.)
    var month:=_index%12+1
    if _compact:
        _text(str(_instant%100),0,size.y*.39,size.x,32,Color.WHITE,true)
        _text("%d / %02d"%[year,month],0,size.y*.74,size.x,12,Color("a2eafe"))
        return
    _buttons(["back","next"])
    var edge:=_button_area(0).size.x+4*_unit
    _text("%04d · %02d"%[year,month],edge,edge*.5,maxf(36,size.x-2*edge),16,Color("b7edff"),true)
    var first:=Face.first_weekday(year,month)
    var length:=Face.month_length(year,month)
    var rows:=ceili((first+length)/7.)
    var step:=Vector2((size.x-16*_unit)/7.,(size.y-edge-7*_unit)/(rows+1.))
    var letters:="MTWTFSS" if TranslationServer.get_locale().begins_with("en") else "一二三四五六日"
    for i in 7:_text(letters[i],8*_unit+i*step.x,edge+.5*step.y,step.x,11,Color("aecadd"))
    for d in length:
        var index:=first+d
        var x:=8*_unit+(index%7)*step.x
        var y:=edge+(floorf(index/7.)+1.5)*step.y
        var today:=year*10000+month*100+d+1==_instant
        if today:draw_circle(Vector2(x+step.x*.5,y),step.y*.49,Color("70efda"),true,-1,true)
        _text(str(d+1),x,y,step.x,minf(13.,step.y*.66/_unit),Color("103345") if today else Color.WHITE,today)

func _converter() -> void:
    var units:Array=Converter.CATALOG.values()[_selectors[0]]
    var src:Array=units[_selectors[1]]
    var dst:Array=units[_selectors[2]]
    var value:=Converter.formatted(Converter.converted(_entry.to_float(),src,dst))
    var w:=size.x-20*_unit
    var h:=size.y if _compact else _button_area(0).position.y
    _text(_entry+" "+src[0],10*_unit,h*.30,w,14 if _compact else 21)
    _text(value+" "+dst[0],10*_unit,h*.65,w,17 if _compact else 26,Color("8deede"),true)
    _buttons(["minus","swap","add"])

func _performance() -> void:
    if _curve.is_empty():return
    var latest:Dictionary=_curve.back()
    var data:="cpu" if latest.has("cpu") else "fps"
    var top:=chart.position.y+chart.size.y if chart.visible else 0.
    var width:=size.x-32*_unit
    var height:=size.y-top-25*_unit
    if height<10 or width<10:return
    if not chart.visible:
        _text(Graph.reading(latest,data,true),0,size.y*.26,size.x,17,Color("a7ecff"),true)
        height*=.52
        top=size.y*.45
    var span:=chart._ceiling(data)
    var prev:=Vector2(-1,-1)
    for point:Dictionary in _curve:
        if not point.has(data):continue
        var x:=16*_unit+width*(1.-float(latest.when-point.when)/30000.)
        if x<16*_unit:continue
        var p:=Vector2(x,top+height*(1.-clampf(point[data]/span,0.,1.)))
        if prev.x>=0:
            draw_line(prev,p,Color(.2,.84,.9,.26),6*_unit,true)
            draw_line(prev,p,Color("82ece3"),1.7*_unit,true)
        prev=p
    if prev.x>=0:draw_circle(prev,3*_unit,Color("9cfff5"),true,-1,true)
    if chart.visible:
        _text("30 s   /   "+Graph.SHORT[data],0,size.y-15*_unit,size.x,12,Color("9bc8de"))

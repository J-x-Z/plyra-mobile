# SPDX-License-Identifier: GPL-3.0-only
extends VBoxContainer
## Each unit maps to a common base by (value + offset) * multiplier.
## All choices are local. Conversions never depend on a web quote or rate.
const Local=preload("res://scripts/localization.gd")
const Facet=preload("res://scripts/phone_facet.gd")
const Text=preload("res://scripts/start_visual_tokens.gd")
const Widgets=preload("res://scripts/phone_settings_widgets.gd")
const Light=preload("res://scripts/phone_feedback.gd")
const CATALOG:={
    "长度":[["m",1.],["ft",.3048],["cm",.01],["mm",.001],["km",1000.],["in",.0254],["mi",1609.344]],
    "温度":[["°C",1.,273.15],["°F",5./9.,459.67],["K",1.]],
    "质量":[["kg",1.],["lb",.45359237],["g",.001],["mg",.000001],["t",1000.]],
    "速度":[["km/h",1./3.6],["m/s",1.],["mph",.44704]],
    "时间":[["h",3600.],["min",60.],["s",1.],["ms",.001],["d",86400.]],
    "体积":[["L",1.],["mL",.001],["m³",1000.],["cm³",.001]],
    "数据量":[["MiB",1048576.],["MB",1000000.],["B",1.],["KiB",1024.],["GiB",1073741824.],["GB",1000000000.]]
}
const LAYOUT:=["7","8","9","erase","4","5","6","AC","1","2","3","±","0",".","00","swap"]
var category:=OptionButton.new()
var source:=OptionButton.new()
var target:=OptionButton.new()
var keys:=GridContainer.new()
var before:=Label.new()
var after:=Label.new()
var entry:="1"
var answer:=""
var _initial:=true
var _buttons:Dictionary={}
var _rows:Array[HBoxContainer]=[]
var _dp:=1.
var _dark:=true
var _quiet:=false
var _style:Array=[]
var _motion:Tween

static func converted(value:float,from:Array,to:Array) -> float:
    var add:float=from[2] if from.size()>2 else 0.
    var sub:float=to[2] if to.size()>2 else 0.
    return (value+add)*from[1]/to[1]-sub

static func formatted(number:float) -> String:
    if absf(number)<1.e-13:return "0"
    var power:=floori(log(absf(number))/log(10.))
    if power>=10 or power<=-6:return String.num(number/pow(10.,power),5)+"e"+str(power)
    return String.num(number,clampi(9-power,0,14)).trim_suffix(".0")

func _init() -> void:
    name="UnitConverter"
    size_flags_horizontal=SIZE_EXPAND_FILL
    category.name="Quantity"
    category.accessibility_name="换算类型"
    add_child(category)
    for key in CATALOG:category.add_item(key)
    category.item_selected.connect(_set_units)
    for i in 2:
        var row:=HBoxContainer.new()
        add_child(row)
        _rows.append(row)
        var units:=source if i==0 else target
        units.name="From" if i==0 else "To"
        units.accessibility_name="原单位" if i==0 else "目标单位"
        units.fit_to_longest_item=false
        units.item_selected.connect(func(_index):_refresh())
        row.add_child(units)
        var value:=before if i==0 else after
        value.clip_text=true
        value.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        value.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        value.size_flags_horizontal=SIZE_EXPAND_FILL
        value.add_theme_font_override("font",Text.heading_font())
        value.resized.connect(_fit.bind(value))
        row.add_child(value)
        var pad:=Control.new()
        pad.name="Inset"
        pad.mouse_filter=MOUSE_FILTER_IGNORE
        row.add_child(pad)
    keys.columns=4
    add_child(keys)
    for key:String in LAYOUT:
        var button:=Button.new()
        button.name="UnitKey"+str(_buttons.size())
        button.size_flags_horizontal=SIZE_EXPAND_FILL
        button.accessibility_name={"erase":"退格","swap":"交换单位","±":"正负号","AC":"清空"}.get(key,key)
        button.clip_text=true
        button.text="" if key in ["swap","erase"] else key
        button.pressed.connect(press.bind(key))
        keys.add_child(button)
        _buttons[key]=button
    _set_units(0)

func _set_units(id:int) -> void:
    var choices:Array=CATALOG.values()[id]
    for selector:OptionButton in [source,target]:
        selector.clear()
        for item in choices:selector.add_item(item[0])
    source.select(0)
    target.select(1)
    _refresh()

func configure(unit:float,prefs:Dictionary) -> void:
    var style:=[unit,prefs.dark,prefs.reduce_motion,prefs.reduce_transparency,TranslationServer.get_locale()]
    if style==_style:return
    _style=style
    _dp=unit
    _dark=prefs.dark
    _quiet=prefs.reduce_motion
    var ink:=Color("eff7ff") if _dark else Color("16213b")
    var accent:=Facet.COOL if _dark else Facet.DAY
    var solid:bool=prefs.reduce_transparency
    add_theme_constant_override("separation",roundi(11*unit))
    for selector in [category,source,target]:
        selector.custom_minimum_size=Vector2(87,51)*unit
        selector.add_theme_font_size_override("font_size",roundi(16*unit))
        Widgets.style_option(selector,unit,_dark,_quiet)
    for row:HBoxContainer in _rows:
        row.custom_minimum_size.y=78*unit
        row.get_node("Inset").custom_minimum_size.x=8*unit
        row.get_child(0).size_flags_vertical=SIZE_SHRINK_CENTER
        Facet.paint(row,unit,_dark,solid,_quiet,false,10,.75)
    before.add_theme_color_override("font_color",ink)
    after.add_theme_color_override("font_color",accent)
    for metric in ["h_separation","v_separation"]:keys.add_theme_constant_override(metric,roundi(9*unit))
    for key:String in LAYOUT:
        var b:Button=_buttons[key]
        b.custom_minimum_size.y=63*unit
        var special:=key in ["swap","erase","AC","±"]
        b.begin_bulk_theme_override()
        for state in ["normal","focus","hover","pressed","hover_pressed","disabled"]:
            var tile:=StyleBoxFlat.new()
            tile.bg_color=Color(ink,.15 if state=="pressed" else .065 if state=="hover" else 0.)
            if state=="focus":
                tile.set_border_width_all(maxi(1,roundi(unit)))
                tile.border_color=accent
            b.add_theme_stylebox_override(state,tile)
            b.add_theme_color_override("font_color" if state=="normal" else "font_"+state+"_color",accent if special else ink)
        b.add_theme_font_size_override("font_size",roundi(unit*(18 if special else 22)))
        if key in ["swap","erase"]:
            b.icon=preload("res://scripts/desktop_icons.gd").symbol(key,roundi(23*unit))
            b.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
            b.add_theme_color_override("icon_normal_color",accent)
        b.end_bulk_theme_override()
        Facet.paint(b,unit,_dark,solid,_quiet,key=="swap",8,.7)
        Light.attach(b,3*unit,_quiet)
    _refresh(false)

func _fit(label:Label) -> void:
    var base:=label.get_theme_font("font").get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,100).x
    var pt:=minf(_dp*32.,maxf(_dp*10.,(label.size.x-2)*100/maxf(base,1.)))
    label.add_theme_font_size_override("font_size",maxi(1,floori(pt)))

func _refresh(animate:=true) -> void:
    var units:Array=CATALOG.values()[category.selected]
    answer=formatted(converted(entry.to_float(),units[source.selected],units[target.selected]))
    before.text=entry.replace("-","−")
    after.text=answer.replace("-","−")
    _fit(before)
    _fit(after)
    if _motion!=null and _motion.is_valid():_motion.kill()
    after.modulate.a=1.
    after.scale=Vector2.ONE
    if not animate or _quiet or not is_visible_in_tree():return
    after.modulate.a=.55
    after.scale=Vector2.ONE*.93
    after.pivot_offset=after.size*Vector2(1.,.5)
    _motion=create_tween().set_parallel()
    _motion.tween_property(after,"modulate:a",1.,.14)
    _motion.tween_property(after,"scale",Vector2.ONE,.235).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func set_entry(number:String) -> void:
    if number.trim_prefix("-").length()>11 or not number.is_valid_float():return
    entry=number
    _initial=true
    _refresh()

func press(key:String) -> void:
    if key not in LAYOUT:return
    if _initial and key not in ["swap","±"]:
        entry="0"
    _initial=false
    match key:
        "swap":
            var old:=source.selected
            source.select(target.selected)
            target.select(old)
        "erase":
            entry=entry.left(-1)
            if entry in ["","-"]:entry="0"
        "AC":entry="0"
        "±":entry=entry.substr(1) if entry.begins_with("-") else "-"+entry
        ".":
            if not entry.contains(".") and entry.length()<11:entry+="."
        _:
            var negative:=entry.begins_with("-")
            var raw:=entry.trim_prefix("-")
            var next:=raw+key if raw!="0" else "0" if key=="00" else key
            if next.length()<=11:entry=("-" if negative else "")+next
    _refresh()

# SPDX-License-Identifier: GPL-3.0-only
extends VBoxContainer
## Civil dates use the local calendar. Durations use monotonic time and never
## count frames. A running timer survives returning Home or switching tasks.
const Face=preload("res://scripts/home_face.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
signal elapsed
var dp:=1.0
var dark:=false
var reduced:=false
var tabs:=HBoxContainer.new()
var page:=VBoxContainer.new()
var active:=0
var year:=0
var month:=0
var selected:=0
var _today: Dictionary={}
var header: Label
var date_label: Label
var _digits: Label
var _main: Button
var _secondary: Button
var _readout: Label
var _laps: VBoxContainer
var _picker: HBoxContainer
var _timers: Array[Button]=[]
var _units: Array[Label]=[]
var _tab_buttons: Array[Button]=[]
var _dates: Array[Button]=[]
var _week: Array[Label]=[]
var _month_controls: Array[Button]=[]
var _displayed:=-1
var _next_update:=0
var stopwatch_started:=-1
var stopwatch_saved:=0
var laps: Array[int]=[]
var duration:=300
var remaining:=300000
var deadline:=-1
var expired:=false

func _init() -> void:
    name="TimeAndCalendar"
    size_flags_horizontal=SIZE_EXPAND_FILL
    add_child(tabs);add_child(page)
    for title in ["日历","秒表","计时器"]:
        var button:=_button(title,tabs,choose.bind(_tab_buttons.size()))
        _tab_buttons.append(button)
    _today=Time.get_datetime_dict_from_system()
    year=_today.year;month=_today.month;selected=_today.day
    choose(0)
    visibility_changed.connect(_on_visibility)

func _button(title: String,parent: Control,callback: Callable) -> Button:
    var item:=Button.new();item.text=title
    item.size_flags_horizontal=SIZE_EXPAND_FILL
    item.custom_minimum_size=Vector2(0,46)*dp
    item.pressed.connect(callback)
    item.clip_text=true
    parent.add_child(item)
    return item

func _label(parent: Control,text: String="") -> Label:
    var label:=Label.new()
    label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;label.text=text
    label.size_flags_horizontal=SIZE_EXPAND_FILL;label.clip_text=true
    parent.add_child(label)
    return label

func _style(item: Button,accent: bool=false,destructive: bool=false,date_cell: bool=false) -> void:
    var binding:=[dp,dark,reduced,accent,destructive,date_cell]
    if item.get_meta("clock_palette",[])==binding:return
    item.set_meta("clock_palette",binding)
    var token:=int(accent)+2*int(destructive)+4*int(date_cell)
    if not _surfaces.has(token):_surfaces[token]=_make_surfaces(accent,destructive,date_cell)
    var styles:Dictionary=_surfaces[token]
    var ink:=Color.WHITE if accent or dark else Color("20202b")
    item.begin_bulk_theme_override()
    for state:String in styles:
        item.add_theme_stylebox_override(state,styles[state])
        item.add_theme_color_override("font_color" if state=="normal" else "font_"+state+"_color",ink)
    item.custom_minimum_size.y=roundf((40 if date_cell else 46)*dp)
    item.add_theme_font_size_override("font_size",roundi(16*dp))
    item.end_bulk_theme_override()

# All calendar cells with the same state share immutable surfaces.
var _surfaces:Dictionary={}
func _make_surfaces(accent:bool,destructive:bool,date_cell:bool) -> Dictionary:
    var radius:=Tokens.CONTROL_RADIUS if date_cell else Tokens.ROW_RADIUS
    var tint:=Color("096ffa") if not destructive else Color("f0424f")
    var regular: Color=Color(1,1,1,.12) if dark else Color(1,1,1,.54)
    if reduced: regular=Color("333443") if dark else Color("e7e9ef")
    var result:Dictionary={}
    for state in ["normal","focus","hover","pressed","hover_pressed","disabled"]:
        var style:=StyleBoxFlat.new()
        var color:=tint if accent else regular
        if state=="hover": color=color.lightened(.1)
        if state in ["pressed","hover_pressed"]: color=color.darkened(.16)
        if state=="disabled": color.a=.24
        if state=="focus":
            color=Color.TRANSPARENT;style.set_border_width_all(maxi(1,roundi(2*dp)));style.border_color=Color(.15,.52,1,.62)
        style.set_corner_radius_all(roundi(radius*dp))
        style.set_content_margin_all(0);style.bg_color=color
        result[state]=style
    return result

func configure(density: float,prefs: Dictionary) -> void:
    if dp!=density or dark!=prefs.dark or reduced!=prefs.reduce_transparency:_surfaces.clear()
    dp=density;dark=prefs.dark;reduced=prefs.reduce_transparency
    _layout()

func _layout() -> void:
    page.add_theme_constant_override("separation",roundi(14*dp))
    tabs.add_theme_constant_override("separation",roundi(5*dp))
    add_theme_constant_override("separation",roundi(22*dp))
    for i in _tab_buttons.size(): _style(_tab_buttons[i],i==active)
    if active==0:
        for i in _month_controls.size():
            var item:=_month_controls[i]
            _style(item)
            if i<2:
                item.custom_minimum_size=Vector2.ONE*44*dp
                item.icon=Icons.symbol("back" if i==0 else "next",roundi(19*dp))
                item.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        header.add_theme_font_override("font",Tokens.emphasis_font())
        header.add_theme_font_size_override("font_size",roundi(20*dp))
        date_label.add_theme_font_size_override("font_size",roundi(19*dp))
        for day in _week: day.add_theme_font_size_override("font_size",roundi(13*dp))
        _show_dates()
    else:
        _digits.add_theme_font_override("font",Tokens.heading_font())
        _digits.custom_minimum_size.y=104*dp
        if is_instance_valid(_picker) and active==2:
            _picker.add_theme_constant_override("separation",roundi(9*dp))
            for item in _timers: _style(item)
            for item in _units: item.add_theme_font_size_override("font_size",roundi(24*dp))
        _show_actions()
        _fit_digits()

func choose(index: int) -> void:
    if index not in [0,1,2]: return
    for child in page.get_children():
        page.remove_child(child);child.queue_free()
    _dates.clear();_week.clear();_month_controls.clear();_timers.clear();_units.clear()
    _picker=null;_laps=null;_displayed=-1
    active=index
    if active==0: _build_month()
    else: _build_duration()
    _layout()
    _on_visibility()

func _build_month() -> void:
    var nav:=HBoxContainer.new();page.add_child(nav)
    var left:=_button("",nav,_shift.bind(-1));left.accessibility_name="上个月";left.size_flags_horizontal=SIZE_SHRINK_BEGIN
    header=_label(nav)
    var right:=_button("",nav,_shift.bind(1));right.accessibility_name="下个月";right.size_flags_horizontal=SIZE_SHRINK_END
    _month_controls.append(left);_month_controls.append(right)
    for week in range(-1,6):
        var row:=HBoxContainer.new()
        row.add_theme_constant_override("separation",0)
        page.add_child(row)
        if week>=0: row.add_theme_constant_override("separation",1)
        for number in 7:
            if week<0: _week.append(_label(row))
            else:
                var button:=_button("",row,_select_day.bind(week*7+number))
                _dates.append(button)
    date_label=_label(page)
    _month_controls.append(_button("今天",page,today))

func today() -> void:
    _today=Time.get_datetime_dict_from_system()
    year=_today.year;month=_today.month;selected=_today.day
    _show_dates()

func _shift(count: int) -> void:
    var offset:=clampi(12*year+month-1+count,1900*12,2101*12-1)
    year=floori(offset/12.0);month=offset%12+1
    selected=mini(selected,Face.month_length(year,month))
    _show_dates()

func _select_day(index: int) -> void:
    var value:=index-Face.first_weekday(year,month)+1
    if value<1 or value>Face.month_length(year,month): return
    selected=value;_show_dates()

func _show_dates() -> void:
    var english:=TranslationServer.get_locale().begins_with("en")
    var first:=Face.first_weekday(year,month)
    var length:=Face.month_length(year,month)
    header.text="%d年 %d月"%[year,month] if not english else "%s %d"%[["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][month-1],year]
    for i in 7: _week[i].text=("MTWTFSS" if english else "一二三四五六日")[i]
    for i in _dates.size():
        var number:=i-first+1
        var button:=_dates[i]
        var valid:=number>0 and number<=length
        var current: bool=_today.year==year and _today.month==month and number==_today.day
        button.disabled=not valid
        button.text=str(number) if valid else ""
        button.modulate.a=1 if valid else 0
        button.accessibility_name="%d-%02d-%02d"%[year,month,number] if valid else ""
        _style(button,number==selected or current,current,true)
        button.get_parent().visible=i<35 or first+length>35
    var stamp:=Time.get_unix_time_from_datetime_dict({"year":year,"month":month,"day":selected})
    date_label.text=preload("res://scripts/localization.gd").date_text(Time.get_date_dict_from_unix_time(stamp))
    _month_controls[0].disabled=year==1900 and month==1
    _month_controls[1].disabled=year==2100 and month==12

func _build_duration() -> void:
    _digits=_label(page)
    _digits.resized.connect(_fit_digits)
    _readout=_label(page);_readout.theme_type_variation="StartCaption"
    if active==2:
        _picker=HBoxContainer.new();page.add_child(_picker)
        for i in 3:
            var column:=VBoxContainer.new();column.size_flags_horizontal=SIZE_EXPAND_FILL;_picker.add_child(column)
            var up:=_button("+",column,_adjust.bind(i,1))
            var number:=_label(column)
            _units.append(number)
            var down:=_button("−",column,_adjust.bind(i,-1))
            var title: String=["小时","分钟","秒"][i]
            up.accessibility_name="增加"+title;down.accessibility_name="减少"+title
            _timers.append(up);_timers.append(down)
            _label(column,title).theme_type_variation="StartCaption"
    var actions:=HBoxContainer.new();page.add_child(actions)
    _secondary=_button("重置",actions,_reset)
    _main=_button("开始",actions,_toggle)
    if active==1:
        _laps=VBoxContainer.new();page.add_child(_laps)
        _display_laps()
    _update_digits()

func _display_laps() -> void:
    for label in _laps.get_children(): _laps.remove_child(label);label.queue_free()
    for i in range(laps.size()-1,-1,-1):
        var stamp:=laps[i]-(laps[i-1] if i>0 else 0)
        _label(_laps,"%02d       %s       %s"%[i+1,_stamp(stamp,true),_stamp(laps[i],true)])

func _adjust(index: int,amount: int) -> void:
    if deadline>=0: return
    var seconds: int=[3600,60,1][index]
    duration=clampi(duration+amount*seconds,0,359999);remaining=duration*1000
    expired=false;_displayed=-1;_update_digits();_show_actions()

func _toggle() -> void:
    var now:=Time.get_ticks_msec()
    if active==1:
        if stopwatch_started>=0: stopwatch_saved+=now-stopwatch_started;stopwatch_started=-1
        else: stopwatch_started=now
    else:
        if deadline>=0:
            remaining=maxi(0,deadline-now);deadline=-1
        else:
            if remaining<=0: remaining=duration*1000
            if remaining<=0: return
            expired=false;deadline=now+remaining
    _displayed=-1;_update_digits();_show_actions();_on_visibility()

func _reset() -> void:
    if active==1:
        if stopwatch_started>=0:
            if laps.size()<99: laps.append(stopwatch_saved+Time.get_ticks_msec()-stopwatch_started);_display_laps()
        else:
            stopwatch_saved=0;laps.clear();_display_laps()
    else:
        deadline=-1;remaining=duration*1000;expired=false
    _displayed=-1;_show_actions();_update_digits();_on_visibility()

func _show_actions() -> void:
    var running:=stopwatch_started>=0 if active==1 else deadline>=0
    _main.text="暂停" if running else "开始"
    _main.disabled=active==2 and duration==0
    _secondary.text="计次" if running and active==1 else "重置"
    _secondary.disabled=running and active==1 and laps.size()>=99
    _style(_main,true,running);_style(_secondary)
    _readout.text="秒表" if active==1 else ("计时结束" if expired else "计时器")
    if active==2:
        _picker.visible=not running
        for i in 3: _units[i].text="%02d"%[floori(duration/3600.0),floori(duration/60.0)%60,duration%60][i]

func _stamp(value: int,precise: bool) -> String:
    var seconds:=floori(value*.001) if precise else ceili(value*.001)
    var base:="%02d:%02d"%[floori(seconds/60.0)%60,seconds%60]
    if seconds>=3600: base="%02d:"%floori(seconds/3600.0)+base
    if precise: base+=".%02d"%(floori(value*.1)%100)
    return base

func _fit_digits() -> void:
    if not is_instance_valid(_digits): return
    var width:=maxf(1,Tokens.heading_font().get_string_size(_digits.text,HORIZONTAL_ALIGNMENT_LEFT,-1,100).x)
    _digits.add_theme_font_size_override("font_size",maxi(14,mini(roundi(66*dp),floori(_digits.size.x*98/width))))

func _update_digits() -> void:
    if active==0 or not is_instance_valid(_digits): return
    var now:=Time.get_ticks_msec()
    var value: int=(stopwatch_saved+(now-stopwatch_started if stopwatch_started>=0 else 0)) if active==1 else (remaining if deadline<0 else maxi(0,deadline-now))
    var tick:=floori(value/10.0) if active==1 else ceili(value*.001)
    if tick==_displayed: return
    _displayed=tick
    var text:=_stamp(value,active==1)
    var changed:=text.length()!=_digits.text.length()
    _digits.text=text
    if changed: _fit_digits()

# Shared monotonic deadline. No extra running timer in the Home scene.
func toggle_tile_timer() -> void:
    if active==2 and not expired and duration>0:_toggle()

func home_countdown() -> Vector2i:
    if deadline<0 or duration<=0: return Vector2i.ZERO
    return Vector2i(maxi(0,ceili((deadline-Time.get_ticks_msec())*.001)),duration)


func _on_visibility() -> void:
    set_process(deadline>=0 or (is_visible_in_tree() and (stopwatch_started>=0 or active==0)))
    if is_visible_in_tree(): _update_digits()

func _process(_delta: float) -> void:
    var now:=Time.get_ticks_msec()
    if deadline>=0 and now>=deadline:
        deadline=-1;remaining=0;expired=true
        if active==2: _show_actions()
        _on_visibility();elapsed.emit()
    if not is_visible_in_tree(): return
    if active==0:
        if now<_next_update: return
        _next_update=now+10000
        var date:=Time.get_date_dict_from_system()
        if date.day!=_today.day or date.month!=_today.month or date.year!=_today.year: _today=date;_show_dates()
    else: _update_digits()

# SPDX-License-Identifier: GPL-3.0-only
extends VBoxContainer
## Reuse the clock's local month and keyboard navigation. The extra date
## calculator counts civil days, so a DST boundary is still exactly one day.
const Month=preload("res://scripts/clock_app.gd")
const Text=preload("res://scripts/start_visual_tokens.gd")
const Local=preload("res://scripts/localization.gd")
const Light=preload("res://scripts/phone_feedback.gd")
const Facet=preload("res://scripts/phone_facet.gd")
const Widgets=preload("res://scripts/phone_settings_widgets.gd")
var month:=Month.new()
var _summary:=VBoxContainer.new()
var _range:=HBoxContainer.new()
var _days:=Label.new()
var _work:=Label.new()
var _from:=Button.new()
var _to:=Button.new()
var _quiet:=false
var _dark:=true
var _solid:=false
var _unit:=1.
var dates:=[0,0]
var index:=0
var _change:Tween

static func epoch(year:int,number:int,day:int) -> int:
    return Time.get_unix_time_from_datetime_dict({"year":year,"month":number,"day":day})

static func interval(a:int,b:int) -> Vector2i:
    var start:=mini(a,b)
    var days:=floori(float(absi(a-b))/86400.)
    var weekdays:=floori(days/7.)*5
    # Exclude the starting day, include the ending day. No inferred holidays.
    var first:int=Time.get_date_dict_from_unix_time(start).weekday
    for i in days%7:
        if (first+i+1)%7 in [1,2,3,4,5]:weekdays+=1
    return Vector2i(days,weekdays)

func _init() -> void:
    name="Calendar"
    size_flags_horizontal=SIZE_EXPAND_FILL
    add_child(_summary)
    _summary.add_child(_days)
    _summary.add_child(_work)
    for copy in [_days,_work]:
        copy.clip_text=true
        copy.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    _days.add_theme_font_override("font",Text.emphasis_font())
    add_child(_range)
    for button:Button in [_from,_to]:
        button.name="RangeFrom" if button==_from else "RangeTo"
        button.size_flags_horizontal=SIZE_EXPAND_FILL
        button.clip_text=true
        button.pressed.connect(_edit.bind(0 if button==_from else 1))
        _range.add_child(button)
    month.tabs.hide()
    add_child(month)
    for b:Button in month._dates:b.pressed.connect(_accept)
    month._month_controls[2].pressed.connect(_accept)
    for b:Button in month._month_controls.slice(0,2):b.pressed.connect(_reveal.bind(month.page))
    var today:=epoch(month.year,month.month,month.selected)
    dates=[today,today]

func reset_today() -> void:
    month.today()
    var today:=epoch(month.year,month.month,month.selected)
    dates=[today,today]
    _show_interval()

func show_day(year:int,number:int,day:int) -> void:
    if year<1900 or year>2100 or number<1 or number>12 or day<1 or day>Month.Face.month_length(year,number):return
    var stamp:=epoch(year,number,day)
    dates=[stamp,stamp]
    _edit(0)

func configure(unit:float,prefs:Dictionary) -> void:
    _quiet=prefs.reduce_motion
    _dark=prefs.dark
    _solid=prefs.reduce_transparency
    _unit=unit
    month.configure(unit,prefs)
    add_theme_constant_override("separation",roundi(13*unit))
    _range.add_theme_constant_override("separation",roundi(9*unit))
    _summary.add_theme_constant_override("separation",roundi(3*unit))
    _days.add_theme_font_size_override("font_size",roundi(25*unit))
    _days.add_theme_color_override("font_color",Facet.COOL if _dark else Facet.DAY)
    _work.add_theme_font_size_override("font_size",roundi(13*unit))
    _days.custom_minimum_size.y=48*unit
    _days.vertical_alignment=VERTICAL_ALIGNMENT_BOTTOM
    _work.custom_minimum_size.y=37*unit
    _work.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    Facet.paint(_summary,unit,_dark,_solid,_quiet,false,12,.79)
    for button:Button in month._dates+month._month_controls:
        Light.attach(button,4*unit,_quiet)
    for b:Button in [_from,_to]:
        for state in ["normal","hover","pressed","disabled","focus"]:
            var box:=StyleBoxFlat.new()
            box.bg_color=Color.TRANSPARENT
            if state=="focus":
                box.border_color=Facet.COOL if _dark else Facet.DAY
                box.set_border_width_all(maxi(1,roundi(_unit)))
            b.add_theme_stylebox_override(state,box)
        b.add_theme_font_size_override("font_size",roundi(14*unit))
        b.custom_minimum_size.y=55*unit
        Light.attach(b,3*unit,_quiet)
    _show_interval()

func _edit(side:int) -> void:
    index=side
    var date:=Time.get_date_dict_from_unix_time(dates[index])
    month.year=date.year
    month.month=date.month
    month.selected=date.day
    month._show_dates()
    _show_interval()
    _reveal(month.page)

func _accept() -> void:
    dates[index]=epoch(month.year,month.month,month.selected)
    if index==0:index=1
    _show_interval()
    _reveal(_summary)

func _show_interval() -> void:
    var span:=interval(dates[0],dates[1])
    _days.text=Local.text("相隔 %d 天")%span.x
    _work.text=Local.text("其中周一至周五 %d 天")%span.y
    for i in 2:
        var b:Button=_from if i==0 else _to
        var caption:=Local.text("起始日期" if i==0 else "结束日期")
        var date:=Time.get_date_string_from_unix_time(dates[i])
        b.text=caption+"\n"+date
        b.accessibility_name=caption+" "+date
        b.add_theme_color_override("font_color",(Facet.COOL if _dark else Facet.DAY) if i==index else Color.WHITE if _dark else Color("192335"))
        Facet.paint(b,_unit,_dark,_solid,_quiet,i==index,8,.78)

func _reveal(item:Control) -> void:
    if _change!=null and _change.is_valid():_change.kill()
    for card in [month.page,_summary]:
        card.scale=Vector2.ONE
        card.modulate.a=1.
    if _quiet or not is_visible_in_tree():return
    item.pivot_offset=item.size*.5
    item.scale=Vector2.ONE*.955
    item.modulate.a=.67
    _change=create_tween().set_parallel()
    _change.tween_property(item,"scale",Vector2.ONE,.31).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
    _change.tween_property(item,"modulate:a",1.,.18)

# FVPROV1 5952 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIxN2RiNjAyMjQ1ZjBlYjBhZjFkZDM4MTA5OGM0MzM5Yjk0N2Q1N2U4MzA4NGRiYjA3Y2M3ZTIwM2QxM2IzZjM4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2NhbGVuZGFyX2FwcC5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjNlOWFlMWFhOWQ1ZGRmNjJkZmE0MzkzYWI3MGE4OTc1MzQwODc1YmY5YjA1NmJjZmQ0Nzc5YWQ2YjNkNzg3ZTAyYjEzM2ZkN2Y2Mjg1OTc0YmZmYzVhYWZkZjJjZGE2ZTQzMWUzZjFhNmZkNTVhNWQ3YTQ5NmEyNTZhMThkNjA2In1dfV0= FVPROV1-END

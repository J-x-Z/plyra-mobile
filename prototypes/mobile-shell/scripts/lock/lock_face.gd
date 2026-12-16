# SPDX-License-Identifier: GPL-3.0-only
extends Control
## All numerals stay at native output resolution, including on a scaled GPU pass.
const Fonts=preload("res://scripts/start_visual_tokens.gd")
const Style=preload("res://scripts/mobile_theme.gd")
const INK:=Color("f0f9f5")
const MINT:=Color("abf5d3")
const DIM:=Color("b1c9c8")
const KEYS:=["1","2","3","4","5","6","7","8","9","back","0","erase"]
var body:=Fonts.body_font()
var clock:=SystemFont.new()
var safe:=Rect2()
var unit:=1.
var dim:=false
var preview:=false
var english:=false
var active:=""
var intro:=1.
var lift:=0.
var offset:=Vector2.ZERO
var opening:=0.
var progress:=0.
var title:=""
var hint:=""
var count:=0
var error:=0.
var waiting:=false
var wave:=Vector4.ZERO
var keys:Dictionary={}
var center:=Vector2.ZERO
var _plate:=Style.flat(Color("ecfff412"),12,0)
var _selected:=Style.flat(Color("b7ffdb40"),12,0)
var _pad:=Rect2()
var _wide:=false

func _init()->void:
    mouse_filter=MOUSE_FILTER_IGNORE
    clock.font_weight=300
    clock.font_names=PackedStringArray(Fonts.FONT_FAMILIES)

func fit(bounds:Rect2,dp:float)->void:
    safe=bounds
    _wide=safe.size.x>safe.size.y*1.10
    unit=minf(dp,minf(safe.size.x/290.,safe.size.y/(255. if _wide else 456.)))
    unit=maxf(.25,unit)
    center=safe.position+safe.size*Vector2(.72 if _wide else .5,.5 if _wide else .545)
    var extent:=safe.size*Vector2(.52 if _wide else .88,.91 if _wide else .56)
    var cell:=minf(extent.x/3.,minf(extent.y/4.*1.19,98.*unit))
    var high:=minf(cell*.94,extent.y/4.)
    var box:=Vector2(3.*cell,4.*high)
    var middle:=safe.position+safe.size*Vector2(.723 if _wide else .5,.5 if _wide else .65)
    _pad=Rect2(middle-box*.5,box)
    keys.clear()
    for i in 12:
        var at:=_pad.position+Vector2(i%3,floori(i/3.))*Vector2(cell,high)
        keys[KEYS[i]]=Rect2(at,Vector2(cell,high)).grow(-3*unit)
    for item in [_plate,_selected]:
        item.set_corner_radius_all(maxi(4,roundi(cell*.24)))
        item.set_border_width_all(maxi(1,roundi(unit*.55)))
        item.border_color=Color("d1f4ef18")
        item.corner_detail=10
    queue_redraw()

func key_at(p:Vector2)->String:
    for key in keys:
        if keys[key].has_point(p):return key
    return ""

func _text(label:String,at:Vector2,points:float,ink:Color,thin:=false,limit:=0.)->void:
    if label.is_empty():return
    var font:Font=clock if thin else body
    var height:=maxi(1,roundi(points*unit))
    var width:=font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,height).x
    if limit>0. and width>limit:
        height=maxi(1,floori(height*limit/width))
        width=font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,height).x
    var origin:=Vector2(-width*.5,(font.get_ascent(height)-font.get_descent(height))*.5)
    draw_string(font,(at+origin).round(),label,HORIZONTAL_ALIGNMENT_LEFT,-1,height,ink)

func _lock(at:Vector2)->void:
    var r:=4.7*unit
    var free:=smoothstep(.0,.155,opening)
    var hinge:=at-Vector2(r,1.4*unit)
    draw_arc(hinge+Vector2(r,0).rotated(-free*.95),r,PI-free*.95,TAU-free*.95,24,INK,1.7*unit,true)
    var bar:=Style.flat(Color.TRANSPARENT,roundi(2.5*unit),0)
    bar.set_border_width_all(maxi(1,roundi(1.65*unit)))
    bar.border_color=INK
    draw_style_box(bar,Rect2(at-Vector2(7.,2.)*unit,Vector2(14,10.5)*unit))
    draw_circle(at+Vector2(0,3)*unit,1.25*unit,INK,true,-1,true)

func _cover()->void:
    var dt:=Time.get_datetime_dict_from_system()
    var time:="%02d:%02d"%[dt.hour,dt.minute]
    var day:String="星期"+["日","一","二","三","四","五","六"][dt.weekday]
    var date:="%d 月 %d 日   %s"%[dt.month,dt.day,day]
    if english:date=["Sun","Mon","Tue","Wed","Thu","Fri","Sat"][dt.weekday]+", "+["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][dt.month-1]+" "+str(dt.day)
    var x:=safe.position.x+safe.size.x*(.255 if _wide else .5)
    var y:=safe.position.y+safe.size.y*(.39 if _wide else .174)
    var width:=safe.size.x*(.41 if _wide else .80)
    var em:=minf(width/unit*.40,minf(112.,safe.size.y/unit*.171))
    _lock(Vector2(x,y-em*unit*.78))
    _text(time,Vector2(x,y),em,INK,true,width)
    _text(date,Vector2(x,y+em*unit*.74),18,DIM,false,width)
    if preview:
        # Keep the trace pinned to the moving optical centre.
        draw_set_transform(offset)
        var span:=minf(23*unit,minf(size.x,size.y)*.058)
        var points:=PackedVector2Array()
        for i in 65:
            var t:=i/32.-1.
            var signal_value:=sin(6.9*t+wave.x*1.6)+.56*sin(t*14.2+wave.y*1.4)+.22*sin(t*23.+wave.w)
            points.append(center+Vector2(t*span,signal_value*span*(.34+.12*progress)*(1.-absf(t))))
        draw_polyline(points,Color(MINT,.91),maxf(1.5,1.7*unit),true)
    draw_set_transform(Vector2(0,(1.-intro)*16.*unit+offset.y*1.67))
    var tip:=Vector2(x,safe.end.y-(39.+lift*10.)*unit)
    draw_polyline(PackedVector2Array([tip+Vector2(-8,5)*unit,tip,tip+Vector2(8,5)*unit]),INK,unit*1.7,true)

func _keypad()->void:
    var middle:=safe.position+safe.size*Vector2(.225 if _wide else .5,.49 if _wide else .22)
    if not _wide:middle.y=minf(middle.y,_pad.position.y-96*unit)
    var limit:=safe.size.x*(.40 if _wide else .9)
    _lock(middle-Vector2.DOWN*54*unit)
    _text(title,middle,23,INK,false,limit)
    var shake:=sin(error*PI*3)*error*5.*unit
    var dots:=middle+Vector2(shake,35*unit)
    for i in 6:
        var p:=dots+Vector2((i-2.5)*21.*unit,0.)
        var tint:=Color("ffaf9d") if error>.01 else MINT
        if count>i:draw_circle(p,4.3*unit,tint,true,-1,true)
        else:draw_arc(p,4*unit,0,TAU,24,Color(DIM,.78),1.4*unit,true)
    _text(hint,middle+Vector2(0,73)*unit,14,Color("ffbfab") if error>0 else DIM,false,limit)
    for key in KEYS:
        var rect:Rect2=keys[key]
        var p:=rect.get_center()
        var pressed:bool=active==key
        if pressed or key not in ["back","erase"]:draw_style_box(_selected if pressed else _plate,rect)
        var ink:=Color(INK,.42) if waiting else INK
        if key=="back":_text("Back" if english else "返回",p,16,DIM)
        elif key=="erase":
            var path:=PackedVector2Array()
            for v:Vector2 in [Vector2(-12,0),Vector2(-5,-8),Vector2(11,-8),Vector2(11,8),Vector2(-5,8),Vector2(-12,0)]:
                path.append(p+v*unit)
            draw_polyline(path,ink,1.65*unit,true)
            for j in [-1.,1.]:draw_line(p+Vector2(0,3*j)*unit,p+Vector2(6,-3*j)*unit,ink,1.65*unit,true)
        else:_text(key,p,30,ink,true)

func _draw()->void:
    var rise:=safe.size.y*.032*smoothstep(0.,.37,opening)
    draw_set_transform(Vector2(0,(1.-intro)*16.*unit+offset.y*.27-rise))
    if dim:_keypad()
    else:_cover()

# FVPROV1 6677 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI5MWQ0MmQ4ODM5YzBmNWRmMTIwY2U5Y2Q4OWEzNzg3YzIxNjBjZTU3YWY1ZmRmNDRjNWE4ODEyMjA2YTg2OWNjIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2xvY2svbG9ja19mYWNlLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiNDJjMzQxZDBhYzEyYzkyZTU4NTM5MjcyNjFjZjMwMWRkOTAyZDVkNTMwZWIzYzg0OWZkYTdmZTFkMjA0YjhhNjkwZGZhMjVjNTlhZDdhMTY0N2JhNjAxODYzNDJiZDIwODUzNmZlNGU3ODhlNzQ2Y2I3YTZmMGExNGZkY2FlMGIifV19XQ== FVPROV1-END

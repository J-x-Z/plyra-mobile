# SPDX-License-Identifier: GPL-3.0-only
extends Control
## Small paper-cut sky. A sun or moon, moving banks of fog, and a
## hand-shaped ridge, driven by the selected forecast, never random stars.
var code:=-1
var day:=true
var _phase:=0.
var _time:=0.
var guard:=Callable()
var _quiet:=false

func _init()->void:
    mouse_filter=MOUSE_FILTER_IGNORE
    visibility_changed.connect(_motion)
    set_process(false)

func show_sky(wmo:int,daylight:bool,reduced:bool,active:Callable)->void:
    code=wmo;day=daylight;_quiet=reduced;guard=active
    _motion()
    queue_redraw()

func _motion()->void:
    set_process(is_visible_in_tree() and not _quiet)

func _process(delta:float)->void:
    if not guard.is_valid() or not guard.call():return
    _time+=minf(delta,.1)
    if _time<.05:return
    _phase=fmod(_phase+_time,TAU*100.)
    _time=0.
    queue_redraw()

func _ridge(points:Array,shade:Color,offset:=0.)->void:
    var polygon:=PackedVector2Array()
    for i in range(0,points.size(),2):
        polygon.append(Vector2(points[i]+offset,points[i+1])*size)
    polygon.append(Vector2(size.x,size.y))
    polygon.append(Vector2(0,size.y))
    draw_colored_polygon(polygon,shade)

func _draw()->void:
    if minf(size.x,size.y)<5:return
    var dark:=not day or code>=45
    var snow:=code in [71,73,75,77,85,86]
    var rain:=code>=51 and not snow
    var cloud:=code==3 or code>=45
    var high:=Color("102237") if dark else Color("204355")
    var low:=Color("416170") if dark else Color("d69e72") if code<=1 else Color("6e999d")
    _wash(Rect2(Vector2.ZERO,size),high,low,false)
    var center:=size*Vector2(.756,.37+.033*sin(_phase*.35))
    var r:=minf(size.x*.15,size.y*.216)
    var light:=Color("b9e4f5") if dark else Color("ffdfab")
    for i in 10:
        draw_circle(center,r*(2.15-i*.114),Color(light,.022),true,-1.,true)
    draw_circle(center,r,Color(light,.58 if cloud else .94),true,-1.,true)
    if not day:draw_circle(center-Vector2(.34,.21)*r,r*.87,high.lerp(low,.32),true,-1.,true)
    var drift:=.06*sin(_phase*.28)
    if code!=0:
        for i in 4:
            var pos:=size*Vector2(.72+.11*cos(_phase*.32+i*2.4),.35+.075*i)
            var length:=size.x*(.11+.033*i)
            draw_line(pos-Vector2(length,0),pos+Vector2(length*.82,0),Color("d6e4ea",.23 if cloud else .14),3.6+i*1.6,true)
    _ridge([-.11,.78,.13,.54,.25,.69,.39,.53,.48,.66,.67,.41,.89,.72,1.11,.48],Color("314d58"),drift)
    _ridge([0,.58,.09,.62,.23,.77,.35,.67,.5,.79,.82,.52,1.,.71],Color("223c47"))
    _ridge([0,.69,.2,.81,.38,.76,.61,.89,.86,.72,1.,.68],Color("112b36"))
    if rain or snow:
        for i in 28:
            var p:=size*Vector2(fposmod(.12+i*.473+.01*sin(_phase+i),.56)+.44,fposmod(i*.873+_phase*(.14 if snow else .54),1.)*.72)
            if snow:draw_circle(p,1.4,Color(light,.6))
            else:draw_line(p,p+Vector2(-2.5,6.5),Color(light,.41),1.,true)
    _wash(Rect2(0,0,size.x*.69,size.y),Color(.027,.07,.104,.64),Color(.027,.07,.104,0),true)

func _wash(bounds:Rect2,a:Color,b:Color,horizontal:bool)->void:
    var p:=bounds.position
    var q:=bounds.end
    var corners:=PackedVector2Array([p,Vector2(q.x,p.y),q,Vector2(p.x,q.y)])
    draw_polygon(corners,PackedColorArray([a,b,b,a] if horizontal else [a,a,b,b]))

# FVPROV1 3253 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJhZTRkZTVkMzU0OGJjNGI0MTlmZWQ0YjYzMjg1MmQ1MGI2NWE5YTE4OGJiY2Y0MzRiY2RlMzJjMDI0MDc3MTIwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2hhbmRzZXQvd2VhdGhlcl9zY2VuZS5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImRlYzVjYzI4Y2FjMjI4NTBlMGQzNTFjMzkwOTY1ZDI3ZDY3ODM3NmQzZmQ5MTFjMWQzZTNiMWY1Mzc5MTQ5YTlkODFlYzgxY2U4ZjU0Y2M0NTc2YmQxMDQ5NjdhYmZhODVkZmY2NmQyZGNkN2Q1NmE5Yzk1NjRhOWE4NDk2YzBlIn1dfV0= FVPROV1-END

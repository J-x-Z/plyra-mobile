# SPDX-License-Identifier: GPL-3.0-only
extends Control
## Small readouts and a full history use the same samples and colour mapping.
## Never generate interpolated samples or a decorative waveform.
const Feed=preload("res://scripts/performance_feed.gd")
const Text=preload("res://scripts/start_visual_tokens.gd")
const Local=preload("res://scripts/localization.gd")
const Facet=preload("res://scripts/phone_facet.gd")
const NAMES:={"ram":"内存使用","cpu":"处理器","temp":"温度","step":"帧耗时","fps":"桌面帧率","heap":"引擎内存"}
const COLORS:={"cpu":"a7e2cf","ram":"b6cbd8","temp":"e4c49b","step":"b6cbd8","fps":"a7e2cf","heap":"e4c49b"}
const SHORT:={"cpu":"CPU","ram":"RAM","temp":"°C","step":"ms","fps":"FPS","heap":"MiB"}
const GIB:=1073741824.
var feed:Feed
var metric:=""
var _dp:=1.
var _dark:=true
var _quiet:=false
var _reveal:=1.
var _motion:Tween
var _ink:=Color.WHITE
var _soft:=Color.WHITE
var _prefs:Array=[]
var _tasks:=0

func set_tasks(count:int) -> void:
    if count==_tasks:return
    _tasks=count
    queue_redraw()

func _init() -> void:
    mouse_filter=MOUSE_FILTER_IGNORE
    resized.connect(queue_redraw)
    visibility_changed.connect(_visible)

func bind(source:Feed,kind:="") -> void:
    feed=source
    metric=kind
    if metric.is_empty():feed.watch(self)
    feed.updated.connect(_read)
    _read()

func configure(dp:float,dark:bool,opaque:bool,quiet:bool) -> void:
    if _prefs==[dp,dark,opaque,quiet]:return
    _prefs=[dp,dark,opaque,quiet]
    _dp=dp
    _dark=dark
    _quiet=quiet
    _ink=Color("eff3f0") if dark else Color("102033")
    _soft=Color("b5c2c0") if dark else Color("485754")
    if not metric.is_empty():
        custom_minimum_size.y=dp*162
        Facet.paint(self,dp,dark,opaque,quiet,false,12,.8)
    _visible()

func _visible() -> void:
    if _motion!=null and _motion.is_valid():_motion.kill()
    _reveal=1.
    if is_visible_in_tree() and not _quiet:
        _reveal=0.
        _motion=create_tween()
        _motion.tween_method(func(p:float):
            _reveal=p
            queue_redraw(),0.,1.,.54).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
    queue_redraw()

func _read() -> void:
    if feed.samples.is_empty():return
    var row:Dictionary=feed.samples.back()
    if metric.is_empty():
        var words:=PackedStringArray()
        for key:String in select(row):
            words.append(Local.text(NAMES[key])+" "+reading(row,key,true))
        if get_parent() is Button:get_parent().accessibility_description=" · ".join(words)
    else:
        visible=row.has(metric) or (metric=="cpu" and row.has("ram"))
        if visible:accessibility_name=Local.text(NAMES[metric])+" "+reading(row,metric,true)
    if is_visible_in_tree():queue_redraw()

static func select(row:Dictionary) -> Array:
    if row.has("ram"):return ["cpu","ram","temp" if row.has("temp") else "fps"]
    var result:=["fps","step"]
    if row.has("heap"):result.append("heap")
    return result

static func reading(row:Dictionary,key:String,full:=false) -> String:
    if not row.has(key):return "—"
    match key:
        "cpu":return "%d%%"%roundi(row.cpu*100.)
        "ram":return ("%.1f / %.1f GiB"%[row.used/GIB,row.total/GIB]) if full else "%d%%"%roundi(row.ram*100.)
        "temp":return "%.1f"%row.temp+(" °C" if full else "")
        "fps":return str(int(row.fps))+(" FPS" if full else "")
        "step":return "%.1f"%row.step+(" ms" if full else "")
        "heap":return "%.0f"%(row.heap/1048576.)+(" MiB" if full else "")
    return "—"

func _color(key:String) -> Color:
    var tint:=Color(COLORS[key])
    return tint if _dark else tint.darkened(.48)

func _word(label:String,x:float,y:float,w:float,pt:int,ink:Color,right:=false,bold:=false) -> void:
    var font:=Text.emphasis_font() if bold else Text.body_font()
    var points:=maxi(1,roundi(pt*_dp))
    var baseline:=y*_dp+.5*(font.get_ascent(points)-font.get_descent(points))
    draw_string(font,Vector2(x*_dp,baseline).round(),label,HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT,maxf(1,w*_dp),points,ink)

func _line(a:Vector2,b:Vector2,ink:Color,width:=1.) -> void:
    draw_line(a*_dp,b*_dp,ink,maxf(width*_dp,1.),true)

func _ceiling(key:String) -> float:
    if key in ["ram","cpu"]:return 1.
    if key=="temp":return 120.
    var high:=1.
    for point in feed.samples:high=maxf(high,point.get(key,0.))
    if key=="fps":return ceilf(high/30.)*30.
    if key=="heap":return ceilf(high/(64.*1048576.))*64.*1048576.
    return ceilf(high/10.)*10.

# Up to 12 s of actual readings. Leave gaps on missing data. With only
# one sample available, show its scale as a level rather than a fake trace.
func _history(row:Dictionary,key:String,tint:Color,left:float,right:float,bottom:float,rise:float) -> void:
    _line(Vector2(left,bottom),Vector2(right,bottom),Color(_soft,.17),2.)
    if not row.has(key):return
    var span:=_ceiling(key)
    var last:=Vector2(-1.,0.)
    var connected:=false
    var start:float=maxf(feed.samples[0]["when"],row["when"]-12000.)
    var duration:=maxf(1.,row["when"]-start)
    for point:Dictionary in feed.samples:
        if point["when"]<start:continue
        if not point.has(key):
            last.x=-1.
            continue
        var fraction:=clampf(point[key]/span,0.,1.)*_reveal
        var x:=lerpf(left,right,(point["when"]-start)/duration)
        var pos:=Vector2(x,bottom-2.-fraction*rise)
        if last.x>=0. and x>last.x:
            var quad:=PackedVector2Array([last*_dp,pos*_dp,Vector2(x,bottom)*_dp,Vector2(last.x,bottom)*_dp])
            draw_polygon(quad,PackedColorArray([Color(tint,.26),Color(tint,.26),Color(tint,.02),Color(tint,.02)]))
            _line(last,pos,tint,1.65)
            connected=true
        last=pos
    if connected:
        draw_circle(last*_dp,2.2*_dp,tint,true,-1,true)
    else:
        var level:=clampf(row[key]/span,0.,1.)*_reveal
        if level>0.:_line(Vector2(left,bottom),Vector2(lerpf(left,right,level),bottom),tint,2.6)

func _compact(row:Dictionary,w:float,h:float) -> void:
    var edge:=16. if w>=340. else 12.
    var gap:=20. if w>=340. else 12.
    var small:=w<326.
    var title_y:=22. if h>=125. else 18.
    var title:=Local.text("状态概览")
    var title_pt:=16 if small else 18
    var title_width:=Text.emphasis_font().get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(title_pt*_dp)).x/_dp
    var tasks:=Local.text("%d 个后台任务")%_tasks
    var avail:=w-2.*edge-24.
    _word(title,edge,title_y,avail,title_pt,_ink,false,true)
    var pt:=11 if small else 13
    if Text.body_font().get_string_size(tasks,HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(pt*_dp)).x/_dp+title_width+6.<avail:
        _word(tasks,edge,title_y,avail,pt,_soft,true)
    _line(Vector2(w-edge-5,title_y-4),Vector2(w-edge,title_y),_soft,1.45)
    _line(Vector2(w-edge,title_y),Vector2(w-edge-5,title_y+4),_soft,1.45)
    var keys:=select(row)
    var pitch:=(w-2.*edge+gap)/keys.size()
    var name_y:=title_y+(h-title_y)*.25
    var num_y:=title_y+(h-title_y)*.49
    for i in keys.size():
        var key:String=keys[i]
        var left:=edge+i*pitch
        var width:=pitch-gap
        var tint:=_color(key)
        var label:=Local.text(NAMES[key])
        var label_pt:=12 if small else 13
        var measured:=Text.body_font().get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(label_pt*_dp)).x/_dp
        if measured>width:label_pt=maxi(10,floori(label_pt*width/measured))
        _word(label,left,name_y,width,label_pt,_soft)
        var value:=reading(row,key)
        var unit:="" if key in ["cpu","ram"] or not row.has(key) else SHORT[key] as String
        var unit_pt:=11 if small else 12
        var unit_width:=Text.body_font().get_string_size(unit,HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(unit_pt*_dp)).x/_dp
        var space:=width-(unit_width+5. if not unit.is_empty() else 0.)
        var num_pt:=21 if small else 25
        measured=Text.emphasis_font().get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(num_pt*_dp)).x/_dp
        if measured>space:
            num_pt=maxi(11,floori(num_pt*space/measured))
            measured=Text.emphasis_font().get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(num_pt*_dp)).x/_dp
        _word(value,left,num_y,space+1.,num_pt,_ink,false,true)
        if not unit.is_empty():_word(unit,left+minf(measured,space)+4.,num_y+3.,unit_width+2.,unit_pt,tint)
        _history(row,key,tint,left,left+width,h-13.,h*.135)

func _chart(row:Dictionary,w:float,h:float) -> void:
    var tint:=_color(metric)
    var span:=_ceiling(metric)
    var bounds:=Rect2(17,55,w-34,h-85)
    _word(Local.text(NAMES[metric]),16,22,w*.45,16,_ink,false,true)
    var pt:=14 if w<300 else 18
    _word(reading(row,metric,true),0,22,w-16,pt,tint,true,true)
    var unit:String="100%" if metric in ["cpu","ram"] else ("%d "%roundi(span/1048576. if metric=="heap" else span))+SHORT[metric]
    var details:=row.get("sensor","") as String if metric=="temp" else ""
    _word(unit,16,42,w*.48,11,_soft)
    if not details.is_empty():_word(details,w*.48,42,w*.52-16,11,_soft,true)
    for n in 5:
        var y:=bounds.position.y+bounds.size.y*(n*.25)
        _line(Vector2(17,y),Vector2(w-17,y),Color(_soft,.23 if n%2==0 else .09))
    for n in 7:
        var x:=17+bounds.size.x*(n/6.)
        _line(Vector2(x,bounds.position.y),Vector2(x,bounds.end.y),Color(_soft,.12))
    var old:=Vector2(-1,-1)
    for point:Dictionary in feed.samples:
        if not point.has(metric):
            old.x=-1
            continue
        var t:=1.-float(row.when-point.when)/60000.
        if t<0.:continue
        var pos:=Vector2(17+t*bounds.size.x,bounds.end.y-clampf(point[metric]/span,0.,1.)*bounds.size.y*_reveal)
        if old.x>=0:
            if pos.x>old.x and old.y+pos.y<2.*bounds.end.y-.1:
                var shape:=PackedVector2Array([old*_dp,pos*_dp,Vector2(pos.x,bounds.end.y)*_dp,Vector2(old.x,bounds.end.y)*_dp])
                draw_polygon(shape,PackedColorArray([Color(tint,.27),Color(tint,.27),Color(tint,.01),Color(tint,.01)]))
            _line(old,pos,Color(tint,.16),5.)
            _line(old,pos,tint,1.65)
        old=pos
    if old.x>=0.:
        draw_circle(old*_dp,5.4*_dp,Color(tint,.2),true,-1,true)
        draw_circle(old*_dp,2.6*_dp,tint,true,-1,true)
    _word("−60 s",16,h-14,70,11,_soft)
    _word(Local.text("现在"),0,h-14,w-16,11,_soft,true)

func _draw() -> void:
    if feed==null or size.x<48*_dp or size.y<40*_dp:return
    var row:Dictionary={} if feed.samples.is_empty() else feed.samples.back()
    if metric.is_empty():_compact(row,size.x/_dp,size.y/_dp)
    else:_chart(row,size.x/_dp,size.y/_dp)

# FVPROV1 10674 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI3ZTMwNzA3YmY4YTAyYzFlMTA3N2ZkZWVjZTBiNmQ1ODM3OWI0Njc5NWY4YzMzYmE1ZDUzNzJiYjg5OTJlMDI3IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3BlcmZvcm1hbmNlX2dyYXBoLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiYmMyMzU1NjNmY2JmYWY2MzlhMDljOTc4ZmE4NDc5NzMzYjBjMWJhODk3ZjZiOTQxMGI3ZGUyMDViNGU5YWY4MDRjMDI3YTZiNjJlNDY0ZjNlOGExMmEyNWU5ZTM2OGFmMDMyMjlkNDczMDU2MjQ3ZjZmZWQ2NjNhNzUzN2I0MGUifV19XQ== FVPROV1-END

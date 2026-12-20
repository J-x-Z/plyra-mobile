# SPDX-License-Identifier: GPL-3.0-only
extends Control
## Draw text at its final pixel size after the 3D pass. A very large tile pulled
## partly off screen keeps the same optical center, hit identity and font size.
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Locale=preload("res://scripts/localization.gd")
var app:=""
var monogram:=""
var caption:=""
var span:=2
var dp:=1.0
var current: Dictionary={}
var countdown:=Vector2i.ZERO
var active:=false
var edit:=false
var selected:=false
var muted:=false
var ink:=Color.WHITE
var texture: Texture2D
var folder_preview:Array=[]
var folder_target:=false
var _body:=Tokens.body_font()
var _label:=Tokens.emphasis_font()
var _clock:=Tokens.heading_font()
var _light:=false
var _animation: Tween
var info:Dictionary={}
var quiet:=false
var _flash:Tween
var _spark:=1.0

func content(fields:Dictionary,reduced:bool) -> void:
    if info==fields and quiet==reduced:return
    var changed:=info!=fields
    quiet=reduced
    info=fields
    if quiet:_stop_glow()
    elif changed and not info.is_empty():_glow()
    queue_redraw()

func _stop_glow() -> void:
    if _flash!=null and _flash.is_valid():_flash.kill()
    _spark=1.0

func _glow() -> void:
    _stop_glow()
    if quiet or not is_visible_in_tree():return
    _flash=create_tween()
    _flash.tween_method(func(t:float):
        _spark=t
        queue_redraw(),0.,1.,.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func cancel_press() -> void:
    if _animation!=null and _animation.is_valid():_animation.kill()
    scale=Vector2.ONE

func _init() -> void:
    mouse_filter=MOUSE_FILTER_IGNORE
    focus_mode=FOCUS_NONE
    texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    resized.connect(_resized)

func _resized() -> void:
    pivot_offset=size*.5
    queue_redraw()

func bind(key: String,title: String,identity: String="",icon:Texture2D=null) -> void:
    app=key;caption=title
    monogram=""
    if icon!=null:texture=icon
    elif key=="external" and not identity.is_empty():
        texture=Icons.badge(identity)
        monogram=title.strip_edges().left(1).to_upper()
    else:texture=Icons.app(app,true)
    current=Time.get_datetime_dict_from_system()
    queue_redraw()

func sync(new_span: int,density: float,open: bool,editing: bool,chosen: bool,available: bool,dark_ink: bool) -> void:
    if new_span==span and is_equal_approx(density,dp) and active==open and edit==editing and selected==chosen and muted==(not available) and dark_ink==_light: return
    span=new_span;dp=density;active=open;edit=editing;selected=chosen;muted=not available
    _light=dark_ink;ink=Color("141625") if _light else Color.WHITE
    queue_redraw()

func animate_touch(pressed: bool,reduce_motion: bool) -> void:
    if _animation!=null and _animation.is_valid(): _animation.kill()
    if reduce_motion or not is_inside_tree():
        scale=Vector2.ONE;return
    _animation=create_tween()
    _animation.tween_property(self,"scale",Vector2.ONE*(.957 if pressed else 1.0),.095 if pressed else .29).set_trans(Tween.TRANS_CUBIC if pressed else Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func update_time(now: Dictionary) -> void:
    if app not in ["clock","calendar","folder"]: return
    if app=="calendar" and current.get("day")==now.day and current.get("month")==now.month and current.get("year")==now.year:return
    current=now;queue_redraw()

static func month_length(year: int,month: int) -> int:
    if month==2:
        return 29 if year%4==0 and (year%100!=0 or year%400==0) else 28
    return 30 if month in [4,6,9,11] else 31

static func first_weekday(year: int,month: int) -> int:
    var stamp:=Time.get_unix_time_from_datetime_dict({"year":year,"month":month,"day":1})
    return (int(Time.get_date_dict_from_unix_time(stamp).weekday)+6)%7

# Cache by visible title, font size and actual available pixels. Long Linux
# names should not reshape the entire string once per character, per reveal.
var _fit_source:=""
var _fit_extent:=Vector2i.ZERO
var _fit_result:=""
func _fit_caption(value:String,px:int,available:float) -> String:
    var extent:=Vector2i(px,floori(available))
    if value==_fit_source and extent==_fit_extent:return _fit_result
    _fit_source=value
    _fit_extent=extent
    _fit_result=value
    if _label.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>extent.y:
        var lo:=0
        var hi:=value.length()
        while lo+1<hi:
            var middle:=floori((lo+hi)*.5)
            if _label.get_string_size(value.left(middle)+"…",HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>extent.y:hi=middle
            else:lo=middle
        _fit_result=value.left(lo)+"…"
    return _fit_result

func prepare_caption() -> void:
    if size.x<3 or size.y<3 or span<=1 or app in ["clock","calendar","folder"] or not info.is_empty():return
    var unit:=minf(dp,size.y/162.)
    var pixels:=maxi(roundi(12*dp),roundi(16*unit))
    _fit_caption(caption if app=="external" else Locale.text(caption),pixels,size.x-42*unit)

func _text(s: String,font: Font,pt: float,at: Vector2,w: float,align: HorizontalAlignment=HORIZONTAL_ALIGNMENT_LEFT,opacity:=1.0) -> void:
    var px:=maxi(7,roundi(pt))
    var baseline:=(at+Vector2(0,(font.get_ascent(px)-font.get_descent(px))*.5)).round()
    if not _light:
        draw_string(font,baseline+Vector2(0,maxf(1.0,dp)),s,align,w,px,Color(0,0,.055,.20*opacity))
    draw_string(font,baseline,s,align,w,px,Color(ink,opacity))

func update_timer(next:Vector2i) -> void:
    if countdown==next:return
    countdown=next
    if next.x>0:_glow()
    else:_stop_glow()
    queue_redraw()

func _progress_arc(at: Vector2,radius: float,width: float) -> void:
    var ratio:=clampf(float(countdown.x)/maxi(1,countdown.y),0,1)
    draw_arc(at,radius,-PI*.5,PI*1.5,88,Color(ink,.20),width,true)
    var end:=TAU*ratio-PI*.5
    draw_arc(at,radius,-PI*.5,end,88,Color("ffad37"),width,true)
    var halo:=at+Vector2.from_angle(end)*radius
    var energy:=sin(_spark*PI)
    draw_circle(halo,width*(1.6+energy),Color(1,.61,.12,.19),true,-1,true)
    draw_circle(halo,width*.74,Color("fff5ca"),true,-1,true)
    if energy>.02:
        var sweep:=lerpf(-PI*.5,end,_spark)
        draw_arc(at,radius,maxf(-PI*.5,sweep-.18),sweep,12,Color(1,.97,.79,energy),width*.61,true)

func _timer_lens(unit:float,hour:String,day:String) -> void:
    var left: String="%02d:%02d"%[countdown.x/60,countdown.x%60]
    if countdown.x>=3600: left="%d:%02d:%02d"%[countdown.x/3600,(countdown.x/60)%60,countdown.x%60]
    var narrow:=size.x<308*dp
    var margin:=size.x*.055
    _text(hour,_clock,unit*62,Vector2(margin,size.y*.43),size.x*.5)
    _text(day,_label,unit*(18 if narrow else 16),Vector2(margin+unit*3,size.y*.7),size.x*.5)
    var at:=size*Vector2(.735,.5)
    _progress_arc(at,unit*71,unit*7)
    var center:=at-Vector2(64,0)*unit
    var font_size:=unit*(34 if left.length()==5 else 25)
    _text(left,_label,font_size,center-Vector2(0,7)*unit,128*unit,HORIZONTAL_ALIGNMENT_CENTER)
    _text(Locale.text("计时器"),_label,unit*16,center+Vector2(0,24)*unit,128*unit,HORIZONTAL_ALIGNMENT_CENTER,.90)


func _today(unit:float) -> void:
    var english:=TranslationServer.get_locale().begins_with("en")
    var stamp:String=("%d月 · 周%s"%[current.month,"日一二三四五六"[current.weekday]])
    if english:
        stamp=["Sun","Mon","Tue","Wed","Thu","Fri","Sat"][current.weekday]+"  ·  "+["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][current.month-1]
    _text(str(current.day),_clock,minf(size.y*.48,size.x*.51),Vector2(0,size.y*(.43 if span==1 else .4)),size.x,HORIZONTAL_ALIGNMENT_CENTER)
    _text(stamp,_label,(11 if span==1 else 16)*unit,Vector2(0,size.y*(.8 if span==1 else .72)),size.x,HORIZONTAL_ALIGNMENT_CENTER)
    if span>1:_text(Locale.text(caption),_body,14*unit,Vector2(17*unit,size.y-22*unit),size.x-34*unit)

func _calendar() -> void:
    var english:=TranslationServer.get_locale().begins_with("en")
    var scale_unit:=minf(size.x/400.0,size.y/200.0)
    var hour:="%02d:%02d"%[current.hour,current.minute]
    var day:="%d月%d日  星期%s"%[current.month,current.day,"日一二三四五六"[current.weekday]]
    if english:
        var month: String=["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][int(current.month)-1]
        day="%s, %s %d"%[["Sun","Mon","Tue","Wed","Thu","Fri","Sat"][current.weekday],month,current.day]
    if countdown.x>0 and not edit:
        _timer_lens(scale_unit,hour,day)
        return
    var gap:=size.x*.055
    if size.x<308*dp:
        # At 7–9 px a whole month becomes texture. Keep the full date and
        # the local time legible, then restore the monthly grid when wider.
        _text(hour,_clock,scale_unit*83,Vector2(0,size.y*.405),size.x,HORIZONTAL_ALIGNMENT_CENTER)
        _text(day,_label,minf(scale_unit*24,16*dp),Vector2(0,size.y*.758),size.x,HORIZONTAL_ALIGNMENT_CENTER,.96)
        return
    var heading_size:=minf(scale_unit*66,size.x*.44/_clock.get_string_size(hour,HORIZONTAL_ALIGNMENT_LEFT,-1,100).x*100.0)
    _text(hour,_clock,heading_size,Vector2(gap,size.y*.43),size.x*.49)
    _text(day,_label,scale_unit*16,Vector2(gap+3*scale_unit,size.y*.70),size.x*.50)
    var first:=first_weekday(current.year,current.month)
    var length:=month_length(current.year,current.month)
    var rows:=ceili(float(first+length)/7)
    var step:=Vector2(size.x*.060,size.y*.73/(rows+1))
    var base:=Vector2(size.x*.53,size.y*.5-step.y*rows*.5)
    for i in 7:
        var letter: String=("MTWTFSS" if english else "一二三四五六日")[i]
        _text(letter,_label,scale_unit*11.0,base+Vector2(i*step.x,0),step.x,HORIZONTAL_ALIGNMENT_CENTER,.74)
    for i in length:
        var index:=first+i
        var at:=base+step*Vector2(index%7,1+floorf(index/7.0))
        if i+1==current.day:
            draw_circle(at+Vector2(step.x*.5,0),minf(step.y,step.x)*.49,Color("ff5349"),true,-1,true)
            var original:=ink;ink=Color.WHITE
            _text(str(i+1),_label,scale_unit*12.2,at,step.x,HORIZONTAL_ALIGNMENT_CENTER)
            ink=original
        else:
            _text(str(i+1),_label,scale_unit*12.2,at,step.x,HORIZONTAL_ALIGNMENT_CENTER,.8 if index%7>4 else 1.0)

func _draw() -> void:
    if size.x<3 or size.y<3: return
    var unit:=minf(dp,size.y/(90 if span==1 else 162))
    var center:=size*.5
    if not folder_preview.is_empty():
        _folder_grid(unit)
    elif not edit and span>1 and not info.get("title","").is_empty():
        var margin:=16*unit
        var glyph:=26*unit
        if texture:draw_texture_rect(texture,Rect2(margin,margin,glyph,glyph),false,ink)
        _text(caption if app=="external" else Locale.text(caption),_label,14*unit,Vector2(margin+glyph*1.37,margin+glyph*.5),size.x-2*margin-glyph*1.37)
        var lift:float=(1.-_spark)*8*unit
        _text(info.title,_clock,25*unit,Vector2(margin,size.y*.49+lift),size.x-2*margin)
        _text(info.get("detail",""),_body,14*unit,Vector2(margin,size.y*.68+lift),size.x-2*margin,HORIZONTAL_ALIGNMENT_LEFT,.88)
        if info.has("progress"):_progress_line(margin,size.y-24*unit,size.x-margin*2,unit)
    elif app=="calendar" and not current.is_empty() and not edit:
        _today(unit)
    elif app=="clock" and span==4 and not current.is_empty():
        _calendar()
    else:
        var width:=size.y*(.54 if span==1 else (.50 if app=="external" and span==4 else .38))
        var rect:=Rect2((center-Vector2.ONE*.5*width-Vector2(0,unit*5 if span!=1 else 0)).round(),Vector2.ONE*roundf(width))
        if texture:
            if texture.get_width()!=texture.get_height():
                var ratio:=texture.get_size()/float(maxi(texture.get_width(),texture.get_height()))
                rect=Rect2(rect.get_center()-rect.size*ratio*.5,rect.size*ratio)
            # Several low-opacity silhouettes give the symbol a close contact
            # shadow without a per-icon viewport, blur pass or animated cache.
            for n in [1,2,4]:
                draw_texture_rect(texture,Rect2(rect.position+Vector2(0,unit*n*.63),rect.size).grow(unit*n*.28),false,Color(.025,.025,.1,.07))
            draw_texture_rect(texture,rect,false,Color(ink if app!="external" else Color.WHITE,.68 if muted else 1.0))
        if not monogram.is_empty():
            var pt:=maxi(8,roundi(width*.52))
            var baseline:=rect.get_center().y+(_label.get_ascent(pt)-_label.get_descent(pt))*.5
            draw_string(_label,Vector2(rect.position.x,roundf(baseline)),monogram,HORIZONTAL_ALIGNMENT_CENTER,rect.size.x,pt,Color.WHITE)
        if span>1:
            var name_text:=caption if app=="external" else Locale.text(caption)
            var budget:=size.x-42*unit
            var pixels:=maxi(roundi(12*dp),roundi(16*unit))
            name_text=_fit_caption(name_text,pixels,budget)
            _text(name_text,_label,pixels,Vector2(19*unit,size.y-24*unit),budget)
    if countdown.x>0 and span!=4 and not edit:
        _progress_arc(center-Vector2(0,unit*5 if span!=1 else 0),size.y*(.35 if span==1 else .29),unit*3)
    if not edit and info.get("count",0)>0:
        var anchor:=Vector2(size.x-21*unit,21*unit)
        draw_circle(anchor,13*unit,Color("214df1"),true,-1,true)
        var number:="99+" if info.count>99 else str(info.count)
        var baseline:=anchor.y+(_label.get_ascent(roundi(11*unit))-_label.get_descent(roundi(11*unit)))*.5
        draw_string(_label,Vector2(anchor.x-14*unit,baseline),number,HORIZONTAL_ALIGNMENT_CENTER,28*unit,roundi(11*unit),Color.WHITE)
    if active and not edit:
        # The active marker catches one short length of bevel. Do not
        # stamp a white point inside every open glass tile.
        var end:=Vector2(size.x-4.*unit,size.y-11.*unit)
        var active_light:=Color("77d3c0") if not _light else Color("195650")
        draw_line(end-Vector2(0,15.*unit),end,Color(active_light,.80),1.75*unit,true)
    if folder_target:
        var ring:=StyleBoxFlat.new()
        ring.set_corner_radius_all(roundi(6*unit))
        ring.set_border_width_all(maxi(2,roundi(2*unit)))
        ring.bg_color=Color(.67,.9,1.,.18)
        ring.border_color=Color(.86,.95,1.,.96)
        draw_style_box(ring,Rect2(Vector2.ZERO,size).grow(-5*unit))
        var plus:=Icons.symbol("add",roundi(36*unit))
        draw_circle(center,22*unit,Color(.05,.08,.13,.86),true,-1,true)
        draw_texture_rect(plus,Rect2(center-Vector2.ONE*18*unit,Vector2.ONE*36*unit),false)
    if edit:
        var edge:=StyleBoxFlat.new()
        edge.bg_color=Color(1,1,1,.08 if selected else 0)
        edge.set_corner_radius_all(roundi(dp*Tokens.tile_radius(size.y/dp)))
        edge.set_border_width_all(maxi(1,roundi(unit*(2.7 if selected else 1))))
        edge.border_color=Color(1,1,1,1 if selected else .22)
        draw_style_box(edge,Rect2(Vector2.ZERO,size).grow(-2*unit))
        if selected:
            var badge:=Vector2(size.x-20*unit,20*unit)
            draw_circle(badge,12*unit,Color("087eff"),true,-1,true)
            draw_texture_rect(Icons.symbol("check"),Rect2(badge-Vector2.ONE*8*unit,Vector2.ONE*16*unit),false)

func _folder_grid(unit:float) -> void:
    var n:=folder_preview.size()
    var cols:=2 if span==1 or n<=4 else (4 if span==4 else 3)
    var rows:=2 if cols!=3 else 3
    var pitch:=minf(size.x*.72/cols,size.y*.66/rows)
    var origin:=(size-Vector2(cols,rows)*pitch)*.5-Vector2(0,unit*(1 if span==1 else 9))
    for i in mini(cols*rows,n):
        var glyph:Dictionary=folder_preview[i]
        var at:=origin+Vector2(i%cols+.5,floori(float(i)/cols)+.5)*pitch
        var frame:=Rect2(at-Vector2.ONE*pitch*.45,Vector2.ONE*pitch*.90)
        var block:=StyleBoxFlat.new()
        block.bg_color=Color(ink,.16 if glyph.get("live",false) else .075)
        block.set_corner_radius_all(maxi(2,roundi(pitch*.063)))
        draw_style_box(block,frame)
        if glyph.get("clock",false) or glyph.get("calendar",false):
            var value:Dictionary=current
            var stamp:="%02d:%02d"%[value.hour,value.minute] if glyph.get("clock",false) else str(value.day)
            _text(stamp,_label,pitch*(.26 if glyph.get("clock",false) else .40),at-Vector2(.45*pitch,0),pitch*.9,HORIZONTAL_ALIGNMENT_CENTER)
        else:
            var tex:Texture2D=glyph.icon
            if tex!=null:
                var extent:=tex.get_size()*(pitch*.60/maxf(tex.get_width(),tex.get_height()))
                draw_texture_rect(tex,Rect2((at-extent*.5).round(),extent.round()),false,Color.WHITE if glyph.get("external",false) else ink)
        if glyph.get("live",false):draw_line(frame.position+Vector2(0,frame.size.y),frame.end,Color(ink,.82),maxf(1.,unit))
    if span>1:
        var name_text:=caption
        var margin:=13.*unit
        var available:=size.x-2.*margin-30*unit
        var pt:=maxi(9,roundi(16*unit))
        name_text=_fit_caption(name_text,pt,available)
        _text(name_text,_label,pt,Vector2(margin,size.y-21*unit),available)
        _text(str(n),_body,14*unit,Vector2(size.x-margin-30*unit,size.y-21*unit),30*unit,HORIZONTAL_ALIGNMENT_RIGHT,.76)

func _progress_line(left:float,y:float,length_px:float,unit:float) -> void:
    var end:=left+length_px*float(info.progress)*.01
    var a:=Vector2(left,y)
    var b:=Vector2(end,y)
    draw_line(a,Vector2(left+length_px,y),Color(ink,.23),5*unit,true)
    if end<=left:return
    draw_line(a,b,Color("51e4ff") if not _light else Color("2657be"),5*unit,true)
    draw_circle(b,7*unit,Color(.23,.86,1,.28),true,-1,true)
    draw_circle(b,3*unit,ink,true,-1,true)
    if _spark<1.0:
        var spot:=a.lerp(b,_spark)
        draw_line(Vector2(maxf(a.x,spot.x-12*unit),y),spot,Color(ink,sin(PI*_spark)),3*unit,true)

# FVPROV1 17714 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIxMjU2OGFkY2UyMmFlMDFmYWVlZGMxODlkZjJlYjk3MzkzMWZjNjVjNDI5MWIyZWM0MzYwOTMyNTNkMWU4NWExIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2hvbWVfZmFjZS5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjcyMjRiYTMzYmRmMjhhNjU0MWNlYmIzY2Y1YTFkOWRlNGI3M2JmNDA1OGExYmY1N2Y1YzExZWI2ZTdmMmUyNmJhYjk5OGM3NGI3MzI3ZTkxNDQ5NmY2MWM3ZmRlZDhmNzhmY2ZlY2UyZmFkOTcxMTM5NzUwZDFhNmE4MTVjYjBlIn1dfV0= FVPROV1-END

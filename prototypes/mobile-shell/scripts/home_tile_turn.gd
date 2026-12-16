# SPDX-License-Identifier: GPL-3.0-only
extends Control
## The back of a Home tile. The projected control never owns input. Root
## routes a single completed gesture to the original tile, even mid-turn.
const Tool=preload("res://scripts/home_tool_panel.gd")
var tool:Tool
const Front=preload("res://scripts/home_face.gd")
const Solid=preload("res://scripts/glass_tile.gd")
const Calculator=preload("res://scripts/calculator.gd")
const Model=preload("res://scripts/calculation.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Local=preload("res://scripts/localization.gd")
const Light=preload("res://scripts/phone_feedback.gd")
const Styles=preload("res://scripts/mobile_theme.gd")
var front:Front
var solid:Solid
var back:=false
var amount:=0.0
var _sign:=1.0
var _from_back:=false
var _moving:=false
var _spring:Tween
var _calculator:Calculator
var _model:Model
var _clock:Control
var _toggle:=Rect2()
var _density:=1.0
var _display:=100
var _dark:=true
var _quiet:=false
var _speed:=1.0
var _opaque:=false
var _style:Array=[]
var _emphasis:=Tokens.emphasis_font()
var _font:=Tokens.body_font()
var _large:=Tokens.heading_font()

func _init() -> void:
    name="Turn"
    hide()
    clip_contents=true
    mouse_behavior_recursive=MOUSE_BEHAVIOR_DISABLED
    focus_behavior_recursive=FOCUS_BEHAVIOR_DISABLED
    mouse_filter=MOUSE_FILTER_IGNORE

func bind(tile:Solid,face:Front,feed:Node) -> void:
    solid=tile
    front=face
    front.resized.connect(_layout)
    if front.app in Tool.TOOLS:
        tool=Tool.new()
        add_child(tool)
        tool.setup(front.app,feed)

func configure(prefs:Dictionary,calc:Model,clock:Control) -> void:
    if _model!=calc:
        if is_instance_valid(_model) and _model.changed.is_connected(queue_redraw):_model.changed.disconnect(queue_redraw)
        _model=calc
        if _calculator!=null and _model!=null:_calculator.bind_calculation(_model)
        if is_instance_valid(_model):_model.changed.connect(queue_redraw)
    _clock=clock
    _display=prefs.get("display_size",100)
    _speed=preload("res://scripts/phone_motion.gd").speed(prefs)
    _quiet=prefs.reduce_motion
    _dark=prefs.dark
    _opaque=prefs.reduce_transparency
    _density=front.dp
    if front.edit or (_quiet and _moving):settle(front.edit)
    if back or _moving:_layout()

func _layout() -> void:
    if not is_instance_valid(front):return
    position=front.position
    size=front.size
    _density=front.dp
    if front.app!="calculator" or not (back or _moving):
        queue_redraw()
        return
    var roomy:=is_instance_valid(_model) and front.span>=2 and minf(size.x,size.y)>=159*_density
    if roomy:
        if _calculator==null:
            _calculator=Calculator.new()
            add_child(_calculator)
        _calculator.bind_calculation(_model)
        var pad:=Vector2.ONE*(10*_density)
        var avail:=size-2.0*pad
        var scale_ratio:=minf(1.0,minf(avail.x/(186*_density),avail.y/(197*_density)))
        var style:=[_dark,_opaque,_quiet,_density,avail,scale_ratio]
        if _style!=style:
            _style=style
            _calculator.configure(_density,{"dark":_dark,"reduce_transparency":_opaque})
            _calculator.position=pad
            _calculator.size=avail/scale_ratio
            _calculator.scale=Vector2.ONE*scale_ratio
            for button in _calculator.buttons.values():Light.attach(button,5*_density,_quiet)
    if _calculator!=null:_calculator.visible=roomy
    queue_redraw()

func drag(travel:float) -> void:
    if not is_finite(travel) or _quiet:return
    if not _moving or _spring!=null:
        settle()
        _from_back=back
        _moving=true
        front.cancel_press()
        _layout()
    _sign=signf(travel) if travel!=0 else 1.0
    # Leave some travel for the release. A reversed drag crosses the
    # original face before the opposite side is revealed.
    _rotate(minf(.91,absf(travel)/73.0))

func _rotate(value:float) -> void:
    if not is_instance_valid(front) or not is_instance_valid(solid):return
    amount=clampf(value,0.,1.)
    var radians:=amount*PI*.5
    var incoming:=sin(radians)/(cos(radians)+sin(radians))
    solid.turn(_sign*radians)
    for card:Control in [self,front]:
        var arriving:bool=(card==front)==_from_back
        var proportion:=incoming if arriving else 1.0-incoming
        card.visible=proportion>.004
        card.pivot_offset=Vector2(0,card.size.y if (_sign>0)!=arriving else 0.0)
        card.scale=Vector2(1,maxf(.001,proportion))
        card.modulate.a=smoothstep(.015,.31,proportion)

func complete(travel:float,commit:bool) -> void:
    if _quiet:
        if commit:back=not back
        settle()
        return
    if not _moving:drag(0)
    if travel!=0:_sign=signf(travel)
    back=not _from_back if commit else _from_back
    var end:=1.0 if commit else 0.0
    var duration:=.135+.20*absf(end-amount)
    _spring=create_tween().set_speed_scale(_speed)
    _spring.tween_method(_rotate,amount,end,duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
    _spring.finished.connect(settle)

func settle(reset:=false) -> void:
    if reset:back=false
    if _spring!=null and _spring.is_valid():_spring.kill()
    _spring=null
    if _moving and is_instance_valid(solid):solid.turn(0)
    _moving=false
    amount=0
    if not is_instance_valid(front):return
    for card:Control in [front,self]:
        card.scale=Vector2.ONE
        card.pivot_offset=card.size*.5
        card.modulate.a=1.0
    visible=back
    front.visible=not back
    if back:_layout()

func tick() -> void:
    if is_visible_in_tree() and front.app=="clock":queue_redraw()

func hit(start:Vector2,end:Vector2) -> bool:
    if _moving:return true
    if not back or not is_visible_in_tree() or front.edit:return false
    if tool!=null:return tool.hit(start-global_position,end-global_position)
    if _calculator!=null and _calculator.visible:
        for key:String in _calculator.buttons:
            var button:Button=_calculator.buttons[key]
            var area:=button.get_global_rect()
            if area.has_point(start) and area.has_point(end):
                var light:=button.get_node_or_null("PressLight")
                if light!=null and not _quiet:
                    light._press()
                    light._release()
                _calculator.press(key)
                return true
        # Space between keys must not open a window.
        return end.y>=_calculator.display.get_global_rect().end.y
    _toggle=_timer_rect()
    if _toggle.has_area() and _toggle.has_point(start-global_position) and _toggle.has_point(end-global_position):
        if is_instance_valid(_clock) and _clock.is_inside_tree() and not _clock.is_queued_for_deletion():
            _clock.toggle_tile_timer()
            queue_redraw()
        return true
    return false

func _label(line:String,rect:Rect2,pt:float,font:Font,ink:Color,middle:=false) -> void:
    if rect.size.x<1.0 or line.is_empty():return
    var px:=maxi(8,roundi(pt))
    var text:=line
    if font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>rect.size.x:
        while text.length()>0 and font.get_string_size(text+"…",HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>rect.size.x:text=text.left(-1)
        text+="…"
    var y:=rect.get_center().y+(font.get_ascent(px)-font.get_descent(px))*.5
    draw_string(font,Vector2(rect.position.x,y),text,HORIZONTAL_ALIGNMENT_CENTER if middle else HORIZONTAL_ALIGNMENT_LEFT,rect.size.x,px,ink)

func _timer() -> int:
    if is_instance_valid(_clock) and _clock.active==2 and not _clock.expired:
        var elapsed:Vector2i=_clock.home_countdown()
        return elapsed.x if _clock.deadline>=0 else ceili(float(_clock.remaining)/1000.)
    return -1

func _timer_rect() -> Rect2:
    if front.app!="clock" or size.x<=size.y*1.42 or _timer()<0 or _clock.duration<=0:return Rect2()
    var u:=minf(_density,size.y/177.)
    return Rect2(size.x*.53,size.y*.60,size.x*.35,u*45)

func _draw_clock(u:float) -> void:
    var now:=Time.get_datetime_dict_from_system()
    var seconds:=_timer()
    var wide:=size.x>size.y*1.42
    var radius:=minf(size.x*.4,size.y*(.368 if wide else .32))
    var center:=size*Vector2(.236 if wide else .5,.50 if wide else .415)
    draw_circle(center,radius,Color(.015,.028,.09,.40),true,-1,true)
    var ice:=Color("77edff")
    if seconds<0:
        for i in 60:
            var axis:=Vector2.from_angle(i*TAU/60.0)
            var hour:=i%5==0
            draw_line(center+axis*radius*(.82 if hour else .93),center+axis*radius*.98,Color(Color.WHITE,.78 if hour else .29),(1.8 if hour else .9)*u,true)
        var minute:float=now.minute+now.second/60.0
        var dial:=[(now.hour+minute/60.)/12.,minute/60.,now.second/60.]
        for i in 3:
            var tip:=Vector2.from_angle(-PI*.5+TAU*float(dial[i]))
            draw_line(center-tip*.09*radius,center+tip*radius*float([.48,.72,.83][i]),ice if i==2 else Color.WHITE,(4.2-i*1.42)*u,true)
        draw_circle(center,3*u,ice,true,-1,true)
    else:
        var t:=clampf(float(seconds)/maxi(1,_clock.duration),0,1)
        var angle:=TAU*t-PI*.5
        var end:=center+Vector2.from_angle(angle)*radius
        draw_arc(center,radius,-PI*.5,PI*1.5,90,Color(1,1,1,.14),5*u,true)
        draw_arc(center,radius,-PI*.5,angle,90,ice,5*u,true)
        draw_circle(end,8*u,Color(ice,.34),true,-1,true)
        draw_circle(end,3.6*u,Color.WHITE,true,-1,true)
        _label("%d%%"%roundi(t*100),Rect2(center-Vector2(radius,0),Vector2(radius*2,0)),24*u,_large,Color.WHITE,true)
    var time:="%02d:%02d:%02d"%[now.hour,now.minute,now.second] if seconds<0 else ("%02d:%02d"%[seconds/60,seconds%60] if seconds<3600 else "%d:%02d:%02d"%[seconds/3600,(seconds/60)%60,seconds%60])
    if wide:
        var width:=size.x*.53
        _label(time,Rect2(size.x*.44,size.y*.39,width,0),u*38,_large,Color.WHITE,true)
        if seconds>=0 and _clock.duration>0:
            _toggle=_timer_rect()
            draw_style_box(Styles.flat(Color(.15,.43,.70,.79),roundi(5*u),0),_toggle)
            _label(Local.text("暂停" if _clock.deadline>=0 else "开始"),_toggle,u*16,_emphasis,Color.WHITE,true)
        else:
            var date:="%04d · %02d · %02d"%[now.year,now.month,now.day]
            _label(date,Rect2(size.x*.44,size.y*.66,width,0),u*18,_emphasis,ice,true)
    else:_label(time,Rect2(0,size.y*.855,size.x,0),u*20,_emphasis,Color.WHITE,true)

func _draw() -> void:
    _toggle=Rect2()
    if not is_instance_valid(front) or size.x<2 or size.y<2:return
    var u:=minf(_density,size.y/(96 if front.span==1 else 177))
    var inner:=Rect2(Vector2.ZERO,size).grow(-3*u)
    var backing:=Styles.flat(Color(.026,.037,.103,.94 if _opaque else .67),roundi((5 if front.span==1 else 8)*u),0)
    draw_style_box(backing,inner)
    if tool!=null:return
    if front.app=="clock":
        _draw_clock(u if front.span>1 else u*.74)
        return
    if _calculator!=null and _calculator.visible:return
    var compact:=front.span==1
    var margin:=(10 if compact else 18)*u
    var width:=size.x-2*margin
    var icon:=(18 if compact else 26)*u
    var top:=Vector2(margin,margin+2*u)
    if front.texture:draw_texture_rect(front.texture,Rect2(top,Vector2.ONE*icon),false,Color.WHITE)
    var title:=front.caption if front.app=="external" else Local.text(front.caption)
    _label(title,Rect2(top+Vector2(1.34*icon,0),Vector2(width-1.34*icon,icon)),(12 if compact else 16)*u,_emphasis,Color.WHITE)
    var second_line:=Local.text("已打开" if front.active else "轻触打开")
    if front.muted:second_line=Local.text("暂不可用")
    var headline:String=front.info.get("title",second_line)
    var detail:String=front.info.get("detail","")
    var large:=false
    if front.app=="calculator" and _model!=null:
        headline=Local.text("无法计算") if _model.failed else _model.entry.replace("-","−")
        large=true
    elif front.app=="settings":
        headline=str(_display)+"%"
        detail=Local.text("深色" if _dark else "浅色")
        large=true
    elif front.info.is_empty() and front.active:detail=Local.text("轻触继续")
    var unit:float=(26. if large else 13.) if compact else 27.
    if large:unit=minf(unit,width*100/maxf(1,_large.get_string_size(headline,HORIZONTAL_ALIGNMENT_LEFT,-1,100).x)/u)
    _label(headline,Rect2(margin,size.y*(.58 if compact else .50),width,0),unit*u,_large,Color.WHITE,compact)
    if front.info.has("progress"):
        var y:=size.y-margin-5*u
        var end:float=margin+width*front.info.progress*.01
        draw_line(Vector2(margin,y),Vector2(size.x-margin,y),Color(1,1,1,.25),5*u,true)
        draw_line(Vector2(margin,y),Vector2(end,y),Color("54d8ff"),5*u,true)
        draw_circle(Vector2(end,y),6*u,Color(.31,.76,1,.33),true,-1,true)
        draw_circle(Vector2(end,y),2.6*u,Color.WHITE,true,-1,true)
    if not compact or not front.info.has("progress"):
        _label(detail,Rect2(margin,size.y*(.81 if compact else .69),width,0),(10 if compact else 15)*u,_font,Color("a6dafa"),compact)

# FVPROV1 13095 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIyYjQ1OTI2NWNhMWNiNDBmNTE4YTU4NTJhYjIxNjVmMzQ1YTkwMTdiODdjYjJjYjM0ZDQ2MjNhOWFhNDlmOWVlIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2hvbWVfdGlsZV90dXJuLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiOGEzNDQ3YjA5YThkYWM3ZmE4MjMzM2RkMTNiZWQyZDcxMjdhYjZkMDVkNDI0MzFmZjFjMzJhNjM3NzliNDI3ZmRkNDczZWUwM2ZjODM1NTliYmNiNmFhMWMzZTViYTYxOTllZDhmNjk1YTZmYzA0YTViMGFhZWJiMDNhMzI0MDkifV19XQ== FVPROV1-END

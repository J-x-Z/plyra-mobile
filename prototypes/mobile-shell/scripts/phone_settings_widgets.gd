# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Draw the same choice in compact or enlarged text. The source of truth for
## selection remains the owner's settings or the latest device snapshot.
const Metrics=preload("res://scripts/gui_metrics.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Local=preload("res://scripts/localization.gd")
const Styles=preload("res://scripts/mobile_theme.gd")
const Motion=preload("res://scripts/phone_motion.gd")
const Meter=preload("res://scripts/phone_meter_light.gd")
const Light=preload("res://scripts/phone_feedback.gd")
const Facet=preload("res://scripts/phone_facet.gd")
const INK_LIGHT:=Color("16161b")
const NIGHT:=Color("1c2021")
const ACCENT:=Facet.COOL

static func controls(root:Control,dp:float,dark:bool,quiet:bool) -> void:
    var rendered:=roundi(26*dp)
    var core:="1c2021" if dark else "ffffff"
    var accent:=ACCENT if dark else Facet.DAY
    var ring:=Styles._svg_texture('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 26 26"><circle cx="13" cy="13" r="10" stroke="#%s" stroke-width="2.3" fill="#%s"/></svg>'%[rendered,rendered,accent.to_html(false),core])
    for control:Control in root.find_children("*","HSlider",true,false):
        for state in ["grabber","grabber_highlight"]:control.add_theme_icon_override(state,ring)
        for key in ["slider","grabber_area","grabber_area_highlight"]:
            var style:=Styles.flat(accent if key!="slider" else (Color("57585f") if dark else Color("d6d6da")),7,0)
            style.content_margin_top=6
            style.content_margin_bottom=6
            Metrics.stylebox(control,key,style,dp)
        control.add_theme_constant_override("center_grabber",0)
        Meter.attach(control,Meter.NATIVE,dp,dark,quiet)
    for button:Button in root.find_children("*","Button",true,false):
        if button is OptionButton or button is ColorPickerButton or button is CheckButton or button.get_meta("phone_action",false):
            style_option(button,dp,dark,quiet)

static func style_option(button:Button,dp:float,dark:bool,quiet:bool) -> void:
    var actionable:bool=button.get_meta("phone_action",false)
    var radius:=5 if actionable else 4
    Light.attach(button,radius*dp,quiet)
    button.flat=false
    for key in ["normal","pressed","hover","focus","disabled"]:
        var opacity:=.17 if key=="pressed" else .13 if key=="hover" else .072 if key=="disabled" else .096
        var fill:=Color(Color.WHITE if dark else Color("192757"),opacity)
        var style:=Styles.flat(Color.TRANSPARENT if key=="focus" else fill,radius,11)
        if key=="focus":
            style.border_color=ACCENT
            style.set_border_width_all(1)
        Metrics.stylebox(button,key,style,dp)
    var text:=Color("f6f7f3") if actionable and dark else ACCENT if dark else Facet.DAY
    if button.name in ["ExitDesktop","ConfirmExit"]:text=Color("ff8484") if dark else Color("b71938")
    for key in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
        button.add_theme_color_override(key,text)

class Choice extends Button:
    var mark:=""
    var label:=""
    var dp:=1.0
    var night:=true
    var chosen:=false
    var _phase:=0.0
    var _anim:Tween

    func setup(key:String,caption:String,unit:float) -> void:
        mark=key
        label=caption
        accessibility_name=caption
        size_flags_horizontal=SIZE_EXPAND_FILL
        flat=true
        Metrics.minimum(self,Vector2(0,228 if mark in ["light","dark"] else 105),unit)
        for state in ["normal","hover","pressed","disabled"]:add_theme_stylebox_override(state,StyleBoxEmpty.new())
        resized.connect(queue_redraw)

    func sample(unit:float,dark:bool,selected:bool,quiet:bool) -> void:
        dp=unit
        night=dark
        Light.attach(self,15*dp,quiet)
        var changed:=chosen!=selected
        chosen=selected
        accessibility_description=Local.text("当前选择") if chosen else ""
        if quiet or not is_visible_in_tree():
            if _anim!=null and _anim.is_valid():_anim.kill()
            _phase=1.0 if chosen else 0.0
        elif changed:
            if _anim!=null and _anim.is_valid():_anim.kill()
            var start:=_phase
            var target:=1.0 if chosen else 0.0
            _anim=create_tween()
            _anim.tween_method(func(t:float):
                _phase=lerpf(start,target,Motion.response(t))
                queue_redraw(),0.0,1.0,.27)
        queue_redraw()

    func _draw() -> void:
        var accent:=ACCENT if night else Facet.DAY
        var base:=Color("a2a3a9") if night else Color("565862")
        var ink:=base.lerp(accent,_phase)
        var center:=size.x*.5
        var pt:=maxi(1,roundi(dp*14))
        var font:=Tokens.emphasis_font() if chosen else Tokens.body_font()
        if mark in ["light","dark"]:
            var scale:=minf(dp,(size.x-8)/88.0)
            _mini(Vector2(center,(size.y-60*dp)*.5),scale*(.968+.032*_phase))
        else:draw_texture_rect(Icons.symbol(mark,roundi(24*dp)),Rect2(Vector2(center-12*dp,8*dp),Vector2.ONE*24*dp),false,ink)
        draw_string(font,Vector2(0,size.y-39*dp),Local.text(label),HORIZONTAL_ALIGNMENT_CENTER,size.x,pt,ink)
        var at:=Vector2(center,size.y-15*dp)
        draw_arc(at,9*dp,0,TAU,48,Color("67686d").lerp(accent,_phase),(1.5+.5*_phase)*dp,true)
        if _phase>0:draw_circle(at,5.1*dp*_phase,accent,true,-1,true)

    func _mini(at:Vector2,s:float) -> void:
        var black:=mark=="dark"
        var paper:=Color("262b2b") if black else Color("eceef2")
        var plate:=Color("414746") if black else Color.WHITE
        var origin:=at-Vector2(41,78)*s
        draw_style_box(Styles.flat(paper,roundi(8*s),0),Rect2(origin,Vector2(82,156)*s))
        var icon:=Color("b6d4cb") if black else Color("4a6e65")
        var count:=0
        var y:=10
        for rows in [1,2,2,2]:
            var rect:=Rect2(origin+Vector2(6,y)*s,Vector2(70,rows*15+3)*s)
            draw_style_box(Styles.flat(plate,roundi(5*s),0),rect)
            for i in rows:
                draw_rect(Rect2(rect.position+Vector2(6.5,5.5+i*15)*s,Vector2.ONE*7*s),icon)
                var line:=Color.WHITE if black else Color.BLACK
                draw_line(rect.position+Vector2(19,9+i*15)*s,rect.position+Vector2(42+6*(count%3),9+i*15)*s,Color(line,.13),1.45*s,true)
                count+=1
            y+=rows*15+9

class Switch extends Button:
    var dp:=1.0
    var night:=true
    var quiet:=false
    var _p:=0.0
    var _anim:Tween

    func _init() -> void:
        toggle_mode=true
        alignment=HORIZONTAL_ALIGNMENT_LEFT
        flat=true
        clip_text=true
        text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        toggled.connect(_toggle)

    func sample(unit:float,dark:bool,reduce_motion:bool,value:bool) -> void:
        dp=unit
        night=dark
        quiet=reduce_motion
        Light.attach(self,4*dp,quiet)
        for state in ["normal","hover","pressed","hover_pressed","disabled","focus"]:
            var box:=Styles.flat(Color.TRANSPARENT,4,0)
            box.content_margin_right=52
            if state=="focus":
                box.border_color=ACCENT
                box.set_border_width_all(1)
            Metrics.stylebox(self,state,box,dp)
            if state!="normal":add_theme_color_override("font_"+state+"_color",Color.WHITE if night else Color.BLACK)
        if quiet or _anim==null or not _anim.is_valid() or value!=button_pressed:
            if _anim!=null and _anim.is_valid():_anim.kill()
            _p=1 if value else 0
        set_pressed_no_signal(value)
        queue_redraw()

    func _toggle(value:bool) -> void:
        if _anim!=null and _anim.is_valid():_anim.kill()
        var goal:=1.0 if value else 0.0
        if quiet:
            _p=goal
            queue_redraw()
            return
        var start:=_p
        _anim=create_tween()
        _anim.tween_method(func(t:float):
            _p=lerpf(start,goal,Motion.response(t))
            queue_redraw(),0.0,1.0,.25)

    func _draw() -> void:
        var at:=Vector2(size.x-21*dp,size.y*.5)
        var tint:=Color("87928e") if night else Color("65746f")
        var light:=ACCENT if night else Facet.DAY
        var p:=clampf(_p,0.,1.)
        var edge:=tint.lerp(light,p)
        var plate:=Styles.flat(Color(edge,.17+.12*p),roundi(4*dp),0)
        plate.set_border_width_all(maxi(1,roundi(dp)))
        plate.border_color=Color(edge,.45+.4*p)
        draw_style_box(plate,Rect2(at-Vector2(20,11)*dp,Vector2(40,22)*dp))
        var thumb:=Styles.flat((Color("d9dfda") if night else Color.WHITE).lerp(light,p*.9),roundi(2*dp),0)
        thumb.shadow_size=roundi(dp*(3.+6.*p+8.*sin(p*PI)))
        thumb.shadow_color=Color(edge,p*.48+.38*sin(p*PI))
        var center:=at+Vector2(10*dp*(2*_p-1),0.)
        draw_style_box(thumb,Rect2(center-Vector2.ONE*7.3*dp,Vector2.ONE*14.6*dp))
        if p>.5:
            draw_line(center-Vector2(0,3)*dp,center+Vector2(0,3)*dp,Color(.01,.18,.25,.5 if night else .2),dp*1.55,true)

class ScaleRail extends Button:
    signal previewed(percent:int)
    signal settled(percent:int)
    var dp:=1.0
    var observed:=1
    var pending:=1
    var held:=false
    var night:=true
    var stops:=Metrics.DISPLAY_SIZES
    var speed_control:=false
    var qubit_control:=false

    func use_qubit_steps() -> void:
        const Field=preload("res://scripts/veil_field.gd")
        name="VeilQubits"
        qubit_control=true
        stops=range(Field.MIN_QUBITS,Field.MAX_QUBITS+1)

    func use_speed_steps() -> void:
        name="AnimationSpeed"
        speed_control=true
        stops=Motion.SPEEDS

    func inset(width:float) -> float:
        if qubit_control:return minf(47.,width*.17)
        return minf(48.0 if speed_control else 58.0,width*.21)

    func _init() -> void:
        name="DisplaySize"
        focus_mode=FOCUS_ALL
        mouse_filter=MOUSE_FILTER_STOP
        for key in ["normal","hover","pressed","disabled","focus"]:add_theme_stylebox_override(key,StyleBoxEmpty.new())
        visibility_changed.connect(_unwind)

    func sample(unit:float,dark:bool,quiet:bool,percent:int) -> void:
        dp=unit
        night=dark
        observed=maxi(0,stops.find(percent))
        if not held:pending=observed
        if qubit_control:
            accessibility_name=Local.text("模拟量子比特数 %d")%percent
        elif speed_control:
            disabled=quiet
            if disabled:_unwind()
            modulate.a=.48 if quiet else 1.0
            accessibility_name=Local.text("窗口动画速度 %s")%Motion.multiplier(percent)
        else:accessibility_name=Local.text("界面大小 %d%%")%percent
        Meter.attach(self,Meter.STEPS,dp,night,quiet)
        queue_redraw()

    func _unwind() -> void:
        if not held:return
        held=false
        pending=observed
        previewed.emit(stops[observed])
        queue_redraw()

    func _at(x:float) -> void:
        var edge:=inset(size.x/dp)*dp
        var p:=clampf((x-edge)/maxf(1,size.x-2*edge),0.0,1.0)
        var i:=roundi(p*(stops.size()-1))
        if i==pending:return
        pending=i
        previewed.emit(stops[i])
        queue_redraw()

    func _gui_input(event:InputEvent) -> void:
        if event.get_meta("plyra_gui_retirement",false) or (event is InputEventMouseButton and event.canceled):
            _unwind()
            return
        if not is_visible_in_tree() or disabled:return
        if event is InputEventKey and event.pressed and event.keycode in [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN]:
            accept_event()
            var target:=clampi(observed+(1 if event.keycode in [KEY_RIGHT,KEY_UP] else -1),0,stops.size()-1)
            if target!=observed:settled.emit(stops[target])
        elif event is InputEventMouseMotion and held:
            _at(event.position.x)
            accept_event()
        elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
            accept_event()
            if event.pressed:
                held=true
                _at(event.position.x)
            elif held:
                if not Rect2(Vector2.ZERO,size).grow(24*dp).has_point(event.position):
                    _unwind()
                    return
                _at(event.position.x)
                held=false
                if pending!=observed or qubit_control:settled.emit(stops[pending])
                queue_redraw()

    func _draw() -> void:
        var y:=size.y*.5
        var edge:=inset(size.x/dp)*dp
        var ink:=Color.WHITE if night else INK_LIGHT
        var font:=Tokens.emphasis_font()
        var gray:=Color("3e3e42") if night else Color("dddddf")
        if qubit_control:
            var lit:=ACCENT if night else Facet.DAY
            var pt:=roundi(14*dp)
            var baseline:=y+(font.get_ascent(pt)-font.get_descent(pt))*.5
            draw_style_box(Styles.flat(NIGHT if night else Color.WHITE,roundi(5*dp),0),Rect2(Vector2.ZERO,size))
            draw_string(font,Vector2(0,baseline),str(stops[0]),HORIZONTAL_ALIGNMENT_CENTER,edge-3*dp,pt,ink)
            draw_string(font,Vector2(size.x-edge+3*dp,baseline),str(stops[-1]),HORIZONTAL_ALIGNMENT_CENTER,edge-3*dp,pt,ink)
            var stride:=(size.x-2.*edge)/(stops.size()-1)
            var active:=edge+pending*stride
            draw_line(Vector2(edge,y),Vector2(size.x-edge,y),gray,3*dp)
            if active>edge:draw_line(Vector2(edge,y),Vector2(active,y),lit,3*dp)
            for i in stops.size():
                var x:=edge+i*stride
                var half:=dp*(12. if i==pending else 7. if i%2==0 else 4.)
                var color:=lit if i<=pending else Color("838f8e")
                draw_line(Vector2(x,y-half),Vector2(x,y+half),color,(6 if i==pending else 1.4)*dp)
            if held or has_focus():draw_circle(Vector2(active,y),16*dp,Color(lit,.18),true,-1,true)
            return
        var plate:=Styles.flat(NIGHT if night else Color.WHITE,roundi(5*dp if speed_control else y),0)
        draw_style_box(plate,Rect2(Vector2.ZERO,size))
        for i in [0,1]:
            var pt:=roundi((12 if speed_control else 19+9*i)*dp)
            var mark:=Motion.multiplier(stops[0 if i==0 else -1]) if speed_control else "A"
            var baseline:=y+(font.get_ascent(pt)-font.get_descent(pt))*.5
            draw_string(font,Vector2(i*(size.x-edge+4*dp),baseline),mark,HORIZONTAL_ALIGNMENT_CENTER,edge-4*dp,pt,ink)
        draw_line(Vector2(edge,y),Vector2(size.x-edge,y),gray,12*dp,true)
        for i in stops.size():
            var at:=Vector2(lerpf(edge,size.x-edge,float(i)/(stops.size()-1)),y)
            if i==pending:
                if held or has_focus():draw_circle(at,18*dp,Color(ACCENT if night else Facet.DAY,.19),true,-1,true)
                draw_circle(at,11*dp,ACCENT if night else Facet.DAY,true,-1,true)
                draw_circle(at,9*dp,Color.BLACK if night else Color.WHITE,true,-1,true)
            else:
                draw_circle(at,6*dp,gray,true,-1,true)
                draw_circle(at,3.4*dp,Color("787880"),true,-1,true)

# FVPROV1 15159 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJjNDY3ZWFiYjc2ZDE1YmMxMTUzNmIyMmE2NWNhOWM3ODVlOTYzYzk2ZjE0ZDU5MjViNzRiZTAzNDQ1YTM0NmUzIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3Bob25lX3NldHRpbmdzX3dpZGdldHMuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI4MjBjNWYwMjVjOTA3MDhiY2E3Yjc5OWE5NGZlYjE4M2EwMTk2OTZmNDYxYjAxNmU3MDI4MmYzZTRlMDhlNzI2NDZmNzM0MzNmNzI4OTAwYWYwNTUzN2E3NGMwYjYyZDk5MDJlYTUyNjUyNjAwZWY3ZWU0Y2QzYWY0NWZmN2MwYyJ9XX1d FVPROV1-END

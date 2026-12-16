# SPDX-License-Identifier: GPL-3.0-only
extends Control
## A temporary, non-interactive presentation of existing task views. The rear
## draws below windows_layer and this control receives input above it. No
## screenshots, texture readbacks, duplicate windows or saved card positions.
const Light=preload("res://scripts/phone_feedback.gd")
var _speed:=1.0
const Motion=preload("res://scripts/phone_motion.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const ThemeKit=preload("res://scripts/mobile_theme.gd")
const Local=preload("res://scripts/localization.gd")
const Acrylic=preload("res://scripts/ui_acrylic.gd")
signal open_requested(id:int,floating:bool)
signal close_requested(id:int)
signal home_requested
signal layout_changed

var rear:=Control.new()
var shade:=Panel.new()
var count:=Button.new()
var more:=Button.new()
var name_button:=Button.new()
var empty_label:=Label.new()
var home_button:=Button.new()
var close_all:=Button.new()
var sheet:=PanelContainer.new()
var _list:=VBoxContainer.new()
var _scroll:=ScrollContainer.new()
var _popup:=""
var _confirm_needed:=false
var _mode_dark:=true
var _opaque:=false
signal close_all_requested(ids:Array)
var tasks:Array[int]=[]
var selected:=-1
var cards:Dictionary={}
var origin_id:=-1
var origin_mode:=""
var _items:Dictionary={}
var _recent:Array[int]=[]
var _dp:=1.0
var _step:=1.0
var _base:=Rect2()
var _entry:=Rect2()
var _opening:=0.0
var _drag:=Vector2.ZERO
var _gesture:Dictionary={}
var _reduced:=false
var _settle:Tween
var _frame:StyleBoxFlat
var _privacy:StyleBoxFlat
var _landscape:=false
var _surface:StyleBoxFlat
var front_id:=-1
var pulling:=-1
var pull_amount:=0.0
var _entry_shade:=0.0
var _flight:Dictionary={}
var _closing:Tween
var _menu_animation:Tween
var _spring_offset:=Vector2.ZERO
var _skin:StyleBoxFlat

func _init() -> void:
    name="PhoneOverview"
    visible=false
    mouse_filter=MOUSE_FILTER_STOP
    rear.name="OverviewCards"
    rear.visible=false
    rear.mouse_filter=MOUSE_FILTER_IGNORE
    rear.draw.connect(_draw_rear)
    shade.name="OverviewGlass"
    shade.visible=false
    shade.mouse_filter=MOUSE_FILTER_IGNORE
    shade.add_theme_stylebox_override("panel",StyleBoxFlat.new())
    empty_label.text="暂时没有最近使用的应用"
    empty_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    empty_label.mouse_filter=MOUSE_FILTER_IGNORE
    empty_label.add_theme_color_override("font_color",Color.WHITE)
    add_child(empty_label)
    for b in [count,more,name_button,home_button,close_all]:
        _button(b)
        add_child(b)
    count.name="ShowRecentTasks"
    count.pressed.connect(_menu.bind("list"))
    more.name="OverviewOptions"
    more.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    more.accessibility_name="更多操作"
    more.pressed.connect(_menu.bind("actions"))
    name_button.name="TaskOptions"
    name_button.alignment=HORIZONTAL_ALIGNMENT_LEFT
    name_button.pressed.connect(_menu.bind("actions"))
    home_button.name="GoHome"
    home_button.text="返回桌面"
    home_button.pressed.connect(func():home_requested.emit())
    close_all.name="CloseAllTasks"
    close_all.text="全部关闭"
    close_all.pressed.connect(_clear_tasks)
    sheet.name="OverviewSheet"
    sheet.hide()
    add_child(sheet)
    sheet.add_child(_scroll)
    _scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    _list.size_flags_horizontal=SIZE_EXPAND_FILL
    _scroll.add_child(_list)
    _list.minimum_size_changed.connect(func():_fit_sheet.call_deferred())

func _button(b:Button) -> void:
    b.mouse_default_cursor_shape=CURSOR_POINTING_HAND
    b.focus_mode=FOCUS_ALL
    b.clip_text=true
    b.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    b.add_theme_font_override("font",Tokens.emphasis_font())
    for state in ["font_color","font_hover_color","font_pressed_color","font_focus_color","icon_normal_color","icon_pressed_color","icon_hover_color","icon_focus_color"]:
        b.add_theme_color_override(state,Color.WHITE)

func note_focus(id:int) -> void:
    if id<0 or (not _recent.is_empty() and _recent[0]==id):return
    _recent.erase(id)
    _recent.push_front(id)

func forget(id:int) -> void:
    _recent.erase(id)
    if origin_id==id:origin_id=-1

func pull(id:int,amount:float,unit:float,prefs:Dictionary) -> void:
    if visible or prefs.get("reduce_motion",false):return
    if not shade.visible or pulling!=id:
        pulling=id
        Acrylic.configure(shade,true,prefs.get("reduce_transparency",false),0,unit)
        _skin=ThemeKit.flat(Color("17181f") if prefs.dark else Color("f4f5fc"),roundi(17*unit),0)
    pull_amount=clampf(amount,0.0,1.0)
    shade.modulate.a=pull_amount
    shade.show()

func end_pull() -> void:
    if visible:return
    shade.hide()
    shade.modulate.a=1
    pulling=-1
    pull_amount=0.0

func prepare(id:int,mode:String,initial:Rect2,phase:float=0.0) -> void:
    _entry_shade=phase
    origin_id=id
    origin_mode=mode
    _entry=initial
    selected=-1
    if mode!="home":note_focus(id)

func hide_deck() -> void:
    if not visible:return
    _stop()
    _gesture.clear()
    visible=false
    shade.modulate.a=1
    rear.visible=false
    shade.visible=false
    tasks.clear()
    cards.clear()
    _items.clear()
    dismiss_menu()
    origin_id=-1
    origin_mode=""
    _drag=Vector2.ZERO
    _entry=Rect2()
    _opening=0.0

func refresh(area:Rect2,unit:float,windows:Dictionary,icons:Dictionary,prefs:Dictionary) -> void:
    var previous_cards:=cards.duplicate()
    var before:=tasks.duplicate()
    var old:=tasks.find(selected)
    var first:=not visible
    var size_changed:=first or position!=area.position or size!=area.size or unit!=_dp
    _dp=unit
    _reduced=prefs.get("reduce_motion",false)
    _speed=Motion.speed(prefs)
    position=area.position
    size=area.size
    rear.position=position
    rear.size=size
    visible=true
    rear.visible=true
    shade.visible=true
    Acrylic.configure(shade,true,prefs.get("reduce_transparency",false),0,_dp)
    tasks.clear()
    _items.clear()
    for id in _recent:
        if windows.has(id):tasks.append(id)
    var remaining:=windows.keys()
    remaining.reverse()
    for id in remaining:
        if id not in tasks:tasks.append(id)
    _confirm_needed=false
    for id in tasks:
        var record:Dictionary=windows[id]
        if record.kind=="external" or record.app=="terminal":_confirm_needed=true
        var art:Texture2D=icons.get(record.application_key)
        if art==null:art=Icons.badge(record.application_key) if record.kind=="external" else Icons.app(record.app,true)
        # Client surfaces and personal messages, files, photos and terminal
        # output never appear in a switcher, including on a parked task.
        var masked:bool=record.kind!="builtin" or record.app not in ["notes","clock","calculator","settings","performance","converter","calendar"]
        _items[id]={"title":record.title,"art":art,"masked":masked}
    if selected not in tasks:selected=-1 if tasks.is_empty() else tasks[clampi(old,0,tasks.size()-1)]
    if size_changed or before!=tasks:
        dismiss_menu()
        _stop()
        _gesture.clear()
        _drag=Vector2.ZERO
        _opening=0.0
    _configure(prefs)
    if not _reduced and (first or (before!=tasks and not tasks.is_empty())):
        if not first:
            _entry_shade=1.0
            _entry=previous_cards.get(selected,{}).get("rect",Rect2())
            if _entry.has_area():_entry.position+=position
        if not _entry.has_area():
            _entry=Rect2(position+_base.position+_base.size*Vector2(.055,.46),_base.size*.89)
        _opening=1.0
        _settle=create_tween().set_speed_scale(_speed)
        _settle.tween_method(_arrive,0.0,1.0,.36 if first else .28)
    _layout()

func _style(color:Color,radius:int=Tokens.ROW_RADIUS) -> StyleBoxFlat:
    var box:=ThemeKit.flat(color,roundi(radius*_dp),0)
    box.border_color=Color(1,1,1,.18)
    box.set_border_width_all(maxi(1,roundi(_dp)))
    return box

func _configure(prefs:Dictionary) -> void:
    _mode_dark=prefs.get("dark",false)
    _opaque=prefs.get("reduce_transparency",false)
    _frame=_style(Color("17181f") if _mode_dark else Color("f4f5fc"),18)
    _frame.shadow_size=roundi(20*_dp)
    _frame.shadow_color=Color(.01,.02,.09,.32)
    _frame.shadow_offset=Vector2(0,5)*_dp
    _frame.border_color=Color(0,0,0,.2)
    _privacy=_style(Color("1c1e28"),18)
    _privacy.border_color=Color(1,1,1,.06)
    _surface=_style(_frame.bg_color,18)
    _surface.set_border_width_all(0)
    var outline:=_style(Color(1,1,1,.08),22)
    outline.border_color=Color.WHITE
    outline.set_border_width_all(maxi(1,roundi(2*_dp)))
    for button in [name_button,more,count,home_button,close_all]:
        var fill:=Color("30313b") if _opaque else Color(.06,.065,.082,.39)
        var pill:=_style(fill,23)
        pill.border_color=Color(1,1,1,.33)
        Light.attach(button,22*_dp,_reduced)
        button.add_theme_stylebox_override("normal",StyleBoxEmpty.new() if button in [more,name_button] else pill)
        button.add_theme_stylebox_override("disabled",button.get_theme_stylebox("normal"))
        button.add_theme_stylebox_override("pressed",_style(Color(1,1,1,.24),18))
        button.add_theme_stylebox_override("hover",_style(Color(1,1,1,.11),18))
        button.add_theme_stylebox_override("focus",outline)
        button.add_theme_font_size_override("font_size",roundi((13 if button==count else 17)*_dp))
        button.add_theme_constant_override("h_separation",roundi(8*_dp))
    name_button.add_theme_constant_override("icon_max_width",roundi(32*_dp))
    more.icon=Icons.symbol("options",roundi(22*_dp))
    empty_label.add_theme_font_size_override("font_size",roundi(18*_dp))
    _landscape=size.y<400*_dp or size.x>size.y*1.14
    var compact:=size.y<570*_dp
    # Scale the whole page once. Reserve the task action and the close-all
    # target first, then size and offset the overlapping deck within the rest.
    var top:=(0 if _landscape else 52 if compact else 78)*_dp
    var bottom:=(0 if _landscape else 57 if compact else 82)*_dp
    var available:=maxf(20.0,size.y-top-bottom-46*_dp)
    var ratio:=minf(.66 if size.x<360*_dp else .62,available/size.y)
    if _landscape:ratio=minf(ratio,.55)
    var card_size:=(size*ratio).round()
    var center_y:=top+46*_dp+(available-card_size.y)*.5
    if not compact:center_y=clampf(size.y*.49-card_size.y*.5,top+46*_dp,size.y-bottom-card_size.y)
    _base=Rect2(Vector2((size.x-card_size.x)*.5,center_y).round(),card_size)
    _step=maxf(1,size.x*.447)
    count.position=Vector2(17,6 if compact else 18)*_dp
    count.size=Vector2(minf(175*_dp,size.x-96*_dp),42*_dp)
    more.position=Vector2(size.x-61*_dp,count.position.y)
    more.size=Vector2(44,44)*_dp
    empty_label.position=Vector2(0,size.y*.47)
    empty_label.size=Vector2(size.x,40*_dp)
    var feet:=Vector2(minf(218*_dp,size.x*.55),48*_dp)
    var foot_y:=_base.end.y+(size.y-_base.end.y-feet.y)*.51
    close_all.position=Vector2((size.x-feet.x)*.5,foot_y).round()
    close_all.size=feet
    if _landscape:
        close_all.size=Vector2(maxf(64*_dp,_base.position.x-19*_dp),44*_dp)
        close_all.position=Vector2(size.x-close_all.size.x-10*_dp,size.y-52*_dp)
    home_button.size=feet
    home_button.position=Vector2((size.x-feet.x)*.5,empty_label.position.y+50*_dp)
    _labels()

func _labels() -> void:
    var has:=_items.has(selected)
    count.visible=has and not _landscape
    more.visible=has
    name_button.visible=has
    close_all.visible=has
    empty_label.visible=not has
    home_button.visible=not has
    if not has:return
    count.text=Local.text("%d 个后台任务")%tasks.size()
    var label_width:=count.get_theme_font("font").get_string_size(count.text,HORIZONTAL_ALIGNMENT_LEFT,-1,count.get_theme_font_size("font_size")).x
    count.size.x=minf(size.x-96*_dp,maxf(92*_dp,label_width+32*_dp))
    var caption:String=_items[selected].title
    name_button.text=caption
    name_button.icon=_items[selected].art
    name_button.accessibility_name=Local.text(caption)+" · "+Local.text("更多操作")
    name_button.position=_base.position+Vector2(12,-44)*_dp
    name_button.size=Vector2(_base.size.x-20*_dp,44*_dp)

func _layout() -> void:
    cards.clear()
    var active:=tasks.find(selected)
    var bounds:=Rect2(Vector2.ZERO,size)
    var nearest:=INF
    front_id=-1
    # Earlier tasks peek out on the left. Keep one neighbor on either side
    # and cross the Z boundary only after the next page is actually closer.
    for index in range(maxi(0,active-2),mini(tasks.size(),active+3)):
        var id:=tasks[index]
        var dx:=(active-index)*_step+_drag.x
        var distance:=absf(dx)/_step
        if distance>=1.45:continue
        var box:=_base
        box.size=_base.size*(1.0-.096*minf(1,distance))
        # At rest the rear page keeps its outer corner inside the screen.
        # In flight it clears the other card before the stacking order flips.
        var t:=minf(1.0,distance)
        var inset:=size.x*.052
        var dx_at_rest:float=(size.x-box.size.x)*.5-inset
        var arc:=sin(PI*t)
        var slide:=dx_at_rest*t+size.x*(.255*arc*arc+.67*smoothstep(1.0,1.45,distance))
        box.position=_base.get_center()-box.size*.5+Vector2(signf(dx)*slide,_drag.y if id==selected else 0.0)
        if id==selected and not is_zero_approx(_opening):
            box.position=box.position.lerp(_entry.position-position,_opening)
            box.size=box.size.lerp(_entry.size,_opening)
        if id!=selected:
            if _opening>0:
                var slide_in:=smoothstep(0.0,1.0,_opening)
                box.position.x+=signf(dx)*size.x*.25*slide_in
                box.position.y+=size.y*.13*slide_in
            elif _drag.y<0:
                var rise:=smoothstep(0.0,_base.size.y*.68,-_drag.y)
                var gain:=.038*rise
                box.position+=Vector2(-signf(dx)*.058*size.x*rise,0)-box.size*(gain*.5)
                box.size*=1.0+gain
        if _flight.has(id):
            var phase:float=_flight[id]
            var shrink:=1.0-phase*.12
            box.position+=box.size*(1.0-shrink)*.5
            box.size*=shrink
            box.position.y=lerpf(box.position.y,-box.size.y-45*_dp,phase)
        if not bounds.intersects(box):continue
        if distance<nearest:
            nearest=distance
            front_id=id
        cards[id]={"rect":box,"masked":_items[id].masked}
    var fade:=smoothstep(.0,.9,_opening)
    shade.modulate.a=lerpf(1.0,_entry_shade,fade)
    for widget in [count,more,close_all,empty_label,home_button]:
        widget.modulate.a=1.0-fade
        widget.pivot_offset=widget.size*.5
        widget.scale=Vector2.ONE*(1.0-.13*fade)
    if not _flight.is_empty():close_all.modulate.a*=1.0-float(_flight.get(selected,0.0))*.5
    for widget in [count,more,close_all,home_button]:
        widget.disabled=not _popup.is_empty() or not _flight.is_empty()
    var alpha:float=1.0-smoothstep(.06,.62,maxf(_opening,absf(_drag.x)/_step))
    name_button.modulate.a=alpha
    if not cards.has(selected):name_button.modulate.a=0
    if cards.has(selected):
        name_button.position=cards[selected].rect.position+Vector2(12,-44)*_dp
        name_button.modulate.a*=1.0-smoothstep(0.0,82*_dp,-_drag.y)
    name_button.disabled=not _popup.is_empty() or not _flight.is_empty() or name_button.modulate.a<.08
    rear.queue_redraw()
    queue_redraw()
    layout_changed.emit()

func _draw_rear() -> void:
    for layer in [false,true]:
        for id in cards:
            if (id==front_id)!=layer:continue
            var box:Rect2=cards[id].rect
            rear.draw_style_box(_frame,box)
            if cards[id].masked and id!=front_id:_draw_private(rear,id,box)

func _draw_private(layer:Control,id:int,box:Rect2) -> void:
    layer.draw_style_box(_privacy,box)
    var edge:=minf(68*_dp,minf(box.size.x,box.size.y)*.38)
    var midpoint:=box.get_center()
    if box.size.y>135*_dp:
        midpoint.y-=14*_dp
        var line:=midpoint+Vector2(-box.size.x*.5,edge*.5+30*_dp)
        layer.draw_string(Tokens.body_font(),line,Local.text("预览已隐藏"),HORIZONTAL_ALIGNMENT_CENTER,box.size.x,roundi(14*_dp),Color(1,1,1,.77))
    layer.draw_texture_rect(_items[id].art,Rect2(midpoint-Vector2.ONE*edge*.5,Vector2.ONE*edge),false)

func draw_background(view:Control,id:int) -> void:
    if id==pulling and _skin!=null and view.visible:
        view.draw_style_box(_skin,Rect2(Vector2.ZERO,view.size))
        return
    if not visible or not cards.has(id) or not view.visible:return
    # Draw under a live view's children so that transparent areas of an
    # overlapping card never reveal text from the previous page.
    view.draw_style_box(_surface,Rect2(Vector2.ZERO,view.size))

func _draw() -> void:
    if tasks.is_empty():
        var h:=minf(62*_dp,size.y*.26)
        var center:=Vector2(size.x*.5,size.y*.47-h*.7)
        draw_texture_rect(Icons.symbol("workspace",roundi(h)),Rect2(center-Vector2.ONE*h*.5,Vector2.ONE*h),false,Color(1,1,1,.78))
    elif cards.has(front_id) and cards[front_id].masked:
        _draw_private(self,front_id,cards[front_id].rect)
    if not _popup.is_empty():draw_rect(Rect2(Vector2.ZERO,size),Color(.01,.02,.08,.24))


func _arrive(t:float) -> void:
    _reveal(1.0-Motion.response(t))

func _reveal(progress:float) -> void:
    _opening=progress
    _layout()

func _translate(value:Vector2) -> void:
    _drag=value
    _layout()

func _stop() -> void:
    if _closing!=null and _closing.is_valid():_closing.kill()
    _closing=null
    _flight.clear()
    if _settle!=null and _settle.is_valid():_settle.kill()
    _settle=null

func cancel_gesture() -> void:
    if not visible:return
    _stop()
    _gesture.clear()
    _opening=0
    _translate(Vector2.ZERO)

func _snap(index:int) -> void:
    if tasks.is_empty():return
    _stop()
    var old:=tasks.find(selected)
    var next:=clampi(index,0,tasks.size()-1)
    _drag.x-=clampi(next-old,-1,1)*_step
    selected=tasks[next]
    _opening=0
    _labels()
    if _reduced or _drag.length_squared()<.01:
        _translate(Vector2.ZERO)
        return
    _layout()
    _spring_offset=_drag
    _settle=create_tween().set_speed_scale(_speed)
    _settle.tween_method(_snap_step,0.0,1.0,.30)

func _snap_step(t:float) -> void:
    _translate(_spring_offset*(1.0-Motion.response(t)))

func _open(floating:bool) -> void:
    if tasks.has(selected):open_requested.emit(selected,floating)

func _close() -> void:
    if tasks.has(selected):_dismiss([selected],false)

func _dismiss(ids:Array,all:bool) -> void:
    if ids.is_empty() or not _flight.is_empty() or not visible:return
    _stop()
    if _reduced:
        _complete(ids,all)
        return
    _flight[selected]=0.0
    _closing=create_tween().set_speed_scale(_speed)
    _closing.tween_method(_depart.bind(ids),0.0,1.0,.34 if all else .185)
    _closing.finished.connect(_complete.bind(ids,all))

func _depart(t:float,ids:Array) -> void:
    var n:=0
    for id in ids:
        if not cards.has(id) and not _flight.has(id):continue
        var portion:=Motion.cascade(t,n,.18)
        _flight[id]=portion*lerpf(.77,1.0,portion)
        n+=1
    _layout()

func _complete(ids:Array,all:bool) -> void:
    _closing=null
    _flight.clear()
    if not visible:return
    var owner_id:=selected
    if all:
        if tasks==ids:close_all_requested.emit(ids)
    elif owner_id==ids[0]:close_requested.emit(owner_id)
    # If the client is waiting for save/close confirmation, return the task.
    if visible and owner_id==selected and tasks.has(owner_id):_snap(tasks.find(owner_id))

func _at(point:Vector2) -> int:
    if cards.has(front_id) and cards[front_id].rect.has_point(point):return front_id
    for id in cards:
        if cards[id].rect.has_point(point):return id
    return -1

func _begin(point:Vector2) -> void:
    _stop()
    if not is_zero_approx(_opening):
        # Allow a second swipe before the entrance spring has fully settled.
        # Continue from the displayed size instead of skipping to the end.
        var origin:=_opening
        _settle=create_tween().set_speed_scale(_speed)
        _settle.tween_method(_reveal,origin,0.0,.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
    _gesture={"start":point,"last":point,"velocity":Vector2.ZERO,"last_ms":Time.get_ticks_msec(),"offset":_drag.x,"vertical":_drag.y,"card":_at(point),"axis":"","time":Time.get_ticks_msec(),"max":0.0}

func _track(point:Vector2) -> void:
    if _gesture.is_empty():return
    var delta:Vector2=point-_gesture.start
    var now:=Time.get_ticks_msec()
    var ms:int=now-_gesture.last_ms
    if ms>0:
        var velocity:Vector2=(point-_gesture.last)/ms
        _gesture.velocity=(_gesture.velocity as Vector2).lerp(velocity,1.0-exp(-float(ms)/44.0))
        _gesture.last=point
        _gesture.last_ms=now
    _gesture.max=maxf(_gesture.max,delta.length())
    if _gesture.axis.is_empty() and delta.length()>8*_dp:
        if absf(delta.x)>absf(delta.y):_gesture.axis="x"
        elif selected>=0 and _gesture.card==selected:_gesture.axis="y"
        else:_gesture.axis="ignore"
    if _gesture.axis=="x":
        var x:=clampf(_gesture.offset+delta.x,-_step,_step)
        if (x<0 and tasks.find(selected)==0) or (x>0 and tasks.find(selected)==tasks.size()-1):
            x*=.22
        _translate(Vector2(x,0))
    elif _gesture.axis=="y":
        var y:float=delta.y+_gesture.vertical
        _translate(Vector2(0,y if y<0 else minf(28*_dp,.24*y)))

func _end(point:Vector2) -> void:
    if _gesture.is_empty():return
    _track(point)
    var held:=_gesture
    _gesture={}
    var delta:Vector2=point-held.start
    var elapsed:=maxi(1,Time.get_ticks_msec()-held.time)
    var index:=tasks.find(selected)
    if held.axis=="x":
        var quick:bool=absf(delta.x)>24*_dp and absf(held.velocity.x)>.51*_dp and delta.x*held.velocity.x>0
        var step:=int(signf(_drag.x)) if quick or absf(_drag.x)>.32*_step else 0
        _snap(index+step)
    elif held.axis=="y":
        var dismiss:bool=held.card==selected and -delta.y>absf(delta.x)*1.25 and (-delta.y>=minf(108*_dp,_base.size.y*.26) or (-delta.y>=55*_dp and -delta.y/elapsed>.72*_dp))
        if dismiss:_close()
        else:_snap(index)
    elif held.max<=8*_dp and elapsed<500:
        var id:=_at(point)
        if id!=held.card:_snap(index)
        elif id<0:home_requested.emit()
        elif id==selected:_open(false)
        else:_snap(tasks.find(id))
    else:_snap(index)

func _gui_input(event:InputEvent) -> void:
    if not visible:return
    if not _popup.is_empty():
        if event is InputEventMouseButton and event.pressed:
            dismiss_menu()
        accept_event()
        return
    if not _flight.is_empty():
        accept_event()
        return
    if event.get_meta("plyra_gui_retirement",false):
        cancel_gesture()
        accept_event()
        return
    if event is InputEventMouseButton:
        if event.button_index==MOUSE_BUTTON_LEFT:
            if event.pressed:_begin(event.position)
            elif event.canceled:_gesture.clear();_snap(tasks.find(selected))
            else:_end(event.position)
        elif event.pressed:
            if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_LEFT]:_snap(tasks.find(selected)-1)
            if event.button_index in [MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_RIGHT]:_snap(tasks.find(selected)+1)
        accept_event()
    elif event is InputEventMouseMotion and not _gesture.is_empty():
        _track(event.position)
        accept_event()

func handle_key(event:InputEventKey) -> bool:
    if not visible or event.ctrl_pressed or event.alt_pressed or event.meta_pressed:return false
    var key:=event.keycode if event.keycode else event.physical_keycode
    if not event.pressed or event.echo:return false
    if not _popup.is_empty():return false
    match key:
        KEY_LEFT,KEY_PAGEUP:_snap(tasks.find(selected)+1)
        KEY_RIGHT,KEY_PAGEDOWN:_snap(tasks.find(selected)-1)
        KEY_DELETE:_close()
        KEY_F:_open(true)
        KEY_HOME:home_requested.emit()
        KEY_SPACE,KEY_ENTER,KEY_KP_ENTER:
            var owner:=get_viewport().gui_get_focus_owner()
            if owner!=null and is_ancestor_of(owner):return false
            if tasks.is_empty():home_requested.emit()
            else:_open(false)
        _:
            return false
    return true

func dismiss_menu() -> bool:
    if _popup.is_empty():return false
    _popup=""
    if _menu_animation!=null and _menu_animation.is_valid():_menu_animation.kill()
    sheet.hide()
    for item in _list.get_children():
        _list.remove_child(item)
        item.queue_free()
    for button in [name_button,count,more,close_all]:button.disabled=false
    queue_redraw()
    return true

func _row(key:String,label:String,image:Texture2D,action:Callable) -> void:
    var item:=Button.new()
    item.name=key
    _button(item)
    item.text=label
    item.icon=image
    item.alignment=HORIZONTAL_ALIGNMENT_LEFT
    item.custom_minimum_size.y=50*_dp
    item.add_theme_constant_override("icon_max_width",roundi(22*_dp))
    item.add_theme_constant_override("h_separation",roundi(14*_dp))
    item.add_theme_font_size_override("font_size",roundi(16*_dp))
    for state in ["normal","hover","pressed","focus"]:
        var shape:=ThemeKit.flat(Color(1,1,1,0 if state=="normal" else .11),roundi(9*_dp),0)
        shape.content_margin_left=roundf(16*_dp)
        shape.content_margin_right=roundf(12*_dp)
        item.add_theme_stylebox_override(state,shape)
    _list.add_child(item)
    Light.attach(item,9*_dp,_reduced)
    item.pressed.connect(func():
        if dismiss_menu():action.call())

func _fit_sheet() -> void:
    if _popup.is_empty():return
    var width:=minf(size.x-22*_dp,(280 if _popup=="list" else 250)*_dp)
    var height:=minf(size.y-28*_dp,_list.get_combined_minimum_size().y+14*_dp)
    sheet.size=Vector2(width,height)
    var anchor:=Vector2(size.x-sheet.size.x-14*_dp,more.position.y+more.size.y+6*_dp)
    if _popup=="list":anchor.x=count.position.x
    if _popup=="confirm":anchor=(size-sheet.size)*.5
    sheet.position=anchor.clamp(Vector2.ZERO,(size-sheet.size).max(Vector2.ZERO)).round()

func _menu(which:String) -> void:
    if tasks.is_empty() or not visible:return
    dismiss_menu()
    cancel_gesture()
    _popup=which
    var box:=_style(Color("21222b"),15)
    box.set_content_margin_all(roundf(6*_dp))
    box.shadow_size=roundi(18*_dp)
    box.shadow_color=Color(0,0,.04,.33)
    sheet.add_theme_stylebox_override("panel",box)
    sheet.show()
    for button in [name_button,count,more,close_all]:button.disabled=true
    if which=="actions":
        var id:=selected
        _row("ResumeTask","继续使用",Icons.symbol("expand",48),func():open_requested.emit(id,false))
        _row("FloatTask","悬浮打开",Icons.symbol("workspace",48),func():open_requested.emit(id,true))
        _row("CloseTask","关闭此应用",Icons.symbol("close",48),_close)
    elif which=="list":
        for id in tasks:
            _row("JumpToTask%d"%id,_items[id].title,_items[id].art,_jump.bind(id))
    else:
        var warning:=Label.new()
        warning.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        warning.text=Local.text("关闭所有应用？")+"\n"+Local.text("终端会话可能结束。请先保存工作。")
        warning.add_theme_font_size_override("font_size",roundi(15*_dp))
        warning.add_theme_color_override("font_color",Color.WHITE)
        warning.add_theme_stylebox_override("normal",ThemeKit.flat(Color.TRANSPARENT,0,roundi(12*_dp)))
        _list.add_child(warning)
        _row("CancelCloseAll","取消",Icons.symbol("back",48),func():pass)
        _row("ConfirmCloseAll","全部关闭",Icons.symbol("close",48),_confirm_all.bind(tasks.duplicate()))
    _scroll.scroll_vertical=0
    _fit_sheet()
    sheet.scale=Vector2.ONE
    sheet.modulate.a=1.0
    if not _reduced:
        sheet.pivot_offset=Vector2(sheet.size.x if which=="actions" else 0.0,0.0) if which!="confirm" else sheet.size*.5
        _menu_animation=create_tween().set_speed_scale(_speed)
        _menu_animation.tween_method(_menu_step,0.0,1.0,.24)
    queue_redraw()

func _menu_step(t:float) -> void:
    sheet.modulate.a=smoothstep(0,.55,t)
    sheet.scale=Vector2.ONE*(.84+.16*Motion.response(t))

func _jump(id:int) -> void:
    if tasks.has(id):_snap(tasks.find(id))

func _clear_tasks() -> void:
    if tasks.is_empty() or not visible:return
    if _confirm_needed:_menu("confirm")
    else:_confirm_all(tasks.duplicate())

func _confirm_all(ids:Array) -> void:
    if visible and ids==tasks:_dismiss(ids,true)

# FVPROV1 28761 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIzOTk0Y2IxZDc5MGM4ZGQzM2I2NjY1OWQxZTE0NzI2OTIyMmY5YjlhMmRiZGQxNGM0NDUzNWQyYTgzODRkM2ZiIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3Bob25lX292ZXJ2aWV3LmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiNzliMjc4OWIzYmM0MmNmZWYzNTUzZTIxNzY3OTE2NmI5NmMzOTViNWVmZDk1ZWVmYWEyMmVhNGE4OTcyYWRiNjU1ZmUzYzQyM2E4YmFiMDk2OGJmYzY0NjlmOWRkNmMzMjVkNDcyZGE3NTgzMzVhNTM5NWE1OTA4YmUwOGYwMDkifV19XQ== FVPROV1-END

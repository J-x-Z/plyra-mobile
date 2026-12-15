# SPDX-License-Identifier: GPL-3.0-only
extends "res://scripts/handset/pane.gd"
const Radio=preload("res://scripts/handset/radio.gd")
const STATES:=["未知状态","正在拨号","等待接听","来电","通话中","已保持","等待中的来电","已结束"]
var radio:=Radio.new()
var book:Books
var service:Label
var digits:Label
var who:Label
var dial:Button
var add:Button
var sms:Button
var status:Label
var keypad:GridContainer
var current:VBoxContainer
var backspace:Button
var retry:Button
var _number:=""
var _confirmed:=""
var _last_dial:=""
var _active:=false
var _timer:=Timer.new()
var _clear_hold:=Timer.new()
var _ignore_release:=false
var _next_lookup:=false
var _last_calls:Array=[]

func _build()->void:
    add_child(radio)
    radio.bind(live)
    radio.finished.connect(_finished)
    var top:=row(sheet)
    service=label(top,"正在检查通话服务",14,"muted",true)
    service.size_flags_horizontal=SIZE_EXPAND_FILL
    retry=icon_button(top,"RetryVoice","刷新",_probe,"refresh")
    current=stack(sheet)
    current.hide()
    var pad:=stack(sheet,4)
    pad.size_flags_vertical=SIZE_EXPAND_FILL
    pad.alignment=BoxContainer.ALIGNMENT_CENTER
    who=label(pad,"",17,"accent")
    who.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    who.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
    digits=label(pad,"",39)
    digits.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    digits.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    Metrics.minimum(digits,Vector2(0,64),dp)
    var controls:=row(pad,4)
    add=button(controls,"SaveNumber","联系人",_contacts,"contacts","accent",46)
    sms=button(controls,"WriteMessage","信息",_message,"messages","accent",46)
    backspace=icon_button(controls,"DeleteDigit","退格",_erase,"erase")
    add_child(_clear_hold);_clear_hold.one_shot=true
    _clear_hold.timeout.connect(func():
        if live() and backspace.button_pressed:
            _ignore_release=true;_number="";_refresh())
    backspace.button_down.connect(func():_ignore_release=false;_clear_hold.start(.55))
    backspace.button_up.connect(_clear_hold.stop)
    keypad=GridContainer.new()
    keypad.columns=3
    Metrics.constant(keypad,"h_separation",9,dp)
    Metrics.constant(keypad,"v_separation",9,dp)
    sheet.add_child(keypad)
    var keys:=["1","2","3","4","5","6","7","8","9","+","0","#"]
    var letters:=["","ABC","DEF","GHI","JKL","MNO","PQRS","TUV","WXYZ","","",""]
    for i in keys.size():
        var key:String=keys[i]
        var b:=button(keypad,"Key%d"%i,"",_digit.bind(key),"","normal",68)
        b.accessibility_name=key
        var body:=stack(b,0)
        body.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
        body.alignment=BoxContainer.ALIGNMENT_CENTER
        body.mouse_filter=MOUSE_FILTER_IGNORE
        label(body,key,29).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        if letters[i]!="":label(body,letters[i],10,"muted").horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    var bottom:=row(sheet)
    var star_key:=button(bottom,"StarKey","*",_digit.bind("*"),"","link",54)
    star_key.size_flags_horizontal=SIZE_SHRINK_CENTER
    Metrics.font_size(star_key,"font_size",30,dp)
    dial=button(bottom,"Dial","拨号",_dial,"phone","primary",58)
    icon_button(bottom,"ClearNumber","清空",_clear,"trash")
    status=label(sheet,"",14,"muted",true)
    status.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    _timer.one_shot=true
    _timer.timeout.connect(_poll)
    add_child(_timer)
    resized.connect(_fit)
    _refresh()

func activate()->void:
    book=Books.contacts()
    visibility_changed.connect(_visibility)
    if is_visible_in_tree():_probe.call_deferred()
    _refresh()

func _fit()->void:
    if not is_instance_valid(digits) or not is_instance_valid(keypad) or size.y<=0:return
    var available:=size.y/dp
    var compact:=available<620.
    var short:=available<510.
    Metrics.constant(sheet,"separation",6 if compact else 12,dp)
    Metrics.constant(keypad,"v_separation",5 if compact else 9,dp)
    Metrics.minimum(digits,Vector2(0,40 if compact else 64),dp)
    var height:=clampi(floori((available-266.)/4.),48,72)
    for b in keypad.get_children():
        Metrics.minimum(b,Vector2(46,height),dp)
        var content:=b.get_child(0)
        Metrics.font_size(content.get_child(0),"font_size",23 if compact else 29,dp)
        if content.get_child_count()>1:content.get_child(1).visible=not short
    _fit_number()

func _fit_number()->void:
    var wide:=size.x/dp>=345.
    var px:=24 if _number.length()>11 else 33 if _number.length()>8 else 38
    if not wide:px=mini(px,19 if _number.length()>13 else 25 if _number.length()>10 else 30)
    Metrics.font_size(digits,"font_size",px,dp)

func _visibility()->void:
    _confirmed=""
    _timer.stop()
    _clear_hold.stop()
    if is_visible_in_tree():
        book.reload()
        _last_calls.clear()
        clear_list(current)
        current.hide()
        _active=false
        _refresh()
        _probe.call_deferred()

func _probe()->void:
    if not live() or radio.busy():return
    _timer.stop()
    _confirmed=""
    if radio.request("probe"):_refresh()

func _poll()->void:
    if not is_visible_in_tree() or radio.busy():return
    if not live():
        if _active or _next_lookup:_timer.start(1.4)
        return
    if radio.voice:radio.request("calls")

func _finished(op:String,result:Dictionary)->void:
    if result.code=="READY" and radio.voice and live():
        _poll()
    elif result.code=="DONE":
        _calls(result.items)
    elif result.code=="ACCEPTED":
        _next_lookup=true
        if live():_timer.start(.35)
    elif op in Radio.WRITE:
        _next_lookup=false
    if radio.token.is_empty():
        _last_calls.clear()
        clear_list(current)
        current.hide()
        _active=false
    _refresh()

func _calls(items:Array)->void:
    if items==_last_calls:
        if _active or _next_lookup:_timer.start(1.4)
        _next_lookup=false
        return
    _last_calls=items.duplicate(true)
    clear_list(current)
    _active=false
    for r in items:
        if r.state not in [1,2,3,4,5,6]:continue
        _active=true
        var name_text:=book.lookup(r.number)
        if name_text.is_empty():name_text=r.number
        if name_text.is_empty():name_text=Local.text("未知号码")
        var line:=label(current,name_text+"  ·  "+Local.text(STATES[r.state]),18,"accent",true)
        line.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
        var bar:=row(current)
        if r.state in [3,6]:button(bar,"Answer"+r.id,"接听",_call_action.bind("answer",r.id),"phone","primary")
        button(bar,"Hangup"+r.id,"挂断",_call_action.bind("hangup",r.id),"phone","warning")
    current.visible=_active
    if _active or _next_lookup:_timer.start(1.4)
    _next_lookup=false

func _call_action(op:String,id:String)->void:
    if not _active or not live() or radio.busy():return
    _timer.stop()
    if radio.request(op,id):_refresh()

func _digit(value:String)->void:
    if value=="+" and _number!="" or _number.length()>=16:return
    _number+=value
    _confirmed=""
    _refresh()

func _erase()->void:
    if _ignore_release:_ignore_release=false;return
    if not _number.is_empty():_number=_number.left(-1)
    _confirmed=""
    _refresh()

func _clear()->void:
    _number="";_confirmed=""
    _refresh()

func receive(value:String)->void:
    var n:=Books.number(value)
    if not n.is_empty():
        book.reload()
        _number=n
        _confirmed=""
        _refresh()

func _contacts()->void:go("contacts",Books.number(_number),add)
func _message()->void:go("messages",Books.number(_number),sms)

func _dial()->void:
    var n:=Books.number(_number)
    if not live() or n=="" or radio.busy() or _active or not radio.voice or not radio.registered:return
    if _confirmed!=n:
        _confirmed=n
        set_process(true)
        _refresh()
        return
    _confirmed=""
    if radio.request("dial",n):
        _last_dial=n
        _refresh()
    else:state(status,"未发起通话","warning")

func _process(_delta:float)->void:
    if _confirmed.is_empty():
        set_process(false)
    elif not live():
        _confirmed=""
        _refresh()
        set_process(false)

func _refresh()->void:
    var n:=Books.number(_number)
    var has_number:=not n.is_empty()
    var busy:=radio.busy()
    digits.text=_number if not _number.is_empty() else "输入号码"
    digits.add_theme_color_override("font_color",ink if _number!="" else muted)
    _fit_number()
    who.text=book.lookup(_number) if book!=null else ""
    who.visible=who.text!=""
    backspace.disabled=_number==""
    sms.disabled=not has_number
    add.disabled=not has_number and _number!=""
    dial.disabled=not has_number or busy or not radio.registered or not radio.voice or _active
    dial.text="确认呼叫" if _confirmed!="" else "拨号"
    dial.accessibility_name=dial.text
    retry.disabled=busy
    state(service,"正在检查通话服务" if busy and radio.token.is_empty() else radio.status(false),"accent" if radio.voice and radio.registered else "muted")
    if _confirmed!="":state(status,Local.text("再次轻点呼叫 %s")%_confirmed,"accent")
    elif _number.contains("#") or _number.contains("*"):state(status,"仅支持普通电话号码","warning")
    elif busy and _last_dial!="":state(status,"正在获取通话状态")
    else:state(status,"")

func navigate_back()->bool:
    if _confirmed.is_empty():return false
    _confirmed=""
    _refresh()
    return true

# SPDX-License-Identifier: GPL-3.0-only
extends "res://scripts/handset/pane.gd"
## Local SMS drafts are deliberately separate from network chat. Nothing is
## queued for transmission when offline. Resuming never replays a send.
const Radio=preload("res://scripts/handset/radio.gd")
var radio:=Radio.new()
var book:Books
var drafts:Books
var service:Label
var refresh:Button
var listing:VBoxContainer
var items:VBoxContainer
var inbox:VBoxContainer
var read_inbox:Button
var read_status:Label
var compose:VBoxContainer
var number:LineEdit
var body:TextEdit
var status:Label
var list_status:Label
var length_label:Label
var send:Button
var trash:Button
var address:Button
var quote:Label
var name_hint:Label
var _slot:=""
var _changed:=false
var _editing:=false
var _removing:=false
var _approval:=[]
var _sending:=false
var _save_timer:=Timer.new()

func _build()->void:
    add_child(radio);radio.bind(live)
    radio.finished.connect(_finished)
    add_child(_save_timer);_save_timer.one_shot=true
    _save_timer.timeout.connect(_save)
    var top:=row(sheet)
    service=label(top,"正在检查短信服务",14,"muted",true)
    service.size_flags_horizontal=SIZE_EXPAND_FILL
    refresh=icon_button(top,"RefreshSMS","刷新",_probe,"refresh")
    listing=stack(sheet,14)
    button(listing,"NewSMS","写短信",_open.bind("",""),"edit","primary",56)
    list_status=label(listing,"",14,"muted",true)
    items=stack(listing,6)
    var header:=row(listing)
    var heading:=label(header,"收件箱",20)
    heading.size_flags_horizontal=SIZE_EXPAND_FILL
    read_inbox=button(header,"ReadInbox","读取短信",_inbox,"messages","accent",46)
    read_status=label(listing,"",14,"muted",true)
    inbox=stack(listing,8)
    compose=stack(sheet,11)
    var to:=row(compose,5)
    icon_button(to,"Up","返回信息",navigate_back,"back")
    number=edit(to,"Recipient","收件号码",40)
    number.virtual_keyboard_type=LineEdit.KEYBOARD_TYPE_PHONE
    address=icon_button(to,"SaveRecipient","保存号码",_contact,"contacts")
    name_hint=label(compose,"",15,"accent")
    name_hint.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
    quote=label(compose,"",15,"muted",true)
    quote.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
    body=TextEdit.new()
    body.name="SMSBody"
    body.placeholder_text="短信内容"
    body.accessibility_name="短信内容"
    body.virtual_keyboard_enabled=false
    body.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
    body.size_flags_vertical=SIZE_EXPAND_FILL
    Metrics.minimum(body,Vector2(0,155),dp)
    Metrics.font_size(body,"font_size",18,dp)
    compose.add_child(body)
    number.text_submitted.connect(func(_v):body.grab_focus())
    number.text_changed.connect(func(_v):
        state(quote,"")
        _change())
    body.text_changed.connect(_change)
    var line:=row(compose)
    status=label(line,"",14,"muted",true)
    status.size_flags_horizontal=SIZE_EXPAND_FILL
    length_label=label(line,"",13,"muted")
    Metrics.minimum(length_label,Vector2(78,0),dp)
    length_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    var bottom:=row(compose,7)
    trash=icon_button(bottom,"DeleteDraft","删除草稿",_delete,"trash","warning")
    button(bottom,"SaveDraft","存草稿",_leave,"","normal",54)
    send=button(bottom,"SendSMS","发送",_send,"messages","primary",54)
    compose.hide()

func activate()->void:
    drafts=Books.drafts()
    book=Books.contacts()
    visibility_changed.connect(_visibility)
    _list()
    if is_visible_in_tree():_probe.call_deferred()

func _visibility()->void:
    _approval=[]
    _removing=false
    if not is_visible_in_tree():
        _save()
        return
    book.reload()
    _refresh()
    _probe.call_deferred()

func _exit_tree()->void:
    if _started:_save()

func _probe()->void:
    if not live() or radio.busy():return
    _approval=[]
    clear_list(inbox)
    state(read_status,"")
    radio.request("probe")
    _refresh()

func _inbox()->void:
    if radio.request("inbox"):
        state(read_status,"正在读取短信")
        _refresh()

func _finished(op:String,result:Dictionary)->void:
    if op=="send":
        _sending=false
        number.editable=true;body.editable=true
        if result.code=="ACCEPTED":
            var next:=drafts.data.duplicate(true)
            next.erase(_slot)
            if drafts.save(next):
                _changed=false
                _list()
                state(list_status,"调制解调器已接受发送请求","accent")
            else:state(status,"请求已提交，草稿未删除，请勿重发","warning")
        else:state(status,"发送结果未确认，已保留草稿" if result.code=="UNCERTAIN" else "短信未发送，已保留草稿","warning")
    if op=="inbox":
        clear_list(inbox)
        if result.code!="DONE":state(read_status,"无法读取收件箱","warning")
        else:
            state(read_status,"仅显示最近一批消息" if result.more else "没有收到的短信" if result.items.is_empty() else "")
            for record in result.items:
                var from:=book.lookup(record.number)
                if from.is_empty():from=record.number
                if from.is_empty():from=Local.text("未知号码")
                var b:=button(inbox,"Reply"+record.id,from,_open.bind(record.number,record.body),"messages","normal",50)
                b.alignment=HORIZONTAL_ALIGNMENT_LEFT
                b.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
                b.disabled=Books.number(record.number)==""
                label(inbox,record.body if record.body!="" else Local.text("不支持的短信内容"),16,"ink",true).auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
                label(inbox,record.at.replace("T"," ").left(16),13,"muted")
    _refresh()

func _contact()->void:
    if _save():go("contacts",Books.number(number.text),address)

func _list()->void:
    _editing=false
    compose.hide();listing.show()
    _approval=[];_removing=false
    _slot=""
    clear_list(items)
    if not drafts.ready:state(list_status,"草稿文件暂不可读，原件已保留","warning")
    else:state(list_status,"本机草稿" if not drafts.data.is_empty() else "草稿只保存在本机")
    for key in drafts.data:
        var item:Dictionary=drafts.data[key]
        var recipient:=book.lookup(item.to)
        if recipient.is_empty():recipient=item.to
        if recipient.is_empty():recipient=Local.text("未填写号码")
        var b:=button(items,"Draft%d"%items.get_child_count(),recipient,_resume.bind(key,""),"edit","normal",58)
        b.alignment=HORIZONTAL_ALIGNMENT_LEFT
        b.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
    _refresh()
    enter_page()

func _open(raw:String,reply:String)->void:
    if not drafts.ready or _sending:return
    if _editing and not _save():return
    var n:=Books.number(raw)
    var key:=n if n!="" else "compose"
    if key not in drafts.data and drafts.data.size()>=Books.MAX_DRAFTS:
        state(list_status,"草稿已满，请先清理一份","warning");return
    _resume(key,reply)

func _resume(key:String,reply:String)->void:
    _slot=key
    _editing=false
    _removing=false;_approval=[]
    var draft:Dictionary=drafts.data.get(key,{})
    number.text=draft.get("to","" if key=="compose" else key)
    body.text=draft.get("body","")
    body.set_caret_line(body.get_line_count()-1)
    body.set_caret_column(body.get_line(body.get_caret_line()).length())
    state(quote,reply.left(128))
    state(status,"草稿已保存" if not draft.is_empty() else "只保存在这台设备上")
    listing.hide();compose.show()
    _changed=false
    _editing=true
    _refresh()
    enter_page()

func receive(raw:String)->void:
    if Books.number(raw)!="":_open(raw,"")

func _change()->void:
    if not _editing or _sending:return
    _approval=[];_removing=false
    _changed=true
    _save_timer.start(.42)
    state(status,"正在编辑")
    _refresh()

func _save()->bool:
    _save_timer.stop()
    if not _changed:return true
    if not _editing or not drafts.ready or body.text.length()>640:
        state(status,"草稿未保存，请检查长度","warning");return false
    var next:=drafts.data.duplicate(true)
    var key:=Books.number(number.text)
    if key.is_empty():key="compose"
    if key!=_slot and next.has(key):
        state(status,"该号码已有草稿，请先处理原草稿","warning");return false
    next.erase(_slot)
    if body.text!="" or number.text!="":next[key]={"to":number.text,"body":body.text}
    if not drafts.save(next):
        state(status,"未能保存，请检查存储空间或重新打开","warning");return false
    _slot=key
    _changed=false
    state(status,"草稿已保存" if next.has(key) else "空白草稿")
    return true

func _leave()->void:
    if not _sending and _save():_list()

func _delete()->void:
    if not _editing or _sending:return
    _approval=[]
    if not _removing:
        _removing=true
        state(status,"再次轻点以删除","warning")
        _refresh()
        return
    var next:=drafts.data.duplicate(true)
    if next.erase(_slot) and not drafts.save(next):
        state(status,"未能删除草稿","warning");return
    _save_timer.stop()
    _changed=false
    _list()

func _send()->void:
    if not live() or not _editing or _sending or radio.busy() or not radio.sms or not radio.registered:return
    var n:=Books.number(number.text)
    if n.is_empty() or body.text.strip_edges().is_empty() or body.text.length()>640 or not _save():return
    _removing=false
    var ticket:=[radio.token,n,body.text]
    if _approval!=ticket:
        _approval=ticket
        set_process(true)
        state(status,Local.text("确认发给 %s，可能产生短信费用")%n,"warning")
        _refresh()
        return
    _approval=[]
    if radio.request("send",n,body.text):
        _sending=true
        number.editable=false;body.editable=false
        state(status,"正在提交短信")
    else:state(status,"短信未发送，已保留草稿","warning")
    _refresh()

func _process(_delta:float)->void:
    if _approval.is_empty():
        set_process(false)
    elif not live():
        _approval=[]
        state(status,"草稿已保存")
        _refresh()
        set_process(false)

func _refresh()->void:
    if book==null or not is_instance_valid(send):return
    var busy:=radio.busy()
    state(service,"正在检查短信服务" if busy and radio.token=="" else radio.status(true),"accent" if radio.sms and radio.registered else "muted")
    refresh.disabled=busy
    read_inbox.disabled=busy or not radio.sms
    if not radio.sms and not busy:state(read_status,"连接短信服务后可手动读取")
    var has_number:=Books.number(number.text)!=""
    name_hint.text=book.lookup(number.text)
    name_hint.visible=name_hint.text!=""
    length_label.text="%d / 640"%body.text.length()
    length_label.add_theme_color_override("font_color",warning if body.text.length()>640 else muted)
    address.disabled=_sending or not has_number
    trash.disabled=_sending
    send.disabled=busy or _sending or not has_number or not radio.sms or not radio.registered or body.text.strip_edges().is_empty() or body.text.length()>640
    send.text="确认发送" if not _approval.is_empty() else "发送"

func navigate_back()->bool:
    if not _editing:return false
    if _removing or not _approval.is_empty():
        _removing=false
        _approval=[]
        state(status,"草稿已保存" if not _changed else "正在编辑")
        _refresh()
    else:_leave()
    return true

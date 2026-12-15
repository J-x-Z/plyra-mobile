# SPDX-License-Identifier: GPL-3.0-only
extends "res://scripts/handset/pane.gd"
var book:Books
var listing:VBoxContainer
var detail:VBoxContainer
var form:VBoxContainer
var cards:VBoxContainer
var search:LineEdit
var count:Label
var full_name:LineEdit
var tel:LineEdit
var note:Label
var notice:Label
var selected:=""
var filter_stars:=false
var removing:=false
var adding:Button
var favorite:Button
var remove:Button
var empty:VBoxContainer
var title:Label
var digits:Label
var monogram:Label
var marked:Button
var fallback:Label

func _build()->void:
    listing=stack(sheet,13)
    var header:=row(listing)
    search=edit(header,"FindContact","查找姓名或号码",48)
    search.text_changed.connect(func(_value):_list())
    adding=icon_button(header,"NewContact","新建联系人",_add,"add","primary")
    var options:=row(listing)
    count=label(options,"",14,"muted")
    count.size_flags_horizontal=SIZE_EXPAND_FILL
    favorite=button(options,"Favorites","收藏",_filter,"star","link",45)
    favorite.size_flags_horizontal=SIZE_SHRINK_END
    Metrics.minimum(favorite,Vector2(115,45),dp)
    empty=stack(listing,12)
    empty.size_flags_vertical=SIZE_EXPAND_FILL
    empty.alignment=BoxContainer.ALIGNMENT_CENTER
    var glyph:=TextureRect.new()
    glyph.texture=Icons.app("contacts",true)
    glyph.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    glyph.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    glyph.texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    glyph.self_modulate=accent
    Metrics.minimum(glyph,Vector2(0,86),dp)
    empty.add_child(glyph)
    fallback=label(empty,"",19,"ink",true)
    fallback.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    var subtitle:=label(empty,"只保存在这台设备上",15,"muted",true)
    subtitle.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    var first:=button(empty,"FirstContact","新建联系人",_add,"add","primary")
    first.size_flags_horizontal=SIZE_SHRINK_CENTER
    Metrics.minimum(first,Vector2(187,52),dp)
    var bottom:=Control.new()
    Metrics.minimum(bottom,Vector2(0,96),dp)
    empty.add_child(bottom)
    cards=stack(listing,4)
    detail=stack(sheet,15)
    var up:=icon_button(detail,"Up","联系人",_home,"back")
    up.size_flags_horizontal=SIZE_SHRINK_BEGIN
    monogram=label(detail,"",60,"accent")
    monogram.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    title=label(detail,"",28,"ink",true)
    title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    digits=label(detail,"",20,"muted")
    digits.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    var reach:=row(detail)
    var call_btn:=button(reach,"CallContact","通话",func():_route("phone","CallContact"),"phone","primary",56)
    var msg_btn:=button(reach,"MessageContact","信息",func():_route("messages","MessageContact"),"messages","normal",56)
    call_btn.accessibility_name="转到拨号盘"
    msg_btn.accessibility_name="写短信"
    var actions:=row(detail)
    marked=button(actions,"ToggleFavorite","收藏",_star,"star")
    button(actions,"EditContact","编辑",_edit,"edit")
    remove=button(detail,"RemoveContact","删除联系人",_remove,"trash","warning")
    notice=label(detail,"",14,"muted",true)
    form=stack(sheet,12)
    label(form,"姓名",15,"muted")
    full_name=edit(form,"ContactName","姓名",48)
    full_name.text_submitted.connect(func(_v):tel.grab_focus())
    label(form,"电话号码",15,"muted")
    tel=edit(form,"ContactNumber","号码或国际号码",40)
    tel.virtual_keyboard_type=LineEdit.KEYBOARD_TYPE_PHONE
    tel.text_submitted.connect(func(_v):
        if live():_save())
    note=label(form,"",14,"muted",true)
    var tools:=row(form)
    button(tools,"CancelContact","取消",navigate_back,"","link")
    button(tools,"SaveContact","保存",_save,"check","primary")
    detail.hide()
    form.hide()

func activate()->void:
    book=Books.contacts()
    _home()

func _route(app:String,key:String)->void:
    go(app,selected,detail.find_child(key,true,false))

func _refresh()->void:
    if book==null:return
    _list()
    if detail.visible and book.data.has(selected):_show(selected)

func _home()->void:
    listing.show();detail.hide();form.hide()
    selected=""
    _list()
    enter_page()

func _filter()->void:
    filter_stars=not filter_stars
    _list()

func _list()->void:
    clear_list(cards)
    favorite.text="全部" if filter_stars else "收藏"
    favorite.accessibility_name=favorite.text
    favorite.set_meta("app_role","accent" if filter_stars else "link")
    _style(favorite)
    adding.disabled=not book.ready
    var names:=book.data.keys()
    names.sort_custom(func(a,b):
        if book.data[a].star!=book.data[b].star:return book.data[a].star
        return book.data[a].name.naturalnocasecmp_to(book.data[b].name)<0)
    var query:=search.text.strip_edges().to_lower()
    for num in names:
        var v:Dictionary=book.data[num]
        if filter_stars and not v.star:continue
        if not query.is_empty() and not v.name.to_lower().contains(query) and not num.contains(query):continue
        var item:=button(cards,"Contact%d"%cards.get_child_count(),"",_show.bind(num),"","normal",68)
        item.accessibility_name=v.name
        var content:=HBoxContainer.new()
        item.add_child(content)
        content.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
        content.mouse_filter=MOUSE_FILTER_IGNORE
        var badge:=label(content,v.name.left(1).to_upper(),22,"accent")
        badge.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
        badge.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        Metrics.minimum(badge,Vector2(51,0),dp)
        var copy:=stack(content,1)
        copy.mouse_filter=MOUSE_FILTER_IGNORE
        copy.alignment=BoxContainer.ALIGNMENT_CENTER
        label(copy,v.name,17).auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
        label(copy,num,14,"muted")
        if v.star:
            var mark:=TextureRect.new()
            mark.mouse_filter=MOUSE_FILTER_IGNORE
            mark.texture=Icons.symbol("star",roundi(18*dp))
            mark.stretch_mode=TextureRect.STRETCH_KEEP_CENTERED
            mark.self_modulate=accent
            Metrics.minimum(mark,Vector2(44,0),dp)
            content.add_child(mark)
    count.text=Local.text("%d 位联系人")%cards.get_child_count() if book.ready else "联系人文件暂不可读"
    empty.visible=cards.get_child_count()==0 and book.ready
    cards.visible=not empty.visible
    fallback.text="没有找到联系人" if query!="" else "尚未收藏联系人" if filter_stars else "还没有联系人"

func _show(n:String)->void:
    if not book.data.has(n):return
    listing.hide();form.hide();detail.show()
    selected=n;removing=false
    var v:Dictionary=book.data[n]
    title.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
    monogram.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
    title.text=v.name
    monogram.text=v.name.left(1).to_upper()
    digits.text=n
    marked.text="取消收藏" if v.star else "收藏"
    marked.accessibility_name=marked.text
    marked.set_meta("app_role","accent" if v.star else "normal")
    _style(marked)
    remove.text="删除联系人"
    state(notice,"")
    enter_page()

func _add()->void:
    selected=""
    _edit()

func receive(raw:String)->void:
    var n:=Books.number(raw)
    if n=="" or not book.ready:return
    if book.data.has(n):_show(n)
    else:
        _add()
        tel.text=n

func _edit()->void:
    if not book.ready:return
    listing.hide();detail.hide();form.show()
    full_name.text=book.lookup(selected)
    tel.text=selected
    state(note,"只保存在这台设备上")
    enter_page()

func _save()->void:
    var who:=full_name.text.strip_edges()
    var n:=Books.number(tel.text)
    if not Books.safe_line(who,48):
        state(note,"请输入姓名","warning");return
    if n.is_empty():
        state(note,"请输入有效的电话号码","warning");return
    if n!=selected and book.data.has(n):
        state(note,"号码已在联系人中","warning");return
    var next:=book.data.duplicate(true)
    var star:bool=next.get(selected,{}).get("star",false)
    next.erase(selected)
    next[n]={"name":who,"star":star}
    if not book.save(next):
        state(note,"未能保存，请检查存储空间或重新打开","warning");return
    search.clear();filter_stars=false
    _show(n)

func _star()->void:
    if not book.data.has(selected):return
    var next:=book.data.duplicate(true)
    next[selected].star=not next[selected].star
    if book.save(next):_show(selected)
    else:state(notice,"未能保存，请检查存储空间或重新打开","warning")

func _remove()->void:
    if not removing:
        removing=true
        remove.text="再次轻点以删除"
        return
    var next:=book.data.duplicate(true)
    if next.erase(selected) and book.save(next):_home()
    else:state(notice,"未能保存，请检查存储空间或重新打开","warning")

func navigate_back()->bool:
    if detail.visible and removing:_show(selected)
    elif form.visible and selected!="":_show(selected)
    elif not listing.visible:_home()
    elif not search.text.is_empty():
        search.clear()
        _list()
    elif filter_stars:_filter()
    else:return false
    return true

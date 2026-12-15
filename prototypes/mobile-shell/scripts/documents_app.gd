# SPDX-License-Identifier: GPL-3.0-only
extends VBoxContainer
## Local documents and explicitly chosen text imports. System-provider file
## grants remain under their original owner and never become editor paths.
const Documents=preload("res://scripts/storage/document_store.gd")
const Store=preload("res://scripts/storage/mobile_store.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Metrics=preload("res://scripts/gui_metrics.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
signal editing_changed(active:bool)
signal persisted(path:String,baseline:String,content_sha:String,fingerprint:String)
var browse:=VBoxContainer.new()
var toolbar:=HBoxContainer.new()
var create_button:=Button.new()
var import_button:=Button.new()
var archive_button:=Button.new()
var search:=LineEdit.new()
var scroll:=ScrollContainer.new()
var list:=ItemList.new()
var empty:=VBoxContainer.new()
var emblem:=TextureRect.new()
var empty_title:=Label.new()
var actions:=HBoxContainer.new()
var open_button:=Button.new()
var move_button:=Button.new()
var edit:=VBoxContainer.new()
var header:=HBoxContainer.new()
var back:=Button.new()
var transfer:=Button.new()
var field:=LineEdit.new()
var body:=TextEdit.new()
var hint:=Label.new()
var duplicate:=Button.new()
var chooser:FileDialog
var picker:=preload("res://scripts/touch_file_picker.gd").new()
var dp:=1.0
var _archive:=false
var _legacy:=PackedStringArray()
var _limited:=false
var _items:Array[Dictionary]=[]
var _opened:Dictionary={}
var _baseline:=""
var _pending:=false
var _remaining:=-1.0
var _loading:=false
var _loaded_name:=""
var _chooser_export:=false
var _export_body:=""

func _init() -> void:
    name="PrivateDocuments"
    size_flags_vertical=SIZE_EXPAND_FILL
    add_child(browse)
    browse.size_flags_vertical=SIZE_EXPAND_FILL
    browse.add_child(toolbar)
    create_button.text="新建"
    import_button.text="导入"
    archive_button.tooltip_text="已归档"
    archive_button.accessibility_name="已归档"
    toolbar.add_child(create_button);toolbar.add_child(import_button);toolbar.add_child(archive_button)
    create_button.pressed.connect(create_document)
    import_button.pressed.connect(_choose.bind(false))
    archive_button.pressed.connect(_archives)
    search.placeholder_text="搜索文档"
    search.max_length=64;search.clear_button_enabled=true
    browse.add_child(search);search.text_changed.connect(func(_q):_render())
    scroll.size_flags_vertical=SIZE_EXPAND_FILL
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    browse.add_child(scroll)
    list.auto_height=true
    list.size_flags_horizontal=SIZE_EXPAND_FILL
    list.mouse_filter=MOUSE_FILTER_PASS
    list.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    list.item_selected.connect(func(_index):_selection())
    list.item_activated.connect(_open)
    scroll.add_child(list)
    empty.size_flags_vertical=SIZE_EXPAND_FILL
    empty.alignment=BoxContainer.ALIGNMENT_CENTER
    empty.mouse_filter=MOUSE_FILTER_IGNORE
    browse.add_child(empty)
    emblem.texture=Icons.app("files")
    emblem.texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    emblem.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    emblem.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    empty.add_child(emblem)
    empty_title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    empty_title.add_theme_font_override("font",Tokens.emphasis_font())
    empty_title.clip_text=true
    empty.add_child(empty_title)
    actions.add_child(open_button);actions.add_child(move_button);browse.add_child(actions)
    open_button.text="打开"
    open_button.pressed.connect(func():
        var i:=_selected()
        if i>=0:_open(i))
    move_button.pressed.connect(_archive_selected)
    edit.visible=false
    add_child(edit)
    edit.size_flags_vertical=SIZE_EXPAND_FILL
    edit.add_child(header)
    header.add_child(back)
    back.tooltip_text="返回文档";back.accessibility_name="返回文档"
    back.pressed.connect(navigate_back)
    field.max_length=Documents.MAX_TITLE
    field.placeholder_text="文档名称"
    field.size_flags_horizontal=SIZE_EXPAND_FILL
    field.text_changed.connect(func(_title):_edited())
    field.text_submitted.connect(func(_title):body.grab_focus())
    header.add_child(field)
    transfer.tooltip_text="导出副本";transfer.accessibility_name="导出副本"
    header.add_child(transfer)
    transfer.pressed.connect(_choose.bind(true))
    body.size_flags_vertical=SIZE_EXPAND_FILL
    body.placeholder_text="开始书写…"
    body.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
    body.scroll_fit_content_height=false
    edit.add_child(body)
    body.text_changed.connect(_edited)
    duplicate.text="另存为新文档";duplicate.visible=false;edit.add_child(duplicate)
    duplicate.pressed.connect(_save_copy)
    hint.clip_text=true
    hint.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    hint.self_modulate.a=.76
    add_child(hint)
    add_child(picker)
    picker.finished.connect(_picked)
    visibility_changed.connect(_visibility)
    set_process(false)

func _ready() -> void:
    configure(dp,{})
    # A hidden launcher layout has no document owner yet. _visibility()
    # reads the current directory when the app actually becomes visible.
    if is_visible_in_tree():refresh()

func configure(scale_dp:float,prefs:Dictionary) -> void:
    dp=Metrics.density(scale_dp)
    picker.configure(dp,prefs)
    for group in [self,browse,toolbar,edit,header,actions,empty]:group.add_theme_constant_override("separation",roundi(9*dp))
    for button in [create_button,import_button,archive_button,back,transfer,open_button,move_button,duplicate]:
        button.custom_minimum_size=Vector2(46,46)*dp
        # Keep the active keyboard's geometry stable until Up. Moving focus
        # on Down would let the resize cancel the very button being tapped.
        button.focus_mode=FOCUS_NONE
        if button not in [back,transfer,archive_button]:
            button.size_flags_horizontal=SIZE_EXPAND_FILL
            button.clip_text=true
    search.custom_minimum_size.y=46*dp
    field.custom_minimum_size.y=46*dp
    field.expand_to_text_length=false
    body.custom_minimum_size=Vector2(0,96)*dp
    for pair in [[create_button,"add"],[import_button,"down"],[archive_button,"archive"],[back,"back"],[transfer,"export"]]:
        pair[0].icon=Icons.symbol(pair[1],roundi(20*dp))
        pair[0].icon_alignment=HORIZONTAL_ALIGNMENT_CENTER if pair[0].text.is_empty() else HORIZONTAL_ALIGNMENT_LEFT
    for control in [create_button,import_button,open_button,move_button,archive_button,transfer,back,duplicate]:control.add_theme_constant_override("icon_max_width",roundi(20*dp))
    emblem.texture=Icons.app("files",bool(prefs.get("dark",false)))
    emblem.custom_minimum_size.y=98*dp
    empty_title.add_theme_font_size_override("font_size",roundi(20*dp))
    hint.add_theme_font_size_override("font_size",roundi(14*dp))
    list.add_theme_constant_override("v_separation",roundi(9*dp))
    list.add_theme_constant_override("h_separation",roundi(12*dp))
    list.add_theme_constant_override("icon_margin",roundi(12*dp))
    list.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
    list.fixed_icon_size=Vector2i(roundi(38*dp),roundi(44*dp))
    var color:=Color(1,1,1,.084 if prefs.get("dark",false) else .40)
    var plate:=StyleBoxFlat.new();plate.bg_color=color
    plate.set_corner_radius_all(roundi(Tokens.ROW_RADIUS*dp));plate.set_content_margin_all(8*dp)
    list.add_theme_stylebox_override("panel",plate)
    _render()

func _visibility() -> void:
    if not is_visible_in_tree():
        picker.cancel()
        if is_instance_valid(chooser):chooser.hide()
        _export_body=""
        flush()
    elif is_node_ready() and not edit.visible:
        refresh()

func refresh(legacy:PackedStringArray=_legacy,limited:bool=_limited) -> void:
    _legacy=legacy.duplicate()
    _limited=limited
    _items=Documents.entries()
    for file in _legacy:
        _items.append({"name":file,"title":file,"archived":false,"legacy":true})
    _render()

func _selected() -> int:
    var indices:=list.get_selected_items()
    return indices[0] if not indices.is_empty() and indices[0]<list.item_count else -1

func _render() -> void:
    if edit.visible or picker.visible:return
    var old_idx:=_selected()
    var selected:String=list.get_item_metadata(old_idx).name if old_idx>=0 else _loaded_name
    var offset:=scroll.scroll_vertical
    list.clear()
    var q:=search.text.strip_edges()
    for item in _items:
        if item.archived!=_archive or (not q.is_empty() and item.title.findn(q)<0):continue
        var n:=list.add_item(item.title,Icons.symbol("document",roundi(36*dp)))
        list.set_item_icon_modulate(n,Color("3989f4"))
        list.set_item_metadata(n,item)
        if item.name==selected:list.select(n)
    scroll.visible=list.item_count>0
    empty.visible=not scroll.visible
    empty_title.text="未找到文档" if not q.is_empty() else ("暂无归档" if _archive else "还没有文档")
    archive_button.icon=Icons.symbol("back" if _archive else "archive",roundi(20*dp))
    archive_button.tooltip_text="本机文档" if _archive else "已归档"
    archive_button.accessibility_name=archive_button.tooltip_text
    move_button.text="恢复" if _archive else "归档"
    search.placeholder_text="搜索归档" if _archive else "搜索文档"
    scroll.set_deferred("scroll_vertical",offset)
    _selection()

func _selection() -> void:
    var i:=_selected()
    actions.visible=i>=0
    if i>=0:
        var data:Dictionary=list.get_item_metadata(i)
        move_button.visible=not data.get("legacy",false)
        _say("打开时会创建本机副本" if data.get("legacy",false) else data.title,not data.get("legacy",false))
    else:
        _say("目录较大，仅显示部分文档" if _limited else (tr("已归档 · %d")%list.item_count if _archive else (tr("本机文档 · %d")%list.item_count if list.item_count else "可新建文档或导入纯文本副本")))

func _say(message:String,verbatim:bool=false) -> void:
    hint.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED if verbatim else AUTO_TRANSLATE_MODE_INHERIT
    hint.text=message;hint.tooltip_text=message

func _archives() -> void:
    if not is_visible_in_tree():return
    _archive=not _archive;search.clear();_loaded_name="";_render()

func _archive_selected() -> void:
    var i:=_selected()
    if i<0 or not is_visible_in_tree():return
    var item:Dictionary=list.get_item_metadata(i)
    if item.get("legacy",false):return
    var source:=Documents.read(item.name)
    if source.is_empty() or source.archived!=_archive or source.title!=item.title:
        _say("文档已变化，请重新打开");return
    var change:=Documents.record(source.name,source.title,source.body,not _archive,source.fingerprint)
    if Documents.save(change).error!=OK:
        _say("无法保存，原文档已保留");return
    _loaded_name=""
    refresh()

func _open(index:int) -> void:
    if index<0 or index>=list.item_count or not browse.is_visible_in_tree():return
    var item:Dictionary=list.get_item_metadata(index)
    if item.get("legacy",false):
        var original:=Store.read_text("user://"+item.name,Documents.LIMIT)
        if original.ok and original.exists:
            _create(item.title.left(Documents.MAX_TITLE),original.text)
        else:_say("无法读取此文本")
        return
    var data:=Documents.read(item.name)
    if data.is_empty():_say("文档无法读取，原件已保留");return
    _show(data)

func create_document() -> void:
    if not browse.is_visible_in_tree():return
    _create("未命名文档","")
    if edit.visible:
        field.grab_focus()
        field.select_all()

func _create(title:String,value:String) -> void:
    var record:=Documents.record("",title,value,false,Store.MISSING)
    var saved:=Documents.save(record)
    if saved.error!=OK:_say("新建失败，请检查本机空间或文档数量");return
    _archive=false
    search.clear()
    _show({"name":record.path.get_file(),"title":title,"body":value,"archived":false,"fingerprint":saved.fingerprint})

func _show(doc:Dictionary) -> void:
    _loading=true
    _opened=doc.duplicate(true)
    _loaded_name=doc.name
    field.text=doc.title
    body.text=doc.body;body.clear_undo_history()
    body.set_caret_line(0);body.set_caret_column(0)
    body.scroll_vertical=0
    _opened.erase("body")
    browse.hide();edit.show()
    duplicate.hide()
    _pending=false;_loading=false
    _baseline=_digest()
    editing_changed.emit(true)
    _say("已保存在此设备")
    set_process(false)

func _digest() -> String:
    return (field.text+"\n"+body.text).sha256_text()

func _edited() -> void:
    if _loading or _opened.is_empty():return
    if _digest()==_baseline:
        _pending=false;duplicate.hide();set_process(false)
        _say("已保存在此设备");return
    _pending=true;_remaining=.55
    _say("正在编辑")
    set_process(true)

func _process(delta:float) -> void:
    _remaining-=delta
    if _remaining<=0.0:
        set_process(false)
        flush()

func _snapshot() -> Dictionary:
    if _opened.is_empty():return {}
    var title:=field.text.strip_edges()
    if title.is_empty():title="未命名文档"
    return Documents.record(_opened.name,title,body.text,_opened.archived,_opened.fingerprint)

func flush() -> bool:
    if _opened.is_empty() or not is_instance_valid(body) or not is_instance_valid(field):return true
    if _digest()==_baseline:
        _pending=false;duplicate.hide();set_process(false)
        return true
    var record:=_snapshot()
    if record.is_empty():
        _pending=true;duplicate.hide()
        _say("内容超过 256 KB，请缩短后再保存" if body.text.to_utf8_buffer().size()>Documents.LIMIT else "请检查文档名称和可用空间")
        return false
    var saved:=Documents.save(record)
    if saved.error!=OK:
        _pending=true;duplicate.visible=not record.is_empty()
        _say("文档有外部修改，请另存副本" if saved.error==ERR_BUSY else "无法保存，请检查长度或可用空间")
        return false
    var prior:String=_opened.fingerprint
    _opened.fingerprint=saved.fingerprint
    _baseline=_digest()
    _pending=false;duplicate.hide()
    _say("已保存在此设备")
    persisted.emit(record.path,prior,record.text.sha256_text(),saved.fingerprint)
    return true

func pending_document() -> Dictionary:
    if not _pending or _opened.is_empty() or not is_instance_valid(body) or not is_instance_valid(field):return {}
    var snapshot:=_snapshot()
    if snapshot.is_empty():
        # Preserve arbitrary unsaved text during a forced GUI remount. Never
        # feed this recovery-only object to the bounded single-record writer.
        return {"kind":"file","path":Documents.ROOT+_opened.name,"text":body.text,"title":field.text,"recovery_only":true,"fingerprint":_opened.fingerprint}
    return snapshot

func _save_copy() -> void:
    if not edit.is_visible_in_tree() or not _pending:return
    _create(field.text.strip_edges().left(59)+" · 副本",body.text)

func navigate_back() -> bool:
    if picker.navigate_back():return true
    if edit.visible:
        if not flush():return true
        field.release_focus();body.release_focus()
        _opened={};edit.hide();browse.show()
        field.clear();body.clear();body.clear_undo_history()
        editing_changed.emit(false)
        refresh()
        return true
    if _archive:
        _archives()
        return true
    if not search.text.is_empty():
        search.clear();_render()
        return true
    return false

func _choose(exporting:bool) -> void:
    if not is_visible_in_tree() or is_queued_for_deletion() or exporting!=edit.visible:return
    if picker.visible:return
    _chooser_export=exporting
    _export_body=body.text if exporting else ""
    var name_hint:=field.text.validate_filename()
    if name_hint.get_extension().to_lower() not in Documents.TYPES:name_hint+=".txt"
    browse.hide();edit.hide();hint.hide()
    picker.present(false,name_hint if exporting else "")
    editing_changed.emit(true)

func _picked(path:String,system:bool) -> void:
    edit.visible=_chooser_export
    browse.visible=not _chooser_export
    hint.show()
    editing_changed.emit(_chooser_export)
    if not _chooser_export:_render()
    if not is_visible_in_tree() or is_queued_for_deletion():
        _export_body="";return
    if system:_native_picker(_chooser_export)
    elif not path.is_empty():_chosen(path)
    else:_export_body=""

func _native_picker(exporting:bool) -> void:
    if not is_instance_valid(chooser):
        chooser=FileDialog.new();chooser.name="ChooseDocument"
        chooser.use_native_dialog=true
        chooser.access=FileDialog.ACCESS_FILESYSTEM
        chooser.filters=PackedStringArray(["*.txt,*.md,*.csv,*.log,*.json,*.ini,*.yaml,*.yml,*.toml,*.rst ; 纯文本"])
        var folder:=OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
        if DirAccess.dir_exists_absolute(folder):chooser.current_dir=folder
        add_child(chooser)
        chooser.file_selected.connect(_chosen)
        chooser.canceled.connect(func():_export_body="")
    chooser.title="导出副本" if exporting else "导入文档"
    chooser.file_mode=FileDialog.FILE_MODE_SAVE_FILE if exporting else FileDialog.FILE_MODE_OPEN_FILE
    if exporting:
        var title:=field.text.validate_filename()
        chooser.current_file=title if title.get_extension() in Documents.TYPES else title+".txt"
    chooser.popup_centered_clamped(Vector2i(660*dp,700*dp),.94)

func _chosen(path:String) -> void:
    var value:=_export_body
    _export_body=""
    if not is_visible_in_tree() or is_queued_for_deletion() or _chooser_export!=edit.visible:return
    if _chooser_export:
        var status:=Documents.export_copy(path,value)
        _say("副本已导出" if status==OK else ("同名文件已存在，请换一个名称" if status==ERR_ALREADY_EXISTS else "无法导出到该位置"))
    else:
        var data:=Documents.import_text(path)
        if data.is_empty():_say("仅支持 256 KB 以内的 UTF-8 文本");return
        _create(data.title,data.body)

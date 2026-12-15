# SPDX-License-Identifier: GPL-3.0-only
extends VBoxContainer
## Touch-first picker embedded in the initiating app, so the existing input
## owner, scale, keyboard avoidance and edge-back all remain in effect.
## No recursive search. No file body is opened until the user chooses a row.
const Documents=preload("res://scripts/storage/document_store.gd")
const Cell=preload("res://scripts/menu_cell.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const PHOTO_TYPES=["png","jpg","jpeg","webp"]
const LIMIT:=4096
const PAGE:=24
signal finished(path:String,system_picker:bool)
var header:=HBoxContainer.new()
var up:=Button.new()
var title:=Label.new()
var native:=Button.new()
var query:=LineEdit.new()
var scroll:=ScrollContainer.new()
var results:=VBoxContainer.new()
var note:=Label.new()
var confirm:=Button.new()
var dp:=1.0
var _dark:=false
var _solid:=false
var _saving:=false
var _photos:=false
var _root:=""
var _location:=""
var _items:Array[Dictionary]=[]
var _page:=0
var _scan:DirAccess
var _seen:=0
var _epoch:=0
var _places:Array[String]=[]
var _history:Array=[]
var _initial_name:=""
var _refit_queued:=false

func _init() -> void:
    name="TouchFilePicker"
    hide()
    set_process(false)
    size_flags_vertical=SIZE_EXPAND_FILL
    add_child(header)
    up.name="LocationBack";up.accessibility_name="返回"
    up.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    up.focus_mode=FOCUS_NONE;up.pressed.connect(navigate_back)
    header.add_child(up)
    title.size_flags_horizontal=SIZE_EXPAND_FILL
    title.clip_text=true
    title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    title.add_theme_font_override("font",Tokens.emphasis_font())
    header.add_child(title)
    native.accessibility_name="使用系统选择器"
    native.tooltip_text="使用系统选择器"
    native.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    native.focus_mode=FOCUS_NONE;native.pressed.connect(func():_finish("",true))
    native.visible=DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)
    header.add_child(native)
    query.name="PickerInput";query.clear_button_enabled=true;query.max_length=128
    query.expand_to_text_length=false
    query.text_changed.connect(_query_changed)
    query.text_submitted.connect(func(_v):
        if _saving:_save()
        else:query.release_focus())
    add_child(query)
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    scroll.follow_focus=true;scroll.size_flags_vertical=SIZE_EXPAND_FILL
    results.size_flags_horizontal=SIZE_EXPAND_FILL;scroll.add_child(results)
    add_child(scroll)
    note.theme_type_variation="StartCaption"
    note.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    note.max_lines_visible=2
    add_child(note)
    confirm.text="导出副本";confirm.name="ConfirmExport"
    confirm.focus_mode=FOCUS_NONE;confirm.pressed.connect(_save);add_child(confirm)
    resized.connect(_refit)
    query.focus_entered.connect(_refit)
    query.focus_exited.connect(_refit)

func configure(scale_dp:float,prefs:Dictionary) -> void:
    dp=scale_dp
    _dark=prefs.get("dark",false)
    _solid=prefs.get("reduce_transparency",false)
    add_theme_constant_override("separation",roundi(10*dp))
    header.add_theme_constant_override("separation",roundi(10*dp))
    results.add_theme_constant_override("separation",roundi(5*dp))
    up.icon=Icons.symbol("back",roundi(21*dp))
    native.icon=Icons.symbol("more",roundi(22*dp))
    title.add_theme_font_size_override("font_size",roundi(23*dp))
    for child in [up,native,query,confirm]:child.custom_minimum_size=Vector2.ONE*46*dp
    if visible:_render()

func _refit() -> void:
    if not visible or _refit_queued:return
    _refit_queued=true
    _fit.call_deferred()

func _fit() -> void:
    _refit_queued=false
    if not is_visible_in_tree():return
    var compact:=size.y<235*dp
    header.visible=not compact or not query.has_focus()
    note.visible=not note.text.is_empty() and not compact

func present(photos:bool,export_name:String="") -> void:
    if visible:return
    _initial_name=export_name
    _saving=not export_name.is_empty()
    _photos=photos
    _root="";_location=""
    _history.clear();_places.clear()
    query.text=""
    query.placeholder_text="文件名" if _saving else "搜索当前文件夹"
    show()
    _locations()

func _stop() -> void:
    _epoch+=1
    if _scan!=null:_scan.list_dir_end()
    _scan=null;set_process(false)
    _items.clear();_page=0

func _clean() -> void:
    for child in results.get_children():
        results.remove_child(child)
        child.queue_free()
    scroll.scroll_vertical=0

func _finish(path:String="",system_picker:bool=false) -> void:
    if not visible:return
    _stop()
    query.release_focus();query.clear()
    _location="";_root="";_initial_name=""
    _history.clear();_places.clear();_clean()
    hide()
    finished.emit(path,system_picker)

func cancel() -> void:
    _finish()

func navigate_back() -> bool:
    if not visible:return false
    if _location.is_empty():
        _finish()
    elif not _saving and not query.text.is_empty():
        query.clear();_query_changed("")
    elif _history.is_empty():
        _locations()
    else:
        var prev:Dictionary=_history.pop_back()
        _open(prev.path,prev.term,prev.page)
    return true

func _row(label:String,symbol:String,color:String,detail:String,disclose:bool,action:Callable) -> Control:
    var item:=Cell.new()
    item.setup(label,symbol,Color(color),dp,false,disclose,detail)
    item.set_palette(_dark,false,dp,_solid)
    item.focus_mode=FOCUS_NONE
    item.pressed.connect(action)
    results.add_child(item)
    return item

func _note(text:String) -> void:
    note.text=text
    note.visible=not text.is_empty()
    _refit()

func _locations() -> void:
    _stop();_clean()
    _location="";_root=""
    _history.clear();_places.clear()
    query.visible=false;confirm.visible=false
    title.auto_translate_mode=AUTO_TRANSLATE_MODE_INHERIT
    title.text="导出到" if _saving else ("选择照片" if _photos else "导入文档")
    var locations:=[["下载","down","147cf6",_place(OS.SYSTEM_DIR_DOWNLOADS,"Downloads","下载")],
                    ["桌面","workspace","5759d7",_place(OS.SYSTEM_DIR_DESKTOP,"Desktop","桌面")],
                    ["主文件夹","home","6c7488",OS.get_environment("HOME")]]
    locations.push_front(["图片","photo","0a9d91",_place(OS.SYSTEM_DIR_PICTURES,"Pictures","图片")] if _photos else
                         ["文稿","document","df8723",_place(OS.SYSTEM_DIR_DOCUMENTS,"Documents","文档")])
    for item in locations:
        var path:String=str(item[3]).trim_suffix("/")
        if not _regular_path(path) or path in _places or not DirAccess.dir_exists_absolute(path):continue
        _places.append(path)
        _row(item[0],item[1],item[2],"",true,_begin.bind(path,_epoch))
    if _places.is_empty():_note("未找到可用的文件夹")
    elif _saving:_note("只保存新副本，不覆盖同名文件")
    else:_note("照片会复制到本机相册，原图保持不变" if _photos else "只导入 UTF-8 纯文本，原文件保持不变")

static func _place(kind:OS.SystemDir,standard:String,translated:String) -> String:
    # Minimal Linux installations may lack xdg-user-dir. Godot can then
    # return HOME or a relative path for *all* special places.
    var path:=OS.get_system_dir(kind).trim_suffix("/")
    var home:=OS.get_environment("HOME").trim_suffix("/")
    if path!=home and _regular_path(path) and DirAccess.dir_exists_absolute(path):return path
    if _regular_path(home):
        for label in [standard,translated]:
            var fallback:=home.path_join(label)
            if DirAccess.dir_exists_absolute(fallback):return fallback
    return ""

static func _regular_path(path:String) -> bool:
    if not path.begins_with("/") or path=="/" or path.simplify_path()!=path or path.length()>4096:return false
    for forbidden in ["/dev","/proc","/sys"]:
        if path==forbidden or path.begins_with(forbidden+"/"):return false
    return true

func _begin(path:String,ticket:int) -> void:
    if ticket!=_epoch or not is_visible_in_tree() or path not in _places:return
    _root=path
    _open(path,"",0)

func _inside(path:String) -> bool:
    return not _root.is_empty() and _regular_path(path) and (path==_root or path.begins_with(_root+"/"))

func _open(path:String,term:String,page:int) -> void:
    if not _inside(path):return
    _stop();_clean()
    _location=path
    title.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
    title.text=path.get_file()
    query.visible=true;confirm.visible=_saving
    query.text=_initial_name if _saving else term
    query.caret_column=query.text.length()
    _page=page;_seen=0
    _scan=DirAccess.open(path)
    if _scan==null or _scan.list_dir_begin()!=OK:
        _stop();_note("无法读取这个文件夹");confirm.disabled=true;query.visible=false;return
    confirm.disabled=true
    _note("正在读取…")
    set_process(true)

static func _usable_name(label:String) -> bool:
    if label.is_empty() or label.begins_with(".") or label.get_file()!=label or not label.is_valid_filename():return false
    for i in label.length():
        var ch:=label.unicode_at(i)
        if ch<32 or (ch>=127 and ch<=159) or (ch>=0x202a and ch<=0x202e) or (ch>=0x2066 and ch<=0x2069):return false
    return true

func _process(_dt:float) -> void:
    if _scan==null:return
    var until:=Time.get_ticks_usec()+1500
    for _step in 64:
        var filename:=_scan.get_next()
        if filename.is_empty() or _seen>=LIMIT:
            _scan.list_dir_end();_scan=null;set_process(false)
            _items.sort_custom(func(a,b):
                if a.folder!=b.folder:return a.folder
                return a.name.naturalnocasecmp_to(b.name)<0)
            _render()
            return
        _seen+=1
        if not _usable_name(filename) or _scan.is_link(filename):continue
        var folder:=_scan.current_is_dir()
        var ext:=filename.get_extension().to_lower()
        if folder or ext in (PHOTO_TYPES if _photos else Documents.TYPES):
            _items.append({"name":filename,"folder":folder})
        if Time.get_ticks_usec()>=until:break

func _query_changed(value:String) -> void:
    if not visible or _location.is_empty():return
    if _saving:
        _initial_name=value
        confirm.disabled=_scan!=null or not _valid_name()
        if _scan==null:_note("" if _valid_name() else "请使用纯文本文件名，例如 清单.txt")
    else:
        _page=0
        _render()

func _valid_name() -> bool:
    var value:=query.text.strip_edges()
    var ext:=value.get_extension().to_lower()
    var filename:=value+".txt" if ext.is_empty() else value
    return _usable_name(value) and filename.to_utf8_buffer().size()<=255 and (ext.is_empty() or ext in Documents.TYPES)

func _render() -> void:
    if _location.is_empty():
        _locations()
        return
    if _scan!=null:return
    _epoch+=1;_clean()
    var filtered:=_items
    if not _saving and not query.text.strip_edges().is_empty():
        var term:=query.text.to_lower().strip_edges()
        filtered=_items.filter(func(entry):return term in entry.name.to_lower())
    var pages:=maxi(1,ceili(float(filtered.size())/PAGE))
    _page=clampi(_page,0,pages-1)
    if _page>0:_row("上一页","back","676d7c","",false,_turn.bind(-1,_epoch))
    for item in filtered.slice(PAGE*_page,PAGE*(_page+1)):
        var label:String=item.name
        var symbol:="library" if item.folder else ("photo" if _photos else "document")
        var color:="167ff7" if item.folder else ("009e96" if _photos else "73778b")
        var cell:=_row(label,symbol,color,"",item.folder,_select.bind(item,_epoch))
        cell.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
        cell.tooltip_text=label
        if _saving and not item.folder:
            cell.disabled=true
            cell.modulate.a=.55
    if _page<pages-1:_row("下一页","next","676d7c","",false,_turn.bind(1,_epoch))
    confirm.disabled=not _saving or not _valid_name()
    if _seen>=LIMIT:_note("仅显示前 4096 个条目")
    elif filtered.is_empty():_note("这个文件夹中没有匹配的项目")
    elif pages>1:_note("%d / %d"%[_page+1,pages])
    else:_note("")

func _turn(direction:int,ticket:int) -> void:
    if ticket!=_epoch or not is_visible_in_tree():return
    _page+=direction;_render()

func _select(item:Dictionary,ticket:int) -> void:
    if ticket!=_epoch or not is_visible_in_tree() or not item in _items:return
    var path:=_location.path_join(item.name)
    var dir:=DirAccess.open(_location)
    if dir==null or dir.is_link(item.name) or not _inside(path):
        _note("这个位置已更改，请重新选择")
        return
    if item.folder:
        if not dir.dir_exists(item.name) or _history.size()>=64:return
        _history.append({"path":_location,"term":query.text,"page":_page})
        _open(path,"",0)
    elif not _saving and dir.file_exists(item.name):
        _finish(path)

func _save() -> void:
    if not is_visible_in_tree() or not _saving or _scan!=null or confirm.disabled or not _valid_name():return
    var name_hint:=query.text.strip_edges()
    if name_hint.get_extension().is_empty():name_hint+=".txt"
    var path:=_location.path_join(name_hint)
    var dir:=DirAccess.open(_location)
    if dir==null or not _inside(path):return
    if dir.is_link(path.get_file()) or dir.dir_exists(path.get_file()) or dir.file_exists(path.get_file()):
        _note("同名文件已存在，请换一个名称")
        return
    _finish(path)

# SPDX-License-Identifier: GPL-3.0-only
extends VBoxContainer
const Store=preload("res://scripts/storage/photo_store.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
signal wallpaper_requested(identity: String)
signal picking(active:bool)
var picker:=preload("res://scripts/touch_file_picker.gd").new()
var ids: Array[String]=[]
var current:=""
var prefs: Dictionary={}
var dp:=1.0
var canvas:=PanelContainer.new()
var preview:=TextureRect.new()
var placeholder:=VBoxContainer.new()
var artwork:=TextureRect.new()
var status:=Label.new()
var tools:=HBoxContainer.new()
var import_button:=Button.new()
var remove_button:=Button.new()
var wallpaper:=Button.new()
var chooser: FileDialog
var _confirm:=""
var _index:=Label.new()
var _stepper:=HBoxContainer.new()
var _prev:=Button.new()
var _next:=Button.new()
var _last_error:=""

func _init() -> void:
    name="PhotoViewer"
    add_child(picker)
    picker.finished.connect(_picked)
    visibility_changed.connect(func():
        if not is_visible_in_tree():
            picker.cancel()
            if is_instance_valid(chooser):chooser.hide())
    size_flags_vertical=SIZE_EXPAND_FILL
    canvas.size_flags_vertical=SIZE_EXPAND_FILL
    canvas.clip_contents=true;add_child(canvas)
    preview.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    preview.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    preview.mouse_filter=MOUSE_FILTER_IGNORE;canvas.add_child(preview)
    placeholder.alignment=BoxContainer.ALIGNMENT_CENTER
    canvas.add_child(placeholder)
    artwork.texture=Icons.app("photos");artwork.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    artwork.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;artwork.texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    placeholder.add_child(artwork)
    var title:=Label.new();title.text="导入第一张照片";title.theme_type_variation="StartSubtitle"
    title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;title.clip_text=true;placeholder.add_child(title)
    var info:=Label.new();info.text="只保存你选中的图片副本"
    info.theme_type_variation="StartCaption";info.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    info.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;placeholder.add_child(info)
    _prev.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER;_next.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    _prev.accessibility_name="上一张";_next.accessibility_name="下一张"
    _prev.pressed.connect(_step.bind(-1));_next.pressed.connect(_step.bind(1))
    _index.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;_index.size_flags_horizontal=SIZE_EXPAND_FILL
    _stepper.add_child(_prev);_stepper.add_child(_index);_stepper.add_child(_next);add_child(_stepper)
    status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;status.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    status.theme_type_variation="StartCaption";status.visible=false
    add_child(status);add_child(tools)
    import_button.text="导入照片";import_button.name="ImportPhoto"
    import_button.size_flags_horizontal=SIZE_EXPAND_FILL;import_button.pressed.connect(_open)
    wallpaper.text="设为壁纸";wallpaper.name="UsePhoto";wallpaper.size_flags_horizontal=SIZE_EXPAND_FILL
    wallpaper.pressed.connect(_choose)
    remove_button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER;remove_button.accessibility_name="移除本机副本"
    remove_button.pressed.connect(_remove)
    for button in [import_button,wallpaper,remove_button]:
        button.clip_text=true;tools.add_child(button)

func _ready() -> void:
    if is_visible_in_tree():_load_album()
    else:visibility_changed.connect(_load_album,CONNECT_ONE_SHOT)

func _load_album() -> void:
    if not is_visible_in_tree():return
    ids=Store.list_ids()
    var active:=str(prefs.get("wallpaper","")).trim_prefix("photo:")
    _show(active if active in ids else (ids[0] if not ids.is_empty() else ""))

func reveal_capture(id:String)->void:
    if picker.visible or not is_visible_in_tree():return
    ids=Store.list_ids()
    _show(id if id in ids else (ids[0] if not ids.is_empty() else ""))

func configure(scale_dp: float,preferences: Dictionary) -> void:
    dp=scale_dp;prefs=preferences
    picker.configure(dp,prefs)
    var style:=StyleBoxFlat.new()
    style.bg_color=Color(0,0,.02,.24) if prefs.dark else Color(1,1,1,.32)
    style.set_corner_radius_all(roundi(Tokens.ROW_RADIUS*dp));style.set_content_margin_all(roundi(12*dp))
    canvas.add_theme_stylebox_override("panel",style)
    artwork.texture=Icons.app("photos",bool(prefs.dark))
    artwork.custom_minimum_size=Vector2(0,94)*dp
    for item in [_prev,_next,remove_button,import_button,wallpaper]:
        item.custom_minimum_size=Vector2(48,48)*dp
    _prev.icon=Icons.symbol("back",roundi(18*dp));_next.icon=Icons.symbol("next",roundi(18*dp))
    remove_button.icon=Icons.symbol("trash",roundi(19*dp))
    tools.add_theme_constant_override("separation",roundi(8*dp))
    placeholder.add_theme_constant_override("separation",roundi(11*dp))
    _refresh()

func _step(offset: int) -> void:
    if ids.is_empty(): return
    _show(ids[posmod(ids.find(current)+offset,ids.size())])

func _show(id: String,image: Image=null) -> void:
    current=id;_confirm="";_last_error=""
    if not id.is_empty() and image==null: image=Store.load_image(id)
    preview.texture=null
    if image!=null:
        var length:=maxi(image.get_width(),image.get_height())
        if length>2048:
            var dims:=Vector2(image.get_size())*2048/length
            image.resize(maxi(1,roundi(dims.x)),maxi(1,roundi(dims.y)),Image.INTERPOLATE_BILINEAR)
        preview.texture=ImageTexture.create_from_image(image)
    elif not id.is_empty(): _last_error="无法读取此副本，原文件保留"
    _refresh()

func _refresh() -> void:
    if picker.visible:return
    var active: bool=prefs.get("wallpaper","")=="photo:"+current
    placeholder.visible=current.is_empty()
    preview.visible=not current.is_empty()
    wallpaper.visible=not current.is_empty()
    wallpaper.disabled=active or preview.texture==null
    wallpaper.text="当前壁纸" if active else "设为壁纸"
    _stepper.visible=ids.size()>1
    remove_button.visible=not current.is_empty()
    remove_button.disabled=active
    _index.text="%d / %d"%[ids.find(current)+1,ids.size()]
    status.text="再按一次移除本机副本，原图不受影响" if not _confirm.is_empty() else _last_error
    status.visible=not status.text.is_empty()
    remove_button.modulate=Color("ff5148") if not _confirm.is_empty() else Color.WHITE

func _choose() -> void:
    if current.is_empty() or not is_visible_in_tree() or preview.texture==null: return
    _confirm="";_last_error=""
    wallpaper_requested.emit("photo:"+current)
    _refresh()

func _remove() -> void:
    if current.is_empty() or not is_visible_in_tree() or remove_button.disabled: return
    if _confirm!=current:
        _confirm=current;_refresh();return
    _confirm=""
    if not Store.forget(current):
        _last_error="无法移除，原文件保留";_refresh();return
    ids.erase(current)
    _show(ids[0] if not ids.is_empty() else "")

func _open() -> void:
    if not is_visible_in_tree(): return
    if picker.visible:return
    _confirm=""
    canvas.hide();_stepper.hide();status.hide();tools.hide()
    picker.present(true)
    picking.emit(true)

func navigate_back() -> bool:
    return picker.navigate_back()

func _picked(path:String,system:bool) -> void:
    canvas.show();tools.show();_refresh()
    picking.emit(false)
    if not is_visible_in_tree() or is_queued_for_deletion():return
    if system:_native_picker()
    elif not path.is_empty():import_selection(path)

func _native_picker() -> void:
    if not is_instance_valid(chooser):
        chooser=FileDialog.new();chooser.name="ChoosePhoto";chooser.title="选择照片"
        chooser.access=FileDialog.ACCESS_FILESYSTEM;chooser.file_mode=FileDialog.FILE_MODE_OPEN_FILE
        chooser.filters=PackedStringArray(["*.jpg,*.jpeg,*.png,*.webp ; 图片"])
        chooser.use_native_dialog=true
        var path:=OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
        if DirAccess.dir_exists_absolute(path): chooser.current_dir=path
        add_child(chooser)
        chooser.file_selected.connect(import_selection)
    chooser.popup_centered_clamped(Vector2i(660*dp,700*dp),.94)

func import_selection(path: String) -> void:
    if not is_visible_in_tree() or is_queued_for_deletion(): return
    var result:=Store.import_file(path)
    if result.has("error"): _last_error=result.error;_refresh();return
    ids=Store.list_ids()
    _show(result.id,result.image)

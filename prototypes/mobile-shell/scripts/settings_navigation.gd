# SPDX-License-Identifier: GPL-3.0-only
extends VBoxContainer
## Page navigation keeps the original native editors, popups and write guards
## alive. A hidden pane cannot submit a command to the application owner.
const Cell=preload("res://scripts/menu_cell.gd")
const Metrics=preload("res://scripts/gui_metrics.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Styles=preload("res://scripts/mobile_theme.gd")
const Swatch=preload("res://shaders/wallpaper_swatch.gdshader")
const ENTRIES=[
    ["network","Wi-Fi","wifi","297f8e"],
    ["bluetooth","蓝牙","bluetooth","456c95"],
    ["sound","声音与输出","volume","568278"],
    ["appearance","显示与动效","sun","1378ea"],
    ["tiles","桌面与磁贴","library","ef7e23"],
    ["input","语言与键盘","globe","7761db"],
    ["power","屏幕与电源","time","15a366"],
    ["apps","应用与连接","workspace","168daf"],
    ["storage","本机资料","save","777b8d"],
    ["about","关于 Plyra Mobile","about","688394"],
]
const Wallpapers=preload("res://scripts/dynamic_wallpaper.gd")
const WALLS=Wallpapers.WALLS
signal wallpaper_requested(key: String)
signal veil_requested(qubits: int)
signal photos_requested
signal opened(key: String)
signal system_requested(key:String,value:Variant,epoch:String,sequence:int)
var hardware:=preload("res://scripts/hardware_pages.gd").new()
var _device_dark:=true
var _device_opaque:=false
var current:=""
var pages: Dictionary={}
var shortcuts: Dictionary={}
var covers: Dictionary={}
var collections:HBoxContainer
var _collection_motion:Tween
var _collection_choice:=""
var _filling_posters:=false
var preview:=preload("res://scripts/wallpaper_preview.gd").new()
var preview_button:=Button.new()
var top:=HBoxContainer.new()
var up:=Button.new()
var title:=Label.new()
var menu:=VBoxContainer.new()
var scroll: ScrollContainer
var _scroll_position:=0
var _dp:=1.0
var _quiet:=false
var _motion: Tween
var _cache: Array=[]

func setup(source: ScrollContainer,dp: float,prefs: Dictionary) -> void:
    _dp=dp;scroll=source
    Metrics.constant(self,"separation",15,dp)
    Metrics.constant(top,"separation",12,dp)
    add_child(top)
    up.name="SettingsBack";up.accessibility_name="返回设置"
    up.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    Metrics.minimum(up,Vector2.ONE*46,dp)
    top.add_child(up)
    up.pressed.connect(back)
    title.add_theme_font_override("font",Tokens.heading_font())
    Metrics.font_size(title,"font_size",22,dp)
    title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    title.clip_text=true;title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    top.add_child(title);top.hide()
    add_child(menu)
    Metrics.constant(menu,"separation",10,dp)
    _wallpapers(dp)
    pages["preview"]=preview
    preview.hide()
    add_child(preview)
    preview.setup(scroll)
    preview.apply_requested.connect(func(key:String):
        if current!="preview" or not preview.is_visible_in_tree() or preview.shown!=key:return
        if Wallpapers.is_field(key):veil_requested.emit(preview.qubits)
        else:wallpaper_requested.emit(key))
    for entry in ENTRIES:
        var key: String=entry[0]
        var cell:=Cell.new()
        cell.name="Settings_"+key
        cell.setup(entry[1],entry[2],Color(entry[3]),dp,false,true)
        cell.pressed.connect(func(): navigate(key))
        shortcuts[key]=cell
        menu.add_child(cell)
        var pane:=VBoxContainer.new()
        pane.name="Page_"+key
        Metrics.constant(pane,"separation",13,dp)
        add_child(pane);pane.hide()
        pages[key]=pane
    _prepare_hardware()
    sync(dp,prefs)

func _prepare_hardware() -> void:
    var brightness:=VBoxContainer.new()
    var audio:=VBoxContainer.new()
    var levels:=VBoxContainer.new()
    pages.appearance.add_child(brightness)
    pages.sound.add_child(levels)
    pages.sound.add_child(audio)
    hardware.setup(self,brightness,audio,levels)

func sync_device(status:Dictionary) -> void:
    hardware.sync_device(status,_device_dark,_device_opaque)

func permits(key:String) -> bool:
    return hardware.permits(key)

func _wallpapers(dp: float) -> void:
    var root:Control=pages.get("wallpaper",menu)
    var row:=HBoxContainer.new()
    root.add_child(row)
    var caption:=Label.new()
    caption.text="壁纸";caption.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    caption.add_theme_font_override("font",Tokens.emphasis_font())
    Metrics.font_size(caption,"font_size",18,dp)
    row.add_child(caption)
    preview_button.name="PreviewWallpaper";preview_button.text="预览";preview_button.flat=true
    Metrics.minimum(preview_button,Vector2(0,44),dp)
    preview_button.pressed.connect(func():navigate("preview"))
    row.add_child(preview_button)
    var pick:=Button.new()
    pick.name="ChoosePhoto";pick.text="从照片选取";pick.flat=true
    pick.pressed.connect(func(): photos_requested.emit())
    Metrics.minimum(pick,Vector2(0,44),dp)
    row.add_child(pick)
    if Wallpapers.Gallery.available():
        collections=HBoxContainer.new()
        collections.name="WallpaperCollections"
        Metrics.constant(collections,"separation",6,dp)
        var group:=ButtonGroup.new()
        for kind in ["Plyra","Aether Veil"]:
            var tab:=Button.new()
            tab.name="AetherVeil" if kind=="Aether Veil" else "Plyra"
            tab.text=kind
            tab.toggle_mode=true
            tab.button_group=group
            tab.focus_mode=FOCUS_NONE
            tab.size_flags_horizontal=SIZE_EXPAND_FILL
            tab.pressed.connect(_show_collection.bind(kind=="Aether Veil",true))
            collections.add_child(tab)
        root.add_child(collections)
        collections.visibility_changed.connect(_fill_posters)
    var strip:Container=HBoxContainer.new()
    if collections!=null and not pages.has("wallpaper"):
        strip.free()
        strip=GridContainer.new()
        strip.columns=4
        Metrics.constant(strip,"h_separation",9,dp)
        Metrics.constant(strip,"v_separation",9,dp)
    else:Metrics.constant(strip,"separation",9,dp)
    root.add_child(strip)
    for key: String in Wallpapers.choices():
        var action:=Button.new()
        action.name="Wallpaper_"+key;action.accessibility_name=WALLS[key]
        action.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        Metrics.minimum(action,Vector2(0,128),dp)
        for state in ["normal","hover","pressed","disabled"]: action.add_theme_stylebox_override(state,StyleBoxEmpty.new())
        var fill:=ColorRect.new()
        fill.mouse_filter=Control.MOUSE_FILTER_IGNORE
        var shader:=ShaderMaterial.new();shader.shader=Swatch
        if Wallpapers.Gallery.has(key):shader.set_shader_parameter("panel",float(WALLS.keys().find(key)))
        else:_set_cover(shader,key)
        fill.material=shader
        action.add_child(fill);fill.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
        fill.resized.connect(func(): shader.set_shader_parameter("extent",fill.size))
        var label:=Label.new()
        label.text=WALLS[key];label.mouse_filter=Control.MOUSE_FILTER_IGNORE
        label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        Metrics.font_size(label,"font_size",15,dp)
        label.add_theme_color_override("font_color",Color.WHITE)
        label.add_theme_font_override("font",Tokens.emphasis_font())
        action.add_child(label)
        label.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
        var check:=TextureRect.new()
        check.name="Selected";check.mouse_filter=Control.MOUSE_FILTER_IGNORE
        action.add_child(check);check.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
        strip.add_child(action)
        action.button_down.connect(func(): fill.self_modulate=Color(.8,.8,.8))
        action.button_up.connect(func(): fill.self_modulate=Color.WHITE)
        action.pressed.connect(func(): wallpaper_requested.emit(key))
        covers[key]={"action":action,"mark":check,"label":label,"paint":shader}

static func _set_cover(shader:ShaderMaterial,key:String)->void:
    shader.set_shader_parameter("panel",float(WALLS.keys().find(key)))
    shader.set_shader_parameter("av_poster",Wallpapers.Gallery.cover(key))

func _show_collection(extra:bool,animate:=false)->void:
    if collections==null:return
    preview.browse_extra=extra
    for tab:Button in collections.get_children():
        tab.set_pressed_no_signal(tab.get_index()==int(extra))
    for key in covers:covers[key].action.visible=Wallpapers.Gallery.has(key)==extra
    var grid:Control=covers.values()[0].action.get_parent()
    if _collection_motion!=null and _collection_motion.is_valid():_collection_motion.kill()
    grid.modulate.a=1.
    if extra:_fill_posters()
    if animate and not _quiet and grid.is_visible_in_tree():
        _collection_motion=grid.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
        _collection_motion.tween_property(grid,"modulate:a",1.,.2).from(.36)

# Avoid decoding twenty JPEGs on Settings startup. Upload one row at a
# time, stopping as soon as the gallery leaves the screen.
func _fill_posters()->void:
    if _filling_posters or not collections.is_visible_in_tree() or not preview.browse_extra:return
    _filling_posters=true
    var count:=0
    for key:String in covers:
        if not collections.is_visible_in_tree() or not preview.browse_extra:break
        if not Wallpapers.Gallery.has(key):continue
        var shader:ShaderMaterial=covers[key].paint
        if shader.get_shader_parameter("av_poster")!=null:continue
        _set_cover(shader,key)
        count+=1
        if count%2==0:await get_tree().process_frame
    _filling_posters=false

func _collection_style(dp:float,dark:bool)->void:
    if collections==null:return
    var ink:=Color("e7f0ef") if dark else Color("243537")
    for tab:Button in collections.get_children():
        Metrics.minimum(tab,Vector2(0,44),dp)
        Metrics.font_size(tab,"font_size",15,dp)
        tab.add_theme_font_override("font",Tokens.emphasis_font())
        var normal:=Color(ink,.057)
        var select:=Color("224944") if dark else Color("c3e7de")
        for state in ["normal","hover","pressed","hover_pressed"]:
            var fill:=select if "pressed" in state else normal
            if "hover" in state:fill=fill.lerp(ink,.09)
            Metrics.stylebox(tab,state,Styles.flat(fill,5,0),dp)
        for state in ["font_color","font_hover_color","font_pressed_color","font_hover_pressed_color"]:
            tab.add_theme_color_override(state,ink if "pressed" in state else Color(ink,.76))

func sync(dp: float,prefs: Dictionary) -> void:
    var dark:=bool(prefs.get("dark",false))
    var opaque:=bool(prefs.get("reduce_transparency",false))
    _quiet=bool(prefs.get("reduce_motion",false))
    _device_dark=dark
    _device_opaque=opaque
    var wallpaper:=Wallpapers.displayed(prefs.get("wallpaper","silk"))
    var qubits:int=prefs.get("veil_qubits",Wallpapers.Field.MIN_QUBITS)
    var style:=[dp,dark,opaque,_quiet,TranslationServer.get_locale()]
    var next: Array=[style,wallpaper,qubits]
    if _cache==next: return
    var refresh_style:bool=_cache.is_empty() or _cache[0]!=style
    _cache=next;_dp=dp
    preview.sync(dp,_quiet,wallpaper,qubits,dark)
    if _collection_choice!=wallpaper:
        _collection_choice=wallpaper
        _show_collection(Wallpapers.Gallery.has(wallpaper))
    if covers.has("veil") and covers.veil.paint.get_meta("qubits",0)!=qubits:
        var field:=Wallpapers.Field.new()
        field.configure(qubits)
        for key in Wallpapers.FIELDS:
            field.upload(covers[key].paint,0.,true)
            covers[key].paint.set_meta("qubits",qubits)
    for key: String in covers:
        var mark:bool=key==wallpaper
        covers[key].mark.visible=mark
        covers[key].action.accessibility_description="当前壁纸" if mark else "切换壁纸"
    # Keep the handset-specific styling and icon textures on a poster change.
    if not refresh_style:return
    _collection_style(dp,dark)
    up.icon=Icons.symbol("back",roundi(22*dp))
    for key: String in shortcuts: shortcuts[key].set_palette(dark,false,dp,opaque)
    for key: String in covers:
        var card: Dictionary=covers[key]
        card.paint.set_shader_parameter("rounding",Tokens.ROW_RADIUS*dp)
        card.label.offset_top=-34*dp;card.label.offset_bottom=-9*dp
        card.mark.texture=Icons.symbol("check",roundi(18*dp))
        card.mark.offset_left=-34*dp;card.mark.offset_right=-16*dp
        card.mark.offset_top=16*dp;card.mark.offset_bottom=34*dp
        var plate:=Styles.flat(Color("1479f9"),Tokens.ROW_RADIUS,0)
        plate.set_expand_margin_all(6);plate.border_color=Color.WHITE;plate.set_border_width_all(2)
        if not card.mark.has_meta("plate"):
            var bg:=Panel.new();bg.mouse_filter=Control.MOUSE_FILTER_IGNORE
            bg.show_behind_parent=true;card.mark.add_child(bg);bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
            card.mark.set_meta("plate",bg)
        Metrics.stylebox(card.mark.get_meta("plate"),"panel",plate,dp)

func back() -> void:
    if not hardware._target.is_empty():
        hardware.cancel_join()
        return
    navigate("apps" if current=="exit" else "")

func navigate(key: String) -> void:
    if key==current or (not key.is_empty() and not pages.has(key)) or not is_visible_in_tree(): return
    var from:=current
    current=key
    if from.is_empty(): _scroll_position=scroll.scroll_vertical
    if _motion!=null and _motion.is_valid(): _motion.kill()
    menu.visible=current.is_empty()
    top.visible=not menu.visible
    for page: String in pages:
        pages[page].visible=page==key
        pages[page].modulate.a=1.0
    menu.modulate.a=1.0
    if key=="preview":title.text="壁纸预览"
    elif key=="exit":title.text="退出 Plyra"
    elif not key.is_empty(): title.text=shortcuts[key].heading.text
    opened.emit(key)
    var show: Control=menu if key.is_empty() else pages[key]
    up.accessibility_name="应用与连接" if key=="exit" else "返回设置"
    scroll.scroll_vertical=0
    _restore_position.call_deferred(key)
    if not _quiet:
        show.modulate.a=.4
        _motion=create_tween()
        _motion.tween_property(show,"modulate:a",1.0,.17).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
    var focus_owner:=get_viewport().gui_get_focus_owner()
    if focus_owner!=null and is_ancestor_of(focus_owner):
        if not key.is_empty(): up.grab_focus()
        elif from=="preview":preview_button.grab_focus()
        elif shortcuts.has(from): shortcuts[from].grab_focus()

func _restore_position(expected: String) -> void:
    if current!=expected or not is_visible_in_tree(): return
    scroll.scroll_vertical=_scroll_position if expected.is_empty() else 0

# FVPROV1 14831 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJjMWNhZjNhNDE2N2QwNmUxMzYzMDljOGUxNjlkMDgyNDE0YjVkMzQ1NTJiNzk4NzNkZjAxNDBlZDRmZTQ4ODlkIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjZUMTI6MDI6NTJaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjI2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3NldHRpbmdzX25hdmlnYXRpb24uZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJhNmJlMzU5Yjc2NjY4NGMxZTU1OTVhNjEwYzRmMzlhOTZlMjZiM2U1YmU5ZjM5MzNjOWVkYTI4MWIxYmJhNmExNGY4NTNiNzdmMzZlMGFjMmZiN2ZjZThiM2U2OTk1ODAxODc0YmJhM2Y4ZGEyZjUzOWM3YjMxMzBkYjA2NzQwNiJ9XX1d FVPROV1-END

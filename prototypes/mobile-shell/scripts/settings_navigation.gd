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
    ["appearance","显示与动效","sun","1378ea"],
    ["tiles","桌面与磁贴","library","ef7e23"],
    ["input","语言与键盘","globe","7761db"],
    ["power","屏幕与电源","time","15a366"],
    ["apps","应用与连接","workspace","168daf"],
    ["storage","本机资料","save","777b8d"],
]
const Wallpapers=preload("res://scripts/dynamic_wallpaper.gd")
const WALLS=Wallpapers.WALLS
signal wallpaper_requested(key: String)
signal veil_requested(qubits: int)
signal photos_requested
signal opened(key: String)
var current:=""
var pages: Dictionary={}
var shortcuts: Dictionary={}
var covers: Dictionary={}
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
    sync(dp,prefs)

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
    var strip:=HBoxContainer.new()
    Metrics.constant(strip,"separation",9,dp)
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
        shader.set_shader_parameter("panel",float(WALLS.keys().find(key)))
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

func sync(dp: float,prefs: Dictionary) -> void:
    var dark:=bool(prefs.get("dark",false))
    var opaque:=bool(prefs.get("reduce_transparency",false))
    _quiet=bool(prefs.get("reduce_motion",false))
    var wallpaper:=Wallpapers.displayed(prefs.get("wallpaper","silk"))
    var qubits:int=prefs.get("veil_qubits",Wallpapers.Field.MIN_QUBITS)
    var style:=[dp,dark,opaque,_quiet,TranslationServer.get_locale()]
    var next: Array=[style,wallpaper,qubits]
    if _cache==next: return
    var refresh_style:bool=_cache.is_empty() or _cache[0]!=style
    _cache=next;_dp=dp
    preview.sync(dp,_quiet,wallpaper,qubits,dark)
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

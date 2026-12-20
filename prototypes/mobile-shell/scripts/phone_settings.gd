# SPDX-License-Identifier: GPL-3.0-only
extends "res://scripts/settings_navigation.gd"
## Handheld presentation over the same settings panes and preference owners.
## Only observed device capabilities are indexed. A stale result cannot keep
## an earlier provider's write permission.
const Local=preload("res://scripts/localization.gd")
const Level=preload("res://scripts/system_level.gd")
var _speed:=1.0
const Motion=preload("res://scripts/phone_motion.gd")
const Chrome=preload("res://scripts/system_chrome_view.gd")
const Widgets=preload("res://scripts/phone_settings_widgets.gd")
const Light=preload("res://scripts/phone_feedback.gd")
const GROUPS:=[
    ["personal",["appearance","wallpaper","tiles","quick_panel"]],
    ["device",["network","sound","input","power"]],
    ["data",["apps","storage","about"]]
]
const EXTRA:=[
    ["network","Wi-Fi","wifi"],
    ["sound","声音与输出","volume"],
    ["wallpaper","壁纸","photo"],
    ["quick_panel","快捷面板","controls"]
]
const BRANCH:={"scale":"appearance","glass":"appearance","volume":"sound","preview":"wallpaper","exit":"apps"}
const Facet=preload("res://scripts/phone_facet.gd")
const CAPTIONS:={"personal":"个性化","device":"设备","data":"应用与数据"}
const EXPLANATIONS:=["quick_panel","apps","tiles","storage"]
var _poster:=ColorRect.new()
var _captions:Dictionary={}
signal edit_panel
signal selected_setting(source:Control,key:String,value:Variant)
var glass_sample:=preload("res://scripts/phone_material_sample.gd").new()
var _theme_choices:Dictionary={}
var _screens:Dictionary={}
var _dock:=Control.new()
var _search_space:=Control.new()
var _safe_space:=Control.new()
var _scale:=Widgets.ScaleRail.new()
var _pace:=Widgets.ScaleRail.new()
var _pace_value:=Label.new()
var _scale_text:=Label.new()
var _scale_value:=Label.new()
var _blocks:Array[PanelContainer]=[]
var _switches:Dictionary={}
var _details_root:Control
var _shown_percent:=100
const TERMS:={
    "about":"关于 署名 作者 开源 许可 版本 软件 系统 开发 artist author credits version license about J-x-Z",
    "quick_panel":"编辑 快捷 面板 下拉 控制中心 通知 快捷键 快捷设置 快捷按钮 quick settings panel controls buttons edit",
    "network":"无线网络 wlan wifi wi-fi wireless saved network",
    "sound":"音频 静音 音量 扬声器 耳机 点按音效 触摸 sound mute speaker volume audio output tap",
    "apps":"连接 应用 关闭 兼容 程序 退出 桌面 linux wayland flatpak snap application session exit",
    "power":"电源 休眠 熄屏 屏幕 关闭 自动 待机 唤醒 锁屏 解锁 密码 PIN pin unlock lock sleep screen power wake idle timeout",
    "appearance":"窗口动画速度 倍速 开关 过渡 快慢 speed windows transitions 深色 主题 浅色 动画 减少动效 字号 缩放 透明度 模糊度 玻璃 染色 亮度 画质 显示 theme dark light scale size animation motion brightness display blur transparency glass",
    "input":"语言 键盘 输入法 中文 拼音 英文 keyboard ime english chinese language pinyin",
    "tiles":"磁贴 方块 桌面 大小 应用 固定 调整 tile home arrange resize pin",
    "wallpaper":"背景 相册 照片 壁纸 流光 潮汐 星环 极夜 wallpaper photo background",
    "storage":"文档 本地 笔记 聊天 保存 恢复 资料 修复 备份 data storage save backup recovery"
}
signal system_requested(key:String,value:Variant,epoch:String,sequence:int)
var search:=LineEdit.new()
var search_action:=Button.new()
var _toolbar:=PanelContainer.new()
var _name:=Label.new()
var _groups:Dictionary={}
var _frames:Dictionary={}
var _dividers:Dictionary={}
var _no_match:=Label.new()
var _system:Dictionary={}
var _system_key:Array=[]
var _power:=false
var _dark:=true
var _opaque:=false
var _ready_ui:=false
var _slide:Tween
var _find_animation:Tween
var _find_shift:=Vector2.ZERO
var _header_home:=Vector2.ZERO
var _available:Dictionary={}
var _brightness:VBoxContainer
var _skin_key:Array=[]
var _slide_target:Control

func setup(source:ScrollContainer,dp:float,prefs:Dictionary) -> void:
    pages.wallpaper=VBoxContainer.new()
    super.setup(source,dp,prefs)
    scroll.follow_focus=true
    scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER
    Metrics.constant(self,"separation",8,dp)
    Metrics.constant(menu,"separation",9,dp)
    for entry in EXTRA:
        var key:String=entry[0]
        var cell:=Cell.new()
        cell.name="Settings_"+key
        cell.setup(entry[1],entry[2],Color.TRANSPARENT,dp,false,true," ")
        if key=="quick_panel":cell.pressed.connect(func():edit_panel.emit())
        else:
            _new_page(key)
            cell.pressed.connect(navigate.bind(key))
        shortcuts[key]=cell
    _build_toolbar()
    for group in GROUPS:
        var caption:=Label.new()
        caption.clip_text=true
        caption.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
        caption.vertical_alignment=VERTICAL_ALIGNMENT_BOTTOM
        caption.add_theme_font_override("font",Tokens.body_font())
        Metrics.minimum(caption,Vector2(0,29),dp)
        Metrics.font_size(caption,"font_size",14,dp)
        _captions[group[0]]=caption
        menu.add_child(caption)
        var frame:=PanelContainer.new()
        menu.add_child(frame)
        var stack:=VBoxContainer.new()
        Metrics.constant(stack,"separation",0,dp)
        frame.add_child(stack)
        _groups[group[0]]=frame
        for key:String in group[1]:
            var cell:Button=shortcuts[key]
            if cell.get_parent()!=null:cell.get_parent().remove_child(cell)
            _available[key]=key not in ["sound","network"]
            _dividers[key]=_line(stack,56)
            Metrics.minimum(cell,Vector2(0,64),dp)
            Metrics.font_size(cell.heading,"font_size",17,dp)
            Metrics.font_size(cell.detail,"font_size",13,dp)
            Metrics.constant(cell.get_child(0),"margin_left",12,dp)
            Metrics.constant(cell.get_child(0).get_child(0),"separation",13,dp)
            stack.add_child(cell)
    # A small still of the current built-in wallpaper, never a second
    # animated sky or a copy of the user's private photo.
    var line:Control=shortcuts.wallpaper.arrow.get_parent()
    _poster.mouse_filter=MOUSE_FILTER_IGNORE
    _poster.size_flags_vertical=SIZE_SHRINK_CENTER
    _poster.material=ShaderMaterial.new()
    _poster.material.shader=Swatch
    line.add_child(_poster)
    line.move_child(_poster,shortcuts.wallpaper.arrow.get_index())
    _no_match.text="没有匹配的设置"
    _no_match.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    _no_match.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    Metrics.minimum(_no_match,Vector2(0,104),dp)
    menu.add_child(_no_match)
    menu.add_child(_safe_space)
    _safe_space.mouse_filter=MOUSE_FILTER_IGNORE
    Metrics.minimum(_safe_space,Vector2(0,5),dp)
    _create_details()
    _ready_ui=true
    # ApplicationView adds the native editors before the first sync. Painting
    # here would restyle the same tree again when the groups are wrapped.

func _wallpapers(dp:float) -> void:
    super._wallpapers(dp)
    # Keep the same selection commands, but allow translated labels and two
    # full-width actions to breathe on the narrow cover screen.
    var root:Control=pages.wallpaper
    var strip:Control=covers.values()[0].action.get_parent()
    var row:Control=preview_button.get_parent()
    # Let the parent ScrollContainer cancel an in-progress tap on drag.
    if collections!=null:
        for tab:Button in collections.get_children():tab.mouse_filter=MOUSE_FILTER_PASS
    row.get_child(0).hide()
    var grid:=GridContainer.new()
    grid.columns=2
    Metrics.constant(grid,"h_separation",12,dp)
    Metrics.constant(grid,"v_separation",12,dp)
    root.add_child(grid)
    if collections==null:root.move_child(grid,0)
    for key in covers:
        var card:Dictionary=covers[key]
        if Wallpapers.is_field(key):
            card.label.text=WALLS[key]+" · 量子模拟"
            card.action.accessibility_name=card.label.text
        card.action.mouse_filter=MOUSE_FILTER_PASS
        card.action.reparent(grid,false)
        Metrics.minimum(card.action,Vector2(0,165),dp)
        card.label.clip_text=true
        card.label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    strip.free()
    for button in [preview_button,row.get_child(2)]:
        button.mouse_filter=MOUSE_FILTER_PASS
        button.size_flags_horizontal=SIZE_EXPAND_FILL
        button.clip_text=true
        button.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        button.set_meta("phone_action",true)
        Metrics.minimum(button,Vector2(0,50),dp)

func _new_page(key:String) -> Control:
    if not pages.has(key):pages[key]=VBoxContainer.new()
    var pane:Control=pages[key]
    Metrics.constant(pane,"separation",13,_dp)
    pane.name="Page_"+key
    add_child(pane)
    pane.hide()
    return pane

func _line(parent:Control,left:=0) -> Panel:
    var divider:=Panel.new()
    divider.mouse_filter=MOUSE_FILTER_IGNORE
    var line:=Styles.flat(Color.TRANSPARENT,0,0)
    line.border_color=Color(.54,.57,.55,.215)
    line.border_width_top=1
    line.expand_margin_left=-left
    line.expand_margin_right=-17 if left else 0
    Metrics.stylebox(divider,"panel",line,_dp)
    Metrics.minimum(divider,Vector2(0,1),_dp)
    parent.add_child(divider)
    return divider

func _build_toolbar() -> void:
    _name.text="设置"
    _name.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
    _name.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    _name.add_theme_font_override("font",Tokens.body_font())
    Metrics.font_size(_name,"font_size",30,_dp)
    Metrics.minimum(_name,Vector2(0,43),_dp)
    menu.add_child(_name)
    _search_space.mouse_filter=MOUSE_FILTER_IGNORE
    Metrics.minimum(_search_space,Vector2(0,49),_dp)
    menu.add_child(_search_space)
    scroll.get_v_scroll_bar().value_changed.connect(func(_value):_layout_dock())
    _dock.mouse_filter=MOUSE_FILTER_IGNORE
    _dock.name="SettingsDock"
    scroll.get_parent().add_child(_dock)
    _dock.add_child(_toolbar)
    _dock.add_child(_scale)
    _scale.hide()
    _scale.previewed.connect(_show_sample)
    _scale.settled.connect(func(percent:int):
        if current=="scale" and _scale.is_visible_in_tree():selected_setting.emit(_scale,"display_size",percent))
    _dock.resized.connect(_layout_dock)
    _dock.resized.connect(_fit_wallpapers)
    _toolbar.name="SettingsHeader"
    var row:=HBoxContainer.new()
    Metrics.constant(row,"separation",0,_dp)
    _toolbar.add_child(row)
    search.name="SettingsSearch"
    search.placeholder_text="搜索设置"
    search.accessibility_name="搜索设置"
    search.clear_button_enabled=false
    search.max_length=80
    search.size_flags_horizontal=SIZE_EXPAND_FILL
    search.hide()
    search.text_changed.connect(_query_changed)
    search.text_submitted.connect(func(_query:String):
        var hits:=_visible_keys()
        if hits.size()==1:
            if hits.front()=="quick_panel":edit_panel.emit()
            else:navigate(hits.front()))
    row.add_child(search)
    search_action.name="FindSettings"
    search_action.flat=true
    search_action.alignment=HORIZONTAL_ALIGNMENT_LEFT
    search_action.accessibility_name="搜索设置"
    Metrics.font_size(search_action,"font_size",17,_dp)
    Metrics.minimum(search_action,Vector2.ONE*47,_dp)
    search_action.pressed.connect(func():
        if search.visible and not search.text.is_empty():
            search.clear()
            _query_changed("")
            search.grab_focus()
        elif not dismiss_search():_toggle_search(true))
    row.add_child(search_action)

func _fit_wallpapers() -> void:
    if not is_instance_valid(_dock) or _dock.size.y<=0 or covers.is_empty():return
    # Include the preview and photo actions above the fold on short phones.
    # Keep the tiles usable and the container scrollable in landscape.
    var rows:=3. if covers.has("veil") or collections!=null else 2.
    var height:=floorf(clampf((_dock.size.y/_dp-(222. if collections!=null else 166.))/rows,105.,165.))
    for entry in covers.values():
        Metrics.minimum(entry.action,Vector2(0,height),_dp)

func _layout_dock() -> void:
    if not is_instance_valid(_dock) or _dock.size.x<=0:return
    var bounds:=_dock.size
    var w:=bounds.x
    var h:=49*_dp
    _toolbar.size=Vector2(w,h)
    var top_y:=maxf(0.,52.*_dp-scroll.scroll_vertical)
    _header_home=Vector2(0,0. if search.visible else top_y).round()
    _toolbar.position=_header_home+_find_shift
    _scale.size=Vector2(bounds.x,64*_dp)
    _scale.position=Vector2(0,maxf(0,bounds.y-_scale.size.y))
    _name.modulate.a=1.-smoothstep(0.,12.*_dp,float(scroll.scroll_vertical))

func _block(parent:Control) -> VBoxContainer:
    var surface:=PanelContainer.new()
    parent.add_child(surface)
    _blocks.append(surface)
    var items:=VBoxContainer.new()
    Metrics.constant(items,"separation",4,_dp)
    surface.add_child(items)
    return items

func _sub(item:Control,key:String,heading:String) -> void:
    var cell:=Cell.new()
    cell.setup(heading,"controls",Color.TRANSPARENT,_dp,false,true," ")
    cell.badge.hide()
    for edge in ["margin_left","margin_right"]:Metrics.constant(cell.get_child(0),edge,0,_dp)
    cell.name="Settings_"+key
    cell.pressed.connect(navigate.bind(key))
    item.add_child(cell)
    shortcuts[key]=cell

func _create_details() -> void:
    for key in ["scale","glass","volume"]:_new_page(key)
    pages.glass.add_child(glass_sample)
    glass_sample.setup(scroll)
    var themes:=_block(pages.appearance)
    var pair:=HBoxContainer.new()
    themes.add_child(pair)
    for marker in ["light","dark"]:
        var option:=Widgets.Choice.new()
        option.name="Theme_"+marker
        option.setup(marker,"浅色" if marker=="light" else "深色",_dp)
        option.pressed.connect(func():
            if option.is_visible_in_tree() and current=="appearance" and (marker=="dark")!=_dark:
                selected_setting.emit(option,"dark",marker=="dark"))
        pair.add_child(option)
        _theme_choices[marker]=option
    _brightness=_block(pages.appearance)
    _brightness.get_parent().hide()
    var choices:=_block(pages.appearance)
    _sub(choices,"scale","界面大小")
    _line(choices)
    _sub(choices,"glass","玻璃材质")
    var timing:=_block(pages.appearance)
    var labels:=HBoxContainer.new()
    timing.add_child(labels)
    var heading:=Label.new()
    heading.text="窗口动画速度"
    heading.clip_text=true
    heading.size_flags_horizontal=SIZE_EXPAND_FILL
    Metrics.font_size(heading,"font_size",15,_dp)
    labels.add_child(heading)
    _pace_value.add_theme_font_override("font",Tokens.emphasis_font())
    Metrics.font_size(_pace_value,"font_size",15,_dp)
    labels.add_child(_pace_value)
    _pace.use_speed_steps()
    Metrics.minimum(_pace,Vector2(0,50),_dp)
    timing.add_child(_pace)
    _pace.previewed.connect(func(percent:int):_pace_value.text=Motion.multiplier(percent))
    _pace.settled.connect(func(percent:int):
        if current=="appearance" and not _quiet and _pace.is_visible_in_tree():
            selected_setting.emit(_pace,"animation_speed",percent))
    _details_root=_block(pages.appearance)
    var preview_box:=_block(pages.scale)
    var sample:=VBoxContainer.new()
    sample.alignment=BoxContainer.ALIGNMENT_CENTER
    sample.mouse_filter=MOUSE_FILTER_IGNORE
    Metrics.minimum(sample,Vector2(0,198),_dp)
    Metrics.constant(sample,"separation",12,_dp)
    preview_box.add_child(sample)
    _scale_text.text="正文与控件大小"
    for copy in [_scale_text,_scale_value]:
        copy.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        copy.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        copy.mouse_filter=MOUSE_FILTER_IGNORE
        sample.add_child(copy)
    _scale_text.add_theme_font_override("font",Tokens.emphasis_font())
    var note:=Label.new()
    note.text="拖动预览，松开应用。应用会根据可用空间重新排版。"
    note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    note.self_modulate.a=.7
    Metrics.font_size(note,"font_size",14,_dp)
    pages.scale.add_child(note)
    var reserve:=Control.new()
    reserve.mouse_filter=MOUSE_FILTER_IGNORE
    Metrics.minimum(reserve,Vector2(0,75),_dp)
    pages.scale.add_child(reserve)
    var sound_root:=_block(pages.sound)
    var sub:=_block(pages.sound)
    _sub(sub,"volume","音量")
    _screens["sound"]=sound_root
    _screens["volume"]=pages.volume

func _show_sample(percent:int) -> void:
    _scale_value.text="Aa  0123456789   ·   %d%%"%percent
    _scale_value.add_theme_color_override("font_color",Widgets.ACCENT if _dark else Facet.DAY)
    var base:=_dp*float(percent)/maxf(1,_shown_percent)
    _scale_text.add_theme_font_size_override("font_size",roundi(base*20))
    _scale_value.add_theme_font_size_override("font_size",roundi(base*17))

func finish_pages() -> void:
    for key in pages:
        if key in ["preview","appearance","scale","sound"]:continue
        var pane:Control=pages[key]
        var surface:=PanelContainer.new()
        surface.name="Group_"+key
        if key=="wallpaper":surface.mouse_filter=MOUSE_FILTER_PASS
        add_child(surface)
        pane.reparent(surface,false)
        surface.visible=pane.visible
        _frames[key]=surface
    up.flat=true
    Metrics.constant(top,"separation",1,_dp)
    Metrics.font_size(title,"font_size",20,_dp)

func _panel_color() -> Color:
    var surface:=Color("222729") if _dark else Color("ffffff")
    surface.a=1.0 if _opaque else .72 if _dark else .80
    return surface

func style_option(button:Button) -> void:
    Widgets.style_option(button,_dp,_dark,_quiet)

func _paint() -> void:
    var ink:=Color("f4f5f1") if _dark else Color("141419")
    _name.add_theme_color_override("font_color",ink)
    var surface:=Styles.flat(Color.TRANSPARENT,0,0)
    for key in _groups:
        var frame:Control=_groups[key]
        Metrics.stylebox(frame,"panel",surface,_dp)
        Facet.paint(frame,_dp,_dark,_opaque,_quiet,false,11,_panel_color().a)
        var caption:Label=_captions[key]
        caption.text=Local.text(CAPTIONS[key])
        caption.add_theme_color_override("font_color",Color("c5cfca") if _dark else Color("344840"))
    for card in covers.values():
        card.paint.set_shader_parameter("rounding",5*_dp)
        if card.mark.has_meta("plate"):
            var indicator:=Styles.flat(Color("20594e"),4,0)
            indicator.set_expand_margin_all(5)
            indicator.set_border_width_all(1)
            indicator.border_color=Color("c6f1e3")
            Metrics.stylebox(card.mark.get_meta("plate"),"panel",indicator,_dp)
        Light.attach(card.action,5*_dp,_quiet)
    var box:=Styles.flat(Color.TRANSPARENT,0,0)
    box.content_margin_left=12
    box.content_margin_right=7
    Metrics.stylebox(_toolbar,"panel",box,_dp)
    Facet.paint(_toolbar,_dp,_dark,_opaque,_quiet,search.visible,9,.93)
    for state in ["normal","focus","read_only"]:search.add_theme_stylebox_override(state,StyleBoxEmpty.new())
    for frame in _frames.values()+_blocks:
        var style:=surface.duplicate() as StyleBoxFlat
        style.set_content_margin_all(16)
        style.content_margin_top=10
        style.content_margin_bottom=10
        Metrics.stylebox(frame,"panel",style,_dp)
        Facet.paint(frame,_dp,_dark,_opaque,_quiet,false,11,_panel_color().a)
    for key in shortcuts:
        var row:Button=shortcuts[key]
        var sub:bool=BRANCH.has(key)
        row.heading.add_theme_font_override("font",Tokens.body_font())
        row.heading.add_theme_color_override("font_color",ink)
        var muted:=Color("b1bdbb") if _dark else Color("475651")
        row.detail.add_theme_color_override("font_color",(Widgets.ACCENT if _dark else Facet.DAY) if sub else muted)
        if is_instance_valid(row.arrow):
            row.arrow.show()
            row.arrow.self_modulate=Color(ink,.52)
        if not sub:
            row.mark.self_modulate=Color("c9e3da") if _dark else Color("315c52")
            Metrics.stylebox(row.badge,"panel",Styles.flat(Color.TRANSPARENT,0,0),_dp)
            Metrics.minimum(row.badge,Vector2.ONE*31,_dp)
            Metrics.minimum(row.mark,Vector2.ONE*24,_dp)
        for state in ["normal","hover","pressed","disabled","focus"]:
            var alpha:=.11 if state=="pressed" else .052 if state=="hover" else 0.0
            var fill:=Styles.flat(Color(ink,alpha),4,0)
            if state=="focus":
                fill.border_color=Widgets.ACCENT
                fill.set_border_width_all(2)
            Metrics.stylebox(row,state,fill,_dp)
        Light.attach(row,4*_dp,_quiet)
    Widgets.controls(self,_dp,_dark,_quiet)
    _search_icon()

func _search_icon() -> void:
    search_action.icon=Icons.symbol("close" if search.visible else "search",roundi(21*_dp))
    search_action.text="" if search.visible else "搜索设置"
    search_action.size_flags_horizontal=SIZE_SHRINK_END if search.visible else SIZE_EXPAND_FILL
    search_action.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER if search.visible else HORIZONTAL_ALIGNMENT_LEFT
    search_action.accessibility_name="取消" if search.visible else "搜索设置"
    search_action.add_theme_constant_override("h_separation",roundi(10*_dp))
    for button in [search_action,up]:
        for state in ["icon_normal_color","icon_hover_color","icon_pressed_color","icon_focus_color","font_color","font_hover_color"]:
            var ink:=Color.WHITE if _dark else Color("141416")
            button.add_theme_color_override(state,Color(ink,.66) if button==search_action else ink)
        Light.attach(button,4*_dp,_quiet)
    _layout_dock()

func _visible_keys() -> Array[String]:
    var hits:Array[String]=[]
    for key:String in _available:
        if shortcuts[key].visible:hits.append(key)
    return hits

func _query_changed(query:String) -> void:
    # A device poll or a preference change can refresh these same results.
    # Only a new query should take the reader back to the top.
    if search.visible and current.is_empty():scroll.scroll_vertical=0
    _filter(query)

func _filter(query:String) -> void:
    var words:=query.strip_edges().to_lower().split(" ",false)
    var count:=0
    for group in GROUPS:
        var found:=false
        for key:String in group[1]:
            var row:Control=shortcuts[key]
            var matches:bool=_available[key] or key=="sound"
            if matches and not words.is_empty():
                var terms:String=(Local.text(row.heading.text)+" "+row.detail.text+" "+TERMS[key]).to_lower()
                if key=="wallpaper":
                    if covers.has("veil"):terms+=" 岚光 墨潮 量子模拟 veil ink quantum aetherlang"
                    if collections!=null:
                        terms+=" aether veil aetherveil"
                        for name_key in covers:
                            terms+=" "+WALLS[name_key]+" "+Local.text(WALLS[name_key]).to_lower()
                for word in words:
                    if not terms.contains(word):
                        matches=false
                        break
            row.detail.visible=(search.visible or not key in EXPLANATIONS) and not row.detail.text.strip_edges().is_empty()
            row.visible=matches
            _dividers[key].visible=matches and found
            if matches:
                found=true
                count+=1
        _groups[group[0]].visible=found
        _captions[group[0]].visible=found and not search.visible
    _no_match.visible=count==0
    _layout_dock()

func _toggle_search(active:bool) -> void:
    var start:=_toolbar.position+_toolbar.size*.5
    _finish_find()
    if not active:
        if search.has_focus():search.release_focus()
        search.text=""
    search.visible=active
    Facet.paint(_toolbar,_dp,_dark,_opaque,_quiet,active,9,.93)
    _name.visible=not active
    _safe_space.visible=not active
    scroll.scroll_vertical=0
    _search_icon()
    if active:search.grab_focus()
    _filter(search.text)
    _toolbar.scale=Vector2.ONE
    if not _quiet:
        _toolbar.pivot_offset=_toolbar.size*.5
        # The keyboard may change the dock bounds on the very next frame.
        # Store a relative travel and keep its target attached to the dock.
        var delta:=start-_header_home-_toolbar.size*.5
        _find_at(0,delta)
        _find_animation=create_tween().set_speed_scale(_speed)
        _find_animation.tween_method(_find_at.bind(delta),0.0,1.0,.32)
        _find_animation.finished.connect(_finish_find)

func _find_at(t:float,delta:Vector2) -> void:
    var p:=clampf(Motion.response(t),0.0,1.0)
    _find_shift=delta*(1.0-p)
    _toolbar.position=_header_home+_find_shift
    _toolbar.scale=Vector2.ONE*(1.0-.051*sin(t*PI))
    _toolbar.modulate.a=.73+.27*smoothstep(.0,.42,t)

func _finish_find() -> void:
    if _find_animation!=null and _find_animation.is_valid():_find_animation.kill()
    _find_animation=null
    _find_shift=Vector2.ZERO
    _toolbar.position=_header_home
    _toolbar.scale=Vector2.ONE
    _toolbar.modulate.a=1.0

func dismiss_search() -> bool:
    if not search.visible or not current.is_empty():return false
    _toggle_search(false)
    return true

func update_power(active:bool,prefs:Dictionary) -> void:
    _power=active
    if not _ready_ui:return
    var seconds:=int(prefs.get("screen_idle_seconds",0))
    var detail:=Local.text("自动熄屏暂不可用")
    if active:
        if seconds==0:detail=Local.text("自动熄屏已关闭")
        elif seconds==30:detail=Local.text("闲置 30 秒后熄屏")
        else:detail=Local.text("闲置 %d 分钟后熄屏")%int(seconds/60)
    _describe("power",detail)

func _describe(key:String,value:String) -> void:
    var row:Control=shortcuts[key]
    row.detail.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
    row.set_copy(row.heading.text,value)
    row.detail.visible=not value.strip_edges().is_empty()

func sync(dp:float,prefs:Dictionary) -> void:
    if not _ready_ui:return
    super.sync(dp,prefs)
    _speed=Motion.speed(prefs)
    _dark=prefs.dark
    _opaque=prefs.reduce_transparency
    var shape:=[dp,_dark,_opaque,TranslationServer.get_locale(),_quiet]
    if shape!=_skin_key:
        _skin_key=shape
        _fit_wallpapers()
        _paint()
        _system_key.clear()
    var theme_name:=Local.text("深色" if _dark else "浅色")
    glass_sample.reflect(prefs,dp)
    _pace.sample(dp,_dark,_quiet,roundi(_speed*100.))
    _pace_value.text=Motion.multiplier(_pace.stops[_pace.pending])
    _pace_value.add_theme_color_override("font_color",Widgets.ACCENT if _dark else Facet.DAY)
    _shown_percent=int(prefs.get("display_size",100))
    _scale.sample(dp,_dark,_quiet,_shown_percent)
    if not _scale.held:_show_sample(_shown_percent)
    for marker in _theme_choices:_theme_choices[marker].sample(dp,_dark,_dark==(marker=="dark"),_quiet)
    for key in _switches:_switches[key].sample(dp,_dark,_quiet,prefs.get(key,key=="tap_sound"))
    if not _available.sound:_describe("sound",Local.text("点按音效"))
    _describe("quick_panel",Local.text("面板顺序和快捷按钮"))
    _describe("scale","%d%%"%_shown_percent)
    _describe("glass",Local.text("轻量" if prefs.get("quality","high")=="low" else "精细"))
    _describe("volume",Local.text("系统服务暂不可用") if not _available.sound else shortcuts.volume.detail.text)
    _describe("appearance",theme_name+"  ·  "+Local.text("界面大小 %d%%")%int(prefs.get("display_size",100)))
    _describe("apps",Local.text("应用目录、连接和会话"))
    _describe("tiles",Local.text("磁贴尺寸、固定和排列"))
    var language:="English" if str(prefs.get("locale","zh_CN")).begins_with("en") else "简体中文"
    _describe("input",language+"  ·  "+Local.text("中英文键盘" if prefs.get("keyboard_mode","local")=="local" else "系统键盘"))
    _describe("storage",Local.text("保存状态和资料恢复"))
    _describe("about",Local.text("版本、署名与许可"))
    var wall:=Wallpapers.displayed(prefs.get("wallpaper","silk"))
    var count:int=prefs.get("veil_qubits",Wallpapers.Field.MIN_QUBITS)
    _describe("wallpaper",Local.text(WALLS[wall]+" · %d 量子比特")%count if Wallpapers.is_field(wall) else Local.text(WALLS.get(wall,"照片")))
    _poster.visible=covers.has(wall)
    var poster_style:=[dp,wall]
    if _poster.visible and poster_style!=_poster.get_meta("poster_style",[]):
        _poster.set_meta("poster_style",poster_style)
        Metrics.minimum(_poster,Vector2(60,38),dp)
        _set_cover(_poster.material,wall)
        _poster.material.set_shader_parameter("extent",Vector2(60,38)*dp)
        _poster.material.set_shader_parameter("rounding",4*dp)
    if Wallpapers.is_field(wall) and _poster.get_meta("qubits",0)!=count:
        # Match the chosen gallery poster without advancing a second clock.
        for band in Wallpapers.Field.BANDS:
            _poster.material.set_shader_parameter(band,covers[wall].paint.get_shader_parameter(band))
        _poster.set_meta("qubits",count)
    update_power(_power,prefs)
    _filter(search.text)
    if _quiet:
        _finish_slide()
        _finish_find()

func back() -> void:
    var parent:String=BRANCH.get(current,"")
    # A provider can go away while a child page is still on screen.
    navigate(parent if _available.get(parent,true) else "")

func navigate(key:String) -> void:
    if key==current or (not key.is_empty() and not pages.has(key)) or not is_visible_in_tree():return
    if key=="network" and not _available.get(key,false):return
    if key=="volume" and not _available.sound:return
    var returning:=key.is_empty() or BRANCH.has(current)
    _finish_slide()
    _finish_find()
    if search.has_focus():search.release_focus()
    for token in _frames:_frames[token].visible=token==key
    _toolbar.visible=key.is_empty()
    _scale.visible=key=="scale"
    super.navigate(key)
    if BRANCH.has(key):up.accessibility_name=shortcuts[BRANCH[key]].heading.text
    if key.is_empty():_filter(search.text)
    _layout_dock()
    if _quiet:return
    # Keep the native editors. Only the incoming group moves, so queued
    # writes and modal ownership are unaffected by a reversed transition.
    if _motion!=null and _motion.is_valid():_motion.kill()
    _slide_target=menu if key.is_empty() else _frames.get(key,pages[key])
    var target:Control=menu if key.is_empty() else pages[key]
    target.modulate.a=1.0
    var distance:=minf(size.x*.22,94*_dp)*(-1 if returning else 1)
    _slide_sample(0.0,distance)
    _slide=create_tween().set_speed_scale(_speed)
    _slide.tween_method(_slide_sample.bind(distance),0.0,1.0,.34)
    _slide.finished.connect(_finish_slide)

func _slide_sample(t:float,distance:float) -> void:
    if not is_instance_valid(_slide_target):return
    _slide_target.position.x=distance*(1.0-Motion.response(t))
    _slide_target.modulate.a=smoothstep(0.0,.54,t)
    if _slide_target==menu:
        var i:=0
        for item in _groups.values():
            var p:=Motion.cascade(t,i,.072)
            item.modulate.a=smoothstep(0.0,.6,p)
            item.position.x=distance*.46*(1.0-Motion.response(p))
            i+=1

func _finish_slide() -> void:
    if _slide!=null and _slide.is_valid():_slide.kill()
    _slide=null
    if is_instance_valid(_slide_target):
        _slide_target.position.x=0.0
        _slide_target.modulate.a=1.0
    _slide_target=null
    for item in _groups.values():
        item.modulate.a=1.0
        item.position.x=0.0

func _clear_section(parent:Control) -> void:
    for item in parent.get_children():
        parent.remove_child(item)
        item.queue_free()

func _system_label(pane:Control,caption:String,heading:=false) -> Label:
    var info:=Label.new()
    info.text=caption
    info.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    info.add_theme_font_override("font",Tokens.emphasis_font() if heading else Tokens.body_font())
    Metrics.font_size(info,"font_size",16 if heading else 14,_dp)
    info.self_modulate.a=1 if heading else .76
    pane.add_child(info)
    return info

func _system_command(control:Control,key:String,value:Variant,epoch:String,sequence:int) -> void:
    if not is_instance_valid(control) or not control.is_visible_in_tree() or not is_ancestor_of(control):return
    if control is BaseButton and control.disabled:return
    if _system.get("owner_epoch")!=epoch or _system.get("sequence")!=sequence:return
    if not permits(key):return
    system_requested.emit(key,value,epoch,sequence)

func permits(key:String) -> bool:
    var permitted:bool=current=={"network":"network","network_selection":"network","volume":"sound","audio_output":"sound","brightness":"appearance"}.get(key,"-") or (key=="volume" and current=="volume")
    return permitted and not _system.get("pending",{}).has(key)

func _system_button(pane:Control,label:String,mark:String) -> Button:
    var button:=Button.new()
    button.text=label
    button.flat=true
    Light.attach(button,14*_dp,_quiet)
    button.clip_text=true
    button.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    button.alignment=HORIZONTAL_ALIGNMENT_LEFT
    button.icon=Icons.symbol(mark,roundi(20*_dp))
    Metrics.constant(button,"h_separation",10,_dp)
    Metrics.minimum(button,Vector2(0,48),_dp)
    pane.add_child(button)
    return button

func _report(pane:Control,key:String) -> void:
    var entry:Dictionary=_system.get("controls",{}).get(key,{})
    if entry.get("status","") in ["rejected","pending"]:_system_label(pane,Chrome.control_feedback(entry))

func _route(pane:Control,key:String,caption:String,mark:String) -> void:
    var state:Dictionary=_system.get("values",{}).get(key,{})
    if not state.get("items",[]).size() or not _system.capabilities.has(key):return
    if pane.get_child_count()>0:_line(pane)
    _system_label(pane,caption,true)
    for item:Dictionary in state.items:
        var active:bool=state.selected==item.id
        var row:=_system_button(pane,item.label,"check" if active else mark)
        row.name="SystemRoute_"+key+"_"+str(item.id).sha256_text().substr(0,12)
        row.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
        row.disabled=active or not _writable(key)
        if active:
            row.accessibility_description=Local.text("当前选择")
            row.add_theme_color_override("font_disabled_color",Widgets.ACCENT if _dark else Facet.DAY)
            row.add_theme_color_override("icon_disabled_color",Widgets.ACCENT if _dark else Facet.DAY)
        row.pressed.connect(_system_command.bind(row,key,item.id,_system.owner_epoch,int(_system.sequence)))
    _report(pane,key)

func _writable(key:String,operation:="write") -> bool:
    return _system.capabilities.get(key,{}).get(operation,false) and not _system.pending.has(key)

func _meter(pane:Control,key:String,caption:String,amount:float,muted:=false) -> void:
    _system_label(pane,Local.text(caption)+"    %d%%"%int(amount),true)
    var slider:=Level.new()
    slider.setup(key,amount,_dp,_dark,_opaque,muted)
    slider.rail(_quiet)
    slider.disabled=not _writable(key)
    var epoch:String=_system.owner_epoch
    var seq:int=_system.sequence
    slider.chosen.connect(func(chosen:int):_system_command(slider,key,chosen,epoch,seq))
    pane.add_child(slider)
    _report(pane,key)

func sync_device(status:Dictionary) -> void:
    if not _ready_ui:return
    var values:Dictionary=status.get("values",{}) if status.get("status")=="ready" else {}
    var caps:Dictionary=status.get("capabilities",{})
    var next:=[status.get("owner_epoch",""),status.get("sequence",0),values,caps,status.get("pending",{}),status.get("controls",{})]
    if next==_system_key:return
    _system_key=next.duplicate(true)
    _system=status.duplicate(true)
    for node in [_brightness,_screens.sound,pages.volume,pages.network]:_clear_section(node)
    var wifi:bool=values.has("network") and caps.has("network")
    var sound:bool=values.has("volume") and caps.has("volume")
    var rows_changed:bool=_available.network!=wifi or _available.sound!=sound
    _available.network=wifi
    _available.sound=sound
    _screens.sound.get_parent().visible=sound
    shortcuts.volume.get_parent().get_parent().visible=sound
    if not sound:_describe("sound",Local.text("点按音效"))
    var luminance:=values.has("brightness") and caps.has("brightness")
    _brightness.get_parent().visible=luminance
    if luminance:_meter(_brightness,"brightness","亮度",values.brightness.percent)
    if wifi:
        var value:Dictionary=values.network
        var label:String=value.label if value.connected else Local.text("未连接" if value.enabled else "已关闭")
        if label.is_empty():label=Local.text("已连接")
        _describe("network",label)
        var toggle:=Widgets.Switch.new()
        toggle.text="Wi-Fi"
        toggle.name="SettingsWirelessToggle"
        toggle.disabled=not _writable("network")
        Metrics.minimum(toggle,Vector2(0,46),_dp)
        pages.network.add_child(toggle)
        toggle.sample(_dp,_dark,_quiet,value.enabled)
        toggle.pressed.connect(_system_command.bind(toggle,"network",not value.enabled,status.owner_epoch,int(status.sequence)))
        var ssid:=_system_label(pages.network,label)
        ssid.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
        ssid.add_theme_color_override("font_color",Widgets.ACCENT if _dark else Facet.DAY)
        _report(pages.network,"network")
        if value.enabled:_route(pages.network,"network_selection","已保存的网络","wifi")
    elif current=="network":_system_label(pages.network,"系统服务暂不可用")
    if sound:
        var volume:Dictionary=values.volume
        _describe("sound",Local.text("已静音") if volume.muted else Local.text("音量 %d%%")%int(volume.percent))
        _describe("volume",Local.text("音量 %d%%")%int(volume.percent))
        _meter(pages.volume,"volume","音量",volume.percent,volume.muted)
        if caps.volume.get("write_mute",false):
            var pair:=HBoxContainer.new()
            _screens.sound.add_child(pair)
            for mute in [false,true]:
                var option:=Widgets.Choice.new()
                option.name="SettingsVolumeMute" if mute else "SettingsVolumeOn"
                option.setup("mute" if mute else "volume","静音" if mute else "声音",_dp)
                pair.add_child(option)
                option.sample(_dp,_dark,mute==volume.muted,_quiet)
                option.disabled=mute==volume.muted or not _writable("volume","write_mute")
                option.pressed.connect(_system_command.bind(option,"volume",{"muted":mute},status.owner_epoch,int(status.sequence)))
            _report(_screens.sound,"volume")
        else:_system_label(_screens.sound,shortcuts.sound.detail.text,true)
        _route(_screens.sound,"audio_output","音频输出","speaker")
    elif current=="sound":
        _describe("volume",Local.text("系统服务暂不可用"))
        _system_label(_screens.sound,"系统服务暂不可用")
    elif current=="volume":
        _system_label(pages.volume,"系统服务暂不可用")
    if current=="volume":up.accessibility_name=shortcuts.sound.heading.text if sound else "返回设置"
    shortcuts.volume.disabled=not sound
    if rows_changed or not search.text.is_empty():_filter(search.text)

# FVPROV1 39444 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI0NDMxNmMwYTFmOWViMTIzNjUyMzMwMTBhZDhlNGNiNzFiNzE1NDEyYTc2Y2M2YmNjYjAzOTkxMjdlZmFlMDc4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3Bob25lX3NldHRpbmdzLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiY2I0ZWFiOTNkZTQ5NTY1NTlhYzZiOWFmZmQ1MzRiNDMxZTYxOWI2MWUxZThhZTUwNjQyM2U5ZWZhY2RkYTRmZTBjNjM1MWY5NWRiOTMxNzBmMGM2N2MwMjMxNDRiZWYwMWIzZjg2NjEzODg0MWU5NGI0Y2NkZTI5NDJlY2Y0MGIifV19XQ== FVPROV1-END

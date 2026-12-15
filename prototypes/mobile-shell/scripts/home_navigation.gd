# SPDX-License-Identifier: GPL-3.0-only
extends Control
## Home view only. Canonical keys cross this boundary, never an executable,
## a captured launcher index, or data from the search field.
const Bar=preload("res://scripts/liquid_bar.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Acrylic=preload("res://scripts/ui_acrylic.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Locale=preload("res://scripts/localization.gd")
const ALIASES={
    "weather":"天气 预报 气温 tianqi tq weather forecast",
    "phone":"通话 电话 拨号 tonghua dianhua dh phone calls dial",
    "messages":"信息 短信 消息 xinxi duanxin dx messages sms text",
    "contacts":"联系人 通讯录 电话簿 lianxiren tongxunlu lxr contacts people address book",
    "camera":"相机 拍照 摄影 xiangji paizhao xj camera photo",
    "calendar":"日历 rili rl calendar 日期 天数 dates",
    "converter":"单位换算 danwei huansuan converter units conversion 换算 温度 体积 长度",
    "performance":"系统监视器 性能 负载 内存 帧率 xitong xingneng monitor fps cpu ram performance",
    "notes":"笔记 biji bj notes note 记事本","chat":"聊天 liaotian lt chat 聊天室",
    "files":"文件 wenjian wj files folders","settings":"设置 shezhi sz settings 偏好",
    "terminal":"终端 zhongduan zd terminal shell 命令行","photos":"照片 zhaopian zp photos gallery 相册 壁纸",
    "calculator":"计算器 jisuanqi jsq calculator calc","clock":"时钟 shizhong sz clock 定时器 秒表"
}
signal command(action: String)
signal requested(key: String,from: Rect2)
signal pin_requested(key: String)
var library:=Panel.new()
var search:=LineEdit.new()
var results:=VBoxContainer.new()
var scroll:=ScrollContainer.new()
var heading:=Label.new()
var back:=Button.new()
var empty:=Label.new()
var edit_bar:=Bar.new()
var commands: Dictionary={}
const PAGE_SIZE:=32
var reload_button:=Button.new()
var page_bar:=HBoxContainer.new()
var previous_page:=Button.new()
var next_page:=Button.new()
var page_number:=Label.new()
var _page:=0
var _page_count:=1
var _can_reload:=false
var _checked:=false
var _feedback:Tween
var _ordered:Array=[]
var _unpinned:Array=[]
var _artwork:Dictionary={}
var pinned: Dictionary={}
var _entries: Array=[]
var _rows: Dictionary={}
var _progress:=0.0
var _vertical:=false
var _ready_for_input:=false
var _bounds:=Rect2()
var _safe:=Rect2()
var _dp:=1.0
var _dark:=false
var _reduced:=false
var _settings_signature: Array=[]
var _language:=""
var _scroll_velocity:=0.0
var _scroll_value:=0.0

func _init() -> void:
    name="HomeNavigation"
    mouse_filter=MOUSE_FILTER_IGNORE
    edit_bar.name="EditActions"
    edit_bar.hide()
    add_child(edit_bar)
    for item in [["size","expand","更改大小"],["unpin","minus","取消固定"],["finish","check","完成"]]:
        var button:=edit_bar.add_button(item[0],item[1],item[2],command.emit.bind(item[0]))
        button.text=item[2];commands[item[0]]=button
    library.name="AppLibrary";library.visible=false;library.clip_contents=true
    library.add_theme_stylebox_override("panel",StyleBoxFlat.new())
    add_child(library)
    heading.text="所有应用";heading.clip_text=true;heading.add_theme_font_override("font",Tokens.emphasis_font())
    library.add_child(heading)
    back.name="LibraryBack";back.accessibility_name="返回桌面";back.tooltip_text="返回桌面"
    back.pressed.connect(command.emit.bind("back"));library.add_child(back)
    reload_button.name="RefreshApplications";reload_button.visible=false
    reload_button.accessibility_name="刷新应用列表";reload_button.tooltip_text="刷新应用列表"
    reload_button.pressed.connect(command.emit.bind("refresh"))
    library.add_child(reload_button)
    page_bar.name="AppPages";page_bar.visible=false;library.add_child(page_bar)
    previous_page.accessibility_name="上一页"
    next_page.accessibility_name="下一页"
    previous_page.pressed.connect(_step.bind(-1))
    next_page.pressed.connect(_step.bind(1))
    page_number.size_flags_horizontal=SIZE_EXPAND_FILL
    page_number.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    page_number.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    page_number.mouse_filter=MOUSE_FILTER_IGNORE
    for child in [previous_page,page_number,next_page]:page_bar.add_child(child)
    search.name="SearchApplications";search.placeholder_text="搜索应用";search.accessibility_name="搜索应用"
    search.clear_button_enabled=true;search.max_length=96;search.expand_to_text_length=false
    search.text_changed.connect(_filter)
    search.text_submitted.connect(_submit)
    search.focus_entered.connect(_search_focus_changed)
    library.add_child(search)
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    scroll.follow_focus=true;scroll.name="AllApplications";library.add_child(scroll)
    results.size_flags_horizontal=SIZE_EXPAND_FILL;scroll.add_child(results)
    empty.name="NoResults";empty.text="没有匹配的应用";empty.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    empty.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;empty.mouse_filter=MOUSE_FILTER_IGNORE;library.add_child(empty)
    set_process(false)

func _search_focus_changed() -> void:
    if not _ready_for_input: search.release_focus()

func _submit(_unused: String) -> void:
    if not _ready_for_input or search.text.strip_edges().is_empty(): return
    for key in _rows:
        var entry: Dictionary=_rows[key]
        if entry.row.visible and not entry.open.disabled:
            _activate(key);return

func _filter(term: String) -> void:
    _page=0
    if _entries.size()>PAGE_SIZE:
        _rebuild()
        return
    var text:=term.to_lower().strip_edges()
    var count:=0
    for item in _rows.values():
        item.row.visible=text.is_empty() or text in item.filter
        if item.row.visible: count+=1
    empty.visible=count==0
    scroll.scroll_vertical=0
    stop_scrolling()

func _step(direction:int) -> void:
    if not _ready_for_input or not is_visible_in_tree():return
    var target:=clampi(_page+direction,0,_page_count-1)
    if target==_page:return
    _page=target
    _rebuild()

func set_reload(enabled:bool,busy:bool) -> void:
    if _can_reload==enabled and reload_button.disabled==busy:return
    if busy:_reset_refresh()
    _can_reload=enabled
    reload_button.disabled=busy
    reload_button.accessibility_description="正在查找应用" if busy else ""
    if _bounds.has_area():_layout()

func confirm_reload() -> void:
    _reset_refresh()
    _checked=true
    reload_button.icon=Icons.symbol("check",roundi(21*_dp))
    reload_button.accessibility_description="应用列表已刷新"
    _feedback=create_tween()
    _feedback.tween_interval(1.6)
    _feedback.tween_callback(_reset_refresh)

func _reset_refresh() -> void:
    if _feedback!=null and _feedback.is_valid():_feedback.kill()
    _feedback=null
    _checked=false
    reload_button.icon=Icons.symbol("refresh",roundi(21*_dp))
    reload_button.accessibility_description=""

func invalidate_artwork() -> void:
    _artwork.clear()
    # Recreate the actionable rows even if a replacement .desktop file
    # retained its title. A Down for the old digest cannot launch the new one.
    _language=""

func _activate(key: String) -> void:
    if not _ready_for_input or not _rows.has(key) or not is_visible_in_tree(): return
    var entry: Dictionary=_rows[key]
    if not entry.row.visible or entry.open.disabled: return
    requested.emit(key,entry.icon.get_global_rect())

func _pin(key: String) -> void:
    if _ready_for_input and _rows.has(key) and _rows[key].row.visible and is_visible_in_tree(): pin_requested.emit(key)

func set_artwork(key:String,texture:Texture2D) -> void:
    if texture==null:return
    if not _artwork.has(key) and _artwork.size()>=64:_artwork.erase(_artwork.keys()[0])
    _artwork[key]=texture
    if not _rows.has(key):return
    var artwork:TextureRect=_rows[key].icon
    artwork.texture=texture
    if artwork.has_node("Initial"):artwork.get_node("Initial").hide()

func set_entries(entries: Array,unpinned: Array) -> void:
    _unpinned=unpinned.duplicate()
    if _entries!=entries or _language!=TranslationServer.get_locale():
        _entries=entries.duplicate(true)
        _language=TranslationServer.get_locale()
        _page=0
        _ordered=[]
        for entry in _entries:
            var title:String=Locale.text(entry.title) if entry.kind=="builtin" else entry.title
            var keywords:String=(title+" "+entry.app_id+" "+str(ALIASES.get(entry.app_id,""))+" "+entry.app_ref).to_lower()
            _ordered.append({"entry":entry,"title":title,"filter":keywords})
        _ordered.sort_custom(func(a,b):
            if a.entry.available!=b.entry.available:return bool(a.entry.available)
            var order:int=a.title.naturalnocasecmp_to(b.title)
            return a.entry.key<b.entry.key if order==0 else order<0)
        _rebuild()
    else:_sync_pins()

func _sync_pins() -> void:
    for key in _rows:
        var next:=not _unpinned.has(key)
        if pinned.has(key) and pinned[key]==next: continue
        pinned[key]=next
        var button: Button=_rows[key].pin
        button.icon=Icons.symbol("pinned" if next else "pin",roundi(_dp*21))
        var title:=Locale.text("取消固定" if next else "固定到桌面")
        button.accessibility_name=title+" "+_rows[key].open.text
        button.tooltip_text=title
        _paint_pin(button,next)

func _paint_pin(button: Button,selected: bool) -> void:
    var color: Color=(Color("62b7ff") if _dark else Color("086cea")) if selected else (Color("bbc4d0") if _dark else Color("6d7283"))
    for state in ["icon_normal_color","icon_focus_color","icon_hover_color","icon_pressed_color"]: button.add_theme_color_override(state,color)

func _rebuild() -> void:
    pinned.clear();_rows.clear();stop_scrolling()
    for child in results.get_children():
        results.remove_child(child);child.queue_free()
    var query:=search.text.strip_edges().to_lower()
    var filtered:=_ordered
    if _entries.size()>PAGE_SIZE and not query.is_empty():
        filtered=_ordered.filter(func(record):return query in record.filter)
    _page_count=maxi(1,ceili(float(filtered.size())/PAGE_SIZE))
    _page=clampi(_page,0,_page_count-1)
    page_number.text="%d  /  %d"%[_page+1,_page_count]
    previous_page.disabled=_page==0
    next_page.disabled=_page==_page_count-1
    var show_paging:=_page_count>1
    if _bounds.has_area():_layout()
    else:page_bar.visible=show_paging
    for record in filtered.slice(_page*PAGE_SIZE,(_page+1)*PAGE_SIZE):
        var item:Dictionary=record.entry
        var row:=HBoxContainer.new()
        var button:=Button.new();button.alignment=HORIZONTAL_ALIGNMENT_LEFT
        button.size_flags_horizontal=SIZE_EXPAND_FILL;button.clip_text=true
        var key: String=item.key
        var title:String=record.title
        button.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
        button.text=title if item.launchable else title+" · "+Locale.text("不可用")
        button.accessibility_name=button.text
        button.disabled=not item.launchable
        button.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        button.pressed.connect(_activate.bind(key))
        var artwork:=TextureRect.new()
        artwork.texture=Icons.app(item.app_id,_dark) if item.kind=="builtin" else Icons.badge(key)
        if item.kind!="builtin":
            var initial:=Label.new()
            initial.name="Initial"
            initial.text=title.strip_edges().left(1).to_upper()
            initial.mouse_filter=MOUSE_FILTER_IGNORE
            initial.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
            initial.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
            initial.add_theme_color_override("font_color",Color.WHITE)
            artwork.add_child(initial)
            initial.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        artwork.texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        artwork.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        artwork.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        artwork.mouse_filter=MOUSE_FILTER_IGNORE
        button.add_child(artwork);row.add_child(button)
        var pin:=Button.new();pin.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        pin.pressed.connect(_pin.bind(key));row.add_child(pin)
        var keywords:String=record.filter
        results.add_child(row)
        _rows[key]={"row":row,"open":button,"pin":pin,"icon":artwork,"filter":keywords}
        if _artwork.has(key):set_artwork(key,_artwork[key])
    _style_rows()
    _sync_pins()
    if _entries.size()<=PAGE_SIZE:_filter(search.text)
    else:
        empty.visible=filtered.is_empty()
        scroll.scroll_vertical=0

func _box(color: Color,radius: float,inset: float=0) -> StyleBoxFlat:
    var box:=StyleBoxFlat.new()
    box.bg_color=color;box.set_corner_radius_all(roundi(radius*_dp))
    box.set_content_margin_all(0);box.content_margin_left=inset*_dp;box.content_margin_right=inset*_dp
    return box

func _style_rows() -> void:
    var foreground:=Color.WHITE if _dark else Color("151622")
    var dim:=Color(1,1,1,.11) if _dark else Color(1,1,1,.45)
    var row_states: Dictionary={"normal":dim,"hover":Color(1,1,1,.21 if _dark else .66),"pressed":Color(.42,.64,1,.27),"disabled":Color(dim,.12),"focus":Color(.25,.54,1,.18)}
    var ink:=Color("64baff") if _dark else Color("005ddc")
    for spec in [[back,"back"],[previous_page,"back"],[next_page,"next"],[reload_button,"check" if _checked else "refresh"]]:
        var action:Button=spec[0]
        action.icon=Icons.symbol(spec[1],roundi(21*_dp));action.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        for state in row_states:action.add_theme_stylebox_override(state,_box(row_states[state],Tokens.ROW_RADIUS))
        for key in ["icon_normal_color","icon_focus_color","icon_hover_color"]:action.add_theme_color_override(key,ink)
    page_number.add_theme_font_size_override("font_size",roundi(15*_dp))
    for action in [next_page,previous_page]:
        action.custom_minimum_size=Vector2(58,44)*_dp
    results.add_theme_constant_override("separation",roundi(3*_dp))
    for key in _rows:
        var item: Dictionary=_rows[key]
        if key.begins_with("builtin:"):item.icon.texture=Icons.app(key.get_slice(":",1),_dark)
        item.row.add_theme_constant_override("separation",0)
        item.row.custom_minimum_size.y=roundi(62*_dp)
        item.pin.custom_minimum_size=Vector2(54,50)*_dp
        item.icon.size=Vector2.ONE*roundi(39*_dp);item.icon.position=Vector2(14,11)*_dp
        item.open.add_theme_font_size_override("font_size",roundi(17*_dp))
        item.open.add_theme_color_override("font_color",foreground)
        item.open.add_theme_color_override("font_hover_color",foreground)
        for state in row_states:
            var left:=_box(row_states[state],Tokens.ROW_RADIUS,10);left.content_margin_left=66*_dp
            left.corner_radius_top_right=0;left.corner_radius_bottom_right=0
            var right:=_box(row_states[state],Tokens.ROW_RADIUS);right.corner_radius_bottom_left=0;right.corner_radius_top_left=0
            item.open.add_theme_stylebox_override(state,left);item.pin.add_theme_stylebox_override(state,right)
        if pinned.has(key):
            item.pin.icon=Icons.symbol("pinned" if pinned[key] else "pin",roundi(21*_dp))
            _paint_pin(item.pin,pinned[key])

func configure(area: Rect2,safe: Rect2,dp: float,prefs: Dictionary) -> void:
    if not area.has_area() or not safe.has_area(): return
    _bounds=area;_safe=safe;_dp=dp;_dark=bool(prefs.dark);_reduced=prefs.reduce_transparency
    var signature:=[dp,_dark,_reduced,prefs.reduce_motion,prefs.keyboard_mode,TranslationServer.get_locale()]
    if signature!=_settings_signature:
        _settings_signature=signature
        edit_bar.style(dp,prefs,Tokens.ROW_RADIUS)
        for button in commands.values(): Bar.update_button(button,dp)
        var panel:=_box(Color.TRANSPARENT,Tokens.PANEL_RADIUS)
        panel.shadow_size=roundi(dp*11);panel.shadow_color=Color(0,0,.09,.20);panel.shadow_offset=Vector2(0,4)*dp
        library.add_theme_stylebox_override("panel",panel)
        Acrylic.configure(library,_dark,_reduced,Tokens.PANEL_RADIUS,dp)
        search.virtual_keyboard_enabled=prefs.keyboard_mode=="system"
        search.right_icon=null
        search.add_theme_font_size_override("font_size",roundi(17*dp))
        search.add_theme_stylebox_override("normal",_box(Color(1,1,1,.13) if _dark else Color(1,1,1,.7),Tokens.ROW_RADIUS,17))
        var focused:=_box(Color(.07,.09,.14,.88) if _dark else Color.WHITE,Tokens.ROW_RADIUS,17)
        focused.set_border_width_all(maxi(1,roundi(dp)));focused.border_color=Color(.1,.5,1,.6)
        search.add_theme_stylebox_override("focus",focused)
        heading.add_theme_font_size_override("font_size",roundi(29*dp))
        empty.add_theme_font_size_override("font_size",roundi(16*dp))
        _style_rows()
    _layout()

func _layout() -> void:
    var dp:=_dp
    var inset:=minf(12*dp,_safe.size.x*.03)
    library.size=Vector2(minf(_safe.size.x-2*inset,640*dp),maxf(1.0,_bounds.size.y-10*dp))
    var unit:=minf(dp,minf(library.size.x/277.0,library.size.y/202.0))
    back.position=Vector2(14,14)*unit;back.size=Vector2(44,44)*unit
    heading.position=Vector2(72,14)*unit;heading.size=Vector2(library.size.x-92*unit,44*unit)
    heading.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    search.position=Vector2(16,72)*unit;search.size=Vector2(library.size.x-32*unit,47*unit)
    scroll.position=Vector2(16,132)*unit
    scroll.size=Vector2(library.size.x-32*unit,maxf(1,library.size.y-148*unit))
    # A vertical gesture asks for Search. Give the first row to the
    # filter immediately and keep every visible result stationary on IME
    # dismissal. The horizontal library retains its browsing heading.
    var short:=library.size.y<201*dp
    var compact:=short or _vertical
    heading.visible=not compact
    reload_button.visible=_can_reload and not short and (not compact or library.size.x>=320*dp)
    if reload_button.visible:
        heading.size.x=maxf(1,heading.size.x-48*unit)
        reload_button.size=Vector2.ONE*44*unit
        reload_button.position=Vector2(library.size.x-58*unit,14*unit)
    if compact:
        var y:=5.0 if short else 12.0
        var edge:=10.0 if short else 12.0
        var right:=edge+(50.0 if reload_button.visible else 0.0)
        back.position=Vector2(edge,y)*dp;back.size=Vector2(44,44)*dp
        search.position=Vector2(edge+50,y)*dp
        search.size=Vector2(maxf(1.0,library.size.x-(edge+50+right)*dp),44*dp)
        reload_button.position=Vector2(library.size.x-(edge+44)*dp,y*dp)
        scroll.position=Vector2(edge,y+(49.0 if short else 54.0))*dp
        scroll.size=Vector2(library.size.x-2*edge*dp,maxf(1.0,library.size.y-scroll.position.y-(4.0 if short else 10.0)*dp))
    page_bar.visible=_page_count>1 and scroll.size.y>=114*dp
    if page_bar.visible:
        scroll.size.y-=52*dp
        page_bar.position=Vector2(scroll.position.x,scroll.position.y+scroll.size.y+6*dp)
        page_bar.size=Vector2(scroll.size.x,44*dp)
    empty.position=scroll.position;empty.size=scroll.size;empty.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    # Borrow the status row while editing. Never cover drop targets or
    # move the grid underneath the contact that selected a tile.
    var bar_width:=minf(_safe.size.x-2*inset,460*dp)
    var button_size:=minf(44*dp,_bounds.position.y-_safe.position.y)
    edit_bar.size=Vector2(bar_width,button_size)
    edit_bar.position=Vector2(roundf(_safe.get_center().x-bar_width*.5),_safe.position.y)
    var narrow:=bar_width<310*dp
    for i in 3:
        var button: Button=commands[["size","unpin","finish"][i]]
        button.position=Vector2(bar_width*i/3.0,0)
        button.size=Vector2(bar_width/3.0,button_size)
        button.text="" if narrow else button.accessibility_name
        button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER if narrow else HORIZONTAL_ALIGNMENT_LEFT
        for state in ["normal","hover","pressed","focus","disabled","hover_pressed"]:
            button.get_theme_stylebox(state).content_margin_left=0 if narrow else 9*dp
    _position_panel()

func present(progress: float,editing: bool,selection: String,settled: bool,vertical:bool=false) -> void:
    var switching:=_vertical!=vertical
    _progress=clampf(progress,0,1);_vertical=vertical
    _ready_for_input=settled and _progress>=.999
    library.visible=_progress>.001
    if switching and _bounds.has_area():_layout()
    else:_position_panel()
    edit_bar.visible=editing
    commands.finish.visible=editing
    for key in ["size","unpin"]: commands[key].disabled=selection.is_empty()
    if not _ready_for_input:
        stop_scrolling()
        if search.has_focus(): search.release_focus()

func _position_panel() -> void:
    var origin:=Vector2(_safe.get_center().x-library.size.x*.5,_bounds.position.y+5*_dp)
    var travel:=Vector2(0,_safe.end.y-origin.y) if _vertical else Vector2(size.x,0)
    library.position=(origin+(1.0-_progress)*travel).round()

func regions() -> Array[Dictionary]:
    var hits: Array[Dictionary]=[]
    if not is_visible_in_tree(): return hits
    if _ready_for_input:
        hits.append({"id":"library","role":"gui","rect":library.get_global_rect(),"z_order":10000})
        hits.append({"id":"library_search","role":"gui","rect":search.get_global_rect(),"z_order":10001})
    elif edit_bar.visible:
        hits.append({"id":"edit_actions","role":"gui","rect":edit_bar.get_global_rect(),"z_order":10000})
    return hits

func illuminate(light: float) -> void:
    if edit_bar.visible: edit_bar.set_sweep((light-.5)*1.35+.34)

func stop_scrolling() -> void:
    _scroll_velocity=0.0
    set_process(false)

func scroll_by(dy: float,dt_ms: int,initial: bool) -> void:
    if not _ready_for_input: return
    if initial:
        _scroll_value=scroll.scroll_vertical;stop_scrolling()
    _scroll_value=clampf(_scroll_value-dy,0,maxf(0,results.size.y-scroll.size.y))
    scroll.scroll_vertical=roundi(_scroll_value)
    if dt_ms>0: _scroll_velocity=lerpf(_scroll_velocity,clampf(-dy*1000.0/dt_ms,-3200*_dp,3200*_dp),.62)

func finish_scroll(animate: bool) -> void:
    set_process(animate and _ready_for_input and absf(_scroll_velocity)>12*_dp)

func _process(delta: float) -> void:
    var factor:=exp(-8*delta)
    var end:=maxf(0,results.size.y-scroll.size.y)
    _scroll_value=clampf(_scroll_value+_scroll_velocity*(1.0-factor)/8,0,end)
    scroll.scroll_vertical=roundi(_scroll_value)
    _scroll_velocity*=factor
    if _scroll_value<=0 or _scroll_value>=end or absf(_scroll_velocity)<8*_dp: stop_scrolling()

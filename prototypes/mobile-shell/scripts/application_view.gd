# SPDX-License-Identifier: GPL-3.0-only
extends PanelContainer
## Functional built-in apps; external surfaces are an injected Host capability.
const Tokens=preload("res://scripts/start_visual_tokens.gd")
const Store=preload("res://scripts/storage/mobile_store.gd")
const Recovery=preload("res://scripts/storage/storage_recovery.gd")
const ExternalSurface=preload("res://scripts/platform/external_application_surface.gd")
const ExternalText=preload("res://scripts/platform/external_text_proxy.gd")
const ChatContract=preload("res://scripts/shared/chat_contract.gd")
const HomeTileDefaults=preload("res://scripts/home_tile_defaults.gd")
const TerminalView=preload("res://scripts/terminal/terminal_view.gd")
const TerminalStyle=preload("res://scripts/terminal_mobile_adapter.gd")
const Acrylic=preload("res://scripts/ui_acrylic.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const GuiMetrics=preload("res://scripts/gui_metrics.gd")
const TouchRouter=preload("res://scripts/touch_router.gd")
const HANDSET={
    "contacts":preload("res://scripts/handset/contacts.gd"),
    "phone":preload("res://scripts/handset/phone.gd"),
    "messages":preload("res://scripts/handset/messages.gd"),
    "weather":preload("res://scripts/handset/weather.gd"),
    "camera":preload("res://scripts/handset/camera.gd")}
signal pick_wallpaper_photo
signal close_requested(id: int)
signal fullscreen_requested(id: int)
signal desktop_exit_requested
signal lock_requested(action:String)
signal resize_requested(id: int,factor: float)
signal new_instance_requested(id: int)
signal resume_requested(id: int)
signal system_data_requested(id: int,operation: String,payload: Dictionary)
signal preference_changed(key: String,value)
signal chat_submitted(text: String)
signal recovery_requested(key: String)
signal document_saved(path: String,prior_fingerprint: String,content_hash: String,new_fingerprint: String)
signal native_field_retiring
signal application_cleanup_requested(target: RefCounted)
signal application_cleanup_dismiss_requested(target: RefCounted)
var tile_activity:=preload("res://scripts/platform/tile_activity.gd").new()
var window_id:=-1
var app_id:=""
var application_kind:="builtin"
var external_surface: Control
var external_placeholder: Label
var external_retry: Button
var linux_live_status: Label
var external_visible:=false
var external_focused:=false
var title_bar: HBoxContainer
var title_caption: Label
var title_expand_button: Button
var title_close_button: Button
var title_size_down: Button
var title_size_up: Button
var title_new_instance: Button
var editor: TextEdit
var transcript: RichTextLabel
var compose: LineEdit
var terminal_view: Control
var terminal_input_guard: Callable
var send_button: Button
var save_error: Error=OK
var dirty:=false
var draft_dirty:=false
var save_delay:=0.0
var draft_delay:=0.0
var body: VBoxContainer
var app_heading: Label
var content_margin: MarginContainer
var compact_editing:=false
var tiling_mode:=false
var short_reading:=false
var status: Label
var chat_status: Label
var chat_content: Control
var chat_status_index:=-1
var chat_normal_separation:=12
var note_path:="user://notes.txt"
var draft_path:="user://chat-draft.txt"
var note_fingerprint:=Store.MISSING
var draft_fingerprint:=Store.MISSING
var note_content_hash:=""
var draft_content_hash:=""
var note_load_failed:=false
var draft_load_failed:=false
var note_recovery_fingerprint:=""
var draft_recovery_fingerprint:=""
var draft_save_error: Error=OK
var recovery_provider: Callable
var recovery_list: VBoxContainer
var application_cleanup_provider: Callable
var application_cleanup_list: VBoxContainer
var application_cleanup_section: VBoxContainer
var preferences: Dictionary={}
var screen_power_provider: Callable
var lock_provider:Callable
var lock_actions:Dictionary={}
var lock_description:Label
var screen_idle_choice: OptionButton
var screen_power_status: Label
var screen_power_heading: Label
var screen_idle_heading: Label
var screen_power_hint: Label
var glass_transparency_slider: HSlider
var glass_blur_slider: HSlider
var glass_transparency_value: Label
var glass_blur_value: Label
var glass_tint_button: ColorPickerButton
var glass_tint_reset: Button
var glass_tint_value: Label
var glass_tint_status: Label
var popup_area_provider: Callable
var _glass_tint_popup_epoch:=0
const DEFAULT_GLASS_TINT:="#ffffff"
var text_session: RefCounted
var input_method: RefCounted
var local_composition_busy: Callable
var chat_session: RefCounted
var application_host: RefCounted
var application_registry: RefCounted
var linux_catalogue_status: Dictionary={}
var host_status: Label
var system_data_status: Label
var system_file_select: Button
var system_file_open: Button
var system_copy: Button
var system_paste: Button
var system_transfer_row: HBoxContainer
var system_data_state: Dictionary={}
var selected_system_grant: Dictionary={}
var system_file_request_id:=0
var system_file_request_epoch:=""
var document_browser:Control
var local_files_list: ItemList
var local_files_scroll: ScrollContainer
var local_files_touch_selection:=PackedStringArray()
var local_files_touch_captured:=false
var local_files_hint: Label
var local_files_refresh_queued:=false
var local_files_scan: DirAccess
var local_files_scan_epoch:=0
var local_files_scan_count:=0
var local_files_scan_names:=PackedStringArray()
const LOCAL_FILES_SCAN_CHUNK:=64
const LOCAL_FILES_SCAN_LIMIT:=4096
const LOCAL_FILES_DISPLAY_LIMIT:=512
var pending_request:=-1
var pending_text:=""
var draft_revision:=0
var pending_revision:=-1
var pending_generation:=-1
var observed_provider_generation:=-1
var last_queued_request:=-1
var last_queued_message:=""
var chat_lines: Array[String]=[]
var gui_scale:=1.0
var utility: Control
var settings_nav: Control
var phone_settings:=false
var setting_switches: Dictionary={}
var setting_size_controls: Dictionary={}
var tile_choices:Callable
var _size_marks:Dictionary={}
var _size_labels:Dictionary={}
var setting_options: Dictionary={}
signal timer_elapsed(window: int)

func _minimum(control: Control,value: Vector2) -> void:
    GuiMetrics.minimum(control,value,gui_scale)

func _constant(control: Control,key: String,value: int) -> void:
    GuiMetrics.constant(control,key,value,gui_scale)

func set_gui_scale(value: float) -> void:
    var next:=GuiMetrics.density(value)
    gui_scale=next
    GuiMetrics.apply_tracked(self,gui_scale)
    if is_instance_valid(terminal_view) and terminal_view.has_method("set_gui_scale"):
        terminal_view.set_gui_scale(gui_scale)
        TerminalStyle.set_backdrop_scale(self,gui_scale,bool(preferences.get("reduce_transparency",false)))
    if is_instance_valid(content_margin): _set_vertical_content_margins()
    if _node_live(transcript): _update_chat_minimum()
    if _node_live(chat_status): _layout_chat_caption()
    if _node_live(body): configure_material()

# The embedded component asks for its palette both while constructing the
# controls and while resolving density. Never share a mutable Theme between views.
var _terminal_palette:Theme
var _terminal_palette_key:Array=[]
func _terminal_theme(scale_value: float) -> Theme:
    var opaque:=bool(preferences.get("reduce_transparency",false))
    var key:=[scale_value,opaque]
    if _terminal_palette_key!=key:
        _terminal_palette=TerminalStyle.theme(scale_value,opaque)
        _terminal_palette_key=key
    return _terminal_palette

func _style_title_commands(dark:bool) -> void:
    var ink:=Color.WHITE if dark else Color.BLACK
    for control in [title_expand_button,title_close_button,title_size_up,title_size_down,title_new_instance]:
        if not _node_live(control):continue
        control.text=""
        control.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        var primary:bool=control in [title_close_button,title_expand_button]
        if primary:
            control.icon=Icons.window_command("close" if control==title_close_button else "expand",roundi(20*gui_scale))
        else:
            var symbol:="minus" if control==title_size_down else ("add" if control==title_size_up else "workspace")
            control.icon=Icons.symbol(symbol,roundi(19*gui_scale))
        for key in ["icon_normal_color","icon_hover_color","icon_focus_color","icon_hover_pressed_color","icon_pressed_color"]:
            control.add_theme_color_override(key,Color(ink,.76 if key=="icon_normal_color" else .95))
        for state in ["normal","hover","pressed","hover_pressed","focus"]:
            var shape:=StyleBoxFlat.new()
            shape.set_content_margin_all(0.0)
            shape.set_corner_radius_all(roundi(Tokens.CONTROL_RADIUS*gui_scale))
            shape.bg_color=Color.TRANSPARENT if state in ["normal","focus"] else Color(ink,.16 if "pressed" in state else .085)
            if state=="focus":
                shape.border_color=Color(ink,.62)
                shape.set_border_width_all(maxi(1,roundi(2*gui_scale)))
            control.add_theme_stylebox_override(state,shape)

func configure_material(refresh_body:=true) -> void:
    if refresh_body:
        if _node_live(settings_nav): settings_nav.sync(gui_scale,preferences)
        if _node_live(document_browser):document_browser.configure(gui_scale,preferences)
        if _node_live(utility): utility.configure(gui_scale,preferences)
    var dark: bool=preferences.get("dark",false) or app_id=="terminal"
    var shape:=StyleBoxFlat.new()
    shape.set_content_margin_all(0)
    shape.bg_color=Color.TRANSPARENT
    clip_contents=not tiling_mode
    if tiling_mode:
        _style_title_commands(dark)
        shape.set_corner_radius_all(roundi(Tokens.WINDOW_RADIUS*gui_scale))
        shape.border_color=Color(1,1,1,.30);shape.set_border_width_all(maxi(1,roundi(gui_scale)))
        shape.shadow_color=Color(.018,.018,.11,.25);shape.shadow_size=roundi(16*gui_scale);shape.shadow_offset=Vector2(0,6)*gui_scale
    add_theme_stylebox_override("panel",shape)
    if _node_live(title_caption):
        var inset:=StyleBoxEmpty.new();inset.content_margin_left=roundf(15*gui_scale)
        title_caption.add_theme_stylebox_override("normal",inset)
        title_caption.add_theme_font_override("font",Tokens.emphasis_font())
    Acrylic.configure(self,dark,bool(preferences.get("reduce_transparency",false)),Tokens.WINDOW_RADIUS if tiling_mode else 0,gui_scale)

func configure(record: Dictionary, prefs: Dictionary) -> void:
    var settings_changed:=_prepared and app_id=="settings" and preferences!=prefs
    window_id=record.id;app_id=record.app;application_kind=record.get("kind","builtin");preferences=prefs
    if not _prepared:
        _build_controls(record.title)
        if application_kind=="builtin" and app_id in HANDSET:utility.activate()
        return
    _prepared=false
    title_caption.text=record.title
    title_caption.tooltip_text=record.title
    app_heading.text=record.title
    # This is the first point with an owner. Resolve live data and callbacks
    # here, including the date in case the phone crossed midnight.
    match app_id:
        "notes":_load_note()
        "chat":_bind_chat()
        "settings":
            if settings_changed:sync_settings(preferences)
            _activate_settings()
        "terminal":
            terminal_view.input_guard=terminal_input_guard
            terminal_view.composition_busy=local_composition_busy
        "calendar":utility.reset_today()
        "clock":utility.today()
    if app_id in HANDSET:utility.activate()
    process_mode=Node.PROCESS_MODE_INHERIT

# A one-use layout has no window id, document, input lease or live provider.
# A closed app is never put back here. Only purely local widget trees qualify.
const FIRST_LAYOUTS:=["settings","notes","chat","calculator","clock","calendar","converter","terminal","files","photos","performance",
    "weather","phone","contacts","messages","camera"]
var _prepared:=false
func prepare_phone_layout(key:String,prefs:Dictionary) -> void:
    assert(key in FIRST_LAYOUTS and not is_instance_valid(body) and window_id==-1)
    hide()
    process_mode=Node.PROCESS_MODE_DISABLED
    _prepared=true
    phone_settings=true
    app_id=key
    # The shell edits its dictionary in place. Compare the prepared menu to
    # its actual snapshot, including changes made through the quick panel.
    preferences=prefs.duplicate(true) if key=="settings" else prefs
    _build_controls("")
    if key=="calculator":utility.prepare_keycaps()
    set_tiling(false)

func _build_controls(caption_text:String) -> void:
    mouse_filter=Control.MOUSE_FILTER_STOP
    clip_contents=true
    theme_type_variation="StartApplicationPanel"
    if phone_settings and app_id=="settings":set_meta("phone_graphite",true)
    Acrylic.install(self,bool(preferences.get("dark",false)),bool(preferences.get("reduce_transparency",false)),0,gui_scale)
    body=VBoxContainer.new();body.clip_contents=true;_constant(body,"separation",0);add_child(body)
    title_bar=HBoxContainer.new();_constant(title_bar,"separation",0);_minimum(title_bar,Vector2(0,48));body.add_child(title_bar)
    var caption:=Label.new();caption.text=caption_text;caption.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    title_caption=caption
    # The empty vertical space belongs to the drag handle as well. Keep
    # its horizontal limits separate from the four command buttons.
    caption.size_flags_vertical=Control.SIZE_FILL
    caption.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    caption.clip_text=true;caption.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS;caption.tooltip_text=caption_text
    _constant(caption,"outline_size",0)
    title_bar.add_child(caption)
    title_size_down=Button.new();title_size_up=Button.new()
    for item in [title_size_down,title_size_up]:
        item.theme_type_variation="StartWindowCommand"
        _minimum(item,Vector2(44,44));title_bar.add_child(item)
    title_size_down.text="−";title_size_down.tooltip_text="缩小平铺窗口";title_size_down.accessibility_name="缩小平铺窗口"
    title_size_up.text="+";title_size_up.tooltip_text="放大平铺窗口";title_size_up.accessibility_name="放大平铺窗口"
    title_size_down.pressed.connect(func():
        if _node_live(self) and tiling_mode: resize_requested.emit(window_id,.85))
    title_size_up.pressed.connect(func():
        if _node_live(self) and tiling_mode: resize_requested.emit(window_id,1.15))
    var expand:=Button.new();expand.name="ExpandButton";expand.text="";expand.tooltip_text="全屏"
    title_expand_button=expand
    expand.theme_type_variation="StartWindowRestore"
    expand.accessibility_name="全屏窗口"
    _minimum(expand,Vector2(44,44));title_bar.add_child(expand)
    expand.pressed.connect(func():
        if _node_live(expand) and _node_live(self): fullscreen_requested.emit(window_id))
    var close:=Button.new();close.name="CloseButton";close.text="";close.tooltip_text="关闭"
    title_close_button=close
    close.theme_type_variation="StartWindowClose"
    close.accessibility_name="关闭窗口"
    _minimum(close,Vector2(44,44));title_bar.add_child(close)
    close.pressed.connect(func():
        if _node_live(close) and _node_live(self): close_requested.emit(window_id))
    var margin:=MarginContainer.new();margin.size_flags_vertical=Control.SIZE_EXPAND_FILL
    content_margin=margin
    for side in ["left","right","top","bottom"]: _constant(margin,"margin_"+side,18)
    body.add_child(margin)
    var content:=VBoxContainer.new();_constant(content,"separation",12)
    if app_id in ["settings","browser","clock","calendar","converter"]:
        var scroll:=ScrollContainer.new();scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
        margin.add_child(scroll);content.size_flags_horizontal=Control.SIZE_EXPAND_FILL;scroll.add_child(content)
    else: margin.add_child(content)
    var heading:=Label.new();heading.text=caption_text;heading.theme_type_variation="StartTitle"
    app_heading=heading
    content.add_child(heading)
    if application_kind=="external":
        var another:=Button.new();another.text="⊕";another.tooltip_text="打开新的应用窗口";another.accessibility_name="打开新的应用窗口";_minimum(another,Vector2(44,44))
        title_new_instance=another
        another.theme_type_variation="StartWindowCommand"
        title_bar.add_child(another);title_bar.move_child(another,1)
        another.pressed.connect(func():
            if _node_live(self): new_instance_requested.emit(window_id))
        heading.visible=false
        for side in ["left","right","top","bottom"]: _constant(margin,"margin_"+side,0)
        _constant(content,"separation",0)
        external_surface=ExternalSurface.new();external_surface.name="ApplicationSurface"
        external_surface.size_flags_horizontal=Control.SIZE_EXPAND_FILL;external_surface.size_flags_vertical=Control.SIZE_EXPAND_FILL
        content.add_child(external_surface)
        external_placeholder=Label.new();external_placeholder.text="应用服务尚未连接\n轻触主页方块重新打开"
        external_placeholder.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;external_placeholder.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        external_placeholder.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;external_placeholder.mouse_filter=Control.MOUSE_FILTER_IGNORE
        var center:=CenterContainer.new()
        center.mouse_filter=Control.MOUSE_FILTER_IGNORE
        external_surface.add_child(center)
        center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        var message:=VBoxContainer.new()
        message.mouse_filter=Control.MOUSE_FILTER_IGNORE
        center.add_child(message)
        _constant(message,"separation",16)
        message.add_child(external_placeholder)
        external_retry=Button.new()
        external_retry.name="ResumeWindow"
        external_retry.text="继续使用"
        external_retry.visible=false
        external_retry.size_flags_horizontal=Control.SIZE_SHRINK_CENTER
        _minimum(external_retry,Vector2(148,48))
        external_retry.pressed.connect(func():
            if _node_live(self): resume_requested.emit(window_id))
        message.add_child(external_retry)
        external_surface.resized.connect(_sync_external_surface)
        if application_host!=null and application_host.backend!=null and application_host.backend.has_method("accepts_text"):
            compose=ExternalText.new()
            compose.surface=external_surface
            external_surface.add_child(compose)
            compose.tree_exiting.connect(_native_field_exiting)
        return
    match app_id:
        "notes": _build_notes(content)
        "chat": _build_chat(content)
        "settings": _build_settings(content)
        "files": _build_files(content)
        "contacts","phone","messages","weather","camera":
            utility=HANDSET[app_id].new()
            if app_id=="weather":utility.tile_requested.connect(publish_tile)
            utility.configure(gui_scale,preferences)
            content.add_child(utility)
        "clock","calculator","photos","calendar","converter","performance":
            match app_id:
                "calendar":utility=preload("res://scripts/calendar_app.gd").new()
                "converter":utility=preload("res://scripts/converter_app.gd").new()
                "performance":utility=preload("res://scripts/performance_app.gd").new()
                "clock":
                    utility=preload("res://scripts/clock_app.gd").new()
                    utility.elapsed.connect(func():
                        if _node_live(utility): timer_elapsed.emit(window_id))
                "calculator": utility=preload("res://scripts/calculator.gd").new()
                "photos":
                    utility=preload("res://scripts/photo_app.gd").new()
                    utility.picking.connect(func(active:bool):
                        if _node_live(app_heading):app_heading.visible=not active and not tiling_mode and not compact_editing and not short_reading)
                    utility.wallpaper_requested.connect(func(key): _emit_preference(utility,"wallpaper",key))
            utility.configure(gui_scale,preferences)
            content.add_child(utility)
        "terminal":
            TerminalStyle.install_backdrop(self,gui_scale,bool(preferences.get("reduce_transparency",false)))
            TerminalStyle.set_backdrop_scale(self,gui_scale,bool(preferences.get("reduce_transparency",false)))
            title_caption.add_theme_color_override("font_color",TerminalStyle.INK)
            # The terminal keeps a dark surface even on a light desktop.
            # Resize actions use white SVG masks, so tint the icon in every state.
            for command in [title_size_down,title_size_up]:
                for state in ["normal","hover","focus","pressed","hover_pressed"]:
                    command.add_theme_color_override("icon_"+state+"_color",TerminalStyle.INK)
            heading.visible=false
            _constant(content,"separation",0)
            for side in ["left","right","top","bottom"]: _constant(margin,"margin_"+side,0)
            terminal_view=TerminalView.new();terminal_view.name="Terminal"
            terminal_view.input_guard=terminal_input_guard
            terminal_view.composition_busy=local_composition_busy
            terminal_view.host_theme_factory=Callable(self,"_terminal_theme")
            terminal_view.host_soft_key_guard=TerminalStyle.soft_key_allowed
            if terminal_view.has_method("set_gui_scale"): terminal_view.set_gui_scale(gui_scale)
            content.add_child(terminal_view)
            compose=terminal_view.input_field
            compose.tree_exiting.connect(_native_field_exiting)
        _:
            _label("等待连接电脑",content)
            _label("连接应用服务后，终端与浏览器会在这里打开。当前尚未连接。",content)

func _read_text(path: String, maximum: int) -> Dictionary:
    return Store.read_text(path,maximum)

func _build_notes(content: Control) -> void:
    var transfer:=HBoxContainer.new();content.add_child(transfer)
    system_transfer_row=transfer
    var select_all:=Button.new()
    select_all.text="全选"
    select_all.name="SelectAll"
    select_all.focus_mode=Control.FOCUS_NONE
    _minimum(select_all,Vector2(64,44))
    transfer.add_child(select_all)
    select_all.pressed.connect(func():
        if _node_live(editor) and not editor.has_ime_text():
            editor.grab_focus()
            editor.select_all())
    system_copy=Button.new();system_copy.text="复制";_minimum(system_copy,Vector2(64,44));transfer.add_child(system_copy)
    system_paste=Button.new();system_paste.text="粘贴";_minimum(system_paste,Vector2(64,44));transfer.add_child(system_paste)
    for command in [select_all,system_copy,system_paste]:command.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    # These are editing actions, like the on-screen keyboard: touch-down must
    # retain the native field's focus, selection and keyboard geometry until
    # release. Native keyboard copy/paste remains available independently.
    system_copy.focus_mode=Control.FOCUS_NONE;system_copy.accessibility_name="复制选中文本"
    system_paste.focus_mode=Control.FOCUS_NONE;system_paste.accessibility_name="粘贴文本"
    system_copy.pressed.connect(func():
        if _node_live(self): system_data_requested.emit(window_id,"clipboard_write",{}))
    system_paste.pressed.connect(func():
        if _node_live(self): system_data_requested.emit(window_id,"clipboard_read",{}))
    editor=TextEdit.new();editor.placeholder_text="记下想法…"
    editor.size_flags_vertical=Control.SIZE_EXPAND_FILL
    editor.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
    content.add_child(editor)
    status=_label("笔记保存在此设备",content)
    status.theme_type_variation="StartCaption"
    if not _prepared:_load_note()

func _load_note() -> void:
    var loaded:=_read_text(note_path,65536);note_load_failed=not loaded.ok;note_fingerprint=loaded.fingerprint
    note_recovery_fingerprint=loaded.fingerprint if not loaded.fingerprint.is_empty() else Recovery.raw_fingerprint(note_path).fingerprint
    if loaded.ok: editor.text=loaded.text
    note_content_hash=editor.text.sha256_text()
    editor.tree_exiting.connect(_native_field_exiting)
    editor.text_changed.connect(func(): dirty=true;save_delay=.65)
    if note_load_failed:status.text="原笔记无法读取，原文件保留"
    update_system_data(system_data_state)

func _build_chat(content: Control) -> void:
    chat_content=content
    chat_normal_separation=12
    chat_status=_label("本机草稿 · 尚未联机",content)
    chat_status_index=chat_status.get_index()
    chat_status.theme_type_variation="StartCaption"
    transcript=RichTextLabel.new();transcript.size_flags_vertical=Control.SIZE_EXPAND_FILL
    transcript.bbcode_enabled=false;transcript.scroll_following=true;content.add_child(transcript)
    transcript.theme_changed.connect(_update_chat_minimum)
    title_caption.resized.connect(_layout_chat_caption)
    title_caption.theme_changed.connect(_layout_chat_caption)
    chat_status.theme_changed.connect(_layout_chat_caption)
    var row:=HBoxContainer.new();content.add_child(row)
    compose=LineEdit.new();compose.placeholder_text="输入消息";_minimum(compose,Vector2(0,48))
    compose.size_flags_horizontal=Control.SIZE_EXPAND_FILL;compose.max_length=160;row.add_child(compose)
    send_button=Button.new();send_button.text="发送";_minimum(send_button,Vector2(56,48))
    # Touching send retains native editor focus and its composition snapshot.
    send_button.focus_mode=Control.FOCUS_NONE;row.add_child(send_button)
    send_button.pressed.connect(func(): _send_chat(compose.text))
    if not _prepared:_bind_chat()

func _bind_chat() -> void:
    compose.tree_exiting.connect(_native_field_exiting)
    var draft:=_read_text(draft_path,640);draft_load_failed=not draft.ok;draft_fingerprint=draft.fingerprint
    draft_recovery_fingerprint=draft.fingerprint if not draft.fingerprint.is_empty() else Recovery.raw_fingerprint(draft_path).fingerprint
    if draft.ok: compose.text=draft.text
    draft_content_hash=compose.text.sha256_text()
    compose.text_changed.connect(_draft_edited)
    compose.text_submitted.connect(_send_chat)
    if chat_session!=null:
        chat_session.message_received.connect(_chat_message)
        chat_session.delivery_changed.connect(_chat_delivery)
        chat_session.changed.connect(_chat_changed)
        _chat_changed()
        for entry in chat_session.display_history(): _chat_message(entry)
    else: transcript.text="尚未连接。消息会保留在输入框。"
    _update_chat_minimum()

func _chat_line_height() -> float:
    var font:=transcript.get_theme_font("normal_font")
    return ceilf(font.get_height(transcript.get_theme_font_size("normal_font_size")))

func _update_chat_minimum() -> void:
    if not _node_live(transcript): return
    # Keep at least one genuine text line rather than a technically visible
    # but unreadable sliver. Compact editing deliberately hides this control.
    var height:=_chat_line_height()
    var style:=transcript.get_theme_stylebox("normal")
    if style!=null: height+=style.get_minimum_size().y
    transcript.custom_minimum_size.y=height

func _layout_chat_caption() -> void:
    if not _node_live(title_caption) or not _node_live(chat_status) or chat_status.get_parent()!=title_caption: return
    if compact_editing:
        title_caption.custom_minimum_size.y=0
        title_caption.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        return
    var title_height:=ceilf(title_caption.get_theme_font("font").get_height(title_caption.get_theme_font_size("font_size")))
    var state_height:=ceilf(chat_status.get_theme_font("font").get_height(chat_status.get_theme_font_size("font_size")))
    title_caption.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    title_caption.custom_minimum_size.y=title_height+3*gui_scale+state_height
    chat_status.position=Vector2(0,title_height+3*gui_scale)
    chat_status.size=Vector2(title_caption.size.x,state_height)
    chat_status.tooltip_text=chat_status.text

func _set_chat_status_parent() -> void:
    if not _node_live(chat_status) or not _node_live(title_caption) or not _node_live(chat_content): return
    var target: Control=title_caption if tiling_mode else chat_content
    if chat_status.get_parent()!=target:
        chat_status.reparent(target,false)
        chat_status.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
        if not tiling_mode:
            # Reparenting out of a clipped Label temporarily gives the status
            # a 1px minimum width. Supply the actual body width before restoring
            # wrapping, or a hidden compact status can retain a 200px height.
            chat_status.size.x=maxf(1,chat_content.size.x)
            target.move_child(chat_status,mini(chat_status_index,target.get_child_count()-1))
    chat_status.autowrap_mode=TextServer.AUTOWRAP_OFF if tiling_mode else TextServer.AUTOWRAP_WORD_SMART
    chat_status.clip_text=tiling_mode
    chat_status.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS if tiling_mode else TextServer.OVERRUN_NO_TRIMMING
    if tiling_mode: _layout_chat_caption()
    else:
        title_caption.custom_minimum_size.y=0
        title_caption.vertical_alignment=VERTICAL_ALIGNMENT_CENTER

func _set_vertical_content_margins() -> void:
    if application_kind=="external" or not is_instance_valid(content_margin): return
    if app_id=="terminal":
        for side in ["top","bottom"]: _constant(content_margin,"margin_"+side,0)
        return
    var inset:=8 if compact_editing or (phone_settings and app_id=="settings") else 18
    if app_id=="calculator" and short_reading: inset=5
    if app_id=="chat":
        inset=6 if compact_editing else ((0 if tiling_mode else 12) if short_reading else (15 if tiling_mode else 18))
    for side in ["top","bottom"]: _constant(content_margin,"margin_"+side,inset)

func set_short_reading(value: bool) -> void:
    if app_id not in ["chat","calculator"] or short_reading==value or not _node_live(self): return
    short_reading=value
    if _node_live(app_heading): app_heading.visible=not tiling_mode and not compact_editing and not value
    if _node_live(chat_content): _constant(chat_content,"separation",0 if value and tiling_mode else chat_normal_separation)
    _set_vertical_content_margins()

func chat_reading_minimum_height() -> float:
    if app_id!="chat" or not _node_live(compose) or not _node_live(transcript) or not _node_live(chat_status) or not _node_live(chat_content) or not _node_live(title_caption) or not _node_live(title_bar) or not _node_live(app_heading) or not _node_live(title_expand_button) or not _node_live(title_close_button): return 0
    # Measure the expanded layout even while compact controls are hidden;
    # deriving this from the current compact minimum would oscillate each frame.
    var height: float=compose.get_parent().get_combined_minimum_size().y+_chat_line_height()
    var gap:=chat_normal_separation*gui_scale
    if tiling_mode:
        var title_height:=ceilf(title_caption.get_theme_font("font").get_height(title_caption.get_theme_font_size("font_size")))
        var state_height:=ceilf(chat_status.get_theme_font("font").get_height(chat_status.get_theme_font_size("font_size")))
        # Resize commands are also real header children. Measure the current
        # controls rather than assuming an obsolete caption/blue/red triplet.
        var command_height:=0.0
        for child in title_bar.get_children():
            if child is Control and child!=title_caption and child.visible:
                command_height=maxf(command_height,child.get_combined_minimum_size().y)
        var header:=maxf(title_height+3*gui_scale+state_height,command_height)
        height+=header+30*gui_scale+gap
    else: height+=app_heading.get_combined_minimum_size().y+chat_status.get_combined_minimum_size().y+36*gui_scale+gap*3
    var panel:=get_theme_stylebox("panel")
    if panel!=null: height+=panel.get_minimum_size().y
    return height

func _settings_note(text: String,parent: Control) -> Label:
    var caption:=_label(text,parent)
    GuiMetrics.font_size(caption,"font_size",14,gui_scale)
    caption.self_modulate.a=.75
    return caption

func _build_about(page:Control) -> void:
    var brand:=HBoxContainer.new()
    GuiMetrics.constant(brand,"separation",15,gui_scale)
    page.add_child(brand)
    var glyph:=TextureRect.new()
    glyph.texture=Icons.symbol("library",roundi(41*gui_scale))
    glyph.stretch_mode=TextureRect.STRETCH_KEEP_CENTERED
    brand.add_child(glyph)
    var identity:=VBoxContainer.new()
    identity.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    brand.add_child(identity)
    var title:=_label("Plyra Mobile",identity)
    title.add_theme_font_override("font",Tokens.heading_font())
    GuiMetrics.font_size(title,"font_size",25,gui_scale)
    var build:=str(ProjectSettings.get_setting("application/config/version",""))
    _settings_note(build if not build.is_empty() else "开发预览",identity)
    var video:=RenderingServer.get_current_rendering_driver_name()
    var runtime:="%s  ·  %s\nGodot %s"%[OS.get_name(),Engine.get_architecture_name(),Engine.get_version_info().string]
    if not video.is_empty():runtime+="  ·  "+video.capitalize()
    for pair in [
        ["设计与开发","J-x-Z"],
        ["项目源码","github.com/J-x-Z/plyra-mobile"],
        ["运行环境",runtime],
        ["开发协助","GPT-6 Astra, GPT-6.2 Astra, GPT-6.3 Astra, Gemini"],
        ["开源许可","GPL-3.0-only"],
    ]:
        var group:=VBoxContainer.new()
        GuiMetrics.constant(group,"separation",3,gui_scale)
        page.add_child(group)
        _settings_note(pair[0],group)
        var line:=_label(pair[1],group)
        line.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
        GuiMetrics.font_size(line,"font_size",16,gui_scale)
    _settings_note("随附组件保留各自的许可。",page)

func _build_settings(content: Control) -> void:
    if phone_settings:
        app_heading.hide()
        for side in ["left","right"]:_constant(content_margin,"margin_"+side,11)
        settings_nav=preload("res://scripts/phone_settings.gd").new()
    else:settings_nav=preload("res://scripts/settings_navigation.gd").new()
    settings_nav.name="SettingsNavigation"
    # Build phone pages before mounting hundreds of themed children. This
    # avoids repeated theme propagation and layout invalidation during setup.
    if not phone_settings:content.add_child(settings_nav)
    settings_nav.setup(content.get_parent(),gui_scale,preferences)
    settings_nav.opened.connect(func(page: String):
        app_heading.visible=not phone_settings and page.is_empty() and not tiling_mode and not compact_editing and not short_reading
        if phone_settings and page=="tiles":_sync_size_controls(preferences)
        if page=="storage": refresh_recovery()
        if page=="apps": refresh_application_cleanup())
    if phone_settings:
        settings_nav.selected_setting.connect(func(control:Control,key:String,value:Variant):_emit_preference(control,key,value))
        _toggle(settings_nav._block(settings_nav.pages.sound),"点按音效","tap_sound",true)
    settings_nav.wallpaper_requested.connect(func(key: String): _emit_preference(settings_nav,"wallpaper",key))
    settings_nav.veil_requested.connect(func(n:int):_emit_preference(settings_nav.preview,"veil_qubits",n))
    settings_nav.photos_requested.connect(func():
        if _node_live(settings_nav) and settings_nav.is_visible_in_tree() and settings_nav.current in ["","wallpaper"]: pick_wallpaper_photo.emit())
    _build_appearance(settings_nav.pages.appearance)
    _build_tile_settings(settings_nav.pages.tiles)
    _build_input_settings(settings_nav.pages.input)
    _build_screen_power_settings(settings_nav.pages.power)
    _build_connection_settings(settings_nav.pages.apps)
    if is_inside_tree() and get_viewport()==get_tree().root and OS.get_name() in ["Linux","macOS"]:
        _build_desktop_exit()
    _build_storage_settings(settings_nav.pages.storage)
    _build_about(settings_nav.pages.about)
    if phone_settings:settings_nav.finish_pages()
    settings_nav.sync(gui_scale,preferences)
    if phone_settings:content.add_child(settings_nav)
    _sync_setting_values(preferences)
    if not _prepared:_activate_settings()

func _activate_settings() -> void:
    # These mirrors check ancestry and require the live window providers.
    _bind_connection_settings()
    sync_glass_controls(preferences)
    sync_screen_power_controls(preferences)

func _build_appearance(content: Control) -> void:
    if phone_settings:
        var motion:Control=settings_nav._details_root
        _toggle(motion,"减少动效","reduce_motion",false)
        settings_nav._line(motion)
        _toggle(motion,"减少透明度","reduce_transparency",false)
        content=settings_nav.pages.glass
    else:
        _toggle(content,"深色模式","dark",false)
        _toggle(content,"减少动效","reduce_motion",false)
        _toggle(content,"减少透明度","reduce_transparency",false)
        _label("界面大小",content)
        var display_size:=OptionButton.new()
        display_size.name="DisplaySize";setting_options.display_size=display_size
        for percent in GuiMetrics.DISPLAY_SIZES:
            display_size.add_item("%d%%"%percent,percent)
        _minimum(display_size,Vector2(0,48))
        content.add_child(display_size)
        display_size.item_selected.connect(func(index):_emit_preference(display_size,"display_size",display_size.get_item_id(index)))
    _label("玻璃品质",content)
    var quality:=OptionButton.new();quality.add_item("精细");quality.add_item("轻量")
    quality.name="GlassQuality";setting_options.quality=quality
    _minimum(quality,Vector2(0,48));content.add_child(quality)
    quality.item_selected.connect(func(index): _emit_preference(quality,"quality","low" if index==1 else "high"))
    _build_glass_slider(content,"透明度","glass_transparency")
    _build_glass_slider(content,"模糊度","glass_blur")
    _build_glass_tint(content)
    _settings_note("轻量模式会关闭背景模糊。减少透明度时保留滑块数值。",content)

func _build_tile_settings(content: Control) -> void:
    _settings_note("长按磁贴拖动排序。前往所有应用可重新固定已移除的磁贴。",content)

func set_tile_icon(key:String,icon:Texture2D) -> void:
    if _node_live(_size_marks.get(key)):_size_marks[key].texture=icon

func _sync_tile_choices(prefs:Dictionary,spans:Dictionary) -> void:
    var content:Control=settings_nav.pages.tiles
    var entries:Array=[]
    if tile_choices.is_valid():
        entries=tile_choices.call()
    elif application_registry!=null:
        var catalogue:Array=application_registry.entries()
        var hidden:=HomeTileDefaults.hidden(catalogue,prefs)
        entries=catalogue.filter(func(entry):return not hidden.has(entry.key))
    var active:Dictionary={}
    for metadata in entries:
        var key:String=metadata.key
        if metadata.has("span"):spans[key]=metadata.span
        active[key]=true
        var external:=key.begins_with("external:")
        var picture:Texture2D=metadata.get("icon")
        if picture==null:picture=Icons.badge(key) if external else Icons.app(metadata.app_id,bool(prefs.get("dark",false)))
        if setting_size_controls.has(key):
            set_tile_icon(key,picture)
            _size_labels[key].text=metadata.title
            setting_size_controls[key].accessibility_name=metadata.title
            continue
        var row:=HBoxContainer.new();content.add_child(row);_constant(row,"separation",9)
        var mark:=TextureRect.new();mark.texture=picture
        mark.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        mark.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        mark.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        mark.size_flags_vertical=Control.SIZE_SHRINK_CENTER
        mark.mouse_filter=Control.MOUSE_FILTER_IGNORE
        _minimum(mark,Vector2.ONE*36);row.add_child(mark)
        var name_label:=_label(metadata.title,row);name_label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        _size_labels[key]=name_label;_size_marks[key]=mark
        if external:name_label.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
        name_label.max_lines_visible=2;name_label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        var sizes:=OptionButton.new();_minimum(sizes,Vector2(118,48))
        sizes.name="TileSize_"+str(setting_size_controls.size())
        sizes.accessibility_name=metadata.title
        sizes.add_item("小  1 × 1",1);sizes.add_item("中  2 × 2",2);sizes.add_item("宽  4 × 2",4)
        setting_size_controls[key]=sizes;row.add_child(sizes)
        if phone_settings:settings_nav.style_option(sizes)
        sizes.item_selected.connect(func(index):
            if not _node_live(sizes) or sizes.disabled or setting_size_controls.get(key)!=sizes: return
            var next: Dictionary=preferences.get("home_tile_sizes",{}).duplicate(true)
            next[key]=sizes.get_item_id(index)
            _emit_preference(sizes,"home_tile_sizes",next))
    for key in setting_size_controls.keys():
        if active.has(key):continue
        var stale:OptionButton=setting_size_controls[key]
        setting_size_controls.erase(key)
        _size_labels.erase(key);_size_marks.erase(key)
        if _node_live(stale):
            stale.disabled=true;stale.get_popup().hide()
            stale.get_parent().hide();stale.get_parent().queue_free()

func _build_input_settings(content: Control) -> void:
    _label("语言 / Language",content)
    var language:=OptionButton.new();_minimum(language,Vector2(0,44));language.add_item("简体中文");language.add_item("English");content.add_child(language)
    language.select(1 if preferences.get("locale","zh_CN").begins_with("en") else 0)
    language.item_selected.connect(func(index): _emit_preference(language,"locale","en" if index==1 else "zh_CN"))
    setting_options.locale=language
    _label("键盘",content)
    var keyboard_choice:=OptionButton.new();keyboard_choice.name="KeyboardMode"
    keyboard_choice.add_item("系统键盘");keyboard_choice.add_item("Plyra 中英文键盘")
    keyboard_choice.select(1 if preferences.get("keyboard_mode","local")=="local" else 0)
    _minimum(keyboard_choice,Vector2(0,48));content.add_child(keyboard_choice)
    keyboard_choice.item_selected.connect(func(index): _emit_preference(keyboard_choice,"keyboard_mode","local" if index==1 else "system"))
    setting_options.keyboard_mode=keyboard_choice
    _settings_note("Plyra 键盘支持中文全拼、英文、数字和标点。",content)

var _catalog_info:Label
var _catalog_hint:Label
func _build_connection_settings(content: Control) -> void:
    _label("Linux 应用兼容",content)
    _catalog_info=_label("",content)
    _catalog_hint=_settings_note("",content)
    _label("连接",content)
    host_status=_label("应用服务尚未连接",content)
    application_cleanup_section=VBoxContainer.new();content.add_child(application_cleanup_section)
    _label("应用关闭状态",application_cleanup_section)
    application_cleanup_list=VBoxContainer.new();application_cleanup_section.add_child(application_cleanup_list)

func _bind_connection_settings() -> void:
    var catalog_state: String=str(linux_catalogue_status.get("status","not_loaded"))
    if application_host!=null and application_host.backend!=null and application_host.backend.has_method("has_parked"):
        linux_live_status=_catalog_info
        linux_live_status.text="正在读取本机应用…"
        _catalog_hint.text="从所有应用打开或固定到主页。仅支持能在独立 Wayland 窗口中显示的应用。"
    elif catalog_state=="ready":
        _catalog_info.text=tr("已识别 %d 个应用，前往所有应用可将它们固定到主页。") % int(linux_catalogue_status.get("count",0))
        _catalog_hint.text="目录支持标准 Linux 应用、Flatpak 与 Snap。应用画面和输入服务接通后才能启动。"
    elif catalog_state=="not_loaded":
        _catalog_info.text="尚未导入本机 Linux 应用目录。可从标准 desktop 入口识别应用。"
    else:
        _catalog_info.text="应用目录未通过检查；原有主页和本机资料已保留。"
    _catalog_hint.visible=not _catalog_hint.text.is_empty()
    if application_host!=null:
        application_host.changed.connect(_host_changed);_host_changed()
    refresh_application_cleanup()

func _build_desktop_exit() -> void:
    var open:=Button.new()
    open.name="ExitDesktop";open.text="退出 Plyra"
    if phone_settings:open.set_meta("phone_action",true)
    _minimum(open,Vector2(0,48))
    settings_nav.pages.apps.add_child(open)
    var page:=VBoxContainer.new()
    page.name="Page_exit"
    _constant(page,"separation",13)
    settings_nav.add_child(page);page.hide()
    settings_nav.pages.exit=page
    _label("确定要退出 Plyra 吗？",page)
    _settings_note("将保存本机资料和桌面布局，停止计时并返回原桌面。正在运行的 Linux 应用和终端需先自行关闭。",page)
    var cancel:=Button.new()
    cancel.name="CancelExit";cancel.text="取消"
    _minimum(cancel,Vector2(0,48));page.add_child(cancel)
    var confirm:=Button.new()
    confirm.name="ConfirmExit";confirm.text="保存并退出"
    _minimum(confirm,Vector2(0,48));page.add_child(confirm)
    if phone_settings:
        for action in [confirm,cancel]:action.set_meta("phone_action",true)
    open.pressed.connect(func():
        if _node_live(open) and open.is_visible_in_tree() and settings_nav.current=="apps":
            settings_nav.navigate("exit"))
    cancel.pressed.connect(func():
        if _node_live(cancel) and cancel.is_visible_in_tree():settings_nav.back())
    confirm.pressed.connect(func():
        if _node_live(confirm) and confirm.is_visible_in_tree() and settings_nav.current=="exit":
            desktop_exit_requested.emit())

func _build_storage_settings(content: Control) -> void:
    _label("遇到保存问题时，可先保留原文件副本，再保存当前界面中的内容。",content)
    recovery_list=VBoxContainer.new();content.add_child(recovery_list)
    var refresh:=Button.new();refresh.text="检查保存状态";_minimum(refresh,Vector2(0,48));content.add_child(refresh)
    if phone_settings:refresh.set_meta("phone_action",true)
    refresh.pressed.connect(func():
        if _node_live(refresh): refresh_recovery())
    if not phone_settings:refresh_recovery()

func sync_settings(prefs: Dictionary) -> void:
    if not _node_live(settings_nav): return
    settings_nav.sync(gui_scale,prefs)
    _sync_setting_values(prefs)

func _sync_setting_values(prefs:Dictionary) -> void:
    for key in setting_switches:
        if _node_live(setting_switches[key]): setting_switches[key].set_pressed_no_signal(bool(prefs.get(key,key=="tap_sound")))
    for key in setting_options:
        if not _node_live(setting_options[key]): continue
        var index:=0
        match key:
            "display_size":index=setting_options[key].get_item_index(int(prefs.get(key,100)))
            "quality": index=int(prefs.get("quality","high")=="low")
            "keyboard_mode": index=int(prefs.get("keyboard_mode","local")=="local")
            "locale": index=int(str(prefs.get("locale","zh_CN")).begins_with("en"))
        setting_options[key].select(index)
    if not phone_settings or settings_nav.current=="tiles":
        _sync_size_controls(prefs)

func _sync_size_controls(prefs:Dictionary) -> void:
    var spans:=HomeTileDefaults.spans(prefs)
    _sync_tile_choices(prefs,spans)
    for key in setting_size_controls:
        if not _node_live(setting_size_controls[key]): continue
        var choice: OptionButton=setting_size_controls[key]
        choice.select(choice.get_item_index(int(spans.get(key,2))))

func _picking_file() -> bool:
    return (_node_live(document_browser) and document_browser.picker.visible) or (app_id=="photos" and _node_live(utility) and utility.picker.visible)

func navigate_back() -> bool:
    if app_id in HANDSET and _node_live(utility) and utility.navigate_back():return true
    if app_id=="photos" and _node_live(utility) and utility.navigate_back():return true
    if _node_live(document_browser) and document_browser.navigate_back():return true
    if phone_settings and _node_live(settings_nav) and settings_nav.is_visible_in_tree() and settings_nav.dismiss_search():return true
    if _node_live(settings_nav) and settings_nav.is_visible_in_tree() and not settings_nav.current.is_empty():
        settings_nav.back()
        return true
    return false

func _build_screen_power_settings(content: Control) -> void:
    var english: bool=str(preferences.get("locale","zh_CN")).begins_with("en")
    if phone_settings:
        var section:Control=settings_nav._block(content)
        lock_description=_label("",section)
        for action in ["lock","setup","remove"]:
            var button:=Button.new()
            button.name="Lock_"+action
            button.set_meta("phone_action",true)
            _minimum(button,Vector2(0,48))
            button.pressed.connect(func():
                if _node_live(button) and button.is_visible_in_tree() and not button.disabled:lock_requested.emit(action))
            section.add_child(button)
            lock_actions[action]=button
    screen_power_heading=_label("Screen" if english else "屏幕",content)
    screen_power_heading.hide()
    screen_idle_heading=_label("Turn screen off when idle" if english else "闲置后关闭屏幕",content)
    screen_idle_choice=OptionButton.new();screen_idle_choice.name="ScreenIdleTimeout"
    _minimum(screen_idle_choice,Vector2(0,48));content.add_child(screen_idle_choice)
    var seconds: Array=[0,30,60,120,300,600,900,1800]
    var captions: Array=["Never","30 seconds","1 minute","2 minutes","5 minutes","10 minutes","15 minutes","30 minutes"] if english else ["从不","30 秒","1 分钟","2 分钟","5 分钟","10 分钟","15 分钟","30 分钟"]
    for index in seconds.size(): screen_idle_choice.add_item(captions[index],seconds[index])
    screen_idle_choice.item_selected.connect(func(index: int):
        if not _node_live(screen_idle_choice) or screen_idle_choice.disabled: return
        _emit_preference(screen_idle_choice,"screen_idle_seconds",screen_idle_choice.get_item_id(index)))
    screen_power_status=_label("",content);screen_power_status.name="ScreenPowerStatus"
    screen_power_hint=_label("Press the power button to turn the screen off or wake it. Apps keep running." if english else "短按电源键可关闭或唤醒屏幕，应用继续运行。",content)

func sync_screen_power_controls(prefs: Dictionary) -> void:
    if not is_instance_valid(screen_idle_choice) or not is_instance_valid(screen_power_status): return
    if not is_ancestor_of(screen_idle_choice) or not is_ancestor_of(screen_power_status): return
    var state: Dictionary={}
    if screen_power_provider.is_valid():
        var value: Variant=screen_power_provider.call()
        if value is Dictionary: state=value
    var available: bool=state.get("available",false)==true
    screen_idle_choice.disabled=not available
    if phone_settings and is_instance_valid(lock_description):
        var status_data:Dictionary=lock_provider.call() if lock_provider.is_valid() else {}
        var using_pin:bool=status_data.get("pin",false)
        var can_set:bool=status_data.get("can_set",false)
        var en:bool=str(prefs.get("locale","zh_CN")).begins_with("en")
        lock_description.text=("Plyra screen lock  ·  " if en else "Plyra 锁屏  ·  ")+("PIN" if using_pin else ("Swipe" if en else "滑动解锁"))
        lock_actions.lock.text="Lock now" if en else "立即锁屏"
        lock_actions.setup.text=("Change PIN" if en else "修改 PIN") if using_pin else ("Set PIN" if en else "设置 PIN")
        if not can_set:lock_actions.setup.text="PIN unavailable" if en else "PIN 校验不可用"
        lock_actions.setup.disabled=not can_set
        lock_actions.remove.text="Switch to swipe" if en else "改用滑动解锁"
        lock_actions.remove.visible=using_pin
        lock_actions.remove.disabled=not can_set
    if phone_settings and _node_live(settings_nav):settings_nav.update_power(available,prefs)
    screen_power_hint.visible=available
    var selected:=screen_idle_choice.get_item_index(int(prefs.get("screen_idle_seconds",300)))
    if selected>=0: screen_idle_choice.select(selected)
    var english: bool=str(prefs.get("locale","zh_CN")).begins_with("en")
    screen_power_heading.text="Screen" if english else "屏幕"
    screen_idle_heading.text="Turn screen off when idle" if english else "闲置后关闭屏幕"
    screen_power_hint.text="Press the power button to turn the screen off or wake it. Apps keep running." if english else "短按电源键可关闭或唤醒屏幕，应用继续运行。"
    var captions: Array=["Never","30 seconds","1 minute","2 minutes","5 minutes","10 minutes","15 minutes","30 minutes"] if english else ["从不","30 秒","1 分钟","2 分钟","5 分钟","10 分钟","15 分钟","30 分钟"]
    for index in captions.size(): screen_idle_choice.set_item_text(index,captions[index])
    if not available:
        screen_power_status.text="Unavailable: screen power service is not connected." if english else "暂不可用：屏幕电源服务尚未连接。"
    elif not str(state.get("error","")).is_empty():
        screen_power_status.text="Screen power service could not apply the setting." if english else "屏幕电源服务暂未应用此设置。"
    elif int(state.get("idle_seconds",-1))!=int(prefs.get("screen_idle_seconds",300)):
        screen_power_status.text="Applying screen timeout…" if english else "正在应用屏幕关闭时间…"
    elif int(prefs.get("screen_idle_seconds",300))==0:
        screen_power_status.text="Automatic screen-off is disabled; the power button still works." if english else "已停用自动关闭屏幕；仍可短按电源键关闭或唤醒。"
    else:
        screen_power_status.text="Screen timeout is active; touch or press the power button to wake." if english else "自动关闭屏幕已启用；触摸或短按电源键唤醒。"

func _build_glass_slider(content: Control,title: String,key: String) -> void:
    var row:=HBoxContainer.new();content.add_child(row)
    var caption:=_label(title,row);caption.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    var value_label:=Label.new();value_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    _minimum(value_label,Vector2(64,0));row.add_child(value_label)
    var slider:=HSlider.new();slider.min_value=0;slider.max_value=100;slider.step=1
    slider.name="GlassTransparency" if key=="glass_transparency" else "GlassBlur"
    _minimum(slider,Vector2(0,48));slider.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    slider.tooltip_text=title+"（0–100%）";content.add_child(slider)
    if key=="glass_transparency":
        glass_transparency_slider=slider;glass_transparency_value=value_label
    else:
        glass_blur_slider=slider;glass_blur_value=value_label
    slider.value_changed.connect(func(value: float):
        if not _node_live(slider) or not _node_live(value_label) or not slider.is_visible_in_tree() or not is_ancestor_of(slider) or not is_ancestor_of(value_label) or not is_finite(value) or value<0 or value>100 or value!=floor(value): return
        var percentage:=int(value)
        # Native thumb-down can notify the unchanged integer value. Save only
        # real changes; a synchronous Root rejection may mirror the prior value.
        if slider.has_meta("glass_displayed_percent") and slider.get_meta("glass_displayed_percent")==percentage: return
        slider.set_meta("glass_displayed_percent",percentage)
        value_label.text=str(percentage)+"%"
        _emit_preference(slider,key,percentage))

func sync_glass_controls(prefs: Dictionary) -> void:
    # Mirroring may run during configure before this View enters the tree.
    # No signal/command is emitted, including after a Root-side save refusal.
    if OS.get_thread_caller_id()!=OS.get_main_thread_id(): return
    if phone_settings and app_id=="settings" and _node_live(settings_nav):
        settings_nav.glass_sample.reflect(prefs,gui_scale)
    for item in [{"key":"glass_transparency","default":65,"slider":glass_transparency_slider,"label":glass_transparency_value},
        {"key":"glass_blur","default":10,"slider":glass_blur_slider,"label":glass_blur_value}]:
        var slider: Variant=item.slider
        var value_label: Variant=item.label
        if not is_instance_valid(slider) or not is_instance_valid(value_label) or not is_ancestor_of(slider) or not is_ancestor_of(value_label): continue
        var queued:=false
        for control: Node in [slider,value_label]:
            var current: Node=control
            while current!=null:
                if current.is_queued_for_deletion(): queued=true;break
                current=current.get_parent()
        if queued: continue
        var value: Variant=prefs.get(item.key,item.default)
        if not (value is int or value is float) or not is_finite(float(value)) or float(value)<0 or float(value)>100 or float(value)!=floor(float(value)): value=item.default
        var percentage:=int(value)
        slider.set_meta("glass_displayed_percent",percentage)
        slider.set_value_no_signal(percentage)
        value_label.text=str(percentage)+"%"
    if _glass_mirror_live(glass_tint_button) and _glass_mirror_live(glass_tint_value):
        var tint:String=_glass_tint_string(prefs.get("glass_tint",DEFAULT_GLASS_TINT))
        if tint.is_empty():tint=DEFAULT_GLASS_TINT
        glass_tint_button.set_meta("glass_displayed_tint",tint)
        glass_tint_button.color=Color(tint)
        glass_tint_value.text="无染色" if tint==DEFAULT_GLASS_TINT else tint

static func _glass_tint_string(value: Variant)->String:
    if not value is String or value.length()!=7 or value[0]!="#":return ""
    for index in range(1,7):
        if not value[index] in "0123456789abcdef":return ""
    return value

func _glass_mirror_live(control: Variant)->bool:
    if not is_instance_valid(control) or not control is Node or not is_ancestor_of(control):return false
    var current:Node=control
    while current!=null:
        if current.is_queued_for_deletion():return false
        current=current.get_parent()
    return true

func _build_glass_tint(content: Control)->void:
    var row:=HBoxContainer.new();content.add_child(row)
    var caption:=_label("玻璃染色（可选）",row);caption.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    glass_tint_value=Label.new();row.add_child(glass_tint_value)
    glass_tint_button=ColorPickerButton.new();glass_tint_button.name="GlassTint"
    glass_tint_button.edit_alpha=false;glass_tint_button.edit_intensity=false
    glass_tint_button.action_mode=BaseButton.ACTION_MODE_BUTTON_RELEASE
    var actions:Control=content
    if phone_settings:
        actions=HBoxContainer.new()
        _constant(actions,"separation",11)
        content.add_child(actions)
        glass_tint_button.accessibility_name="玻璃染色（可选）"
        _minimum(glass_tint_button,Vector2(55,50))
    else:
        _minimum(glass_tint_button,Vector2(160,48))
        glass_tint_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    actions.add_child(glass_tint_button)
    # Eager construction lets Shell discover this required internal PopupPanel
    # before the first input. Never remove/free the native picker or popup.
    var picker:=glass_tint_button.get_picker()
    picker.picker_shape=ColorPicker.SHAPE_HSV_RECTANGLE
    picker.edit_alpha=false;picker.edit_intensity=false;picker.deferred_mode=false
    picker.sampler_visible=false;picker.hex_visible=false;picker.presets_visible=false
    picker.color_modes_visible=false;picker.sliders_visible=false;picker.can_add_swatches=false
    _constant(picker,"h_width",48)
    _constant(picker,"sv_width",192);_constant(picker,"sv_height",192)
    var popup:=glass_tint_button.get_popup()
    var button:ColorPickerButton=glass_tint_button
    button.button_down.connect(func():
        if button==glass_tint_button:_prepare_glass_tint_popup())
    popup.about_to_popup.connect(func():
        if button!=glass_tint_button:return
        _glass_tint_popup_epoch+=1
        var epoch:=_glass_tint_popup_epoch
        _prepare_glass_tint_popup()
        call_deferred("_clamp_glass_tint_popup",epoch))
    popup.popup_hide.connect(func():_glass_tint_popup_epoch+=1)
    button.color_changed.connect(func(color:Color):_emit_glass_tint(button,color))
    glass_tint_reset=Button.new();glass_tint_reset.name="ResetGlassTint";glass_tint_reset.text="恢复无染色玻璃"
    if phone_settings:
        glass_tint_reset.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        glass_tint_reset.set_meta("phone_action",true)
        glass_tint_reset.clip_text=true
        glass_tint_reset.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    _minimum(glass_tint_reset,Vector2(0,48));actions.add_child(glass_tint_reset)
    var reset:Button=glass_tint_reset
    reset.pressed.connect(func():_emit_glass_tint(reset,Color(DEFAULT_GLASS_TINT)))
    glass_tint_status=_label("",content)
    if phone_settings:glass_tint_status.hide()
    resized.connect(func():
        if _node_live(glass_tint_button):_prepare_glass_tint_popup())
    visibility_changed.connect(func():
        if is_instance_valid(button) and button==glass_tint_button and not is_visible_in_tree() and is_instance_valid(popup) and popup.visible:
            popup.hide())

func _emit_glass_tint(source:Control,color:Color)->void:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id():return
    if not _node_live(self) or not _node_live(source) or not source.is_visible_in_tree() or not is_ancestor_of(source) or not _node_live(glass_tint_button) or not _node_live(glass_tint_value):return
    if source!=glass_tint_button and source!=glass_tint_reset:return
    for channel in [color.r,color.g,color.b,color.a]:
        if not is_finite(channel) or channel<0 or channel>1:return
    if color.a!=1.0:return
    var tint:String="#"+color.to_html(false)
    if glass_tint_button.has_meta("glass_displayed_tint") and glass_tint_button.get_meta("glass_displayed_tint")==tint:return
    glass_tint_button.set_meta("glass_displayed_tint",tint)
    glass_tint_button.color=Color(tint)
    glass_tint_value.text="无染色" if tint==DEFAULT_GLASS_TINT else tint
    _emit_preference(source,"glass_tint",tint)

func _glass_tint_area()->Rect2:
    if not _node_live(self) or not _node_live(glass_tint_button):return Rect2()
    var button:ColorPickerButton=glass_tint_button
    var area:Variant=popup_area_provider.call() if popup_area_provider.is_valid() else get_viewport().get_visible_rect()
    # Provider is geometry only: temporary popup focus retirement is not a
    # background decision, and command authority remains entirely in Shell.
    if not _node_live(self) or not _node_live(button) or button!=glass_tint_button or not area is Rect2 or not area.is_finite() or not area.end.is_finite() or not area.has_area():return Rect2()
    return area

func _prepare_glass_tint_popup()->bool:
    if not _node_live(glass_tint_button) or not _node_live(glass_tint_status):return false
    var popup:=glass_tint_button.get_popup()
    var area:=_glass_tint_area()
    if not _node_live(popup) or not popup.is_embedded():return false
    var width:int=mini(GuiMetrics.px(192,gui_scale),int(area.size.x)-GuiMetrics.px(88,gui_scale))
    var height:int=mini(GuiMetrics.px(192,gui_scale),int(area.size.y)-GuiMetrics.px(32,gui_scale))
    var fits:bool=area.has_area() and width>=GuiMetrics.px(128,gui_scale) and height>=GuiMetrics.px(128,gui_scale)
    if fits:
        var picker:=glass_tint_button.get_picker()
        picker.add_theme_constant_override("sv_width",width);picker.add_theme_constant_override("sv_height",height)
        popup.child_controls_changed()
        var minimum:Vector2=popup.get_contents_minimum_size().ceil()
        fits=minimum.is_finite() and minimum.x>0 and minimum.y>0 and minimum.x<=area.size.x and minimum.y<=area.size.y
        if fits:
            popup.size=Vector2i(minimum)
            popup.position=Vector2i(Vector2(popup.position).clamp(area.position,area.end-Vector2(popup.size)))
    glass_tint_button.disabled=not fits
    if phone_settings:glass_tint_status.visible=not fits
    glass_tint_status.text="" if fits else "可用空间太小，请放大窗口后选择颜色。"
    return fits

func _clamp_glass_tint_popup(epoch:int)->void:
    if epoch!=_glass_tint_popup_epoch or not _node_live(glass_tint_button):return
    var popup:=glass_tint_button.get_popup()
    if not _node_live(popup) or not popup.visible:return
    if not _prepare_glass_tint_popup():popup.hide()

func refresh_application_cleanup() -> void:
    if not _node_live(self) or not _node_live(application_cleanup_list) or not _node_live(application_cleanup_section): return
    for child in application_cleanup_list.get_children(): child.queue_free()
    var entries: Array=application_cleanup_provider.call() if application_cleanup_provider.is_valid() else []
    application_cleanup_section.visible=not entries.is_empty()
    for entry in entries:
        var detail:="等待应用确认关闭" if entry.pending else ("关闭未完成，原记录已保留" if entry.state=="error" else "原连接暂不可用，关闭尚未确认")
        _label(entry.label+" · "+detail,application_cleanup_list)
        if entry.get("dismissable",false):
            var dismiss_button:=Button.new();dismiss_button.text="清除旧连接记录";_minimum(dismiss_button,Vector2(0,48))
            dismiss_button.tooltip_text="仅清除本机记录，不关闭应用。"
            dismiss_button.focus_mode=Control.FOCUS_NONE
            var dismiss_target: RefCounted=entry.dismiss_target
            dismiss_button.set_meta("cleanup_dismiss_target",dismiss_target);dismiss_button.set_meta("logical_id",entry.logical_id)
            application_cleanup_list.add_child(dismiss_button)
            dismiss_button.pressed.connect(func():
                if _node_live(dismiss_button) and dismiss_button.is_visible_in_tree() and _node_live(self): application_cleanup_dismiss_requested.emit(dismiss_target))
        if not entry.retryable: continue
        var button:=Button.new();button.text="重试关闭";_minimum(button,Vector2(0,48))
        button.focus_mode=Control.FOCUS_NONE
        var target: RefCounted=entry.target
        button.set_meta("cleanup_target",target);button.set_meta("logical_id",entry.logical_id)
        application_cleanup_list.add_child(button)
        button.pressed.connect(func():
            if _node_live(button) and button.is_visible_in_tree() and _node_live(self): application_cleanup_requested.emit(target))

func refresh_recovery() -> void:
    if not _node_live(self) or not _node_live(recovery_list): return
    for child in recovery_list.get_children(): child.queue_free()
    if not recovery_provider.is_valid(): _label("资料状态暂不可用",recovery_list);return
    var entries: Array=recovery_provider.call()
    if entries.is_empty(): _label("本机资料保存正常",recovery_list);return
    for entry in entries:
        _label(entry.label+" · "+entry.problem,recovery_list)
        var button:=Button.new();button.text="保存原文件副本并恢复写入";_minimum(button,Vector2(0,48))
        button.set_meta("recovery_key",entry.key);recovery_list.add_child(button)
        button.pressed.connect(func():
            if _node_live(button) and _node_live(self): recovery_requested.emit(entry.key))

func _host_changed() -> void:
    if not _node_live(self) or not _node_live(host_status) or application_host==null: return
    var state: Dictionary=application_host.snapshot()
    host_status.text="应用服务可用 · 等待选择应用" if state.capabilities.available else "应用服务尚未连接"
    if _node_live(linux_live_status):
        if state.capabilities.available and state.capabilities.backend_id=="linux-desktop":
            linux_live_status.text=tr("已识别 %d 个本机应用")%application_host.catalogue().size()
            host_status.text="Wayland 画面与输入服务已连接"
        elif application_host.backend!=null and application_host.backend.has_method("has_parked") and application_host.backend.launch_status!="scanning":
            linux_live_status.text="暂时无法读取本机应用"
func _build_files(content: Control) -> void:
    var system_files:=HBoxContainer.new();content.add_child(system_files)
    system_file_select=Button.new();system_file_select.text="选择系统文件";_minimum(system_file_select,Vector2(120,44));system_files.add_child(system_file_select)
    system_file_open=Button.new();system_file_open.text="打开选中文件";_minimum(system_file_open,Vector2(120,44));system_files.add_child(system_file_open)
    system_file_select.pressed.connect(func():
        if _node_live(self): system_data_requested.emit(window_id,"select_file",{"title":"选择系统文件"}))
    system_file_open.pressed.connect(func():
        if _node_live(self) and not selected_system_grant.is_empty(): system_data_requested.emit(window_id,"open_file",{"grant_id":selected_system_grant.id,"grant_epoch":selected_system_grant.owner_epoch}))
    system_data_status=_label("系统文件服务未连接",content)
    document_browser=preload("res://scripts/documents_app.gd").new()
    content.add_child(document_browser)
    document_browser.configure(gui_scale,preferences)
    document_browser.persisted.connect(func(path,prior,content_sha,fingerprint):document_saved.emit(path,prior,content_sha,fingerprint))
    document_browser.editing_changed.connect(func(active):
        if _node_live(app_heading):app_heading.visible=not active and not tiling_mode and not compact_editing
        update_system_data(system_data_state))
    for field in [document_browser.body,document_browser.field]:field.tree_exiting.connect(_native_field_exiting)
    local_files_scroll=document_browser.scroll
    local_files_list=document_browser.list
    local_files_list.gui_input.connect(_local_files_gui_input)
    local_files_scroll.scroll_started.connect(_retire_local_files_selection)
    local_files_hint=document_browser.hint
    visibility_changed.connect(_local_files_visibility_changed)
    refresh_local_files()
    update_system_data(system_data_state)

func _local_files_gui_input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed:
        _reveal_current_local_file.call_deferred()
    if not event is InputEventMouse or event.device!=TouchRouter.GUI_TOUCH_DEVICE: return
    if event.get_meta("plyra_gui_retirement",false)==true:
        _retire_local_files_selection();return
    if not event is InputEventMouseButton or event.button_index!=MOUSE_BUTTON_LEFT: return
    if event.pressed:
        local_files_touch_selection=PackedStringArray()
        for index in local_files_list.get_selected_items():
            local_files_touch_selection.append(local_files_list.get_item_metadata(index).name)
        local_files_touch_captured=true
    else: local_files_touch_captured=false

func _retire_local_files_selection() -> void:
    if not local_files_touch_captured: return
    local_files_touch_captured=false
    if not _node_live(local_files_list): return
    # ItemList selects on Down. A native scroll claim or canceled contact must
    # not leave that provisional row selected. Ordinary taps stay native.
    local_files_list.deselect_all()
    for index in range(local_files_list.item_count):
        if local_files_list.get_item_metadata(index).name in local_files_touch_selection:
            local_files_list.select(index,false)
    local_files_touch_selection=PackedStringArray()
    if _node_live(document_browser):document_browser._selection()

func _reveal_current_local_file() -> void:
    if not _node_live(local_files_list) or not _node_live(local_files_scroll) or not is_visible_in_tree(): return
    var selection:=local_files_list.get_selected_items()
    if selection.is_empty(): return
    var current:int=selection[0]
    var row:=local_files_list.get_item_rect(current)
    var top:=local_files_scroll.scroll_vertical
    if row.position.y<top: local_files_scroll.scroll_vertical=floori(row.position.y)
    elif row.end.y>top+local_files_scroll.size.y: local_files_scroll.scroll_vertical=ceili(row.end.y-local_files_scroll.size.y)

func refresh_local_files() -> void:
    # A visibility/focus/resume transition requests one bounded sweep. Keep
    # directory I/O out of the ordinary frame/layout path and retain the last
    # complete list until the next snapshot is ready.
    if app_id!="files" or not _node_live(self) or not is_visible_in_tree() or local_files_refresh_queued: return
    local_files_refresh_queued=true
    _begin_local_files_refresh.call_deferred()

func _local_files_visibility_changed() -> void:
    if is_visible_in_tree(): refresh_local_files()
    else: _retire_local_files_selection();_cancel_local_files_scan()

func _cancel_local_files_scan() -> void:
    local_files_scan_epoch+=1
    local_files_refresh_queued=false
    if local_files_scan!=null: local_files_scan.list_dir_end()
    local_files_scan=null

func _begin_local_files_refresh() -> void:
    if not local_files_refresh_queued: return
    local_files_refresh_queued=false
    _cancel_local_files_scan()
    if not _node_live(self) or not _node_live(local_files_list) or not is_visible_in_tree(): return
    local_files_scan=DirAccess.open("user://")
    if local_files_scan==null or local_files_scan.list_dir_begin()!=OK:
        local_files_scan=null;local_files_hint.text="移动资料目录暂不可读取，保留上次列表。";return
    local_files_scan_count=0;local_files_scan_names=PackedStringArray()
    _continue_local_files_scan(local_files_scan_epoch)

func _continue_local_files_scan(epoch: int) -> void:
    if epoch!=local_files_scan_epoch or local_files_scan==null: return
    if not _node_live(self) or not _node_live(local_files_list) or not is_visible_in_tree(): _cancel_local_files_scan();return
    for index in range(LOCAL_FILES_SCAN_CHUNK):
        var file:=local_files_scan.get_next()
        if file.is_empty(): _finish_local_files_scan(false);return
        local_files_scan_count+=1
        # Preserve older, loose user text files without exposing settings,
        # layout, drafts, recovery or verification records in the Files UI.
        if not local_files_scan.current_is_dir() and file.ends_with(".txt") and not file.begins_with("verification-") and not file.begins_with("mobile-") and file not in ["notes.txt","chat-draft.txt"] and Store.safe_path("user://"+file):
            local_files_scan_names.append(file)
        if local_files_scan_count>=LOCAL_FILES_SCAN_LIMIT or local_files_scan_names.size()>=LOCAL_FILES_DISPLAY_LIMIT:
            _finish_local_files_scan(true);return
    # A deferred callback alone can run repeatedly in the same idle frame.
    # The next process-frame signal gives other controls/input a turn first.
    get_tree().process_frame.connect(_continue_local_files_scan.bind(epoch),CONNECT_ONE_SHOT)

func _finish_local_files_scan(limited: bool) -> void:
    local_files_scan.list_dir_end();local_files_scan=null
    local_files_scan_names.sort()
    document_browser.refresh(local_files_scan_names,limited)
func update_system_data(state: Dictionary) -> void:
    system_data_state=state.duplicate(true)
    if system_file_request_epoch!=state.get("owner_epoch",""):
        system_file_request_id=0;system_file_request_epoch=""
    var ready: bool=state.get("status","")=="ready"
    var caps: Dictionary=state.get("capabilities",{})
    if is_instance_valid(system_transfer_row): system_transfer_row.visible=ready and (caps.get("clipboard_read",false) or caps.get("clipboard_write",false))
    var still_granted:=false
    for grant in state.get("grants",[]):
        if not selected_system_grant.is_empty() and grant.id==selected_system_grant.id and grant.owner_epoch==selected_system_grant.owner_epoch: still_granted=true
    if not still_granted: selected_system_grant={}
    for pair in [[system_file_select,"select_file"],[system_copy,"clipboard_write"],[system_paste,"clipboard_read"]]:
        if is_instance_valid(pair[0]): pair[0].disabled=not ready or not caps.get(pair[1],false)
    if is_instance_valid(system_file_open): system_file_open.disabled=not ready or not caps.get("open_file",false) or selected_system_grant.is_empty()
    if is_instance_valid(system_data_status):
        var available:bool=ready and caps.get("select_file",false) and (not _node_live(document_browser) or not document_browser.edit.visible) and not _picking_file()
        system_data_status.visible=available
        system_file_select.get_parent().visible=available
        system_data_status.text=selected_system_grant.get("display_name","选择文件后可交给系统应用打开。" if ready else "系统文件服务未连接")
    for button in [system_copy,system_paste]:
        if is_instance_valid(button): button.tooltip_text="系统数据服务未连接；键盘原生复制粘贴仍可使用。" if button.disabled else "通过系统数据服务传输文本"
func expect_system_file_request(request_id: int,owner_epoch: String) -> void:
    # Root binds the latest chooser after submit returns and before deferred
    # replies run. An old completed dialog cannot select a newer request's file.
    if app_id!="files" or not _node_live(self): return
    if request_id==0 and owner_epoch.is_empty():
        system_file_request_id=0;system_file_request_epoch="";return
    if request_id<1 or owner_epoch!=system_data_state.get("owner_epoch",""): return
    system_file_request_id=request_id;system_file_request_epoch=owner_epoch
func system_data_result(event: Dictionary,state: Dictionary) -> void:
    if not _node_live(self): return
    if event.operation=="select_file":
        if event.request_id!=system_file_request_id or event.owner_epoch!=system_file_request_epoch: return
        system_file_request_id=0;system_file_request_epoch=""
    if event.status=="confirmed" and event.operation=="select_file":
        for grant in state.get("grants",[]):
            if grant.id==event.payload.grant_id and grant.owner_epoch==event.owner_epoch: selected_system_grant=grant.duplicate(true)
    update_system_data(state)
    if event.operation in ["clipboard_write","clipboard_read"] and _node_live(status) and not note_load_failed:
        if event.status=="confirmed":
            status.text="已复制所选文本" if event.operation=="clipboard_write" else ("剪贴板为空" if event.payload.get("text","").is_empty() else "已粘贴")
        elif event.status=="rejected":status.text="无法传输这段文本"
    if event.status=="rejected" and is_instance_valid(system_data_status): system_data_status.text="系统文件操作未完成："+str(event.reason)

func _toggle(parent: Control,title: String,key: String,fallback: bool) -> void:
    var toggle:Button=preload("res://scripts/phone_settings_widgets.gd").Switch.new() if phone_settings else CheckButton.new()
    if phone_settings:settings_nav._switches[key]=toggle
    toggle.text=title;toggle.button_pressed=preferences.get(key,fallback)
    toggle.name="Switch_"+key;setting_switches[key]=toggle
    toggle.mouse_filter=Control.MOUSE_FILTER_PASS
    _minimum(toggle,Vector2(0,48));parent.add_child(toggle)
    toggle.toggled.connect(func(value): _emit_preference(toggle,key,value))

func publish_tile(message:Dictionary) -> bool:
    if OS.get_thread_caller_id()!=OS.get_main_thread_id() or not phone_settings or not _node_live(self):return false
    return tile_activity.publish(message)

func _node_live(value: Variant) -> bool:
    # Check validity before any typed conversion or method call on a freed
    # Control. A queued ancestor revokes a still-present child immediately.
    if typeof(value)!=TYPE_OBJECT or not is_instance_valid(value) or not value is Node or not value.is_inside_tree(): return false
    var ancestor: Node=value
    while ancestor!=null:
        if ancestor.is_queued_for_deletion(): return false
        ancestor=ancestor.get_parent()
    return true

func _emit_preference(source: Variant,key: String,value: Variant) -> void:
    if not _node_live(self) or not _node_live(source) or not source is Control or not source.is_visible_in_tree() or not is_ancestor_of(source): return
    preference_changed.emit(key,value)

func _label(text: String,parent: Control) -> Label:
    var label:=Label.new();label.text=text;label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    parent.add_child(label);return label

func _draft_edited(_value: String) -> void:
    draft_revision+=1;draft_dirty=true;draft_delay=.65

func _chat_ui_live() -> bool:
    return _node_live(self) and _node_live(compose) and _node_live(chat_status)

func _send_chat(text: String) -> void:
    if not _chat_ui_live() or pending_request!=-1: return
    if local_composition_busy.is_valid() and local_composition_busy.call(): return
    if text_session!=null and not text_session.can_submit(): return
    if input_method!=null and not input_method.can_submit(): return
    var clean:=text.strip_edges()
    if clean.is_empty(): return
    if chat_session==null:
        chat_status.text="尚未连接，消息保留在输入框";return
    pending_text=compose.text
    pending_revision=draft_revision
    pending_generation=chat_session.provider_generation
    var sending_generation:=pending_generation
    pending_request=-2 # Synchronous signals cannot acknowledge an unbound request.
    var result: Dictionary=chat_session.send_chat(clean,pending_revision)
    if not _chat_ui_live() or pending_request!=-2 or pending_generation!=sending_generation or chat_session.provider_generation!=sending_generation: return
    var returned_request: Variant=result.get("request")
    if not (ChatContract.valid_sequence(returned_request) or (returned_request is int and returned_request==0)):
        _release_chat_request();chat_status.text="发送结果无效，消息保留";return
    pending_request=int(returned_request)
    _finish_chat_delivery(result)
    if _chat_ui_live(): chat_submitted.emit(clean)

func _chat_delivery(result: Dictionary) -> void:
    if not _chat_ui_live() or chat_session==null: return
    var request: Variant=result.get("request")
    var generation: Variant=result.get("provider_generation")
    var outcome: Variant=result.get("status")
    if not ChatContract.valid_sequence(request) or not generation is int or generation!=observed_provider_generation or chat_session.provider_generation!=observed_provider_generation or not outcome is String: return
    if outcome=="delivered":
        if pending_request==-1 and int(request)==last_queued_request and result.get("message_id") is String and result.message_id==last_queued_message:
            chat_status.text="对方已确认接收 · 不代表已读"
        return
    if pending_request>=0 and int(request)==pending_request and generation==pending_generation and result.get("draft_revision") is int and result.draft_revision==pending_revision:
        _finish_chat_delivery(result)

func _release_chat_request() -> void:
    pending_request=-1;pending_text="";pending_revision=-1;pending_generation=-1
    if is_instance_valid(send_button): send_button.disabled=false

func _finish_chat_delivery(result: Dictionary) -> void:
    if not _chat_ui_live(): return
    var outcome:=str(result.get("status","rejected"))
    if outcome=="pending":
        chat_status.text="发送中…";send_button.disabled=true;return
    if outcome in ["accepted","queued"]:
        var may_clear: Variant=result.get("clear_draft",false)
        if may_clear is bool and may_clear and chat_session.can_clear_draft(result) and result.get("provider_generation")==pending_generation and chat_session.provider_generation==pending_generation and result.get("draft_revision")==pending_revision and draft_revision==pending_revision and compose.text==pending_text:
            var before_revision:=draft_revision
            compose.clear()
            if draft_revision==before_revision: _draft_edited("")
            draft_delay=0.0
        var local: bool=chat_session.snapshot().get("capability")=="offline"
        if outcome=="queued":
            last_queued_request=pending_request;last_queued_message=str(result.get("message_id",""))
            chat_status.text="已加入发送队列 · 等待对方确认"
        else: chat_status.text="已加入本机会话 · 尚未联机" if local else "已确认送达当前测试会话"
    elif outcome in ["retiring","uncertain"]:
        chat_status.text="发送结果待确认，消息保留 · 请勿重复发送"
    else:
        var messages:={"rate":"请稍等一秒再发送","inactive":"已暂停连接，消息保留","disconnected":"连接已断开，消息保留","timeout":"确认超时，消息保留，请勿重复发送","invalid":"消息需要在160字内且不含控制字符","cancelled":"发送已取消，消息保留","not_ready":"连接尚未就绪，消息保留","disabled":"连接未启用，消息保留","busy":"上一条消息尚未处理，草稿保留"}
        chat_status.text=messages.get(str(result.get("reason","")),"发送失败，消息保留")
    _release_chat_request()

func _chat_message(entry: Dictionary) -> void:
    if not _chat_ui_live() or transcript==null: return
    if entry.has("provider_generation") and (not entry.provider_generation is int or entry.provider_generation!=observed_provider_generation): return
    var name: Variant=entry.get("name","Plyra")
    var text: Variant=entry.get("text")
    if not ChatContract.valid_name(name) or not ChatContract.valid_text(text): return
    var local: bool=chat_session!=null and chat_session.snapshot().get("capability")=="offline"
    chat_lines.append(name+("（本机）" if local else "")+"："+text)
    if chat_lines.size()>ChatContract.MAX_HISTORY: chat_lines.pop_front()
    # Manual RichTextLabel tag operations do not update its text property.
    # Keep a separate bounded plain buffer and never parse a peer's BBCode.
    transcript.text=""
    transcript.add_text("\n".join(chat_lines))

func _chat_changed() -> void:
    if not _chat_ui_live() or chat_session==null: return
    var state: Dictionary=chat_session.snapshot()
    var generation: Variant=state.get("provider_generation")
    if not ChatContract.valid_sequence(generation): return
    var replaced: bool=observed_provider_generation>=0 and observed_provider_generation!=int(generation)
    observed_provider_generation=int(generation)
    if replaced:
        _release_chat_request();last_queued_request=-1;last_queued_message=""
        chat_lines.clear();transcript.text=""
        for entry in chat_session.display_history(): _chat_message(entry)
        chat_status.text="已切换会话 · 草稿保留";return
    if pending_request>=0 and state.get("status") in ["retiring","stopped"]:
        _release_chat_request();chat_status.text="连接已停止，发送结果待确认 · 草稿保留";return
    if pending_request>=0: return
    var capability:=str(state.get("capability","offline"))
    if capability=="offline": chat_status.text="本机草稿 · 尚未联机"
    elif capability=="private_prototype": chat_status.text="私网测试会话 · 未加密"
    else: chat_status.text="配对聊天实验 · "+("已就绪" if state.get("usable",false) else "未启用")
    if not state.get("active",true): chat_status.text="连接已暂停 · 草稿保留"

func set_tiling(value: bool) -> void:
    var different:=tiling_mode!=value or not has_meta("material_ready")
    tiling_mode=value
    if different:
        set_meta("material_ready",true)
        # Only the frame changes when toggling floating mode. The body was
        # already themed during creation, or by a scale/palette change.
        configure_material(false)
    title_bar.visible=value
    if is_instance_valid(app_heading): app_heading.visible=application_kind!="external" and app_id!="terminal" and not value and not compact_editing and not short_reading and (not _node_live(settings_nav) or (not phone_settings and settings_nav.current.is_empty())) and (not _node_live(document_browser) or not document_browser.edit.visible) and not _picking_file()
    if app_id=="chat": _set_chat_status_parent()
    if app_id=="chat" and _node_live(chat_content): _constant(chat_content,"separation",0 if short_reading and tiling_mode else chat_normal_separation)
    _set_vertical_content_margins()
func bind_external_instance(instance: String) -> bool:
    if not _node_live(external_surface) or application_host==null: return false
    var result: bool=external_surface.bind_host(application_host,instance)
    if result:
        if _node_live(external_retry):external_retry.hide()
        _sync_external_surface()
    return result
func set_external_state(shell_visible: bool,shell_focused: bool) -> void:
    var refresh_files:=shell_visible and (not external_visible or (shell_focused and not external_focused))
    external_visible=shell_visible;external_focused=shell_visible and shell_focused
    _sync_external_surface()
    if refresh_files: refresh_local_files()
func _sync_external_surface() -> void:
    if not _node_live(self) or not _node_live(external_surface): return
    var target:=Vector2i(maxi(1,int(round(external_surface.size.x))),maxi(1,int(round(external_surface.size.y))))
    external_surface.set_shell_state(external_visible,external_focused,target)
func set_external_message(text: String,can_resume:=false) -> void:
    if _node_live(external_placeholder): external_placeholder.text=text
    if _node_live(external_retry): external_retry.visible=can_resume
func set_compact_editing(value: bool) -> void:
    if application_kind=="external": return
    if compact_editing==value: return
    compact_editing=value
    if app_heading!=null: app_heading.visible=app_id!="terminal" and not value and not tiling_mode and not short_reading and (not _node_live(settings_nav) or (not phone_settings and settings_nav.current.is_empty())) and (not _node_live(document_browser) or not document_browser.edit.visible) and not _picking_file()
    if status!=null: status.visible=not value
    if chat_status!=null: chat_status.visible=not value
    if transcript!=null: transcript.visible=not value
    _set_vertical_content_margins()
    if app_id=="chat": _layout_chat_caption()

func editing_minimum_height(dp_scale: float = 1.0) -> float:
    # Measure the controls that remain in compact editing without changing their
    # visibility every frame. Native font/style metrics can exceed the nominal
    # touch height, especially with an enlarged system font.
    if app_id=="terminal":
        return maxf(220*dp_scale,terminal_view.get_combined_minimum_size().y)+(title_bar.get_combined_minimum_size().y if title_bar!=null and title_bar.visible else 0.0)+2
    var field: Variant=compose.get_parent() if is_instance_valid(compose) else editor
    if not _node_live(field): return get_combined_minimum_size().y
    var field_height:=maxf(48*dp_scale,field.get_combined_minimum_size().y)
    if field is TextEdit:
        # TextEdit can shrink below one complete line inside its own border.
        var inset:float=field.get_theme_stylebox("normal").get_minimum_size().y
        field_height=maxf(field_height,ceilf(inset+field.get_line_height()))
    var height:=field_height+(12 if app_id=="chat" else 16)*gui_scale
    if _node_live(system_transfer_row) and system_transfer_row.visible:
        var column:=system_transfer_row.get_parent() as VBoxContainer
        height+=system_transfer_row.get_combined_minimum_size().y+column.get_theme_constant("separation")
    var panel:=get_theme_stylebox("panel")
    if panel!=null: height+=panel.get_minimum_size().y
    if title_bar!=null and title_bar.visible:
        height+=title_bar.get_combined_minimum_size().y+body.get_theme_constant("separation")
    return maxf(height,custom_minimum_size.y)

func _process(delta: float) -> void:
    if not _node_live(self): return
    if app_id=="chat": _layout_chat_caption()
    if _node_live(external_surface) and _node_live(external_placeholder):
        external_placeholder.visible=not external_surface._display_current()
        if _node_live(compose):compose.sync()
    if dirty:
        save_delay-=delta
        if save_delay<=0: flush()
    if draft_dirty:
        draft_delay-=delta
        if draft_delay<=0: _flush_draft()

func _write_text(path: String,text: String,maximum: int) -> Error:
    var expected:=note_fingerprint if path==note_path else draft_fingerprint
    var result:=Store.write_text(path,text,maximum,expected)
    if result.error==OK:
        if path==note_path:
            note_fingerprint=result.fingerprint;note_content_hash=text.sha256_text()
        else:
            draft_fingerprint=result.fingerprint;draft_content_hash=text.sha256_text()
        document_saved.emit(path,expected,text.sha256_text(),result.fingerprint)
    return result.error

func _flush_draft() -> bool:
    if app_id!="chat": return true
    if not is_instance_valid(compose): return true
    # Native controls can update text before their deferred text_changed signal.
    # Closing in that same frame must still save the current editor document.
    if not draft_dirty and compose.text.sha256_text()==draft_content_hash: return true
    draft_dirty=true
    if draft_load_failed: draft_save_error=ERR_FILE_CORRUPT;draft_delay=2.0;return false
    var error:=_write_text(draft_path,compose.text,640)
    draft_save_error=error
    if error==OK: draft_dirty=false
    else:
        draft_delay=2.0
        if is_instance_valid(chat_status): chat_status.text="草稿保存失败，请保留窗口"
    return error==OK

func flush() -> bool:
    if _prepared:return true
    if is_instance_valid(document_browser) and not document_browser.flush():return false
    var note_ok:=true
    if is_instance_valid(editor) and (dirty or editor.text.sha256_text()!=note_content_hash):
        dirty=true
        save_error=ERR_FILE_CORRUPT if note_load_failed else _write_text(note_path,editor.text,65536)
        if is_instance_valid(status): status.text="已保存" if save_error==OK else "保存失败，请保留此窗口后重试"
        if save_error==OK: dirty=false
        else: save_delay=2.0;note_ok=false
    return _flush_draft() and note_ok

func pending_documents() -> Array[Dictionary]:
    if _prepared:return []
    # A queued Node cannot cancel its destruction. Its Root retains any failed
    # save as local text and CAS metadata before native controls are freed.
    var result: Array[Dictionary]=[]
    if is_instance_valid(document_browser):
        var document:Dictionary=document_browser.pending_document()
        if not document.is_empty():result.append(document)
    if is_instance_valid(editor) and (dirty or editor.text.sha256_text()!=note_content_hash):
        result.append({"kind":"notes","path":note_path,"text":editor.text,"maximum":65536,"fingerprint":note_fingerprint,"recovery_fingerprint":note_recovery_fingerprint,"load_failed":note_load_failed})
    if app_id=="chat" and is_instance_valid(compose) and (draft_dirty or compose.text.sha256_text()!=draft_content_hash):
        result.append({"kind":"draft","path":draft_path,"text":compose.text,"maximum":640,"fingerprint":draft_fingerprint,"recovery_fingerprint":draft_recovery_fingerprint,"load_failed":draft_load_failed})
    return result

func _exit_tree() -> void:
    # Native text changes can precede the deferred text_changed notification.
    # Children still exist here; a later Root exit cannot read a freed editor.
    _cancel_local_files_scan()
    if is_instance_valid(terminal_view): terminal_view.close_session()
    flush()

func _native_field_exiting() -> void:
    # A trusted UI remount can retire the field before the whole AppView.
    # Read the actual native document now; later the editor reference is freed.
    flush()
    native_field_retiring.emit()

func hit_regions() -> Array[Dictionary]:
    var regions: Array[Dictionary]=[]
    if not _node_live(self): return regions
    if _node_live(title_bar) and title_bar.visible:
        # Semantic references remain correct if a title Control is reordered.
        if _node_live(title_close_button): regions.append({"id":window_id,"role":"close","rect":title_close_button.get_global_rect()})
        if _node_live(title_expand_button): regions.append({"id":window_id,"role":"fullscreen","rect":title_expand_button.get_global_rect()})
        for button in [title_size_down,title_size_up,title_new_instance]:
            if _node_live(button) and button.visible: regions.append({"id":window_id,"role":"app_content","rect":button.get_global_rect()})
        # Native toolbar buttons retain GUI ownership. Only the caption is a
        # window drag target; a higher-priority bar must not swallow buttons.
        if _node_live(title_caption): regions.append({"id":window_id,"role":"window_bar","rect":title_caption.get_global_rect()})
    regions.append({"id":window_id,"role":"app_content","rect":get_global_rect()})
    return regions

# FVPROV1 97578 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIxNzgwZDJhMTQyODA0NmU0M2NhZGFhZTVlZTJkZDE3ODYwMjVkNTk1NDhjMmQxZjA1OGI3MjkwYTVhMTk1NjY4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2FwcGxpY2F0aW9uX3ZpZXcuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiIzZjU0YWU0NTg0ZjJiYzc4NDE1YzVlZmJjMzQyOTQzNDlhODgwMmNiMGE5Yjg1MjdmMzUxZjNjMDMyYTk5MjdkM2UxMjcwOWFhYjMzMjI3OTVhOGVmZDFlMmRjN2Q0MTQzMDlkZGRjZGYyMTk5YTE2ZTc0M2I5NTQ2YzAxMzYwZiJ9XX1d FVPROV1-END

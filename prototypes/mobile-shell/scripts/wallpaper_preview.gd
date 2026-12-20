# SPDX-License-Identifier: GPL-3.0-only
extends VBoxContainer
## A bounded live rendering of the same sky as Home. The preview owns no
## preferences and is only allocated while the page is on screen.
const Wallpaper=preload("res://scripts/dynamic_wallpaper.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Metrics=preload("res://scripts/gui_metrics.gd")
const ThemeTokens=preload("res://scripts/start_visual_tokens.gd")
const Styles=preload("res://scripts/mobile_theme.gd")
const Local=preload("res://scripts/localization.gd")
signal apply_requested(key:String)
var frame:=Control.new()
var mask:=Panel.new()
var photo:=TextureRect.new()
var title:=Label.new()
var source:=Label.new()
var rail:=preload("res://scripts/phone_settings_widgets.gd").ScaleRail.new()
var qubits:=Wallpaper.Field.MIN_QUBITS
var _saved_qubits:=Wallpaper.Field.MIN_QUBITS
var _dark:=true
var previous:=Button.new()
var next:=Button.new()
var apply:=Button.new()
var row:=HBoxContainer.new()
var gallery:Array=[]
var shown:=""
var browse_extra:=false
var _selected:=""
var _dp:=1.
var _reduce:=false
var _scroll:ScrollContainer
var _viewport:SubViewport
var _sky:Wallpaper
var _phase:=0.0
var _motion:Tween
var _contact:=-1
var _start:=Vector2.ZERO

# A touch-only Wayland seat can activate this view without wl_keyboard.enter.
# The shell owns foreground, coverage and display power. Standalone previews
# without an owner retain the normal native window check.
var motion_allowed:=Callable()

func _motion_live() -> bool:
    if motion_allowed.is_null():return get_window().has_focus()
    return motion_allowed.is_valid() and motion_allowed.call()

func _init() -> void:
    set_process(false)
    name="WallpaperPreview"
    add_child(frame)
    frame.resized.connect(_layout)
    frame.gui_input.connect(_swipe)
    frame.mouse_filter=MOUSE_FILTER_PASS
    frame.add_child(mask)
    mask.clip_children=CLIP_CHILDREN_ONLY
    mask.mouse_filter=MOUSE_FILTER_IGNORE
    mask.add_child(photo)
    photo.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    photo.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    photo.mouse_filter=MOUSE_FILTER_IGNORE
    add_child(row)
    for button in [previous,next]:
        button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        button.focus_mode=FOCUS_NONE
    previous.name="PreviousWallpaper";previous.accessibility_name="上一张壁纸"
    next.name="NextWallpaper";next.accessibility_name="下一张壁纸"
    previous.pressed.connect(_cycle.bind(-1))
    next.pressed.connect(_cycle.bind(1))
    title.size_flags_horizontal=SIZE_EXPAND_FILL
    title.clip_text=true
    title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    title.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    title.add_theme_font_override("font",ThemeTokens.emphasis_font())
    var copy:=VBoxContainer.new()
    copy.size_flags_horizontal=SIZE_EXPAND_FILL
    copy.size_flags_vertical=SIZE_SHRINK_CENTER
    copy.add_theme_constant_override("separation",0)
    copy.add_child(title)
    source.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    source.clip_text=true
    source.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    source.text="AetherLang · 量子模拟"
    source.add_theme_font_override("font",ThemeTokens.body_font())
    source.modulate.a=.8
    source.hide()
    copy.add_child(source)
    for child in [previous,copy,next]:row.add_child(child)
    rail.use_qubit_steps()
    rail.hide()
    add_child(rail)
    rail.previewed.connect(_preview_count)
    rail.settled.connect(_settle_count)
    apply.name="ApplyWallpaper"
    add_child(apply)
    apply.pressed.connect(func():
        if not apply.disabled and not rail.held and is_visible_in_tree() and shown in gallery:
            apply_requested.emit(shown))
    visibility_changed.connect(_visibility)

func setup(parent_scroll:ScrollContainer) -> void:
    _scroll=parent_scroll
    _scroll.resized.connect(_layout)

func _ready() -> void:
    get_viewport().size_changed.connect(_layout)

func sync(dp:float,reduced:bool,selected:String,count:=Wallpaper.Field.MIN_QUBITS,dark:=true) -> void:
    _dp=dp
    _reduce=reduced
    _dark=dark
    if not Wallpaper.Field.valid_count(count):count=Wallpaper.Field.MIN_QUBITS
    if _saved_qubits!=count or not is_visible_in_tree():qubits=count
    _saved_qubits=count
    _selected=Wallpaper.displayed(selected)
    gallery=Wallpaper.choices()
    if selected.begins_with("photo:"):gallery.append(selected)
    if not shown in gallery or not is_visible_in_tree():shown=_selected
    Metrics.constant(self,"separation",11,dp)
    Metrics.constant(row,"separation",8,dp)
    Metrics.font_size(title,"font_size",18,dp)
    Metrics.font_size(source,"font_size",12,dp)
    Metrics.minimum(rail,Vector2(0,49),dp)
    Metrics.minimum(previous,Vector2.ONE*46.,dp)
    Metrics.minimum(next,Vector2.ONE*46.,dp)
    Metrics.minimum(apply,Vector2(0,48),dp)
    previous.icon=Icons.symbol("back",roundi(22.*dp))
    next.icon=Icons.symbol("next",roundi(22.*dp))
    Metrics.stylebox(mask,"panel",Styles.flat(Color.WHITE,ThemeTokens.WINDOW_RADIUS,0),dp)
    if is_visible_in_tree():
        _layout()
        _present()

func _visibility() -> void:
    _contact=-1
    if not is_visible_in_tree():
        set_process(false)
        if _motion!=null and _motion.is_valid():_motion.kill()
        photo.texture=null
        photo.modulate.a=1.
        if is_instance_valid(_viewport):_viewport.queue_free()
        _viewport=null;_sky=null
        return
    if _selected.is_empty() or _sky!=null:return
    qubits=_saved_qubits
    shown=_selected
    # Open the collection being browsed without persisting a preview.
    if row.visible and Wallpaper.Gallery.has(_selected)!=browse_extra:
        for item:String in gallery:
            if Wallpaper.Gallery.has(item)==browse_extra:
                shown=item
                break
    _viewport=SubViewport.new()
    _sky=Wallpaper.new(_viewport)
    var world:=Environment.new()
    world.background_mode=Environment.BG_SKY
    world.tonemap_mode=Environment.TONE_MAPPER_ACES
    world.sky=Sky.new()
    world.sky.radiance_size=Sky.RADIANCE_SIZE_32
    world.sky.process_mode=Sky.PROCESS_MODE_INCREMENTAL
    world.sky.sky_material=_sky.material
    _viewport.own_world_3d=true
    _viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
    _viewport.gui_disable_input=true
    add_child(_viewport)
    var camera:=Camera3D.new()
    camera.environment=world
    _viewport.add_child(camera)
    camera.current=true
    photo.texture=_viewport.get_texture()
    _layout()
    _present()

func _present() -> void:
    if _sky==null:return
    if not _sky.select(shown,qubits):
        shown="silk"
        _sky.select(shown)
    title.text=Wallpaper.WALLS.get(shown,"照片")
    source.visible=row.visible and Wallpaper.simulated(_sky.kind)
    rail.visible=source.visible and Wallpaper.is_field(shown)
    if Wallpaper.Gallery.has(shown):
        source.text="Aether Veil · 8 量子比特" if Wallpaper.Gallery.SPATIAL.has(shown) else "Aether Veil · 14 量子比特"
    else:source.text="AetherLang · 量子模拟"
    if rail.visible:rail.sample(_dp,_dark,_reduce,qubits)
    _caption(qubits)
    _layout()
    _viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
    set_process(not _reduce and not shown.begins_with("photo:"))

func _caption(count:int) -> void:
    if Wallpaper.is_field(shown):title.text=Local.text(Wallpaper.WALLS[shown]+" · %d 量子比特")%count
    apply.disabled=shown==_selected and (not Wallpaper.is_field(shown) or count==_saved_qubits)
    apply.text="当前壁纸" if apply.disabled else "应用壁纸"

func _preview_count(count:int) -> void:
    if _sky==null or not Wallpaper.is_field(shown) or not rail.is_visible_in_tree():return
    if not _sky.select(shown,count,not _reduce and _motion_live()):return
    _caption(count)
    _viewport.render_target_update_mode=SubViewport.UPDATE_ONCE

func _settle_count(count:int) -> void:
    if _sky==null or not rail.is_visible_in_tree() or not Wallpaper.Field.valid_count(count):return
    qubits=count
    rail.sample(_dp,_dark,_reduce,count)
    _preview_count(count)

func _layout() -> void:
    if _sky==null or not is_instance_valid(_scroll):return
    var natural:=get_viewport().get_visible_rect().size
    if natural.x<1. or natural.y<1.:return
    var width:=maxf(1.,_scroll.size.x-8.*_dp)
    var height:=minf(maxf(148.*_dp,_scroll.size.y-(254. if rail.visible else 194.)*_dp),width*natural.y/natural.x)
    frame.custom_minimum_size=Vector2(0.,floorf(height))
    var fit:=minf(maxf(frame.size.x,2.)/natural.x,height/natural.y)
    mask.size=(natural*fit).round().max(Vector2(2,2))
    mask.position=((frame.size-mask.size)*.5).floor()
    var pixels:=(mask.size*minf(1.,900./maxf(mask.size.x,mask.size.y))).round().max(Vector2(2,2))
    if _viewport.size!=Vector2i(pixels):
        _viewport.size=Vector2i(pixels)
        _sky.set_view(pixels,0.)
        _viewport.render_target_update_mode=SubViewport.UPDATE_ONCE

func _cycle(direction:int) -> void:
    if not is_visible_in_tree() or _sky==null:return
    shown=gallery[posmod(gallery.find(shown)+direction,gallery.size())]
    _present()
    if _motion!=null and _motion.is_valid():_motion.kill()
    photo.modulate.a=1.
    if not _reduce:
        photo.modulate.a=.5
        _motion=create_tween()
        _motion.tween_property(photo,"modulate:a",1.,.19).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _swipe(event:InputEvent) -> void:
    var touch:=event is InputEventScreenTouch
    if not touch and (not event is InputEventMouseButton or event.button_index!=MOUSE_BUTTON_LEFT):return
    var id:int=event.index if touch else -2
    if event.pressed and _contact==-1:
        _contact=id;_start=event.position
    elif _contact==id and not event.pressed:
        _contact=-1
        if event.canceled:return
        var delta:Vector2=event.position-_start
        if absf(delta.x)>maxf(36.*_dp,absf(delta.y)*1.4):_cycle(1 if delta.x<0 else -1)

func _process(delta:float) -> void:
    if _sky==null or not is_visible_in_tree() or not _motion_live():return
    _phase+=minf(.10,delta)
    if _phase<1./24.:return
    _sky.advance(_phase,true,false)
    _phase=0.0
    _viewport.render_target_update_mode=SubViewport.UPDATE_ONCE

# FVPROV1 10297 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI4NDM5YTY2NDA2YzQ3OGRiMGY1ZmQ0MTdiMjA1MGNkZTcwMzhlODEwZDcxMmE1YjJjYzhmMGRmM2U2ODYzMzA0IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NjcmlwdHMvd2FsbHBhcGVyX3ByZXZpZXcuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiIzMjFjYzIwZGVkNDdkMGU2ZjY3MGJmZjU4ZTI1N2E5NTcyOTk4YWQ4MGM2NmYwNDAzOGQ2NDVmM2E5ZDIwZjhkMmZlMjRhOWQzNWFiNTE5Y2UyY2ZlNTQzNDJmNTE5MWQxZDJlZjU0YmYxMzM1ZjI2N2Y1NGQzNmRlY2MxZWQwZiJ9XX1d FVPROV1-END

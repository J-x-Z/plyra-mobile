# SPDX-License-Identifier: GPL-3.0-only
extends ColorRect
## Visible only while a native application has not produced its first window.
## Keep touch ownership with the shell. A launch may finish between down/up.
const Lens=preload("res://scripts/liquid_bar.gd")
const Icons=preload("res://scripts/desktop_icons.gd")
const Tokens=preload("res://scripts/start_visual_tokens.gd")
signal cancelled
var lens:=Lens.new()
var title:=Label.new()
var icon:=TextureRect.new()
var initial:=Label.new()
var status:=Label.new()
var cancel:Button
var dp:=1.0
var contact:=""
var sweep:=0.0
var _animate:=false

func _init() -> void:
    name="OpeningApplication"
    color=Color(.025,.033,.08,.39)
    mouse_filter=MOUSE_FILTER_IGNORE
    add_child(lens)
    for node in [icon,initial,title,status]:
        node.mouse_filter=MOUSE_FILTER_IGNORE
        lens.add_child(node)
    icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    icon.texture_filter=TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    for label in [initial,title,status]:
        label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        label.add_theme_font_override("font",Tokens.emphasis_font() if label!=status else Tokens.body_font())
        label.add_theme_color_override("font_color",Color.WHITE)
        label.add_theme_color_override("font_shadow_color",Color(0,.0,.02,.4))
        label.clip_text=true
        label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    title.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
    initial.auto_translate_mode=AUTO_TRANSLATE_MODE_DISABLED
    status.text="正在打开…"
    cancel=lens.add_button("Cancel","","取消",func():
        if visible:cancelled.emit())
    cancel.text="取消"
    cancel.toggle_mode=true
    cancel.mouse_filter=MOUSE_FILTER_IGNORE
    dismiss()

func _ready() -> void:
    # Godot enables an overridden _process as the node enters the tree,
    # after _init's dismiss(). A hidden sweep still dirties the entire frame.
    visibility_changed.connect(_sync_sweep)
    _sync_sweep()

func _sync_sweep() -> void:
    set_process(_animate and is_visible_in_tree())

func present(area:Rect2,density:float,prefs:Dictionary,key:String,app_name:String,texture:Texture2D) -> void:
    contact=""
    dp=clampf(minf(density,minf(area.size.y/244.0,area.size.x/248.0)),.5,4.0)
    position=Vector2.ZERO
    size=get_viewport_rect().size
    icon.texture=texture if texture!=null else Icons.badge(key)
    initial.text="" if texture!=null else app_name.strip_edges().left(1).to_upper()
    title.text=app_name
    lens.size=Vector2(minf(264*dp,area.size.x-22*dp),232*dp).round()
    lens.position=(area.position+(area.size-lens.size)*.5).round()
    lens.style(dp,prefs,Tokens.PANEL_RADIUS)
    lens.scale=Vector2.ONE
    icon.position=Vector2(lens.size.x*.5-34*dp,22*dp).round()
    icon.size=Vector2.ONE*68*dp
    initial.position=icon.position;initial.size=icon.size
    initial.add_theme_font_size_override("font_size",roundi(30*dp))
    title.position=Vector2(16,100)*dp;title.size=Vector2(lens.size.x-32*dp,28*dp)
    title.add_theme_font_size_override("font_size",roundi(21*dp))
    status.position=Vector2(0,128)*dp;status.size=Vector2(lens.size.x,22*dp)
    status.add_theme_font_size_override("font_size",roundi(14*dp))
    cancel.position=Vector2(16,166)*dp
    cancel.size=Vector2(lens.size.x-32*dp,50*dp)
    Lens.update_button(cancel,dp)
    for state in ["normal","hover","pressed","focus"]:
        var skin:=StyleBoxFlat.new()
        skin.set_corner_radius_all(roundi(Tokens.ROW_RADIUS*dp))
        skin.bg_color=Color(1,1,1,.23 if state in ["pressed","focus"] else .15)
        cancel.add_theme_stylebox_override(state,skin)
    sweep=0.0
    lens.lens.set_shader_parameter("sweep",0.0)
    _animate=not prefs.reduce_motion
    show()
    _sync_sweep()

func dismiss() -> void:
    _animate=false
    contact=""
    hide()
    set_process(false)
    icon.texture=null
    cancel.set_pressed_no_signal(false)
    if cancel.has_focus():cancel.release_focus()

func _process(delta:float) -> void:
    sweep=fposmod(sweep+delta*.72,1.0)
    lens.set_sweep(sweep)

# Swallow the entire cancel sequence, even if a finger slides off the button.
# Other pointers stay with the existing edge-back recognizer.
func handle(event:InputEvent) -> bool:
    if not visible:return false
    if event is InputEventKey:
        if event.pressed and not event.echo and event.keycode==KEY_TAB:
            cancel.grab_focus()
            return true
        if cancel.has_focus() and event.pressed and not event.echo and event.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
            cancelled.emit()
            return true
        return false
    var key:=""
    var down:=false
    var up:=false
    var aborted:=false
    if event is InputEventScreenTouch or event is InputEventScreenDrag:
        key="touch-%d"%event.index
        if event is InputEventScreenTouch:
            aborted=event.canceled
            down=event.pressed and not aborted
            up=not event.pressed or aborted
    elif event is InputEventMouseButton or event is InputEventMouseMotion:
        key="mouse"
        if event is InputEventMouseButton:
            if event.button_index!=MOUSE_BUTTON_LEFT:return false
            aborted=event.canceled
            down=event.pressed and not aborted
            up=not event.pressed or aborted
    else:return false
    var inside:=cancel.get_global_rect().has_point(event.position)
    if down and inside and contact.is_empty(): contact=key
    if key!=contact:return false
    cancel.set_pressed_no_signal(inside and not up)
    if up:
        contact=""
        if inside and not aborted:cancelled.emit()
    return true

# FVPROV1 5811 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI1NmZhZTY4MjA5OGQ5ZjNhZmI1MGQzODZlYjcxOGIyNzRlOGI5NzEzZDNiNTZkZWE3OTc4NjViOGZjYWMwMzg4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL2xhdW5jaF9jYXJkLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiZjA4NzgwMWE5MTliYzViZTU0OGMzZmZkNTM3NmMyY2Q0MTVhMjJkOWFhYzY0YzliNWFiOTMyYmFiMzAxZjU5ZWExZGYzZWUwYjIzODMyZThjMDg1OWE0ZTg5YzExOWEwNjljYzBlNDk5ZTMwOTc3YmRlNjllNDBlZDM1MzU3MGMifV19XQ== FVPROV1-END

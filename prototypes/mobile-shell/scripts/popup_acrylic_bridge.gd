# SPDX-License-Identifier: GPL-3.0-only
extends Node
## Embedded Windows own separate viewport backbuffers. Frost their parent UI
## immediately below Godot's embedded-window canvas, then draw popup text above.
## No input, Window ownership or popup lifecycle decisions are made here.
const Acrylic=preload("res://scripts/ui_acrylic.gd")
# Godot 6b1d9928d, scene/main/viewport.h:227, SUBWINDOW_CANVAS_LAYER = 1024.
const BACKDROP_LAYER:=1023
var _context: Callable
var _popups: Dictionary={}
var _layer: CanvasLayer
var _surface: PanelContainer
var _active: WeakRef
var _original_style: StyleBox
var _transparent_style: StyleBox
var _had_override:=false
var _original_transparent:=true
var _original_transparent_bg:=true
var _signature: Array=[]
var _state:="inactive"

func bind_context(provider: Callable) -> void:
    _context=provider
    set_process(false)

func track(popup: Popup) -> void:
    var identity:=popup.get_instance_id()
    if _popups.has(identity): return
    _popups[identity]=weakref(popup)
    popup.visibility_changed.connect(_visibility_changed)
    popup.about_to_popup.connect(_about_to_popup)
    popup.tree_exiting.connect(_forget.bind(identity),CONNECT_ONE_SHOT)
    if popup.visible: _visibility_changed()

func _about_to_popup() -> void:
    # about_to_popup precedes visible/embedded registration and native layout.
    # Wait until it is legal to inspect that layout; never change focus here.
    set_process(true)
    _refresh.call_deferred()

func _visibility_changed() -> void:
    if not is_inside_tree(): return
    _refresh()
    set_process(not _visible_popups().is_empty())

func _forget(identity: int) -> void:
    # A live popup can leave and later rejoin the tree after reparenting.
    if _popups.has(identity):
        var popup:Popup=_popups[identity].get_ref()
        if is_instance_valid(popup):
            if popup.visibility_changed.is_connected(_visibility_changed):popup.visibility_changed.disconnect(_visibility_changed)
            if popup.about_to_popup.is_connected(_about_to_popup):popup.about_to_popup.disconnect(_about_to_popup)
    _popups.erase(identity)
    _refresh()
    set_process(not _visible_popups().is_empty())

func _visible_popups() -> Array[Popup]:
    var result: Array[Popup]=[]
    for reference: WeakRef in _popups.values():
        var popup: Popup=reference.get_ref() as Popup
        if is_instance_valid(popup) and popup.is_inside_tree() and not popup.is_queued_for_deletion() and popup.visible:
            result.append(popup)
    return result

func _process(_delta: float) -> void:
    _refresh()

func _ensure_surface() -> void:
    if is_instance_valid(_surface): return
    _layer=CanvasLayer.new();_layer.name="EmbeddedPopupAcrylicLayer";_layer.layer=BACKDROP_LAYER
    add_child(_layer)
    _surface=PanelContainer.new();_surface.name="EmbeddedPopupAcrylic"
    _surface.mouse_filter=Control.MOUSE_FILTER_IGNORE
    _surface.focus_mode=Control.FOCUS_NONE
    _surface.clip_contents=true
    var clear:=StyleBoxFlat.new();clear.bg_color=Color.TRANSPARENT
    _surface.add_theme_stylebox_override("panel",clear)
    _layer.add_child(_surface)
    Acrylic.install(_surface)
    _layer.visible=false

func _restore_popup() -> void:
    var popup: Popup=_active.get_ref() as Popup if _active!=null else null
    if is_instance_valid(popup) and popup.is_inside_tree():
        # Another owner may have changed its style while it was open. Restore
        # only the exact visual override this bridge installed.
        if popup.get_theme_stylebox("panel")==_transparent_style:
            if _had_override: popup.add_theme_stylebox_override("panel",_original_style)
            else: popup.remove_theme_stylebox_override("panel")
        popup.transparent=_original_transparent
        popup.transparent_bg=_original_transparent_bg
    _active=null;_original_style=null;_transparent_style=null;_signature.clear()

func _clear_surface(reason: String) -> void:
    if is_instance_valid(_layer): _layer.visible=false
    _restore_popup()
    _state=reason

func _refresh() -> void:
    if not is_inside_tree() or is_queued_for_deletion(): return
    var context: Dictionary={}
    if _context.is_valid():
        var value: Variant=_context.call()
        if value is Dictionary: context=value
    if not bool(context.get("available",false)):
        _clear_surface("background")
        return
    var visible_popups:=_visible_popups()
    if visible_popups.is_empty():
        _clear_surface("inactive")
        return
    # Existing built-in menus are single-level. Do not claim correct parent
    # popup blur for nested menus, which render on the separate 1024 canvas.
    if visible_popups.size()!=1:
        _clear_surface("multiple_popups_readable_fallback")
        return
    var popup: Popup=visible_popups[0]
    if not popup.is_embedded() or popup.get_parent()==null or popup.get_parent().get_viewport()!=get_viewport():
        _clear_surface("independent_viewport_readable_fallback")
        return
    var current: Popup=_active.get_ref() as Popup if _active!=null else null
    if current!=popup:
        _restore_popup()
        var style:=popup.get_theme_stylebox("panel")
        if not style is StyleBoxFlat:
            _clear_surface("unsupported_style_readable_fallback")
            return
        _active=weakref(popup)
        _original_style=style
        _had_override=popup.has_theme_stylebox_override("panel")
        _original_transparent=popup.transparent
        _original_transparent_bg=popup.transparent_bg
        _transparent_style=style.duplicate()
        (_transparent_style as StyleBoxFlat).bg_color=Color.TRANSPARENT
        popup.add_theme_stylebox_override("panel",_transparent_style)
        popup.transparent=true
        popup.transparent_bg=true
    elif popup.get_theme_stylebox("panel")!=_transparent_style:
        # A theme owner replaced the style. Rebind without retaining stale
        # layout metrics or silently overwriting the owner's new resource.
        _restore_popup()
        _refresh()
        return
    _ensure_surface()
    var rect:=Rect2(Vector2(popup.position),Vector2(popup.size))
    if popup is PopupPanel:
        # PopupPanel keeps an internal Panel inset for its own shadow margins.
        # Align the frost with that panel rather than painting the shadow area.
        for child in popup.get_children(true):
            if child is Panel:
                rect.position+=child.position*popup.content_scale_factor
                rect.size=child.size*popup.content_scale_factor
                break
    if not rect.is_finite() or not rect.has_area():
        _clear_surface("pending_layout")
        return
    var style: StyleBoxFlat=_original_style as StyleBoxFlat
    var radius:=0.0
    for corner in [CORNER_TOP_LEFT,CORNER_TOP_RIGHT,CORNER_BOTTOM_LEFT,CORNER_BOTTOM_RIGHT]:
        radius=maxf(radius,float(style.get_corner_radius(corner))*popup.content_scale_factor)
    var dark:=bool(context.get("dark",false))
    # Terminal menus intentionally inherit their own dark Theme even when the
    # shell uses light acrylic; preserve that foreground contrast.
    if popup is PopupMenu and style.bg_color.a>0.0:
        dark=style.bg_color.get_luminance()<0.4
    var reduced:=bool(context.get("reduce_transparency",false))
    var signature: Array=[rect,dark,reduced,radius]
    if signature!=_signature:
        _surface.position=rect.position;_surface.size=rect.size
        Acrylic.configure(_surface,dark,reduced,radius,1.0)
        _signature=signature
    _layer.visible=true
    _state="opaque" if reduced else "acrylic"

func snapshot() -> Dictionary:
    return {"state":_state,"visible":is_instance_valid(_layer) and _layer.visible,
        "rect":_surface.get_global_rect() if is_instance_valid(_surface) else Rect2(),
        "visible_popups":_visible_popups().size(),"canvas_layer":BACKDROP_LAYER}

func _exit_tree() -> void:
    _clear_surface("removed")
    _context=Callable()
    _popups.clear()

# FVPROV1 7985 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJhYjlmYzNjNGM4NmJhNGM3MTE4NWY3ZTUxMGY1ZDMzNDM1YzU1ODU1N2E1MDhlYWE2N2JiZGNhMzc1MzczYzMyIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3BvcHVwX2FjcnlsaWNfYnJpZGdlLmdkIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiMGFiZTE0YWEyNjk2NmQzNmE2YTMyNzhjMzFmMmM5NDI4ZmM3ZTIzOTk0ZjUyYTk3NTI5Yjc0NGY1ZDY1OGI0NTM1Y2I5ZGZmNDYzZGUyYzljMWUxZDM1ZTM5YTYwZDVkM2IwODVlODYzYzQwMDUwN2RiNjA3ZGFiNjdiNWFmMDgifV19XQ== FVPROV1-END

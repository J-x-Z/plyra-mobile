# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Attach once per UI surface, never to text or every button in a subtree.
## A non-Control holder cannot enter a Container's minimum-size/layout pass.
const SHADER = preload("res://shaders/ui_acrylic.gdshader")
const HOLDER_NAME := "UIAcrylicSurface"
const BACKDROP_NAME := "AcrylicBackdrop"
const TRANSMISSION := 0.35
const OPACITY := 1.0 - TRANSMISSION
const LIGHT := Color("f6f6fb")
const DARK := Color("14151c")

static func base_color(dark: bool = false, reduced: bool = false) -> Color:
    var result: Color = DARK if dark else LIGHT
    result.a = 1.0 if reduced else OPACITY
    return result

static func install(panel: Control, dark: bool = false, reduced: bool = false, radius: float = 0.0, gui_scale: float = 1.0) -> ColorRect:
    var holder := panel.get_node_or_null(HOLDER_NAME) as Node2D
    if holder == null:
        holder = Node2D.new()
        holder.name = HOLDER_NAME
        panel.add_child(holder, false, Node.INTERNAL_MODE_FRONT)
        var copy := BackBufferCopy.new()
        copy.name = "BackdropCopy"
        copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
        holder.add_child(copy)
        var backdrop := ColorRect.new()
        backdrop.name = BACKDROP_NAME
        backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
        backdrop.focus_mode = Control.FOCUS_NONE
        var material := ShaderMaterial.new()
        material.shader = SHADER
        backdrop.material = material
        holder.add_child(backdrop)
        # Explicit geometry: anchors on a Node2D parent use the viewport instead.
        panel.resized.connect(func(): _resize(panel))
    configure(panel, dark, reduced, radius, gui_scale)
    return holder.get_node(BACKDROP_NAME) as ColorRect

static func _cached(object: Object, key: StringName) -> Variant:
    # Godot logs a missing-key error when get_meta receives a null default.
    return object.get_meta(key) if object.has_meta(key) else null

static func _resize(panel: Control) -> void:
    var backdrop := panel.get_node_or_null(HOLDER_NAME + "/" + BACKDROP_NAME) as ColorRect
    if backdrop == null: return
    if backdrop.position != Vector2.ZERO: backdrop.position = Vector2.ZERO
    if backdrop.size != panel.size: backdrop.size = panel.size
    var material := backdrop.material as ShaderMaterial
    # Container layout and input previews can configure the same surface many
    # times. Unchanged dimensions must not invalidate its GPU uniform buffer.
    if _cached(backdrop, "acrylic_size") != panel.size or _cached(backdrop, "acrylic_size_material") != material:
        material.set_shader_parameter("surface_size", panel.size)
        backdrop.set_meta("acrylic_size", panel.size)
        backdrop.set_meta("acrylic_size_material", material)

static func _theme_sources(panel: Control) -> Array:
    var sources: Array=[]
    var node: Node=panel
    while node!=null:
        if node is Control or node is Window:
            if node.theme!=null: sources.append(node.theme)
        node=node.get_parent()
    return sources

static func configure(panel: Control, dark: bool = false, reduced: bool = false, radius: float = 0.0, gui_scale: float = 1.0) -> void:
    if _cached(panel, "plyra_acrylic_reduced") != reduced: panel.set_meta("plyra_acrylic_reduced", reduced)
    var holder := panel.get_node_or_null(HOLDER_NAME) as Node2D
    if holder == null:
        install(panel, dark, reduced, radius, gui_scale)
        return
    # Preserve authored padding, stroke and corners. Do not apply a second 65%
    # fill over the shader's 65% tint. Reapply after a caller replaces its Theme;
    # no theme_changed signal is connected, so this cannot recurse.
    var style := panel.get_theme_stylebox("panel")
    var previous_style: Variant=_cached(holder, "acrylic_style")
    var themes:=_theme_sources(panel)
    var inherited: bool=bool(holder.get_meta("acrylic_style_inherited", false))
    if style==previous_style and _cached(holder, "acrylic_themes")!=themes and inherited and panel.has_theme_stylebox_override("panel"):
        # Our prepared copy must not mask a newly selected ancestor Theme.
        # Explicit authored overrides, however, retain their own geometry.
        panel.remove_theme_stylebox_override("panel")
        style=panel.get_theme_stylebox("panel")
    var fill := base_color(dark, true) if reduced else Color.TRANSPARENT
    var style_changed: bool = style != previous_style
    if style_changed: inherited=not panel.has_theme_stylebox_override("panel")
    if style is StyleBoxFlat and (style_changed or style.bg_color != fill):
        # A replacement Theme/StyleBox still needs preparation. Preserve its
        # authored padding and border rather than caching only the arguments.
        style = style.duplicate() as StyleBox
        style.bg_color = fill
        panel.add_theme_stylebox_override("panel", style)
    if _cached(holder, "acrylic_style") != style: holder.set_meta("acrylic_style", style)
    if _cached(holder, "acrylic_themes")!=themes: holder.set_meta("acrylic_themes", themes)
    if _cached(holder, "acrylic_style_inherited")!=inherited: holder.set_meta("acrylic_style_inherited", inherited)
    var copy := holder.get_node("BackdropCopy") as BackBufferCopy
    var copy_mode := BackBufferCopy.COPY_MODE_DISABLED if reduced else BackBufferCopy.COPY_MODE_VIEWPORT
    if copy.copy_mode != copy_mode: copy.copy_mode = copy_mode
    var backdrop := holder.get_node(BACKDROP_NAME) as ColorRect
    if backdrop.visible == reduced: backdrop.visible = not reduced
    var material := backdrop.material as ShaderMaterial
    var graphite:=bool(panel.get_meta("phone_graphite",false))
    var signature: Array = [dark, reduced, maxf(0.0, radius), clampf(gui_scale, 0.5, 4.0),graphite]
    if _cached(holder, "acrylic_signature") != signature or _cached(holder, "acrylic_material") != material:
        var tint:=Color("121516") if dark else Color("f4f4ef")
        material.set_shader_parameter("base_color",tint if graphite else base_color(dark, true))
        material.set_shader_parameter("graphite",graphite)
        material.set_shader_parameter("background_transmission", TRANSMISSION)
        material.set_shader_parameter("corner_radius", signature[2] * signature[3])
        material.set_shader_parameter("density",signature[3])
        holder.set_meta("acrylic_signature", signature)
        holder.set_meta("acrylic_material", material)
    _resize(panel)

static func backdrop(panel: Control) -> ColorRect:
    return panel.get_node_or_null(HOLDER_NAME + "/" + BACKDROP_NAME) as ColorRect

# FVPROV1 6595 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI0MzVhODY4NGFiMDM3ZDFjNTJjNWZiYjUzODZiMmRkNWU2MWZiMTk1NTc0MmJlODZhMDA3YWQ5YWZjYTM4NjI0IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3VpX2FjcnlsaWMuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI1Mjc5ZmM0Y2EzMmY0ZWMzY2U5MDM2ZThhZDhkNWNkZWQwZGZjZjAzOWU0ODk5ZTU3OTA3NjUzODNiNjBhZjU0YWJkMjg0ODYwYzY2NDM1NWIwNzcwNmNmYTkyMzkyODNkOWIzMTY3OWNiNTgyMmE0MTE2YzYyZTVhOTZhZDgwOSJ9XX1d FVPROV1-END

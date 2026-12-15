# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Authored GUI units become viewport pixels exactly once. Never scales a Node,
## world geometry, display Insets, hit coordinates or already measured font size.
const MINIMUM_META := "plyra_gui_minimum_dp_v1"
const CONSTANT_META := "plyra_gui_constants_dp_v1"
const FONT_META := "plyra_gui_fonts_dp_v1"
const STYLE_META := "plyra_gui_styles_dp_v1"
const THEME_BASE_META := "plyra_gui_theme_base_v1"
const STYLE_BASE_META := "plyra_gui_style_base_v1"

static func density(value: float) -> float:
    return clampf(value, 0.5, 4.0) if is_finite(value) else 1.0

const DISPLAY_SIZES:=[90,100,110,120]

# On a fullscreen phone Weston may expose a logical-sized viewport, or a
# framebuffer-sized one with scale 1. Use actual client pixels exactly once.
# A supplied geometry sample always owns its base density.
static func ui_density(size:Vector2,base:float,percent:int,handheld:=false) -> float:
    if not size.is_finite() or minf(size.x,size.y)<=0 or not is_finite(base) or base<.5 or base>4:return base
    if handheld:
        var short_side:=minf(size.x,size.y)
        var nominal:=maxf(1.0,roundf(short_side/424.0*8.0)/8.0)
        base=density(nominal)
    if not percent in DISPLAY_SIZES or percent==100:return base
    # Very short windows must retain a reachable control to restore Standard.
    var maximum:=maxf(base,minf(size.x/320.0,size.y/288.0))
    return density(minf(maximum,base*float(percent)/100.0))

static func px(value: float, scale: float) -> int:
    return int(round(value * density(scale)))

static func minimum(control: Control, authored: Vector2, scale: float) -> void:
    control.set_meta(MINIMUM_META, authored)
    control.custom_minimum_size = authored * density(scale)

static func constant(control: Control, key: String, authored: int, scale: float) -> void:
    var values: Dictionary = control.get_meta(CONSTANT_META, {}).duplicate()
    values[key] = authored; control.set_meta(CONSTANT_META, values)
    control.add_theme_constant_override(key, px(authored, scale))

static func font_size(control: Control, key: String, authored: int, scale: float) -> void:
    var values: Dictionary = control.get_meta(FONT_META, {}).duplicate()
    values[key] = authored; control.set_meta(FONT_META, values)
    control.add_theme_font_size_override(key, maxi(1, px(authored, scale)))

static func stylebox(control: Control, key: String, authored: StyleBox, scale: float) -> void:
    var values: Dictionary = control.get_meta(STYLE_META, {}).duplicate()
    values[key] = authored; control.set_meta(STYLE_META, values)
    control.add_theme_stylebox_override(key, scaled_stylebox(authored, scale))

static func apply_tracked(node: Node, scale: float) -> void:
    if node is Control:
        if node.has_meta(MINIMUM_META): node.custom_minimum_size = node.get_meta(MINIMUM_META) * density(scale)
        var constants: Dictionary = node.get_meta(CONSTANT_META, {})
        for key in constants: node.add_theme_constant_override(key, px(constants[key], scale))
        var fonts: Dictionary = node.get_meta(FONT_META, {})
        for key in fonts: node.add_theme_font_size_override(key, maxi(1, px(fonts[key], scale)))
        var styles: Dictionary = node.get_meta(STYLE_META, {})
        for key in styles: node.add_theme_stylebox_override(key, scaled_stylebox(styles[key], scale))
    for child in node.get_children(): apply_tracked(child, scale)

static func scaled_stylebox(style: StyleBox, scale: float) -> StyleBox:
    var base: StyleBox = style.get_meta(STYLE_BASE_META, style)
    var result: StyleBox = base.duplicate()
    result.set_meta(STYLE_BASE_META, base)
    for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
        var margin := base.get_content_margin(side)
        if margin >= 0: result.set_content_margin(side, margin * density(scale))
    if base is StyleBoxFlat and result is StyleBoxFlat:
        for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
            result.set_border_width(side, px(base.get_border_width(side), scale))
            result.set_expand_margin(side, base.get_expand_margin(side) * density(scale))
        for corner in [CORNER_TOP_LEFT, CORNER_TOP_RIGHT, CORNER_BOTTOM_RIGHT, CORNER_BOTTOM_LEFT]:
            result.set_corner_radius(corner, px(base.get_corner_radius(corner), scale))
        result.shadow_size = px(base.shadow_size, scale)
        result.shadow_offset = base.shadow_offset * density(scale)
    return result

static func scaled_theme(theme: Theme, scale: float) -> Theme:
    var base: Theme = theme.get_meta(THEME_BASE_META, theme)
    var result: Theme = base.duplicate()
    result.set_meta(THEME_BASE_META, base)
    result.default_font_size = maxi(1, px(base.default_font_size, scale))
    var styles: Dictionary = {}
    var icons: Dictionary = {}
    for type in base.get_type_list():
        for key in base.get_font_size_list(type): result.set_font_size(key, type, maxi(1, px(base.get_font_size(key, type), scale)))
        for key in base.get_constant_list(type):
            if key not in ["modulate_arrow", "center_grabber"]: result.set_constant(key, type, px(base.get_constant(key, type), scale))
        for key in base.get_stylebox_list(type):
            var source := base.get_stylebox(key, type)
            var id := source.get_instance_id()
            if not styles.has(id): styles[id] = scaled_stylebox(source, scale)
            result.set_stylebox(key, type, styles[id])
        for key in base.get_icon_list(type):
            var source := base.get_icon(key, type)
            var id := source.get_instance_id()
            if not icons.has(id):
                var image := source.get_image()
                if image == null or image.is_empty(): icons[id] = source
                else:
                    image.resize(maxi(1, px(image.get_width(), scale)), maxi(1, px(image.get_height(), scale)), Image.INTERPOLATE_LANCZOS)
                    icons[id] = ImageTexture.create_from_image(image)
            result.set_icon(key, type, icons[id])
    return result

# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Mobile-only policy around the independently versioned Terminal component.
const Acrylic=preload("res://scripts/ui_acrylic.gd")
const ThemeFactory=preload("res://scripts/mobile_theme.gd")
const NativeEdit=preload("res://scripts/ime/native_edit_adapter.gd")
const ACRYLIC=preload("res://shaders/ui_acrylic.gdshader")
const INK=Color("f5f5f5")

static func box(color: Color,radius: int=4,border: Color=Color.TRANSPARENT,inset: int=8,gui_scale: float=1.0) -> StyleBoxFlat:
    var dp:=clampf(gui_scale,.5,4.0)
    var style:=StyleBoxFlat.new();style.bg_color=color;style.set_corner_radius_all(roundi(radius*dp))
    style.set_border_width_all(maxi(1,roundi(dp)));style.border_color=border
    for side in ["left","right","top","bottom"]: style.set("content_margin_"+side,roundi(inset*dp))
    return style

static func theme(gui_scale: float=1.0,reduce_transparency: bool=false) -> Theme:
    var result:=ThemeFactory.create_theme(true,ThemeFactory.Tokens.DEFAULT_ACCENT,gui_scale,reduce_transparency)
    result.default_font_size=maxi(1,roundi(14*clampf(gui_scale,.5,4.0)))
    result.set_color("font_placeholder_color","LineEdit",Color("b8b8b8"))
    # Popups may use a separate native Window/viewport. Its neutral 65% panel
    # is the safe fallback; no copied parent viewport is claimed for that case.
    return result

static func soft_key_allowed(event: InputEvent) -> bool:
    return NativeEdit.is_keyboard_action(event) and NativeEdit.keyboard_action_allowed(event)

static func set_backdrop_scale(panel: PanelContainer,gui_scale: float,reduce_transparency: bool=false) -> void:
    panel.add_theme_stylebox_override("panel",box(Color.TRANSPARENT,12,Color(1,1,1,.25),1,gui_scale))
    Acrylic.configure(panel,true,reduce_transparency,12,gui_scale)

static func install_backdrop(panel: PanelContainer,gui_scale: float=1.0,reduce_transparency: bool=false) -> ColorRect:
    panel.add_theme_stylebox_override("panel",box(Color.TRANSPARENT,12,Color(1,1,1,.25),1,gui_scale))
    return Acrylic.install(panel,true,reduce_transparency,12,gui_scale)

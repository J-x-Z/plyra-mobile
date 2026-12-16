# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Native controls, shared typography and concentric translucent surfaces.
## Touch-target geometry remains with each control's owner, not this resource.
const Tokens = preload("res://scripts/start_visual_tokens.gd")
const GuiMetrics = preload("res://scripts/gui_metrics.gd")
const Acrylic = preload("res://scripts/ui_acrylic.gd")

static func flat(color: Color, radius: int = 0, inset: int = 10) -> StyleBoxFlat:
    var box:=StyleBoxFlat.new();box.bg_color=color;box.set_corner_radius_all(radius)
    for side in ["left","right","top","bottom"]: box.set("content_margin_"+side,inset)
    return box

static func body_font() -> SystemFont:
    return Tokens.body_font()

static func heading_font() -> SystemFont:
    return Tokens.heading_font()

# Existing callers retain their light-theme default. Theme selection/persistence
# belongs to the caller; this factory never reads or writes user preferences.
static func build() -> Theme:
    return create_theme()

static func _bordered(color: Color,border: Color,inset: int,width: int = 1) -> StyleBoxFlat:
    var box := flat(color,Tokens.CONTROL_RADIUS,inset)
    box.border_color = border
    box.set_border_width_all(width)
    return box

static func _svg_texture(source: String,mirrored: bool = false) -> ImageTexture:
    # Original primitive geometry only. No external image, font or icon assets.
    var image := Image.new()
    var error: Error = image.load_svg_from_string(source)
    if error != OK:
        push_error("Unable to generate a Plyra native-control texture.")
        return null
    if mirrored:
        image.flip_x()
    return ImageTexture.create_from_image(image)

static func _switch_texture(colors: Dictionary,checked: bool,disabled: bool,mirrored: bool) -> ImageTexture:
    var extent: Vector2i = Tokens.SWITCH_TRACK_SIZE
    var dark: bool=colors.panel.get_luminance()<.45
    var fill:=("078347" if not dark else "039a50") if checked else ("858694" if dark else "747784")
    var x:=extent.x-15 if checked else 15
    var svg: String='<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 50 30"><g opacity="%s"><rect x="0" y="0" width="50" height="30" rx="15" fill="#%s"/><circle cx="%d" cy="16" r="13.6" fill="#121421" opacity=".15"/><circle cx="%d" cy="15" r="13" fill="#ffffff"/></g></svg>'%[extent.x,extent.y,".88" if disabled else "1",fill,x,x]
    return _svg_texture(svg,mirrored)

static func _slider_thumb(colors: Dictionary,highlighted: bool,disabled: bool) -> ImageTexture:
    var fill: String=Color(colors.disabled).to_html(false) if disabled else "ffffff"
    var edge: String=Color(colors.control_accent).to_html(false) if highlighted else ("bac3d9" if colors.panel.get_luminance()<.45 else "697389")
    var svg: String='<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 28 28"><circle cx="14" cy="15" r="13" fill="#161827" opacity=".16"/><circle cx="14" cy="14" r="11.5" fill="#%s" stroke="#%s" stroke-width="2"/></svg>'%[fill,edge]
    return _svg_texture(svg)

static func _slider_track(color: Color) -> StyleBoxFlat:
    var box := flat(color,3,0)
    box.content_margin_top = Tokens.SLIDER_TRACK_HEIGHT*.5
    box.content_margin_bottom = Tokens.SLIDER_TRACK_HEIGHT*.5
    return box

static func _native_control_graphics(theme: Theme,colors: Dictionary) -> void:
    # Godot CheckButton owns focus, hit testing, toggling and RTL selection.
    # All eight state resources use equal canvases; the row stays 48 units in
    # its existing owner. The inactive control is still readable, not invisible.
    theme.set_color("button_checked_color","CheckButton",Color.WHITE)
    theme.set_color("button_unchecked_color","CheckButton",Color.WHITE)
    theme.set_color("font_disabled_color","CheckButton",colors.secondary)
    for checked in [false,true]:
        for disabled in [false,true]:
            for mirrored in [false,true]:
                var key: String = ("checked" if checked else "unchecked")+("_disabled" if disabled else "")+("_mirrored" if mirrored else "")
                theme.set_icon(key,"CheckButton",_switch_texture(colors,checked,disabled,mirrored))
    var dark:bool=colors.panel.get_luminance()<.45
    theme.set_stylebox("slider","HSlider",_slider_track(Color("85899b" if dark else "7c8290")))
    theme.set_stylebox("grabber_area","HSlider",_slider_track(colors.control_accent))
    theme.set_stylebox("grabber_area_highlight","HSlider",_slider_track(colors.control_accent))
    theme.set_icon("grabber","HSlider",_slider_thumb(colors,false,false))
    theme.set_icon("grabber_highlight","HSlider",_slider_thumb(colors,true,false))
    theme.set_icon("grabber_disabled","HSlider",_slider_thumb(colors,false,true))
    # Native Slider keeps the complete grabber inside its endpoint bounds.
    theme.set_constant("center_grabber","HSlider",0)

static func create_theme(dark: bool = false,accent: Color = Tokens.DEFAULT_ACCENT,gui_scale: float = 1.0,reduce_transparency: bool = false) -> Theme:
    var theme:=Theme.new()
    var colors: Dictionary = Tokens.palette(dark,accent)
    # The surface underneath reads 35% of the background once. Foreground
    # controls use local translucent highlights instead of more screen copies.
    colors.panel=Acrylic.base_color(dark,reduce_transparency)
    if not reduce_transparency:
        colors.field=Color(1,1,1,.105 if dark else .54)
        colors.control=Color(1,1,1,.13 if dark else .54)
        colors.readonly=Color(1,1,1,.06 if dark else .30)
        colors.disabled_surface=Color(1,1,1,.065 if dark else .22)
        colors.hover=Color(1,1,1,.155 if dark else .71)
    colors["pressed_surface"]=Color("424552" if dark else "cfd4dd") if reduce_transparency else Color(.4,.63,1,.21)
    colors.border=Color(.62,.64,.72,.49)
    var stroke:=Color(1,1,1,.095 if dark else .33) if not reduce_transparency else Color.TRANSPARENT
    theme.default_font=body_font();theme.default_font_size=Tokens.type_size("body")
    for type in ["HBoxContainer","VBoxContainer"]: theme.set_constant("separation",type,4)
    theme.set_stylebox("panel","PanelContainer",flat(colors.panel,Tokens.CONTROL_RADIUS,0))
    theme.set_type_variation("StartApplicationPanel","PanelContainer")
    theme.set_stylebox("panel","StartApplicationPanel",flat(colors.panel,0,0))
    for type in ["Label","LineEdit","TextEdit","Button","OptionButton","CheckButton","ItemList","RichTextLabel","PopupMenu"]:
        theme.set_color("font_color",type,colors.text)
        theme.set_color("font_focus_color",type,colors.text)
        theme.set_color("font_hover_color",type,colors.text)
        theme.set_color("font_pressed_color",type,colors.text)
        theme.set_color("font_disabled_color",type,colors.disabled)
    # Keep ordinary native controls on default_font_size. Explicit per-control
    # size keys would defeat a caller's enlarged system/UI font setting.
    # RichTextLabel uses default_color for its body, unlike ordinary Label.
    theme.set_color("default_color","RichTextLabel",colors.text)
    theme.set_font("normal_font","RichTextLabel",theme.default_font)
    theme.set_font("bold_font","RichTextLabel",Tokens.emphasis_font())
    for role in Tokens.TYPE_RAMP:
        var variation: String = "Start"+str(role).capitalize()
        theme.set_type_variation(variation,"Label")
        theme.set_font("font",variation,Tokens.font_for_role(role))
        theme.set_font_size("font_size",variation,Tokens.type_size(role))
        theme.set_color("font_color",variation,colors.secondary if role=="caption" else colors.text)
        # Reference line heights stay available through Tokens. Do not squeeze
        # a CJK fallback's larger glyph metrics into a Latin-only line box.
    for type in ["Button","OptionButton"]:
        theme.set_stylebox("normal",type,_bordered(colors.control,stroke,Tokens.CONTROL_INSET))
        theme.set_stylebox("hover",type,_bordered(colors.hover,stroke,Tokens.CONTROL_INSET))
        theme.set_stylebox("pressed",type,_bordered(colors.pressed_surface,stroke,Tokens.CONTROL_INSET))
        theme.set_color("font_pressed_color",type,colors.text)
        theme.set_color("font_hover_pressed_color",type,colors.text)
        for state in ["normal","hover","focus"]:
            theme.set_color("icon_"+state+"_color",type,colors.text)
        for state in ["pressed","hover_pressed"]:
            theme.set_color("icon_"+state+"_color",type,colors.text)
        theme.set_color("icon_disabled_color",type,colors.disabled)
        theme.set_stylebox("hover_pressed",type,_bordered(colors.pressed_surface,stroke,Tokens.CONTROL_INSET))
        theme.set_stylebox("disabled",type,flat(colors.disabled_surface,Tokens.CONTROL_RADIUS,Tokens.CONTROL_INSET))
        var focus := _bordered(Color.TRANSPARENT,colors.accent,Tokens.CONTROL_INSET,Tokens.FOCUS_BORDER)
        theme.set_stylebox("focus",type,focus)
    # Window commands retain their semantic foreground colors on neutral
    # surfaces. Their control owner keeps the existing 44x44 touch targets.
    for variation in ["StartWindowCommand","StartWindowRestore","StartWindowClose"]:
        theme.set_type_variation(variation,"Button")
        theme.set_stylebox("normal",variation,_bordered(Color.TRANSPARENT,Color.TRANSPARENT,Tokens.CONTROL_INSET))
        theme.set_stylebox("hover",variation,_bordered(colors.hover,Color.TRANSPARENT,Tokens.CONTROL_INSET))
        for state in ["pressed","hover_pressed"]:
            theme.set_stylebox(state,variation,_bordered(colors.control,Color.TRANSPARENT,Tokens.CONTROL_INSET))
        theme.set_stylebox("focus",variation,_bordered(Color.TRANSPARENT,colors.accent,Tokens.CONTROL_INSET,Tokens.FOCUS_BORDER))
        var foreground: Color = colors.restore if variation=="StartWindowRestore" else (colors.close if variation=="StartWindowClose" else colors.text)
        for state in ["normal","hover","pressed","hover_pressed","focus"]:
            theme.set_color("font_color" if state=="normal" else "font_"+state+"_color",variation,foreground)
            theme.set_color("icon_"+state+"_color",variation,foreground)
    for type in ["LineEdit","TextEdit","ItemList"]:
        theme.set_stylebox("panel" if type=="ItemList" else "normal",type,_bordered(colors.field,stroke,Tokens.FIELD_INSET))
        var focus := _bordered(Color.TRANSPARENT,colors.accent,Tokens.FIELD_INSET,Tokens.FOCUS_BORDER)
        theme.set_stylebox("focus",type,focus)
        theme.set_color("caret_color",type,colors.accent)
        var selection: Color = colors.accent;selection.a=0.30
        theme.set_color("selection_color",type,selection)
    # ItemList uses dedicated foreground and background names for its
    # selected and hover-selected rows, including native mouse emulation.
    var row_fill:Color=colors.accent
    row_fill.a=.27 if dark else .16
    for state in ["selected","selected_focus","hovered_selected","hovered_selected_focus"]:
        theme.set_stylebox(state,"ItemList",flat(row_fill,11,0))
    theme.set_stylebox("hovered","ItemList",flat(Color(row_fill,.09),11,0))
    for state in ["font_selected_color","font_hovered_color","font_hovered_selected_color"]:
        theme.set_color(state,"ItemList",colors.text)
    for type in ["LineEdit","TextEdit"]:
        theme.set_stylebox("read_only",type,_bordered(colors.readonly,stroke,Tokens.FIELD_INSET))
        theme.set_color("font_selected_color",type,colors.text)
    theme.set_color("font_readonly_color","TextEdit",colors.text)
    theme.set_color("font_uneditable_color","LineEdit",colors.text)
    theme.set_color("clear_button_color","LineEdit",colors.secondary)
    theme.set_color("clear_button_color_pressed","LineEdit",colors.text)
    theme.set_color("font_placeholder_color","TextEdit",colors.secondary)
    theme.set_color("font_placeholder_color","LineEdit",colors.secondary)
    theme.set_stylebox("panel","PopupMenu",_bordered(colors.panel,colors.border,Tokens.FIELD_INSET))
    theme.set_stylebox("hover","PopupMenu",flat(colors.hover,Tokens.CONTROL_RADIUS,7))
    theme.set_color("font_color_disabled","PopupMenu",colors.disabled)
    theme.set_color("font_accelerator_color","PopupMenu",colors.secondary)
    theme.set_color("font_separator_color","PopupMenu",colors.secondary)
    theme.set_constant("v_separation","PopupMenu",14)
    theme.set_constant("modulate_arrow","OptionButton",1)
    theme.set_stylebox("normal","CheckButton",flat(Color.TRANSPARENT,Tokens.CONTROL_RADIUS,8))
    theme.set_stylebox("hover","CheckButton",flat(colors.hover,Tokens.CONTROL_RADIUS,8))
    theme.set_stylebox("pressed","CheckButton",flat(Color.TRANSPARENT,Tokens.CONTROL_RADIUS,8))
    theme.set_stylebox("hover_pressed","CheckButton",flat(colors.hover,Tokens.CONTROL_RADIUS,8))
    theme.set_stylebox("disabled","CheckButton",flat(Color.TRANSPARENT,Tokens.CONTROL_RADIUS,8))
    theme.set_stylebox("focus","CheckButton",_bordered(Color.TRANSPARENT,colors.accent,8,Tokens.FOCUS_BORDER))
    for bar in ["VScrollBar","HScrollBar"]:
        var track:=flat(Color.TRANSPARENT,2,1)
        theme.set_stylebox("scroll",bar,track)
        theme.set_stylebox("scroll_focus",bar,track)
        for state in ["grabber","grabber_highlight","grabber_pressed"]:
            theme.set_stylebox(state,bar,flat(Color(1,1,1,.38) if dark else Color(.08,.08,.13,.26),3,2))
    _native_control_graphics(theme,colors)
    return GuiMetrics.scaled_theme(theme, gui_scale)

# FVPROV1 13412 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI3MDAyNjJhNDU4OTU5YTlmYjZlODMwY2MyYmFhMWE2ZmVhYjUzNWM0Y2RhODdmZGQ2MmYyYTM0MGQ1ZjcwY2ExIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL21vYmlsZV90aGVtZS5nZCJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjIwMjVlZmY3ODdkOTJjZGJjODcyZWIzY2M5NGZlOWJlOGY1N2QwNTczMmFjMTdhNjY0OTI2NWEzM2ZkOTMxYTM4MmM0ZjNjYTM3ZDdjODg2NzUyNjVmNDA2ZDFhMWMwMDc3NGQ2ODMyM2Y5NjJkYjYxZmQzMDI4ZTQ2MGNkYzAzIn1dfV0= FVPROV1-END

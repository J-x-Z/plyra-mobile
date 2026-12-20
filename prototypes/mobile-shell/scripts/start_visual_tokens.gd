# SPDX-License-Identifier: GPL-3.0-only
extends RefCounted
## Start keeps the familiar tile hierarchy. UI sizes and weights are the
## mobile shell’s own optical adjustments for system fonts and large type.
## Existing fonts are resolved locally; no Microsoft font or icon is bundled.
const TYPE_RAMP := {
    "header": {"size":44,"line_height":54,"weight":300},
    "subheader": {"size":34,"line_height":41,"weight":600},
    "title": {"size":32,"line_height":39,"weight":650},
    "subtitle": {"size":20,"line_height":25,"weight":600},
    "base": {"size":16,"line_height":22,"weight":600},
    "body": {"size":16,"line_height":22,"weight":400},
    "caption": {"size":13,"line_height":17,"weight":400},
}
const FONT_FAMILIES := ["SF Pro Display","Helvetica Neue","PingFang SC","Inter","Noto Sans",
    "Noto Sans CJK SC","Noto Sans SC","Segoe UI","Microsoft YaHei UI"]
const GRID_EPX := 4
## Neutral translucent surfaces use one system accent for navigation and selection.
const DEFAULT_ACCENT := Color("076deb")
# Logical radii for the optical edge, acrylic cutout and native outline.
# Circular indicators and icon glyphs have their own geometry.
const CONTROL_RADIUS := 5
const ROW_RADIUS := 6
const BAR_RADIUS := 8
const WINDOW_RADIUS := 9
const PANEL_RADIUS := 10
const SMALL_TILE_RADIUS := 5.0
const TILE_RADIUS := 8.0
const CONTROL_BORDER := 1
const FOCUS_BORDER := 2
const CONTROL_INSET := 10
const FIELD_INSET := 12
## Visual track and thumb sizes stay inside larger native touch targets.
const SWITCH_TRACK_SIZE := Vector2i(50,30)
const SWITCH_BORDER := 1
const SWITCH_THUMB_DIAMETER := 26
const SLIDER_TRACK_HEIGHT := 6
const SLIDER_THUMB_SIZE := Vector2i(24,24)
const SLIDER_THUMB_RADIUS := 12
# Plyra padding reserves space for an outline without changing state canvases.
const SLIDER_THUMB_PADDING := 2
# Consumers own Fonts strongly; this index must not retain their font data after
# the last Theme/Label releases it. Canonical roles use only four style keys.
static var _fonts_by_style: Dictionary = {}

static func tile_radius(height_dp: float) -> float:
    # Typography, the selection frame and both glass qualities scale together.
    return minf(height_dp * 0.375, lerpf(SMALL_TILE_RADIUS,TILE_RADIUS,smoothstep(110.0,158.0,height_dp)))

static func _role(role: String) -> Dictionary:
    return TYPE_RAMP.get(role.to_lower(),TYPE_RAMP.body)

static func type_size(role: String = "body") -> int:
    return int(_role(role).size)

static func type_line_height(role: String = "body") -> int:
    return int(_role(role).line_height)

static func font_for_role(role: String = "body") -> SystemFont:
    # Shared, read-only Font resource. Callers may set their Control/Label font
    # size, but must not mutate this Font's family, weight or rendering flags.
    # Normalize the role before keying: unknown names resolve to body instead
    # of creating an unbounded cache of caller-supplied role strings.
    var weight: int = int(_role(role).weight)
    var families := PackedStringArray(FONT_FAMILIES)
    var key: String = "%s|weight=%d|system_fallback=1" % ["|".join(families),weight]
    var existing: WeakRef = _fonts_by_style.get(key) as WeakRef
    if existing != null:
        var shared: SystemFont = existing.get_ref() as SystemFont
        if shared != null: return shared
    var font := SystemFont.new()
    # A nondefault weight must be selected before resolving nonempty families;
    # otherwise SystemFont can first load weight400 and then reload the file.
    font.font_weight = weight
    font.allow_system_fallback = true
    font.font_names = families
    # Resolve one installed Han fallback per weight. Repeated Fontconfig
    # searches while laying out the tiles and control centre caused long
    # frame stalls. Keep the selected Latin face and generic fallback.
    if OS.get_name()=="Linux" and not font.has_char(0x4e2d):
        var han:=SystemFont.new()
        han.font_weight=weight
        han.font_names=PackedStringArray(["Noto Sans CJK SC","Noto Sans SC","Source Han Sans SC","WenQuanYi Zen Hei"])
        if han.has_char(0x4e2d):font.fallbacks=[han]
    # Godot requests the nearest installed style; equal metrics are not promised.
    _fonts_by_style[key] = weakref(font)
    return font

static func body_font() -> SystemFont:
    return font_for_role("body")

static func heading_font() -> SystemFont:
    return font_for_role("header")

static func emphasis_font() -> SystemFont:
    return font_for_role("base")

static func icon_fraction(span: int) -> float:
    # Plyra maps its 1x1/2x2 front faces to the guide's small/medium examples.
    # A caller chooses optical compensation; this never changes cube geometry.
    return 0.50 if span <= 1 else 0.33

static func palette(dark: bool = false,accent: Color = DEFAULT_ACCENT) -> Dictionary:
    var solid_accent := Color(accent.r,accent.g,accent.b,1.0)
    var on_accent := Color.WHITE
    if solid_accent.get_luminance() > 0.55:
        on_accent = Color("15161d")
    if dark:
        return {"panel":Color("171820"),"field":Color("15161d"),
            "control":Color("2a2d38"),"hover":Color("454545"),
            "text":Color("f5f5f5"),"secondary":Color("d2d4df"),
            "disabled":Color("858585"),"disabled_surface":Color("292929"),
            "readonly":Color("292929"),"border":Color("858585"),
            "restore":Color("66baff"),"close":Color("ff8a93"),
            "control_accent":Color("66baff"),"on_control_accent":Color("171820"),
            "accent":solid_accent,"on_accent":on_accent}
    return {"panel":Color("fafafa"),"field":Color.WHITE,
        "control":Color("e6e6e6"),"hover":Color("d5d5d5"),
        "text":Color("15161d"),"secondary":Color("474957"),
        "disabled":Color("777777"),"disabled_surface":Color("eeeeee"),
        "readonly":Color("f0f0f0"),"border":Color("8a8a8a"),
        "restore":Color("0877f1"),"close":Color("ff3b42"),
        "control_accent":solid_accent,"on_control_accent":on_accent,
        "accent":solid_accent,"on_accent":on_accent}

# FVPROV1 6023 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJlMzFhYjVjMGI3YTk5Nzc2NzEzNWNlOTVjYTJiMjMwYTZmOWRiOGVkMjYzZjc0ODBkMzE3NTE1NGUyNmU4N2UwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zY3JpcHRzL3N0YXJ0X3Zpc3VhbF90b2tlbnMuZ2QifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI0YjMzNThiNjNlYTE5Nzg4M2I3NWUyYTVlNWRjNTc5ODU1NThlYzIyNDM5ODQ2ODhhODcyZjc5YzYyZTFiNzU5ODc4NzUzNTU1OTk0ZDRmYWM3MDdiYmFmMDNiNjg3NTI1YjY5MjZmZjdkZTEyM2ZlMTQ2NDM5MmYyZmIxOWQwYSJ9XX1d FVPROV1-END

// SPDX-License-Identifier: GPL-3.0-only
// Acrylic is a frosted neutral surface, separate from the clear 3D tile glass.
// The backdrop is copied before this surface; child text is drawn afterwards.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_color : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform vec2 surface_size = vec2(432.0, 900.0);
uniform vec4 base_color : source_color = vec4(0.968627, 0.968627, 0.968627, 1.0);
// 35% of the backdrop remains visible. This is transmission, not panel opacity.
uniform float background_transmission : hint_range(0.0, 1.0) = 0.35;
uniform float blur_lod : hint_range(0.0, 5.0) = 3.2;
uniform float corner_radius = 0.0;

float grain(vec2 position) {
    return fract(sin(dot(position, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
}

void fragment() {
    // CanvasItem ancestry supplies fades/tints through incoming COLOR.
    // Preserve it: overwriting COLOR otherwise fades the text but leaves the
    // acrylic sheet fully visible until an alpha-zero engine cull.
    vec4 modulation = COLOR;
    vec2 extent = max(surface_size, vec2(1.0));
    float radius = clamp(corner_radius, 0.0, min(extent.x, extent.y) * 0.5);
    vec2 q = abs((UV - vec2(0.5)) * extent) - extent * 0.5 + radius;
    float edge = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
    float mask = 1.0 - smoothstep(-0.75, 0.75, edge);
    vec3 backdrop = textureLod(screen_color, clamp(SCREEN_UV, vec2(0.001), vec2(0.999)), blur_lod).rgb;
    vec3 surface = mix(base_color.rgb, backdrop, background_transmission);
    // Fine, stationary grain avoids a flat alpha wash without sparkling noise.
    surface += vec3(grain(FRAGCOORD.xy) * 0.004);
    COLOR = vec4(clamp(surface, vec3(0.0), vec3(1.0)) * modulation.rgb, mask * modulation.a);
}

// FVPROV1 1818 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI1NTk3YTJkNmQ1ZWY4YmUxZGE1YTdiNGFjNjAxMTM5MTUyYTYzNzQ4ODA0OGUwOTFhYjc5ODQxZjU4ZGQ1OTIzIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL3Rlcm1pbmFsL2FjcnlsaWMuZ2RzaGFkZXIifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI2MzMzYmVkNjY1MWIzY2U4YTJkOTk1ZjQwMDNlZTVmNGQyODM4NGFiMTc4OTFiMTg4MzRjYWM4ODI1YjQxZWNlYTQ5MTdkYWFjNjEwYmM2MTFhNDZiZjExMjExMmZhOTdlYmRkZTk1OTRmZDE1Y2QxMTY2ZWM0MTg0OTQwYTEwNiJ9XX1d FVPROV1-END

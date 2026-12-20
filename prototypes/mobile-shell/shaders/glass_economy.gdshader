// SPDX-License-Identifier: GPL-3.0-only
// Mobile fallback. Same optical silhouette, no screen copy or mip chain.
// In opaque mode every interior pixel has coverage one.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;
#include "res://shaders/tile_pointer.gdshaderinc"
uniform vec2 tile_size = vec2(190.0);
uniform float density = 1.0;
uniform float corner_radius = 8.0;
uniform float transmission = .65;
uniform vec4 tint : source_color = vec4(1.0);
uniform float page_alpha = 1.0;
uniform float energy = 0.0;
uniform bool solid = false;
uniform bool photo = false;
uniform bool light_face = false;
// Only a turning tile exposes the neighboring face of the real cube.
uniform float turn_side=0.0;
varying vec3 position_local;
void vertex() {
    position_local = VERTEX;
    VERTEX=pointer_pose(VERTEX);
}
void fragment() {
    vec3 face = position_local;
    if (turn_side != 0.0 && face.y*turn_side > face.z) {
        face = vec3(face.x,-face.z*turn_side,face.y*turn_side);
    }
    vec2 location = vec2(face.x,-face.y);
    vec2 dims = max(vec2(1.0),tile_size);
    vec2 half_size = dims*.5;
    float small = 1.0-smoothstep(110.0,158.0,dims.y);
    float radius = min(half_size.y*.75,corner_radius);
    vec2 q = abs(location)*dims-half_size+radius+mix(1.65,1.35,small);
    float dist = radius-min(max(q.x,q.y),0.0)-length(max(q,vec2(0.0)));
    float aa = max(.28,.58/density);
    float rim = 1.0-smoothstep(.3,1.5,abs(dist-.57));
    float light = .50-location.y*.36-location.x*.19;
    if (!solid) light+=dot(SCREEN_UV-vec2(.5),vec2(-.10,-.14));
    vec3 neutral = vec3(light_face ? .39+.23*light : .021+.045*light);
    vec3 core = neutral * mix(vec3(1.0),tint.rgb,solid ? .92 : .48);
    float t = solid ? 0.0 : transmission*.84;
    if (!solid && !light_face) core*=mix(.82,.33,smoothstep(0.,.66,transmission));
    if(photo && light_face && !solid) {
        core*=.68-.31*(1.-smoothstep(.0,4.0,dist));
    }
    if(photo && !solid && !light_face) {
        float protection=max(step(1.65,dims.x/dims.y),smoothstep(.10,.37,location.y));
        t*=1.-.91*protection;
        core*=1.-.48*protection;
    }
    float facing=clamp(.5-location.y*.57-location.x*.37,.0,1.);
    float sheen=1.-smoothstep(0.,.46,abs(SCREEN_UV.x+.53*SCREEN_UV.y-.635));
    float reflectance=solid ? light*.092 : .006+.034*facing*facing+.021*sheen;
    ALBEDO = core + vec3(rim*reflectance+energy*.024);
    if (pointer_light.z>0.) {
        float spot=pointer_wash(location*2.,dims);
        ALBEDO+=vec3(pointer_light.z*(.012+.071*spot+.136*rim));
    }
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
    ALBEDO=mix(12.92*ALBEDO,1.055*pow(ALBEDO,vec3(1./2.4))-.055,step(vec3(.0031308),ALBEDO));
#endif
    ALPHA = smoothstep(-aa,aa,dist)*smoothstep(.40,.445,face.z)*(1.0-t+rim*t*.62)*page_alpha;
}

// FVPROV1 2848 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiZGI4NDViMzE3YjA4ZTVlOTc5NzMzZWU5YTZlNDY3ZTNhNzE3M2E4NTk5YzU3N2YzNmU0NWE0MWJjZjQ4YmFmIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL2dsYXNzX2Vjb25vbXkuZ2RzaGFkZXIifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJiYTEwM2RjZTVkOWYyZGViZDQ5ODNlNWYwN2ExODFmYjM5MWE4NDM3ZjAyOGZjYjM1NTgxNzQxMWNiNmY2NDhjNDg5M2I5YTNjMDgyZWU2MDdjYWRhMzJkMTA1OTRkZjdlNDIyNWE2YTAxZTAyYjFlNjZlNGNlMWUxYWQ4NzYwNyJ9XX1d FVPROV1-END

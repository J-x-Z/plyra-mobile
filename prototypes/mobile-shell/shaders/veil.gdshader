// SPDX-License-Identifier: GPL-3.0-only
shader_type sky;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
render_mode use_half_res_pass;
#endif
#include "res://shaders/veil.gdshaderinc"
#include "res://shaders/art_grain.gdshaderinc"
uniform vec2 uResolution=vec2(432.,900.);
uniform vec4 uField;
uniform vec4 uDetailA=vec4(0.);
uniform vec4 uDetailB=vec4(0.);
uniform vec4 uDetailC=vec4(0.);
uniform float uPan=0.;

float grain(vec2 uv) {
    return fract(52.982*fract(dot(floor(uv*uResolution),vec2(.06711056,.00583715))))-.5;
}

void sky() {
    if (AT_CUBEMAP_PASS) {
        COLOR=vec3(.037,.058,.063);
    } else {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
        vec3 radiance=.66*pow(veil_art(SCREEN_UV,uResolution,uPan,uField,uDetailA,uDetailB,uDetailC.xy),vec3(1.81));
        COLOR=mix(12.92*radiance,1.055*pow(radiance,vec3(1./2.4))-.055,
            step(vec3(.0031308),radiance))+grain(SCREEN_UV)*.009;
        COLOR=paper_grain(COLOR,SCREEN_UV,2.1);
#else
        if (AT_HALF_RES_PASS) {
            // Convert to linear light before the hardware upsample. The
            // full-resolution pass only adds stationary, low-amplitude grain.
            COLOR=.66*pow(veil_art(SCREEN_UV,uResolution,uPan,uField,uDetailA,uDetailB,uDetailC.xy),vec3(1.81));
        } else {
            vec3 linear=HALF_RES_COLOR.rgb;
            COLOR=linear+grain(SCREEN_UV)*(.001+.014*linear);
            COLOR=paper_grain(COLOR,SCREEN_UV,2.1);
        }
#endif
    }
}

// FVPROV1 1472 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI2ZmZjYTllZWU3ODc5YTg2ODFmNTc0NGVlNWEyYjY5N2M1MWU2MTZkODI5N2QyYTQ4ZGM3MzM1MDU3MmM0NDA2IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL3ZlaWwuZ2RzaGFkZXIifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI5ZWQ1ZTA3ODhiN2IxOTJkMTRhMTJlNTkzN2MwZTY0ZWEwMGQxNThlZTEzYjc1YzkzYjMwYTM1ODQzNzJlYWU2MDFiMTBmZGE3ZjFiNjdlYmFiZmUzODE1MDhiZTQzYmU4YjYzYjBlYmNiMGQ2MWFkM2I5YzUzZjNjMjFjNDMwNSJ9XX1d FVPROV1-END

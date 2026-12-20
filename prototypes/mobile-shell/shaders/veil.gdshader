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
            step(vec3(.0031308),radiance))+grain(SCREEN_UV)*.0035;
        COLOR=paper_grain(COLOR,SCREEN_UV,2.1);
#else
        if (AT_HALF_RES_PASS) {
            // Convert to linear light before the hardware upsample. The
            // full-resolution pass only adds stationary, low-amplitude grain.
            COLOR=.66*pow(veil_art(SCREEN_UV,uResolution,uPan,uField,uDetailA,uDetailB,uDetailC.xy),vec3(1.81));
        } else {
            vec3 linear=HALF_RES_COLOR.rgb;
            COLOR=linear+grain(SCREEN_UV)*(.00024+.003*linear);
            COLOR=paper_grain(COLOR,SCREEN_UV,2.1);
        }
#endif
    }
}

// FVPROV1 1475 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIyYWVlYjNlNjI1YTM2NThjZjFmZGI2ODU3Y2UxOTEzYjJjMWU0NjU4YTA4ODQ2OWEwYmNhZDU3NzMxYzRiMjgxIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL3ZlaWwuZ2RzaGFkZXIifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiIxMTRiMDg1MDNmNTkwOTlkZmE4MThiNjE1YTJkNmFmY2EzMzE1YTY3NWUwZTk2MDA3ZDIwZjE4YWE5NDI1YWM1MjY0OTlkMDI5MWM3ZWQ4YjdhNzZiMmFkODExYjQyNTFiMjM2OTE2OTkyNGJmMjJiYjhmZjE4ZjVjZWU1YWYwMCJ9XX1d FVPROV1-END

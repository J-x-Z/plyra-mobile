// SPDX-License-Identifier: GPL-3.0-only
shader_type sky;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
render_mode use_half_res_pass;
#endif
#include "res://shaders/ink.gdshaderinc"
#include "res://shaders/art_grain.gdshaderinc"
uniform vec2 uResolution=vec2(432.,900.);
uniform vec4 uField;
uniform vec4 uDetailA=vec4(0.);
uniform vec4 uDetailB=vec4(0.);
uniform vec4 uDetailC=vec4(0.);
uniform float uPan=0.;

void sky() {
    if (AT_CUBEMAP_PASS) {
        COLOR=vec3(.003,.005,.006);
    } else {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
        vec3 r=ink_relief(SCREEN_UV,uResolution,uPan,uField,uDetailA,uDetailB,uDetailC.xy);
        COLOR=mix(12.92*r,1.055*pow(r,vec3(1./2.4))-.055,step(vec3(.0031308),r));
        COLOR=paper_grain(COLOR,SCREEN_UV,1.8);
#else
        if (AT_HALF_RES_PASS) {
            COLOR=ink_relief(SCREEN_UV,uResolution,uPan,uField,uDetailA,uDetailB,uDetailC.xy);
        } else {
            COLOR=HALF_RES_COLOR.rgb+vec3(.001);
            COLOR=paper_grain(COLOR,SCREEN_UV,1.8);
        }
#endif
    }
}

// FVPROV1 1048 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJhYjRlOGI4YWIzNjQ3NDY5NmI3ZWIyYzJjYzVmNGU3NWFlMDIxZTU5NmEwZjRmYTdiYzkxZWE5MWUxNWNiNzkxIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL2luay5nZHNoYWRlciJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImFlMDJmMjIyYTI2ODkyMWIyMzMwNmEwZDA3NmMwOGNhZmI1OTZkYzkwMmM5MzZhNmE5YTliNjc1N2ZhM2U5NjE4ZWE3ZGViZjU0OTlkM2RjYTM3Mjg5ZWQ1YzFkNjFhYzRmMDgzM2JhMmQ1NzMzZDZiZGYyNzQwN2JhNDNmNjA3In1dfV0= FVPROV1-END

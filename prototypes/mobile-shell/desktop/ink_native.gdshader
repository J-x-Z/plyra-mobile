// SPDX-License-Identifier: GPL-3.0-only
shader_type sky;
// Native-resolution desktop pass. Use the same field and optical formulas
// as the phone shader without upsampling the fine edges of the folds.
#include "res://shaders/ink.gdshaderinc"
#include "res://shaders/art_grain.gdshaderinc"
uniform vec2 uResolution=vec2(1920.,1080.);
uniform vec4 uField;
uniform vec4 uDetailA=vec4(0.);
uniform vec4 uDetailB=vec4(0.);
uniform vec4 uDetailC=vec4(0.);
uniform float uPan=0.;

void sky() {
    if (AT_CUBEMAP_PASS) {
        COLOR=vec3(.003,.005,.006);
    } else {
        vec3 radiance=ink_relief(SCREEN_UV,uResolution,uPan,uField,uDetailA,uDetailB,uDetailC.xy);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
        radiance=mix(12.92*radiance,1.055*pow(radiance,vec3(1./2.4))-.055,step(vec3(.0031308),radiance));
#endif
        // Leave headroom just above the ACES black cutoff, so the dark
        // contours survive quantization without a stronger printed texture.
        COLOR=paper_grain(radiance+vec3(.001),SCREEN_UV,1.8);
    }
}

// FVPROV1 1044 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiYjcxNTExMjdhYTNiNDhkZmE0Y2Q0NDI0N2MzNTFjMjNhOWI4Mjg0NzIwOGMxMjc1YTZmZmY2Y2ExZjM0Y2Q4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL2lua19uYXRpdmUuZ2RzaGFkZXIifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiIyNTgwMTVkNTRlYjYwZWRjMTE1NTllNDc3N2ExODVlZGNiODA1Y2Q5ZGUzOGQxZDlhMzg2ZDA5ZDE0ZDFmNTZiNmU1MTM5YWQzMmNjYzllYTY3YzFmYjQ3MjJlNjlkMDYzNjk1Zjc1M2FlNjA0Njk5YTFkMGM5YjQ5N2U5MDAwMCJ9XX1d FVPROV1-END

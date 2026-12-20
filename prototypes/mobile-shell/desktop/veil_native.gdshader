// SPDX-License-Identifier: GPL-3.0-only
shader_type sky;
// Native-resolution desktop pass. Use the same field and optical formulas
// as the phone shader without upsampling the fine edges of the folds.
#include "res://shaders/veil.gdshaderinc"
#include "res://shaders/art_grain.gdshaderinc"
uniform vec2 uResolution=vec2(1920.,1080.);
uniform vec4 uField;
uniform vec4 uDetailA=vec4(0.);
uniform vec4 uDetailB=vec4(0.);
uniform vec4 uDetailC=vec4(0.);
uniform float uPan=0.;

void sky() {
    if (AT_CUBEMAP_PASS) {
        COLOR=vec3(.037,.058,.063);
    } else {
        vec3 radiance=.66*pow(veil_art(SCREEN_UV,uResolution,uPan,uField,uDetailA,uDetailB,uDetailC.xy),vec3(1.81));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
        radiance=mix(12.92*radiance,1.055*pow(radiance,vec3(1./2.4))-.055,step(vec3(.0031308),radiance));
#endif
        COLOR=paper_grain(radiance,SCREEN_UV,2.1);
    }
}

// FVPROV1 903 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI3OWQ2NWFkNjI2MTIzMzFiNjc3NDQxZjdiMzA5MzFjOGU5MThmMGZlYzZlMjBhMzcyNTlkNWViYWY4MjM4YmM2IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9kZXNrdG9wL3ZlaWxfbmF0aXZlLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiZTU4N2RlNTE3M2M0MmRkZTNjMTg5Y2ViMzI4YzVkMTAxZjIyYTFhYjA0OWUyMzRkMzBiNWE0OTgwZmYzM2Q2NGQ5ZmQ1YmI4OWMzZTAzNmI4YjQ1ZDM0OWM5MTJmNWI0NWY2MzcxNWE2Y2Y1YzZiNTBhMmRlOWE2YTg1M2UxMDEifV19XQ== FVPROV1-END

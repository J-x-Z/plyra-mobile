// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
#include "res://shaders/art_grain.gdshaderinc"
uniform vec2 uResolution=vec2(432.,900.);
uniform float uPan=0.;
uniform vec4 veil_field[4];
void sky(){
    if(AT_CUBEMAP_PASS){
        COLOR=vec3(.037,.058,.063);
    }else{
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
        if(AT_HALF_RES_PASS){
#endif
            vec3 radiance=scene_art(SCREEN_UV,uResolution,uPan,veil_field[0],veil_field[1],veil_field[2],veil_field[3].xy);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
            COLOR=mix(12.92*radiance,1.055*pow(max(radiance,vec3(0.)),vec3(1./2.4))-.055,step(vec3(.0031308),radiance));
            COLOR=paper_grain(COLOR,SCREEN_UV,1.65);
#else
            COLOR=radiance;
        }else{
            COLOR=paper_grain(HALF_RES_COLOR.rgb,SCREEN_UV,1.65);
        }
#endif
    }
}

// FVPROV1 880 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI0NTAxMDQ1NTk4NzNkMmFkNmI4MGYxODZkOGQzZmY0ZWY3N2U4ZmM3YzhkNDI4MjI3ZmIzODM5NjViMzZmY2RiIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL2NsYXNzaWMuZ2RzaGFkZXJpbmMifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiIwOGQ1NWI4NTRhNmY5ZGE1ZWMxMDQ3YjFlMzNlNTQ5ZTI1YjZlNTI2YmJiOGRjN2I0ODM4NTJhZjUzODQ2M2JmMjY0ZmM3YzhlZDZkOGIzNjQ0MmFlMjJmNDIzYjE0ZDk1ZTc0YTU4MzQ0NmZjZDUzZmZiNDdjYWY0YzE5M2IwMCJ9XX1d FVPROV1-END

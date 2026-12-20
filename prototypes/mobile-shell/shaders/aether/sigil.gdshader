// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type canvas_item;
render_mode unshaded, blend_add;
#include "res://shaders/aether/field.gdshaderinc"
// Deep field: a sparse point layer behind the analytic vector chronometer.
Dot scene_dot(uint id,vec4 h,vec4 r) {
    vec2 a=turn(0);
    vec2 p=(h.xy-.5)*vec2(4.7,4.9);
    float q=spectrum(int(r.y*32.));
    p+=.012*cmul(cis(r.y*TAU),turn(1));
    float gain=.016+.086*pow8(r.x)*(.25+q);
    if(r.w<.45){
        p=vec2(.19+1.01*h.x,.13+.44*(h.y-.5)+.107*wave(4.*h.x+2.*h.y,a));
        gain=.002*pow4(h.z);
    }
    return photon(vec3(p,0.),vec3(.39,.62,1.)*gain,1.08+1.35*h.z);
}

#include "res://shaders/aether/project.gdshaderinc"

// FVPROV1 734 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiODliZWVlNTZhZTVkN2VkY2E0MDAzNzcxYmI2MGFhYmEwYWUxZGE0YjFiYjJjNTNhN2I2NWJjNjljOThmZGY2IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL3NpZ2lsLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiZDM1YTVhNjdjMTBmOTM1YzM5MDlkYzhkYTM2MmRhZWEzMzI2ZGFiMDQwZTNkNDc0NjA5Y2MzOWFlYWIwYzAxYjFiNWEyY2ZkMTMwYmNhZmFkNzliZTVmZTdhN2NkYzM1MTA0NDg3ZmVkNjE2Mjk2OTEwZTZkMjYyZjNkNTgzMGEifV19XQ== FVPROV1-END

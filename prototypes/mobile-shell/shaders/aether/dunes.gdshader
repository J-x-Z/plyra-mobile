// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type canvas_item;
render_mode unshaded, blend_add;
#include "res://shaders/aether/field.gdshaderinc"
float plate(float x,float y,float m,float n){
    return cos(m*PI*x)*cos(n*PI*y)-cos(n*PI*x)*cos(m*PI*y);
}
Dot scene_dot(uint id,vec4 h,vec4 r) {
    float x=4.58*(h.x-.5),z=3.57*(h.y-.51);
    float sz=av_canvas.x/av_canvas.y;
    bool rail=id%3u==1u;
    if(rail){
        uint j=id/3u;
        x=4.58*(fract(float(j/87u)*.61803398875)-.5);
        z=3.57*((float(j%87u)+.5)/87.-.51);
    }
    vec2 s=turn(0);
    vec2 t=turn(2);
    float q=spectrum(4)+spectrum(19);
    vec2 sheet=rot(vec2(x,z),-.21+.12*s.x);
    float a=sheet.x*.71+.04*s.y;
    float b=sheet.y*.71+.19*t.x;
    float n1=plate(a,b,3.,2.);
    float n2=plate(a,b,1.,4.);
    float mixMode=.43+.34*turn(1).x+.18*overtone(1).y;
    float mode=mix(n1,n2,mixMode);
    float node=exp2(-39.*mode*mode);
    float y=.158*mode+.115*wave(a*4.-b*2.,s)-.067*wave(3.*b,t);
    y+=.053*plate(a,b,6.,5.)*(.17+q);
    float crest=ss(.44+.39*mode+.13*sin(a*8.+b*1.6));
    if(!rail)y+=.036*pow4(r.x)*(.35+crest);
    if(!rail)y+=.145*pow8(pow4(r.w))*node;
    float flight=rail?0.:pow8(pow8(h.w));
    y+=flight*.65*(.51+.46*turn(1).y)*(.6+.43*cos(3.*x));
    vec3 p=vec3(x,y-.14,z);
    p=rx(p,.318+.061*s.x);
    if(sz<1.)p.y*=mix(1.55,1.,sz);
    p=rz(p,.052);
    vec3 dark=vec3(.084,.18,.72);
    vec3 gold=vec3(1.,.384,.066);
    vec3 color=mix(dark,vec3(.427,.117,.216),ss(crest-.18));
    color=mix(color,gold,ss(1.61*node+.57*pow4(crest)));
    color=mix(color,vec3(1.,.824,.49),ss(pow8(h.z)*.61+.51*pow4(node)));
    float w=rail?1.84:2.26+1.41*pow4(h.z)+flight;
    float glow=(.086+.142*crest+.56*node+.27*pow8(crest))*(.25+.67*r.y+1.1*pow8(h.z));
    glow*=.89+.43*wave(a*6.+b*2.,turn(3));
    glow*=.50+.63*smoothstep(-1.77,-.31,z);
    glow*=1.-smoothstep(1.83,2.29,abs(x));
    glow*=1.-smoothstep(1.65,1.83,abs(z));
    if(rail){glow*=1.04+.7*crest;color=mix(color,vec3(.82,.41,.18),.23);}
    glow*=.85+.63*pulse(a*3.+b*6.,turn(4));
    Dot d=photon(p,color*glow,w);
    if(r.z>.9992&&node>.45){d.spike=.83;d.c*=2.;}
    return d;
}

#include "res://shaders/aether/project.gdshaderinc"

// FVPROV1 2257 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI5ODQyZjFhYWE2ZDdlOTVlNDM1Y2Y3N2EwYmMyNzcyOWUwYzQ1ZmUzYjE2YTQ4YjY1ZjQxZTkzZGZjZDgxOTMxIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL2R1bmVzLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiNzY1Nzg4ZGVjY2VlZGQ5NWZiMDRjN2ZjYjBhM2U5M2M0YWJmNzI0NjQ0NGQ5MzcyYzIyYzJmMTU3ZWVlOWRmMDc0MjQ4ZDZhYjliM2Y0NjEzNWJlOGQzY2Q5MDI3NjFjMDE5ZWUwZGY4ZGIyMjgwYjRmMjFmOTc4MjQyOTlhMDYifV19XQ== FVPROV1-END

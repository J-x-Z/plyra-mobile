// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type canvas_item;
render_mode unshaded, blend_add;
#include "res://shaders/aether/field.gdshaderinc"
// Orthogonal 3:2:5 harmonics braided with a five-cusp epicycle and scattered beads.
Dot scene_dot(uint id,vec4 h,vec4 r){
    bool silk=id%4u==2u;
    if(silk) {
        uint m=id/4u;
        h.x=fract(float(m/12u)*.61803398875);
        h.y=(float(m%6u)+.13)/5.24;
        h.y=(floor(h.y*91.)+.5)/91.;
        r.w=(m%12u<6u)?.2:.67;
    }
    float t=h.x*TAU;
    float j=floor(h.y*91.);
    float v=(j+.5)/91.;
    float u=v*2.-1.;
    float fuzz=fract(h.y*91.)-.5;
    float phase=turn(2).x;
    float spec=spectrum(int(j));
    float phi=.48*u+.032*spec+.009*fuzz;
    vec2 a=turn(0);
    float lead=pulse(4.*t-u*1.57,turn(6));
    float intensity=.13+.45*hash1(int(j))+1.24*lead+.22*spec;
    float w=1.95+.94*pow4(h.z);
    vec3 p;
    vec3 c;
    if(r.w<.575) {
        float x=.60*sin(3.*t+.97+.55*a.x+phi);
        float y=.535*sin(2.*t+.38+phi*.59);
        float z=.46*sin(5.*t+.5*a.y-phi*.79);
        p=vec3(x,y,z);
        p=ry(rx(p,.26*turn(1).y-.17),-.29+.45*a.y);
        p=rz(p,.31+.37*a.x);
        c=mix(vec3(.046,.21,.97),vec3(.48,.83,1.),ss(.42+.46*cos(5.*t+u)+.32*lead));
        c=mix(c,vec3(.62,.24,.93),.60*pow4(u));
        intensity*=.215;
    }else{
        float rad=.72+.082*sin(2.61*u+.4*phase);
        vec2 xy=rad*cis(2.*t+phi*.24)+(.155+.089*u)*cis(-3.*t-phi*.24);
        float z=.215*sin(5.*t-phi)+.059*u;
        p=vec3(cmul(xy,a),z);
        p=rx(p,.39+.19*turn(1).x);
        p=rz(p,-.1);
        c=mix(vec3(1.,.215,.042),vec3(1.,.79,.47),.55+.42*cos(5.*t+u));
        intensity*=.291;
        if(r.w>.932) {
            p.xy*=1.+.21*pow8(h.w);
            intensity*=.52;
        }
    }
    if(!silk)p+=sphere(r.xy)*(.003+.088*pow8(r.z))*h.z;
    p*=.85;
    float bright=pow8(pow8(h.z));
    Dot d=photon(p,c*intensity*(.42+1.23*pow4(h.z)+1.7*bright),w+1.45*bright);
    if(silk){
        d.w=1.92;
        d.c=c*(.074+.13*spec+.25*lead+.1*pow4(u));
    }
    if(h.z>.9995&&r.x>.67){d.spike=.69;d.c*=1.44;}
    return d;
}

#include "res://shaders/aether/project.gdshaderinc"

// FVPROV1 2215 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI0OGRlMjMyOWI4ZWZhNDI4YzE5MzE2MDRkMTlhYTRmODU2NDNjZTgxMThjYTlmNmVjMTdhNjBkOGQxYmU1YzIxIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL2Nyb3duLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiN2M2NDkzOTA2OGU5NmU5ZmZhYWU5ODg3NzU5Y2QyODZkMTcwYzM5NGZhZjkyY2Y2Y2JmYWM5MjA3ZTQ4ODcxM2YwMGE5OWQ1NzJhYmYwNDZmZDg5NmIwMDA4YjExMjQyMGViNmMyMjkwODk1N2M0ODRiZjRkMTg3NWFlMWJjMDcifV19XQ== FVPROV1-END

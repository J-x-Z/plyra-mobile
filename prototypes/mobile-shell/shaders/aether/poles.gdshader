// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type canvas_item;
render_mode unshaded, blend_add;
#include "res://shaders/aether/field.gdshaderinc"
// Nested dipole shells r=L sin²(theta). Field lines converge at the poles
// of the core. Azimuthal twist and equatorial density respond to the QFT.
Dot scene_dot(uint id,vec4 h,vec4 r) {
    bool arc=id%4u==1u;
    if(arc){
        uint m=id/4u;
        h.x=fract(float(m/51u)*.61803398875);
        h.y=(floor((float(m%17u)+.5)*4.88)+.5)/83.;
        h.z=(float(m%3u)+.5)/3.;
        r.w=.36;
    }
    float j=floor(83.*h.y);
    float n=hash1(int(j));
    float spec=spectrum(int(j));
    float theta=h.x*PI;
    float phi=TAU*(j+fract(h.y*83.)*.16)/83.;
    vec2 spin=turn(1);
    float layer=floor(3.*h.z);
    float L=.47+.201*layer+.039*spec+.045*wave(phi*3.,turn(2));
    float dist=L*sq(sin(theta));
    float twist=.39*wave(phi*2.+theta,turn(3));
    phi+=theta*(.49+.14*turn(0).x)+twist;
    vec3 p=vec3(cis(phi)*sin(theta)*dist,cos(theta)*(.35+.66*dist)).xzy;
    p.xz=cmul(p.xz,spin);
    vec3 red=vec3(1.,.036,.072);
    vec3 blue=vec3(.093,.141,1.);
    vec3 ice=vec3(.57,.70,1.);
    vec3 c=mix(red,blue,smoothstep(.64,1.98,theta+.17*twist));
    float flux=pulse(4.*theta+2.*phi,turn(6));
    float strength=.28+.69*pow4(n)+.54*spec+1.05*flux;
    float gain=.19*strength*smoothstep(.018,.41,dist);
    float w=1.83+.83*n;
    c=mix(c,ice,.45*flux+.31*pow8(r.x));
    if(!arc)p+=sphere(r.xy)*(.003+.061*pow8(r.z))*h.w;
    else {gain*=1.9; w=2.14;c=mix(c,vec3(.97,.83,.92),.25); }
    if(r.w>.707&&r.w<.86){
        p=sphere(h.xy)*.322;
        p.xz=cmul(p.xz,turn(0));
        float inc=ss(1.-abs(p.z)*2.71);
        c=mix(vec3(.77,.091,.27),ice,ss(.46-.94*p.y));
        gain=.012+.068*sq(inc)+.043*pow8(.5+.5*sin(84.*p.y));
        w=2.18;
    }else if(r.w>=.86){
        float z=h.x>.5?-1.:1.;
        float s=fract(h.x*2.);
        float coil=TAU*13.*s+phi;
        float flare=(.002+.043*pow4(h.w))*(.47+2.21*s);
        p=vec3(cis(coil)*flare,z*(.34+.59*s)).xzy;
        p.xz=cmul(p.xz,turn(3));
        p.x+=.04*sq(s)*turn(1).y;
        gain=.181*(1.-s)*(.58+.73*pulse(s*11.,turn(7)));
        w=2.+1.95*pow4(r.y);
        c=mix(z>0.?red:blue,ice,.25+.62*pow4(h.w));
    }
    p=rz(rx(p,.42+.26*turn(0).y),-.41+.16*turn(1).y);
    Dot d=photon(p,c*gain*(.51+1.72*pow4(h.w)),w);
    if(h.w>.9993&&r.z>.48)d.spike=.71;
    return d;
}

#include "res://shaders/aether/project.gdshaderinc"

// FVPROV1 2509 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJlMjcxOTYxMzdjMzcxODczOWFhNGQwNTM1M2JiNDg5YjVmMjQ2Yjc1N2U5ZmVhYzJhNDZmMGUyMTg2YTc0MTY2IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL3BvbGVzLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiODY5MWM1MzQwZTFjMmEyYWEzZjg2NTJkN2FjNmI5ZThmZDZjNjE4YmY1MWUzNTc4MTI1ZmUzZGRjNWYyYWY4OTBhZTJmY2NlMTRjNTY5YjI0MzRjYjE4YjZkYWVjZTAxMjA5MjQyYzY4MjFkYTAxMTQyMGViMzEzNzBkZGM2MDUifV19XQ== FVPROV1-END

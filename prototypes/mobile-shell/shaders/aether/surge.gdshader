// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type canvas_item;
render_mode unshaded, blend_add;
#include "res://shaders/aether/field.gdshaderinc"
// Three twisted ribbon conductors. Discharges split from the same parent
// path at their branch points. Three spectral scales set the turbulence.
float fracture(float x,float seed,vec2 ph) {
    float p=x+.026*wave(x*3.+seed,ph)+seed;
    return (noise1(5.*p)-.5)*.136+(noise1(18.*p+57.)-.5)*.061+
           (noise1(73.*p+3.)-.5)*.030+(noise1(187.*p)-.5)*.016;
}
Dot scene_dot(uint id,vec4 h,vec4 r) {
    float u=h.x;
    float strand=floor(h.y*172.);
    float span=(strand+.5)/172.;
    float fuzz=fract(h.y*172.);
    bool isSilk=id%4u==1u;
    if(isSilk){
        uint row=id/4u;
        span=(float(row%18u)+.5)/18.;
        strand=floor(span*172.);
        u=fract(float(row/18u)*.61803398875);
        r.w=.29;
    }
    bool bolt=r.w>.736;
    float path=floor(3.*span);
    float band=fract(span*3.);
    float v=2.*band-1.;
    float jitter=hash1(int(strand));
    float spec=spectrum(int(strand));
    vec2 q0=turn(1);
    vec2 q1=turn(2);
    vec2 q2=turn(5);
    vec2 q3=turn(7);
    float wAspect=smoothstep(.67,1.33,av_canvas.x/av_canvas.y);
    float x=(u-.5)*4.75;
    float offset=0.;
    float branch=0.;
    if(bolt) {
        float arc=floor(r.z*31.);
        path=floor(r.x*3.);
        if(r.w>.924) {
            float pivot=hash1(int(arc)+23);
            float startX=(hash1(int(arc)+47)-.5)*3.67;
            float extent=(-.28-.64*pivot)*u;
            x=startX+extent;
            offset=extent*(.24+.56*pivot)*(hash1(int(arc))>.5?1.:-1.);
            branch=u;
        }
        v=0.;
    }
    float a=2.35*x+path*TAU/3.+.81*wave(x*1.37+.42,turn(0));
    float centre=.232*wave(x*2.04+.77,q0)-.085*wave(x*3.4,q1);
    float spread=.21+.148*wave(2.51*x+1.13,q1);
    float ph=a+.69*v+.038*spec;
    float distanceToCore=spread+v*(.064+.041*cos(3.95*x+.62*path));
    vec2 cross0=vec2(cos(ph),sin(ph))*distanceToCore;
    float shake=fracture(x,path*3.9,q2);
    float current=pulse(3.34*x+path*2.1+.52*v,q3);
    float dash=ss(.49+.55*wave(3.*x+path+v,q2));
    float width=1.7;
    float luminosity=.052;
    vec3 c=mix(vec3(.033,.105,1.),vec3(.48,.092,.965),ss(.49+.48*cos(a*.69+path)));
    if(path>1.5)c=mix(vec3(.41,.045,.97),vec3(1.,.087,.236),ss(.45+.54*wave(x*1.65,q0)));
    if(bolt){
        float seed=floor(r.z*31.);
        cross0.x+=.78*shake+offset+.93*branch*fracture(2.*x,seed,q3);
        cross0.y+=.047*noise1(14.*x)+.57*offset;
        c=mix(c,vec3(.69,.85,1.),.48+.46*current);
        luminosity=(.095+.28*dash+.42*current)*(1.-branch)*(.85+.33*wave(x+path,q3));
        width=2.1+2.31*current;
        cross0+=cis(TAU*h.z)*(.002+.024*pow8(h.w));
    }else{
        cross0+=cis(a+1.4)*(.021*sin(x*7.+v)+v*.037*wave(3.4*x+path,q2));
        float grain=.033*pow4(r.x)*fuzz;
        if(isSilk)grain=.0;
        if(r.w>.548)grain+=.26*pow4(h.w)*(.42+.7*dash);
        cross0+=cis(h.z*TAU)*grain;
        cross0.x+=.026*noise1(1.67*x+jitter);
        c=mix(c,vec3(.59,.77,1.0),.42*pow4(v)+.25*current);
        luminosity=(.026+.126*pow4(v)+.094*spec+.165*current)*(.31+1.08*pow4(jitter)+.56*dash);
        width=2.33+2.11*pow8(r.x);
        if(isSilk){luminosity=.124+.25*dash+.45*current;width=2.33;}
        if(r.w>.548)luminosity*=.78;
    }
    vec3 p=vec3(x,centre+cross0.x,cross0.y+.14*wave(1.7*x,turn(0)));
    p=rz(p,mix(1.27,.235,wAspect));
    luminosity*=1.-smoothstep(1.78,2.37,abs(x));
    Dot d=photon(p,c*luminosity,width);
    if(h.w>.99926&&dash>.38){d.spike=.85;d.c*=2.4;d.w=3.5;}
    return d;
}

#include "res://shaders/aether/project.gdshaderinc"

// FVPROV1 3715 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiZmUwYjc5NGJhZDc4YzNjMWUzNTkzMWE1YjIyZDk1ZTVjMjBhZDY1MjZkOTNlYTA0NjY2OTlhM2RhMTQ5NjU4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL3N1cmdlLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiY2E2ZjU2YjE4NmZmNmIzZWQ0ZTk0ZTMzMWZlZWEwNWMwNmE0MjY0ZTgwYzJhNjI0ZTMyZGFjMzRjYzYxMDE2ZTlmYTAzZDc2NDUyMjNkZTYzYmUzMjI5Nzc2NGFiZmJmNGZkYTUzYTY5NjVjMWUxNGFlNjg2NDdjZjg2N2MzMGMifV19XQ== FVPROV1-END

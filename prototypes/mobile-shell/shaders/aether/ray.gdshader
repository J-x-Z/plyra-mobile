// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type canvas_item;
render_mode unshaded, blend_add;
#include "res://shaders/aether/field.gdshaderinc"
// Mobula. A continuous travelling bend runs from the shoulder to each
// fin tip, with a separate lag down the tail and two rolled cephalic fins.
Dot scene_dot(uint id,vec4 h,vec4 r){
    float school=r.w<.846?0.:(r.w<.947?1.:2.);
    float g=school*1.9;
    float side=h.w>.5?1.:-1.;
    float u=h.x;
    float v=h.y;
    vec2 swim=cmul(turn(4),cis(g));
    vec2 turn0=turn(0);
    vec3 p,c;
    float w,intensity;
    vec3 uv=vec3(.055,.083,.417);
    vec3 cloud=vec3(.30,.75,1.);
    vec3 pearl=vec3(.78,.70,1.);
    float band=spectrum(int(h.y*31.));
    if(r.z<.861){
        if(r.z<.076)v=v<.5?.009*h.z:1.-.012*h.z;
        float shoulder=.245*exp2(-15.*u*u);

        float front=(.18+shoulder)*(1.-u*u)+.056*sin(u*PI)-.036*u;
        float rear=-.204-.196*exp2(-17.*u*u)+.174*u+.049*sin(u*PI*2.);
        rear=mix(rear,-.027,smoothstep(.54,1.,u));
        float z=mix(front,rear,v)-.212*u*u+.045;
        float load=wave(3.02*u+1.44*(1.-u)*v+1.25,swim);
        float thick=.098*exp2(-92.*sq(u))+.056*sqrt(1.-u);
        float y=.39*pow(u,1.84)*load+.067*sq(u);
        y+=thick*(.20+.8*sin(PI*pow(v,.73)))*(r.x<.12?-.58:1.);
        y-=.027*v+.034*sin(v*PI)*sin(u*PI);
        p=vec3(side*1.13*u,y,z);
        float line=pow8(.5+.5*sin(89.*u+2.7*cos(v*3.8)+1.8*v));
        float dash=pow8(.5+.5*sin(v*29.+sin(u*13.)*3.+2.*v));
        float freckles=pow8(pow4(.5+.5*cos(u*117.+2.5*sin(v*62.))))*pow4(.5+.5*cos(81.*v+sin(u*74.)));
        float edge=pow8(abs(v*2.-1.));
        float pulse0=pulse(6.0*u+1.04*v,turn(3));
        c=mix(uv,cloud,ss(.54*u+.23*pulse0+.57*line+.32*edge));
        c=mix(c,pearl,ss(.59*pow4(u)+freckles+.48*edge));
        intensity=(.028+.062*line+.23*edge+.048*dash+.71*freckles)*(.75+.36*pulse0+.36*band);
        w=1.82+.63*pow4(h.z);
        if(r.z>.68) {
            p+=sphere(vec2(h.z,r.x))*(.004+.086*pow4(r.y));
            p.z-=.37*pow8(r.y)*u;
            intensity*=.62;
        }
    }else if(r.z<.93){
        float len=u*1.09;
        p=vec3(.207*wave(4.*u+g,turn(2))*u,-.04-.067*u+.146*wave(5.*u+g,swim)*u,-.34-len);
        p.xy+=cis(v*TAU)*(.016*(1.-u)+.001);
        p+=sphere(vec2(h.z,r.y))*(.002+.035*pow4(r.x));
        c=mix(cloud,pearl,u);w=1.46;
        intensity=(.16+.20*pulse(14.*u,turn(6)))*(1.-u);
    }else if(r.z<.981){
        float a=v*TAU;
        p=vec3(side*(.136+.048*u-.112*u*u),.026+.121*u-.093*sin(u*PI),.294+.243*u);
        p.xy+=cis(a)*(.017+.027*sin(u*PI));
        p.y+=.026*u*turn(3).x;
        c=mix(cloud,pearl,u);
        w=1.7;intensity=.066+.17*pow8(u);
    }else{
        p=vec3(side*.151,.085,.295)+sphere(h.xy)*.012;
        c=vec3(.60,.87,1.);w=1.79;intensity=.044;
    }
    p=ry(p,-.23-.31*turn0.y);
    p=rx(p,-.88+.125*turn(1).x);
    p=rz(p,.39+.16*turn0.x);
    p.y+=.092+.072*swim.x;
    p*=.924;
    if(school>.5){
        float wide=smoothstep(.66,1.45,av_canvas.x/av_canvas.y);
        p*=school<1.5?.49:.33;
        p+=school<1.5?vec3(-.34-.82*wide,1.17-.61*wide,-.72):vec3(.38+.69*wide,-1.44+1.13*wide,-1.06);
        intensity*=.53;
    }
    Dot d=photon(p,c*intensity*(.42+1.07*pow4(r.y)+1.08*pow8(h.z)),w+.84*pow8(r.y));
    if(h.z>.99935&&r.y>.5)d.spike=.6;
    return d;
}

#include "res://shaders/aether/project.gdshaderinc"

// FVPROV1 3432 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI3OGMyNTZhMDVlNzdjOGU0OTczYzJhMTE0NTA2YmUwNzhhODIxMGVhZTI4NjNjMjQxNjhiMTUzODRlN2Y5Y2ZlIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL3JheS5nZHNoYWRlciJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjBmNTI0ZDEyYzQ5ODg1MmQzNWQxNzkzZDFlOWVmNGMwZmJiODNlM2Y0NzAwNDQzNWZjNTJlYjlmNjczOTI2M2MzOGZlMGQ0OGVhYjM1MWVkNzQxMTQ4NWY1ZWJiYzI0ODQ5OTM1ZTkyZTFjOGYyYzg3ZGY3NzIxMTAwZWQzYjA1In1dfV0= FVPROV1-END

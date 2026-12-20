// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type canvas_item;
render_mode unshaded, blend_add;
#include "res://shaders/aether/field.gdshaderinc"
// Umbrella, radial canals, rim, oral arms and marginal tentacles.
Dot scene_dot(uint id,vec4 h,vec4 r){
    float group=r.w<.795?0.:(r.w<.918?1.:2.);
    float g=group*1.95;
    float u=h.x, a=TAU*h.y;
    float choice=r.z;
    vec2 beat=cmul(turn(6),cis(g));
    vec2 drift=turn(2);
    float flex=wave(.2,beat);
    float bell=.491+.041*flex;
    float ht=.37-.035*flex;
    float tint=.5+.5*cos(a*4.+.8);
    vec3 ice=vec3(.32,.71,1.);
    vec3 uv=vec3(.132,.129,.97);
    vec3 coral=vec3(.97,.188,.42);
    vec3 p,c;float gain=1.;float w=2.24;
    float rim=.0;
    if(choice<.495){
        float phi=1.826*sqrt(u);
        if(choice<.077){phi=1.832-.044*pow4(u);rim=1.;}
        if(choice>.413){a=TAU*(floor(32.*h.y)+(.5-r.x)*.128)/32.;}
        float rad=sin(phi)*bell;
        float scallop=cos(a*16.);
        rad*=1.-(.018+.026*phi)*(.42-.58*scallop)*sin(phi);
        rad*=1.+.025*wave(3.*a,drift);
        float y=ht*(cos(phi)+.25);
        y+=pow4(phi/1.84)*(.027*scallop+.013*cos(a*48.)+.024*wave(4.*a,turn(3)));
        p=vec3(rad*cos(a),y,rad*sin(a));
        float freckle=pow8(.5+.5*sin(a*24.+cos(phi*21.)))*pow4(.5+.5*cos(46.*phi+a*3.));
        float crossfade=ss(.36+.46*cos(2.81*phi+a)+.18*turn(2).y);
        c=mix(uv,ice,.24+.35*crossfade+.24*rim);
        c=mix(c,coral,.6*pow4(tint)*(.36+.64*rim));
        gain=(.050+.22*rim+.14*pow8(.5+.5*scallop)+.50*freckle)*(choice>.413?1.13:1.);
        gain*=.55+.60*sin(phi)+.31*wave(6.*phi,beat);
        gain+=.1*pow8(.5+.5*cos(phi*7.+a*2.));
        p+=sphere(vec2(h.w,r.y))*.015*pow4(h.z);
        w=2.4+.93*rim;
    }else if(choice<.614){
        // Four curved luminous horseshoes below the bell.
        float side=floor(4.*h.y);
        float az=side*1.571+.22;
        float phi=-2.74+5.48*u;
        float radius=.098+(fract(h.y*4.)-.5)*(.039+.019*sin(phi*5.));
        p=vec3(.145+radius*cos(phi),.188+.055*cos(phi)+.03*sin(phi*3.)+.022*flex,.77*radius*sin(phi));
        p.xz=rot(p.xz,az);
        p+=sphere(vec2(h.w,h.z))*r.x*.028;
        c=mix(coral,ice,.34+.32*sin(2.*phi));gain=.094+.056*cos(3.*phi);
    }else if(choice<.792){
        float branch=floor(h.y*5.);
        float phase=branch*TAU/5.;
        float v=fract(h.y*5.)-.5;
        float b=phase+u*5.3+.57*wave(u*4.-g,turn(4));
        float r0=.108+.126*sin(PI*u)+.022*cos(12.*u+phase);
        float range=.152*(.24+.76*sin(PI*pow(u,.8)));
        float twist=25.*u+.86*sin(43.*u)+b;
        float y=.199-u*(.934+.128*cos(phase))+.053*v*sin(twist);
        p=vec3(cis(b)*(r0+range*v*cos(twist)),y).xzy;
        p.xz+=cis(b+1.57)*v*range;
        p.xz+=u*u*vec2(.238*wave(3.*u+g,drift),.147*sin(u*5.));
        c=mix(uv,coral,.6+.32*sin(phase+u*8.));
        c=mix(c,ice,ss(2.*abs(v))*.78);
        gain=(.155+.45*pow4(2.*v))*(1.-.60*u);
    }else{
        float j=floor(h.y*72.);
        float phi=j*TAU/72.;
        float z1=hash1(int(j)+3);
        float v=u*(.41+.88*z1);
        float q=spectrum(int(j));
        float rad=bell*.95*(1.+.021*cos(phi*16.));
        float trail=phi+v*(.035+.25*z1);
        p=vec3(cis(trail)*(rad*(1.-.34*v)+v*.078*sin(phi*7.)),-v).xzy;
        p.y+=.025*cos(phi*16.)+.021*wave(4.*phi,turn(3));
        p.x+=v*(.30*wave(2.68*v+g,drift)+.037*wave(v*10.+phi,turn(4)));
        p.z+=v*.16*wave(v*3.3+phi,turn(2));
        p.xz+=cis(phi)*v*.014*sin(19.*v+phi+2.*drift.x);
        p+=sphere(vec2(h.z,h.w))*(.0012+.006*v*pow4(r.y));
        c=mix(ice,mix(uv,coral,q),.26+.58*ss(u+.42*sin(phi)));
        gain=(.10+.15*z1+.15*q+1.7*pulse(13.*v+phi,turn(7)))*(1.-u*u);
        w=1.45+z1*.78;
    }
    p.y+=.278+.024*flex;
    p.xz=cmul(p.xz,turn(0));
    p=rz(rx(p,-.20+.18*drift.x),-.33+.13*drift.y);
    p.y+=.047*turn(1).x;
    if(group>.5){
        float aspect=av_canvas.x/av_canvas.y;
        float wide=smoothstep(.65,1.52,aspect);
        p*=group<1.5?.48:.34;
        p=rz(p,group<1.5?.68:-.13);
        p+=group<1.5?vec3(-.686-.51*wide,1.02-1.39*wide,-.82):vec3(.73+.55*wide,-1.13+1.55*wide,-1.25);
        p.xy+=.124*cmul(cis(g),drift);
        gain*=group<1.5?.72:.61;
        w*=.98;
    }else {p.x+=.06*turn(1).x;}
    float spark=.39+.56*pow4(h.z)+1.32*pow8(r.x);
    Dot d=photon(p,c*gain*spark,w+.73*pow4(r.x));
    if(h.z>.9992&&r.y>.76)d.spike=.5;
    return d;
}

#include "res://shaders/aether/project.gdshaderinc"

// FVPROV1 4505 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI3MzMwMWI3NDNhMWRhNjE3NDAzNDk2NTdhMWUyYzhmMWE2YjVjMjU0ZTQwMGQ5NTIzY2FkYjA1M2Q2MTQ5MmI4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL3BlbGFnaWEuZ2RzaGFkZXIifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJlNDFlNzQyOWNlMmY0N2I4NmVkNWE1MTM0ZWVlNGU2ZmY0NTI0NDY5MGM3ZWExMTg2MjM4NGQ0NjFiM2ZmNDUzNjI5MmU5MzQ2NGViNTZlNDMyNzhiMGMwZDY1MTgxN2E3NzFhMzhkMmRhZmEyMzBhYjYyMGMyMDMxOThjMGUwYyJ9XX1d FVPROV1-END

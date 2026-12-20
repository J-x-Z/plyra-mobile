// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type canvas_item;
render_mode unshaded, blend_add;
#include "res://shaders/aether/field.gdshaderinc"
// A ruled transmission grating. sin(theta_m)=m*lambda/pitch at normal incidence.
// A restricted palette emphasizes the violet and red ends of the visible spectrum.
vec3 chroma(float w){
    vec3 a=mix(vec3(.44,.038,.98),vec3(.054,.183,1.),smoothstep(389.,453.,w));
    vec3 b=mix(vec3(.088,.69,.98),vec3(.87,.62,.21),smoothstep(490.,579.,w));
    vec3 c=mix(vec3(1.,.316,.036),vec3(.97,.025,.071),smoothstep(599.,708.,w));
    return mix(mix(a,b,smoothstep(448.,498.,w)),c,smoothstep(552.,604.,w));
}
Dot scene_dot(uint id,vec4 h,vec4 r) {
    float u=h.x;
    float g=r.w;
    float beam=.021+.006*moment(2).x;
    float tilt=.19+.14*turn(1).y;
    float spect=spectrum(int(h.z*31.));
    vec3 p,c;
    float w,lightness;
    float jitter=pow8(r.z);
    vec2 spot=cis(h.y*TAU)*(.37+1.96*pow8(h.z))*beam;
    vec2 drift=turn(0);
    if(g<.20){
        // Incident and zeroth-order white beams.
        float x=(u-.54)*6.68;
        p=vec3(x,spot*(.46+.18*x*x));
        p.z+=.044*jitter*wave(7.*x+TAU*h.z,turn(3));
        c=mix(vec3(.14,.31,.99),vec3(.86,.89,1.),1.-h.z);
        lightness=(.104+.49*pow8(1.-h.z))*(.45+.52*pulse(7.*x,turn(6)));
        if(x>.0)lightness*=.054;
        w=2.47;
    }else if(g<.744){
        float lane=floor(32.*h.z);
        float nm=389.+(lane+.5)*10.;
        if(g>.484)nm=389.+320.*h.z;
        float order=h.w<.24?-1.:1.;
        float diff=order*nm/(942.+72.*moment(2).x);
        if(av_tune.w!=0.)diff*=1.+(av_tune.w>0.?.131:.059)*sin(PI*abs(av_tune.w));
        float cosine=sqrt(max(.001,1.-diff*diff));
        float rad=2.56*u;
        float distort=pow4(r.y);
        p=vec3(cosine*rad,diff*rad,0.);
        p.yz+=spot*(.59+distort*.89)*(.41+rad*.37);
        p.z+=.14*rad*wave(nm*.016,turn(1))+.054*rad*(r.x-.5);
        p.y+=.018*rad*wave(nm*.114+5.*u,turn(2));
        c=chroma(nm);
        float flash=pulse(rad*6.+nm*.021,turn(6));
        float flux=(.244+.54*spect+.37*flash)*(.33+.57*pow4(r.x));
        lightness=flux*ss(.07+1.78*u)*(1.-smoothstep(.56,1.,u));
        if(g>.484)lightness*=.44;
        if(order<0.)lightness*=.69;
        w=2.1+1.91*pow8(r.x);
    }else if(g<.928){
        float layer=floor(47.*h.y);
        float y=(u-.5)*1.196;
        float z=(layer/46.-.5)*.85;
        float x=(h.w<.5?-1.:1.)*.07;
        p=vec3(x,y,z);
        float edge=0.;
        if(layer<1.||layer>45.||abs(y)>.584)edge=1.;
        if(g<.785){
            float signY=h.z>.5?1.:-1.;
            p.yz=vec2(.596*signY,.85*(u-.5));
            edge=.89;
        }
        p+=sphere(r.xy)*.004*pow4(h.z);
        c=mix(vec3(.17,.22,.82),vec3(.81,.73,1.),ss(.49-.37*y-.38*z));
        c=mix(c,chroma(557.+y*265.),.32);
        lightness=(.025+edge*.26+.077*pulse(5.*y+3.*z,turn(3)))*(.22+.78*r.x);
        w=2.04;
    }else{
        float angle=h.x*TAU;
        float rad=.012+.39*pow8(h.w);
        p=sphere(h.xy)*rad*vec3(1.19,.86,.86);
        c=mix(vec3(.24,.47,1.),vec3(1.,.74,.96),.5+.49*cos(angle));
        lightness=.085+pow8(r.y)*.68;
        w=2.;
    }
    p=ry(p,.35+.34*drift.x);
    p=rx(p,.27+.09*drift.y);
    float wide=smoothstep(.64,1.46,av_canvas.x/av_canvas.y);
    p=rz(p,mix(-1.37,-tilt,wide));
    p.xy+=mix(vec2(.0,.38),vec2(-.24,.0),wide);
    Dot d=photon(p,c*lightness,w);
    if(r.y>.9988&&r.z>.68){d.spike=.66;d.w=2.9;d.c*=2.;}
    return d;
}

#include "res://shaders/aether/project.gdshaderinc"

// FVPROV1 3571 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkMTU2N2ViZTM1NjA1ZTE3ZDVjZDQ0ODYzNzNkODRkOGE4NDAwZmMzMzk2YjU0M2E2MTBhZTc1MzE3MTIwZTdiIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL3ByaXNtLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiZmY5MjEzNGU1MzdhYTFmY2FmYjVmNWNhZmNkZjVkYThjNDkyNDFjZTZmZjUzODZmZGUxYjFjMDA2ZWJlM2IxMTAwMzczMDkxODc0MWUxZDUyOGU4NzE1YmMxNDAzNzk2MWYzYTNlNDQ3NzgwYzFiMjA1NWU2NjI1MWI5YmU3MDEifV19XQ== FVPROV1-END

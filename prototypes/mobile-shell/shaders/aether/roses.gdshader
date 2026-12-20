// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type canvas_item;
render_mode unshaded, blend_add;
#include "res://shaders/aether/field.gdshaderinc"
#include "res://shaders/aether/petals.gdshaderinc"
Dot scene_dot(uint id,vec4 h,vec4 r) {
    float n=floor(h.w*14.);
    float k=fract(h.w*14.);
    float a=n<1.?0.:(n<6.?(n-1.)*TAU/5.:(n-6.)*TAU/8.+.38);
    float rad=n<1.?0.:(n<6.?.368:.558);
    float y=n<1.?.493:(n<6.?.312:.040);
    float b=n<1.?.11:(n<6.?.68:1.20);
    float size=n<1.?.385:(n<6.?.328:.277);
    y+=.041*sin(n*9.431);
    vec3 center=vec3(sin(a)*rad,y,cos(a)*rad);
    vec2 orbit=turn(0);
    b+=.092*sin(n*3.44)+.06*turn(1).x;
    Dot d;
    if(k<.73){
        d=rosace(vec4(h.xyz,k/.73),r,n/13.,0.);
        d.p=center+ry(rx(rz(d.p,n*1.75),b-1.571),-a)*size;
        float facing=cmul(center.xz,orbit).y;
        d.c*=mix(.36,1.40,smoothstep(-.28,.52,facing+.38*center.y))*(.95+.25*cos(n*3.86));
        d.c*=mix(vec3(1.,.72,.77),vec3(.96,1.47,1.50),.5+.5*sin(n*2.347));
        d.c*=1.98;d.w*=1.15;
        // Hairline phosphor, brightest on the folds facing the viewer.
        d.c*=.66+.74*smoothstep(-.12,.155,cmul(d.p.xz-center.xz,orbit).y+.48*(d.p.y-center.y));
    }else if(k<.835){
        // Luminous sepals and sprays of pale gypsophila.
        float j=floor(h.y*23.);
        float v=h.x;
        float side=(fract(h.y*23.)-.5);
        float phi=j*TAU/23.;
        float w=sin(PI*v);
        vec3 p=vec3(.08+.627*v+.067*cos(j*17.),-.413+.48*v+.22*cos(j*3.32)*v,.0);
        p.x+=.083*sin(v*PI*1.59);
        p.z+=.24*w*side+.036*cos(j+v*PI);
        p.y+=.069*w*abs(side)*2.;
        p*=vec3(1.03,.84,1.);
        p.xz=rot(p.xz,phi+v*.28);
        float e=1.-abs(side)*2.;
        float glow=.085+.25*pow8(e)+.29*pow8(1.-e);
        vec3 color=mix(vec3(.35,.28,.52),vec3(.86,.62,.47),v);
        if(r.x>.65){
            float bud=floor(v*8.);
            float theta=bud*2.4+j;
            p.y+=.085+.16*hash1(int(j))+.024*sin(31.*v);
            p.xz+=cis(theta)*(.035*v);
            p+=sphere(r.zw)*(.042*r.y+.052*v);
            color=vec3(.96,.68,.456);
            glow=(.21+1.1*pow4(r.y))*(.37+v);
        }
        d=photon(p,color*glow,2.6+1.86*pow4(h.z));
    }else if(k<.911){
        float v=h.x;
        float s=(v-.295)/.705;
        vec3 p=mix(vec3(.0,-.446,.0),center,s);
        p.xz+=cis(a+.38)*(.054+.019*cos(n));
        p.xz+=cis(h.y*TAU)*(.015+.011*v);
        p.y-=.09*(1.-v)*hash1(int(n));
        vec3 c=mix(vec3(.76,.255,.126),vec3(.58,.23,.42),v);
        d=photon(p,c*(.115+.39*pow4(h.z))*(1.-.59*v),2.33);
    }else{
        float s=h.y<.5?-1.:1.;
        float u=fract(h.y*2.)-.5;
        float v=h.x;
        vec3 p;
        if(r.z<.45){
            float phi=TAU*v;
            p=vec3(s*.157*(1.-cos(phi)),.093*sin(phi)+s*.046*sin(PI*v),.058*sin(phi)*s);
            p.yz+=rot(vec2(.124*u,0.),phi*1.5);
        }else if(r.z<.82){
            p=vec3(s*v*(.29+.13*sin(PI*v)),-.42*v+.058*sin(TAU*v)+s*.08*v,.10*sin(PI*v));
            p.xy+=rot(vec2(u*.094,.0),sin(v*4.)*1.9);
            p.x+=s*.052*turn(3).y*v;
            p.z+=v*.058*turn(2).x;
        }else p=vec3(.11*cos(TAU*v),.081*u,.11*sin(TAU*v)-.06);
        p+=vec3(.0,-.42,.083);
        float e=pow8(2.*abs(u));
        vec3 c=mix(vec3(.96,.42,.27),vec3(1.,.82,.65),e);
        d=photon(p,c*(.049+.28*e+.085*pow4(h.z)),2.1+1.2*r.x);
    }
    d.p.xz=cmul(d.p.xz,orbit);
    d.p=rz(rx(d.p,.33+.12*turn(2).x),-.085+.045*turn(1).x);
    return d;
}

#include "res://shaders/aether/project.gdshaderinc"

// FVPROV1 3579 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkNmQ1MTVkNjgzYjU4ZmNjYmFkY2E1MjA0Y2MxZTA4NWRkZThkYjA0YmVjNDY2MDFlODk2ZDA4YTBjMWJjNTQ5IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL3Jvc2VzLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiZWQ1NGVlY2Q5ZWUwNzc0ZGFjMTBmN2Q1ZmIyNWVmOWJjOGM5NDY5MTQxN2Q4NDhmOWNmNDVhNTExMzE5Y2E5YmY2NDY4MjZjOGMxZmM4NjA5N2JmYzdmMDYzNzkzZDk0MmFjZWIzY2M3NTI3OTcyYmExOWFmZGUwZjdlMGQ5MGEifV19XQ== FVPROV1-END

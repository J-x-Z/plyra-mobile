// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type sky;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
render_mode use_half_res_pass;
#endif
// 弦金 / Aria · gilt threads over black cherry lacquer. The two ribbons are
// drawn in closed form: a signed coordinate across a folded sheet, then an
// analytic comb blurred by the footprint. No loops over individual strings.
float ar_lorentz(float x) {return 1./(1.+x*x);}
vec3 scene_art(vec2 uv,vec2 size,float pan,vec4 q,vec4 a,vec4 b,vec2 c) {
    float ratio=size.x/size.y;
    float wide=smoothstep(.55,1.7,ratio);
    vec2 p=(uv-.5)*vec2(ratio,1.)/max(1.,.52*ratio);
    p.x+=pan*min(.8,ratio);
    p.y-=.051+.029*q.y;
    float x=p.x+.48*p.y;
    float y=p.y-.24*p.x;
    float k=1.52-.47*wide;
    float angle=4.6*x*k+.38*q.x;
    vec3 coal=vec3(.0019,.0011,.0031);
    vec3 wine=vec3(.074,.0067,.0165);
    vec3 hot=vec3(1.,.739,.348);
    vec3 col=coal+wine*(.31+.08*q.w)*ar_lorentz(5.2*(y+.12*cos(4.1*x+.7*a.z)));
    col+=vec3(.009,.006,.017)*ar_lorentz(5.7*(x-.32))*ar_lorentz(4.3*(y+.23));
    for(int i=0;i<3;i++) {
        float side=float(i)-1.;
        float u=angle+1.87*side+.36*a.y*side+.21*b.w;
        float v=sin(u+.31*q.w+.13*c.y);
        float mid=(.108+.018*a.x)*v+.049*sin(1.57*u+1.9*side+.33*b.y);
        mid+=.059*side+.023*b.z*cos(3.2*x)+.012*sin(.63*u+q.z);
        float twist=sin(.69*u+side*.74+.46*q.z+.35*b.x);
        float span=.025+.106*twist*twist+.009*(1.+a.w);
        float d=(y-mid)/span;
        float edge=abs(d)-1.;
        float px=max(.0005,.56*fwidth(d));
        float cover=1.-smoothstep(-px,px,edge);
        float shine=ar_lorentz(3.9*(sin(.91*u+1.91*side+.76*c.x)+.24*d+.17*q.w));
        float silver=ar_lorentz((d+.54+.29*v)*7.);
        float strands=(d+1.)*(8.5+side*2.)+.17*sin(4.*d+u+.4*a.z);
        float delta=abs(fract(strands+.5)-.5);
        float fw=max(.001,.59*fwidth(strands));
        float threadmass=ar_lorentz(delta/max(.041,fw)) * min(1.,.069/fw);
        threadmass=mix(threadmass,.133,smoothstep(.16,.57,fw));
        vec3 copper=mix(vec3(.511,.058,.014),vec3(.83,.282,.053),.52+.4*side);
        vec3 metal=mix(copper,hot,.19+.55*shine+.21*silver);
        float power=.21+.58*shine+.26*silver+.4*ar_lorentz(twist*6.);
        float rim=ar_lorentz(edge/max(.012,px))*min(1.,.022/px);
        float bloom=ar_lorentz(max(0.,edge)*3.);
        // Dark semi-transparent fabric occludes the previous set of strings.
        col=mix(col,col*.34+wine*.32,.71*cover);
        col+=metal*power*(.77*threadmass*cover+.55*rim+.059*bloom);
        col+=hot*.135*shine*ar_lorentz(edge*4.);
    }
    float quiet=smoothstep(.0,.3,uv.y)*(1.-.72*smoothstep(.76,1.,uv.y));
    return col*(.32+.68*quiet);
}
#include "res://shaders/aether/classic.gdshaderinc"

// FVPROV1 2820 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJjNzQ3NWFkNzNhZDZlMjZlMTkyYTUzMDEzOWJkNjZhZjQzODY0ZTg3YjZmNmU3OTQ4NGQwZjYxMWQ5ZWU4NTE1IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL2FyaWEuZ2RzaGFkZXIifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJjZDlhZmUwZjE2ZDc5ZGYzNWYwNzgwMGRkNDdjODNkNGU3ZGQ5N2RkYmFlNTI2Mzg4ZWMwOTY5OTczYjk5M2Y2YjQzMzY0ZmNkNmFhMjU3ZWU1NDI5Y2U0YzlmM2Q1NzEwNGU3ZWVjOTM4NGNiODgyZjBiYThlNTkzMTFhZTgwMyJ9XX1d FVPROV1-END

// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type sky;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
render_mode use_half_res_pass;
#endif
// Porcelain. Nested lipid-thin ceramic petals. Three directional highlights
// move independently; copper inlay along two edges is footprint filtered.
float pc_lamp(float x) {return 1./(1.+x*x);}
vec3 scene_art(vec2 uv, vec2 size, float pan, vec4 q, vec4 a, vec4 b, vec2 c) {
    float aspect=size.x/size.y;
    float wide=smoothstep(.58,1.75,aspect);
    vec2 p=(uv-.5)*vec2(aspect,1.);
    p.x+=pan*min(aspect,.8);
    p-=vec2((.046+.076*wide)*aspect+.022*q.x,.071+.036*q.y);
    p/=min(1.49,.72+.45*aspect);
    float px=1.7/size.y;
    vec3 celadon=vec3(.103,.347,.354);
    vec3 glaze=vec3(.526,.762,.684);
    vec3 cream=vec3(.946,.811,.614);
    vec3 col=mix(glaze,cream,.5+.42*sin(4.7*p.x-2.4*p.y+.57*a.z));
    col*=.75+.25*pc_lamp(2.8*(p.y+.27));
    for(int i=0;i<7;i++) {
        float k=float(i);
        float angle=.43+.977*k+.24*q.z+.089*a.y*sin(k)+.065*c.x;
        vec2 axis=vec2(cos(angle),sin(angle));
        vec2 t=vec2(dot(p,axis),dot(p,vec2(-axis.y,axis.x)));
        float span=.568-.067*k+.021*b.w*sin(2.2*k);
        float x=t.x/span;
        float y=t.y/span;
        y-=.19*x*x+.084*a.w*x+.054*sin(3.6*x+k+.5*q.x);
        float d=span*(length(vec2(x-.232,(y-.074-.047*b.y)*(1.14+.08*a.x)))-.73);
        d+=.009*b.z*sin(13.*t.x+k)+.011*q.w*cos(17.*t.y+k)+.004*c.y*cos(16.*t.x-8.*t.y);
        float aa=max(px,.62*fwidth(d));
        float shade=pc_lamp(max(.0,d)*16./(.3+span));
        col*=1.-.36*shade;
        float inside=max(0.,-d);
        float lip=pc_lamp(inside*83.);
        float gloss=pc_lamp(inside*11.);
        float lamp=.5+.5*cos(3.38*x-1.6*y+.42*b.x+k+.69*a.z);
        vec3 base=mix(celadon,glaze,.31+.27*cos(k*1.84+q.y)+.28*lamp);
        base=mix(base,cream,lamp*gloss*(.63+.12*q.x));
        vec3 body=base*(.64+.36*gloss)+vec3(.16,.166,.154)*lip;
        body+=vec3(.048,.057,.055)*pc_lamp((inside-.036)*75.)*(1.-lamp);
        body*=.97+.03*sin(24.*t.y+c.x);
        col=mix(col,body,1.-smoothstep(-aa,aa,d));
        if(i==2 || i==5) {
            float line=pc_lamp((d+.005)/max(aa,.0014))*min(1.,.0022/aa);
            vec3 brass=mix(vec3(.284,.115,.034),vec3(1.,.714,.289),lamp);
            col=mix(col,brass,.81*line);
        }
    }
    return col*(.89+.11*pc_lamp((uv.y-.5)*3.));
}
#include "res://shaders/aether/classic.gdshaderinc"

// FVPROV1 2488 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJlMGFmMGJiMzM0MDBkOTQ5ZjJmNGRjYmVmMTcxZjBmMzZiN2YyYTJiYjRkMzJiYzc4N2JkNjZmN2Q2MmQzNWMwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL3BvcmNlbGFpbi5nZHNoYWRlciJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjNmNjIxYjdlOTNiODY5NTZkZWNlOGQwOGIyOWU0MjJiZWY1Njk2OTNhM2I0YWFmNjk4OTc4MzRjZTkxYTk4Y2M0MWUzMTkxNmI0OTZhNDdiY2QzYzQ5OWYzYmI5MzgzNDhmZjFjODhkYWRkODQxYjBhNTkzNzU1NjFkNGE5MTA0In1dfV0= FVPROV1-END

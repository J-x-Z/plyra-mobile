// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type sky;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
render_mode use_half_res_pass;
#endif
// Aurora. Two luminous hems and an asymmetric veil of parallel light shafts.
float au_halo(float x) {return 1./(1.+x*x);}
vec3 scene_art(vec2 uv, vec2 size, float pan, vec4 q, vec4 a, vec4 b, vec2 c) {
    float aspect=size.x/size.y;
    vec2 p=(uv-.5)*vec2(aspect,1.)/max(1.,aspect*.57);
    p.x+=pan*min(aspect,.8);
    float x=p.x+.29*p.y;
    float y=p.y-.13*p.x;
    float bend=x+.062*sin(y*7.1+q.y)+.027*a.w*cos(4.7*x+8.*y);
    float pixel=1.8/size.y;
    vec3 col=vec3(.0013,.0021,.0089)+vec3(.013,.014,.061)*au_halo(4.*(y+.096));
    // Sparse stars fixed in screen space; no changing noise or time texture.
    vec2 cell=p*54.;
    vec2 id=floor(cell);
    vec3 v=fract(vec3(id.x,id.y,id.x)*vec3(.1031,.1030,.0973));
    v+=dot(v,v.yzx+33.33);
    vec3 star=fract((v.xxy+v.yzz)*v.zyx);
    float diam=max(.041,pixel*32.);
    float st=length(fract(cell)-(.19+.62*star.xy));
    float shine=1.-smoothstep(.0,diam*1.75,st);
    col+=vec3(.57,.73,1.)*shine*smoothstep(.93,1.,star.z)*min(1.,.05/diam)*.48;
    for(int i=0;i<2;i++) {
        float j=float(i);
        float u=bend+.067*j+.023*a.x*sin(12.*y+q.x)+.024*c.x;
        float h=.086+.107*sin(5.8*u+q.x*.64-.6+j*2.4)+.032*cos(13.*u+.7*a.y+1.3*j);
        h+=.017*sin(24.*u+.71*b.x+2.6*j)+.026*b.z*cos(8.7*u)+.027*q.z-.123*j;
        float d=h-y+.025*q.w*sin(11.*u);
        float aa=max(pixel,.66*fwidth(d));
        float shade=.54+.36*sin(7.*u+1.7*b.w+j*1.2)+.095*a.z;
        float phase=191.*u+5.*sin(17.*u+1.4*b.y)+4.3*c.y;
        float band=.73+.13*cos(phase)+.074*sin(phase*1.71+1.9*a.z)+.08*sin(phase*.51);
        band=mix(band,.73,smoothstep(.75,2.8,fwidth(phase)));
        vec3 green=vec3(.038,.7,.374);
        vec3 lilac=vec3(.376,.119,.716);
        vec3 frost=vec3(.092,.46,.64);
        vec3 feet=mix(green,frost,.5+.5*sin(5.3*u+1.3*q.y+1.41*j));
        vec3 tint=mix(feet,lilac,smoothstep(.004,.188,d+.074*j+.054*q.w));
        float fan=exp(-max(0.,d)*(9.3-2.*a.w))*smoothstep(-aa,.014+aa,d);
        float hem=au_halo(d/max(.006,aa));
        float halo=au_halo(d*13.);
        col+=(tint*fan*band+.14*feet*hem+feet*.119*halo)*(.17+.81*shade)*(1.-.46*j);
    }
    float fall=smoothstep(.42,.92,uv.y);
    return col*(1.-.79*fall)*(.67+.33*smoothstep(.0,.34,uv.y));
}
#include "res://shaders/aether/classic.gdshaderinc"

// FVPROV1 2496 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJjYThhNjcxNTZkOWEwMDQ3ODU0OWU5MDc2YjM4Zjc5YjQ4ODlhMGE5ZDU0YTA5YjIyZTc5MjA1MzJkYjliY2MyIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL2F1cm9yYS5nZHNoYWRlciJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImEyMjVjMDhhZmI4OTUwZTgxZTY3YTkxMDlkYmYwZTVjZjcyM2I0OGMxYzRjOTNjZTM5MThlYTcxMDY1OWI2ODg2ZjIwNDI4MzljMDNkODNjZTYzYzRkZDE1ODRkYzRhMTUwYzg3NjJlMzk3MjM5OGU3N2IzMGU2Zjc2MDU3ZTA0In1dfV0= FVPROV1-END

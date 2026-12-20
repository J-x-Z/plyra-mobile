// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type sky;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
render_mode use_half_res_pass;
#endif
// Selene. Isotropic lunar disc; distant, compressed waves reflect the limb.
// Only the interpolated signed moments can move the scene.
float sl_lobe(float x) { return 1./(1.+x*x); }
vec3 scene_art(vec2 uv, vec2 size, float pan, vec4 q, vec4 a, vec4 b, vec2 c) {
    float aspect=size.x/size.y;
    float wide=smoothstep(.65,1.7,aspect);
    vec2 p=(uv-.5)*vec2(aspect,1.);
    p.x+=pan*min(aspect,.8);
    float horizon=.146+.019*q.y;
    float radius=.151*min(1.,1.75*aspect);
    float mx=aspect*(.108*wide+.026*q.x)+.012*a.z;
    float my=-.046+.034*q.z+.011*b.w;
    vec2 sky=p-vec2(mx,my);
    float dist=length(sky);
    float d=dist-radius;
    float px=max(.0006,1.85/size.y);
    vec2 offset=radius*vec2(.13+.074*q.y+.039*a.y,-.09+.071*q.x-.08*q.w);
    float cut=length(sky-offset)-radius*(.985+.033*a.x);
    float side=.5+.5*dot(sky/max(.001,dist),vec2(-.8,.6));
    vec3 blue=vec3(.0021,.0043,.016);
    vec3 mist=vec3(.024,.084,.173);
    vec3 gold=vec3(1.,.65,.38);
    vec3 ice=vec3(.36,.75,1.);
    vec3 edge=mix(ice,gold,smoothstep(.24,.84,side+.28*q.w));
    float halo=sl_lobe(d*9.)*(.38+.62*side);
    vec3 air=blue+mist*(.37*sl_lobe((p.y-horizon)*5.)+1.1*halo);
    air+=edge*(.105*sl_lobe(d*36.)+.050*halo);
    air+=vec3(.092,.048,.056)*sl_lobe((p.y-horizon+.014)*22.)*sl_lobe((p.x-mx)*2.9);
    float disc=1.-smoothstep(-px,px,d);
    float cover=1.-smoothstep(-px,px,cut);
    float point=sl_lobe((sky.y+.028+.09*a.w+.058*q.w)*26.);
    vec3 moon=edge*(.38+.36*side+.13*point)+ice*.094;
    vec3 col=mix(air,moon,disc);
    vec3 shadow=blue*.65+mist*(.13+.18*side)*sl_lobe(cut*21.);
    col=mix(col,shadow,cover*disc);
    col+=edge*sl_lobe(d/max(.0012,px))*(.17+.54*side+.44*point);
    col+=vec3(.4,.61,.87)*sl_lobe(cut/max(.001,px))*.094*disc;
    // The azimuthal glint gets longer as the correlation contrast increases.
    float ray=sl_lobe((sky.y-.057-.014*b.y)*430.)*sl_lobe((sky.x+radius)*12.);
    col+=gold*ray*(.13+.32*abs(q.w));
    float z=max(0.,p.y-horizon);
    float x=p.x-mx;
    float s=log(1.+z*14.);
    float phase=52.*s+2.3*q.z+1.9*a.y+.9*b.x;
    float bend=sin(x*31.+4.*s+1.4*b.z)+.56*sin(x*64.-9.*s+1.8*c.x);
    float ripple=sin(phase+1.37*bend)+.48*sin(2.37*phase-2.7*bend+2.*c.y+3.*x);
    float drift=.015*sin(phase*.38+1.7*q.y)+.019*ripple+.017*a.z;
    float spread=.024+.15*z+.008*b.w;
    float beam=sl_lobe((x+.061+drift+.036*q.x)/spread);
    float beam2=sl_lobe((x-.118+drift)/(.03+.08*z));
    float shimmer=smoothstep(.3,1.36,ripple+.22*a.x);
    float detail=1.-smoothstep(1.1,3.8,fwidth(phase));
    float glint=mix(.22,shimmer,detail);
    float fade=sl_lobe(z*5.3);
    vec3 water=blue*(.47+.32*fade)+mist*(.18+.06*ripple*detail)*fade;
    water+=mix(gold,ice,.28)*beam*(.058+.51*glint)*fade;
    water+=ice*(beam2*.16+.032)*glint*fade;
    col=mix(col,water,smoothstep(-px,px,p.y-horizon));
    col+=ice*.041*sl_lobe((p.y-horizon)/px)*sl_lobe(x*3.);
    return col*(.74+.26*sl_lobe(p.x*1.8));
}
#include "res://shaders/aether/classic.gdshaderinc"

// FVPROV1 3209 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJiODExYjkxM2Y2ZTMxYzgyNjNiYmI3ODQ3N2FkOGFjN2FkMzdjMjA3NDYwNmRiMjFlMTc2MTU4M2FiYjJkZDg2IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL3NlbGVuZS5nZHNoYWRlciJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImUwNjQ3NDdlMzRmMDRmMzEyODVjZGZhZmRmNGY1YTdjNjRjMTAwMDgyNzc2OWQ2Y2IwNTQ4YjY1OGZhOWFkYWE1ZDJkMDdhNTc5YjQ2ODhhZjUxZjg4ZWEwYzc2NTgyMzNjZWI5NTI3MmEyMDU0Zjc1ZjIzYTU1MTEzNDkwNTA2In1dfV0= FVPROV1-END

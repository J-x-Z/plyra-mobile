// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type sky;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
render_mode use_half_res_pass;
#endif
// 浅屿 / Shoal · aerial shallows. Sand, the retreating tide and refracted
// wavefronts are separate fields; each is advected by a different moment.
float sh_lens(float x) {return 1./(1.+x*x);}
vec3 scene_art(vec2 uv,vec2 size,float pan,vec4 q,vec4 a,vec4 b,vec2 c) {
    float ratio=size.x/size.y;
    vec2 p=(uv-.5)*vec2(ratio,1.);
    p.x+=pan*min(.8,ratio);
    p.x/=max(1.,ratio*.48);
    float x=p.x-.18*p.y;
    float y=p.y+.27*p.x;
    float bend=sin(4.8*x+.64*q.x+.32*a.y);
    float shore=.161+.114*bend+.036*cos(9.4*x+.47*b.z)+.026*q.y;
    float depth=shore-y;
    float px=max(.00038,1.9/size.y);
    float swell=.014*sin(19.*x+2.13*q.z)+.004*cos(39.*x-1.16*b.y);
    float foamD=depth+swell+.036*q.w;
    float shelf=smoothstep(-.046,.62,depth+.028*sin(15.*x-5.*y+a.z));
    vec3 abyss=vec3(.002,.044,.109);
    vec3 pool=vec3(.012,.352,.376);
    vec3 surf=vec3(.353,.786,.642);
    vec3 ivory=vec3(.994,.857,.612);
    vec3 beach=mix(vec3(.523,.286,.152),ivory,.55+.26*cos(6.7*x+.58*a.x));
    float wet=sh_lens(13.*max(-foamD-.024,0.));
    beach*=1.-.23*wet;
    beach+=vec3(.047,.037,.021)*cos(55.*depth+.94*sin(17.*x)+c.y);
    vec3 sea=mix(surf,pool,smoothstep(.0,.45,shelf));
    sea=mix(sea,abyss,smoothstep(.28,1.,shelf));
    // Two oblique families of rays, progressively defocused with depth.
    vec2 s=vec2(13.1*x+8.2*y,-6.3*x+16.3*y);
    s+=vec2(.83*sin(.78*s.y+1.39*b.x),.81*cos(.87*s.x+.85*a.w));
    s+=vec2(.32*cos(1.92*s.y+1.7*c.x),.36*sin(2.1*s.x+.76*b.w));
    float f=sin(s.x+1.3*q.y)+cos(s.y+.95*a.z)+.49*cos(.83*s.x+.93*s.y+.7*q.w);
    float g=sin(1.68*s.y-.47*s.x+.97*c.y)+cos(1.71*s.x+.42*s.y+1.38*b.z);
    float aa=max(.063,.82*fwidth(f));
    float bb=max(.09,.73*fwidth(g));
    float rays=sh_lens(f/aa)*(.063/aa)+.45*sh_lens(g/bb)*(.09/bb);
    float visibility=.11+.89*sh_lens((depth-.136)*5.5);
    sea+=vec3(.52,.981,.81)*(.22*rays+.024*f)*visibility;
    sea+=vec3(.023,.091,.085)*sh_lens(7.*(x-.061-.19*sin(3.2*y+.71*q.z)));
    float fringe=sin(92.*x+.97*sin(70.*y+1.1*b.y)+1.3*c.x);
    float wave=foamD+.007*f+.003*fringe;
    float spread=max(.003,px);
    vec3 col=mix(beach,sea,smoothstep(-.011-px,.014+px,wave));
    vec3 foam=vec3(.93,.997,.93);
    float lace=sh_lens((wave-.006)/spread)+.38*sh_lens((wave-.025-.005*g)/spread);
    lace+=.47*sh_lens((wave-.091+.017*f-.024*a.x)/(.005+px));
    lace+=.22*sh_lens(wave*30.)*(1.+fringe)*(.59+.41*sin(166.*wave+g));
    col=mix(col,foam,min(.92,lace));
    col+=foam*.044*sh_lens(9.*(foamD-.034));
    return max(col,vec3(.0))*(.91+.09*sh_lens(.93*p.x));
}
#include "res://shaders/aether/classic.gdshaderinc"

// FVPROV1 2811 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJjNjZmNzU1NmM0OTg5YWNlNWMzMDExODkzYWVkYjFjMzc2OTQyNWZlN2M1YzA3MjYxZTRkOGIyYmJmNzU5MjYyIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL3Nob2FsLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiMThkZGRlYTc3YzNmOTZiMDE2ZTFkOTRjYWRlNWYxZGFmYzFhNWEyY2RhZWY5ZDRhYThlMTE4ZmY3YTZhYjllOGNiODMzMjAzMTUxY2ExNjY4ODA4MGRiODZlYjIyMjE2NjRlYjBmNTI2YWY0NzY5NzBmNGFmZTNhMTMyNjRlMGMifV19XQ== FVPROV1-END

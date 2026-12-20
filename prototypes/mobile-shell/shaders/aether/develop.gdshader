// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform sampler2D exposure : hint_screen_texture, filter_linear_mipmap, repeat_disable;
#include "res://shaders/aether/field.gdshaderinc"
vec3 finishColor(vec2 uv,vec3 lightIn,vec3 halo){
    int k=int(av_canvas.z+.5);
    vec2 p=(uv-.5)*av_canvas.xy/min(av_canvas.x,av_canvas.y);
    float v=ss(1.0-.71*dot(uv-.5,uv-.5));
    vec3 wash=av_sky(k)*exp2(-6.0*dot(p-vec2(-.16,.14),p-vec2(-.16,.14)))+
        dusk(k)*exp2(-4.0*dot(p+vec2(-.23,.20),p+vec2(-.23,.20)));
    vec3 base=vec3(.009,.011,.024)+.049*wash;
    if(k==1)base+=vec3(.012,.045,.084)*smoothstep(.03,.86,uv.y)*exp2(-5.*p.x*p.x);
    if(k==2) {
        float sc=mix(av_tune.z,1.,smoothstep(.57,1.52,av_canvas.x/av_canvas.y))*av_view.z;
        vec2 pos=2.*p/sc;
        float rr=length(pos);
        base*=.19+.72*smoothstep(.39,.68,rr);
        vec2 sun=rot(turn(0),1.75)*.474;
        vec2 b=pos-sun;
        float d=length(b);
        vec3 tint=vec3(1.,.49,.148);
        lightIn+=vec3(1.,.87,.63)*(.4*exp2(-800.*d*d)+4.7*exp2(-9900.*d*d));
        float sp=abs(b.y)*94.+abs(b.x)*3.3;
        vec2 bb=rot(b,1.1);
        float crossLight=exp2(-sp)+.76*exp2(-125.*abs(bb.y)-8.5*abs(bb.x));
        float rim=exp2(-abs(rr-.474)*166.);
        halo+=tint*(.59*crossLight+.29*exp2(-d*10.)+.022*exp2(-d*3.9)+.42*rim*exp2(-d*3.2));
    }
    if(k>=13) {
        float cloud=.5+.5*sin(p.x*9.5+p.y*5.5+1.54*turn(0).x+sin(p.y*8.+p.x*6.))+overtone(1).y;
        base=vec3(.011,.022,.034)+vec3(.006,.013,.029)*cloud;
        halo*=.29;
    }
    vec3 c=(lightIn+halo)*av_view.w;
    // Soft shoulder with retained hue in bright filaments.
    float l=max(c.x,max(c.y,c.z));
    vec3 tint=c/(l+.00001);
    vec3 em=pow(max(tint,vec3(0.)),vec3(.64));
    em=mix(em,vec3(1.0),.54*smoothstep(1.23,5.5,l));
    em*=pow(l/(.87+l),.64);
    vec3 film=(base+em*.975)*v*(1.-.37*av_canvas.w);
    float grain=fract(52.982*fract(dot(floor(uv*av_canvas.xy),vec2(.06711056,.00583715))));
    return clamp(film+(grain-.5)*(.009+.018*ss(l)),0.,1.);
}

void fragment(){
    // The HDR canvas already carries a filtered mip chain for the glow.
    vec3 light_in=textureLod(exposure,SCREEN_UV,0.).rgb;
    vec3 bloom=textureLod(exposure,SCREEN_UV,1.).rgb*.30
        +textureLod(exposure,SCREEN_UV,2.).rgb*.26
        +textureLod(exposure,SCREEN_UV,3.).rgb*.25
        +textureLod(exposure,SCREEN_UV,4.).rgb*.26
        +textureLod(exposure,SCREEN_UV,5.).rgb*.32;
    vec3 film=finishColor(vec2(UV.x,1.-UV.y),light_in,bloom);
    COLOR=vec4(film,1.);
}

// FVPROV1 2641 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI2YmQxOGZmNjFjNmRiODAwMTBlZDY2MmU2YTExMDg2ZGI5MjI1Y2VmOTdkYzUxMGJlYWQ3Y2QyNzI1OWFlZTQ2IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL2RldmVsb3AuZ2RzaGFkZXIifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJmMjhiMTM0N2YxNTU5ZTBkYWU4NDRlZTE3MGYzNDI5MzkxNGI2ZmE1OWUxYjMyOGRiNjZhZDQwZDFmN2YyODU4YThmNzE3Yjk2NmNiZWI4YTY0NWIwZmE1ZWU4ZWE5NWQ5NWFmY2JmMWQxMzc0ODlkYTA3ZDBhNzRiZGVjYzIwMCJ9XX1d FVPROV1-END

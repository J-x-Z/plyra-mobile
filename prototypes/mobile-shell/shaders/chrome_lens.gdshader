// SPDX-License-Identifier: GPL-3.0-only
// Single shared screen read for a row of liquid navigation controls.
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform vec2 extent = vec2(120.0,54.0);
uniform float density = 1.0;
uniform float energy = 0.0;
uniform float sweep = 0.0;
uniform vec2 origin = vec2(0.5);
uniform float radius = 8.0;

void fragment() {
    vec4 modulation = COLOR;
    vec2 h=extent*0.5;
    vec2 p=(UV-0.5)*extent;
    float r=min(radius,min(h.x,h.y));
    vec2 q=abs(p)-h+r;
    float sdf=length(max(q,vec2(0.0)))+min(max(q.x,q.y),0.0)-r;
    vec2 n=sign(p)*(max(q.x,q.y)>0.0 ? normalize(max(q,vec2(0.0))+0.0001) : (q.x>q.y ? vec2(1,0) : vec2(0,1)));
    float d=max(-sdf,0.0);
    float rim=1.0-smoothstep(0.0,9.0,d);
    vec2 dist=(UV-origin)*extent;
    float glow=energy*exp2(-dot(dist,dist)*0.00038);
    vec2 bend=-n*(rim*rim*11.0+rim*2.0+glow*4.0)-glow*dist*0.14;
    vec2 uv=clamp(SCREEN_UV+bend*density*SCREEN_PIXEL_SIZE,vec2(.001),vec2(.999));
    vec3 behind=textureLod(scene,uv,clamp(3.2+log2(density)-rim*2.6,0.0,6.0)).rgb;
    float light=dot(behind,vec3(.2126,.7152,.0722));
    vec3 color=behind*(.73-.48*smoothstep(.15,.9,light))+vec3(.11);
    float key=abs(dot(n,normalize(vec2(-.54,-.78))));
    float wave=UV.x+UV.y*.34-.25-sweep;
    float beam=exp2(-wave*wave*10.0);
    float glint=(.10+.32*key*key+.25*beam+.24*glow)*(1.0-smoothstep(.25,1.5,d));
    color+=vec3(glint + rim*.052 + glow*.16 + (1.0-UV.y)*.06 + beam*.03);
    float mask=1.0-smoothstep(-.55/density,.55/density,sdf);
    COLOR=vec4(color*modulation.rgb,mask*modulation.a);
}

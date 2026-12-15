// SPDX-License-Identifier: GPL-3.0-only
// Small symbolic previews. The backgrounds themselves remain animated skies.
shader_type canvas_item;
render_mode unshaded;
#include "res://shaders/veil.gdshaderinc"
#include "res://shaders/ink.gdshaderinc"
uniform float panel = 0.0;
uniform vec4 uField=vec4(.5796,.3722,-.7232,.1100);
uniform vec4 uDetailA=vec4(0.);
uniform vec4 uDetailB=vec4(0.);
uniform vec4 uDetailC=vec4(0.);
uniform vec2 extent=vec2(120.0,104.0);
uniform float rounding=12.0;
vec3 fold(vec3 under,float d,vec3 rim,vec3 shade) {
    vec3 highlight=vec3(0.16)*exp(-abs(d)*120.0);
    return mix(under,mix(rim,shade,smoothstep(-0.04,0.38,d))+highlight,smoothstep(-0.005,0.005,d));
}
void fragment() {
    vec2 p=UV-0.5;
    vec2 q=abs(p)*extent-extent*0.5+rounding;
    float outside=length(max(q,vec2(0.0)))+min(0.0,max(q.x,q.y))-rounding;
    vec3 color=mix(vec3(0.45,0.1,0.42),vec3(1.0,0.78,0.51),UV.x);
    color=fold(color,p.y+0.25-p.x*0.49+0.44*p.x*p.x,vec3(1,0.73,0.64),vec3(0.82,0.16,0.37));
    color=fold(color,p.y+0.01+p.x*0.52-0.85*p.x*p.x,vec3(1,0.72,0.98),vec3(0.22,0.06,0.51));
    color=fold(color,p.y-0.15-p.x*0.26-0.53*p.x*p.x,vec3(0.56,0.62,1.0),vec3(0.045,0.065,0.43));
    color=fold(color,p.y-0.35+p.x*0.92-0.59*p.x*p.x,vec3(0.58,0.82,1.0),vec3(0.05,0.22,0.73));
    if (panel>4.5) {
        vec3 r=ink_relief(UV,extent,0.,uField,uDetailA,uDetailB,uDetailC.xy);
        color=mix(12.92*r,1.055*pow(r,vec3(1./2.4))-.055,step(vec3(.0031308),r));
    } else if (panel>3.5) {
        // Poster at t=0 from the same optics. Only the full preview runs a field.
        color=veil_art(UV,extent,0.,uField,uDetailA,uDetailB,uDetailC.xy);
    } else if (panel>2.5) {
        float depth=max(0.0,UV.y-.68);
        vec2 xy=vec2(p.x*extent.x/extent.y,UV.y-depth*2.);
        float line=.32+.15*sin(8.*xy.x+.31);
        color=mix(vec3(.019,.043,.173),vec3(.744,.455,.751),smoothstep(.13,.55,xy.y));
        color+=vec3(.022,.70,.51)*exp(-110.*pow(abs(line-.048-xy.y),2.))*smoothstep(-.01,.043,line-xy.y);
        color=mix(color,vec3(1.,.926,.799),1.-smoothstep(.04,.05,length(xy-vec2(.06,.53))));
        color=mix(color,vec3(.144,.125,.33),smoothstep(.583,.59,xy.y+.086*abs(sin(6.*xy.x))+.017*sin(63.*xy.x)));
        color=mix(color,vec3(.024,.046,.162),smoothstep(.632,.64,xy.y+.082*abs(sin(8.*xy.x))+.014*sin(86.*xy.x)));
        if(depth>0.)color*=vec3(.58,.74,.89);
    } else if (panel>1.5) {
        p+=vec2(-0.03,0.065);
        float ring=abs(length(p)-0.245);
        float band=abs(p.y*1.38-0.17*p.x);
        vec3 glow=vec3(0.96,0.44,0.12)*(0.018/(0.006+band)+0.013/(0.007+ring));
        color=vec3(0.05,0.06,0.125)+glow*smoothstep(0.218,0.245,length(p));
    } else if (panel>0.5) {
        float v=dot(vec3(0.24,0.55,0.21),color);
        color=mix(vec3(0.03,0.08,0.16),vec3(0.11,0.54,0.66),smoothstep(0.09,0.65,v));
        color+=vec3(0.56,0.40,0.30)*smoothstep(0.53,1.00,v);
    }
    COLOR=vec4(color*(1.0-0.6*smoothstep(0.60,1.00,UV.y)),1.0-smoothstep(-1.25,0.0,outside))*COLOR;
}

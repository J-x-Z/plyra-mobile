// SPDX-License-Identifier: GPL-3.0-only
shader_type canvas_item;
render_mode unshaded;

uniform vec2 extent;
uniform vec2 origin;
uniform float radius;
uniform float energy;
uniform float wave;
uniform vec3 tint : source_color = vec3(.73,.91,.85);

void fragment() {
    vec2 p = UV * extent;
    vec2 half_size = max(extent * .5, vec2(.1));
    float r = min(radius, min(half_size.x,half_size.y));
    vec2 q = abs(p-half_size)-half_size+r;
    float dist = length(max(q,vec2(0.0)))+min(max(q.x,q.y),0.0)-r;
    float edge = 1.0-smoothstep(-1.8,.1,dist);
    vec2 dir = p-origin;
    float m = length(dir)/max(1.0,length(max(origin,extent-origin)));
    float pool = 1.0-smoothstep(.05,.62+wave*.34,m);
    float sweep = 1.0-smoothstep(0.0,.12,abs(m-wave));
    float rim = smoothstep(-max(1.6,r*.07),0.0,dist);
    float shine = .13*pool + .14*sweep*(1.0-wave)+.85*rim*pool;
    COLOR = vec4(mix(tint,vec3(1.0),rim*.55),COLOR.a*edge*energy*shine);
}

// SPDX-License-Identifier: GPL-3.0-only
// A single facet of translucent enamel. The wallpaper is already diffused
// by the sheet. These local highlights need no screen texture or mip chain.
shader_type canvas_item;
render_mode unshaded;
uniform vec2 extent = vec2(128.0,64.0);
uniform vec4 accent : source_color = vec4(.35,.89,.92,1.);
uniform float cut = 9.0;
uniform float dp = 1.0;
uniform bool night = true;
uniform bool solid = false;
uniform bool active = false;
uniform float glint = 2.0;
uniform float depth = .72;

float beam(float x) { return exp2(-x*x); }

void fragment() {
    vec2 p = UV * extent;
    float pixel = max(1./dp,.35);
    float r = min(min(extent.x,extent.y)*.24,clamp(cut*.54,2.,6.));
    vec2 q = abs(p-extent*.5) - extent*.5+r;
    float d = r-length(max(q,vec2(0.)))-min(max(q.x,q.y),0.);
    float shape = smoothstep(-.5*pixel,.5*pixel,d);
    float edge = 1.-smoothstep(.1*pixel,1.22*pixel,d);
    float top = 1.-smoothstep(.0,2.*pixel,p.y);
    // A quiet graphite surface in the ambient light. A single top glint
    // replaces the two corner brackets and the four bright outlines.
    float light = .65*(1.-UV.y)+.35*(1.-UV.x);
    vec3 body = night ? vec3(.142,.154,.159) : vec3(.987,.988,.978);
    vec3 rim = night ? vec3(.82,.86,.84) : vec3(.22,.27,.24);
    body += (light-.5)*(night?.040:.021);
    float sheen = (night?.049:.087)*edge+top*(.055+.048*light);
    if (active) {
        float run = beam((UV.x+.21*UV.y-glint)*4.6);
        float beam_edge = beam((UV.x+.11*UV.y-glint)*11.);
        float falloff = beam(d/6.);
        body = mix(body,accent.rgb,(night?.179:.134)+.032*light+.108*run);
        body += accent.rgb*falloff*(.027+.066*beam_edge);
        rim = mix(accent.rgb,rim,beam_edge*.64);
        sheen += edge*(.29+.29*beam_edge);
    }
    float opacity = solid ? 1. : mix(depth,1.,.42*edge);
    COLOR=vec4(mix(body,rim,sheen),shape*opacity)*COLOR;
}

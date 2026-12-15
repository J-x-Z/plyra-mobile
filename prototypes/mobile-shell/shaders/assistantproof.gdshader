// SPDX-License-Identifier: GPL-3.0-only
// Android Canvas operations from AssistantOrbit, AssistantArtwork and AssistantLight.
// Geometry is continuous in display units. Time and paint are supplied by the program.
shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform int surface = 0; // screen, artwork, dock
uniform sampler2D paints : source_color, filter_linear, repeat_disable;
uniform sampler2D artwork : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 extent = vec2(432., 900.);
uniform float density = 1.;
uniform vec4 bands = vec4(1., 0., 1., 0.);
uniform vec3 light = vec3(.27, .5, 0.);
uniform vec4 ellipse = vec4(0., 0., .42, .38);
uniform vec3 occlusion = vec3(0., 0., 0.);
uniform float corner = 27.;

vec4 paint(float row, float u) {
    return texture(paints, vec2((.5 + 255. * clamp(u, 0., 1.))/256., (row+.5)/8.));
}

vec4 over(vec4 base, vec4 tint, float amount) {
    float a = tint.a * amount;
    return mix(base, vec4(tint.rgb, 1.), a);
}

float turn(vec2 xy) {
    return atan(xy.y, xy.x + .000001) / TAU;
}

float box_edge(vec2 uv, vec2 size, float r) {
    vec2 q = abs(uv-.5)*size - size*.5 + r;
    return r - min(max(q.x,q.y), 0.) - length(max(q,vec2(0.)));
}

float stroke(float d, float width, float aa) {
    return 1. - smoothstep(width*.5-aa, width*.5+aa, abs(d));
}

vec4 screen_light(vec2 uv, vec2 size) {
    vec2 p = uv - vec2(.5,.79);
    float radius = length(p);
    float edge = box_edge(uv, size, min(26., min(size.x,size.y)*.14))-1.;
    if (edge > 7. && (bands.y == 0. || radius > bands.x || radius < .37*bands.z)) {
        return vec4(0.);
    }
    vec4 tint = paint(6., fract(turn(p*size)));
    vec4 result = vec4(0.);
    if (bands.y > 0.) {
        result = over(result, tint, bands.y * paint(7.,radius/max(.01,bands.x)).a);
        result = over(result, tint, bands.w * paint(7.,radius/max(.01,bands.z)).a);
    }
    float aa = .6/density;
    result = over(result, tint, stroke(edge, 12., aa)*light.x*.17);
    result = over(result, tint, stroke(edge, 4.5, aa)*light.x*.45);
    return over(result, tint, stroke(edge, 1.2, aa)*light.x);
}

vec4 orbit_mark(vec2 uv, vec2 size) {
    vec4 img = texture(artwork, uv);
    vec4 result = over(vec4(0.), img, paint(3.,length(uv*2.-1.)).a);
    if (occlusion.z <= 0.) { return result; }
    vec2 p = (uv-vec2(.5,.59))*size/(size.x*ellipse.z);
    float a = radians(ellipse.y);
    p = vec2(p.x*cos(a)+p.y*sin(a), -p.x*sin(a)+p.y*cos(a));
    vec2 projected = p / vec2(1., ellipse.w);
    float r = length(projected);
    float aa = max(.001, fwidth(r)*.52);
    float phase = fract(turn(projected)-ellipse.x/360.);
    vec4 metal = paint(0., phase);
    vec4 depth = paint(2., length((p-occlusion.xy)/vec2(.63,.54)));
    float strength = occlusion.z;
    if (p.y>=0.) { result = over(result, depth, strength*(180./255.)); }
    float opacity = strength * (p.y<0. ? .47 : 1.);
    result = over(result, metal, opacity*.26*stroke(r-.99,.33,aa));
    result = over(result, metal, opacity*.73*stroke(r-1.03,.15,aa));
    result = over(result, metal, opacity*stroke(r-1.08,.045,aa));
    result = over(result, metal, opacity*.68*stroke(r-.89,.046,aa));
    result = over(result, paint(1.,phase), opacity*.78*stroke(r-1.,.15,aa));
    if (p.y<0.) { result = over(result, depth, strength*(180./255.)); }
    return result;
}

vec4 dock_light(vec2 uv, vec2 size) {
    float d = box_edge(uv, size, min(corner, size.y*.5));
    if (d<-.5 || d>7.5) { return vec4(0.); }
    float aa = .55/density;
    float dist = d-1.55;
    vec2 frame = size-vec2(3.1);
    vec2 px = uv*size-1.55;
    vec4 led = paint(4., dot(px,frame)/dot(frame,frame));
    vec4 result = over(vec4(0.), led, stroke(dist, 5., aa)*.22);
    result = over(result, led, stroke(dist, 1.35, aa)*.75);
    vec4 gloss = paint(5., .5+(px.x-light.y*frame.x)/max(72.,frame.x*.61));
    result = over(result, gloss, stroke(dist,10.,aa)*light.z*.26);
    result = over(result, gloss, stroke(dist,4.3,aa)*light.z*.56);
    result = over(result, gloss, stroke(dist,1.55,aa)*light.z);
    return result * smoothstep(-aa,aa,d);
}

void fragment() {
    vec2 size = max(extent,vec2(1.))/density;
    vec4 color;
    if (surface==1) { color = orbit_mark(UV,size); }
    else if (surface==2) { color = dock_light(UV,size); }
    else { color = screen_light(UV,size); }
    COLOR = color * vec4(COLOR.rgb*COLOR.a,COLOR.a);
}

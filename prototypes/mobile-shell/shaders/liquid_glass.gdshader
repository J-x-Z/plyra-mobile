// SPDX-License-Identifier: GPL-3.0-only
// Rounded liquid lens over an actual beveled rectangular solid. The screen
// copy is the opaque 3D world, sampled before all tile typography and icons.
// Dynamics and separation follow "Meet Liquid Glass" (WWDC25 219). All
// optical coefficients and the physical response here are Plyra's own.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;
#include "res://shaders/art_grain.gdshaderinc"
#include "res://shaders/tile_pointer.gdshaderinc"
uniform bool field_glass = false;

uniform sampler2D screen_color : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform vec4 glass_tint : source_color = vec4(1.0);
uniform float transparency : hint_range(0.0, 1.0) = 0.65;
uniform float blur_amount : hint_range(0.0, 1.0) = 0.10;
uniform vec2 motion = vec2(0.0);
uniform float press_feedback : hint_range(0.0, 1.0) = 0.0;
uniform vec2 focus = vec2(0.5);
uniform vec2 tile_size = vec2(190.0);
uniform float density = 1.0;
uniform float corner_radius = 8.0;
uniform float page_alpha = 1.0;
uniform float gleam = 0.0;
uniform float lifted = 0.0;
uniform int photo_mode=0;
// Only a turning tile exposes the neighboring face of the real cube.
uniform float turn_side=0.0;
varying vec3 local_position;

void vertex() {
    local_position = VERTEX;
    VERTEX = pointer_pose(VERTEX);
}

float band(float x) { return exp2(-x*x); }

#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
// On GLES the screen copy already contains the scene's ACES mapping.
// Invert the exposure-1 / white-1 fit before filtering radiance so this
// transparent surface is not tone-mapped twice. The two matrices include
// inverse normalization and are local to this environment's calibration.
vec3 recover_scene(vec3 srgb) {
    vec3 linear=mix(srgb/12.92,pow((srgb+.055)/1.055,vec3(2.4)),step(vec3(.04045),srgb));
    vec3 t=linear*mat3(vec3(.502259,.243059,.035754),
                       vec3(.046293,.727518,.007260),
                       vec3(.004657,.049933,.726489));
    vec3 a=1.-.983729*t;
    vec3 b=.432951*t-.0245786;
    vec3 c=.238081*t+.000090537;
    vec3 radiance=(b+sqrt(b*b+4.*a*c))/(2.*a);
    return max(vec3(0.),radiance*mat3(vec3(.980412,-.375432,-.049424),
                                       vec3(-.081682,.644584,-.007346),
                                       vec3(-.020187,-.090242,.665985)));
}
#endif

void fragment() {
    vec3 face = local_position;
    if (turn_side != 0.0 && face.y*turn_side > face.z) {
        face = vec3(face.x,-face.z*turn_side,face.y*turn_side);
    }
    vec2 extent = max(tile_size, vec2(1.0));
    vec2 h = extent * 0.5;
    vec2 center = vec2(face.x, -face.y) * extent;
    float small = 1.0 - smoothstep(110.0,158.0,extent.y);
    float radius = min(h.y*0.75,corner_radius);
    vec2 inner = h - vec2(mix(1.32,1.16,small) + press_feedback*1.3);
    vec2 q = abs(center) - inner + radius;
    float sd = min(max(q.x,q.y),0.0) + length(max(q,vec2(0.0))) - radius;
    // The cells still touch. Only this optical roll-off reveals the join.
    float aa = max(0.27,0.62/density);
    // Only the front bevel carries the optical rim. At a shallow camera
    // angle a second highlight on the rear bevel peeks above a wide tile.
    float coverage = (1.0-smoothstep(-aa,aa,sd))*smoothstep(0.40,0.445,face.z);
    // A continuous bevel normal avoids mirrored triangular seams where two
    // inside edges meet. Fade the switch to a circular corner over 1 dp.
    float side = smoothstep(-4.0,4.0,q.x-q.y);
    vec2 wall = vec2(side,1.0-side);
    vec2 normal = sign(center) * normalize(wall + 1.8*max(q,vec2(0.0)));
    float d = max(-sd,0.0);
    float width = mix(12.0,7.0,small);
    float rim = 1.0-smoothstep(0.0,width,d);
    float bulge = 1.0-smoothstep(0.0,width*2.5,d);
    vec2 finger = center-(focus-0.5)*extent;
    float touch = press_feedback * exp2(-dot(finger,finger)/5000.0);
    vec2 position = center/h;
    vec2 flow = clamp(motion,vec2(-1.0),vec2(1.0));
    // Bend the background toward the center of the convex face and focus it
    // sharply along the lip. Wide and square tiles retain the same thickness.
    float lens = rim * (0.44 + 0.56*rim);
    float ring = band((d-2.15)*.49);
    vec2 bend = -normal * (lens*width*1.83 + bulge*2.1) - position*(3.4+touch*3.0);
    // One off-axis light for the whole desktop. Its direction and refraction
    // vary continuously across neighbours and as the stack slides under it.
    vec2 field = SCREEN_UV - vec2(.5);
    vec2 slope = vec2(field.x-.33*field.y,field.y+.24*field.x);
    bend += slope*(1.15+rim*2.6);
    bend += normal*ring*width*.86;
    bend += flow*(1.0+rim*5.5) - finger*touch*0.055;
    bend += pointer_light.w*(pointer_light.xy*(1.65+rim*3.)-position*1.15);
    vec2 uv = clamp(SCREEN_UV + bend*density/VIEWPORT_SIZE,vec2(0.001),vec2(0.999));
    float lod = clamp((0.18 + blur_amount*5.2 + log2(density))*(1.0-rim*0.68),0.0,6.0);
    vec3 behind = textureLod(screen_color,uv,lod).rgb;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
    behind=recover_scene(behind);
#endif
    float transmission=clamp(transparency,0.0,1.0);
    float luma=dot(behind,vec3(.2126,.7152,.0722));
    // Always retain a little compression behind small white type. Unlike
    // a flat color wash, this leaves the dark portions almost unchanged.
    float label=smoothstep(.25,.94,position.y);
    float gain=mix(2.8,1.3,smoothstep(.22,1.,transmission))+2.25*label;
    float range=1.0/(1.0+luma*gain);
    vec3 scene=behind*mix(range,.94,lens);
    // A transmissive block in a dark room receives very little fill.
    // Keep the zero-transmission control useful without frosting the rest.
    float room=clamp(luma/(.13+luma),0.,1.);
    float frost=1.-smoothstep(.02,.6,transmission);
    vec3 scattering=vec3(.020+.038*room+.038*frost)*(.95-.19*position.y);
    vec3 glass=mix(scattering,scene,pow(transmission,.40));
    glass*=mix(glass_tint.rgb,vec3(1.0),transmission);
    glass*=1.0-.17*label;
    if (photo_mode!=0) {
        // A live calendar needs contrast across its whole interior. Let
        // square lenses show the source through the symbol above the label.
        float wide=step(1.65,extent.x/extent.y);
        float protection=max(wide,label)*(1.-lens);
        if (photo_mode>0) {
            vec3 silver=mix(vec3(.44),behind*.83,.82*transmission);
            silver*=mix(glass_tint.rgb,vec3(1.),transmission);
            float floor_light=dot(silver,vec3(.2126,.7152,.0722));
            glass=silver+vec3(max(0.,.24-floor_light))*protection;
        } else {
            float level=dot(glass,vec3(.2126,.7152,.0722));
            glass/=1.+max(0.,level-.03)*13.*protection;
        }
    }
    // Reflection comes from a shared, off-axis softbox. A narrow part
    // faces it directly. Opposite bevels return the wallpaper, not another
    // copy of that white stripe. The existing refracted read supplies hue.
    float key=dot(normal,normalize(vec2(-.61,-.84)+flow*.31-slope*.71));
    float lobe=pow(max(key,0.),5.);
    float v=SCREEN_UV.y-.5;
    float arc=SCREEN_UV.x-.5+v*(.24-.38*v)-gleam;
    float wash=band(arc*3.45);
    float sheen=band(3.7*(field.x+.53*field.y+.07*flow.x+.13));
    float light=.38+.62*room;
    float energy=light*(.014+.08*lobe+.071*sheen*(.3+lobe)+.016*wash);
    energy+=.085*touch+.026*lifted;
    float line=band((d-.58)*1.73);
    float inside=band((d-1.94)*.91);
    float bounce=band((d-3.94)*.63);
    float depth=band((d-2.86)*.36);
    glass*=1.0-.38*depth;
    if (photo_mode>0) glass*=1.-.36*rim;
    vec3 reflected=mix(vec3(1.),clamp((behind+vec3(.01))/(luma+.01),vec3(.35),vec3(1.6)),.62);
    glass+=reflected*energy*(line+.12*inside+.041*rim);
    glass+=reflected*(.0008*wash+.003*bulge*lobe+.025*touch);
    glass+=vec3(.012*press_feedback+.046*lifted);
    glass+=reflected*(bounce*.009+rim*(.002+.019*abs(flow.x)))*light*(.52+.48*abs(key));
    if (pointer_light.z>0.) {
        float spot=pointer_wash(position,extent);
        float spec=.32+.68*max(0.,dot(normal,pointer_light.xy));
        // Spread the reflection across the face, concentrating at the lip
        // nearest the pointer. Borrow the hue of the current wallpaper.
        glass+=reflected*pointer_light.z*(.009+.056*spot+
            (.036+.187*spot+.068*spec)*(line+.28*inside+.14*rim));
    }
    ALBEDO = max(glass,vec3(0.0));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
    ALBEDO=mix(12.92*ALBEDO,1.055*pow(ALBEDO,vec3(1./2.4))-.055,step(vec3(.0031308),ALBEDO));
#endif
    // The lens blurs away the wallpaper print. Keep it beneath the labels and icons.
    if (field_glass && photo_mode==0) ALBEDO=paper_grain(ALBEDO,SCREEN_UV,2.1);
    ALPHA = coverage * page_alpha;
    ROUGHNESS = 0.055;
}

// FVPROV1 8770 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIzZWQ2MTJiMzVjNGEwZDAyYjQwZmZmYmM5Y2MwMjJiZTVhMzc0YzU2OTI0ZjgwYjNhMGY3OTAwMjM1ZTUyMzgyIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL2xpcXVpZF9nbGFzcy5nZHNoYWRlciJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjYzMDc3M2UwYTJlNzI4YTJlOTU3ZjZkODk5YWE1ZTU5YzVkZDA0N2ZhYTFmZWQ3OTJjY2NlODRkNDNhYmU5OTZkZjI0OThhMDJhYTkwZmZlZmNjZGQ2YWQ4NjU3MmIyYWM2YmZjZGU3Mjk4MjIyMTYyMzUyNDAwNzk4MTA4ODA5In1dfV0= FVPROV1-END

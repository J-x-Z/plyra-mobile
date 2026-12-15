// SPDX-License-Identifier: GPL-3.0-only
shader_type sky;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
render_mode use_half_res_pass;
#endif
#include "res://shaders/veil.gdshaderinc"
uniform vec2 uResolution=vec2(432.,900.);
uniform vec4 uField;
uniform vec4 uDetailA=vec4(0.);
uniform vec4 uDetailB=vec4(0.);
uniform vec4 uDetailC=vec4(0.);
uniform float uPan=0.;

float grain(vec2 uv) {
    return fract(52.982*fract(dot(floor(uv*uResolution),vec2(.06711056,.00583715))))-.5;
}

void sky() {
    if (AT_CUBEMAP_PASS) {
        COLOR=vec3(.037,.058,.063);
    } else {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
        vec3 radiance=.66*pow(veil_art(SCREEN_UV,uResolution,uPan,uField,uDetailA,uDetailB,uDetailC.xy),vec3(1.81));
        COLOR=mix(12.92*radiance,1.055*pow(radiance,vec3(1./2.4))-.055,
            step(vec3(.0031308),radiance))+grain(SCREEN_UV)*.009;
#else
        if (AT_HALF_RES_PASS) {
            // Convert to linear light before the hardware upsample. The
            // full-resolution pass only adds stationary, low-amplitude grain.
            COLOR=.66*pow(veil_art(SCREEN_UV,uResolution,uPan,uField,uDetailA,uDetailB,uDetailC.xy),vec3(1.81));
        } else {
            vec3 linear=HALF_RES_COLOR.rgb;
            COLOR=linear+grain(SCREEN_UV)*(.001+.014*linear);
        }
#endif
    }
}

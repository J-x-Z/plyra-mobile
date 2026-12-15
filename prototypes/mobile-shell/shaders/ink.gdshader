// SPDX-License-Identifier: GPL-3.0-only
shader_type sky;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
render_mode use_half_res_pass;
#endif
#include "res://shaders/ink.gdshaderinc"
uniform vec2 uResolution=vec2(432.,900.);
uniform vec4 uField;
uniform vec4 uDetailA=vec4(0.);
uniform vec4 uDetailB=vec4(0.);
uniform vec4 uDetailC=vec4(0.);
uniform float uPan=0.;

void sky() {
    if (AT_CUBEMAP_PASS) {
        COLOR=vec3(.003,.005,.006);
    } else {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
        vec3 r=ink_relief(SCREEN_UV,uResolution,uPan,uField,uDetailA,uDetailB,uDetailC.xy);
        COLOR=mix(12.92*r,1.055*pow(r,vec3(1./2.4))-.055,step(vec3(.0031308),r));
#else
        if (AT_HALF_RES_PASS) {
            COLOR=ink_relief(SCREEN_UV,uResolution,uPan,uField,uDetailA,uDetailB,uDetailC.xy);
        } else {
            COLOR=HALF_RES_COLOR.rgb;
        }
#endif
    }
}

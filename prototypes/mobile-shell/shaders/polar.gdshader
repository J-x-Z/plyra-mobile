// SPDX-License-Identifier: GPL-3.0-only
// Polar · moving light curtains, layered ridges and a broken reflection.
// Screen coordinates in units of display height keep the moon circular.
shader_type sky;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
render_mode use_half_res_pass;
#endif
uniform vec2 uResolution=vec2(432.0,900.0);
uniform float uTime=0.0;
uniform float uPan=0.0;

float falloff(float d) { return exp2(-d*d); }
float hash(float x) {
    x=fract(x*.1031);
    x*=x+33.33;
    return fract(x*(2.0*x));
}
float noise(float x) {
    float i=floor(x);
    float t=fract(x);
    return mix(hash(i),hash(i+1.),t*t*(3.-2.*t));
}
float starlight(vec2 p, float t) {
    vec2 cell=p*92.0;
    vec2 id=floor(cell);
    float r=fract(52.982*fract(dot(id,vec2(.06711,.005837))));
    vec2 d=fract(cell)-.18-.64*fract(vec2(171.31,333.13)*r);
    return smoothstep(.912,.985,r)*exp2(-dot(d,d)*235.)*(.57+.26*cos(t*12.+r*592.));
}

vec3 lights(float x,float y,float t) {
    // Sheet bases are sharpest downwind. The high, faint tail leans into
    // the wind with a second violet curtain behind the green one.
    float a=x+.056*sin(1.5*t)-.155*y;
    float z=a+.015*sin(15.*a+1.6*t)+.011*cos(29.*a+t);
    float line=.319+.083*sin(7.1*z-.4+t*.62)+.067*sin(11.35*z+1.25+t*.52)+.077*z;
    float d=line-y;
    float mist=smoothstep(-.094,.012,d)*falloff((d-.022)*5.6);
    float sail=smoothstep(-.014,.028,d)*falloff((d-.015)*11.);
    float shaft=.62+.25*noise(106.*z+3.*t)+.19*noise(255.*z-2.*t);
    float pulse=falloff((z-.092-.12*cos(t))*4.2);
    float key=.58+.42*pulse;
    vec3 base=mix(vec3(.12,.08,.54),vec3(.035,.964,.753),smoothstep(-.36,.025,z+.16*cos(t)));
    vec3 aurora=base*key*(.24*mist+.60*sail*shaft+.11*falloff(d*66.));
    float far_line=.258+.127*sin(a*8.4+.20-t*.71)+.024*cos(a*24.+t);
    float far_band=far_line-y;
    aurora+=vec3(.382,.175,.90)*falloff((far_band-.023)*10.4)*smoothstep(-.024,.027,far_band)*(.32+.25*shaft);
    return aurora;
}
float ridge(float x) {
    return .62*noise(x*7.)+.20*noise(x*15.7)+.110*noise(x*38.3)+.046*noise(x*124.)+.024*noise(x*274.);
}
vec3 polar(vec2 uv) {
    float aspect=uResolution.x/max(1.,uResolution.y);
    float t=uTime*.057;
    float x=(uv.x-.5)*aspect;
    float y=uv.y;
    // Reflection is computed in the same coordinates as the sky. Bands
    // broaden toward the bottom edge and break up the reflected moon.
    float depth=max(0.,y-.68);
    float ripple=0.;
    float glitter=0.;
    if(depth>0.) {
        float v=log2(.08+depth)*29.;
        float u=(x+uPan*.76)/(.36+depth);
        ripple=noise(v+u*.55+.66*sin(u*14.+v*.5+t*4.))-0.5;
        ripple+=.33*sin(v*1.5+4.*u+2.*sin(v*.7+11.*u)-t*6.);
        glitter=smoothstep(.55,.905,noise(v*3.11+u*4.+1.9*sin(21.*u+v-t*3.6))+.18*ripple);
        x+=ripple*depth*.088;
        y=.68-depth+ripple*depth*.083;
    }
    float sx=x+uPan*.24;
    vec3 sky=mix(vec3(.018,.032,.139),vec3(.114,.26,.594),smoothstep(.06,.57,y));
    sky+=vec3(.255,.118,.269)*falloff((y-.46+.09*sx)*6.7);
    float pool=falloff((sx-.018)*4.7)*falloff((y-.581)*7.5);
    sky=mix(sky,vec3(1.,.548,.53),pool*.95);
    sky+=vec3(.68,.85,1.)*starlight(vec2(sx,y),t)*(1.-smoothstep(.19,.51,y));
    sky+=lights(sx+uPan*.28,y,t)*smoothstep(-.015,.16,y);
    vec2 moon=vec2(sx-.061,y-.518);
    float r=length(moon);
    sky+=vec3(.53,.34,.18)*falloff(r*15.);
    float softness=.0012+depth*.085;
    float moon_edge=.0012+depth*.139;
    sky=mix(sky,mix(vec3(1.13,1.02,.84),vec3(1.,.75,.65),smoothstep(-.018,.037,moon.y)),1.-smoothstep(.042-moon_edge,.042+moon_edge,r));
    float x1=x+uPan*.58;
    float x2=x+uPan*.85;
    float x3=x+uPan*1.24;
    float far=.558+.063*ridge(x1+.25)-.088*abs(sin(8.52*x1+.06));
    float mid=.639-.087*ridge(x2+7.3)-.084*abs(sin(6.44*x2-.31));
    float front=.658-.104*ridge(x3+2.21)-.089*abs(sin(7.31*x3-.07));
    vec3 c=mix(sky,vec3(.402,.344,.63)+vec3(.33,.17,.11)*pool+vec3(.32,.23,.21)*smoothstep(0.,.048,y-far),smoothstep(-softness,softness,y-far));
    c=mix(c,vec3(.136,.178,.417)+vec3(.243,.13,.18)*pool+vec3(.19,.19,.24)*smoothstep(0.,.072,y-mid),smoothstep(-softness,softness,y-mid));
    c=mix(c,vec3(.031,.063,.209)+vec3(.072,.087,.138)*smoothstep(.00,.135,y-front)+vec3(.098,.06,.087)*pool,smoothstep(-softness,softness,y-front));
    // Lighter faces catch a last blush along the inward-facing slopes.
    float light=falloff((y-front-.025)*22.)*smoothstep(.009,.05,y-front);
    c+=vec3(.082,.034,.094)*light*falloff((x3-.093)*11.);
    float shore=.677-.037*ridge(x3+7.)-.037*smoothstep(.09,.29,abs(x3+.035));
    c=mix(c,vec3(.016,.024,.116)+vec3(.031,.054,.115)*smoothstep(.618,.68,y),smoothstep(-softness,softness,y-shore));
    c+=vec3(.11,.14,.27)*falloff((y-.659)*52.);
    if(depth>0.) {
        c=mix(vec3(.055,.094,.267),c,.72-.72*depth)*vec3(.68,.81,.95)*(.93-.72*depth+.22*ripple);
        float shaft=falloff((sx-.06)*17.);
        float light_pool=falloff((depth-.155)*12.5);
        c+=vec3(.35,.24,.176)*(.08+light_pool*.43*max(ripple,0.))*shaft;
        c+=vec3(1.,.70,.51)*glitter*light_pool*shaft*(.43+.81*max(0.,ripple));
        c+=vec3(.265,.49,.98)*(.044+.21*max(0.,ripple))*(1.-5.*min(.19,abs(sx+.06)));
    }
    float v=1.-.38*smoothstep(.83,1.,uv.y);
    float grain=fract(52.982*fract(dot(floor(uv*uResolution*.5),vec2(.06711,.005837))))-.5;
    return pow(clamp(c*v+grain*.005,vec3(.016),vec3(1.19)),vec3(1.81))*.664;
}
void sky() {
    if(AT_CUBEMAP_PASS) {
        COLOR=vec3(.035,.06,.12);
    } else {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
        // Compatibility expects sRGB sky output. Mobile and Forward+ use
        // linear radiance before tone mapping and the final sRGB conversion.
        vec3 linear=polar(SCREEN_UV);
        COLOR=mix(12.92*linear,1.055*pow(linear,vec3(1./2.4))-.055,step(vec3(.0031308),linear));
#else
        if(AT_HALF_RES_PASS) {
            COLOR=polar(SCREEN_UV);
        } else {
            COLOR=HALF_RES_COLOR.rgb;
        }
#endif
    }
}

// FVPROV1 5986 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJhZTIyMjk5NTY3NGFlZmRjZTI3NzFmNjAwNWEzZWIyOTRmZTJjZWE2ZTVmYzg0ODZmOTc3ODgwOWQ1ODgyZDQzIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL3BvbGFyLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiNDk2YjJlNjkwYTBjMjJjMDNhZjEzYjQyNDgxM2ZiYjk2NzEwOGMwNmU2ZTdmOWZkNzRhOWU4ZGJhNGExMTc4ZjVhYTA4NmNmOTU1MGNmYmQ2ZDdiM2RhYzhjNzk4YzlmOTczYjc5ZDYyNTQ0ZmJhYThhZjEzODFhNWY0Mzg1MDQifV19XQ== FVPROV1-END

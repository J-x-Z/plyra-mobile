// SPDX-License-Identifier: GPL-3.0-only
shader_type sky;
uniform sampler2D photo : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 uResolution = vec2(432.,900.);
uniform float aspect=1.0;
uniform bool light_photo=false;
uniform float uPan=0.0;
void sky() {
    if (AT_CUBEMAP_PASS) {
        COLOR=vec3(.08);
    } else {
        vec2 uv=SCREEN_UV;
        float ratio=uResolution.x/max(1.,uResolution.y)/aspect;
        vec2 extent=min(vec2(ratio,1./ratio),vec2(1.));
        vec2 point=(uv-.5)*extent+.5;
        point.x+=min((1.-extent.x)*.5,uPan);
        vec4 source=texture(photo,point);
        // Protect the status strip and home affordance, leaving the body
        // of the source intact. The same polarity stays through parallax.
        float edge=1.-smoothstep(.048,.176,uv.y)+smoothstep(.77,.913,uv.y);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
        source.rgb=mix(source.rgb/12.92,pow((source.rgb+.055)/1.055,vec3(2.4)),step(vec3(.04045),source.rgb));
#endif
        vec3 base=mix(vec3(.04),source.rgb,source.a);
        float y=dot(base,vec3(.2126,.7152,.0722));
        vec3 protected_edge=light_photo ? mix(base,vec3(.75),.50*(1.-smoothstep(.0,.35,y))) : base/(1.+y*12.0);
        COLOR=mix(base,protected_edge,edge);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
        COLOR=mix(12.92*COLOR,1.055*pow(COLOR,vec3(1./2.4))-.055,step(vec3(.0031308),COLOR));
#endif
    }
}

// FVPROV1 1420 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI2ZWVlMWIyZjZjMzVlZmJkMGM3YzZiNmE5ZGY0NzE0YTQ0YmIwODA4ZDhkOWNmOGQ4MGQyYTQ4YzQyNTc2MDY5IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL3Bob3RvX3dhbGxwYXBlci5nZHNoYWRlciJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjU4ZjYxMzAwN2Y2ZDQyODRmYWJjNTk4OGRlNzYzNmU5ZGMzYWZmNjRlOTVlZmVmNDhlOTYxNjliMDU0NGMyOTI3MzE4MGYwYTllNWNjYTg1N2UwODdhYzQ4MmRlMDIxNTMxZmE4MzhkMjJhNGJhM2M3ZTM4ZGFjODQ3MzdjYTAxIn1dfV0= FVPROV1-END

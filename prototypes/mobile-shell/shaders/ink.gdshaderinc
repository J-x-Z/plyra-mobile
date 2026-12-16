// SPDX-License-Identifier: GPL-3.0-only
// Ink tide. A dark relief drawn with level curves, in linear light.
// The only moving inputs are the interpolated circuit observables and pan.
// Fade dense contours across the pixel footprint instead of sparkling at
// subpixel widths. No noise, time, moving point lights or texture reads.
vec3 ink_relief(vec2 uv,vec2 size,float pan,vec4 q,vec4 a,vec4 b,vec2 c) {
    float aspect=size.x/size.y;
    vec2 p=(uv-.5)*vec2(aspect,1.)/max(1.,aspect*.85);
    p.x+=pan*min(aspect,.8);
    float x=p.x+.38*p.y;
    float y=p.y-.38*p.x;
    float neck=sin(5.2*y+.25*q.x-.27);
    float k=x+.138*neck+.037*q.z;
    float h=y+.074*sin(7.3*k+q.y*.39);
    k+=.028*a.x*sin(10.*h)+.019*a.z*cos(16.*h+3.*x);
    h+=.023*a.y*sin(8.*k-5.*h)+.022*a.w*cos(12.*k);
    k+=.018*b.x*sin(13.*h-6.*k)+.012*b.w*cos(18.*h);
    h+=.016*b.y*cos(11.*k+8.*h)+.013*b.z*sin(15.*k-7.*h);
    // Two asymmetric basins share a saddle. The third-order tilt makes the
    // illuminated banks turn around rather than forming concentric rings.
    float left=length(vec2(1.18*(k+.185+.025*q.y),.65*(h+.27+.032*q.x)));
    float right=length(vec2(k-.218+.018*q.x,.74*(h-.24-.032*q.z)));
    float join=clamp(.5+.5*(right-left)/.22,0.,1.);
    float d=mix(right,left,join)-.22*join*(1.-join);
    float v=d-.157+.022*sin(13.*h+2.*x+q.w*.79)+.032*q.w;
    v+=.007*(c.x*cos(19.*x+11.*h)+c.y*sin(18.*h-5.*x));
    float phase=v*39.+.51*sin(21.*v)+.3*q.y;
    float footprint=max(.001,fwidth(phase));
    float lines=abs(fract(phase+.5)-.5);
    float core=.065+min(.30,footprint*.66);
    float stroke=(1.-smoothstep(0.,core,lines))*(.068/core)*(1.-smoothstep(.3,.86,footprint));
    float shelf=1./(1.+v*v*161.);
    float light=1./(1.+pow(abs(v+.014)*22.,2.));
    float back=1./(1.+pow(abs(v-.077)*36.,2.));
    float azimuth=.52+.48*sin(11.*h+8.*k-.44*q.z);
    vec3 cool=mix(vec3(.007,.016,.029),vec3(.028,.074,.072),azimuth);
    vec3 warm=vec3(.061,.037,.022);
    vec3 bank=mix(cool,warm,smoothstep(.01,.23,h)*(.66+.23*neck));
    vec3 body=vec3(.00072,.00111,.00166)+vec3(.0005,.0009,.0011)*shelf;
    body+=bank*(.16*light+.075*back+.023*shelf);
    body+=bank*stroke*(.9*light+.23*back+.16*shelf);
    return min(body,vec3(.075))*(1.-.48*smoothstep(.33,.58,length(p)));
}

// FVPROV1 2288 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkMDgyZGFlODFjYzY4ODJkNDVmMzg0YTU0ZmYzYmQyNjJhZjNlYWUyMzQ5NWEwMzMzYzk5YWI4ZmJlZmE4NzEzIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL2luay5nZHNoYWRlcmluYyJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjM2ZjNkZTUwOTFlMWE0NTEyNWM2ZjQwODcwMTgwZWMyM2NiZjYxN2E2OGIyZDI4NjliYWJjNzE4YjViNDFiZGJjNjc3MDM1NGM2MDg2M2VhNjVjMGQ2NmE5YzZlMjVjMGFmMDEzY2MzYjg0MzViYTNjYmIwY2Q3N2Y5MWQzNjBlIn1dfV0= FVPROV1-END

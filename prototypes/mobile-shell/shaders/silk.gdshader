// SPDX-License-Identifier: GPL-3.0-only
// Painted in aspect-correct screen space. Each moving sheet has its own
// parallax, light falloff and caustic. The compositor supplies all time.
shader_type sky;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
render_mode use_half_res_pass;
#endif
uniform vec2 uResolution = vec2(432.0, 900.0);
uniform float uTime = 0.0;
uniform float uPan = 0.0;
uniform float cool = 0.0;

float bell(float d) {
    return exp2(-d*d);
}
// Layers are parameterised by signed distance to each ridge. At the lip
// the reflected light is thin and sharp. Light transmitted through the
// reverse side spreads into a much softer second contour.
vec3 silk_fold(vec3 under, float d, float span, vec3 lip, vec3 mid, vec3 dark, float glint) {
    float x=d/span;
    float f=clamp(x,0.0,1.0);
    float sharp=bell(x*145.);
    float crest=bell((x-.036)*26.);
    float soft=bell((x-.12)*6.5);
    float boundary=smoothstep(-.0017,.0017,d);
    vec3 face=mix(lip,mid,smoothstep(-.08,.37,f));
    face=mix(face,dark,smoothstep(.17,1.,f));
    face*=.86+.14*soft;
    face+=lip*(.11*soft+.20*crest)*glint;
    under*=1.-.37*bell(x*4.4);
    under+=lip*(.08*bell(x*22.)+.065*bell(x*7.))*glint;
    vec3 highlight=mix(lip,vec3(1.0),.65)*glint;
    return mix(under,face,boundary)+highlight*(.46*sharp+.075*bell(x*55.));
}

vec3 silk(vec2 uv) {
    float aspect=uResolution.x/max(1.0,uResolution.y);
    float t=mod(uTime,1256.63706)*.05;
    vec2 p=(uv-.5)*vec2(aspect,1.)/max(1.0,aspect*.68);
    float a=sin(2.0*t),b=cos(3.0*t),c=sin(t),e=cos(t);
    p.x+=uPan*.31;
    float x=p.x+.014*a;
    float y=p.y+.009*b;
    // A broad two-colour key. Keep the sky deepest under the status bar.
    float sun=bell((x-.18+.10*c)*4.5)*bell((y+.31-.02*b)*5.8);
    float bloom=bell((y+.1-.92*x+.048*b)*4.2);
    vec3 base=mix(vec3(.12,.075,.285),vec3(.71,.20,.62),bloom);
    base=mix(base,vec3(.998,.564,.456),sun);
    base+=vec3(.20,.095,.27)*bell((y+.31+.55*x+.04*a)*9.);
    // Winding shoulder; the shear and offset vary by depth. No wrapping
    // texture or seams across the Home / application library transition.
    float line=y+.239+.126*sin(5.7*x-.06+.30*b)+.047*a-.037*cos(9.*x+c);
    float amber=bell((x-.19+.16*c)*6.5);
    vec3 color=silk_fold(base,line,.45,
        mix(vec3(.99,.41,.64),vec3(1.,.844,.59),amber),
        mix(vec3(.86,.095,.434),vec3(1.,.343,.287),amber),
        vec3(.312,.071,.458),.65+.38*amber);
    x+=uPan*.33+.013*c;
    float fold=y+.050-.173*sin(x*5.45+.29+.24*a)+.022*b;
    float flare=bell((x+.154-.132*c)*8.);
    vec3 lip=mix(vec3(.626,.443,1.),vec3(1.,.65,.794),flare);
    color=silk_fold(color,fold,.415,lip,mix(vec3(.457,.185,.833),vec3(.93,.152,.513),flare),
                    vec3(.117,.065,.44),.45+.50*flare);
    float pleat=fold-.052-.063*sin(x*7.-.45+.48*c);
    color+=vec3(.095,.068,.15)*bell(pleat*46.)*bell((x+.14+.03*e)*7.)*smoothstep(.0,.025,fold);
    x+=uPan*.18+.01*a;
    float wave=y-.15+.163*sin(6.4*x+.19+.36*c)+.021*e;
    float beam=bell((x-.1+.10*a)*7.);
    vec3 ridge=mix(vec3(.21,.51,.94),vec3(.76,.66,1.),beam);
    vec3 core=mix(vec3(.137,.143,.655),vec3(.25,.35,.94),smoothstep(-.27,.2,x));
    color=silk_fold(color,wave,.452,ridge,core,vec3(.049,.057,.318),.37+.66*beam);
    // A second reflected wave, opening into the foreground.
    float caustic=wave-.106-.09*cos(6.*x+.1+.4*c);
    color+=vec3(.08,.212,.365)*bell(caustic*12.)*smoothstep(.0,.17,wave);
    color+=vec3(.07,.124,.22)*bell(caustic*55.)*beam;
    x+=uPan*.16;
    float low=y-.318-.125*sin(7.4*x+.43+.4*b)+.038*a;
    float cyan=bell((x+.087+.058*c)*8.);
    vec3 blue=mix(vec3(.028,.47,.82),vec3(.115,.18,.91),smoothstep(-.25,.055,x));
    color=silk_fold(color,low,.35,mix(vec3(.33,.445,1.),vec3(.41,.874,1.),cyan),blue,vec3(.035,.059,.29),.44+.57*cyan);
    color*=.80+.20*bell(p.x*3.);
    if (cool>0.5) {
        float value=dot(color,vec3(.22,.55,.23));
        vec3 sea=mix(vec3(.027,.076,.195),vec3(.06,.32,.605),smoothstep(.14,.53,value));
        sea=mix(sea,vec3(.025,.743,.736),smoothstep(.37,.71,value));
        sea=mix(sea,vec3(.815,.985,.976),smoothstep(.66,1.1,value));
        sea+=vec3(.074,.047,.114)*bloom;
        sea*=.70+.175*sun+.14*bell((p.x+.15)*4.);
        color=sea;
    }
    color*=.60+.4*smoothstep(0.,.148,uv.y);
    color*=1.0-.22*smoothstep(.8,1.,uv.y);
    // Stationary sub-code-value dither. An analytic field needs no texture
    // fetches and stays at rest when Reduce Motion is enabled.
    vec2 px=floor(uv*uResolution*.5);
    float noise=fract(52.982*fract(dot(px,vec2(.06711,.005837))))-.5;
    return pow(clamp(color+noise*.005,vec3(.014),vec3(1.2)),vec3(1.81))*.664;
}

void sky() {
    if (AT_CUBEMAP_PASS) {
        COLOR=vec3(0.05,0.055,0.08);
    } else {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
        // Compatibility expects sRGB sky output. Mobile and Forward+ use
        // linear radiance before tone mapping and the final sRGB conversion.
        vec3 linear=silk(SCREEN_UV);
        COLOR=mix(12.92*linear,1.055*pow(linear,vec3(1./2.4))-.055,step(vec3(.0031308),linear));
#else
        if (AT_HALF_RES_PASS) {
            COLOR=silk(SCREEN_UV);
        } else {
            COLOR=HALF_RES_COLOR.rgb;
        }
#endif
    }
}

// FVPROV1 5258 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI0ZDJmYjBkNzAzNmI0OWQ0ZWVmZjVkMTY5Yjk3MDZhZWMwOTNlNzg2YzYzZWQ4NTY2OTEyZDVlMDE5OGQyYzZlIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL3NpbGsuZ2RzaGFkZXIifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJhMTYzMmExNzE0NjY4ODY4OGZiMmVjMmVjMjQ1MTM2OTMxYTRlM2RiMTFhNTcwMWRkMDJmODZhOGI3YWQyZmE0Y2U1OWU3MTllYmEzMmVmMDU1OTQ1ZTI1M2YxMjcyMWZmYjNlZTk2Zjg5NzMxMzFlOTdmMzU2Y2I0MjgwY2EwMCJ9XX1d FVPROV1-END

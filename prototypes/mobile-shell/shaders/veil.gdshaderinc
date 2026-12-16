// SPDX-License-Identifier: GPL-3.0-only
// Folded light. Three Z moments move the surface. The signed difference
// in pair correlations sets the optical separation at the sheet crossing.
// UV is in screen space. All distances below are in fractions of screen height.
float veil_glow(float d) { return 1.0/(1.0+d*d); }

vec3 veil_sheet(vec3 base,float d,float width,float along,float caustic,
        vec3 milk,vec3 glass,float pixel) {
    // A steep, nearly horizontal fold spans several texels along d. Filter
    // the edge and the narrow highlight over that actual footprint.
    float footprint=max(pixel,.67*fwidth(d));
    float across=d/width;
    float halo=veil_glow(d*32.0);
    float rim=veil_glow(d/max(.00155,footprint))*sqrt(min(1.,.0022/footprint));
    vec3 radiance=milk*(.22+caustic);
    vec3 glint=radiance*(.11*halo+.47*rim);
    // Most of the frame only sees scattered light from this fold.
    if (d<=-footprint || across>=1.18) { return base+glint; }
    float entry=smoothstep(-footprint,footprint,d);
    float exit=1.0-smoothstep(.36,1.18,across);
    float u=max(0.0,across);
    float thread=veil_glow((u-.056)*45.0);
    // Nonuniform thread spacing. Fade the fine structure below Nyquist.
    float freq=136.0+35.0*sin(6.3*along);
    float lines=(1.0-smoothstep(.7,2.8,footprint*freq/width))*
        sin((sqrt(u+.055)-.235)*freq+4.0*sin(3.2*along));
    float lens=veil_glow((u-.19-.084*sin(7.0*along))*8.8);
    vec3 body=mix(glass,milk,.41*exp(-u*5.7)+.19*lens);
    body*=.39+caustic*(.55+.20*lens+.060*lines);
    vec3 through=base*(.32+.22*u)+body;
    vec3 c=mix(base,through,entry*exit);
    return c+glint+radiance*(.075*entry*thread);
}

// Independent signed spatial modes. No qubit count or timer in the shader:
// an unoccupied band is exactly dark. Work is bounded by three uniform
// branches regardless of the width of the simulated circuit.
vec3 veil_art(vec2 uv,vec2 size,float pan,vec4 f,vec4 near_field,vec4 far_field,vec2 prism) {
    float aspect=size.x/size.y;
    float h=max(1.0,aspect*.84);
    float pixel=1.45/(size.y*h);
    vec2 p=(uv-.5)*vec2(aspect,1.)/h;
    p.x+=pan*min(aspect,.8);
    // A dark, open volume behind three optically overlapping folds.
    float a=p.y+.27*p.x+.014*sin(13.*p.x+5.3*p.y+.64*f.x);
    float x=p.x-.24*p.y;
    float first=dot(near_field,near_field);
    float second=dot(far_field,far_field);
    float last=dot(prism,prism);
    if (first>0.) {
        a+=.047*near_field.x*cos(7.*x-4.*a)+.031*near_field.z*sin(8.*a+4.*x);
        x+=.049*near_field.y*cos(7.6*a)+.022*near_field.w*sin(13.*a-5.*x);
    }
    if (second>0.) {
        x+=.048*far_field.z*sin(9.*a+4.*x)+.025*far_field.y*cos(18.*a+5.*x);
        a+=.04*far_field.x*sin(13.*x+2.*a)+.028*far_field.w*cos(9.*x-7.*a);
    }
    float s=sin(6.3*a+.43*f.x-.26);
    float basin=x-.218*s+.045*f.y;
    vec3 c=mix(vec3(.046,.077,.103),vec3(.176,.314,.343),veil_glow(basin*4.8));
    c+=vec3(.113,.042,.012)*veil_glow((a-.24)*4.8+2.6*x);
    if (first>0.) {
        // A pale, cool return inside the back face. Its contour and point
        // of strongest reflection travel independently of the main lip.
        float arc=x+.072+.147*cos(6.45*a+.75*near_field.x)
            +.046*near_field.y+.038*sin(14.*a+.83*near_field.z);
        float lamp=veil_glow(5.9*(a+.17-.17*near_field.w));
        vec3 ray=veil_sheet(c,arc,.14+.043*sin(8.1*a+near_field.y),a-.1*near_field.w,lamp,
            vec3(.87,.827,1.),vec3(.234,.225,.47),pixel);
        c=mix(c,ray,.87*first/(.18+first));
    }
    float shell=basin+.098+.085*cos(9.*a-.65*f.z);
    float glow=veil_glow(6.2*(a+.145+.082*f.z));
    c=veil_sheet(c,-shell,.19+.059*s,a,glow,vec3(.62,.85,.95),vec3(.106,.256,.373),pixel);
    float blade=x+.18*sin(5.4*a-.64+.35*f.z)+.028*f.y+.047+.018*sin(12.4*a+.8*f.x);
    float tint=veil_glow((a-.075-.112*f.x)*5.7);
    c=veil_sheet(c,-blade,.115+.047*cos(8.2*a+.71*f.y),a+.05*f.z,tint,
        vec3(1.,.824,.601),vec3(.405,.211,.146),pixel);
    if (second>0.) {
        float echo=x+.185*sin(6.8*a-2.1+.58*far_field.x)+.034*far_field.z
            +.041*cos(14.5*a+.78*far_field.w);
        float reflection=veil_glow(5.6*(a-.09-.15*far_field.y));
        vec3 ray=veil_sheet(c,-echo,.105+.044*sin(10.*a+far_field.x),a-.13*far_field.y,
            reflection,vec3(.988,.878,.675),vec3(.455,.264,.246),pixel);
        c=mix(c,ray,.86*second/(.18+second));
    }
    float eddy=.22*sin(6.5*a+.18+.37*f.y)+.065*cos(11.6*a-.49*f.x)+.017*sin(16.*a-.5*f.z);
    float lip=x+eddy-.068+.054*f.x;
    float catchlight=veil_glow((a+.065-.098*f.y)*6.1)+.58*veil_glow((a-.304-.12*f.y)*9.);
    float sheet_span=.226+.109*sin(7.9*a+.46*f.z);
    c=veil_sheet(c,lip,sheet_span,a+.06*f.z,catchlight,vec3(.77,.982,.897),vec3(.082,.412,.378),pixel);
    float curl=lip-.55*sheet_span+.063*sin(8.8*a+.37*f.y);
    c=veil_sheet(c,curl,.25-.06*s,a+.2*f.y,.62*veil_glow(5.5*(a-.16+.126*f.z)),
        vec3(.474,.809,.792),vec3(.075,.179,.203),pixel);
    if (last>0.) {
        // A narrow glass return catches the front, with separate refraction
        // and dispersion. Filter the contour over the physical pixel area.
        float slope=.51+.34*cos(7.*a+.71*prism.y);
        float ridge=lip-slope*sheet_span+.044*sin(16.*a+1.12*prism.x);
        float line=max(1.7*pixel,.81*fwidth(ridge));
        float edge=veil_glow(ridge/line)+.34*veil_glow(ridge/.024);
        float dispersion=.5+.45*sin(12.*a+prism.x-prism.y);
        c+=mix(vec3(.136,.254,.354),vec3(.42,.282,.217),dispersion)*edge*last/(.24+last);
    }
    // A thin film caught between the amber and jade folds. The fourth
    // channel is deliberately isolated here so a product-state control
    // gives zero fringes, with no additional clock or random texture.
    vec2 lens=vec2(lip-.057,blade+.048);
    float distance2=dot(lens,lens);
    float spread=abs(f.w);
    float focus=smoothstep(.0,.16,spread)*(1.-smoothstep(.004,.036,distance2));
    focus*=smoothstep(-.012,.032,lip)*(1.-smoothstep(.041,.15,blade));
    float phase=178.*(sqrt(.00072+distance2)-.027)+17.*f.w;
    float filter_width=fwidth(phase);
    if (focus>.001) {
        float detail=1.-smoothstep(.85,2.65,filter_width);
        vec3 spectral=cos(vec3(.98,1.,1.02)*phase+vec3(-.28,.0,.28));
        vec3 film=mix(vec3(.98,.74,.51),vec3(.53,.85,.97),smoothstep(-.15,.15,f.w));
        vec3 fringe=.5+.5*spectral;
        fringe*=fringe;
        fringe*=fringe;
        fringe*=fringe;
        c+=focus*(.032*film+detail*(.28*fringe*film-.046));
    }
    // Soft optical roll-off, not a vignette moving with the finger.
    c*=.72+.28*smoothstep(.0,.22,uv.y)*(1.-smoothstep(.76,1.,uv.y));
    return c/(.96+.16*c);
}

// FVPROV1 6701 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIxYTEzOGE0MzM5MzM5YTk1ZTMzZmIwYTFlYTU4YWY2NWMzNGFiN2MxNmEwZmM3NzFiZjdmMGNjOWIwNWNjODI0IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL3ZlaWwuZ2RzaGFkZXJpbmMifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiJhOTNhNjNkMWNjYTllYWVjMGJlODc3OTJkNmIzZmUwZDhmOWNhNTA5ZTMyMGExZWJlY2QyODAwN2Y2OGM0OWRkNjUyYWM2Mjc1NjYwODlmYWVmMzJmZDEzMmZiOWM4MGUzODdjZWIzNGM1M2FjZGIwMzE5MjFkYmZiYTliYWMwMSJ9XX1d FVPROV1-END

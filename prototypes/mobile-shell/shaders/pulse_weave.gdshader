// SPDX-License-Identifier: GPL-3.0-only
// The four uField components are expectation values from
// AetherLang. Neither this material nor the simulation consumes biometric data.
shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform vec4 uField = vec4(.2, -.61, -.3, .48);
uniform vec2 extent = vec2(432., 900.);
uniform vec2 target = vec2(.5,.535);
uniform float gather = 0.;
uniform float progress = 0.;
uniform float lift = 0.;
uniform float shade = 0.;
uniform float preview = 0.;
uniform float opening = 0.;

vec2 turn(vec2 v, float angle) {
    float c=cos(angle), s=sin(angle);
    return vec2(c*v.x-s*v.y, s*v.x+c*v.y);
}

float silk(float x) {
    return exp2(-abs(x));
}

vec3 bundle(vec2 p, float index, vec4 field, float px) {
    // Project a twisted sheet onto an ellipse. Parallel threads condense
    // where the fabric turns edge-on, and refract into two thin spectral rims.
    float w=gather;
    float theta=-.58 + index*.47 + field.x*.56 + w*(.5+field.z*.33);
    p=turn(p,theta);
    p.y+=p.x*p.x*(.48-.24*w)*field.y;
    p.x+=field.w*.043;
    p.y*=1.25+field.z*.23+.16*index;
    float a=atan(p.y,p.x+.00001);
    float ca=cos(2.*a+field.z*2.2+index);
    float twist=sin(a*3.+field.x*2.8+index*1.7+progress*2.);
    float radius=length(p);
    float base=mix(.336+.025*index,.185+.035*index,w)+.056*ca+.041*twist;
    float depth=sin(a+field.w+index*2.);
    float fold=.05*ca+.031*twist;
    float breadth=.011+abs(fold)*.96 + .018*w;
    float t=(radius-base)/breadth;
    float edge=abs(t);
    float inside=1.-smoothstep(.92,1.18,edge);
    float coord=(t+.18*ca+.12*twist)*(6.+index*1.5)+field.y*1.6;
    float line=abs(fract(coord)-.5);
    float aa=clamp(px*(6.+index*1.5)/breadth,.015,.95);
    float hair=(1.-smoothstep(0.,.47,line))*(1.-smoothstep(.22,.96,aa));
    hair=pow(max(hair,0.),3.)+.07;
    float thread=silk((edge-.97)*breadth/max(.001,px*.8));
    float rim=silk((edge-.91)*breadth*95.);
    float broad=silk((radius-base)*13.);
    float glint=pow(max(0.,.5+.5*cos(a*5.+field.y*4.+index+twist)),5.);
    vec3 dye=mix(vec3(.05,.34,.34),vec3(.31,.91,.58),.52+.45*ca);
    if (index>1.5) dye=mix(vec3(.19,.43,.38),vec3(.64,.85,.72),.46+.4*twist);
    float l=.45+.38*depth+.18*glint;
    vec3 strands=dye*(broad*.16+inside*(.12+hair*.62)+rim*.29);
    strands+=mix(dye,vec3(.86,1.,.87),.24+glint*.42)*thread*(.31+glint*.81);
    return strands * l;
}

// Continuous curved trajectories from one tensioned knot. Each flight has
// several divergent hairs, its own velocity and a short, brighter broken tip.
// The angular phase is periodic, including across atan's branch cut.
vec3 loose_ends(float radius, float angle, float t, float px, float layer) {
    float count=8.+layer*3.;
    float bend=mix(1.,-.58,layer);
    float track=angle+bend*(.84*radius-.66*t+.21*sin(radius*7.-t*3.+uField.x))
                +.29*sin(angle*2.+radius*3.+uField.w*1.5)+layer*2.31;
    float u=track*(count/TAU);
    float n=mod(floor(u+.5),count);
    float id=n*41.76+layer*8.94;
    float seed=.5+.5*sin(id+2.8);
    float speed=mix(.84+seed*.82,.58+seed*.72,layer);
    float front=.144+speed*(t-.112-.062*cos(id)-layer*.105) * 1.24;
    float tail=front-radius;
    float len=.31+seed*.35;
    float awake=smoothstep(.04,.20,t)*(1.-smoothstep(.66,1.,t));
    float band=smoothstep(-.014,.012,tail)*(1.-smoothstep(.035,len,tail))*awake;
    float x=fract(u+.5)-.5;
    band*=1.-smoothstep(.30,.49,abs(x));
    float splay=.037+.106*smoothstep(.0,.46,tail);
    float jitter=sin(radius*17.-t*14.+id)*(.014+.016*seed);
    float v=(x+jitter+.05*sin(id+radius*9.-t*4.))/splay;
    float unit_width=max(.002,TAU/count*radius*splay);
    float aa=clamp(px/unit_width,.025,.72);
    float fine=abs(fract((v+.16*sin(v*3.+t*8.+radius*7.))*1.8+.5)-.5);
    float hairs=(1.-smoothstep(.03,.19+aa*.4,fine))*(1.-smoothstep(.55,1.66,abs(v)));
    float core=silk(v*unit_width/max(.0016,px*.66));
    float haze=silk(v*1.38);
    float tip=silk((tail-.013)*39.);
    // A handful of leading fragments detach along each thread. No field of
    // identical sparkling dots and no full-screen flash.
    float shard=silk((tail+.049+.016*seed)*83.)*silk((v-.21)*7.);
    shard+=.7*silk((tail+.10+.036*seed)*104.)*silk((v+.32)*8.);
    float fragments=.40+.6*smoothstep(-.38,.45,cos(43.*tail+id+v*1.9));
    vec3 dye=mix(vec3(.07,.90,.56),vec3(.59,1.,.54),seed);
    return dye*shard*awake + band*(dye*(haze*.42+core*1.32+hairs*.95*fragments)+vec3(.75,1.,.82)*tip*(core+haze*.47));
}

void fragment() {
    float span=max(1.,min(extent.x,extent.y));
    float px=1./span;
    vec2 p=(UV-target)*extent/span;
    float t=opening;
    float release=smoothstep(.10,.83,t);
    float charge=lift*(1.-release)+.95*smoothstep(0.,.13,t)*(1.-smoothstep(.13,.34,t));
    float radius=length(p);
    // The upward pull stretches the live fabric. The knot then snaps in
    // before its individual filaments peel out into opposite spirals.
    p.x*=1.+charge*.33;
    p.y*=1.-charge*.080;
    p.x+=p.y*charge*.32*sin(p.y*6.+uField.w);
    p*=1.+.51*smoothstep(0.,.135,t)-.92*release;
    if (t>0.) p=turn(p,(radius*2.3+.65)*smoothstep(.07,.57,t));
    float r=length(p);
    vec4 q=uField;
    float w=gather;
    vec3 canvas=mix(vec3(.012,.019,.032),vec3(.048,.101,.114),1.-UV.y);
    canvas+=vec3(.028,.08,.074)*silk((r-.37)*3.6);
    canvas+=vec3(.055,.042,.094)*silk(length(p+vec2(.37,.27))*2.1);
    vec2 bend=turn(p,-.92+q.w*.28);
    // A distant wash follows the same field through the entire lock screen.
    float wash=bend.x+.20*sin(4.*bend.y+q.z)+.15*q.x;
    canvas+=vec3(.04,.14,.092)*silk((wash+.3)*6.);
    canvas+=vec3(.045,.041,.028)*silk((wash-.11)*13.);
    if (r<.86) {
        float cloud=1.-smoothstep(.57,.86,r);
        cloud*=mix(1.,smoothstep(.278,.375,UV.y),smoothstep(1.2,1.75,extent.y/extent.x)*(1.-release));
        vec3 net=bundle(p,0.,q,px)+bundle(p,1.,q.zwxy,px)+bundle(p,2.,q.yxwz,px);
        canvas+=net*cloud*(.84+.66*w+charge*.78)*(1.-smoothstep(.19,.64,t));
    }
    if (preview>0.) {
        float ring=mix(.086,.139,w);
        float angle=atan(p.y,p.x+.00001);
        float beats=sin(6.*angle+q.x*4.+progress*TAU);
        float ripple=ring+w*(.009*beats+.012*sin(3.*angle+q.w*4.));
        float arc=fract(angle/TAU+.25);
        float trace=1.-smoothstep(progress-.005,progress+.005,arc);
        float energy=.23+.22*w+trace*.54*w;
        canvas+=vec3(.42,1.,.76)*energy*(silk((r-ripple)/max(.001,px))+.27*silk((r-ripple)*72.));
        canvas+=vec3(.055,.32,.21)*w*silk(r*11.);
    }
    float alpha=1.;
    canvas*=mix(1.,.25,shade*(1.-smoothstep(0.,.185,t)));
    if (t>0.) {
        vec2 d=(UV-target)*extent/span;
        float a=atan(d.y,d.x+.00001);
        float reach=length(max(target,vec2(1.)-target)*extent/span);
        float kink=sin(3.*a+2.*radius+q.x)+.38*sin(7.*a-radius*3.+q.y);
        float wind=a-.44*sin(radius*3.7+q.w)+.80*radius+.15*kink;
        float split=.16*kink+.064*sin(23.*wind+q.z)+.026*sin(67.*wind+4.*q.x);
        float cut=(t-.122)*1.85-(.63*radius/reach+.37*radius/(radius+.6))*(1.+split);
        float screen=1.-smoothstep(-.016,.062,cut);
        screen*=1.-smoothstep(.49,.78,t);
        vec3 ends=loose_ends(radius,a,t,px,0.)+.64*loose_ends(radius,a,t,px,1.);
        float rip=silk((cut-.007)*61.)*smoothstep(.115,.235,t)*(1.-smoothstep(.35,.69,t));
        float flash=silk(radius*9.)*smoothstep(.02,.12,t)*(1.-smoothstep(.12,.28,t));
        vec3 emission=ends+vec3(.08,.79,.38)*rip*.41+vec3(.4,1.,.62)*flash;
        float threads=1.-exp(-emission.g*2.5);
        alpha=screen+(1.-screen)*threads;
        canvas=canvas*screen+emission/max(alpha,.10);
    }
    vec3 color=(1.-exp(-canvas*1.26));
    float grain=fract(52.982*fract(dot(FRAGCOORD.xy,vec2(.06711056,.00583715))));
    COLOR=vec4(color+(grain-.5)*.007,alpha);
}

// FVPROV1 7847 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIwMTZkNDFmMTk0ZWE5NmQwNTg0NWQ2OGUyZjE0YTI5M2ZjNzYyYjNjODFhNjU5ODgwMDRiY2MzOGU1YTc2N2QwIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL3B1bHNlX3dlYXZlLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiNDhiYzNmOGI5MjU1OGMwZjNmMTA4ODYxZjhjZTU2MTI1NzNkY2I0NGY1OWNlMzQxZWIyYTRlNjA4NDhlNzFjMWMzZWM0MjUzMTg3ZTc0MzBjZmM4Y2YwN2EwODhhZjZiNDI1NTJjMTM0N2E4YmVkOWE4MjRjMWZhYjExNjZiMGQifV19XQ== FVPROV1-END

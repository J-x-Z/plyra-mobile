// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
// A moving wave on the material, evaluated in object space before the camera.
// The inactive branch leaves positions, colors and draw counts untouched.
float front(float distanceToWave,float width){
    float x=distanceToWave/width;
    return exp2(-x*x);
}
Dot strike(Dot d,int k,vec4 h,vec4 r){
    float progress=abs(av_tune.w);
    float power=(av_tune.w>0.?1.:.49)*smoothstep(.0,.17,progress)*(1.-smoothstep(.72,1.,progress));
    float t=av_tune.w>0.?progress:1.-progress;
    vec3 p=d.p;
    float radius=length(p.xy);
    float angle=atan(p.y,p.x+.00001);
    float crest=0.;
    vec3 tint=vec3(.81,.67,1.);
    if(k==0){ // a vortex of falling petals opens above the stems
        crest=front(p.y+1.1-2.12*t,.195);
        float top=smoothstep(-.5,.48,p.y);
        p.xz=rot(p.xz,power*top*(.55+.49*crest));
        p.y+=power*top*(.072+.09*crest);
        tint=vec3(1.,.57,.32);
    }else if(k==1){ // an electric pulse runs down the bell and tentacles
        crest=front(p.y-.98+2.14*t,.13);
        p.xz*=1.+power*crest*.23;
        p.y+=.098*power*sin(p.y*4.+6.*t);
        tint=vec3(.31,.76,1.);
    }else if(k==2){ // the eclipse stays occulted as two opposed flares race around it
        crest=pow8(pow4(abs(cos(angle-TAU*t))))*front(radius-.52,.36);
        p.xy*=1.+.17*power*crest*smoothstep(.48,.59,radius);
        tint=vec3(1.,.45,.10);
    }else if(k==3){ // shear the Hopf fibres at the equator without cutting a loop
        crest=front(p.y+.90-1.8*t,.18);
        p.xz=rot(p.xz,power*(p.y*.95+.36*crest));
        tint=vec3(.79,.49,1.);
    }else if(k==4){ // a wave packet sweeps the long axis, portrait or landscape
        vec2 axis=cis(mix(1.27,.235,smoothstep(.64,1.46,av_canvas.x/av_canvas.y)));
        float along=dot(axis,p.xy);
        crest=front(along+1.75-3.5*t,.245);
        p.xy+=vec2(-axis.y,axis.x)*power*crest*.135*sin(14.*along-37.*t);
        p.z+=.20*power*crest*cos(9.*along+angle);
        tint=vec3(.28,.62,1.);
    }else if(k==5){ // two circular wavefronts displace the standing wave
        float lengthXZ=length(p.xz);
        crest=front(lengthXZ-1.95*t,.136)+.53*front(lengthXZ+.32-1.95*t,.114);
        p.y+=power*(.172*crest-.074*front(lengthXZ+.17-1.95*t,.138));
        tint=vec3(1.,.55,.17);
    }else if(k==6){ // close and reopen the two wings along the midrib
        crest=front(abs(p.x)-t*1.15,.13);
        float fold=power*(.22+.32*sq(sin(2.*PI*t)));
        float signX=sign(p.x);
        p.xz=rot(p.xz,signX*fold);
        tint=vec3(.84,.44,1.);
    }else if(k==7){ // five-lobed corona on the 3:2:5 knot
        crest=pow8(ss(.5+.5*cos(5.*angle-TAU*t)));
        p.xy*=1.+power*(.158*crest-.034);
        p.z+=power*.125*sin(3.*angle+TAU*t);
        tint=vec3(1.,.69,.33);
    }else if(k==8){ // unwind a spiral from the heart of the rose
        crest=front(radius-1.04*t+.045*sin(5.*angle+TAU*t),.118);
        p.xy=rot(p.xy,power*(.32-.47*radius));
        p.z+=.19*power*crest;
        tint=vec3(.68,.43,1.);
    }else if(k==9){ // follow the split orders away from the grating
        float wide=smoothstep(.64,1.46,av_canvas.x/av_canvas.y);
        vec2 origin=mix(vec2(.0,.38),vec2(-.24,.0),wide);
        crest=front(length(p.xy-origin)-1.83*t,.147);
        tint=mix(vec3(1.,.53,.28),vec3(.42,.73,1.),h.z);
    }else if(k==10){ // a pair of luminous wakes lifts the fin tips
        crest=front(abs(p.x)+.34*p.y-1.27*t,.153);
        p.y+=power*.19*abs(p.x)*sin(6.*abs(p.x)-TAU*t);
        p.z+=.10*power*crest;
        tint=vec3(.17,.73,1.);
    }else if(k==11){ // meet at the equator, then release towards both poles
        crest=front(abs(p.y)-.96*abs(2.*t-1.),.13);
        p.xz=rot(p.xz,power*.95*p.y);
        p.xz*=1.+.156*power*crest;
        tint=mix(vec3(.30,.48,1.),vec3(1.,.40,.21),smoothstep(-.03,.03,p.y));
    }else{ // Taiji: opposing fish, concentric wave and a rotating outer halo
        crest=front(radius-1.02*t,.090)+.43*front(radius+.21-1.02*t,.064);
        p.z+=.067*power*crest;
        tint=mix(vec3(.29,.62,1.),vec3(1.,.63,.19),smoothstep(-.015,.015,d.c.r-d.c.b));
    }
    float hit=power*crest*(.65+.73*spectrum(int(31.99*h.z)));
    d.p=p;
    d.w*=1.+.28*hit;
    d.c=d.c*(1.+1.85*hit)+tint*hit*min(.19,1.55*length(d.c));
    if(r.w>.9991&&hit>.19)d.spike=max(d.spike,.68*hit);
    return d;
}

// The dust shares the camera and phase register with the primary geometry.
Dot dust(uint id,vec4 h,vec4 r,int k) {
    vec3 p=(vec3(h.xyz)-.5)*vec3(5.3,3.1,4.1);
    p.xy+=.135*cmul(cis(6.28*r.w),turn(1))+.046*cmul(cis(6.28*r.z),turn(2));
    float star=pow8(pow8(r.x));
    float b=.008+.05*pow4(h.w)+star*.43;
    vec3 c=mix(av_sky(k),dusk(k),r.y);
    c=mix(c,vec3(.9,.84,1.0),.24+star*.44);
    b*=.50+.50*sq(wave(r.z*TAU,turn(3)));
    if(k==2)b*=1.28;
    if(k==1){p.y+=.35*turn(0).y;b*=.62;}
    if(k==5)b*=.35;
    Dot d=photon(p,c*b,(1.25+1.40*r.x+star*2.2)*(.76+.29*h.w));
    if(r.x>.9988&&r.y>.32)d.spike=.85;
    return d;
}
struct Projected {vec4 pos;vec4 color;float size;};
Projected project_dot(uint id) {
    int k=int(av_canvas.z+.5);
    uint seed=avalanche(id+uint(k)*36283u+1u);
    vec4 h=vec4(hf(seed+1u),hf(seed+2u),hf(seed+3u),hf(seed+4u));
    vec4 r=vec4(hf(seed+5u),hf(seed+6u),hf(seed+7u),hf(seed+8u));
    Dot d;
    if(id%53u==0u)d=dust(id,h,r,k);
    else d=scene_dot(id,h,r);
    if(av_tune.w!=0.&&k<13&&id%53u!=0u)d=strike(d,k,h,r);
    vec2 size=av_canvas.xy;
    float a=size.x/size.y;
    vec3 p=k>=13?vec3(d.p.xy,0.):rx(ry(d.p,av_view.x),av_view.y);
    float scale=mix(av_tune.z,1.0,smoothstep(.57,1.52,a));
    float fit=scale*min(size.y,size.x)*av_view.z;
    float persp=4.45/max(1.6,4.45-p.z);
    vec2 clip=p.xy*persp*fit/size;
    float focus=k==0?.23:(k==8?.14:.06);
    float blur=max(0.0,abs(p.z-focus)-(k==12?.48:.26));
    float aperture=(k==5?1.45:(k==8?3.8:2.62));
    float px=min(5.0,max(.01,fit/1080.0));
    float diameter=d.w*px*persp;
    float radius=aperture*blur*blur*px*persp;
    float w=clamp(sqrt(sq(diameter)+sq(radius)),1.85,70.0);
    float energy=sq(diameter/w)*av_tune.x;
    float depth=clamp(.83+p.z*.49,.24,1.6);
    // Hide dust and the rear half_span of the ring behind a real 3D sphere.
    if(k==2) {
        vec3 eye=vec3(0.,0.,4.45);
        vec3 ray=normalize(p-eye);
        float b=dot(ray,-eye);
        float impact=length(eye+b*ray);
        if(length(p-eye)>b)energy*=smoothstep(.469,.473,impact);
    }
    if(d.spike>0.0){w=clamp(7.0*w,7.0,118.0);energy*=1.1;}
    Projected o;
    o.pos=vec4(clip,0.5-.12*p.z,1.);
    o.color=vec4(max(vec3(.0),d.c)*energy*depth,d.spike);
    o.size=w;return o;
}
vec4 photon_light(vec2 coord,vec4 c) {
    vec2 p=coord*2.0-1.0;
    float rr=dot(p,p);
    float glow=exp2(-6.25*rr)*ss((1.-rr)*3.6);
    if(c.w>0.) {
        vec2 q=abs(p);
        float lens=exp2(-140.*min(q.x,q.y)-6.*max(q.x,q.y));
        glow=exp2(-274.0*rr)+.085*exp2(-19.0*rr)+c.w*.34*lens;
    }
    return vec4(c.xyz*glow,0.);
}

varying vec4 flash;
void vertex(){
    Projected o=project_dot(uint(VERTEX_ID));
    VERTEX=(o.pos.xy*vec2(.5,-.5)+.5)*av_canvas.xy;
    POINT_SIZE=o.size;
    flash=o.color;
}
void fragment(){
    COLOR=vec4(photon_light(POINT_COORD,flash).rgb,1.);
}

// FVPROV1 7282 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI5NTg5ZTkwYzZiY2NlNjFkODUwY2ZiYjQwNDg2OTc1NWI0MmNiMzQ3YTI3ZTZiMGYzYzY4ZGU2NTIzNDZjMTIyIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL3Byb2plY3QuZ2RzaGFkZXJpbmMifSwic2lnbmF0dXJlcyI6W3sia2V5X2lkIjoiMGJmM2ZiOWYzMmRmNGMwMTJjZjllNzIzZmZlY2NmYjJmNDQ1ZmZmMTk4OGU0ODg4OWNjY2MyYjcxMmZlMzVmNCIsInB1YmxpY19rZXlfaGV4IjoiMGNmYmU0NTkxYmY3OGRkMDZiYzU4Mjg0NjMwNjk5MmUzOGMwMzBiYjRhODlhNmI2NWE5MGUyNWY5MmNmMTZkMSIsInNpZ25hdHVyZV9oZXgiOiI3MmExODE4NDg2M2RhOGI1MjcwZDIwMWFjOWYyYTJiNjUxMzM5YWI3NjM0YmE4YjA0Yjg1YjM2ZTc0NjkxNDIyMWEzODMxOTQ1ZWIwNDBlYWU3ZTJhMTg3ZjJiODE2Njc0NWNlMDVmZTZiY2YxNGVhNDhiZThkMGI0OWMxMzIwZSJ9XX1d FVPROV1-END

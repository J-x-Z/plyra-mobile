// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
shader_type canvas_item;
render_mode unshaded, blend_add;
#include "res://shaders/aether/field.gdshaderinc"
// Two schools of luminous silk curl around a shared_tone axis. Each trigram is
// three raised strokes read from inside to outside, ordered by Earlier Heaven.
float trigram(int i){
    if(i==0)return 7.; // Qian
    if(i==1)return 6.; // Xun
    if(i==2)return 2.; // Kan
    if(i==3)return 4.; // Gen
    if(i==4)return 0.; // Kun
    if(i==5)return 1.; // Zhen
    if(i==6)return 5.; // Li
    return 3.;        // Dui
}
Dot scene_dot(uint id,vec4 h,vec4 r) {
    float choice=h.w;
    vec2 a=turn(0),b=turn(1),g=turn(2),fast=turn(4);
    vec3 gold=vec3(1.,.49,.105),moon=vec3(.31,.70,1.),snow=vec3(.94,.89,.71);
    vec3 c=gold,p=vec3(0.);
    float w=1.88,lum=.04,flare=0.;
    float alpha=TAU*h.x;
    float q=spectrum(int(h.y*32.));
    // Three independent unmeasured phase pairs: the bodies, the silk and
    // the pressure wave. Orthogonal excitation alternates between the eyes.
    vec2 shoal=rot(cmul(turn(3),b),-.65);
    if(av_tune.w!=0.)shoal=rot(shoal,(av_tune.w>0.?.68:-.31)*sin(PI*abs(av_tune.w)));
    vec2 jet=cmul(turn(7),turn(5));
    vec2 tide=cmul(turn(6),turn(6));
    vec2 signal=cmul(turn(7),turn(7));
    if(choice<.465){
        float side=h.y<.5?1.:-1.;
        float across=fract(h.y*2.);
        float eyePhase=side>0.?1.:-1.;
        vec2 localWave=tide*eyePhase;
        // Flow each sample continuously along a closed streamline. The inner
        // edge meets its mirror tangentially at the middle of the S.
        float fil=floor(across*66.);
        vec2 current=cmul(cis(alpha+.38*sin(fil*.26)),turn(5));
        float y=sin(1.49*current.y);
        float inner=sqrt(max(0.,abs(y)-y*y));
        float outer=sqrt(max(0.,1.-y*y));
        float left=y<0.?inner:-inner;
        float s=across;
        float scar=pow8(.5+.5*wave(12.*s+4.1*y,jet));
        s+=s*(1.-s)*(.141*wave(y*5.1+s*9.,jet)+.094*wave(8.*y-s*4.,b));
        float x=mix(left,outer,s);
        vec2 v=vec2(x,y);
        float strength=0.;
        float focus=0.;
        float shimmer=.26+.74*pow4(r.y);
        if(choice<.096) {
            // Two whirlpools form around the eyes. Material winds inwards,
            // then releases as an expanding pulse into the opposite colour.
            vec2 az=cmul(cis(alpha),jet);
            float radius=.157+.304*(.5+.5*az.y);
            float fillet=floor(across*14.);
            vec2 curl=cmul(cis(1.85*radius*TAU+fillet*TAU/14.),localWave);
            v=vec2(0.,.5)+curl*(radius+.014*(r.y-.5));
            float threadLight=.5+.5*wave(fillet*.898+radius*13.,tide);
            focus=pow4(threadLight);
            strength=(.017+.112*focus)*(.41+1.03*r.x);
            w=1.59+.66*r.w;
        } else if(choice<.155){
            // Hot silk follows the full S-curve and lifts clear of its surface.
            vec2 ribbon=cmul(cis(alpha),jet*side);
            y=ribbon.y*.9998;
            float rim=sqrt(max(0.,abs(y)-y*y));
            float offset=(.005+.055*sq(r.y))*(1.-pow8(y));
            x=(y<0.?rim:-rim)+offset;
            v=vec2(x,y);
            focus=pow8(ss(.5+.5*wave(3.9*y+side*.94+.48*r.y,signal)));
            strength=(.055+.31*focus)*(.64+.73*h.z);
            if(focus>.91&&r.w>.988){flare=.68;w=3.15;}
        } else if(choice<.18) {
            vec2 path=cmul(cis(alpha),tide);
            float phi=PI*(.5+.49*path.y)-PI*.5;
            v=cis(phi)*(.98+.024*r.x);
            strength=.084+.205*pulse(phi,jet);
        } else if(choice<.208){
            vec2 angle=cmul(cis(alpha),tide);
            v=vec2(0.,.5)+angle*(.144*sqrt(r.w));
        } else {
            float load=.5+.5*wave(74.*s+8.*y+4.4*wave(4.*y+2.*s,jet),jet);
            float glint=pow8(.5+.5*wave(13.*s+13.*y-1.1*load,signal));
            strength=(.016+.115*pow4(load)+.19*glint+.089*scar)*(.19+.93*shimmer);
            strength*=smoothstep(.04,.57,outer-left);
            focus=ss(.94*glint+.55*scar);
            if(r.w>.92){v+=sphere(r.xy).xy*.034;w+=.77;}
        }
        vec2 eyeVec=v-vec2(0.,.5);
        float eye=length(eyeVec);
        float ripple=pow8(ss(.5+.5*wave(19.*eye,localWave)));
        float spring=.5+.5*localWave.y;
        float z=.119+.066*(1.-dot(v,v))+.03*side+.028*wave(14.*eye,localWave);
        z+=.026*wave(9.*v.y+2.4*v.x,b)+.023*focus+.019*(r.z-.5);
        float rippleLum=.128*ripple*(1.-smoothstep(.34,.99,eye));
        vec3 blue=mix(vec3(.032,.103,.66),vec3(.13,.69,1.),.39+focus*.6);
        vec3 warm=mix(vec3(1.,.255,.033),vec3(1.,.783,.34),.35+.6*focus);
        c=mix(side>0.?warm:blue,side>0.?snow:vec3(.57,.88,1.),.28*focus+.28*ripple);
        lum=(strength+rippleLum)*(side>0.?1.:.91);
        float iris=.117+.019*spring;
        if(eye<iris+.028){
            float pupil=eye/iris;
            float rim=exp2(-132.*abs(eye-iris));
            float heat=pow4(ss(1.-pupil));
            float arcLight=pow8(ss(dot(eyeVec/max(.0001,eye),jet)));
            lum=.016+.158*heat+.127*rim+.051*arcLight+.063*spring;
            if(pupil<.86)c=side>0.?vec3(.046,.35,1.):vec3(1.,.46,.046);
            else if(pupil<1.02)c=side>0.?moon:snow;
            else lum*=.29;
            if(eye<.016){lum=.11+.73*spring;w=2.38+2.87*spring;flare=.67;}
            z=.222+.033*sqrt(ss(1.-pupil*pupil))+.016*spring;
        }
        p=vec3(cmul(v*(.419*side),shoal),z);
        w+=.42*pow4(h.w);
    } else if(choice<.68){
        int i=int(floor(h.y*8.));int row=int(floor(h.z*3.));
        float signum=float((int(trigram(i))>>row)&1);
        float x=h.x*2.-1.;
        if(signum<.5)x=sign(x)*(.225+.775*abs(x));
        float az=PI*.5-float(i)*PI*.25;
        float local=fract(h.z*3.)*2.-1.;
        if(r.z>.62)local=sign(local)*(1.-.044*abs(local));
        float y=.564+.066*float(row)+.019*local;
        float bloom=pow4(pulse(az-.17*float(row),turn(5)));
        float z=.02+.047*wave(az,fast)+.048*bloom+.015*float(row);
        z+=r.y>.87?-.057*h.z:.011*(r.w-.5);
        vec2 v=cis(az)*y+cis(az-PI*.5)*(.129*x);
        p=vec3(v,z);
        q=spectrum(3*i+row);
        c=mix(gold,snow,.18+.55*pow4(local)+.44*bloom);
        if(r.y>.87)c=mix(vec3(.13,.08,.031),moon,.14);
        lum=(.036+.067*q+.05*pow4(local)+.233*bloom)*(.24+1.7*r.x);
        if(r.z>.62)lum*=.62;
        w=1.84+.64*r.y;
    } else if(choice<.877) {
        int band=int(h.y*9.);
        float rr=band==0?.45:band==1?.478:band==2?.489:band==3?.744:band==4?.777:band==5?.843:band==6?.862:band==7?.91:.97;
        float z=band<3?.026:band<6?-.048:-.115;
        if(band==4||band==5){
            int tick=int(floor(h.x*128.));
            alpha=TAU*float(tick)/128.;
            rr+=h.z*((tick%8==0)?.049:(tick%2==0?.026:.012));
            if(band==5){alpha+=.01;rr+=.002*sin(24.*alpha);}
        }
        float leader=pulse(alpha,turn(5));
        float spr=pow8(h.z);
        float wander=band>6?.037:.002;
        p=vec3(cis(alpha)*(rr+(r.x-.5)*wander+.005*wave(8.*alpha,b)),z+.017*sin(8.*alpha));
        c=band==0||band==3||band==4||band==7?gold:moon;
        lum=(.031+.115*leader+.038*q)*(.43+.64*r.w);
        if(band==2||band==6)lum*=.31;
        if(band>6)lum*=.24+.71*spr;
        if(r.y>.9991){w=2.45;flare=.88;lum=.64;}
    } else if(choice<.925) {
        // A pair of evenly sampled silk cables follow the nodal orbits.
        uint code=id%10u;
        float lat=code<5u?-1.:1.;
        float strand=float(code%5u);
        float u;
        // Low-discrepancy reindexing keeps circles dense even in battery mode.
        u=fract(float(id/10u)*.037681027)*TAU;
        float az=u+lat*.28;
        float rad=.978+.008*strand+.016*wave(6.*az+.31*strand,b);
        float light=pulse(az,lat<0.?g:b);
        p=vec3(cis(az)*rad,.028*sin(3.*az+.31*strand)-.09);
        p=ry(rx(p,(.53+.031*strand+.073*b.x)*lat),.35+.35*lat+.13*g.y);
        c=lat>0.?mix(gold,snow,.21):mix(vec3(.057,.157,.72),moon,.48);
        lum=(.087+.34*light+.102*q)*(.74+.62*r.y);
        if(strand==2.)lum*=1.71;
        w=1.66;
        if(light>.997&&r.z>.84){flare=.74;lum=.71;w=3.84;}
    } else {
        // Orbital shells pass above and below the talisman.
        float lat=h.y>.5?1.:-1.;
        float fiber=floor(fract(h.y*2.)*23.);
        float off=fiber/22.;
        float az=alpha+.04*sin(3.*alpha+off*3.1);
        float lead=pulse(az,lat>0.?g:b);
        float radius=.878+.165*off+.051*wave(3.*az+off,b);
        p=vec3(cis(az)*radius,.055*sin(3.*az+off*3.1)-.027);
        p=ry(rx(p,(.42+.39*off+.084*b.x)*lat),.34+.42*lat+.13*g.y);
        p+=sphere(r.xy)*(.007+.087*pow8(r.w))*.76;
        c=lat>0.?mix(gold,snow,off):mix(vec3(.04,.102,.65),moon,off);
        lum=(.032+.105*q+.255*lead)*(.14+pow4(r.z)*2.3);
        if(lead>.995&&r.w>.954){flare=.85;lum=.37;w=3.1;}
    }
    if(av_tune.w!=0.&&choice>=.465&&choice<.68){
        float stage=floor(h.y*8.)+.19*floor(h.z*3.);
        float seq=av_tune.w>0.?stage:7.38-stage;
        float flash=(av_tune.w>0.?1.:.51)*pow8(ss(1.-.35*sq(seq+1.3-10.*abs(av_tune.w))));
        p.z+=.145*flash;lum*=1.+3.2*flash;c=mix(c,snow,.56*flash);
    }
    if(choice>=.68&&choice<.877)lum*=2.05;
    p=rx(p,-.49+.062*a.x);p=ry(p,.146+.097*b.x);p=rz(p,.026*g.x);
    p*=.915;
    Dot d=photon(p,c*lum,w);d.spike=flare;return d;
}

#include "res://shaders/aether/project.gdshaderinc"

// FVPROV1 9406 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI2NjA5ODYzZmQ2OTE0ZjBjZThmNWM5NmY1N2Y5MmY1YzU5MzZlZmQ1NmEyNWFjZjI0YjdmOWJhZmQyZWQyNDhmIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL3RhaWppLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiYjM1ZDBiMjI3OTFmNDBlZGI2MzJmNzQwMTI3Y2FkMzFiYzdhZDgyYWVkYjZkNTg3MjU3OGRiZGQ1NzQ4YzkzMmRkNGMwN2UzMmZmMmU3NGY2ZmVjNzFhODEyZmFlMWMyOTIxZGE2YzMyZTAwZjIxZjQ1NDM5MDJkM2RjZWZiMDQifV19XQ== FVPROV1-END

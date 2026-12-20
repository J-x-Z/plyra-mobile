// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
uniform vec4 veil_field[20];
uniform vec4 av_canvas;
uniform vec4 av_view;
uniform vec4 av_tune;
struct Dot { vec3 p; vec3 c; float w; float spike; };
float ss(float x){return clamp(x,0.0,1.0);}
float sq(float x){return x*x;}
float pow4(float x){return sq(sq(x));}
float pow8(float x){return sq(pow4(x));}
vec2 cis(float x){return vec2(cos(x),sin(x));}
vec2 cmul(vec2 a,vec2 b){return vec2(a.x*b.x-a.y*b.y,a.x*b.y+a.y*b.x);}
vec2 rot(vec2 p,float x){return cmul(p,cis(x));}
vec2 turn(int i){vec4 u=veil_field[i/2]; return (i%2)==0?u.xy:u.zw;}
vec2 moment(int i){return turn(8+i);}
vec2 overtone(int i){return turn(32+i);}
float spectrum(int i){int k=i&31;float x=veil_field[8+(k>>2)][k&3];return x/(x+0.036);}
float wave(float a,vec2 q){return dot(vec2(sin(a),-cos(a)),q);}
float pulse(float a,vec2 q){return pow8(ss(dot(q,cis(a))));}
uint avalanche(uint v){v^=v>>16u;v*=0x7feb352du;v^=v>>15u;v*=0x846ca68bu;return v^(v>>16u);}
float hf(uint u){return float(avalanche(u)>>8u)*(1.0/16777216.0);}
float hash1(int i){return hf(uint(i)+857u);}
vec3 sphere(vec2 t){
    float z=2.0*t.x-1.0;return vec3(cis(t.y*TAU)*sqrt(max(0.0,1.0-z*z)),z);
}
float noise1(float x){
    float i=floor(x);float a=fract(x);a*=a*(3.0-2.0*a);
    return mix(hash1(int(i)+21827),hash1(int(i)+21828),a);
}
vec3 rx(vec3 p,float a){p.yz=rot(p.yz,a);return p;}
vec3 ry(vec3 p,float a){p.xz=rot(p.xz,a);return p;}
vec3 rz(vec3 p,float a){p.xy=rot(p.xy,a);return p;}
Dot photon(vec3 p,vec3 c,float w){Dot d;d.p=p;d.c=c;d.w=w;d.spike=0.0;return d;}
vec3 av_sky(int k){
    if(k==0) return vec3(.88,.204,.285);
    if(k==1) return vec3(.085,.37,.94);
    if(k==2) return vec3(.76,.24,.042);
    if(k==3) return vec3(.36,.25,.83);
    if(k==4) return vec3(.16,.19,.96);
    if(k==5) return vec3(.69,.31,.10);
    if(k==6) return vec3(.41,.18,.84);
    if(k==7) return vec3(.19,.38,.91);
    if(k==9)return vec3(.15,.13,.32);
    if(k==10)return vec3(.043,.245,.63);
    if(k==11)return vec3(.84,.09,.14);
    if(k==12)return vec3(.48,.255,.068);
    if(k==13)return vec3(.07,.255,.52);
    return vec3(.43,.25,.87);
}
vec3 dusk(int k){
    if(k==0) return vec3(.182,.066,.32);
    if(k==1) return vec3(.27,.082,.58);
    if(k==2) return vec3(.095,.23,.58);
    if(k==3) return vec3(.68,.215,.15);
    if(k==4) return vec3(.74,.093,.35);
    if(k==5) return vec3(.087,.145,.49);
    if(k==6) return vec3(.09,.32,.66);
    if(k==7) return vec3(.87,.27,.095);
    if(k==9)return vec3(.47,.31,.65);
    if(k==10)return vec3(.1,.18,.62);
    if(k==11)return vec3(.36,.12,.47);
    if(k==12)return vec3(.064,.175,.41);
    if(k==13)return vec3(.245,.125,.18);
    return vec3(.88,.13,.31);
}

// FVPROV1 2738 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIwZTBlMjgxMjViMTU3MTU5NDIxNmUwZTdjYjY2ODNhNzE1MzI0NmUxZDRlOTRjMmRmNjgyZWJmZTA0OGJlYzA4IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL2ZpZWxkLmdkc2hhZGVyaW5jIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiNjllMGFiOGY1MWU3ZTQ1YTMzNTEyOWIyODY5MWQ0NTYxMTU0NWZmZDQ3YWI0NzQwZmRhZGZhNjUwZjAwMWRjOWNlOWU0MjI0NzBlMzM5NTcwMDg5MmU4YTM2MWNlZWE2ZTc5OWIxOTU0YjExOTdiMDdhMWM2YTBmODg3Nzg5MGMifV19XQ== FVPROV1-END

// SPDX-License-Identifier: MIT
// Adapted from J-x-Z/AetherVeil v0.6.0 for Godot 4.8.
// Layered free-edged petals on phyllotactic axes, defined in flower coordinates.
Dot rosace(vec4 h,vec4 r,float code,float solo) {
    float n=floor(27.0*r.z);
    float t=(n+.8)/27.0;
    float o=sqrt(t);
    float a0=n*2.39996323+code*TAU;
    float u=h.y*2.-1.;
    float v=sqrt(h.x);
    float rim=r.w<.20 ? 1.:0.;
    if(rim>.5)v=1.-.034*pow4(h.x);
    float zeta=spectrum(int(n+code*21.));
    float breath=wave(a0*.24,turn(2))*.036+.039*moment(2).x;
    float sep=.93+.07*sin(n*13.146)+breath;
    float tip=v*(1.-.20*pow4(u));
    float fold=smoothstep(.67,1.,tip);
    float a=a0+u*(1.02-.37*t+.14*v)+.68*(1.-t)*v+.21*v;
    float edge=.018*sin(u*7.+n)+.011*sin(u*13.+n*2.13)+.006*sin(u*29.+n*.81);
    float rad=(.018+.97*t)*(.21+.79*pow(tip,1.47))*(1.-.28*u*u);
    rad+=.05*tip+.102*o*fold*(1.+.44*u)+edge*o*v;
    rad+=.032*u*o+.15*o*sin(v*PI)*(.48-u*u);
    float z=mix(-.35,.83-.64*o*o+.076*cos(n*3.41),sin(tip*1.69));
    z+=.08*u+.087*u*u-.16*o*fold+.045*sin(u*4.+a0)*o*v+edge*v-.055*zeta;
    vec3 p=vec3(cis(a)*rad*sep,z+breath*tip);
    float loosen=pow8(pow4(r.y));
    p+=sphere(r.xw)*(.009*h.w+.115*loosen)*(.7+.38*turn(1).y);
    float edgeLight=pow8(tip)+rim*.43;
    float nerve=pow8(.5+.5*cos(76.*u+3.*sin(v*2.+n+.25*u)));
    float speckle=.14+.78*pow4(h.z)+2.0*pow8(pow8(h.z));
    float lightness=(.034+.40*edgeLight+.055*nerve)*speckle;
    lightness*=.53+.92*ss(.48+p.y*.35-p.x*.32+z*.52)+.19*zeta;
    lightness*=.78+.47*pulse(a+u*.58+code*TAU,turn(4));
    float bias=ss(.48+.34*cos(code*22.7)+.37*p.y);
    vec3 petal=mix(vec3(.76,.024,.122),vec3(1.,.211,.26),bias);
    vec3 rimcol=mix(vec3(1.,.163,.255),vec3(1.,.52,.34),bias);
    if(solo>.5){
        petal=mix(vec3(.085,.124,.82),vec3(.49,.12,.85),ss(.46-.5*p.x+o*.22));
        rimcol=mix(vec3(.31,.52,1.),vec3(1.,.25,.42),ss(.42+.54*sin(a0*.45)+.2*p.x));
        lightness*=1.28;
    }
    vec3 c=mix(petal,rimcol,ss(.12+.52*rim+.28*edgeLight));
    c=mix(c,vec3(1.,.84,.79),pow8(pow8(h.z))*.85);
    Dot d=photon(p,c*lightness,(1.98+1.06*h.w+pow8(h.z)*1.4)*mix(.89,1.19,solo));
    if(h.z>.99931&&v>.8)d.spike=.83;
    return d;
}

// FVPROV1 2212 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJhOTc0OWE1YjNkMDdiZjE4M2Q0ODkwOTk4MzhhOTNiZTAwYjJlMzFhMzlmZmQ4MjNkOWM5MjA2MTFkNWYxZDI5IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMCIsImNyZWF0ZWRfYXQiOiIyMDI2LTEyLTIwVDE1OjQ1OjAwWiIsImVkaXRpb24iOiJwdWJsaWMtcHJldmlldyIsImlzc3Vlcl9wb2xpY3kiOm51bGwsImtpbmQiOiJjcmVhdGUiLCJtb2RlIjoic2VsZl9zaWduIiwicGFyZW50X3ZlcnNpb24iOm51bGwsInByZXZpb3VzX3JlY29yZF9zaGEyNTYiOm51bGwsInNjaGVtYSI6ImZpbGV2ZWlsLnByb3ZlbmFuY2Uuc2lnbmF0dXJlLnYyIiwic2VxdWVuY2UiOjAsInRyYW5zZmVyX3RvX2tleV9pZCI6bnVsbCwidmVyc2lvbiI6InByZXZpZXctMjAyNi4xMi4yMCIsIndvcmtfaWQiOiJodHRwczovL2dpdGh1Yi5jb20vSi14LVovcGx5cmEtbW9iaWxlL3Byb3RvdHlwZXMvbW9iaWxlLXNoZWxsL3NoYWRlcnMvYWV0aGVyL3BldGFscy5nZHNoYWRlcmluYyJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjQyYTUwZmYzMjVmOTc0OTQ1NjNhMjU0ZGQzNzcwMGY5ZWIxYTYzYTMwOGIwNTk0ZDk5ZDExYTNiNTI2ZDNkNDYwODBjY2YzZTkwM2EwMWVjZTFiOGQxYTEzYTQwMGY0Njk0YWRhNWYxOWMyMGMxNjliY2UzNWYxMzNkZThlZjBjIn1dfV0= FVPROV1-END

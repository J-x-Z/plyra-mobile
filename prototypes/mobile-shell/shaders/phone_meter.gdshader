// SPDX-License-Identifier: GPL-3.0-only
// A single local pass over the track. No screen reads and no TIME uniform.
shader_type canvas_item;
render_mode unshaded;
uniform vec2 extent = vec2(320.0, 50.0);
uniform vec2 limits = vec2(13.0,307.0);
uniform float value = .5;
uniform float pulse = 0.0;
uniform float head = 1.5;
uniform bool gauge = false;
uniform bool sound = false;
uniform bool night = true;
uniform float density = 1.0;
uniform bool inactive = false;

float envelope(float x) {
    return exp2(-x*x*1.45);
}

void fragment() {
    vec2 p = UV*extent;
    float y = p.y - extent.y*.5;
    float radius = gauge ? extent.y*.5 : 5.8;
    float from = limits.x;
    float to = max(from+.01,limits.y);
    float x = mix(from,to,value);
    float u = clamp((p.x-from)/(to-from),0.0,1.0);
    float d = distance(vec2(p.x,y),vec2(x,0.0));
    float px = max(.32,1.0/density);
    float path = p.x - clamp(p.x,from,x);
    float body = length(vec2(path,y))-radius;
    float rim = 1.0-smoothstep(-.68*px, .68*px,body);
    float travel = (p.x-from)/max(x-from,26.0);
    float glint = envelope((travel-head+.07*y/radius)*4.5);
    float glow = envelope(d/(15.0+pulse*9.0));
    vec3 tide = mix(vec3(.19,.43,.41),vec3(.51,.82,.73),smoothstep(.04,.9,u));
    vec3 ice = vec3(.85,1.,.94);
    float mask;
    vec3 rgb;
    if (gauge) {
        vec2 back = extent-p;
        vec2 q=abs(p-extent*.5)-extent*.5+4.5;
        float edge=4.5-length(max(q,vec2(.0)))-min(max(q.x,q.y),0.);
        mask = smoothstep(-.55*px,.55*px,edge);
        float tip = x-p.x;
        float nonzero = step(.0001,value);
        float filled = smoothstep(-.63*px,.63*px,tip)*nonzero;
        float active = envelope((tip-1.0)/1.46);
        float shine = envelope(tip/(10.0+pulse*14.0));
        float lip = 1.0-smoothstep(.0,px,edge);
        float up = 1.0-UV.y;
        vec3 track = night ? vec3(.128,.141,.148) : vec3(.956,.964,.949);
        vec3 from_color = sound ? vec3(.38,.30,.232) : vec3(.144,.342,.337);
        vec3 to_color = sound ? vec3(.704,.562,.383) : vec3(.287,.625,.566);
        vec3 color = mix(from_color,to_color,.27+.73*smoothstep(0.,1.,travel));
        vec3 ink = mix(track,color,night ? .47+.064*up : .35);
        rgb = mix(track,ink,filled);
        rgb += (night?1.:-1.)*(.04+.058*filled)*(up-.45);
        rgb += filled * glint * (ice*.046+vec3(.025))*(.46+.54*pulse);
        // Ten labelled-value intervals. Four steps per interval when wide,
        // two on a narrow track. A zero has no spurious painted endpoint.
        float count = extent.x<230.?20.:40.;
        float index = floor(u*count+.5);
        float major = 1.-step(.01,mod(index,count*.1));
        float at = round(index*extent.x/count*density)/density+.5*px;
        float line = (1.-smoothstep(.08,1.05,abs(p.x-at)/px));
        float tick = (1.-smoothstep(6.5+major*6.,7.5+major*6.,back.y))*line;
        vec3 grads = night ? mix(vec3(.82,.86,.85),sound?vec3(1.,.91,.80):ice,filled) : vec3(.075,.148,.148);
        rgb = mix(rgb,grads,tick*(.31+.27*major));
        vec3 marker = night ? mix(color,grads,.68) : vec3(.065,.252,.216);
        rgb+=nonzero*shine*color*(.15+.24*pulse);
        rgb=mix(rgb,marker,active*nonzero);
        rgb = mix(rgb,grads,lip*(.063+.055*filled+.1*glint));
        if (inactive) rgb = mix(track,rgb,.43);
    } else {
        float outline = envelope((d-10.1)/1.7);
        float shadow = envelope(max(0.,body)/8.)*.19;
        float core = smoothstep(7.8,9.5,d);
        float band = rim * core;
        float led = glow*(.37+.34*pulse)+outline*.65;
        rgb = mix(tide,ice,clamp(led+glint*.44 + .13*envelope((y+3.5)/1.65),0.,1.));
        mask = max(shadow,band*(.77+glint*.21));
        mask = max(mask,glow*(.27+.17*pulse));
        mask = max(mask,outline*.95)*core;
        if (inactive) mask=0.0;
    }
    COLOR = vec4(clamp(rgb,vec3(0.),vec3(1.)),mask) * COLOR;
}

// FVPROV1 3898 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJmNTM4NjcwZGUxNTMyMzg4ODM3ZDkwODNiY2MyYTQ4OGUyMjIyOWQxY2Y5ZjE0ZjZkY2ZhNzRkNzgxYmE0ZGE5IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL3Bob25lX21ldGVyLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiZjFmNTg4NjcwOWQ1YTQ4Nzg1YjVmOTNjOTA0MzBjNjgzZjdjNTkyYzFiMWVhYjA0YTNlZjJjNWViODVlMjA1OTJiYjEwOGExYmJkMDBiMWY2ODM1MjA1MmNkZmFhMTI5ZTk5Yjg4Y2JiYzI4NDA3MDk4MDQzYzEzNjlmNTM4MGEifV19XQ== FVPROV1-END

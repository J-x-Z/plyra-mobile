// SPDX-License-Identifier: GPL-3.0-only
shader_type canvas_item;
render_mode unshaded;

uniform vec2 extent;
uniform vec2 origin;
uniform float radius;
uniform float energy;
uniform float wave;
uniform vec3 tint : source_color = vec3(.73,.91,.85);

void fragment() {
    vec2 p = UV * extent;
    vec2 half_size = max(extent * .5, vec2(.1));
    float r = min(radius, min(half_size.x,half_size.y));
    vec2 q = abs(p-half_size)-half_size+r;
    float dist = length(max(q,vec2(0.0)))+min(max(q.x,q.y),0.0)-r;
    float edge = 1.0-smoothstep(-1.8,.1,dist);
    vec2 dir = p-origin;
    float m = length(dir)/max(1.0,length(max(origin,extent-origin)));
    float pool = 1.0-smoothstep(.05,.62+wave*.34,m);
    float sweep = 1.0-smoothstep(0.0,.12,abs(m-wave));
    float rim = smoothstep(-max(1.6,r*.07),0.0,dist);
    float shine = .13*pool + .14*sweep*(1.0-wave)+.85*rim*pool;
    COLOR = vec4(mix(tint,vec3(1.0),rim*.55),COLOR.a*edge*energy*shine);
}

// FVPROV1 953 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiI0Yjk0NzNkNjM3YTE0YTRhYTM0Yjg2NGY0OWE3ZWRkNjBjZWUwNGU3MzJlMjUxY2I3YjY4YzE2MzQxZjk5ZDJkIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4xNi4xIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMTZUMTA6MTk6MjFaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjE2LjEiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL3Bob25lX2ZlZWRiYWNrLmdkc2hhZGVyIn0sInNpZ25hdHVyZXMiOlt7ImtleV9pZCI6IjBiZjNmYjlmMzJkZjRjMDEyY2Y5ZTcyM2ZmZWNjZmIyZjQ0NWZmZjE5ODhlNDg4ODljY2NjMmI3MTJmZTM1ZjQiLCJwdWJsaWNfa2V5X2hleCI6IjBjZmJlNDU5MWJmNzhkZDA2YmM1ODI4NDYzMDY5OTJlMzhjMDMwYmI0YTg5YTZiNjVhOTBlMjVmOTJjZjE2ZDEiLCJzaWduYXR1cmVfaGV4IjoiYjFiZDFkNDZhNDI1Y2Q3YzAxODlhZjQzMTA1ZWFjNzA3MzhiMTg5YzBmY2M0ZjBiZDk0ZDc5MGYwZGI3OTUzYTE5ZDc3YmUyZDVjYjFiNGEyNGI0NzQzZjkzNzY2ZDVjYWE3ZGM3NzEwODFhNTI2NGRlN2UwMDBhOTA0N2IxMDMifV19XQ== FVPROV1-END

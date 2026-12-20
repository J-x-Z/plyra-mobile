// SPDX-License-Identifier: GPL-3.0-only
// xy is a pointer relative to the front face, z is optical energy,
// w is a damped pose. Neither the hit body nor the glyph plane moves.
uniform vec4 pointer_light = vec4(0.0);

vec3 pointer_pose(vec3 p) {
    vec2 dir=pointer_light.xy*vec2(1.,-1.);
    float edge=dot(dir,p.xy);
    // Tilt inward under the pointer, lifting the opposite lip slightly.
    // Keep the projected XY footprint within the original stack.
    p.z+=pointer_light.w*(.021-.072*edge);
    p.xy*=1.-pointer_light.w*(.011+.010*edge);
    return p;
}

float pointer_wash(vec2 at,vec2 size_dp) {
    vec2 to_pointer=(at-pointer_light.xy)*size_dp/max(95.,min(size_dp.x,size_dp.y));
    return exp2(-1.65*dot(to_pointer,to_pointer));
}

// FVPROV1 750 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiJkM2E0MmNiMWY1YjdkZjEwNzI3NzFhYzYzMDFhM2ZiZjhlMDRiYTMzNDI4YTYwNDNkY2MwZmZiMzgxYWM4Nzc2IiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL3RpbGVfcG9pbnRlci5nZHNoYWRlcmluYyJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6IjY2Y2NjN2RjMDQyZjQ2OTdlMDUyNjY3NjQyNDAzZjgxZWY4Y2YzZDdkMjM3ZGE5NzNkYWFiMDU3NjJlY2NkMDA3M2YyODE4ZjhmOWRmM2U5NzE4ZjI5NTBhNDAxNTI0ZjA3NDM5MjJkYzMwN2IyMDBkOTkzOTVhZTY5YjBhMDA2In1dfV0= FVPROV1-END

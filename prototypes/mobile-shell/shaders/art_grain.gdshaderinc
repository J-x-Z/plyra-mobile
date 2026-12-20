// SPDX-License-Identifier: GPL-3.0-only
// Fixed artwork grain for Veil and Ink. Sample only on the final sky and its
// glass lenses. The simulation and half-resolution pass remain independent.
uniform sampler2D art_grain : filter_linear, repeat_enable;
// Keep the registration of the ownership plate on the final output.
// Higher strength becomes a visible fixed texture on wide colour washes.
const float PRINT_STRENGTH = .68;

vec3 paper_grain(vec3 light, vec2 uv, float amount) {
    float sample_level = texture(art_grain, uv * 4.0).r - 128.0 / 255.0;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
    vec3 range_color = min(vec3(.026), light * .4);
#else
    vec3 range_color = min(vec3(.0045) + .055 * light, 3.0 * light);
#endif
    return max(vec3(0.),light + (sample_level * amount * PRINT_STRENGTH) * range_color);
}

// FVPROV1 833 W3siYm9keSI6eyJhY3Rvcl9rZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwiYWxnb3JpdGhtIjoiRWQyNTUxOSIsImF1dGhvciI6IkoteC1aIiwiY29udGVudF9zaGEyNTYiOiIwMTdkYWQyNGNiYzMzMmIyNjExYjAzZDUzZWVkNjlmYjY2NzA3MTYxMDYzMzQ4Yzk1ZmFiNDc1ZjAwMTg4NjQyIiwiY29weV9pZCI6InByZXZpZXctMjAyNi4xMi4yMC4yIiwiY3JlYXRlZF9hdCI6IjIwMjYtMTItMjBUMTk6MTI6MzdaIiwiZWRpdGlvbiI6InB1YmxpYy1wcmV2aWV3IiwiaXNzdWVyX3BvbGljeSI6bnVsbCwia2luZCI6ImNyZWF0ZSIsIm1vZGUiOiJzZWxmX3NpZ24iLCJwYXJlbnRfdmVyc2lvbiI6bnVsbCwicHJldmlvdXNfcmVjb3JkX3NoYTI1NiI6bnVsbCwic2NoZW1hIjoiZmlsZXZlaWwucHJvdmVuYW5jZS5zaWduYXR1cmUudjIiLCJzZXF1ZW5jZSI6MCwidHJhbnNmZXJfdG9fa2V5X2lkIjpudWxsLCJ2ZXJzaW9uIjoicHJldmlldy0yMDI2LjEyLjIwLjIiLCJ3b3JrX2lkIjoiaHR0cHM6Ly9naXRodWIuY29tL0oteC1aL3BseXJhLW1vYmlsZS9wcm90b3R5cGVzL21vYmlsZS1zaGVsbC9zaGFkZXJzL2FydF9ncmFpbi5nZHNoYWRlcmluYyJ9LCJzaWduYXR1cmVzIjpbeyJrZXlfaWQiOiIwYmYzZmI5ZjMyZGY0YzAxMmNmOWU3MjNmZmVjY2ZiMmY0NDVmZmYxOTg4ZTQ4ODg5Y2NjYzJiNzEyZmUzNWY0IiwicHVibGljX2tleV9oZXgiOiIwY2ZiZTQ1OTFiZjc4ZGQwNmJjNTgyODQ2MzA2OTkyZTM4YzAzMGJiNGE4OWE2YjY1YTkwZTI1ZjkyY2YxNmQxIiwic2lnbmF0dXJlX2hleCI6ImY3MTRkYWUzMWIxNTA3ZjNiNWM0NjVjYzI5ZDM5YmNlMGIwOGVjODhkZDVhY2Y1ZDlkODZkYzkyZWNlNDY1MjAyYWI3MjdiMDVkNjU3NzhjOWQ4NmQxMDkzMWM0OTdmMDZlYjc5OWVhMGY5NjYxMDYwY2ZjZDQ2OGZhMTA2YjAwIn1dfV0= FVPROV1-END

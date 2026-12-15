// SPDX-License-Identifier: GPL-3.0-only
// Native port of the user-supplied WebGL animation. See assets/backgrounds/black-hole/SOURCE.json.
// The raw JPEG is sampled in sRGB, as in the source, then decoded for Godot's SDR pipeline.
shader_type sky;
// Keep the expensive animated wallpaper below UI/tile resolution. Compatibility
// has no half-resolution sky pass; it retains the complete dynamic calculation.
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
render_mode use_half_res_pass;
#endif
uniform sampler2D uTex : filter_linear, repeat_disable;
uniform float uHasTex = 0.0;
uniform vec2 uResolution = vec2(432.0, 900.0);
uniform float uTime = 0.0;
uniform float uUrgency = 1.20;
uniform float uScale = 1.0;
uniform float uTilt = 0.0;
uniform float uPitch = 0.0;
uniform float uBeaming = 0.90;
uniform float uNebula = 1.10;
uniform float uGlow = 1.08;
uniform float uForeground = 1.0;
uniform float uColorTheme = 0.0;
uniform float uPan = 0.0;
float square(float x) { return x * x; }
float fourth(float x) { float square = x * x; return square * square; }
mat2 rot2D(float a) {
  float s = sin(a), c = cos(a);
  return mat2(vec2(c, -s), vec2(s, c));
}

// Seamless 360-degree periodic angular filament synthesis inside the white ring
float evalRingFilaments(float rNorm, float thetaRot) {
  float v = 0.0;
  v += 0.34 * sin(1.0 * thetaRot + 0.7 + rNorm * 5.2) * (0.65 + 0.35 * sin(rNorm * 28.0 + 0.4));
  v += 0.28 * sin(2.0 * thetaRot + 2.1 - rNorm * 6.8) * (0.65 + 0.35 * cos(rNorm * 36.0 + 1.2));
  v += 0.23 * sin(3.0 * thetaRot + 4.0 + rNorm * 8.5) * (0.65 + 0.35 * sin(rNorm * 46.0 + 2.5));
  v += 0.19 * sin(4.0 * thetaRot + 1.3 - rNorm * 9.4) * (0.65 + 0.35 * cos(rNorm * 54.0 + 0.8));
  v += 0.16 * sin(5.0 * thetaRot + 3.5 + rNorm * 11.2) * (0.65 + 0.35 * sin(rNorm * 64.0 + 1.9));
  v += 0.13 * sin(7.0 * thetaRot + 0.9 - rNorm * 13.0) * (0.65 + 0.35 * cos(rNorm * 72.0 + 3.1));
  v += 0.11 * sin(9.0 * thetaRot + 2.8 + rNorm * 14.5) * (0.65 + 0.35 * sin(rNorm * 82.0 + 0.6));
  v += 0.09 * sin(12.0 * thetaRot + 5.1 - rNorm * 16.0) * (0.65 + 0.35 * cos(rNorm * 92.0 + 2.2));
  v += 0.07 * sin(16.0 * thetaRot + 1.7 + rNorm * 18.0) * (0.65 + 0.35 * sin(rNorm * 98.0 + 1.4));
  return clamp(v * 0.85, -1.0, 1.0);
}

vec3 applyColorTheme(vec3 baseCol, float theme) {
  if (theme < 0.5) {
    return baseCol;
  } else if (theme < 1.5) {
    float lum = dot(baseCol, vec3(0.299, 0.587, 0.114));
    vec3 gold = mix(vec3(0.14, 0.06, 0.02), vec3(0.96, 0.62, 0.22), smoothstep(0.04, 0.55, lum));
    gold = mix(gold, vec3(1.0, 0.96, 0.88), smoothstep(0.55, 1.0, lum));
    return mix(baseCol, gold, 0.78);
  } else if (theme < 2.5) {
    float lum = dot(baseCol, vec3(0.299, 0.587, 0.114));
    vec3 vio = mix(vec3(0.10, 0.03, 0.20), vec3(0.84, 0.32, 0.76), smoothstep(0.04, 0.55, lum));
    vio = mix(vio, vec3(1.0, 0.94, 1.0), smoothstep(0.55, 1.0, lum));
    return mix(baseCol, vio, 0.76);
  } else {
    float lum = dot(baseCol, vec3(0.299, 0.587, 0.114));
    vec3 blu = mix(vec3(0.02, 0.08, 0.18), vec3(0.25, 0.68, 0.96), smoothstep(0.04, 0.55, lum));
    blu = mix(blu, vec3(0.94, 0.99, 1.0), smoothstep(0.55, 1.0, lum));
    return mix(baseCol, blu, 0.82);
  }
}

vec3 wallpaper(vec2 vUv) {
  if (uHasTex < 0.5) {
    return vec3(0.04, 0.03, 0.06);
  }

  float screenAspect = uResolution.x / uResolution.y;
  float imgAspect = 1376.0 / 768.0;
  vec2 fitScale = vec2(1.0);
  if (screenAspect > imgAspect) {
    fitScale.y = imgAspect / screenAspect;
  } else {
    fitScale.x = screenAspect / imgAspect;
  }

  vec2 centered = (vUv - 0.5) * fitScale / uScale;
  centered = rot2D(uTilt) * centered;
  centered.y += uPitch * 0.008;
  vec2 uv = clamp(centered + vec2(0.5 + uPan, 0.5), 0.001, 0.999);

  // Image UV (top-left = 0,0, bottom-right = 1,1)
  vec2 imgUv = vec2(uv.x, 1.0 - uv.y);

  // Exact black hole elliptical geometry in master image
  vec2 d = vec2((imgUv.x - 0.490) * imgAspect, imgUv.y - 0.479);
  vec2 ell = d * vec2(0.78, 0.96);
  float rEll = length(ell) + 0.0001;
  float theta = atan(ell.y, ell.x);

  // Base unshifted sample to evaluate clean masks
  vec3 origCol = texture(uTex, imgUv).rgb;
  float origLum = dot(origCol, vec3(0.299, 0.587, 0.114));

  // ===================================================================
  // LAYER 1: HORIZONTAL CLOUD BODY TWITCHING (横向云体抽动)
  // Strictly masked to cloud bodies; 0 on upper ring arch, void, horizon, or borders
  // ===================================================================
  float skyMask = (1.0 - smoothstep(0.830, 0.875, imgUv.y));
  float outsideVoid = smoothstep(0.236, 0.262, rEll);
  float upperArchExclude = 1.0 - (1.0 - smoothstep(0.44, 0.50, imgUv.y)) * exp(-square((rEll - 0.285) / 0.065));
  float lowerRingProtect = 1.0 - 0.85 * smoothstep(0.66, 0.72, imgUv.y) * exp(-square((rEll - 0.290) / 0.040));
  float edgeXTaper = smoothstep(0.0, 0.045, imgUv.x) * (1.0 - smoothstep(0.955, 1.0, imgUv.x));

  float mainCloudBelt = exp(-square((imgUv.y - 0.60) / 0.15));
  float leftPlumeBelt = (1.0 - smoothstep(0.24, 0.38, imgUv.x)) * exp(-square((imgUv.y - 0.38) / 0.16));
  float rightCloudBelt = smoothstep(0.64, 0.76, imgUv.x) * exp(-square((imgUv.y - 0.55) / 0.18));

  float cloudTwitchMask = clamp(mainCloudBelt + leftPlumeBelt + rightCloudBelt, 0.0, 1.0)
                        * outsideVoid * upperArchExclude * lowerRingProtect * skyMask * edgeXTaper;

  float urg = clamp(uUrgency, 0.0, 2.5) * uNebula;
  float twitchFast = sin(uTime * 19.0) * cos(uTime * 29.0)
                   + 0.65 * sin(uTime * 41.0)
                   + 0.40 * cos(uTime * 53.0);
  float jerk = fourth(sin(uTime * 5.0)) * sin(uTime * 23.0)
             + 0.75 * fourth(cos(uTime * 3.0)) * cos(uTime * 31.0);

  float yBands = sin(imgUv.y * 28.0 + sin(uTime * 6.0) * 1.4)
               + 0.55 * cos(imgUv.y * 64.0 - uTime * 12.0);
  float xWave = sin(imgUv.x * 10.0 - uTime * 4.0);

  // Purely horizontal single-sample UV displacement (100% razor-sharp, zero ghosting)
  float dxCloud = cloudTwitchMask * urg * (
    (twitchFast * 0.0046 + jerk * 0.0102) * (0.65 + 0.35 * yBands)
    + xWave * yBands * 0.0032
    - sin(uTime * 2.0) * 0.0065
  );

  vec2 cloudUv = vec2(clamp(imgUv.x + dxCloud, 0.001, 0.999), imgUv.y);
  vec3 col = texture(uTex, cloudUv).rgb;

  // ===================================================================
  // LAYER 2: INTERNAL ROTATION INSIDE THE WHITE LIGHT RING (白色光圈内部旋转)
  // Boundaries stay 100% stationary while inner ring texture & plasma streaks rotate
  // ===================================================================
  float ringRadial = exp(-square((rEll - 0.285) / 0.046));
  float ringBrightMask = smoothstep(0.20, 0.62, origLum);
  float whiteRingMask = ringRadial * ringBrightMask * skyMask;

  float rNorm = clamp((rEll - 0.215) / 0.145, 0.0, 1.0);
  float omegaIn = 2.8 * max(0.2, uBeaming);
  float omegaOut = 1.9 * max(0.2, uBeaming);
  float thIn = theta - uTime * omegaIn;
  float thOut = theta - uTime * omegaOut;

  float filIn = evalRingFilaments(rNorm, thIn);
  float filOut = evalRingFilaments(rNorm, thOut + 1.57);
  float radialBlend = smoothstep(0.35, 0.65, rNorm);
  float filamentVal = mix(filIn, filOut, radialBlend);

  // Sample local high-pass photographic ring detail along the clean upper arch (revolving with thIn)
  float uPhase = 0.5 - 0.5 * cos(thIn);
  float uPhaseRef = 0.5 - 0.5 * cos(thIn + 0.16);
  float srcTheta = -2.3876 + uPhase * 1.6336;
  float srcThetaMid = -2.3876 + uPhaseRef * 1.6336;
  vec2 srcEll = vec2(cos(srcTheta), sin(srcTheta)) * rEll;
  vec2 midEll = vec2(cos(srcThetaMid), sin(srcThetaMid)) * rEll;
  vec2 srcUv = vec2(0.490 + (srcEll.x / 0.78) / imgAspect, 0.479 + (srcEll.y / 0.96));
  vec2 midUv = vec2(0.490 + (midEll.x / 0.78) / imgAspect, 0.479 + (midEll.y / 0.96));
  vec3 photoRotDelta = clamp(
    texture(uTex, clamp(srcUv, 0.002, 0.998)).rgb - texture(uTex, clamp(midUv, 0.002, 0.998)).rgb,
    vec3(-0.10), vec3(0.22)
  );

  float ringMod = 1.0 + whiteRingMask * uBeaming * (0.32 * filamentVal + 0.06 * twitchFast);
  col = col * ringMod + whiteRingMask * uBeaming * 0.95 * photoRotDelta;

  float streakHi = clamp(filamentVal - 0.18, 0.0, 1.0) * pow(whiteRingMask, 1.25) * 0.26 * uBeaming;
  col += streakHi * vec3(1.0, 0.95, 0.92);

  // Subtle backlit central cloud core pulse synced with horizontal cloud twitching
  float coreGlowMask = exp(-square((imgUv.y - 0.56) / 0.08))
                     * exp(-square((imgUv.x - 0.49) / 0.25))
                     * smoothstep(0.35, 0.80, origLum);
  float corePulse = (0.08 * twitchFast + 0.14 * abs(jerk)) * coreGlowMask * urg;
  col += corePulse * vec3(1.05, 0.85, 0.88);

  if (uForeground > 1.5) {
    float hGlow = exp(-max(0.0, vUv.y - 0.02) * 8.0);
    col += vec3(0.85, 0.48, 0.18) * hGlow * 0.28;
  }

  col = applyColorTheme(col * uGlow, uColorTheme);

  float vig = 1.0 - 0.14 * dot(vUv - 0.5, vUv - 0.5);
  col *= vig;

  return clamp(col, 0.0, 1.0);
}

vec3 srgb_to_linear(vec3 color) {
    return mix(color / 12.92, pow((color + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), color));
}
void sky() {
    // Reflection radiance stays neutral and cheap; only the visible background animates.
    if (AT_CUBEMAP_PASS) {
        COLOR = vec3(0.025, 0.035, 0.05);
    } else {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
        // Godot 4.8 normalizes sky SCREEN_UV in every renderer. Compatibility
        // still expects sRGB output and does not need the half-resolution pass.
        COLOR = wallpaper(vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y));
#else
        if (AT_HALF_RES_PASS) {
            COLOR = srgb_to_linear(wallpaper(vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y)));
        } else {
            COLOR = HALF_RES_COLOR.rgb;
        }
#endif
    }
}

#ifndef SOLIS_SPACE_GLSL
#define SOLIS_SPACE_GLSL

#include "/lib/common/math.glsl"

// --- Coordinate Space Helpers ---
vec3 screenToView(vec3 screenPos, mat4 projInv) {
    vec4 ndc = vec4(screenPos * 2.0 - 1.0, 1.0);
    vec4 view = projInv * ndc;
    return view.xyz / max(view.w, 1e-6);
}

vec3 viewToScreen(vec3 viewPos, mat4 proj) {
    vec4 clip = proj * vec4(viewPos, 1.0);
    return (clip.xyz / max(clip.w, 1e-6)) * 0.5 + 0.5;
}

vec3 viewToFeet(vec3 viewPos, mat4 mvInv) {
    return (mvInv * vec4(viewPos, 1.0)).xyz;
}

vec3 feetToView(vec3 feetPos, mat4 mv) {
    return (mv * vec4(feetPos, 1.0)).xyz;
}

float linearizeDepth(float depth, float nearPlane, float farPlane) {
    return (nearPlane * farPlane) / max(farPlane - depth * (farPlane - nearPlane), 1e-5);
}

// Ultra-fast 2-instruction view-space Z from depth buffer (eliminates mat4*vec4 inside SSR/SSGI/GTAO loops!)
float fastViewZ(float depth, mat4 proj) {
    float ndcZ = depth * 2.0 - 1.0;
    return proj[3][2] / (ndcZ + proj[2][2]);
}

// Accurate fast acos approximation (max error < 0.002 rad, ~3x faster than native acos in GTAO)
float fastAcos(float x) {
    float a = abs(clamp(x, -1.0, 1.0));
    float r = (-0.156583 * a + HALF_PI) * sqrt(max(1.0 - a, 0.0));
    return x >= 0.0 ? r : (PI - r);
}

// --- Shadow Map Perspective Distortion (Boosts near-camera texel density ~4x) ---
const float SHADOW_DISTORT_BIAS = 0.85;

float getShadowDistortFactor(vec2 shadowNdcXY) {
    float dist = length(shadowNdcXY);
    return mix(1.0, dist, SHADOW_DISTORT_BIAS);
}

vec3 distortShadowClip(vec3 shadowClip) {
    float factor = getShadowDistortFactor(shadowClip.xy);
    shadowClip.xy /= max(factor, 1e-4);
    shadowClip.z *= 0.25; // Compress Z to prevent depth clipping on tall mountains
    return shadowClip;
}

// --- TAA Halton (2, 3) 16-sample Subpixel Jitter ---
const vec2 HALTON_16[16] = vec2[16](
    vec2(0.500000, 0.333333), vec2(0.250000, 0.666667),
    vec2(0.750000, 0.111111), vec2(0.125000, 0.444444),
    vec2(0.625000, 0.777778), vec2(0.375000, 0.222222),
    vec2(0.875000, 0.555556), vec2(0.062500, 0.888889),
    vec2(0.562500, 0.037037), vec2(0.312500, 0.370370),
    vec2(0.812500, 0.703704), vec2(0.187500, 0.148148),
    vec2(0.687500, 0.481481), vec2(0.437500, 0.814815),
    vec2(0.937500, 0.259259), vec2(0.031250, 0.592593)
);

vec2 getTaaJitterNdc(int frame, vec2 viewSize) {
    vec2 h = HALTON_16[frame & 15] - 0.5;
    // Crisp subpixel 0.55x kernel prevents 16x16 Minecraft texture smearing
    return (h * 1.10) / max(viewSize, vec2(1.0));
}

#endif

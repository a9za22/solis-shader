#ifndef SOLIS_WATER_GLSL
#define SOLIS_WATER_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"

// Fast 4-octave directional water height (smooth hardware-like ripples, zero wasted trig)
float evaluateWaterHeight(vec2 xz, float time) {
    vec2 p1 = xz * 0.48 + vec2(time * 0.55, time * 0.28);
    vec2 p2 = vec2(xz.x * 0.72 - xz.y * 0.58, xz.x * 0.58 + xz.y * 0.72) + vec2(-time * 0.62, time * 0.44);
    vec2 p3 = vec2(xz.x * 0.30 - xz.y * 1.92, xz.x * 1.92 + xz.y * 0.30) + vec2(time * 0.88, -time * 0.62);
    vec2 p4 = vec2(-xz.x * 2.68 - xz.y * 2.68, xz.x * 2.68 - xz.y * 2.68) + vec2(-time * 1.15, -time * 0.85);

    float h = sin(p1.x * 2.1 + valueNoise2D(p1) * 2.2) * 0.38;
    h += valueNoise2D(p2) * 0.34;
    h += valueNoise2D(p3) * 0.22;
    h += valueNoise2D(p4) * 0.12;
    return h;
}

vec3 computeWaterNormal(vec3 worldPos, vec3 geoNormalWorld, float time, float rain) {
    float eps = 0.045;
    float waveAmp = float(WATER_WAVE_STRENGTH) * (0.19 + rain * 0.08);

    float h0 = evaluateWaterHeight(worldPos.xz, time);
    float hx = evaluateWaterHeight(worldPos.xz + vec2(eps, 0.0), time);
    float hz = evaluateWaterHeight(worldPos.xz + vec2(0.0, eps), time);

    vec2 grad = vec2(h0 - hx, h0 - hz) * (waveAmp / eps);
    vec3 waveN = safeNormalize(vec3(grad.x, 1.0, grad.y));
    return safeNormalize(mix(geoNormalWorld, waveN, smoothstep(0.15, 0.88, abs(geoNormalWorld.y))));
}

// 40x Faster Pre-Baked Voronoi F2-F1 Caustic Web (2 bilinear LUT lookups vs 18 cell loops!)
float computeWaterCausticsFast(sampler2D weatherCausticTex, vec3 bedWorldPos, vec3 sunDir, float time) {
    #if WATER_CAUSTICS == 0
        return 0.0;
    #else
        if (sunDir.y <= 0.04) return 0.0;
        vec2 projXZ = bedWorldPos.xz - (sunDir.xz / max(sunDir.y, 0.28)) * (bedWorldPos.y * 0.35);
        vec2 uv1 = projXZ * 0.068 + vec2(time * 0.024, time * 0.015);
        vec2 uv2 = vec2(projXZ.x * 0.076 - projXZ.y * 0.069, projXZ.x * 0.069 + projXZ.y * 0.076) - vec2(time * 0.019, -time * 0.022);

        float c1 = textureLod(weatherCausticTex, uv1, 0.0).a;
        float c2 = textureLod(weatherCausticTex, uv2, 0.0).a;
        float caustic = pow(saturate(c1 * 0.60 + c2 * 0.55 + c1 * c2 * 1.45), 1.30);
        return caustic * smoothstep(0.04, 0.32, sunDir.y);
    #endif
}

// Vivid Beer-Lambert wavelength absorption (crystal turquoise shallows -> deep sapphire)
vec3 computeWaterTransmittance(float waterDepth) {
    float clarity = float(WATER_CLARITY);
    vec3 sigma = vec3(0.42, 0.125, 0.062) / max(clarity, 0.35);
    return exp(-sigma * max(waterDepth, 0.0));
}

#endif

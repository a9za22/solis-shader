#ifndef SOLIS_WATER_GLSL
#define SOLIS_WATER_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"

// Multi-octave animated water wave height for crisp realistic ripples
float evaluateWaterHeight(vec2 xz, float time) {
    float h = 0.0;
    vec2 p1 = xz * 0.58 + vec2(time * 0.42, time * 0.24);
    vec2 p2 = rot2D(0.72) * xz * 1.18 + vec2(-time * 0.52, time * 0.36);
    vec2 p3 = rot2D(1.54) * xz * 2.45 + vec2(time * 0.68, -time * 0.55);

    h += valueNoise2D(p1) * 0.50;
    h += valueNoise2D(p2) * 0.30;
    h += valueNoise2D(p3) * 0.20;
    return h;
}

// Compute perturbed water surface normal in world space
vec3 computeWaterNormal(vec3 worldPos, vec3 geoNormalWorld, float time, float rain) {
    float eps = 0.06;
    float waveAmp = float(WATER_WAVE_STRENGTH) * (0.14 + rain * 0.06);

    float h0 = evaluateWaterHeight(worldPos.xz, time);
    float hx = evaluateWaterHeight(worldPos.xz + vec2(eps, 0.0), time);
    float hz = evaluateWaterHeight(worldPos.xz + vec2(0.0, eps), time);

    vec2 grad = vec2(h0 - hx, h0 - hz) * (waveAmp / eps);
    vec3 waveN = safeNormalize(vec3(grad.x, 1.0, grad.y));

    // Preserve flow direction on waterfalls / sloped streams
    return safeNormalize(mix(geoNormalWorld, waveN, smoothstep(0.2, 0.9, geoNormalWorld.y)));
}

// Animated sunlit underwater Voronoi caustics pattern
float computeWaterCaustics(vec3 bedWorldPos, vec3 sunDir, float time) {
    #if WATER_CAUSTICS == 0
        return 0.0;
    #else
        if (sunDir.y <= 0.05) return 0.0;
        // Project riverbed along sunlight ray onto water plane
        vec2 projXZ = bedWorldPos.xz - (sunDir.xz / max(sunDir.y, 0.25)) * bedWorldPos.y * 0.15;
        float w1 = worley2D(projXZ * 0.95 + vec2(time * 0.32, time * 0.18));
        float w2 = worley2D(rot2D(0.65) * projXZ * 1.35 - vec2(time * 0.26, -time * 0.22));
        float c = pow(saturate(min(w1, w2) * 1.25), 3.6);
        return c * smoothstep(0.05, 0.35, sunDir.y);
    #endif
}

// Beer-Lambert depth absorption for clear turquoise rivers & rich deep oceans
vec3 computeWaterTransmittance(float waterDepth) {
    float clarity = float(WATER_CLARITY);
    // Tuned for Style D (crystal turquoise shallows -> deep sapphire)
    vec3 sigma = vec3(0.32, 0.105, 0.068) / max(clarity, 0.35);
    return exp(-sigma * max(waterDepth, 0.0));
}

#endif

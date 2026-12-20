#ifndef SOLIS_WATER_GLSL
#define SOLIS_WATER_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"

// Rich 5-octave directional Gerstner-FBM water height for lifelike ripples & sun glints
float evaluateWaterHeight(vec2 xz, float time) {
    float h = 0.0;

    // Swell 1 & 2 (broad gentle waves)
    vec2 p1 = xz * 0.48 + vec2(time * 0.55, time * 0.28);
    vec2 p2 = rot2D(0.68) * xz * 0.92 + vec2(-time * 0.62, time * 0.44);

    // Medium cross-ripples
    vec2 p3 = rot2D(1.42) * xz * 1.95 + vec2(time * 0.88, -time * 0.62);
    vec2 p4 = rot2D(2.35) * xz * 3.80 + vec2(-time * 1.15, -time * 0.85);

    // Fine capillary wind sparkle
    vec2 p5 = rot2D(0.32) * xz * 7.20 + vec2(time * 1.55, time * 1.10);

    h += sin(p1.x * 2.1 + valueNoise2D(p1) * 2.4) * 0.36;
    h += valueNoise2D(p2) * 0.34;
    h += valueNoise2D(p3) * 0.22;
    h += valueNoise2D(p4) * 0.13;
    h += valueNoise2D(p5) * 0.06;
    return h;
}

// Compute crisp perturbed water surface normal in world space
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

// Sharp Luminous Voronoi (F2 - F1) Caustic Filament Web (Photon/Bliss style)
float computeWaterCaustics(vec3 bedWorldPos, vec3 sunDir, float time) {
    #if WATER_CAUSTICS == 0
        return 0.0;
    #else
        if (sunDir.y <= 0.04) return 0.0;
        // Project riverbed point along refracted sunlight vector up to water surface
        vec2 projXZ = bedWorldPos.xz - (sunDir.xz / max(sunDir.y, 0.28)) * (bedWorldPos.y * 0.35);

        vec2 f12a = worleyF1F2(projXZ * 0.82 + vec2(time * 0.28, time * 0.17));
        vec2 f12b = worleyF1F2(rot2D(0.74) * projXZ * 1.24 - vec2(time * 0.22, -time * 0.25));

        // Crisp bright ridge lines where cell borders meet (F2 - F1 -> 0)
        float edgeA = exp(-(f12a.y - f12a.x) * 8.5);
        float edgeB = exp(-(f12b.y - f12b.x) * 8.5);
        float caustic = pow(saturate(edgeA * 0.65 + edgeB * 0.55 + edgeA * edgeB * 1.4), 1.35);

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

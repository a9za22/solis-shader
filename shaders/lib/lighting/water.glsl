#ifndef SOLIS_WATER_GLSL
#define SOLIS_WATER_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"

// Fast 4-octave directional water height with distance-attenuated high frequencies (silky horizon!)
float evaluateWaterHeight(vec2 xz, float time, float highFade) {
    vec2 p1 = xz * 0.44 + vec2(time * 0.50, time * 0.26);
    vec2 p2 = vec2(xz.x * 0.68 - xz.y * 0.54, xz.x * 0.54 + xz.y * 0.68) + vec2(-time * 0.58, time * 0.40);
    float h = sin(p1.x * 2.0 + valueNoise2D(p1) * 2.0) * 0.42;
    h += valueNoise2D(p2) * 0.36;
    if (highFade > 0.02) {
        vec2 p3 = vec2(xz.x * 0.28 - xz.y * 1.72, xz.x * 1.72 + xz.y * 0.28) + vec2(time * 0.80, -time * 0.56);
        vec2 p4 = vec2(-xz.x * 2.35 - xz.y * 2.35, xz.x * 2.35 - xz.y * 2.35) + vec2(-time * 1.05, -time * 0.78);
        h += (valueNoise2D(p3) * 0.20 + valueNoise2D(p4) * 0.10) * highFade;
    }
    return h;
}

vec3 computeWaterNormal(vec3 worldPos, vec3 geoNormalWorld, float time, float rain, float camDist) {
    float highFade = exp(-camDist * 0.024);
    float eps = 0.055 + camDist * 0.0025;
    float waveAmp = float(WATER_WAVE_STRENGTH) * (0.085 + rain * 0.035) * mix(0.45, 1.0, exp(-camDist * 0.012));

    float h0 = evaluateWaterHeight(worldPos.xz, time, highFade);
    float hx = evaluateWaterHeight(worldPos.xz + vec2(eps, 0.0), time, highFade);
    float hz = evaluateWaterHeight(worldPos.xz + vec2(0.0, eps), time, highFade);

    vec2 grad = vec2(h0 - hx, h0 - hz) * (waveAmp / eps);
    #if SOLIS_RADIANCE > 0
        // Two short gravity-capillary trains ride on the four original bands.
        // Their world-space slopes modulate reflection without moving shore vertices.
        vec2 p = worldPos.xz;
        vec2 phase = vec2(dot(p,vec2(7.9,4.8)),dot(p,vec2(-5.6,12.3)));
        phase += vec2(3.7,-4.75)*time + vec2(4.2,-3.3)*h0;
        vec2 slope = cos(phase) * vec2(0.013,0.010);
        grad += (vec2(0.85,0.52)*slope.x + vec2(-0.41,0.91)*slope.y)
              * (float(WATER_WAVE_STRENGTH) * exp(-camDist*0.021));
    #endif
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
    vec3 sigma = vec3(0.44, 0.165, 0.095) / max(clarity, 0.35);
    return exp(-sigma * max(waterDepth, 0.0));
}

#endif

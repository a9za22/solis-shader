#ifndef SOLIS_WAVING_GLSL
#define SOLIS_WAVING_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/materials/block_ids.glsl"

// World-space procedural wind displacement for grass, flowers, crops, and tree leaves
vec3 computeWavingOffset(vec3 worldPos, vec2 texCoord, vec2 midTexCoord, int matId, float time, float rain) {
    #if WAVING_FOLIAGE == 0
        return vec3(0.0);
    #else
        float windSpeed = 1.0 + rain * 1.15;
        float windAmp   = 1.0 + rain * 0.85;
        float t = time * 1.85 * windSpeed;

        if (matId == MAT_GRASS_PLANT) {
            // Only wave the top half of plants so stems stay anchored in soil
            float isTop = texCoord.y < midTexCoord.y ? 1.0 : 0.0;
            float phase = worldPos.x * 1.35 + worldPos.z * 1.15 + worldPos.y * 0.7;
            float gust  = sin(t * 0.55 + worldPos.x * 0.25 + worldPos.z * 0.20) * 0.5 + 0.5;
            float dx = (sin(t + phase) * 0.065 + sin(t * 2.1 + phase * 1.7) * 0.02) * (0.6 + 0.7 * gust);
            float dz = (cos(t * 0.9 + phase * 1.1) * 0.045) * (0.6 + 0.7 * gust);
            return vec3(dx, 0.0, dz) * (isTop * windAmp);
        }

        if (matId == MAT_LEAVES) {
            float phase = worldPos.x * 0.9 + worldPos.y * 1.2 + worldPos.z * 0.85;
            float dx = sin(t * 0.85 + phase) * 0.032 + cos(t * 1.7 + phase * 1.4) * 0.012;
            float dy = sin(t * 1.15 + phase * 0.8) * 0.016;
            float dz = cos(t * 0.80 + phase * 1.1) * 0.032;
            return vec3(dx, dy, dz) * windAmp;
        }

        return vec3(0.0);
    #endif
}

#endif

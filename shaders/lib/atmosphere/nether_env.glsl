#ifndef SOLIS_NETHER_ENV_GLSL
#define SOLIS_NETHER_ENV_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"

// Rich biome-adaptive volcanic atmosphere color derived cleanly from Minecraft's interpolated fogColor
vec3 getNetherAtmosphereColor(vec3 vanillaFogColor) {
    #if NETHER_BIOME_ADAPT == 0
        return vec3(0.42, 0.11, 0.05);
    #else
        vec3 lin = srgbToLinear(max(vanillaFogColor, vec3(0.012)));
        float luma = max(luminance(lin), 0.015);
        vec3 chroma = lin / luma;
        vec3 adapted = mix(vec3(0.46, 0.12, 0.045), chroma * 0.28, 0.90);
        return clamp(adapted, vec3(0.032, 0.024, 0.026), vec3(0.62, 0.46, 0.48));
    #endif
}

// High-contrast sculpted Nether lighting: fiery lava under-bounce + directional volcanic rim
vec3 getNetherAmbientLighting(vec3 normalWorld, vec3 vanillaFogColor) {
    vec3 env = getNetherAtmosphereColor(vanillaFogColor);
    vec3 lavaBounce = vec3(1.18, 0.30, 0.05) * (0.36 * float(NETHER_LAVA_GLOW));
    vec3 ceilingAmb = env * 0.95 + vec3(0.035, 0.022, 0.024);

    float downFacing = pow(saturate(-normalWorld.y * 0.5 + 0.5), 1.35);
    float upFacing   = saturate(normalWorld.y * 0.5 + 0.5);
    float keyDir     = saturate(dot(normalWorld, safeNormalize(vec3(0.45, 0.68, 0.57))) * 0.5 + 0.5);
    float rimDir     = saturate(dot(normalWorld, safeNormalize(vec3(-0.62, -0.35, -0.70))));

    vec3 base = mix(ceilingAmb, lavaBounce, downFacing * 0.72) * (0.42 + 0.72 * keyDir);
    vec3 rim  = (env * 0.65 + vec3(0.35, 0.09, 0.02)) * (rimDir * 0.32);
    return base + rim + env * (0.28 * upFacing);
}

// Smooth silky volcanic smoke dome using pre-baked Perlin FBM weatherTex (colortex11)
vec3 evaluateNetherSky(sampler2D smoothNoiseTex, vec3 rayDir, vec3 vanillaFogColor, float time) {
    vec3 rd = safeNormalize(rayDir);
    vec3 env = getNetherAtmosphereColor(vanillaFogColor);

    float horizGlow = exp(-abs(rd.y + 0.05) * 4.2);
    float grad = smoothstep(-0.35, 0.75, rd.y);
    vec3 deepCeiling = env * 0.22 + vec3(0.015, 0.005, 0.006);
    vec3 moltenBand  = env * 1.15 + vec3(0.45, 0.09, 0.015) * float(NETHER_LAVA_GLOW);

    // Seamless 3D triplanar volcanic ash clouds (2 octaves, zero atan seam, zero polar pinch!)
    vec3 tw = pow(abs(rd), vec3(4.0));
    tw /= max(tw.x + tw.y + tw.z, 1e-5);
    vec2 d1 = vec2(0.0, -time * 0.012);
    vec2 d2 = vec2(0.37, -time * 0.022);
    float s1 = textureLod(smoothNoiseTex, rd.yz * 0.65 + d1, 0.0).r * tw.x
             + textureLod(smoothNoiseTex, rd.zx * 0.65 + d1.yx + vec2(0.19, 0.31), 0.0).r * tw.y
             + textureLod(smoothNoiseTex, rd.xy * 0.65 + d1 + vec2(0.53, 0.71), 0.0).r * tw.z;
    float s2 = textureLod(smoothNoiseTex, rd.yz * 1.35 + d2, 0.0).g * tw.x
             + textureLod(smoothNoiseTex, rd.zx * 1.35 + d2.yx + vec2(0.41, 0.17), 0.0).g * tw.y
             + textureLod(smoothNoiseTex, rd.xy * 1.35 + d2 + vec2(0.29, 0.61), 0.0).g * tw.z;
    float smoke = smoothstep(0.28, 0.78, s1 * 0.65 + s2 * 0.35);

    vec3 bg = mix(moltenBand * 0.75, deepCeiling, grad);
    bg += moltenBand * (horizGlow * (0.35 + 0.55 * smoke));
    bg *= (0.65 + 0.55 * smoke);
    return max(bg, vec3(0.0));
}

// Clear foreground (0..14m crisp) + atmospheric volcanic distance haze
vec3 applyNetherFog(vec3 sceneColor, vec3 feetPos, vec3 rayDir, vec3 vanillaFogColor, float farPlane, float time) {
    float dist = length(feetPos);
    vec3 env = getNetherAtmosphereColor(vanillaFogColor);

    float fogScale = float(FOG_DENSITY);
    float effDist = max(dist - 14.0, 0.0);
    float expFog = 1.0 - exp(-effDist * 0.0105 * fogScale);
    float borderFog = smoothstep(farPlane * 0.58, farPlane * 0.96, dist);
    float fogFactor = saturate(max(expFog * 0.86, borderFog));

    vec3 lavaGlow = vec3(0.24, 0.052, 0.010) * float(NETHER_LAVA_GLOW);
    vec3 fogTint = mix(env * 1.40 + lavaGlow, env * 0.68, smoothstep(-0.22, 0.58, rayDir.y));
    return mix(sceneColor, fogTint, fogFactor);
}

// True 3D World-Space DDA Floating Embers (world-locked, depth-occluded, ZERO camera-follow!)
vec3 evaluateNetherEmbers(vec3 cameraPos, vec3 rayDir, float maxDist, float time) {
    #if NETHER_HEAT_HAZE == 0
        return vec3(0.0);
    #else
        if (maxDist <= 2.2) return vec3(0.0);

        const float CELL_SIZE = 4.0;
        const float MAX_RANGE = 38.0;
        float clampedMax = min(maxDist - 0.35, MAX_RANGE);
        float maxTCells = clampedMax / CELL_SIZE;

        vec3 rd = safeNormalize(rayDir);
        // Split cell + local offset so precision stays exact far from (0,0,0) and at negative coords
        vec3 windOffset = vec3(0.0, -time * 0.65, 0.0);
        vec3 shiftedCam = (cameraPos + windOffset) / CELL_SIZE;
        vec3 baseCell = floor(shiftedCam);
        vec3 localOrigin = shiftedCam - baseCell;

        vec3 stepDir = sign(rd);
        vec3 invRd = 1.0 / max(abs(rd), vec3(1e-5));
        vec3 nextBoundary = vec3(
            stepDir.x > 0.0 ? (1.0 - localOrigin.x) : localOrigin.x,
            stepDir.y > 0.0 ? (1.0 - localOrigin.y) : localOrigin.y,
            stepDir.z > 0.0 ? (1.0 - localOrigin.z) : localOrigin.z
        );
        vec3 tMax = nextBoundary * invRd;
        vec3 tDelta = invRd;
        vec3 cellOffset = vec3(0.0);

        vec3 emberSum = vec3(0.0);
        float glowMul = float(NETHER_LAVA_GLOW);

        for (int i = 0; i < 16; i++) {
            vec3 hashCell = mod(baseCell + cellOffset, 512.0);
            vec3 rnd = hash33(hashCell);
            if (rnd.x > 0.62) {
                vec3 swirl = vec3(
                    sin(time * (0.55 + rnd.y * 0.7) + rnd.z * TAU) * 0.08,
                    cos(time * (0.45 + rnd.z * 0.5) + rnd.x * TAU) * 0.04,
                    cos(time * (0.50 + rnd.x * 0.6) + rnd.y * TAU) * 0.08
                );
                // Keep ember center well inside cell so glow halo never clips across cell walls
                vec3 localCenter = clamp(vec3(0.22) + rnd * 0.56 + swirl, vec3(0.14), vec3(0.86));
                vec3 toEmber = (cellOffset + localCenter - localOrigin) * CELL_SIZE;
                float projT = dot(toEmber, rd);

                if (projT > 2.2 && projT < clampedMax) {
                    float perpDist = length(toEmber - rd * projT);
                    float radius = (0.024 + 0.020 * rnd.y) * (1.0 + projT * 0.028);
                    float core = exp(-pow2(perpDist / radius) * 2.8);
                    if (core > 0.004) {
                        float flicker = 0.68 + 0.32 * sin(time * (3.2 + rnd.z * 5.0) + rnd.y * TAU);
                        float fade = smoothstep(2.2, 5.5, projT) * (1.0 - smoothstep(24.0, MAX_RANGE, projT));
                        vec3 emberCol = mix(vec3(1.0, 0.34, 0.05), vec3(1.0, 0.86, 0.36), rnd.y) * glowMul;
                        emberSum += emberCol * (core * flicker * fade * 2.6);
                    }
                }
            }

            float tNext = min(tMax.x, min(tMax.y, tMax.z));
            if (tNext >= maxTCells) break;

            if (tMax.x <= tMax.y && tMax.x <= tMax.z) {
                tMax.x += tDelta.x;
                cellOffset.x += stepDir.x;
            } else if (tMax.y <= tMax.z) {
                tMax.y += tDelta.y;
                cellOffset.y += stepDir.y;
            } else {
                tMax.z += tDelta.z;
                cellOffset.z += stepDir.z;
            }
        }

        return emberSum;
    #endif
}

#endif

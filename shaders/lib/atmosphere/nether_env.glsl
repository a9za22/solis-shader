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

    // Smooth billowing volcanic ash clouds (2 hardware Perlin FBM taps, zero grain!)
    vec2 uv1 = vec2(atan(rd.z, rd.x) * (0.5 * INV_PI) * 2.0, rd.y * 0.75 - time * 0.012);
    vec2 uv2 = uv1 * 2.2 + vec2(0.37, -time * 0.022);
    float s1 = textureLod(smoothNoiseTex, uv1, 0.0).r;
    float s2 = textureLod(smoothNoiseTex, uv2, 0.0).g;
    float smoke = smoothstep(0.28, 0.78, s1 * 0.65 + s2 * 0.35);

    vec3 bg = mix(moltenBand * 0.75, deepCeiling, grad);
    bg += moltenBand * (horizGlow * (0.35 + 0.55 * smoke));
    bg *= (0.65 + 0.55 * smoke);
    return max(bg, vec3(0.0));
}

// Clear foreground (0..14m crisp) + atmospheric volcanic distance haze + floating glowing embers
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
    vec3 res = mix(sceneColor, fogTint, fogFactor);

    #if NETHER_HEAT_HAZE == 1
        if (dist > 8.0) {
            vec3 emberCoord = rayDir * 26.0 + vec3(sin(time * 0.35) * 0.4, -time * 1.45, cos(time * 0.30) * 0.4);
            vec3 cell = floor(emberCoord);
            vec3 local = fract(emberCoord) - 0.5;
            vec3 rnd = hash33(cell);
            if (rnd.x > 0.958) {
                float d = length(local - (rnd - 0.5) * 0.52);
                float spark = smoothstep(0.15, 0.02, d) * smoothstep(8.0, 28.0, dist);
                vec3 emberCol = mix(vec3(1.0, 0.36, 0.06), vec3(1.0, 0.84, 0.34), rnd.y) * float(NETHER_LAVA_GLOW);
                res += emberCol * (spark * 1.95);
            }
        }
    #endif

    return res;
}

#endif

#ifndef SOLIS_NETHER_ENV_GLSL
#define SOLIS_NETHER_ENV_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"

// Derive rich biome-adaptive volcanic fog tint from Minecraft's interpolated fogColor
vec3 getNetherAtmosphereColor(vec3 vanillaFogColor) {
    #if NETHER_BIOME_ADAPT == 0
        return vec3(0.42, 0.11, 0.05);
    #else
        vec3 lin = srgbToLinear(max(vanillaFogColor, vec3(0.015)));
        float luma = max(luminance(lin), 0.015);
        vec3 chroma = lin / luma;
        // Preserve distinct Crimson / Warped / Soul Sand / Basalt / Wastes hues with cinematic balance
        vec3 adapted = mix(vec3(0.45, 0.12, 0.05), chroma * 0.24, 0.85);
        // Clamp extremes so no biome ever blows out or goes pitch black
        return clamp(adapted, vec3(0.035, 0.025, 0.025), vec3(0.58, 0.42, 0.44));
    #endif
}

// Sculpted Nether ambient lighting (warm lava under-bounce + cool/biome ceiling scatter)
vec3 getNetherAmbientLighting(vec3 normalWorld, vec3 vanillaFogColor) {
    vec3 env = getNetherAtmosphereColor(vanillaFogColor);
    vec3 lavaUpBounce = vec3(0.95, 0.28, 0.06) * (0.28 * float(NETHER_LAVA_GLOW));
    vec3 ceilingTint  = env * 1.15 + vec3(0.04, 0.025, 0.025);

    float downFacing = saturate(-normalWorld.y * 0.5 + 0.5);
    float upFacing   = saturate( normalWorld.y * 0.5 + 0.5);
    // Subtle directional rim so basalt pillars and fortress walls stay sculpted
    float keyDir     = saturate(dot(normalWorld, safeNormalize(vec3(0.4, 0.75, 0.52))) * 0.5 + 0.5);

    return mix(ceilingTint, lavaUpBounce, downFacing * 0.65) * (0.55 + 0.55 * keyDir) + env * (0.35 * upFacing);
}

// Nether background dome + rising volumetric ember/ash atmosphere
vec3 evaluateNetherSky(vec3 rayDir, vec3 vanillaFogColor, float time) {
    vec3 env = getNetherAtmosphereColor(vanillaFogColor);
    float grad = smoothstep(-0.35, 0.65, rayDir.y);
    vec3 bg = mix(env * 1.35 + vec3(0.18, 0.04, 0.01), env * 0.48, grad);

    // Subtle glowing drifting volcanic ash clouds
    float swirl = fbm3D(rayDir * 3.5 + vec3(0.0, -time * 0.06, time * 0.02), 3);
    bg *= (0.78 + 0.44 * swirl);
    return max(bg, vec3(0.0));
}

// Nether distance fog + optional subtle rising embers
vec3 applyNetherFog(vec3 sceneColor, vec3 feetPos, vec3 rayDir, vec3 vanillaFogColor, float farPlane, float time) {
    float dist = length(feetPos);
    vec3 env = getNetherAtmosphereColor(vanillaFogColor);

    float fogScale = float(FOG_DENSITY);
    float expFog = 1.0 - exp(-dist * 0.0125 * fogScale);
    float borderFog = smoothstep(farPlane * 0.55, farPlane * 0.96, dist);
    float fogFactor = saturate(max(expFog * 0.90, borderFog));

    // Warm lower-horizon lava glow tint in the fog
    vec3 fogTint = mix(env * 1.45 + vec3(0.14, 0.035, 0.008) * float(NETHER_LAVA_GLOW), env * 0.75, smoothstep(-0.2, 0.55, rayDir.y));
    vec3 res = mix(sceneColor, fogTint, fogFactor);

    #if NETHER_HEAT_HAZE == 1
        // Floating glowing volcanic embers visible across mid-to-far cavern air
        if (dist > 6.0) {
            vec3 emberCoord = rayDir * 28.0 + vec3(sin(time * 0.4) * 0.5, -time * 1.35, cos(time * 0.35) * 0.5);
            vec3 cell = floor(emberCoord);
            vec3 local = fract(emberCoord) - 0.5;
            vec3 rnd = hash33(cell);
            if (rnd.x > 0.955) {
                float d = length(local - (rnd - 0.5) * 0.55);
                float spark = smoothstep(0.16, 0.02, d) * smoothstep(6.0, 26.0, dist);
                vec3 emberCol = mix(vec3(1.0, 0.38, 0.08), vec3(1.0, 0.82, 0.32), rnd.y) * float(NETHER_LAVA_GLOW);
                res += emberCol * (spark * 1.65);
            }
        }
    #endif

    return res;
}

#endif

#ifndef SOLIS_FOG_GLSL
#define SOLIS_FOG_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"
#include "/lib/lighting/water.glsl"

// Volumetric sunlight. Project the ray origin and step before marching.
#if SOLIS_RADIANCE == 2 && COLORED_SHADOWS == 1
    uniform sampler2D shadowcolor0;
    uniform sampler2D shadowtex1;
#endif
vec3 computeVolumetricGodrays(
    sampler2D shadowTex0,
    vec3 feetPos,
    vec3 sunDir,
    vec3 moonDir,
    mat4 shadowMV,
    mat4 shadowProj,
    float rain,
    vec2 pixelPos,
    int frame
) {
    #if VOLUMETRIC_FOG == 0
        return vec3(0.0);
    #else
        float rayLen = length(feetPos);
        float maxDist = min(rayLen, min(shadowDistance * 0.92, 145.0));
        if (maxDist < 2.0) return vec3(0.0);

        vec3 rayDir = feetPos / max(rayLen, 1e-5);
        vec3 lightDir = (sunDir.y >= 0.0) ? sunDir : moonDir;
        float flipFade = smoothstep(0.0, 0.055, abs(sunDir.y));
        vec3 lightCol = ((sunDir.y >= 0.0) ? getSunIrradiance(sunDir, rain) : getMoonIrradiance(moonDir, rain)) * flipFade;
        if (luminance(lightCol) < 0.005) return vec3(0.0);

        float cosTheta = dot(rayDir, lightDir);
        float phase = phaseHG(cosTheta, 0.78) * 0.82 + phaseHG(cosTheta, 0.25) * 0.18;

        int steps = (VOLUMETRIC_FOG == 2) ? 12 : 7;
        float dt = maxDist / float(steps);
        float jitter = temporalIGN(pixelPos, frame);

        // Pre-transform ray origin and per-step delta into shadow clip space ONCE outside loop!
        vec3 startFeet = rayDir * (jitter * dt);
        vec3 stepFeet  = rayDir * dt;
        vec3 sClip     = (shadowProj * (shadowMV * vec4(startFeet, 1.0))).xyz;
        vec3 sClipStep = (shadowProj * vec4(mat3(shadowMV) * stepFeet, 0.0)).xyz;

        float twilightBoost = 1.0 + exp(-pow2((sunDir.y - 0.08) * 6.0)) * 2.2;
        float density = (0.0018 + rain * 0.0032) * float(GODRAY_STRENGTH) * twilightBoost;

        float curY = startFeet.y;
        float stepY = stepFeet.y;
        vec3 accum = vec3(0.0);

        const int GROUP_A = 2;
        for (int j = 0; j < steps; j += GROUP_A) {
            vec3 coords[GROUP_A];
            float samples[GROUP_A];
            for (int lane=0; lane < GROUP_A; ++lane) {
                if (j+lane>=steps) break;
                coords[lane] = distortShadowClip(sClip) * .5 + .5;
                samples[lane] = textureLod(shadowTex0,coords[lane].xy,0.0).r;
                sClip += sClipStep;
            }
            for (int lane=0; lane < GROUP_A; ++lane) {
                if (j+lane>=steps) break;
                vec3 sUV = coords[lane];
                bool outside = sUV.x <= 0.002 || sUV.x >= 0.998 || sUV.y <= 0.002 || sUV.y >= 0.998 || sUV.z >= 0.999;
                float refZ = sUV.z - 0.0005;
                float front = samples[lane];
                vec3 vis = vec3(outside || refZ <= front ? 1.0 : 0.0);
                #if SOLIS_RADIANCE == 2 && COLORED_SHADOWS == 1
                    if (!outside && front < refZ && textureLod(shadowtex1,sUV.xy,0.0).r >= refZ) {
                        vec4 pane = textureLod(shadowcolor0,sUV.xy,0.0);
                        vec3 transmission = mix(vec3(1.0), srgbToLinear(pane.rgb), sqrt(saturate(pane.a)));
                        vis = transmission * (1.0 - saturate(pane.a) * 0.60);
                    }
                #endif
                accum += vis * exp(-max(curY + 10.0, 0.0) * 0.018) * dt;
                curY += stepY;
            }
            }

        #if SOLIS_RADIANCE > 0
            // A wider shoulder reveals shafts between branches. Keep the solar core bounded.
            float lowSun = exp2(-pow2((sunDir.y - 0.115) * 5.0));
            float sunlit = smoothstep(0.0, 0.09, sunDir.y) * (1.0 - rain);
            float strength = (SOLIS_RADIANCE == 2 ? 1.55 : 1.0) * sunlit;
            float shoulder = smoothstep(0.38, 0.92, cosTheta) * (1.0 - smoothstep(0.95, 1.0, cosTheta));
            phase *= 1.0 + strength * (0.32 + 0.32 * lowSun) * shoulder;
            phase /= 1.0 + sunlit * phase * 0.44;
            lightCol *= mix(vec3(1.0), vec3(1.08, 0.94, 0.78), lowSun * strength);
            // Integrated optical depth limits the long, unoccluded path. Keep the
            // shadow contrast along short paths through trees, doors and openings.
            float longPath = smoothstep(12.0, 115.0, maxDist);
            float sunCone = smoothstep(0.50, 0.99, cosTheta);
            float extinction = longPath * (0.31 + 0.37 * sunCone) * sunlit;
            phase *= 1.0 - extinction;
            // Preserve occlusion contrast but avoid a solid sun column over short stretches of water.
            phase *= 1.0 - sunlit * lowSun * smoothstep(0.94,1.0,cosTheta) * 0.68;
            phase *= 1.0 + (1.0 - longPath) * lowSun * sunlit * 0.18;
        #endif
        return lightCol * (accum * density * phase * 1.35);
    #endif
}

// =============================================================================
// Underwater scattering with coloured extinction.
// Uses pre-baked Voronoi caustic LUT (weatherCausticTex.a) + hoisted shadow matrix
// =============================================================================
vec3 applyUnderwaterVolumetricFog(
    sampler2D shadowTex1,
    sampler2D weatherCausticTex,
    vec3 sceneColor,
    vec3 feetPos,
    vec3 cameraPos,
    vec3 sunDir,
    vec3 moonDir,
    mat4 shadowMV,
    mat4 shadowProj,
    float farPlane,
    float rain,
    float time,
    vec2 pixelPos,
    int frame
) {
    float rawDist = length(feetPos);
    vec3 rayDir = feetPos / max(rawDist, 1e-5);
    float dist = min(rawDist, farPlane);
    float clarity = float(WATER_CLARITY);

    bool isDay = sunDir.y >= 0.0;
    vec3 lightDir = isDay ? sunDir : moonDir;
    float flipFade = smoothstep(0.0, 0.06, abs(sunDir.y));
    vec3 lightRad = (isDay ? getSunIrradiance(sunDir, rain) : getMoonIrradiance(moonDir, rain)) * flipFade;
    float dayWeight = smoothstep(-0.08, 0.22, sunDir.y);

    vec3 sigmaExt = vec3(0.165, 0.056, 0.034) / max(clarity, 0.35);
    vec3 totalTrans = exp(-sigmaExt * dist);

    vec3 ambWater = mix(vec3(0.004, 0.014, 0.032), vec3(0.032, 0.165, 0.245), dayWeight) * mix(1.0, 0.45, rain);
    #if SOLIS_RADIANCE > 0
        // Skylit water is lighter above the eye. Preserve the extinction
        // integral on every ray, with cooler fill below the horizon.
        float lift = smoothstep(-0.36,0.68,rayDir.y);
        ambWater *= mix(vec3(0.38,0.68,0.91),vec3(0.84,1.08,1.10),lift);
        // Separate the cooler horizon and the luminous upper part of
        // Snell's window. Keep the original wavelength-dependent extinction.
        float sideLight = smoothstep(-.28,.86,dot(rayDir,lightDir));
        float access = dayWeight*(1.-rain);
        ambWater *= mix(vec3(1.),mix(vec3(.71,.83,.98),vec3(.97,1.03,1.04),lift),access);
        ambWater += vec3(.007,.018,.014)*(access*sideLight*lift);
    #endif
    vec3 result = sceneColor * totalTrans + ambWater * (1.0 - totalTrans);

    float marchDist = min(dist, 44.0);
    if (marchDist > 0.3 && luminance(lightRad) > 0.01) {
        int steps = 14;
        #if VOLUMETRIC_FOG == 0
            steps = 8;
        #elif VOLUMETRIC_FOG == 1
            steps = 10;
        #endif

        float dt = marchDist / float(steps);
        float jitter = temporalIGN(pixelPos, frame);
        float cosTheta = dot(rayDir, lightDir);
        float phase = phaseHG(cosTheta, 0.72) * 0.72 + phaseHG(cosTheta, 0.22) * 0.28 + 0.06;
        vec3 shaftTint = vec3(0.42, 0.88, 1.00);

        // Hoist ALL shadow & world-position matrix multiplies outside loop!
        vec3 startFeet = rayDir * (jitter * dt);
        vec3 stepFeet  = rayDir * dt;
        vec3 sClip     = (shadowProj * (shadowMV * vec4(startFeet, 1.0))).xyz;
        vec3 sClipStep = (shadowProj * vec4(mat3(shadowMV) * stepFeet, 0.0)).xyz;
        vec3 sampleWorld = startFeet + cameraPos;
        // The projection onto the caustic grid is affine along the ray.
        // Advance the coordinates once per step instead of reprojecting in the inner loop.
        vec2 sunSlope = (lightDir.xz / max(lightDir.y, 0.28)) * 0.35;
        vec2 grid = sampleWorld.xz - sunSlope * sampleWorld.y;
        vec2 gridStep = stepFeet.xz - sunSlope * stepFeet.y;
        mat2 tilt = mat2(0.076,0.069,-0.069,0.076);
        vec4 causticUV = vec4(grid*0.068,tilt*grid) + time * vec4(0.024,0.015,-0.019,0.022);
        vec4 causticStep = vec4(gridStep * 0.068,tilt*gridStep);
        float causticMask = smoothstep(0.04,0.32,lightDir.y);

        vec3 inScatter = vec3(0.0);
        // Issue two independent sample chains together. Keep the original
        // attenuation and accumulation order for all 8, 10 or 14 samples.
        const int GROUP = 2;
        for (int j = 0; j < steps; j += GROUP) {
            float gain[GROUP];
            for (int k = 0; k < GROUP; ++k) {
                int i = j+k;
                vec3 sUV = distortShadowClip(sClip) * 0.5 + 0.5;
                bool outside = sUV.x <= 0.002 || sUV.x >= 0.998 || sUV.y <= 0.002 || sUV.y >= 0.998 || sUV.z >= 0.999;
                float blocker = textureLod(shadowTex1,sUV.xy,0.0).r;
                float vis = (outside || sUV.z-0.0008 <= blocker) ? 1.0 : 0.0;
                // Keep the full step count and both frequencies of the caustic LUT.
                float causticBeam = 0.45;
                #if WATER_CAUSTICS == 1
                    if (lightDir.y > 0.04) {
                        vec4 uv = causticUV + causticStep * float(i);
                        float c1 = textureLod(weatherCausticTex,uv.xy,0.0).a;
                        float c2 = textureLod(weatherCausticTex,uv.zw,0.0).a;
                        float web = pow(saturate(c1*0.60+c2*0.55+c1*c2*1.45),1.30);
                        causticBeam += 1.85 * causticMask * web;
                    }
                #endif
                gain[k] = causticBeam * vis;
                sClip += sClipStep;
            }
            for (int k = 0; k < GROUP; ++k) {
                int i = j+k;
                if (i >= steps) break;
                float depthBelow = max(63.0 - (sampleWorld.y+stepFeet.y*float(i)),0.0);
                vec3 attenuation = exp(-sigmaExt * ((float(i)+jitter)*dt+depthBelow*0.65));
                inScatter += attenuation * (gain[k]);
            }
        }
        inScatter *= dt;

        #if SOLIS_RADIANCE > 0
            // Keep the light shafts coloured and protect the solar window.
            shaftTint *= vec3(0.47,0.87,1.10);
            float shaft = smoothstep(.25,.97,cosTheta) * dayWeight * (1.-rain);
            shaftTint *= mix(vec3(.95,.99,1.02),vec3(1.21,1.065,1.00),shaft);
            vec3 scatter = inScatter * lightRad * shaftTint;
            float veil = 1.0 / (1.0 + 0.011*luminance(scatter)*phase);
            result += scatter * (0.042 * float(GODRAY_STRENGTH) * phase * veil);
        #else
        result += inScatter * lightRad * shaftTint * (0.042 * float(GODRAY_STRENGTH) * phase);
        #endif
    }

    return max(result, vec3(0.0));
}

// Crystal-Clear Overworld Aerial Perspective Fog (ZERO milky foreground haze within 28 blocks!)
vec3 applyOverworldAerialFog(
    vec3 sceneColor,
    vec3 feetPos,
    vec3 rayDir,
    vec3 sunDir,
    vec3 moonDir,
    float farPlane,
    float rain,
    float time
) {
    float dist = length(feetPos);
    float fogScale = float(FOG_DENSITY);

    #if COLOR_STYLE == 3
        fogScale *= 1.45;
    #elif COLOR_STYLE == 0
        fogScale *= 0.65;
    #endif

    float effectiveDist = max(dist - mix(28.0, 6.0, rain), 0.0);
    float heightFactor = exp(-clamp(feetPos.y * 0.014, 0.0, 2.5));
    float baseDensity = mix(0.00048, 0.0062, rain) * fogScale * heightFactor;
    float expFog = 1.0 - exp(-effectiveDist * baseDensity);

    float borderFog = smoothstep(farPlane * 0.68, farPlane * 0.98, dist);
    float fogFactor = saturate(max(expFog * 0.78, borderFog));

    if (fogFactor <= 0.001) return sceneColor;

    // At full fog the background must agree on both sides of the terrain
    // silhouette. Clamping the horizon here produces a wall over distant water.
    vec3 fogColor = evaluateOverworldSky(rayDir, sunDir, moonDir, rain, time, false);

    return mix(sceneColor, fogColor, fogFactor);
}

#endif

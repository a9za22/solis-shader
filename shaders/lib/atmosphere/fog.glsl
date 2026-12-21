#ifndef SOLIS_FOG_GLSL
#define SOLIS_FOG_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"
#include "/lib/lighting/water.glsl"

// Ultra-Fast Pre-Transformed Volumetric Air Godrays (0 mat4*vec4 inside loop -> ~4x faster!)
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
        float accum = 0.0;

        for (int i = 0; i < 12; i++) {
            if (i >= steps) break;
            vec3 sUV = distortShadowClip(sClip) * 0.5 + 0.5;
            float vis = 1.0;
            if (sUV.x > 0.002 && sUV.x < 0.998 && sUV.y > 0.002 && sUV.y < 0.998 && sUV.z < 0.999) {
                vis = step(sUV.z - 0.0005, textureLod(shadowTex0, sUV.xy, 0.0).r);
            }
            accum += vis * exp(-max(curY + 10.0, 0.0) * 0.018) * dt;
            sClip += sClipStep;
            curY += stepY;
        }

        return lightCol * (accum * density * phase * 1.35);
    #endif
}

// =============================================================================
// Ultra-Fast Underwater Volumetric Tyndall Light Shafts (~15x Faster!)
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
        vec3 stepTrans = exp(-sigmaExt * dt);
        vec3 viewTrans = exp(-sigmaExt * (jitter * dt));

        vec3 inScatter = vec3(0.0);
        for (int i = 0; i < 14; i++) {
            if (i >= steps) break;
            vec3 sUV = distortShadowClip(sClip) * 0.5 + 0.5;
            float vis = 1.0;
            if (sUV.x > 0.002 && sUV.x < 0.998 && sUV.y > 0.002 && sUV.y < 0.998 && sUV.z < 0.999) {
                vis = step(sUV.z - 0.0008, textureLod(shadowTex1, sUV.xy, 0.0).r);
            }

            if (vis > 0.01) {
                float causticBeam = 0.45 + 1.85 * computeWaterCausticsFast(weatherCausticTex, sampleWorld, lightDir, time);
                float depthBelow = max(63.0 - sampleWorld.y, 0.0);
                vec3 sunAtPoint = exp(-sigmaExt * (depthBelow * 0.65));
                inScatter += viewTrans * sunAtPoint * (vis * causticBeam * dt);
            }

            sClip += sClipStep;
            sampleWorld += stepFeet;
            viewTrans *= stepTrans;
        }

        result += inScatter * lightRad * shaftTint * (0.042 * float(GODRAY_STRENGTH) * phase);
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

    vec3 fogSkyDir = safeNormalize(vec3(rayDir.x, max(rayDir.y, 0.03), rayDir.z));
    vec3 fogColor = evaluateOverworldSky(fogSkyDir, sunDir, moonDir, rain, time, false);

    return mix(sceneColor, fogColor, fogFactor);
}

#endif

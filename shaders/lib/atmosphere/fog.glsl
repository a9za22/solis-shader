#ifndef SOLIS_FOG_GLSL
#define SOLIS_FOG_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"
#include "/lib/lighting/water.glsl"

// Raymarched Overworld Air Volumetric Fog & Sun Godrays (Tyndall Shafts)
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
        vec3 rayDir = safeNormalize(feetPos);
        float maxDist = min(length(feetPos), min(shadowDistance * 0.92, 145.0));
        if (maxDist < 2.0) return vec3(0.0);

        vec3 lightDir = (sunDir.y >= 0.0) ? sunDir : moonDir;
        float flipFade = smoothstep(0.0, 0.055, abs(sunDir.y));
        vec3 lightCol = ((sunDir.y >= 0.0) ? getSunIrradiance(sunDir, rain) : getMoonIrradiance(moonDir, rain)) * flipFade;
        if (luminance(lightCol) < 0.005) return vec3(0.0);

        float cosTheta = dot(rayDir, lightDir);
        // Strong forward Mie scattering creates visible crisp Tyndall shafts without washing out away from sun
        float phase = phaseHG(cosTheta, 0.78) * 0.82 + phaseHG(cosTheta, 0.25) * 0.18;

        int steps = (VOLUMETRIC_FOG == 2) ? 16 : 8;
        float dt = maxDist / float(steps);
        float jitter = temporalIGN(pixelPos, frame);

        float twilightBoost = 1.0 + exp(-pow2((sunDir.y - 0.08) * 6.0)) * 2.2;
        float density = (0.0018 + rain * 0.0032) * float(GODRAY_STRENGTH) * twilightBoost;

        float accum = 0.0;
        for (int i = 0; i < 16; i++) {
            if (i >= steps) break;
            float t = (float(i) + jitter) * dt;
            vec3 sampleFeet = rayDir * t;

            vec3 sPos = (shadowMV * vec4(sampleFeet, 1.0)).xyz;
            vec3 sClip = (shadowProj * vec4(sPos, 1.0)).xyz;
            sClip = distortShadowClip(sClip);
            vec3 sUV = sClip * 0.5 + 0.5;

            float vis = 1.0;
            if (sUV.x > 0.002 && sUV.x < 0.998 && sUV.y > 0.002 && sUV.y < 0.998 && sUV.z < 0.999) {
                vis = step(sUV.z - 0.0005, texture(shadowTex0, sUV.xy).r);
            }

            float heightAtten = exp(-max(sampleFeet.y + 10.0, 0.0) * 0.018);
            accum += vis * heightAtten * dt;
        }

        return lightCol * (accum * density * phase * 1.35);
    #endif
}

// =============================================================================
// Underwater Volumetric Tyndall Light Shafts (水下丁达尔光柱) + Beer-Lambert Fog
// Raymarches through opaque shadowtex1 + surface caustic curtain along sun rays!
// =============================================================================
vec3 applyUnderwaterVolumetricFog(
    sampler2D shadowTex1,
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
    vec3 rayDir = safeNormalize(feetPos);
    float dist = min(length(feetPos), farPlane);
    float clarity = float(WATER_CLARITY);

    bool isDay = sunDir.y >= 0.0;
    vec3 lightDir = isDay ? sunDir : moonDir;
    float flipFade = smoothstep(0.0, 0.06, abs(sunDir.y));
    vec3 lightRad = (isDay ? getSunIrradiance(sunDir, rain) : getMoonIrradiance(moonDir, rain)) * flipFade;
    float dayWeight = smoothstep(-0.08, 0.22, sunDir.y);

    // Beer-Lambert underwater extinction (red absorbs fastest, leaving rich cyan-turquoise depth)
    vec3 sigmaExt = vec3(0.165, 0.056, 0.034) / max(clarity, 0.35);
    vec3 totalTrans = exp(-sigmaExt * dist);

    // Base deep-water ambient volume scatter
    vec3 ambWater = mix(vec3(0.004, 0.014, 0.032), vec3(0.032, 0.165, 0.245), dayWeight) * mix(1.0, 0.45, rain);
    vec3 result = sceneColor * totalTrans + ambWater * (1.0 - totalTrans);

    // Raymarched Underwater Tyndall Godrays (modulated by shadow map + animated caustic curtains!)
    float marchDist = min(dist, 44.0);
    if (marchDist > 0.3 && luminance(lightRad) > 0.01) {
        int steps = 20;
        #if VOLUMETRIC_FOG == 0
            steps = 10;
        #elif VOLUMETRIC_FOG == 1
            steps = 14;
        #endif

        float dt = marchDist / float(steps);
        float jitter = temporalIGN(pixelPos, frame);
        float cosTheta = dot(rayDir, lightDir);

        // Strong Tyndall forward-scatter cone + soft wide underwater glow
        float phase = phaseHG(cosTheta, 0.72) * 0.72 + phaseHG(cosTheta, 0.22) * 0.28 + 0.06;
        vec3 shaftTint = vec3(0.42, 0.88, 1.00);

        vec3 inScatter = vec3(0.0);
        for (int i = 0; i < 20; i++) {
            if (i >= steps) break;
            float t = (float(i) + jitter) * dt;
            vec3 sampleFeet = rayDir * t;
            vec3 sampleWorld = sampleFeet + cameraPos;

            // Opaque terrain shadow visibility (shadowtex1 ignores water surface so sun penetrates!)
            vec3 sPos = (shadowMV * vec4(sampleFeet, 1.0)).xyz;
            vec3 sClip = (shadowProj * vec4(sPos, 1.0)).xyz;
            sClip = distortShadowClip(sClip);
            vec3 sUV = sClip * 0.5 + 0.5;

            float vis = 1.0;
            if (sUV.x > 0.002 && sUV.x < 0.998 && sUV.y > 0.002 && sUV.y < 0.998 && sUV.z < 0.999) {
                vis = step(sUV.z - 0.0008, texture(shadowTex1, sUV.xy).r);
            }

            if (vis > 0.01) {
                // Caustic light curtain slices shimmering rays diagonally down from waves
                float causticBeam = 0.45 + 1.85 * computeWaterCaustics(sampleWorld, lightDir, time);
                // Deeper water attenuates incoming sunlight from above
                float depthBelow = max(63.0 - sampleWorld.y, 0.0);
                vec3 sunAtPoint = exp(-sigmaExt * depthBelow * 0.65);
                vec3 viewTrans  = exp(-sigmaExt * t);

                inScatter += viewTrans * sunAtPoint * (vis * causticBeam * dt);
            }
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
        fogScale *= 0.65; // Crisp clear sunlit foreground & mid-ground
    #endif

    // Clean start offset keeps 0..28 blocks 100% razor sharp with zero grey veil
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

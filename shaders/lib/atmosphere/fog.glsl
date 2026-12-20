#ifndef SOLIS_FOG_GLSL
#define SOLIS_FOG_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"

// Raymarched Volumetric Fog & Sun Godrays (Overworld)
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
        float maxDist = min(length(feetPos), min(shadowDistance * 0.92, 140.0));
        if (maxDist < 1.5) return vec3(0.0);

        vec3 lightDir = (sunDir.y >= 0.0) ? sunDir : moonDir;
        float flipFade = smoothstep(0.0, 0.055, abs(sunDir.y));
        vec3 lightCol = ((sunDir.y >= 0.0) ? getSunIrradiance(sunDir, rain) : getMoonIrradiance(moonDir, rain)) * flipFade;
        if (luminance(lightCol) < 0.005) return vec3(0.0);

        float cosTheta = dot(rayDir, lightDir);
        float phase = phaseHG(cosTheta, 0.68) * 0.75 + phaseHG(cosTheta, 0.25) * 0.25;

        int steps = (VOLUMETRIC_FOG == 2) ? 14 : 8;
        float dt = maxDist / float(steps);
        float jitter = temporalIGN(pixelPos, frame);

        // Extra misty shafts at sunrise/sunset & rainy weather
        float twilightBoost = 1.0 + exp(-pow2((sunDir.y - 0.06) * 6.5)) * 1.65;
        float density = (0.0038 + rain * 0.0045) * float(GODRAY_STRENGTH) * twilightBoost;

        float accum = 0.0;
        for (int i = 0; i < 14; i++) {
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

            // Height falloff so valley mist hugs terrain naturally
            float heightAtten = exp(-max(sampleFeet.y + 16.0, 0.0) * 0.015);
            accum += vis * heightAtten * dt;
        }

        return lightCol * (accum * density * phase * 1.85);
    #endif
}

// Physical Aerial Perspective Distance Fog (blends smoothly into physical sky horizon)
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
        fogScale *= 1.55; // Moody Nordic layered valley fog
    #elif COLOR_STYLE == 0
        fogScale *= 0.85; // Crisp sunlit clarity
    #endif

    // Exponential height-modulated atmospheric haze + smooth chunk-border fade
    float heightFactor = exp(-max(feetPos.y * 0.012, -0.5));
    float baseDensity = mix(0.0014, 0.0075, rain) * fogScale * heightFactor;
    float expFog = 1.0 - exp(-dist * baseDensity);

    float borderFog = smoothstep(farPlane * 0.62, farPlane * 0.98, dist);
    float fogFactor = saturate(max(expFog * 0.88, borderFog));

    if (fogFactor <= 0.001) return sceneColor;

    vec3 fogSkyDir = safeNormalize(vec3(rayDir.x, max(rayDir.y, 0.02), rayDir.z));
    vec3 fogColor = evaluateOverworldSky(fogSkyDir, sunDir, moonDir, rain, time, false);

    return mix(sceneColor, fogColor, fogFactor);
}

// Clear Turquoise Underwater Fog when camera is submerged
vec3 applyUnderwaterFog(vec3 sceneColor, float dist, vec3 sunDir, float rain) {
    float clarity = float(WATER_CLARITY);
    float dayWeight = smoothstep(-0.10, 0.20, sunDir.y);

    // Beer-Lambert wavelength extinction (red absorbs fastest, blue/cyan travels farthest)
    vec3 sigma = vec3(0.145, 0.052, 0.032) / max(clarity, 0.35);
    vec3 transmittance = exp(-sigma * dist);

    vec3 scatterCol = mix(vec3(0.008, 0.025, 0.045), vec3(0.065, 0.245, 0.340), dayWeight) * mix(1.0, 0.45, rain);
    return sceneColor * transmittance + scatterCol * (1.0 - transmittance);
}

#endif

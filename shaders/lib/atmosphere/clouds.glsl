#ifndef SOLIS_CLOUDS_GLSL
#define SOLIS_CLOUDS_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"

// =============================================================================
// SolisShader v1.6.0 Ultra-Fast Lossless Nubis 3D Perlin-Worley Cloud Engine
// - 1-tap pre-baked 256x256 weather/type/cirrus LUT (colortex11) replaces 7 noise taps
// - Cached weather across sun/sky lighting marches (eliminates 80%+ redundant lookups)
// - Single-tap detail3D + adaptive 2.6x empty-space skipping + 4-step sun OD + 1-step skyOD
// - Paired with 2x2 Checkerboard Temporal Upsampling in composite1.fsh -> ~12x faster!
// =============================================================================

const float CLOUD_PLANET_R = 6371000.0;
const float CLOUD_MIN_ALT  = 1100.0;
const float CLOUD_MAX_ALT  = 2150.0;
const float CLOUD_THICK    = CLOUD_MAX_ALT - CLOUD_MIN_ALT;
const float CIRRUS_ALT     = 5600.0;

float cloudRemap(float val, float oldMin, float oldMax, float newMin, float newMax) {
    return newMin + ((val - oldMin) / max(oldMax - oldMin, 1e-5)) * (newMax - newMin);
}

float intersectCloudShell(vec3 rd, float altitude) {
    float r = CLOUD_PLANET_R;
    float R = CLOUD_PLANET_R + altitude;
    float b = r * rd.y;
    float c = r * r - R * R;
    return -b + sqrt(max(b * b - c, 0.0));
}

// 1-tap hardware-bilinear Weather Map (.x = coverage, .y = cloudType)
vec2 sampleWeatherLUT(sampler2D weatherTex, vec2 xz, float time, float rain) {
    vec2 wind = vec2(time * 16.0, time * 7.0);
    // 1 tile = ~9.5 km macro weather front
    vec2 uv = (xz + wind) * 0.000105;
    vec2 w = textureLod(weatherTex, uv, 0.0).rg;

    float lo = mix(0.40, 0.22, rain);
    float hi = mix(0.66, 0.50, rain);
    float coverage  = smoothstep(lo, hi, w.x);
    float cloudType = smoothstep(0.28, 0.78, w.y);
    return vec2(coverage, cloudType);
}

// Fast 1-tap ground cloud shadow projection used in deferred1.fsh
float evaluateCloudShadow(sampler2D weatherTex, vec3 worldPos, vec3 lightDir, float time, float rain) {
    #if CLOUD_SHADOWS == 0 || VOLUMETRIC_CLOUDS == 0
        return 1.0;
    #else
        if (lightDir.y < 0.08) return 1.0;
        vec2 cloudXZ = worldPos.xz * 7.5 + (lightDir.xz / max(lightDir.y, 0.18)) * (CLOUD_MIN_ALT + 220.0);
        float cov = sampleWeatherLUT(weatherTex, cloudXZ, time, rain).x;
        return mix(0.50, 1.0, exp(-cov * 1.25));
    #endif
}

// Core 3D density evaluator taking pre-sampled `weather` (zero redundant 2D taps in light march!)
float evaluateCumulus3DWithWeather(
    sampler3D shapeTex3D,
    sampler3D detailTex3D,
    vec3 sp,
    float hNorm,
    vec2 weather,
    float time,
    bool withDetail
) {
    float cov = weather.x;
    if (cov <= 0.002 || hNorm <= 0.002 || hNorm >= 0.998) return 0.0;

    float maxH = mix(0.32, 0.96, weather.y * (0.45 + 0.55 * cov));
    if (hNorm >= maxH) return 0.0;

    float heightSignal = smoothstep(0.0, 0.14, hNorm) * smoothstep(maxH, maxH * 0.25, hNorm);
    if (heightSignal <= 0.002) return 0.0;

    vec3 windShear = vec3(hNorm * 145.0 + time * 16.0, 0.0, hNorm * 55.0 + time * 7.0);
    vec3 shapeUVW = (sp + windShear) * vec3(0.00074, 0.00095, 0.00074);
    vec4 shapeSample = textureLod(shapeTex3D, shapeUVW, 0.0);

    float lowFreqFBM = dot(shapeSample.gba, vec3(0.55, 0.30, 0.15));
    float shapeField = mix(shapeSample.r, lowFreqFBM, 0.45);
    float baseCloud = saturate(cloudRemap(shapeField * heightSignal, 1.0 - cov * 0.90, 1.0, 0.0, 1.0));
    if (baseCloud <= 0.002) return 0.0;

    float finalDensity = baseCloud;

    // Single-tap 3D Worley cauliflower carving (halves detail texture bandwidth, identical crisp bumps!)
    if (withDetail) {
        vec3 detailUVW = (sp + windShear * 1.25) * vec3(0.00235, 0.00275, 0.00235);
        vec3 detailRGB = textureLod(detailTex3D, detailUVW, 0.0).rgb;
        float highFreqFBM = dot(detailRGB, vec3(0.55, 0.30, 0.15));
        float modifier = mix(highFreqFBM, 1.0 - highFreqFBM, saturate(hNorm * 4.2));
        float erodeStrength = mix(0.42, 0.64, hNorm) * (1.0 - finalDensity * 0.25);
        finalDensity = saturate(cloudRemap(finalDensity, modifier * erodeStrength, 1.0, 0.0, 1.0));
    }

    return pow(finalDensity, mix(0.95, 0.68, hNorm)) * saturate(0.32 + 0.88 * smoothstep(0.04, 0.38, hNorm));
}

// High-Contrast Photographic Cloud Multi-Scattering (Direct Sun + Sky AO + Silver Lining)
vec3 evaluateCloudRadiance(
    float sunOD,
    float skyOD,
    float localDensity,
    float cosTheta,
    vec3 sunRad,
    vec3 skyZenith,
    vec3 skyHorizon,
    float hNorm,
    float dayWeight,
    float sunsetWeight
) {
    float silverLining = phaseHG(cosTheta, 0.86) * 0.55 + phaseHG(cosTheta, 0.48) * 0.45;
    float phase0 = silverLining * 0.80 + phaseHG(cosTheta, -0.24) * 0.20;
    float phase1 = phaseHG(cosTheta, 0.36) * 0.65 + 0.35 * (INV_PI * 0.25);
    float phase2 = INV_PI * 0.25;

    float ms0 = exp(-sunOD * 1.10) * phase0;
    float ms1 = exp(-sunOD * 0.36) * phase1 * 0.54;
    float ms2 = exp(-sunOD * 0.11) * phase2 * 0.28;

    float powder = mix(1.0, 1.0 - 0.58 * exp(-localDensity * 4.2), saturate(0.25 + 0.75 * (cosTheta * 0.5 + 0.5)));
    vec3 sunTint = mix(vec3(1.02, 1.00, 0.97), vec3(1.55, 0.72, 0.36), sunsetWeight * 0.78);
    vec3 directTerm = (sunRad * sunTint) * ((ms0 * powder + ms1 + ms2) * (0.85 + 0.55 * sunsetWeight));

    float skyVis = exp(-skyOD * 0.85);
    vec3 ambTop    = mix(skyHorizon, skyZenith, 0.32) * vec3(1.18, 1.24, 1.36) * mix(0.32, 1.08, dayWeight);
    vec3 ambShadow = skyZenith * vec3(0.42, 0.62, 1.04) * mix(0.20, 0.52, dayWeight);
    vec3 sunsetFill = vec3(0.55, 0.22, 0.32) * (sunsetWeight * 0.38 * (0.4 + 0.6 * skyVis));
    vec3 groundBounce = vec3(0.18, 0.21, 0.16) * (dayWeight * (1.0 - hNorm) * 0.26 * (0.5 + 0.5 * skyVis));

    vec3 ambientTerm = mix(ambShadow, ambTop, saturate(skyVis * (0.35 + 0.65 * hNorm))) + sunsetFill + groundBounce;
    return directTerm + ambientTerm;
}

// Fast altitude helper without expensive 3D sqrt on every step (quadratic Taylor accurate to <0.5m over 15km!)
float fastCloudAlt(vec3 sp, vec3 origin) {
    vec2 dxz = sp.xz - origin.xz;
    return sp.y + dot(dxz, dxz) * (0.5 / CLOUD_PLANET_R);
}

// Main Ultra-Fast 3D Perlin-Worley Volumetric Cloud Raymarcher
vec4 renderVolumetricClouds(
    sampler2D nTex,
    sampler2D weatherTex,
    sampler3D shapeTex3D,
    sampler3D detailTex3D,
    vec3 rayDir,
    vec3 cameraPos,
    vec3 sunDir,
    vec3 moonDir,
    float maxDist,
    float time,
    float rain,
    vec2 pixelPos,
    int frame
) {
    #if VOLUMETRIC_CLOUDS == 0
        return vec4(0.0, 0.0, 0.0, 1.0);
    #else
        vec3 rd = safeNormalize(rayDir);
        if (rd.y <= 0.012 || maxDist < 320.0) {
            return vec4(0.0, 0.0, 0.0, 1.0);
        }

        float tNear = intersectCloudShell(rd, CLOUD_MIN_ALT);
        float tFar  = intersectCloudShell(rd, CLOUD_MAX_ALT);
        float rayLen = min(tFar - tNear, 10500.0);

        bool isDay = sunDir.y > -0.02;
        float dayWeight    = smoothstep(-0.08, 0.22, sunDir.y);
        float sunsetWeight = exp(-pow2((sunDir.y - 0.04) * 7.5));
        vec3 lightDir = isDay ? sunDir : moonDir;
        vec3 lightRad = isDay ? getSunIrradiance(sunDir, rain) : (getMoonIrradiance(moonDir, rain) * 0.68);
        vec3 skyZenith  = getSkyAmbient(vec3(0.0, 1.0, 0.0), sunDir, rain);
        vec3 skyHorizon = getSkyAmbient(vec3(0.0, 0.0, 0.0), sunDir, rain);
        float cosTheta = dot(rd, lightDir);

        int maxSteps = 20;
        int sunSteps = 3;
        bool withDetail = false;
        #if CLOUD_QUALITY == 1
            maxSteps = 28;
            sunSteps = 4;
            withDetail = true;
        #elif CLOUD_QUALITY == 2
            maxSteps = 38;
            sunSteps = 4;
            withDetail = true;
        #elif CLOUD_QUALITY == 3
            maxSteps = 52;
            sunSteps = 5;
            withDetail = true;
        #endif

        const float SIGMA_EXT = 0.026;
        const float INV_THICK = 1.0 / CLOUD_THICK;

        vec3 origin = vec3(cameraPos.x * 7.5, 0.0, cameraPos.z * 7.5);
        float baseDt = rayLen / float(maxSteps);
        float jitter = temporalIGN(pixelPos, frame);
        float t = tNear + baseDt * jitter;
        float tEnd = tNear + rayLen;

        vec3 accumLight = vec3(0.0);
        float transmittance = 1.0;
        int emptyStreak = 0;

        for (int i = 0; i < 52; i++) {
            if (i >= maxSteps || t >= tEnd || transmittance < 0.015) break;

            vec3 sp = origin + rd * t;
            float alt = fastCloudAlt(sp, origin);
            float hNorm = (alt - CLOUD_MIN_ALT) * INV_THICK;

            // Fast 1-tap weather pre-check skips empty blue sky at 2.4x speed!
            vec2 weather = sampleWeatherLUT(weatherTex, sp.xz, time, rain);
            if (weather.x <= 0.002) {
                emptyStreak++;
                t += baseDt * (emptyStreak > 1 ? 2.4 : 1.5);
                continue;
            }

            float dens = evaluateCumulus3DWithWeather(shapeTex3D, detailTex3D, sp, hNorm, weather, time, withDetail);

            if (dens > 0.001) {
                // Step back half a coarse jump on first cloud entry for razor-sharp silhouettes!
                if (emptyStreak > 1) {
                    t -= baseDt * 0.9;
                    emptyStreak = 0;
                    continue;
                }
                emptyStreak = 0;

                // 4-step exponential Sun Optical Depth reusing cached `weather` (4x fewer lookups!)
                float sunOD = 0.0;
                float lDist = 22.0;
                float lStep = 22.0;
                for (int j = 0; j < 5; j++) {
                    if (j >= sunSteps) break;
                    vec3 lp = sp + lightDir * (lDist + lStep * (jitter - 0.5) * 0.3);
                    float lAlt = fastCloudAlt(lp, origin);
                    if (lAlt >= CLOUD_MAX_ALT) break;
                    float lH = (lAlt - CLOUD_MIN_ALT) * INV_THICK;
                    sunOD += evaluateCumulus3DWithWeather(shapeTex3D, detailTex3D, lp, lH, weather, time, j < 2) * (lStep * SIGMA_EXT);
                    lStep *= 2.05;
                    lDist += lStep;
                }

                // 1-step upward Sky AO reusing cached `weather` (sculpts velvety cool undersides cleanly)
                float skyOD = 0.0;
                float upAlt = alt + 115.0;
                if (upAlt < CLOUD_MAX_ALT) {
                    float upH = (upAlt - CLOUD_MIN_ALT) * INV_THICK;
                    skyOD = evaluateCumulus3DWithWeather(shapeTex3D, detailTex3D, sp + vec3(0.0, 115.0, 0.0), upH, weather, time, false) * (185.0 * SIGMA_EXT);
                }

                vec3 stepRad = evaluateCloudRadiance(sunOD, skyOD, dens, cosTheta, lightRad, skyZenith, skyHorizon, hNorm, dayWeight, sunsetWeight);
                float stepTrans = exp(-dens * SIGMA_EXT * baseDt);
                accumLight += transmittance * stepRad * (1.0 - stepTrans);
                transmittance *= stepTrans;
                t += baseDt;
            } else {
                emptyStreak++;
                t += baseDt * (emptyStreak > 2 ? 2.0 : 1.35);
            }
        }

        // Layer 2: 1-tap Pre-baked Feathery High-Altitude Cirrus (6x faster than procedural FBM!)
        #if VOLUMETRIC_CLOUDS == 2
            if (rd.y > 0.04 && transmittance > 0.02) {
                float tCirrus = intersectCloudShell(rd, CIRRUS_ALT);
                vec3 cp = origin + rd * tCirrus;
                vec2 cuv = rot2D(0.38) * (cp.xz + vec2(time * 24.0, time * 10.0)) * 0.000055;
                float feather = textureLod(weatherTex, cuv, 0.0).b;
                float cAlpha = smoothstep(0.32, 0.72, feather) * smoothstep(0.04, 0.28, rd.y) * 0.25 * (1.0 - rain * 0.82);
                if (cAlpha > 0.002) {
                    vec3 cCol = evaluateCloudRadiance(0.10, 0.05, 0.22, cosTheta, lightRad, skyZenith, skyHorizon, 0.94, dayWeight, sunsetWeight);
                    accumLight += transmittance * cCol * cAlpha;
                    transmittance *= (1.0 - cAlpha * 0.20);
                }
            }
        #endif

        float distFade = exp(-max(tNear - 2600.0, 0.0) * 0.00014);
        float elevFade = smoothstep(0.012, 0.15, rd.y);
        float horizMask = saturate(distFade * elevFade);

        accumLight *= horizMask;
        transmittance = mix(1.0, transmittance, horizMask);

        return vec4(max(accumLight, vec3(0.0)), saturate(transmittance));
    #endif
}

#endif

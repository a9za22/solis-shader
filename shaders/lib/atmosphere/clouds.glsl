#ifndef SOLIS_CLOUDS_GLSL
#define SOLIS_CLOUDS_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"

// =============================================================================
// SolisShader v1.5.0 Nubis / Horizon Zero Dawn 3D Perlin-Worley Cloud Engine
// - True hardware-trilinear 3D Perlin-Worley + 3-octave Worley FBM (colortex9)
// - High-frequency 3D Worley cotton-puff detail + curl warp (colortex10)
// - Meteorological cloud-type variation (stratocumulus -> towering cumulus congestus)
// - Independent vertical Sky AO (skyOD) + 6-step exponential Sun OD
// - High-contrast 3-octave Wrenninge multi-scattering + sharp silver lining
// =============================================================================

const float CLOUD_PLANET_R = 6371000.0;
const float CLOUD_MIN_ALT  = 1100.0;
const float CLOUD_MAX_ALT  = 2150.0;
const float CLOUD_THICK    = CLOUD_MAX_ALT - CLOUD_MIN_ALT; // 1050m dramatic cumulus slab
const float CIRRUS_ALT     = 5600.0;

float cloudRemap(float val, float oldMin, float oldMax, float newMin, float newMax) {
    return newMin + ((val - oldMin) / max(oldMax - oldMin, 1e-5)) * (newMax - newMin);
}

// C1-smooth cubic-Hermite hardware-filtered 2D noise via Iris 256x256 noisetex
float texNoise2D(sampler2D nTex, vec2 x) {
    vec2 p = floor(x);
    vec2 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return textureLod(nTex, (p + f + 0.5) / 256.0, 0.0).r;
}

float intersectCloudShell(vec3 rd, float altitude) {
    float r = CLOUD_PLANET_R;
    float R = CLOUD_PLANET_R + altitude;
    float b = r * rd.y;
    float c = r * r - R * R;
    return -b + sqrt(max(b * b - c, 0.0));
}

// Weather map: .x = cloud coverage [0..1], .y = cloud type (0=flat strato, 1=towering congestus)
vec2 sampleWeatherMap(sampler2D nTex, vec2 xz, float time, float rain) {
    vec2 wind = vec2(time * 16.0, time * 7.0);
    // ~2400m macro cumulus island clusters with crisp clear-sky channels between them
    vec2 p = (xz + wind) * 0.00042;

    vec2 warp = vec2(
        texNoise2D(nTex, p * 1.4 + vec2(17.3, 41.2)) - 0.5,
        texNoise2D(nTex, p * 1.4 + vec2(83.1, 12.7)) - 0.5
    );
    vec2 wp = p + warp * 0.45;

    float m0 = texNoise2D(nTex, wp);
    float m1 = texNoise2D(nTex, rot2D(0.62) * wp * 2.15 + vec2(31.4, 19.8));
    float m2 = texNoise2D(nTex, rot2D(1.31) * wp * 4.45 + vec2(7.2, 53.6));
    float rawCov = m0 * 0.56 + m1 * 0.29 + m2 * 0.15;

    float lo = mix(0.45, 0.24, rain);
    float hi = mix(0.73, 0.54, rain);
    float coverage = smoothstep(lo, hi, rawCov);

    // Independent cloud height/type map gives natural mix of flat puffs & tall cumulus towers
    float t0 = texNoise2D(nTex, p * 0.75 + vec2(91.2, 33.7));
    float t1 = texNoise2D(nTex, p * 1.85 + vec2(12.8, 74.1));
    float cloudType = smoothstep(0.28, 0.78, t0 * 0.65 + t1 * 0.35);

    return vec2(coverage, cloudType);
}

// Fast ground cloud shadow projection used in deferred1.fsh (uses 2D weather map only)
float evaluateCloudShadow(sampler2D nTex, vec3 worldPos, vec3 lightDir, float time, float rain) {
    #if CLOUD_SHADOWS == 0 || VOLUMETRIC_CLOUDS == 0
        return 1.0;
    #else
        if (lightDir.y < 0.08) return 1.0;
        vec2 cloudXZ = worldPos.xz * 7.5 + (lightDir.xz / max(lightDir.y, 0.18)) * (CLOUD_MIN_ALT + 220.0);
        float cov = sampleWeatherMap(nTex, cloudXZ, time, rain).x;
        float shadow = exp(-cov * 1.25);
        return mix(0.50, 1.0, saturate(shadow));
    #endif
}

// Nubis / Horizon Zero Dawn 3D Perlin-Worley + High-Frequency Worley Cloud Density
float sampleCloudDensity3D(
    sampler2D nTex,
    sampler3D shapeTex3D,
    sampler3D detailTex3D,
    vec3 sp,
    float hNorm,
    float time,
    float rain,
    bool withDetail
) {
    if (hNorm <= 0.002 || hNorm >= 0.998) return 0.0;

    vec2 weather = sampleWeatherMap(nTex, sp.xz, time, rain);
    float cov = weather.x;
    if (cov <= 0.002) return 0.0;

    // Height profile controlled by cloudType (stratocumulus ~0.35 .. towering cumulus ~0.95)
    float maxH = mix(0.32, 0.96, weather.y * (0.45 + 0.55 * cov));
    float bottomGrad = smoothstep(0.0, 0.14, hNorm);
    float topGrad    = smoothstep(maxH, maxH * 0.25, hNorm);
    float heightSignal = bottomGrad * topGrad;
    if (heightSignal <= 0.002) return 0.0;

    // Gentle wind shear leans cloud tops gracefully downwind
    vec3 windShear = vec3(hNorm * 145.0 + time * 16.0, 0.0, hNorm * 55.0 + time * 7.0);
    // 3D Perlin-Worley Base Shape (~1.35 km cauliflower clusters -> dramatic multi-dome cumulus!)
    vec3 shapeUVW = (sp + windShear) * vec3(0.00074, 0.00095, 0.00074);
    vec4 shapeSample = textureLod(shapeTex3D, shapeUVW, 0.0);

    float lowFreqFBM = dot(shapeSample.gba, vec3(0.55, 0.30, 0.15));
    // Combine Perlin-Worley base with multi-octave Worley domes BEFORE coverage thresholding
    float shapeField = mix(shapeSample.r, lowFreqFBM, 0.45);
    float baseCloud = saturate(cloudRemap(shapeField * heightSignal, 1.0 - cov * 0.90, 1.0, 0.0, 1.0));
    if (baseCloud <= 0.002) return 0.0;

    float finalDensity = baseCloud;

    // High-Frequency 3D Worley Cauliflower Cotton-Puff Carving (gives crisp photographic bumps!)
    if (withDetail) {
        vec3 detailUVW = (sp + windShear * 1.25) * vec3(0.00235, 0.00275, 0.00235);
        vec4 detailSample = textureLod(detailTex3D, detailUVW, 0.0);

        // Organic 3D curl-turbulence displacement
        vec3 curlOffset = (vec3(detailSample.a, detailSample.r, detailSample.g) - 0.5) * (0.11 * (1.0 - hNorm * 0.45));
        vec4 detailWarped = textureLod(detailTex3D, detailUVW + curlOffset, 0.0);

        float highFreqFBM = dot(detailWarped.rgb, vec3(0.55, 0.30, 0.15));
        // Wispy sheared bottom -> bold puffy cauliflower domes across middle & crowns
        float modifier = mix(highFreqFBM, 1.0 - highFreqFBM, saturate(hNorm * 4.2));
        float erodeStrength = mix(0.42, 0.64, hNorm) * (1.0 - finalDensity * 0.25);
        finalDensity = saturate(cloudRemap(finalDensity, modifier * erodeStrength, 1.0, 0.0, 1.0));
    }

    // Crisp photographic density ramp: soft flat cloud belly, sculpted bright cumulus puffs
    return pow(finalDensity, mix(0.95, 0.68, hNorm)) * saturate(0.32 + 0.88 * smoothstep(0.04, 0.38, hNorm));
}

// High-Contrast Photographic Cloud Multi-Scattering (Direct Sun + Sky AO + Silver Lining + Ground Bounce)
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
    // Sharp forward Mie silver lining + broad forward glow + gentle back-scatter
    float silverLining = phaseHG(cosTheta, 0.86) * 0.55 + phaseHG(cosTheta, 0.48) * 0.45;
    float phase0 = silverLining * 0.80 + phaseHG(cosTheta, -0.24) * 0.20;
    float phase1 = phaseHG(cosTheta, 0.36) * 0.65 + 0.35 * (INV_PI * 0.25);
    float phase2 = INV_PI * 0.25;

    // 3-octave Wrenninge multiple scattering: keeps sunlit puffs crisp white while preserving deep sculpted crevices!
    float ms0 = exp(-sunOD * 1.10) * phase0;
    float ms1 = exp(-sunOD * 0.36) * phase1 * 0.54;
    float ms2 = exp(-sunOD * 0.11) * phase2 * 0.28;

    // Beer-Powder dark-edge contrast (makes cauliflower ridges pop against shadowed hollows!)
    float powder = mix(1.0, 1.0 - 0.58 * exp(-localDensity * 4.2), saturate(0.25 + 0.75 * (cosTheta * 0.5 + 0.5)));

    // Rich golden-peach fire-cloud warmth at sunset/sunrise
    vec3 sunTint = mix(vec3(1.02, 1.00, 0.97), vec3(1.55, 0.72, 0.36), sunsetWeight * 0.78);
    vec3 directTerm = (sunRad * sunTint) * ((ms0 * powder + ms1 + ms2) * (0.85 + 0.55 * sunsetWeight));

    // Crucial: True vertical Sky AO (exp(-skyOD)) sculpts velvety cool-blue undersides on thick cumulus!
    float skyVis = exp(-skyOD * 0.85);
    vec3 ambTop    = mix(skyHorizon, skyZenith, 0.32) * vec3(1.18, 1.24, 1.36) * mix(0.32, 1.08, dayWeight);
    vec3 ambShadow = skyZenith * vec3(0.42, 0.62, 1.04) * mix(0.20, 0.52, dayWeight);
    vec3 sunsetFill = vec3(0.55, 0.22, 0.32) * (sunsetWeight * 0.38 * (0.4 + 0.6 * skyVis));
    vec3 groundBounce = vec3(0.18, 0.21, 0.16) * (dayWeight * (1.0 - hNorm) * 0.26 * (0.5 + 0.5 * skyVis));

    vec3 ambientTerm = mix(ambShadow, ambTop, saturate(skyVis * (0.35 + 0.65 * hNorm))) + sunsetFill + groundBounce;
    return directTerm + ambientTerm;
}

// Main 3D Perlin-Worley Volumetric Cloud Raymarcher (Cumulus + Feathery High Cirrus)
vec4 renderVolumetricClouds(
    sampler2D nTex,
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
        float rayLen = min(tFar - tNear, 11000.0);

        bool isDay = sunDir.y > -0.02;
        float dayWeight    = smoothstep(-0.08, 0.22, sunDir.y);
        float sunsetWeight = exp(-pow2((sunDir.y - 0.04) * 7.5));
        vec3 lightDir = isDay ? sunDir : moonDir;
        vec3 lightRad = isDay ? getSunIrradiance(sunDir, rain) : (getMoonIrradiance(moonDir, rain) * 0.68);
        vec3 skyZenith  = getSkyAmbient(vec3(0.0, 1.0, 0.0), sunDir, rain);
        vec3 skyHorizon = getSkyAmbient(vec3(0.0, 0.0, 0.0), sunDir, rain);
        float cosTheta = dot(rd, lightDir);

        int maxSteps = 28;
        int sunSteps = 4;
        bool withDetail = false;
        #if CLOUD_QUALITY == 1
            maxSteps = 40;
            sunSteps = 5;
            withDetail = true;
        #elif CLOUD_QUALITY == 2
            maxSteps = 56;
            sunSteps = 6;
            withDetail = true;
        #elif CLOUD_QUALITY == 3
            maxSteps = 72;
            sunSteps = 6;
            withDetail = true;
        #endif

        // Calibrated physical cumulus extinction: bold crisp cauliflower opacity (~0.026/m)
        const float SIGMA_EXT = 0.026;

        vec3 origin = vec3(cameraPos.x * 7.5, 0.0, cameraPos.z * 7.5);
        float baseDt = rayLen / float(maxSteps);
        float jitter = temporalIGN(pixelPos, frame);
        float t = tNear + baseDt * jitter;

        vec3 accumLight = vec3(0.0);
        float transmittance = 1.0;

        for (int i = 0; i < 72; i++) {
            if (i >= maxSteps || t >= tNear + rayLen || transmittance < 0.012) break;

            vec3 sp = origin + rd * t;
            float alt = length(vec3(sp.x - origin.x, CLOUD_PLANET_R + sp.y, sp.z - origin.z)) - CLOUD_PLANET_R;
            float hNorm = saturate((alt - CLOUD_MIN_ALT) / CLOUD_THICK);

            float dens = sampleCloudDensity3D(nTex, shapeTex3D, detailTex3D, sp, hNorm, time, rain, withDetail);

            if (dens > 0.001) {
                // 6-step exponentially-growing Sun Optical Depth (18m micro-puffs -> 420m macro towers!)
                float sunOD = 0.0;
                float lDist = 18.0;
                float lStep = 18.0;
                for (int j = 0; j < 6; j++) {
                    if (j >= sunSteps) break;
                    vec3 lp = sp + lightDir * (lDist + lStep * (jitter - 0.5) * 0.35);
                    float lAlt = length(vec3(lp.x - origin.x, CLOUD_PLANET_R + lp.y, lp.z - origin.z)) - CLOUD_PLANET_R;
                    if (lAlt >= CLOUD_MAX_ALT) break;
                    float lH = saturate((lAlt - CLOUD_MIN_ALT) / CLOUD_THICK);
                    sunOD += sampleCloudDensity3D(nTex, shapeTex3D, detailTex3D, lp, lH, time, rain, j < 3) * (lStep * SIGMA_EXT);
                    lStep *= 1.82;
                    lDist += lStep;
                }

                // 2-step upward Sky Ambient Optical Depth (sculpts deep cool shadows on thick cumulus bellies!)
                float skyOD = 0.0;
                for (int k = 0; k < 2; k++) {
                    float upDist = (k == 0) ? 75.0 : 210.0;
                    float upAlt = alt + upDist;
                    if (upAlt >= CLOUD_MAX_ALT) break;
                    float upH = saturate((upAlt - CLOUD_MIN_ALT) / CLOUD_THICK);
                    vec3 upP = sp + vec3(0.0, upDist, 0.0);
                    skyOD += sampleCloudDensity3D(nTex, shapeTex3D, detailTex3D, upP, upH, time, rain, false) * (upDist * SIGMA_EXT * 0.65);
                }

                vec3 stepRad = evaluateCloudRadiance(sunOD, skyOD, dens, cosTheta, lightRad, skyZenith, skyHorizon, hNorm, dayWeight, sunsetWeight);
                float stepExt = dens * SIGMA_EXT * baseDt;
                float stepTrans = exp(-stepExt);
                vec3 integ = stepRad * (1.0 - stepTrans);

                accumLight += transmittance * integ;
                transmittance *= stepTrans;
                t += baseDt;
            } else {
                // Smooth empty-space acceleration across clear blue sky
                t += baseDt * 1.45;
            }
        }

        // Layer 2: Natural Feathery High-Altitude Cirrus Wisps (organic mare's-tail ice veil)
        #if VOLUMETRIC_CLOUDS == 2
            if (rd.y > 0.04) {
                float tCirrus = intersectCloudShell(rd, CIRRUS_ALT);
                vec3 cp = origin + rd * tCirrus;
                vec2 cuv = rot2D(0.42) * (cp.xz + vec2(time * 24.0, time * 10.0)) * 0.00032;
                vec2 warp1 = vec2(texNoise2D(nTex, cuv * 1.6) - 0.5, texNoise2D(nTex, cuv * 1.6 + vec2(43.1, 19.7)) - 0.5);
                vec2 brush = (cuv + warp1 * 0.48) * vec2(0.72, 1.85);
                float w0 = texNoise2D(nTex, brush);
                float w1 = texNoise2D(nTex, rot2D(0.25) * brush * 2.4 + vec2(12.3, 67.8));
                float w2 = texNoise2D(nTex, brush * 5.2 + vec2(71.5, 33.1));
                float patchMask = smoothstep(0.45, 0.78, texNoise2D(nTex, cuv * 0.65 + vec2(9.2, 51.4)));
                float feather = (w0 * 0.48 + w1 * 0.34 + w2 * 0.18) * patchMask;
                float cAlpha = smoothstep(0.42, 0.76, feather) * smoothstep(0.04, 0.28, rd.y) * 0.24 * (1.0 - rain * 0.82);
                if (cAlpha > 0.002) {
                    vec3 cCol = evaluateCloudRadiance(0.10, 0.05, 0.22, cosTheta, lightRad, skyZenith, skyHorizon, 0.94, dayWeight, sunsetWeight);
                    accumLight += transmittance * cCol * cAlpha;
                    transmittance *= (1.0 - cAlpha * 0.20);
                }
            }
        #endif

        // Seamless atmospheric horizon perspective fade
        float distFade = exp(-max(tNear - 2600.0, 0.0) * 0.00014);
        float elevFade = smoothstep(0.012, 0.15, rd.y);
        float horizMask = saturate(distFade * elevFade);

        accumLight *= horizMask;
        transmittance = mix(1.0, transmittance, horizMask);

        return vec4(max(accumLight, vec3(0.0)), saturate(transmittance));
    #endif
}

#endif

#ifndef SOLIS_CLOUDS_GLSL
#define SOLIS_CLOUDS_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"

// =============================================================================
// SolisShader v1.4.0 Photorealistic Volumetric Cloud Engine
// - True wide cumulus geometry (~1600m horizontal span x 480m height)
// - Correct Minecraft Y-up 3D noise axes (XZ horizontal, Y vertical)
// - 3-octave 3D cauliflower billow sculpting for fluffy, crisp cotton texture
// - Feathery wind-swept high-altitude cirrus streaks
// - 6-step exponential sun self-shadowing + 3-octave Wrenninge multi-scattering
// =============================================================================

const float CLOUD_PLANET_R = 6371000.0;
const float CLOUD_MIN_ALT  = 1120.0;
const float CLOUD_MAX_ALT  = 1600.0;
const float CLOUD_THICK    = CLOUD_MAX_ALT - CLOUD_MIN_ALT; // 480m fair-weather cumulus
const float CIRRUS_ALT     = 5200.0;

// C1-smooth cubic-Hermite hardware-filtered 2D noise via Iris 256x256 noisetex
float texNoise2D(sampler2D nTex, vec2 x) {
    vec2 p = floor(x);
    vec2 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return textureLod(nTex, (p + f + 0.5) / 256.0, 0.0).r;
}

// C1-smooth 3D noise with CORRECT Minecraft Y-up axes (XZ = horizontal, Y = vertical slice)
float texNoise3D(sampler2D nTex, vec3 x) {
    vec3 p = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    vec2 uv0 = (p.xz + vec2(37.0, 17.0) * p.y + f.xz + 0.5) / 256.0;
    vec2 uv1 = (p.xz + vec2(37.0, 17.0) * (p.y + 1.0) + f.xz + 0.5) / 256.0;
    return mix(textureLod(nTex, uv0, 0.0).r, textureLod(nTex, uv1, 0.0).r, f.y);
}

// Multi-octave cauliflower puff FBM (rounded cotton-ball lobes across 3 detail scales)
float cauliflowerFBM(sampler2D nTex, vec3 p, bool highDetail) {
    float n0 = 1.0 - abs(texNoise3D(nTex, p) * 2.0 - 1.0);
    float n1 = 1.0 - abs(texNoise3D(nTex, p * 2.18 + vec3(13.7, 7.1, 21.3)) * 2.0 - 1.0);
    if (!highDetail) {
        return n0 * 0.65 + n1 * 0.35;
    }
    float n2 = texNoise3D(nTex, p * 4.65 + vec3(29.4, 15.8, 41.2));
    return n0 * 0.52 + n1 * 0.32 + n2 * 0.16;
}

// Intersect view ray from planet surface with concentric atmospheric shell
float intersectCloudShell(vec3 rd, float altitude) {
    float r = CLOUD_PLANET_R;
    float R = CLOUD_PLANET_R + altitude;
    float b = r * rd.y;
    float c = r * r - R * R;
    return -b + sqrt(max(b * b - c, 0.0));
}

// Wide, organic fair-weather cumulus coverage map (~1600m banks, rich sky openings)
float sampleCloudCoverage(sampler2D nTex, vec2 xz, float time, float rain) {
    vec2 wind = vec2(time * 18.0, time * 7.5);
    vec2 p = (xz + wind) * 0.00066;

    vec2 warp = vec2(
        texNoise2D(nTex, p * 1.5 + vec2(17.3, 41.2)) - 0.5,
        texNoise2D(nTex, p * 1.5 + vec2(83.1, 12.7)) - 0.5
    );
    vec2 wp = p + warp * 0.58;

    float c0 = texNoise2D(nTex, wp);
    float c1 = texNoise2D(nTex, rot2D(0.62) * wp * 2.15 + vec2(31.4, 19.8));
    float c2 = texNoise2D(nTex, rot2D(1.28) * wp * 4.50 + vec2(7.2, 53.6));

    float raw = c0 * 0.54 + c1 * 0.30 + c2 * 0.16;
    float lo = mix(0.49, 0.29, rain);
    float hi = mix(0.73, 0.57, rain);
    return smoothstep(lo, hi, raw);
}

// Sculpted 3D Cumulus Density: crisp billowy cotton domes, soft flat bases
float sampleCumulusDensity(sampler2D nTex, vec3 sp, float hNorm, float time, float rain, bool highDetail) {
    if (hNorm <= 0.002 || hNorm >= 0.998) return 0.0;

    float cov = sampleCloudCoverage(nTex, sp.xz, time, rain);
    if (cov <= 0.002) return 0.0;

    // Towering cumulus dome height varies naturally with local coverage
    float maxH = mix(0.30, 0.98, pow(cov, 0.62));
    float bottomShape = smoothstep(0.0, 0.18, hNorm);
    float topShape    = smoothstep(maxH, maxH * 0.24, hNorm);
    float density = cov * bottomShape * topShape;

    if (density <= 0.002) return 0.0;

    // 3-octave fluffy cauliflower carving (creates crisp sunlit bumps & wispy silhouettes!)
    vec3 wind3 = vec3(time * 18.0, time * 1.4, time * 7.5);
    vec3 q = (sp + wind3) * vec3(0.0032, 0.0052, 0.0032);

    float erode = 1.0 - cauliflowerFBM(nTex, q, highDetail);
    // Stronger edge carving at mid/top altitudes gives classic painted cumulus puffs
    float edgeMask = mix(0.28, 1.0, pow(saturate(1.0 - density), 1.15));
    float carveWeight = mix(0.42, 0.68, hNorm);
    density -= erode * edgeMask * carveWeight;

    density = max(density, 0.0);
    if (density <= 0.0005) return 0.0;

    // Crisp sunlit crown contrast with gently soft base
    density = pow(density, mix(0.92, 0.55, hNorm));
    return density;
}

// Fast ground cloud shadow projection used in deferred1.fsh
float evaluateCloudShadow(sampler2D nTex, vec3 worldPos, vec3 lightDir, float time, float rain) {
    #if CLOUD_SHADOWS == 0 || VOLUMETRIC_CLOUDS == 0
        return 1.0;
    #else
        if (lightDir.y < 0.08) return 1.0;
        vec2 cloudXZ = worldPos.xz * 7.5 + (lightDir.xz / max(lightDir.y, 0.18)) * (CLOUD_MIN_ALT + 180.0);
        float cov = sampleCloudCoverage(nTex, cloudXZ, time, rain);
        float shadow = exp(-cov * 1.15);
        return mix(0.56, 1.0, saturate(shadow));
    #endif
}

// Physical 3-Octave Wrenninge Multi-Scattering + Silver Lining + Rich Sunset Glow
vec3 evaluateCloudLighting(
    float sunOD,
    float localDensity,
    float cosTheta,
    vec3 sunRad,
    vec3 skyZenith,
    vec3 skyHorizon,
    float hNorm,
    float dayWeight,
    float sunsetWeight
) {
    float phase0 = mix(phaseHG(cosTheta, 0.80), phaseHG(cosTheta, 0.30), 0.42) * 0.82 + phaseHG(cosTheta, -0.22) * 0.18;
    float phase1 = phaseHG(cosTheta, 0.38) * 0.65 + 0.35 * INV_PI * 0.25;
    float phase2 = INV_PI * 0.25;

    // 3 multiple-scattering octaves preserve crisp bright white sunlit billows + sculpted shadows
    float ms0 = exp(-sunOD * 1.00) * phase0;
    float ms1 = exp(-sunOD * 0.35) * phase1 * 0.58;
    float ms2 = exp(-sunOD * 0.13) * phase2 * 0.38;

    float powder = mix(1.0, 1.0 - 0.42 * exp(-localDensity * 3.8), saturate(cosTheta * 0.5 + 0.5));
    // Warm sunset fire-cloud rim boost when sun approaches horizon
    vec3 sunTint = mix(vec3(1.0), vec3(1.35, 0.78, 0.45), sunsetWeight * 0.65);
    vec3 directScatter = (sunRad * sunTint) * ((ms0 * powder + ms1 + ms2) * (0.78 + 0.45 * sunsetWeight));

    // Luminous azure sky top-lighting & cool-blue shadowed undersides
    vec3 ambTop    = mix(skyHorizon, skyZenith, 0.28) * vec3(1.24, 1.27, 1.34) * mix(0.38, 1.18, dayWeight);
    vec3 ambBottom = skyZenith * vec3(0.62, 0.80, 1.15) * mix(0.26, 0.68, dayWeight);
    vec3 sunsetAmb = vec3(0.45, 0.20, 0.28) * (sunsetWeight * 0.42);
    vec3 groundBounce = vec3(0.22, 0.24, 0.18) * (dayWeight * (1.0 - hNorm) * 0.30);

    vec3 ambient = mix(ambBottom, ambTop, smoothstep(0.05, 0.85, hNorm)) + sunsetAmb + groundBounce;
    return directScatter + ambient;
}

// Main Photorealistic Volumetric Cloud Raymarcher (Cumulus + Feathery Cirrus)
vec4 renderVolumetricClouds(
    sampler2D nTex,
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
        if (rd.y <= 0.014 || maxDist < 320.0) {
            return vec4(0.0, 0.0, 0.0, 1.0);
        }

        float tNear = intersectCloudShell(rd, CLOUD_MIN_ALT);
        float tFar  = intersectCloudShell(rd, CLOUD_MAX_ALT);
        float rayLen = min(tFar - tNear, 7200.0);

        bool isDay = sunDir.y > -0.02;
        float dayWeight    = smoothstep(-0.08, 0.22, sunDir.y);
        float sunsetWeight = exp(-pow2((sunDir.y - 0.04) * 7.5));
        vec3 lightDir = isDay ? sunDir : moonDir;
        vec3 lightRad = isDay ? getSunIrradiance(sunDir, rain) : (getMoonIrradiance(moonDir, rain) * 0.72);
        vec3 skyZenith  = getSkyAmbient(vec3(0.0, 1.0, 0.0), sunDir, rain);
        vec3 skyHorizon = getSkyAmbient(vec3(0.0, 0.0, 0.0), sunDir, rain);
        float cosTheta = dot(rd, lightDir);

        int maxSteps = 22;
        int sunSteps = 4;
        bool highDetail = false;
        #if CLOUD_QUALITY == 1
            maxSteps = 30;
            sunSteps = 5;
            highDetail = false;
        #elif CLOUD_QUALITY == 2
            maxSteps = 44;
            sunSteps = 6;
            highDetail = true;
        #elif CLOUD_QUALITY == 3
            maxSteps = 56;
            sunSteps = 6;
            highDetail = true;
        #endif

        // Physical soft-yet-sculpted cumulus extinction
        const float SIGMA_EXT = 0.0155;

        vec3 origin = vec3(cameraPos.x * 7.5, 0.0, cameraPos.z * 7.5);
        float baseDt = rayLen / float(maxSteps);
        float jitter = temporalIGN(pixelPos, frame);
        float t = tNear + baseDt * jitter;

        vec3 accumLight = vec3(0.0);
        float transmittance = 1.0;

        for (int i = 0; i < 56; i++) {
            if (i >= maxSteps || t >= tNear + rayLen || transmittance < 0.015) break;

            vec3 sp = origin + rd * t;
            float alt = length(vec3(sp.x - origin.x, CLOUD_PLANET_R + sp.y, sp.z - origin.z)) - CLOUD_PLANET_R;
            float hNorm = saturate((alt - CLOUD_MIN_ALT) / CLOUD_THICK);

            float dens = sampleCumulusDensity(nTex, sp, hNorm, time, rain, highDetail);

            if (dens > 0.001) {
                // 6-step exponentially growing sun march for crisp 3D cauliflower bump relief
                float sunOD = 0.0;
                float lDist = 22.0;
                float lStep = 22.0;
                for (int j = 0; j < 6; j++) {
                    if (j >= sunSteps) break;
                    vec3 lp = sp + lightDir * (lDist + lStep * (jitter - 0.5) * 0.35);
                    float lAlt = length(vec3(lp.x - origin.x, CLOUD_PLANET_R + lp.y, lp.z - origin.z)) - CLOUD_PLANET_R;
                    if (lAlt >= CLOUD_MAX_ALT) break;
                    float lH = saturate((lAlt - CLOUD_MIN_ALT) / CLOUD_THICK);
                    sunOD += sampleCumulusDensity(nTex, lp, lH, time, rain, j < 3) * (lStep * SIGMA_EXT);
                    lStep *= 1.72;
                    lDist += lStep;
                }

                vec3 stepRad = evaluateCloudLighting(sunOD, dens, cosTheta, lightRad, skyZenith, skyHorizon, hNorm, dayWeight, sunsetWeight);
                float stepExt = dens * SIGMA_EXT * baseDt;
                float stepTrans = exp(-stepExt);
                vec3 integ = stepRad * (1.0 - stepTrans);

                accumLight += transmittance * integ;
                transmittance *= stepTrans;
                t += baseDt;
            } else {
                t += baseDt * 1.35;
            }
        }

        // Layer 2: Straight-Swept Feathery High-Altitude Cirrus Veil (zero wormy curls!)
        #if VOLUMETRIC_CLOUDS == 2
            if (rd.y > 0.04) {
                float tCirrus = intersectCloudShell(rd, CIRRUS_ALT);
                vec3 cp = origin + rd * tCirrus;
                vec2 cuv = rot2D(0.35) * (cp.xz + vec2(time * 24.0, time * 9.0)) * 0.00024;
                vec2 gentleWarp = vec2(texNoise2D(nTex, cuv * 1.2) - 0.5, texNoise2D(nTex, cuv * 1.2 + vec2(43.1, 19.7)) - 0.5);
                vec2 brush = (cuv + gentleWarp * 0.28) * vec2(0.45, 3.8);
                float w0 = texNoise2D(nTex, brush);
                float w1 = texNoise2D(nTex, brush * 2.4 + vec2(12.3, 67.8));
                float w2 = texNoise2D(nTex, brush * 5.2 + vec2(71.5, 33.1));
                float feather = w0 * 0.55 + w1 * 0.30 + w2 * 0.15;
                float cAlpha = smoothstep(0.60, 0.88, feather) * smoothstep(0.04, 0.26, rd.y) * 0.28 * (1.0 - rain * 0.80);
                if (cAlpha > 0.002) {
                    vec3 cCol = evaluateCloudLighting(0.12, 0.22, cosTheta, lightRad, skyZenith, skyHorizon, 0.92, dayWeight, sunsetWeight);
                    accumLight += transmittance * cCol * cAlpha;
                    transmittance *= (1.0 - cAlpha * 0.25);
                }
            }
        #endif

        // Seamless atmospheric horizon fade (zero hard cut line at horizon!)
        float distFade = exp(-max(tNear - 2000.0, 0.0) * 0.00018);
        float elevFade = smoothstep(0.014, 0.16, rd.y);
        float horizMask = saturate(distFade * elevFade);

        accumLight *= horizMask;
        transmittance = mix(1.0, transmittance, horizMask);

        return vec4(max(accumLight, vec3(0.0)), saturate(transmittance));
    #endif
}

#endif

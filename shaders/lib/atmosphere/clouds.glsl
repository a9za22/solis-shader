#ifndef SOLIS_CLOUDS_GLSL
#define SOLIS_CLOUDS_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"

// =============================================================================
// SolisShader v1.3.0 Cinema Volumetric Cloud Engine
// - Hardware-filtered 3D texture noise (noisetex) for smooth, alias-free billows
// - Curved planetary shell (1050m .. 1950m Cumulus + 5000m High Cirrus)
// - Density-weighted cauliflower edge carving + altitude-dependent crown sharpening
// - Empty-space acceleration + 6-step exponential sun self-shadowing
// - 3-octave Wrenninge multi-scattering + silver lining + sky/ground bounce
// =============================================================================

const float CLOUD_PLANET_R = 6371000.0;
const float CLOUD_MIN_ALT  = 1050.0;
const float CLOUD_MAX_ALT  = 1950.0;
const float CLOUD_THICK    = CLOUD_MAX_ALT - CLOUD_MIN_ALT; // 900m towering cumulus
const float CIRRUS_ALT     = 5000.0;

// Fast C1-smooth cubic-Hermite hardware-filtered 2D & 3D noise via Iris 256x256 noisetex
float texNoise2D(sampler2D nTex, vec2 x) {
    vec2 p = floor(x);
    vec2 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return textureLod(nTex, (p + f + 0.5) / 256.0, 0.0).r;
}

float texNoise3D(sampler2D nTex, vec3 x) {
    vec3 p = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    vec2 uv0 = (p.xy + vec2(37.0, 17.0) * p.z + f.xy + 0.5) / 256.0;
    vec2 uv1 = (p.xy + vec2(37.0, 17.0) * (p.z + 1.0) + f.xy + 0.5) / 256.0;
    return mix(textureLod(nTex, uv0, 0.0).r, textureLod(nTex, uv1, 0.0).r, f.z);
}

// Rounded cauliflower billow noise (inverted ridge lobes — fast & organic)
float billow3D(sampler2D nTex, vec3 p) {
    float n1 = 1.0 - abs(texNoise3D(nTex, p) * 2.0 - 1.0);
    float n2 = 1.0 - abs(texNoise3D(nTex, p * 2.13 + vec3(11.3, 5.7, 19.1)) * 2.0 - 1.0);
    return n1 * 0.65 + n2 * 0.35;
}

// Intersect view ray from planet surface with concentric atmospheric shell
float intersectCloudShell(vec3 rd, float altitude) {
    float r = CLOUD_PLANET_R;
    float R = CLOUD_PLANET_R + altitude;
    float b = r * rd.y;
    float c = r * r - R * R;
    return -b + sqrt(max(b * b - c, 0.0));
}

// Properly normalized [0..1] discrete cumulus weather-front coverage map
float sampleCloudCoverage(sampler2D nTex, vec2 xz, float time, float rain) {
    vec2 wind = vec2(time * 16.0, time * 6.5);
    vec2 p = (xz + wind) * 0.0042; // 1 tile (~256 texels) ~ 60 km weather scale

    // Smooth curl-like domain warp breaks regularity into natural drifting cloud banks
    vec2 warp = vec2(
        texNoise2D(nTex, p * 1.45 + vec2(17.3, 41.2)) - 0.5,
        texNoise2D(nTex, p * 1.45 + vec2(83.1, 12.7)) - 0.5
    );
    vec2 wp = p + warp * 1.35;

    float c0 = texNoise2D(nTex, wp);
    float c1 = texNoise2D(nTex, rot2D(0.65) * wp * 2.15 + vec2(31.4, 19.8));
    float c2 = texNoise2D(nTex, rot2D(1.32) * wp * 4.40 + vec2(7.2, 53.6));

    // Stretch contrast cleanly across full [0..1] so distinct fluffy clouds form with blue sky gaps!
    float raw = c0 * 0.58 + c1 * 0.28 + c2 * 0.14;
    float lo = mix(0.47, 0.30, rain);
    float hi = mix(0.70, 0.58, rain);
    return smoothstep(lo, hi, raw);
}

// Sculpted 3D Cumulus Density (dense bright cores, billowy cauliflower crowns, soft flat bases)
float sampleCumulusDensity(sampler2D nTex, vec3 sp, float hNorm, float time, float rain, bool highDetail) {
    if (hNorm <= 0.002 || hNorm >= 0.998) return 0.0;

    float cov = sampleCloudCoverage(nTex, sp.xz, time, rain);
    if (cov <= 0.002) return 0.0;

    // Egg/anvil cumulus vertical profile: crisp flat base, towering rounded crowns
    float density = cov;
    density -= smoothstep(0.18, 1.0, hNorm) * mix(0.72, 0.42, cov);
    density *= smoothstep(0.0, 0.14, hNorm);
    if (density <= 0.002) return 0.0;

    // Density-weighted outer-edge cauliflower carving (preserves dense white cloud interiors!)
    vec3 wind3 = vec3(time * 16.0, time * 1.8, time * 6.5);
    vec3 q = (sp + wind3) * 0.0048;

    float bMacro = 1.0 - billow3D(nTex, q);
    float edgeMask = pow2(saturate(1.0 - density));
    density -= 0.42 * bMacro * edgeMask;

    if (highDetail && density > 0.002) {
        float bFine = 1.0 - billow3D(nTex, q * 2.75 + vec3(0.0, -hNorm * 1.4, 0.0));
        float topBoost = 0.45 + 0.55 * smoothstep(0.15, 0.85, hNorm);
        density -= 0.24 * bFine * edgeMask * topBoost;
    }

    density = max(density, 0.0);
    if (density <= 0.0005) return 0.0;

    // Sharpen upper cloud crowns into crisp painted cumulus puffs while keeping bases gently soft
    float crownSharp = mix(0.85, 0.46, hNorm);
    density = pow(density, crownSharp);
    density *= (0.18 + 0.82 * smoothstep(0.08, 0.52, hNorm));

    return density;
}

// Fast ground cloud shadow projection used in deferred1.fsh
float evaluateCloudShadow(sampler2D nTex, vec3 worldPos, vec3 lightDir, float time, float rain) {
    #if CLOUD_SHADOWS == 0 || VOLUMETRIC_CLOUDS == 0
        return 1.0;
    #else
        if (lightDir.y < 0.08) return 1.0;
        vec2 cloudXZ = worldPos.xz * 7.5 + (lightDir.xz / max(lightDir.y, 0.18)) * (CLOUD_MIN_ALT + 220.0);
        float cov = sampleCloudCoverage(nTex, cloudXZ, time, rain);
        float shadow = exp(-cov * 1.35);
        return mix(0.52, 1.0, saturate(shadow));
    #endif
}

// Physical 3-Octave Wrenninge Multi-Scattering + Silver Lining + Sky/Ground Bounce
vec3 evaluateCloudLighting(
    float sunOD,
    float localDensity,
    float cosTheta,
    vec3 sunRad,
    vec3 skyZenith,
    vec3 skyHorizon,
    float hNorm,
    float dayWeight
) {
    // Forward silver-lining peak + mid-scatter + back-scatter lobe
    float phase0 = mix(phaseHG(cosTheta, 0.84), phaseHG(cosTheta, 0.35), 0.38) * 0.80 + phaseHG(cosTheta, -0.22) * 0.20;
    float phase1 = phaseHG(cosTheta, 0.42) * 0.70 + 0.30 * INV_PI * 0.25;
    float phase2 = INV_PI * 0.25;

    // 3 multiple-scattering octaves keep thick clouds luminous pearl-white instead of muddy grey!
    float ms0 = exp(-sunOD * 1.00) * phase0;
    float ms1 = exp(-sunOD * 0.32) * phase1 * 0.58;
    float ms2 = exp(-sunOD * 0.10) * phase2 * 0.34;

    // Soft Beer-Powder dark-edge lift when looking toward sun
    float powder = mix(1.0, 1.0 - 0.55 * exp(-localDensity * 3.8), saturate(cosTheta * 0.5 + 0.5));
    vec3 directScatter = sunRad * ((ms0 * powder + ms1 + ms2) * 0.72);

    // Rich azure sky top-lighting & sculpted cool-blue undersides (plus warm ground bounce)
    vec3 ambTop    = mix(skyHorizon, skyZenith, 0.35) * vec3(1.22, 1.25, 1.30) * mix(0.35, 1.05, dayWeight);
    vec3 ambBottom = skyZenith * vec3(0.58, 0.76, 1.12) * mix(0.22, 0.58, dayWeight);
    vec3 groundBounce = vec3(0.20, 0.22, 0.17) * (dayWeight * (1.0 - hNorm) * 0.32);

    vec3 ambient = mix(ambBottom, ambTop, smoothstep(0.05, 0.88, hNorm)) + groundBounce;
    return directScatter + ambient;
}

// Main Cinema Volumetric Cloud Raymarcher (Cumulus + High Cirrus)
// Returns vec4(inScatteredRadiance.rgb, transmittance)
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
        if (rd.y <= 0.008 || maxDist < 320.0) {
            return vec4(0.0, 0.0, 0.0, 1.0);
        }

        float tNear = intersectCloudShell(rd, CLOUD_MIN_ALT);
        float tFar  = intersectCloudShell(rd, CLOUD_MAX_ALT);
        float rayLen = min(tFar - tNear, 12000.0);

        bool isDay = sunDir.y > -0.02;
        float dayWeight = smoothstep(-0.08, 0.22, sunDir.y);
        vec3 lightDir = isDay ? sunDir : moonDir;
        vec3 lightRad = isDay ? getSunIrradiance(sunDir, rain) : (getMoonIrradiance(moonDir, rain) * 0.85);
        vec3 skyZenith  = getSkyAmbient(vec3(0.0, 1.0, 0.0), sunDir, rain);
        vec3 skyHorizon = getSkyAmbient(vec3(0.0, 0.0, 0.0), sunDir, rain);
        float cosTheta = dot(rd, lightDir);

        int maxSteps = 20;
        int sunSteps = 4;
        bool highDetail = false;
        #if CLOUD_QUALITY == 1
            maxSteps = 28;
            sunSteps = 5;
            highDetail = false;
        #elif CLOUD_QUALITY == 2
            maxSteps = 40;
            sunSteps = 6;
            highDetail = true;
        #elif CLOUD_QUALITY == 3
            maxSteps = 56;
            sunSteps = 6;
            highDetail = true;
        #endif

        // Physical cumulus extinction coefficient (bold opaque sunlit puffs!)
        const float SIGMA_EXT = 0.058;

        vec3 origin = vec3(cameraPos.x * 7.5, 0.0, cameraPos.z * 7.5);
        float baseDt = rayLen / float(maxSteps);
        float jitter = temporalIGN(pixelPos, frame);
        float t = tNear + baseDt * jitter;

        vec3 accumLight = vec3(0.0);
        float transmittance = 1.0;

        for (int i = 0; i < 56; i++) {
            if (i >= maxSteps || t >= tNear + rayLen || transmittance < 0.01) break;

            vec3 sp = origin + rd * t;
            float alt = length(vec3(sp.x - origin.x, CLOUD_PLANET_R + sp.y, sp.z - origin.z)) - CLOUD_PLANET_R;
            float hNorm = saturate((alt - CLOUD_MIN_ALT) / CLOUD_THICK);

            // Fast empty-space check via 2D coverage before doing 3D billow evaluation
            float dens = sampleCumulusDensity(nTex, sp, hNorm, time, rain, highDetail);

            if (dens > 0.001) {
                // 6-step exponentially-growing sun-ray march captures micro-puffs AND macro cloud shadows!
                float sunOD = 0.0;
                float lDist = 26.0;
                float lStep = 26.0;
                for (int j = 0; j < 6; j++) {
                    if (j >= sunSteps) break;
                    vec3 lp = sp + lightDir * (lDist + lStep * (jitter - 0.5) * 0.4);
                    float lAlt = length(vec3(lp.x - origin.x, CLOUD_PLANET_R + lp.y, lp.z - origin.z)) - CLOUD_PLANET_R;
                    if (lAlt >= CLOUD_MAX_ALT) break;
                    float lH = saturate((lAlt - CLOUD_MIN_ALT) / CLOUD_THICK);
                    sunOD += sampleCumulusDensity(nTex, lp, lH, time, rain, j < 2) * (lStep * SIGMA_EXT);
                    lStep *= 1.85;
                    lDist += lStep;
                }

                vec3 stepRad = evaluateCloudLighting(sunOD, dens, cosTheta, lightRad, skyZenith, skyHorizon, hNorm, dayWeight);
                float stepExt = dens * SIGMA_EXT * baseDt;
                float stepTrans = exp(-stepExt);
                vec3 integ = stepRad * (1.0 - stepTrans);

                accumLight += transmittance * integ;
                transmittance *= stepTrans;
                t += baseDt;
            } else {
                // Empty sky accelerates smoothly by 1.35x so cloud interiors get tighter precision
                t += baseDt * 1.35;
            }
        }

        // Layer 2: Delicate Wind-Sheared High-Altitude Cirrus Streaks
        #if VOLUMETRIC_CLOUDS == 2
            if (rd.y > 0.03) {
                float tCirrus = intersectCloudShell(rd, CIRRUS_ALT);
                vec3 cp = origin + rd * tCirrus;
                vec2 cuv = (cp.xz + vec2(time * 24.0, time * 9.0)) * 0.0011;
                vec2 cWarp = vec2(texNoise2D(nTex, cuv * 1.8), texNoise2D(nTex, cuv * 1.8 + vec2(43.1, 19.7))) - 0.5;
                vec2 stretched = (cuv + cWarp * 1.15) * vec2(0.85, 3.4);
                float w1 = texNoise2D(nTex, stretched);
                float w2 = texNoise2D(nTex, stretched * 2.35 + vec2(12.3, 67.8));
                float wisps = w1 * 0.65 + w2 * 0.35;
                float cAlpha = smoothstep(0.58, 0.85, wisps) * smoothstep(0.03, 0.25, rd.y) * 0.34 * (1.0 - rain * 0.78);
                if (cAlpha > 0.002) {
                    vec3 cCol = evaluateCloudLighting(0.14, 0.25, cosTheta, lightRad, skyZenith, skyHorizon, 0.92, dayWeight);
                    accumLight += transmittance * cCol * cAlpha;
                    transmittance *= (1.0 - cAlpha * 0.32);
                }
            }
        #endif

        // Smooth aerial-perspective distance blend into horizon sky dome (zero hard edge)
        vec3 horizonSky = evaluateOverworldSky(rd, sunDir, moonDir, rain, time, false);
        float distFade = exp(-max(tNear - 2800.0, 0.0) * 0.000085);
        float elevFade = smoothstep(0.008, 0.10, rd.y);
        float aerialMask = saturate(distFade * elevFade);

        accumLight = mix(horizonSky * (1.0 - transmittance), accumLight, aerialMask);
        transmittance = mix(1.0, transmittance, elevFade);

        return vec4(max(accumLight, vec3(0.0)), saturate(transmittance));
    #endif
}

#endif

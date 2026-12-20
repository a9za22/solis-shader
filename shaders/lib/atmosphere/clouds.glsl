#ifndef SOLIS_CLOUDS_GLSL
#define SOLIS_CLOUDS_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"

// =============================================================================
// Curved-Atmosphere Multi-Scattering Volumetric Clouds
// Inspired by Horizon Zero Dawn / Photon / Bliss:
//   - Spherical planetary shell (1350m .. 2450m) for natural horizon foreshortening
//   - Perlin-Worley cauliflower cumulus sculpting with curl domain warp
//   - 3-octave Wrenninge multi-scattering (snow-white sunlit tops + azure undersides)
//   - High-altitude wispy Cirrus layer + real-time ground cloud shadows
// =============================================================================

const float CLOUD_PLANET_R = 6371000.0;
const float CLOUD_MIN_ALT  = 1350.0;
const float CLOUD_MAX_ALT  = 2450.0;
const float CIRRUS_ALT     = 5200.0;

// Intersect view ray from virtual Earth surface with concentric atmospheric sphere
float intersectAtmosphereSphere(vec3 rd, float altitude) {
    float r = CLOUD_PLANET_R;
    float R = CLOUD_PLANET_R + altitude;
    float b = r * rd.y;
    float c = r * r - R * R;
    float disc = max(b * b - c, 0.0);
    return -b + sqrt(disc);
}

// 2D domain-warped cumulus coverage field
float sampleCloudCoverage(vec2 xz, float time, float rain) {
    vec2 wind = vec2(time * 14.0, time * 5.5);
    vec2 p = (xz + wind) * 0.000185;

    // Gentle curl-like warp breaks up regular patterns into natural weather fronts
    vec2 warp = vec2(fbm2D(p * 1.7 + vec2(3.1, 7.4), 2), fbm2D(p * 1.7 + vec2(11.8, 2.3), 2)) - 0.5;
    float macro = fbm2D(p + warp * 0.42, 4);
    float sub   = fbm2D(p * 2.6 - warp * 0.25 + vec2(4.2, 8.9), 3);

    float raw = macro * 0.72 + sub * 0.28;
    float threshold = mix(0.51, 0.34, rain);
    return smoothstep(threshold, threshold + 0.28, raw);
}

// Full 3D cauliflower cumulus density at atmospheric point (xz in meters, hNorm in [0..1])
float sampleCumulus3D(vec3 p, float hNorm, float time, float rain, bool highDetail) {
    if (hNorm <= 0.001 || hNorm >= 0.999) return 0.0;

    float cov = sampleCloudCoverage(p.xz, time, rain);
    if (cov <= 0.002) return 0.0;

    // Sculpted cumulus altitude profile: flat crisp base, rounded towering dome tops
    float bottomRound = smoothstep(0.0, 0.16, hNorm);
    float topRound    = smoothstep(1.0, 0.35 + 0.38 * cov, hNorm);
    float baseDensity = cov * bottomRound * topRound;

    if (baseDensity <= 0.002) return 0.0;

    // Carve cauliflower billow lobes with 3D inverted Worley + FBM erosion
    vec3 wind3 = vec3(time * 14.0, time * 1.2, time * 5.5);
    vec3 q = (p + wind3) * 0.00135;

    float billow = worley3D(q);
    float erodeStrength = mix(0.24, 0.52, hNorm);
    float shaped = saturate(baseDensity - (1.0 - billow) * erodeStrength);

    if (highDetail && shaped > 0.002) {
        float fineBillow = valueNoise3D(q * 3.1 + vec3(0.0, -hNorm * 1.2, 0.0));
        shaped = saturate(shaped - (1.0 - fineBillow) * 0.22 * (0.3 + 0.7 * hNorm));
    }

    return shaped * mix(0.0095, 0.0155, rain);
}

// Fast ground cloud shadow projection onto Overworld terrain
float evaluateCloudShadow(vec3 worldPos, vec3 lightDir, float time, float rain) {
    #if CLOUD_SHADOWS == 0 || VOLUMETRIC_CLOUDS == 0
        return 1.0;
    #else
        if (lightDir.y < 0.08) return 1.0;
        // Project player world XZ along sunlight onto virtual cloud altitude (scaled 8x to world)
        vec2 cloudXZ = worldPos.xz * 7.5 + (lightDir.xz / max(lightDir.y, 0.18)) * (CLOUD_MIN_ALT + 260.0);
        float cov = sampleCloudCoverage(cloudXZ, time, rain);
        float shadow = exp(-cov * 1.45);
        return mix(0.48, 1.0, saturate(shadow));
    #endif
}

// 3-Octave Wrenninge Multiple-Scattering Phase + Beer-Lambert Integration
vec3 evaluateCloudMultiScatter(float sunOD, float cosTheta, vec3 sunRad, vec3 skyAmb, float hNorm) {
    float g1 = 0.78;
    float g2 = -0.24;

    float scatter = 0.0;
    float amp = 1.0;
    float extScale = 1.0;
    float phaseScale = 1.0;

    for (int oct = 0; oct < 3; oct++) {
        float p1 = phaseHG(cosTheta, g1 * phaseScale);
        float p2 = phaseHG(cosTheta, g2 * phaseScale);
        float phase = mix(p1, p2, 0.28);
        scatter += amp * exp(-sunOD * extScale) * (0.55 + 2.15 * phase);
        amp *= 0.52;
        extScale *= 0.38;
        phaseScale *= 0.55;
    }

    // Crisp luminous white-gold sunlit tops, soft cerulean-blue shadowed bases
    vec3 directTerm = sunRad * (scatter * 0.34);
    vec3 ambTop     = skyAmb * vec3(1.25, 1.28, 1.35) * 1.15;
    vec3 ambBottom  = skyAmb * vec3(0.65, 0.78, 1.05) * 0.65;
    vec3 ambientTerm = mix(ambBottom, ambTop, smoothstep(0.05, 0.85, hNorm));

    return directTerm + ambientTerm;
}

// Raymarch Spherical Multi-Layer Volumetric Clouds (Cumulus + High Cirrus)
// Returns vec4(inScatteredRadiance.rgb, transmittance)
vec4 renderVolumetricClouds(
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
        if (rd.y <= 0.008) {
            return vec4(0.0, 0.0, 0.0, 1.0);
        }

        // Only draw distant atmospheric clouds behind foreground terrain
        if (maxDist < 320.0) {
            return vec4(0.0, 0.0, 0.0, 1.0);
        }

        float tNear = intersectAtmosphereSphere(rd, CLOUD_MIN_ALT);
        float tFar  = intersectAtmosphereSphere(rd, CLOUD_MAX_ALT);
        float rayLen = min(tFar - tNear, 14000.0);

        bool isDay = sunDir.y > -0.02;
        vec3 lightDir = isDay ? sunDir : moonDir;
        vec3 lightRad = isDay ? getSunIrradiance(sunDir, rain) : getMoonIrradiance(moonDir, rain);
        vec3 skyAmb   = getSkyAmbient(vec3(0.0, 1.0, 0.0), sunDir, rain);
        float cosTheta = dot(rd, lightDir);

        int steps = 16;
        bool highDetail = false;
        #if CLOUD_QUALITY == 1
            steps = 24;
            highDetail = false;
        #elif CLOUD_QUALITY == 2
            steps = 32;
            highDetail = true;
        #elif CLOUD_QUALITY == 3
            steps = 44;
            highDetail = true;
        #endif

        vec3 origin = vec3(cameraPos.x * 7.5, 0.0, cameraPos.z * 7.5);
        float dt = rayLen / float(steps);
        float jitter = temporalIGN(pixelPos, frame);

        vec3 accumLight = vec3(0.0);
        float transmittance = 1.0;

        for (int i = 0; i < 44; i++) {
            if (i >= steps || transmittance < 0.015) break;

            float t = tNear + (float(i) + jitter) * dt;
            vec3 sp = origin + rd * t;
            // Compute true curved altitude above virtual Earth sphere
            float alt = length(vec3(sp.x - origin.x, CLOUD_PLANET_R + sp.y, sp.z - origin.z)) - CLOUD_PLANET_R;
            float hNorm = saturate((alt - CLOUD_MIN_ALT) / (CLOUD_MAX_ALT - CLOUD_MIN_ALT));

            float dens = sampleCumulus3D(sp, hNorm, time, rain, highDetail);
            if (dens > 0.00008) {
                // 4-step sun-marching optical depth for sculpted volumetric self-shadowing
                float sunOD = 0.0;
                float lStep = 140.0;
                for (int j = 0; j < 4; j++) {
                    vec3 lp = sp + lightDir * (lStep * (float(j) + 0.65));
                    float lAlt = length(vec3(lp.x - origin.x, CLOUD_PLANET_R + lp.y, lp.z - origin.z)) - CLOUD_PLANET_R;
                    float lH = saturate((lAlt - CLOUD_MIN_ALT) / (CLOUD_MAX_ALT - CLOUD_MIN_ALT));
                    sunOD += sampleCumulus3D(lp, lH, time, rain, false) * lStep;
                    lStep *= 1.65;
                }

                // Powder effect brightens sunlit cloud rims softly
                float powder = 1.0 - 0.45 * exp(-dens * dt * 2.2);
                vec3 stepRad = evaluateCloudMultiScatter(sunOD, cosTheta, lightRad, skyAmb, hNorm) * powder;

                float stepTrans = exp(-dens * dt);
                vec3 integ = stepRad * (1.0 - stepTrans);
                accumLight += transmittance * integ;
                transmittance *= stepTrans;
            }
        }

        // Layer 2: Silky High-Altitude Cirrus Wisps
        #if VOLUMETRIC_CLOUDS == 2
            if (rd.y > 0.025) {
                float tCirrus = intersectAtmosphereSphere(rd, CIRRUS_ALT);
                vec3 cp = origin + rd * tCirrus;
                vec2 cuv = (cp.xz + vec2(time * 22.0, time * 8.0)) * 0.000048;
                vec2 cWarp = vec2(fbm2D(cuv * 2.3, 3), fbm2D(cuv * 2.3 + vec2(5.2, 1.7), 3)) - 0.5;
                float streak = fbm2D((cuv + cWarp * 0.55) * vec2(1.0, 3.2), 4);
                float cAlpha = smoothstep(0.56, 0.86, streak) * smoothstep(0.025, 0.24, rd.y) * 0.34 * (1.0 - rain * 0.75);
                if (cAlpha > 0.002) {
                    vec3 cCol = evaluateCloudMultiScatter(0.18, cosTheta, lightRad, skyAmb, 0.9);
                    accumLight += transmittance * cCol * cAlpha;
                    transmittance *= (1.0 - cAlpha * 0.35);
                }
            }
        #endif

        // Smooth atmospheric horizon aerial perspective blend into sky dome
        vec3 horizonSky = evaluateOverworldSky(rd, sunDir, moonDir, rain, time, false);
        float distFade = exp(-tNear * 0.000042);
        float elevFade = smoothstep(0.008, 0.11, rd.y);
        float blendMask = saturate(distFade * elevFade);

        // Softly tint very distant horizon clouds toward sky horizon color
        accumLight = mix(horizonSky * (1.0 - transmittance), accumLight, blendMask);
        transmittance = mix(1.0, transmittance, elevFade);

        return vec4(max(accumLight, vec3(0.0)), saturate(transmittance));
    #endif
}

#endif

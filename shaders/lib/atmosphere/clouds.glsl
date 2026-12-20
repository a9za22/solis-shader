#ifndef SOLIS_CLOUDS_GLSL
#define SOLIS_CLOUDS_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"

// Volumetric Cumulus Layer altitudes (meters above Y=0)
const float CLOUD_BASE_Y   = 185.0;
const float CLOUD_TOP_Y    = 265.0;
const float CIRRUS_Y       = 420.0;

// Sample 3D cumulus cloud density at world position p
float sampleCumulusDensity(vec3 p, float time, float rain, bool highDetail) {
    float hNorm = saturate((p.y - CLOUD_BASE_Y) / (CLOUD_TOP_Y - CLOUD_BASE_Y));
    if (hNorm <= 0.0 || hNorm >= 1.0) return 0.0;

    // Rounded puffy height profile (flat base, billowy dome top)
    float heightProfile = smoothstep(0.0, 0.18, hNorm) * smoothstep(1.0, 0.52, hNorm);

    vec3 wind = vec3(time * 2.4, 0.0, time * 1.1);
    vec3 wp = (p + wind) * 0.0022;

    float coverage = mix(0.47, 0.72, rain);
    float baseShape = fbm2D(wp.xz, 4);
    float density = smoothstep(1.0 - coverage, 1.0 - coverage + 0.34, baseShape) * heightProfile;

    if (density <= 0.002) return 0.0;

    // Carve billowy edges with 3D Worley / FBM erosion
    if (highDetail) {
        float detail = fbm3D(wp * vec3(4.2, 3.2, 4.2) + vec3(0.0, time * 0.015, 0.0), 3);
        density = saturate(density - (1.0 - detail) * 0.38 * (0.45 + 0.55 * hNorm));
    } else {
        float detail = valueNoise3D(wp * vec3(3.8, 2.8, 3.8));
        density = saturate(density - (1.0 - detail) * 0.30);
    }

    return density * mix(0.068, 0.105, rain);
}

// Fast ground cloud shadow projection used in deferred1.fsh
float evaluateCloudShadow(vec3 worldPos, vec3 lightDir, float time, float rain) {
    #if CLOUD_SHADOWS == 0 || VOLUMETRIC_CLOUDS == 0
        return 1.0;
    #else
        if (lightDir.y < 0.08) return 1.0;
        float t = (CLOUD_BASE_Y + 26.0 - worldPos.y) / max(lightDir.y, 0.15);
        if (t < 0.0) return 1.0;

        vec3 hitPos = worldPos + lightDir * t;
        float d = sampleCumulusDensity(hitPos, time, rain, false);
        float shadow = exp(-d * 24.0);
        return mix(0.42, 1.0, saturate(shadow));
    #endif
}

// Raymarch multi-layer volumetric clouds (Cumulus + High Cirrus)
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
        if (rd.y <= 0.015 && cameraPos.y < CLOUD_BASE_Y) {
            return vec4(0.0, 0.0, 0.0, 1.0);
        }

        // Compute plane intersection distances for cumulus slab
        float invY = 1.0 / (abs(rd.y) < 1e-4 ? 1e-4 : rd.y);
        float t0 = (CLOUD_BASE_Y - cameraPos.y) * invY;
        float t1 = (CLOUD_TOP_Y  - cameraPos.y) * invY;
        float tNear = max(min(t0, t1), 0.0);
        float tFar  = min(max(t0, t1), min(maxDist, 1800.0));

        vec3 lightDir = (sunDir.y > -0.04) ? sunDir : moonDir;
        vec3 directLight = (sunDir.y > -0.04) ? getSunIrradiance(sunDir, rain) : getMoonIrradiance(moonDir, rain);
        vec3 skyAmb = getSkyAmbient(vec3(0.0, 1.0, 0.0), sunDir, rain);

        float cosTheta = dot(rd, lightDir);
        // Dual-lobe Henyey-Greenstein phase (bright forward silver lining + soft backward bounce)
        float phase = mix(phaseHG(cosTheta, 0.72), phaseHG(cosTheta, -0.22), 0.35);

        int steps = 10;
        bool highDetail = false;
        #if CLOUD_QUALITY == 1
            steps = 16;
            highDetail = false;
        #elif CLOUD_QUALITY == 2
            steps = 24;
            highDetail = true;
        #elif CLOUD_QUALITY == 3
            steps = 36;
            highDetail = true;
        #endif

        vec3 accumLight = vec3(0.0);
        float transmittance = 1.0;

        if (tFar > tNear + 1.0) {
            float dt = (tFar - tNear) / float(steps);
            float jitter = temporalIGN(pixelPos, frame);
            float t = tNear + dt * jitter;

            for (int i = 0; i < 36; i++) {
                if (i >= steps || transmittance < 0.02) break;

                vec3 samplePos = cameraPos + rd * t;
                float dens = sampleCumulusDensity(samplePos, time, rain, highDetail);

                if (dens > 0.0005) {
                    // 3-step light transmittance toward sun/moon for volumetric self-shadowing
                    float lightOD = 0.0;
                    lightOD += sampleCumulusDensity(samplePos + lightDir * 14.0, time, rain, false) * 14.0;
                    lightOD += sampleCumulusDensity(samplePos + lightDir * 36.0, time, rain, false) * 22.0;
                    lightOD += sampleCumulusDensity(samplePos + lightDir * 72.0, time, rain, false) * 36.0;

                    // Multi-scattering energy conservation approximation (Wrenninge / Frostbite)
                    float beer1 = exp(-lightOD * 1.15);
                    float beer2 = exp(-lightOD * 0.28) * 0.45;
                    float powder = 1.0 - exp(-dens * dt * 2.4);
                    float sunAtten = max(beer1, beer2) * mix(0.65, 1.15, powder);

                    float heightFrac = saturate((samplePos.y - CLOUD_BASE_Y) / (CLOUD_TOP_Y - CLOUD_BASE_Y));
                    vec3 ambientTerm = skyAmb * mix(0.55, 1.25, heightFrac);
                    vec3 stepRadiance = directLight * (sunAtten * (0.55 + 1.85 * phase)) + ambientTerm * 0.85;

                    float stepTrans = exp(-dens * dt);
                    vec3 integScatter = (stepRadiance - stepRadiance * stepTrans);
                    accumLight += transmittance * integScatter;
                    transmittance *= stepTrans;
                }

                t += dt;
            }
        }

        // Layer 2: High wispy Cirrus clouds (VOLUMETRIC_CLOUDS == 2)
        #if VOLUMETRIC_CLOUDS == 2
            if (rd.y > 0.03 && maxDist > 900.0) {
                float tCirrus = (CIRRUS_Y - cameraPos.y) / rd.y;
                if (tCirrus > 0.0 && tCirrus < 6500.0) {
                    vec3 cPos = cameraPos + rd * tCirrus;
                    vec2 uv = (cPos.xz + vec2(time * 3.8, time * 1.6)) * 0.00055;
                    float warp = fbm2D(uv * 2.1, 3);
                    float wispy = fbm2D(uv * vec2(1.0, 2.8) + vec2(warp * 0.65), 4);
                    float cirrusAlpha = smoothstep(0.54, 0.86, wispy) * smoothstep(0.03, 0.22, rd.y) * 0.38 * (1.0 - rain * 0.7);
                    vec3 cirrusCol = directLight * (0.45 + 0.95 * phase) + skyAmb * 0.8;
                    accumLight += transmittance * cirrusCol * cirrusAlpha;
                    transmittance *= (1.0 - cirrusAlpha * 0.45);
                }
            }
        #endif

        // Smooth atmospheric horizon blend so distant clouds dissolve seamlessly into sky
        float horizFade = smoothstep(0.015, 0.14, rd.y);
        accumLight *= horizFade;
        transmittance = mix(1.0, transmittance, horizFade);

        return vec4(accumLight, saturate(transmittance));
    #endif
}

#endif

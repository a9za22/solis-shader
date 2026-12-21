#ifndef SOLIS_CLOUDS_GLSL
#define SOLIS_CLOUDS_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"

// =============================================================================
// SolisShader v1.7.0 Sculpted Nubis-Inspired 128^3 Volumetric & Cirrus Clouds
// - 128^3 seamless Perlin-Worley base + 32^3 10x high-freq Worley detail volume
// - Uniform elevation-adaptive raymarcher (zero stipple/stair-step edge tearing)
// - Outscatter/powder + dual-lobe HG + hyperbolic multi-scatter + deep sky AO
// - 512^2 golden-angle anisotropic fibrous planar cirrus with sun self-shadowing
// - Backward-compatible evaluateCloudShadow & renderVolumetricClouds signatures
// =============================================================================

const float CLOUD_PLANET_R   = 6371000.0;
const float CIRRUS_ALT       = 6000.0;
const float CLOUD_BASE_SCALE = 0.00058;
const float CLOUD_DET_SCALE  = 0.0060;   // Sharper ~10.3x detail-to-base ratio for crisp sculptural rims

float cloudRemap(float val, float oldMin, float oldMax, float newMin, float newMax) {
    return newMin + ((val - oldMin) / max(oldMax - oldMin, 1e-5)) * (newMax - newMin);
}

float cloudCurveTop(float x) {
    float k = 1.0 - x;
    return 1.0 - k * k;
}

float cloudSCurve(float x) {
    return x * x * (3.0 - 2.0 * x);
}

// Isotropic 4x4 Bayer matrix (zero directional 85-degree comb stripes!)
float cloudBayer4x4(ivec2 p) {
    int idx = ((p.y & 3) << 2) | (p.x & 3);
    const float m[16] = float[16](
         0.0,  8.0,  2.0, 10.0,
        12.0,  4.0, 14.0,  6.0,
         3.0, 11.0,  1.0,  9.0,
        15.0,  7.0, 13.0,  5.0
    );
    return (m[idx] + 0.5) * 0.0625;
}

// Ray-sphere intersection against atmospheric shell centered at (0, -R, 0)
vec2 intersectSphereShell(float camAlt, vec3 rd, float shellAlt) {
    float r = CLOUD_PLANET_R + camAlt;
    float R = CLOUD_PLANET_R + shellAlt;
    float b = r * rd.y;
    float c = r * r - R * R;
    float disc = b * b - c;
    if (disc < 0.0) return vec2(-1.0);
    float sq = sqrt(disc);
    return vec2(-b - sq, -b + sq);
}

float intersectCloudShell(vec3 rd, float altitude) {
    return max(intersectSphereShell(0.0, rd, altitude).y, 0.0);
}

// Fast quadratic Taylor altitude above spherical Earth (<0.5m error over 15km, zero sqrt!)
float fastCloudAlt(vec3 sp, vec3 origin) {
    vec2 dxz = sp.xz - origin.xz;
    return sp.y + dot(dxz, dxz) * (0.5 / CLOUD_PLANET_R);
}

// 1-tap hardware-bilinear Macro Weather Map (.x = coverage front, .y = cloud type)
vec2 sampleWeatherLUT(sampler2D weatherTex, vec2 xz, float time, float rain) {
    vec2 wind = vec2(time * 8.5, -time * 3.4);
    vec2 uv = (xz + wind) * 0.000095;
    vec2 w = textureLod(weatherTex, uv, 0.0).rg;

    float lo = mix(0.32, 0.14, rain);
    float hi = mix(0.72, 0.48, rain);
    float coverage  = smoothstep(lo, hi, w.x);
    float cloudType = smoothstep(0.24, 0.78, w.y);
    return vec2(coverage, cloudType);
}

// Fast 1-tap ground cloud shadow projection used in deferred1.fsh
float evaluateCloudShadow(sampler2D weatherTex, vec3 worldPos, vec3 lightDir, float time, float rain) {
    #if CLOUD_SHADOWS == 0 || VOLUMETRIC_CLOUDS == 0
        return 1.0;
    #else
        if (lightDir.y < 0.06) return 1.0;
        vec2 cloudXZ = worldPos.xz * 1.6 + (lightDir.xz / max(lightDir.y, 0.16)) * 680.0;
        float cov = sampleWeatherLUT(weatherTex, cloudXZ, time, rain).x;
        return mix(0.46, 1.0, exp(-cov * 1.35));
    #endif
}

// Monumental sculpted 3D cumulus density evaluator returning vec2(baseDensity, detailedDensity)
vec2 sampleCumulusDensity(
    sampler2D weatherTex,
    sampler3D shapeTex3D,
    sampler3D detailTex3D,
    vec3 sp,
    float hNorm,
    float time,
    float rain,
    bool withDetail
) {
    if (hNorm <= 0.002 || hNorm >= 0.998) return vec2(0.0);

    vec3 wind = vec3(time * 8.5, 0.0, -time * 3.4);
    vec3 shearPos = sp + vec3(hNorm * 75.0, 0.0, -hNorm * 30.0) + wind;

    // 1. Macro Weather + 3D low-frequency coverage variation (monumental sweeping banks + open azure sky)
    vec2 wLUT = textureLod(weatherTex, (sp.xz + wind.xz) * 0.000076, 0.0).rg;
    float cov3D = textureLod(shapeTex3D, shearPos * vec3(5.8e-5, -1.0e-5, 5.8e-5) + vec3(0.42, 0.15, 0.68), 0.0).r;
    float macroField = mix(wLUT.x, cov3D, 0.42);
    float coverageGate = mix(smoothstep(0.74, 0.38, macroField), smoothstep(0.60, 0.24, macroField), rain);
    coverageGate = coverageGate * mix(0.92, 0.56, rain) + mix(0.06, 0.0, rain);

    // Early out on broad clear sky regions before sampling base 128^3 volume
    if (coverageGate > 0.92) return vec2(0.0);

    // 2. Base 128^3 Perlin-Worley cumulus dome shape
    vec4 baseTex = textureLod(shapeTex3D, shearPos * CLOUD_BASE_SCALE, 0.0);
    float lowWorley = dot(baseTex.gba, vec3(0.44, 0.34, 0.22)); // Inverted Worley (1 at puff center, 0 at seam)
    float baseDensity = saturate(cloudRemap(baseTex.r, (1.0 - lowWorley) * 0.48 - 0.12, 0.96, 0.0, 1.0));

    // Bulbous anvil / marshmallow dome vertical profile
    float shapeProfile = cloudCurveTop(saturate(1.0 - hNorm)) * 0.44
                       + cloudSCurve(saturate(1.16 - hNorm * 1.38)) * 0.56;
    baseDensity *= shapeProfile * (sqrt(saturate(hNorm * 2.8)) * 0.24 + 0.76);
    baseDensity *= mix(1.0, cloudCurveTop(saturate(hNorm * 3.0)), rain);

    // Carve sweeping isolated banks via macro coverage gate
    baseDensity = saturate(cloudRemap(baseDensity, coverageGate * 0.72, 1.0, 0.0, 1.0));

    // Gentle crown reinforcement capped below 1.0 so subtractive detail carving stays active everywhere
    baseDensity *= (cloudSCurve(saturate(hNorm * 1.75 - 0.68)) * 1.05 + 0.95) * cloudCurveTop(saturate(hNorm * 2.4));
    baseDensity = min(baseDensity, 0.86);

    if (baseDensity <= 1e-4) return vec2(0.0);

    float detailedDensity = baseDensity;

    // 3. Moderate subtractive curl-warped Worley cauliflower carving (sculpted without shredding to dust!)
    if (withDetail) {
        float curlVal = (wLUT.y - 0.5) * 2.0;
        vec3 curlOff = vec3(curlVal, 0.35 * curlVal, -curlVal) * ((1.0 - hNorm) * 36.0);
        vec3 detailRGB = textureLod(detailTex3D, (shearPos + curlOff) * CLOUD_DET_SCALE + wind * 0.0018, 0.0).rgb;
        float detailFBM = dot(detailRGB, vec3(0.60, 0.27, 0.13));
        float erode = (1.0 - detailFBM) * mix(0.32, 0.22, rain);
        detailedDensity = saturate(baseDensity - erode * (1.0 - baseDensity * 0.42));
    }

    return vec2(baseDensity, detailedDensity);
}

// Sculpted Outscatter / Powder + Dual-Lobe HG + Hyperbolic Multi-Scatter Lighting
vec3 evaluateCumulusLighting(
    sampler2D weatherTex,
    sampler3D shapeTex3D,
    sampler3D detailTex3D,
    vec3 sp,
    vec3 origin,
    float altMin,
    float invThick,
    float hNorm,
    vec2 density,
    vec3 lightDir,
    vec3 lightRad,
    vec3 skyZenith,
    vec3 skyHorizon,
    float cosTheta,
    float lightJitter,
    int sunSteps,
    float time,
    float rain,
    float dayWeight,
    float sunsetWeight
) {
    float lStep = 22.0;
    vec3 lPos = sp;
    float lightOD = 0.0;

    for (int j = 0; j < 6; j++) {
        if (j >= sunSteps) break;
        vec3 samplePos = lPos + lightDir * (lStep * lightJitter);
        float lAlt = fastCloudAlt(samplePos, origin);
        float lH = (lAlt - altMin) * invThick;
        if (lH > 0.002 && lH < 0.998) {
            float ld = sampleCumulusDensity(weatherTex, shapeTex3D, detailTex3D, samplePos, lH, time, rain, j < 2).y;
            lightOD += ld * lStep;
        }
        lPos += lightDir * lStep;
        lStep *= 1.52;
    }

    // Direct Scattering: crisp silver-lining forward peak + soft hyperbolic multi-scatter tail
    float hgSharp = phaseHG(cosTheta, 0.72);
    float hgBroad = phaseHG(cosTheta, 0.22);
    float hgBack  = phaseHG(cosTheta, -0.18);

    float sunExt = lightOD * 0.028;
    float singleScat = exp(-sunExt * (0.90 + hNorm * 1.20)) * (hgSharp * 1.25 + 0.06) * (1.0 - rain * 0.75);
    float multiScat  = (1.0 / (sunExt * 1.55 + 1.0)) * (hgBroad * 1.15 + hgBack * 0.50 + 0.20);
    float direct = (singleScat + multiScat) * (hgSharp * 1.35 + 1.0);

    // Signature Nubis Outscatter / Powder curve: gleaming sunlit crests vs moody dark undersides
    float bottomBright = mix(0.12, 0.11, rain);
    float outscatter = mix(
        bottomBright,
        0.06 + 0.94 * pow(saturate(density.y * 1.35), 1.22),
        cloudSCurve(saturate(hNorm * 3.1 - 0.28))
    );
    direct *= outscatter * mix(0.30, 1.0, pow(saturate(hNorm), 0.68));

    vec3 sunTint = mix(vec3(1.06, 1.02, 0.96), vec3(1.92, 0.70, 0.22), sunsetWeight * 0.88);
    vec3 directColor = lightRad * sunTint * (direct * mix(2.75, 1.20, rain) * (1.0 + 0.95 * sunsetWeight));

    // Crevice-aware Ambient Sky Scattering (uses detailed density.y for sculpted cauliflower AO!)
    float ambAO = saturate((1.0 - density.y * 0.78) * (0.20 + 0.80 * sqrt(saturate(hNorm))));
    vec3 ambTop    = mix(skyHorizon, skyZenith, 0.30) * mix(0.36, 1.40, dayWeight);
    vec3 ambShadow = skyZenith * vec3(0.30, 0.54, 1.16) * mix(0.16, 0.44, dayWeight);
    vec3 sunsetFill = vec3(0.42, 0.16, 0.38) * (sunsetWeight * 0.34 * (0.35 + 0.65 * ambAO));
    vec3 groundBounce = vec3(0.15, 0.17, 0.13) * (dayWeight * (1.0 - hNorm) * 0.16);

    vec3 ambientColor = mix(ambShadow, ambTop, ambAO) + sunsetFill + groundBounce;
    return max(directColor + ambientColor, vec3(0.0));
}

// High-altitude crisp fibrous anisotropic cirrus (2-octave cross-advected + 3-step self-shadow)
float sampleCirrusDensity(sampler2D weatherTex, vec2 xz, float time) {
    vec2 windA = vec2(time * 11.0, -time * 4.5);
    vec2 uvA = (xz + windA) * 0.000048;
    vec2 uvB = rot2D(0.42) * ((xz - windA * 0.35) * 0.000086);
    float c0 = textureLod(weatherTex, uvA, 0.0).b;
    float c1 = textureLod(weatherTex, uvB, 0.0).b;
    float raw = c0 * 0.72 + c1 * 0.36;
    return saturate((raw - 0.16) / 0.78);
}

// Main v1.7.0 Uniform Elevation-Adaptive Volumetric + Planar Cloud Raymarcher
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
        if (maxDist < 320.0) {
            return vec4(0.0, 0.0, 0.0, 1.0);
        }

        float altMin   = mix(600.0, 520.0, rain);
        float altThick = mix(580.0, 820.0, rain);
        float altMax   = altMin + altThick;
        float invThick = 1.0 / altThick;

        float camAlt = cameraPos.y < altMin ? min(cameraPos.y, altMin - 10.0) : cameraPos.y;
        bool inOrAbove = camAlt >= altMin;
        if (!inOrAbove && rd.y <= 0.008) {
            return vec4(0.0, 0.0, 0.0, 1.0);
        }

        vec2 iBot = intersectSphereShell(camAlt, rd, altMin);
        vec2 iTop = intersectSphereShell(camAlt, rd, altMax);
        float tNear = 0.0;
        float tFar  = 0.0;
        if (camAlt < altMin) {
            tNear = max(iBot.y, 0.0);
            tFar  = max(iTop.y, tNear);
        } else if (camAlt <= altMax) {
            tNear = 0.0;
            tFar  = (rd.y < 0.0 && iBot.x > 0.0) ? iBot.x : max(iTop.y, 0.0);
        } else {
            if (rd.y >= 0.0 || iTop.x < 0.0) return vec4(0.0, 0.0, 0.0, 1.0);
            tNear = max(iTop.x, 0.0);
            tFar  = max(iBot.x, tNear);
        }

        float rayLen = min(tFar - tNear, 14000.0);
        if (rayLen <= 1.0) return vec4(0.0, 0.0, 0.0, 1.0);

        bool isDay = sunDir.y > -0.02;
        float dayWeight    = smoothstep(-0.08, 0.22, sunDir.y);
        float sunsetWeight = exp(-pow2((sunDir.y - 0.04) * 7.5));
        vec3 lightDir   = isDay ? sunDir : moonDir;
        vec3 lightRad   = isDay ? getSunIrradiance(sunDir, rain) : (getMoonIrradiance(moonDir, rain) * 0.72);
        vec3 skyZenith  = getSkyAmbient(vec3(0.0, 1.0, 0.0), sunDir, rain);
        vec3 skyHorizon = getSkyAmbient(vec3(0.0, 0.0, 0.0), sunDir, rain);
        float cosTheta  = dot(rd, lightDir);

        // Elevation-adaptive uniform step count (more steps at low grazing horizons, zero stipple tearing)
        float adaptiveSteps = mix(38.0, 24.0, sqrt(saturate(abs(rd.y))));
        int steps = 24;
        int sunSteps = 4;
        bool withDetail = true;
        #if CLOUD_QUALITY == 0
            steps = int(floor(adaptiveSteps * 0.55));
            sunSteps = 3;
            withDetail = false;
        #elif CLOUD_QUALITY == 1
            steps = int(floor(adaptiveSteps * 0.80));
            sunSteps = 4;
            withDetail = true;
        #elif CLOUD_QUALITY == 2
            steps = int(floor(adaptiveSteps * 1.05));
            sunSteps = 5;
            withDetail = true;
        #elif CLOUD_QUALITY == 3
            steps = int(floor(adaptiveSteps * 1.45));
            sunSteps = 6;
            withDetail = true;
        #endif
        steps = max(steps, 10);

        vec3 origin = vec3(cameraPos.x * 1.45, camAlt, cameraPos.z * 1.45);
        float dt = rayLen / float(steps);
        // Exact 4-phase isotropic 4x4 Bayer temporal stratification (eliminates 85-deg IGN comb stripes!)
        ivec2 ipx = ivec2(pixelPos);
        float jPrimary = fract(cloudBayer4x4(ipx) + float(frame & 3) * 0.25 + float((frame >> 2) & 3) * 0.0625);
        float jLight   = fract(cloudBayer4x4(ipx + ivec2(2, 1)) + float((frame + 1) & 3) * 0.25 + float((frame >> 2) & 3) * 0.0625);
        float t = tNear + dt * jPrimary;

        // Sweet-spot absorption: monumental solid crests & moody bellies without binary dot stipple
        float densityMul = (altThick / float(steps)) * mix(0.24, 0.34, rain) * mix(1.24, 1.0, sqrt(saturate(abs(rd.y))));

        vec3 accumLight = vec3(0.0);
        float transmittance = 1.0;
        float hitDistSum = 0.0;
        float hitWeightSum = 0.0;

        // Strictly uniform raymarch loop with fast lossless empty-sky pre-skip
        for (int i = 0; i < 50; i++) {
            if (i >= steps || transmittance < 0.004) break;

            vec3 sp = origin + rd * t;
            float alt = fastCloudAlt(sp, origin);
            float hNorm = (alt - altMin) * invThick;

            vec2 dens = sampleCumulusDensity(weatherTex, shapeTex3D, detailTex3D, sp, hNorm, time, rain, withDetail);
            if (dens.y > 1e-4) {
                vec3 stepCol = evaluateCumulusLighting(
                    weatherTex, shapeTex3D, detailTex3D,
                    sp, origin, altMin, invThick, hNorm, dens,
                    lightDir, lightRad, skyZenith, skyHorizon,
                    cosTheta, jLight, sunSteps, time, rain, dayWeight, sunsetWeight
                );
                float stepTrans = exp2(-dens.y * densityMul);
                float dTrans = transmittance * (1.0 - stepTrans);
                accumLight += stepCol * dTrans;
                hitDistSum += t * dTrans;
                hitWeightSum += dTrans;
                transmittance *= stepTrans;
            }
            t += dt;
        }

        // Physical Aerial Perspective on Cumulus Layer (distant banks melt seamlessly into horizon mist)
        if (hitWeightSum > 1e-5) {
            float avgDist = hitDistSum / hitWeightSum;
            float aerialTrans = exp(-avgDist * mix(0.000042, 0.000072, rain));
            float farFade = saturate(exp(-max(avgDist - 7800.0, 0.0) * 0.000085))
                          * (inOrAbove ? 1.0 : smoothstep(0.006, 0.08, rd.y));
            vec3 aerialSky = evaluateOverworldSky(rd, sunDir, moonDir, rain, time, false);
            float opacity = (1.0 - transmittance) * farFade;
            vec3 cloudCol = accumLight / max(1.0 - transmittance, 1e-5);
            cloudCol = mix(aerialSky, cloudCol, aerialTrans);
            accumLight = cloudCol * opacity;
            transmittance = 1.0 - opacity;
        }

        // Layer 2: Crisp Golden-Angle Anisotropic Fibrous Planar Cirrus with 3-step self-shadowing
        #if VOLUMETRIC_CLOUDS == 2
            if (rd.y > 0.025 && transmittance > 0.02) {
                vec2 iCir = intersectSphereShell(camAlt, rd, CIRRUS_ALT);
                float tCirrus = iCir.y;
                if (tCirrus > 0.0) {
                    vec3 cp = origin + rd * tCirrus;
                    float cDens = sampleCirrusDensity(weatherTex, cp.xz, time);
                    float cAlpha = saturate(cDens * 0.72) * (1.0 - rain * 0.88) * smoothstep(0.025, 0.16, rd.y);
                    if (cAlpha > 0.002) {
                        // 3-step directional sun self-shadowing along light azimuth
                        vec2 lDirXZ = lightDir.xz / max(length(lightDir.xz), 0.25);
                        float cOD = 0.0;
                        float cs = 140.0;
                        vec2 spXZ = cp.xz + lDirXZ * (cs * jLight);
                        for (int k = 0; k < 3; k++) {
                            cOD += sampleCirrusDensity(weatherTex, spXZ, time) * (cs * 0.008);
                            spXZ += lDirXZ * cs;
                            cs *= 1.65;
                        }
                        float sunEnergy = 1.0 / (cOD + 1.0);
                        float silver = phaseHG(cosTheta, 0.75) * 0.55 + 1.0;
                        vec3 cSunTint = mix(vec3(1.04, 1.01, 0.98), vec3(1.75, 0.74, 0.34), sunsetWeight * 0.88);
                        vec3 cCol = lightRad * cSunTint * (sunEnergy * silver * 0.34)
                                  + mix(skyHorizon, skyZenith, 0.35) * (0.48 * mix(0.28, 1.0, dayWeight));
                        float cFade = exp(-max(tCirrus - 8000.0, 0.0) * 0.000042);
                        float finalC = cAlpha * cFade;
                        accumLight += transmittance * cCol * finalC;
                        transmittance *= (1.0 - finalC * 0.42);
                    }
                }
            }
        #endif

        return vec4(max(accumLight, vec3(0.0)), saturate(transmittance));
    #endif
}

#endif

#ifndef SOLIS_SHADOWS_GLSL
#define SOLIS_SHADOWS_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"

// Vogel disk sampling pattern for smooth, low-discrepancy rotated shadow PCF/PCSS
vec2 vogelDiskSample(int idx, int sampleCount, float phiOffset) {
    const float GOLDEN_ANGLE = 2.39996323;
    float r = sqrt((float(idx) + 0.5) / float(sampleCount));
    float theta = float(idx) * GOLDEN_ANGLE + phiOffset;
    return vec2(cos(theta), sin(theta)) * r;
}

float compareShadowDepth(sampler2D shadowDepthTex, vec2 uv, float refDepth) {
    return step(refDepth, texture(shadowDepthTex, uv).r);
}

vec3 computeShadow(
    sampler2D shadowTex0,
    sampler2D shadowTex1,
    sampler2D shadowColorTex0,
    vec3 feetPos,
    vec3 geoNormalWorld,
    vec3 lightDirWorld,
    mat4 shadowMV,
    mat4 shadowProj,
    vec2 pixelPos,
    int frame,
    float sssAmount
) {
    float distSq = dot(feetPos, feetPos);
    float maxDist = shadowDistance * 0.96;
    if (distSq > maxDist * maxDist) return vec3(1.0);

    float ndotl = dot(geoNormalWorld, lightDirWorld);
    if (ndotl <= 0.0 && sssAmount <= 0.01) return vec3(0.0);

    vec3 shadowPos = (shadowMV * vec4(feetPos, 1.0)).xyz;
    vec4 shadowClip4 = shadowProj * vec4(shadowPos, 1.0);
    vec3 shadowClip = shadowClip4.xyz / max(shadowClip4.w, 1e-6);

    float distort = getShadowDistortFactor(shadowClip.xy);
    float texelWorld = (shadowDistance * 2.0 * distort) / float(shadowMapResolution);

    // Slope-scaled normal offset eliminates shadow acne cleanly across all slopes
    float slopeBias = mix(0.04, 0.24, 1.0 - abs(ndotl));
    vec3 biasedFeet = feetPos + geoNormalWorld * (texelWorld * (0.75 + slopeBias * 2.5));
    vec3 biasedShadow = (shadowMV * vec4(biasedFeet, 1.0)).xyz;
    vec3 biasedClip = (shadowProj * vec4(biasedShadow, 1.0)).xyz;
    biasedClip = distortShadowClip(biasedClip);

    vec3 shadowUV = biasedClip * 0.5 + 0.5;
    if (shadowUV.x <= 0.002 || shadowUV.x >= 0.998 || shadowUV.y <= 0.002 || shadowUV.y >= 0.998 || shadowUV.z >= 0.999) {
        return vec3(1.0);
    }

    float zBias = 0.00038 * distort;
    float refDepth = shadowUV.z - zBias;
    float rotAngle = temporalIGN(pixelPos, frame) * TAU;

    float baseTexel = 1.0 / float(shadowMapResolution);
    float filterRadius = baseTexel * (1.8 / max(distort, 0.25));

    #if SHADOW_QUALITY >= 2
        // PCSS Blocker Search
        int blockerSamples = (SHADOW_QUALITY == 3) ? 12 : 8;
        float searchRadius = baseTexel * (10.0 / max(distort, 0.28));
        float blockerSum = 0.0;
        float blockerCount = 0.0;

        for (int i = 0; i < 12; i++) {
            if (i >= blockerSamples) break;
            vec2 offset = vogelDiskSample(i, blockerSamples, rotAngle) * searchRadius;
            float d = texture(shadowTex0, shadowUV.xy + offset).r;
            if (d < refDepth) {
                blockerSum += d;
                blockerCount += 1.0;
            }
        }

        if (blockerCount > 0.0) {
            float avgBlocker = blockerSum / blockerCount;
            float penumbra = clamp((refDepth - avgBlocker) * 42.0, 0.75, 8.5);
            filterRadius = baseTexel * (penumbra / max(distort, 0.25));
        } else {
            return vec3(1.0);
        }
    #endif

    if (sssAmount > 0.2) {
        filterRadius *= 1.35;
    }

    int pcfSamples = 4;
    #if SHADOW_QUALITY == 1
        pcfSamples = 12;
    #elif SHADOW_QUALITY == 2
        pcfSamples = 16;
    #elif SHADOW_QUALITY == 3
        pcfSamples = 24;
    #endif

    float shadowAll = 0.0;
    float shadowOpaque = 0.0;

    for (int i = 0; i < 24; i++) {
        if (i >= pcfSamples) break;
        vec2 offset = vogelDiskSample(i, pcfSamples, rotAngle + 1.1) * filterRadius;
        vec2 sampleUV = shadowUV.xy + offset;
        shadowAll += compareShadowDepth(shadowTex0, sampleUV, refDepth);
        #if COLORED_SHADOWS == 1
            shadowOpaque += compareShadowDepth(shadowTex1, sampleUV, refDepth);
        #endif
    }

    float invCount = 1.0 / float(pcfSamples);
    shadowAll *= invCount;
    vec3 result = vec3(shadowAll);

    #if COLORED_SHADOWS == 1
        shadowOpaque *= invCount;
        float translucentMask = saturate(shadowOpaque - shadowAll);
        if (translucentMask > 0.005) {
            vec4 sc = texture(shadowColorTex0, shadowUV.xy);
            vec3 tint = srgbToLinear(sc.rgb);
            vec3 transmitted = mix(vec3(1.0), tint * 1.35, saturate(sc.a * 1.15));
            result = mix(vec3(shadowAll), transmitted * shadowOpaque, translucentMask);
        }
    #endif

    float edgeFade = smoothstep(maxDist * 0.80, maxDist, sqrt(distSq));
    return mix(result, vec3(1.0), edgeFade);
}

#endif

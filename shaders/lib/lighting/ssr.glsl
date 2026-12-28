#ifndef SOLIS_SSR_GLSL
#define SOLIS_SSR_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"

// =============================================================================
// Ultra-Fast Screen-Space Linear Raymarch SSR (~6x Faster, 0 mat4*vec4 in loop!)
// Projects ray ONCE into screen space, steps linearly, compares via 2-op fastViewZ!
// =============================================================================
vec4 traceScreenSpaceReflection(
    sampler2D colorTex,
    sampler2D depthTex,
    vec3 viewPos,
    vec3 viewReflDir,
    vec3 viewGeoNormal,
    mat4 proj,
    mat4 projInv,
    vec2 pixelPos,
    int frame,
    float roughness,
    bool isShoreRay
) {
    if (roughness >= 0.85 || viewReflDir.z >= 0.55) return vec4(0.0);

    // Offset ray origin along geometric normal to avoid grazing self-intersection
    float viewDist = abs(viewPos.z);
    // The opaque depth texture has no liquid receiver to self-intersect.
    // Growing the bias with distance lifts the ray over low distant banks.
    float bias = isShoreRay ? 0.012 : (0.035 + viewDist * 0.008);
    vec3 startView = viewPos + viewGeoNormal * bias + viewReflDir * 0.015;
    float maxRayDist = min(viewDist * 5.0 + 36.0, 140.0);
    // Clamp ray so it never crosses camera near plane (z = -0.05)
    if (viewReflDir.z > 0.001) {
        maxRayDist = min(maxRayDist, (-0.06 - startView.z) / viewReflDir.z);
    }
    if (maxRayDist <= 0.1) return vec4(0.0);

    vec3 endView = startView + viewReflDir * maxRayDist;
    vec3 startScr = viewToScreen(startView, proj);
    vec3 endScr   = viewToScreen(endView, proj);
    vec3 deltaScr = endScr - startScr;

    float scrLen = max(length(deltaScr.xy), 1e-4);
    // Cap screen traversal to avoid wasted steps offscreen
    float clipScale = min(1.0, 1.15 / scrLen);
    deltaScr *= clipScale;

    bool skipHandDepth = (startScr.z >= 0.565);

    vec2 res = vec2(textureSize(depthTex,0));
    float depart = isShoreRay ? 0.55 / max(res.y,1.0) : 0.0025;
    const int MAX_STEPS = 32;
    float jitter = temporalIGN(pixelPos, frame);

    bool hit = false;
    vec2 hitUV = vec2(0.0);
    float prevT = 0.0;
    float currT = 0.0;
    float prevDiff = -1.0;
    float prevRayZ = startView.z;
    float bankConfidence = 1.0;

    // Smooth non-linear t-schedule; refine BEFORE tight thickness check to eliminate zebra banding!
    // Fetch neighbouring depths together, then consume in original order.
    // Only the first in-bounds crossing can contribute. The refinement is unchanged.
    const int GROUP_SIZE = 4;
    bool done = false;
    for (int i = 1; i <= MAX_STEPS; i += GROUP_SIZE) {
        float times[GROUP_SIZE], depths[GROUP_SIZE];
        for (int lane = 0; lane < GROUP_SIZE; ++lane) {
            float fi = (float(i+lane) - 1.0 + 0.15 + jitter * 0.85) / float(MAX_STEPS);
            float t = fi * (0.28 + 0.72 * fi);
            times[lane] = t;
            depths[lane] = textureLod(depthTex, startScr.xy + deltaScr.xy * t, 0.0).r;
        }
        for (int lane = 0; lane < GROUP_SIZE; ++lane) {
            prevT = currT;
            currT = times[lane];
            vec3 scr = startScr + deltaScr * currT;
            if (scr.x <= 0.002 || scr.x >= 0.998 || scr.y <= 0.002 || scr.y >= 0.998 || scr.z >= 0.9995 || scr.z <= 0.0) {
                done = true;
                break;
            }
            float rayZ = fastViewZ(scr.z, proj);
            if (length(scr.xy - startScr.xy) <= depart) {
                prevRayZ = rayZ;
                continue;
            }

            float sceneDepth = depths[lane];
            if (sceneDepth >= 0.9999 || (skipHandDepth && sceneDepth < 0.565)) {
                prevDiff = -1.0;
                prevRayZ = rayZ;
                continue;
            }

            float sceneZ = fastViewZ(sceneDepth, proj);
            float diff   = sceneZ - rayZ; // View Z is negative; sceneZ > rayZ means ray went behind surface

            float stepDepthDelta = abs(rayZ - prevRayZ);
            float coarseMaxDiff = max(0.85, stepDepthDelta * 2.4 + abs(rayZ) * 0.14);
            if (prevDiff < 0.0 && diff > 0.0 && diff < coarseMaxDiff) {
                // 5-step binary refinement in screen space (0 matrix multiplies!)
                float lo = prevT;
                float hi = currT;
                vec2 bestUV = scr.xy;
                float bestRayZ = rayZ;
                float refinedDepth = sceneDepth;
                for (int b = 0; b < 5; b++) {
                    float mid = 0.5 * (lo + hi);
                    vec3 mScr = startScr + deltaScr * mid;
                    float mDepth = textureLod(depthTex, mScr.xy, 0.0).r;
                    float mRayZ = fastViewZ(mScr.z, proj);
                    if (mDepth < 0.9999 && (!skipHandDepth || mDepth >= 0.565) &&
                        (fastViewZ(mDepth, proj) - mRayZ) >= 0.0) {
                        hi = mid;
                        bestUV = mScr.xy;
                        bestRayZ = mRayZ;
                        refinedDepth = mDepth;
                    } else {
                        lo = mid;
                    }
                }
                float refinedDiff = fastViewZ(refinedDepth, proj) - bestRayZ;
                float fineThickness = max(0.18, abs(bestRayZ) * 0.055 + stepDepthDelta * 0.22);
                if (refinedDepth < 0.9999 && (!skipHandDepth || refinedDepth >= 0.565) &&
                    refinedDiff >= -0.05 && refinedDiff <= fineThickness) {
                    if (isShoreRay) {
                        // Reject depth discontinuities gradually. Keep clipped
                        // rays from painting vertical streaks on distant water.
                        float slack = max(0.19, abs(bestRayZ)*0.009 + stepDepthDelta*0.08);
                        bankConfidence = 1.0 - smoothstep(slack, max(fineThickness,slack+0.08), refinedDiff);
                    }
                    hit = true;
                    hitUV = bestUV;
                    break;
                }
            }
            prevDiff = diff;
            prevRayZ = rayZ;
        }
        if (done || hit) break;
    }

    if (!hit) return vec4(0.0);

    vec2 edgeDist = min(hitUV, 1.0 - hitUV);
    float edgeFade = isShoreRay
        ? smoothstep(0.0, 0.042, min(edgeDist.x*res.x/res.y, edgeDist.y))
        : smoothstep(0.0, 0.08, min(edgeDist.x, edgeDist.y));
    float roughFade = 1.0 - smoothstep(0.45, 0.85, roughness);
    float dirFade = 1.0 - smoothstep(0.20, 0.55, viewReflDir.z);
    float confidence = saturate(edgeFade * roughFade * dirFade);

    vec3 reflCol = textureLod(colorTex, hitUV, 0.0).rgb;
    if (isShoreRay) {
        // Never filter the bright sky across a thin silhouette at water level.
        ivec2 texel = ivec2(hitUV * res);
        vec3 solid = texelFetch(colorTex,texel,0).rgb;
        float contrast = abs(luminance(reflCol) - luminance(solid));
        float edge = smoothstep(0.08,0.45,contrast/(0.10+luminance(solid)));
        reflCol = mix(reflCol,solid,edge);
    }
    return vec4(reflCol, confidence * bankConfidence);
}

// Metal, glass and underwater TIR retain the general ray bias.
vec4 traceScreenSpaceReflection(
    sampler2D colorTex, sampler2D depthTex, vec3 viewPos, vec3 viewReflDir,
    vec3 viewGeoNormal, mat4 proj, mat4 projInv, vec2 pixelPos, int frame, float roughness
) {
    return traceScreenSpaceReflection(colorTex,depthTex,viewPos,viewReflDir,viewGeoNormal,
                                      proj,projInv,pixelPos,frame,roughness,false);
}

// Dynamic Rain Wetness, Puddle Mask & Animated Raindrop Ripples
void applyRainPuddles(
    vec3 worldPos,
    vec3 geoNormalWorld,
    float skyLight,
    float wetnessVal,
    float rainVal,
    float time,
    inout vec3 albedo,
    inout vec3 perturbedNormalWorld,
    inout float smoothness
) {
    #if RAIN_PUDDLES == 0
        return;
    #else
        if (wetnessVal <= 0.01) return;

        float upwardMask = smoothstep(0.75, 0.94, geoNormalWorld.y);
        float outdoorMask = smoothstep(0.78, 0.96, skyLight);
        float wetMask = wetnessVal * upwardMask * outdoorMask;
        if (wetMask <= 0.01) return;

        float puddleNoise = fbm2D(worldPos.xz * 0.24, 2);
        float puddle = smoothstep(0.42, 0.68, puddleNoise) * wetMask;

        albedo *= mix(1.0, 0.68, wetMask * 0.65);
        smoothness = mix(smoothness, max(smoothness, 0.74), wetMask * 0.65);
        smoothness = mix(smoothness, 0.97, puddle);

        if (puddle > 0.05) {
            vec3 flatN = vec3(0.0, 1.0, 0.0);
            if (rainVal > 0.05) {
                vec2 cell = floor(worldPos.xz * 2.2);
                vec2 local = fract(worldPos.xz * 2.2) - 0.5;
                vec2 rnd = hash22(cell);
                float cycle = fract(time * 1.4 + rnd.x);
                vec2 diff = local - (rnd - 0.5) * 0.45;
                float r = length(diff);
                float ring = sin((r - cycle * 0.48) * 38.0) * exp(-abs(r - cycle * 0.48) * 18.0) * (1.0 - cycle);
                vec2 rippleGrad = safeNormalize(vec3(diff.x, 0.0, diff.y)).xz * ring * rainVal * 0.16;
                flatN = safeNormalize(vec3(rippleGrad.x, 1.0, rippleGrad.y));
            }
            perturbedNormalWorld = safeNormalize(mix(perturbedNormalWorld, flatN, puddle));
        }
    #endif
}

#endif

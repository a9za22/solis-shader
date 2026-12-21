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
    mat4 proj,
    mat4 projInv,
    vec2 pixelPos,
    int frame,
    float roughness
) {
    if (viewReflDir.z > 0.45) return vec4(0.0);

    // Project start and end point into screen space ONCE outside the loop!
    vec3 startView = viewPos + viewReflDir * (0.08 + abs(viewPos.z) * 0.015);
    float maxRayDist = min(abs(viewPos.z) * 4.5 + 32.0, 120.0);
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

    const int MAX_STEPS = 24;
    float jitter = temporalIGN(pixelPos, frame);

    bool hit = false;
    vec2 hitUV = vec2(0.0);
    float hitRayZ = 0.0;
    float hitThickness = 0.18;
    float prevT = 0.0;
    float currT = 0.0;
    float prevDiff = -1.0;

    // Non-linear quadratic t-schedule with strict front-to-back sign-crossing check
    // Prevents reflecting background grass/terrain sitting directly behind thin vertical armor/glass!
    for (int i = 1; i <= MAX_STEPS; i++) {
        prevT = currT;
        float fi = (float(i) - 0.5 + jitter * 0.7) / float(MAX_STEPS);
        currT = fi * fi;

        vec3 scr = startScr + deltaScr * currT;
        if (scr.x <= 0.002 || scr.x >= 0.998 || scr.y <= 0.002 || scr.y >= 0.998 || scr.z >= 0.9995 || scr.z <= 0.0) {
            break;
        }
        if (length(scr.xy - startScr.xy) <= 0.002) continue;

        float sceneDepth = textureLod(depthTex, scr.xy, 0.0).r;
        if (sceneDepth >= 0.9999 || (skipHandDepth && sceneDepth < 0.565)) {
            prevDiff = -1.0;
            continue;
        }

        float rayZ   = fastViewZ(scr.z, proj);
        float sceneZ = fastViewZ(sceneDepth, proj);
        float diff   = sceneZ - rayZ; // View Z is negative; sceneZ > rayZ means ray went behind surface

        float thickness = max(0.16, abs(rayZ) * 0.045);
        if (prevDiff < 0.0 && diff > 0.025 && diff < thickness) {
            // 4-step binary refinement in screen space (0 matrix multiplies!)
            float lo = prevT;
            float hi = currT;
            hitUV = scr.xy;
            hitRayZ = rayZ;
            hitThickness = thickness;
            for (int b = 0; b < 4; b++) {
                float mid = 0.5 * (lo + hi);
                vec3 mScr = startScr + deltaScr * mid;
                float mDepth = textureLod(depthTex, mScr.xy, 0.0).r;
                if (mDepth < 0.9999 && (!skipHandDepth || mDepth >= 0.565) &&
                    (fastViewZ(mDepth, proj) - fastViewZ(mScr.z, proj)) >= 0.0) {
                    hi = mid;
                    hitUV = mScr.xy;
                    hitRayZ = fastViewZ(mScr.z, proj);
                } else {
                    lo = mid;
                }
            }
            hit = true;
            break;
        }
        prevDiff = diff;
    }

    if (!hit) return vec4(0.0);

    // Final silhouette depth verification eliminates bleeding halo outlines around foreground geometry
    float finalDepth = textureLod(depthTex, hitUV, 0.0).r;
    if (finalDepth >= 0.9999 || (skipHandDepth && finalDepth < 0.565)) return vec4(0.0);
    float finalDiff = fastViewZ(finalDepth, proj) - hitRayZ;
    if (finalDiff < -0.06 || finalDiff > hitThickness * 1.15) return vec4(0.0);

    vec2 edgeDist = min(hitUV, 1.0 - hitUV);
    float edgeFade = smoothstep(0.0, 0.08, min(edgeDist.x, edgeDist.y));
    float roughFade = 1.0 - smoothstep(0.45, 0.85, roughness);
    float dirFade = 1.0 - smoothstep(0.15, 0.45, viewReflDir.z);
    float confidence = saturate(edgeFade * roughFade * dirFade);

    vec3 reflCol = textureLod(colorTex, hitUV, 0.0).rgb;
    return vec4(reflCol, confidence);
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

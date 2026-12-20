#ifndef SOLIS_SSR_GLSL
#define SOLIS_SSR_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"

// Screen-Space Raymarch Reflection (SSR) with binary refinement
// Returns vec4(reflectedColor.rgb, hitConfidence [0..1])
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
    if (viewReflDir.z > 0.35) return vec4(0.0);

    vec3 startPos = viewPos + viewReflDir * 0.08;
    float jitter = temporalIGN(pixelPos, frame);

    const int MAX_STEPS = 24;
    float stepSize = 0.28 + roughness * 0.35;
    vec3 currPos = startPos;
    vec3 prevPos = startPos;

    bool hit = false;
    vec2 hitUV = vec2(0.0);

    for (int i = 0; i < MAX_STEPS; i++) {
        prevPos = currPos;
        currPos += viewReflDir * (stepSize * (1.0 + float(i) * 0.16) * (0.8 + 0.4 * jitter));

        vec3 screen = viewToScreen(currPos, proj);
        if (screen.x <= 0.002 || screen.x >= 0.998 || screen.y <= 0.002 || screen.y >= 0.998 || screen.z >= 0.9995 || screen.z <= 0.0) {
            break;
        }

        float sceneDepth = texture(depthTex, screen.xy).r;
        if (sceneDepth >= 0.9999) continue;

        vec3 sceneView = screenToView(vec3(screen.xy, sceneDepth), projInv);
        float depthDiff = sceneView.z - currPos.z; // View space Z is negative

        if (depthDiff >= 0.0 && depthDiff < stepSize * (2.6 + float(i) * 0.35)) {
            // 4-iteration binary refinement for razor-sharp shoreline reflections
            vec3 lo = prevPos;
            vec3 hi = currPos;
            for (int b = 0; b < 4; b++) {
                vec3 mid = 0.5 * (lo + hi);
                vec3 midScr = viewToScreen(mid, proj);
                float midDepth = texture(depthTex, midScr.xy).r;
                vec3 midScene = screenToView(vec3(midScr.xy, midDepth), projInv);
                if (midScene.z - mid.z >= 0.0) {
                    hi = mid;
                    hitUV = midScr.xy;
                } else {
                    lo = mid;
                }
            }
            hit = true;
            break;
        }
    }

    if (!hit) return vec4(0.0);

    // Smooth fade near screen borders to avoid abrupt pop-in
    vec2 edgeDist = min(hitUV, 1.0 - hitUV);
    float edgeFade = smoothstep(0.0, 0.10, min(edgeDist.x, edgeDist.y));
    float roughFade = 1.0 - smoothstep(0.45, 0.85, roughness);
    float confidence = saturate(edgeFade * roughFade);

    vec3 reflCol = texture(colorTex, hitUV).rgb;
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

        // Only outdoor upward-facing surfaces accumulate puddles (never interiors or vertical walls)
        float upwardMask = smoothstep(0.75, 0.94, geoNormalWorld.y);
        float outdoorMask = smoothstep(0.78, 0.96, skyLight);
        float wetMask = wetnessVal * upwardMask * outdoorMask;
        if (wetMask <= 0.01) return;

        // Organic puddle distribution via 2D FBM noise
        float puddleNoise = fbm2D(worldPos.xz * 0.24, 3);
        float puddle = smoothstep(0.42, 0.68, puddleNoise) * wetMask;

        // Damp porous stone darkens slightly while becoming glossier
        albedo *= mix(1.0, 0.72, wetMask * 0.65);
        smoothness = mix(smoothness, max(smoothness, 0.72), wetMask * 0.65);
        smoothness = mix(smoothness, 0.96, puddle);

        // Flatten puddle water surface & inject subtle animated raindrop ripples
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
                vec2 rippleGrad = safeNormalize(vec3(diff.x, 0.0, diff.y)).xz * ring * rainVal * 0.14;
                flatN = safeNormalize(vec3(rippleGrad.x, 1.0, rippleGrad.y));
            }
            perturbedNormalWorld = safeNormalize(mix(perturbedNormalWorld, flatN, puddle));
        }
    #endif
}

#endif

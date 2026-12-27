#ifndef SOLIS_AO_GLSL
#define SOLIS_AO_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"

// Fast Ground-Truth Horizon-Based AO (fastAcos + 64m cull -> ~2.2x faster ALU!)
float computeGTAO(
    sampler2D depthTex,
    vec2 uv,
    vec3 viewPos,
    vec3 viewNormal,
    mat4 proj,
    mat4 projInv,
    vec2 pixelPos,
    int frame
) {
    #if GTAO_ENABLED == 0
        return 1.0;
    #else
        float viewDist = max(-viewPos.z, 0.2);
        if (viewDist > 64.0) return 1.0;

        vec3 V = safeNormalize(-viewPos);
        float worldRadius = 0.85;
        float projScale = proj[1][1] * 0.5;
        float screenRadius = clamp((worldRadius * projScale) / viewDist, 0.004, 0.060);

        vec2 noise = temporalNoise2D(pixelPos, frame);
        float baseAngle = noise.x * PI;
        float stepJitter = noise.y;

        const int SLICES = 2;
        const int STEPS  = 3;
        float invMaxRad = 1.0 / (worldRadius * 2.2);

        vec4 viewOrigin = projInv * vec4(uv * 2.0 - 1.0,0.0,1.0);
        float aoSum = 0.0;

        for (int s = 0; s < SLICES; s++) {
            float angle = baseAngle + float(s) * HALF_PI;
            vec2 dir = vec2(cos(angle), sin(angle));

            vec3 sliceDir = vec3(dir, 0.0);
            vec3 orthoDir = sliceDir - dot(sliceDir, V) * V;
            vec3 axis = safeNormalize(cross(sliceDir, V));
            vec3 projN = viewNormal - axis * dot(viewNormal, axis);
            float projNLen = length(projN);
            float cosGamma = clamp(dot(projN, V) / max(projNLen, 1e-5), -1.0, 1.0);
            float gamma = -sign(dot(projN, orthoDir)) * fastAcos(cosGamma);

            vec4 direction = projInv * vec4(dir * (2.0 * screenRadius),0.0,0.0);
            float h1 = -1.0;
            float h2 = -1.0;

            for (int i = 0; i < STEPS; i++) {
                float frac = (float(i) + 0.35 + stepJitter * 0.65) / float(STEPS);
                vec2 offset = dir * (frac * screenRadius);

                vec2 uv1 = uv + offset;
                if (uv1.x > 0.001 && uv1.x < 0.999 && uv1.y > 0.001 && uv1.y < 0.999) {
                    float d1 = textureLod(depthTex, uv1, 0.0).r;
                    if (d1 < 0.9999) {
                        vec4 q = viewOrigin + direction * frac + projInv[2] * (d1 * 2.0 - 1.0);
                        vec3 samplePos = q.xyz / max(q.w,1e-6);
                        vec3 diff = samplePos - viewPos;
                        float lenSq = dot(diff, diff);
                        float invLen = inversesqrt(max(lenSq, 1e-6));
                        float falloff = saturate(1.0 - (lenSq * invLen) * invMaxRad);
                        h1 = max(h1, mix(-1.0, dot(diff, V) * invLen, falloff));
                    }
                }

                vec2 uv2 = uv - offset;
                if (uv2.x > 0.001 && uv2.x < 0.999 && uv2.y > 0.001 && uv2.y < 0.999) {
                    float d2 = textureLod(depthTex, uv2, 0.0).r;
                    if (d2 < 0.9999) {
                        vec4 q = viewOrigin - direction * frac + projInv[2] * (d2 * 2.0 - 1.0);
                        vec3 samplePos = q.xyz / max(q.w,1e-6);
                        vec3 diff = samplePos - viewPos;
                        float lenSq = dot(diff, diff);
                        float invLen = inversesqrt(max(lenSq, 1e-6));
                        float falloff = saturate(1.0 - (lenSq * invLen) * invMaxRad);
                        h2 = max(h2, mix(-1.0, dot(diff, V) * invLen, falloff));
                    }
                }
            }

            float th1 = gamma + max(-fastAcos(h2) - gamma, -HALF_PI);
            float th2 = gamma + min( fastAcos(h1) - gamma,  HALF_PI);

            float sinG = sin(gamma);
            float cosG = cos(gamma);
            float arc1 = -cos(2.0 * th1 - gamma) + cosG + 2.0 * th1 * sinG;
            float arc2 = -cos(2.0 * th2 - gamma) + cosG + 2.0 * th2 * sinG;
            aoSum += projNLen * 0.25 * (arc1 + arc2);
        }

        float ao = saturate(aoSum * 0.5);
        float distFade = smoothstep(44.0, 64.0, viewDist);
        return mix(mix(0.32, 1.0, ao), 1.0, distFade);
    #endif
}

#endif

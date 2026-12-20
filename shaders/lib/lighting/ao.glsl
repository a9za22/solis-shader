#ifndef SOLIS_AO_GLSL
#define SOLIS_AO_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"

// Ground-Truth Horizon-Based Ambient Occlusion (GTAO)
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
        if (viewDist > 96.0) return 1.0;

        vec3 V = safeNormalize(-viewPos);
        float worldRadius = 0.85;
        float projScale = proj[1][1] * 0.5;
        float screenRadius = clamp((worldRadius * projScale) / viewDist, 0.004, 0.065);

        vec2 noise = temporalNoise2D(pixelPos, frame);
        float baseAngle = noise.x * PI;
        float stepJitter = noise.y;

        const int SLICES = 2;
        const int STEPS  = 4;

        float aoSum = 0.0;

        for (int s = 0; s < SLICES; s++) {
            float angle = baseAngle + (float(s) / float(SLICES)) * PI;
            vec2 dir = vec2(cos(angle), sin(angle));

            // Project normal onto slice plane
            vec3 sliceDir = vec3(dir, 0.0);
            vec3 orthoDir = sliceDir - dot(sliceDir, V) * V;
            vec3 axis = safeNormalize(cross(sliceDir, V));
            vec3 projN = viewNormal - axis * dot(viewNormal, axis);
            float projNLen = length(projN);
            float cosGamma = clamp(dot(projN, V) / max(projNLen, 1e-5), -1.0, 1.0);
            float gamma = -sign(dot(projN, orthoDir)) * acos(cosGamma);

            float h1 = -1.0;
            float h2 = -1.0;

            for (int i = 0; i < STEPS; i++) {
                float frac = (float(i) + 0.35 + stepJitter * 0.65) / float(STEPS);
                vec2 offset = dir * (frac * screenRadius);

                // Positive direction
                vec2 uv1 = uv + offset;
                if (uv1.x > 0.001 && uv1.x < 0.999 && uv1.y > 0.001 && uv1.y < 0.999) {
                    float d1 = texture(depthTex, uv1).r;
                    if (d1 < 0.9999) {
                        vec3 samplePos = screenToView(vec3(uv1, d1), projInv);
                        vec3 diff = samplePos - viewPos;
                        float len = length(diff);
                        float falloff = saturate(1.0 - (len / (worldRadius * 2.2)));
                        float cosH = dot(diff / max(len, 1e-5), V);
                        h1 = max(h1, mix(-1.0, cosH, falloff));
                    }
                }

                // Negative direction
                vec2 uv2 = uv - offset;
                if (uv2.x > 0.001 && uv2.x < 0.999 && uv2.y > 0.001 && uv2.y < 0.999) {
                    float d2 = texture(depthTex, uv2).r;
                    if (d2 < 0.9999) {
                        vec3 samplePos = screenToView(vec3(uv2, d2), projInv);
                        vec3 diff = samplePos - viewPos;
                        float len = length(diff);
                        float falloff = saturate(1.0 - (len / (worldRadius * 2.2)));
                        float cosH = dot(diff / max(len, 1e-5), V);
                        h2 = max(h2, mix(-1.0, cosH, falloff));
                    }
                }
            }

            float th1 = gamma + max(-acos(clamp(h2, -1.0, 1.0)) - gamma, -HALF_PI);
            float th2 = gamma + min( acos(clamp(h1, -1.0, 1.0)) - gamma,  HALF_PI);

            float arc1 = -cos(2.0 * th1 - gamma) + cos(gamma) + 2.0 * th1 * sin(gamma);
            float arc2 = -cos(2.0 * th2 - gamma) + cos(gamma) + 2.0 * th2 * sin(gamma);
            aoSum += projNLen * 0.25 * (arc1 + arc2);
        }

        float ao = saturate(aoSum / float(SLICES));
        float distFade = smoothstep(64.0, 96.0, viewDist);
        return mix(mix(0.32, 1.0, ao), 1.0, distFade);
    #endif
}

#endif

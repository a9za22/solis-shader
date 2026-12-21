#ifndef SOLIS_SSGI_GLSL
#define SOLIS_SSGI_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"

mat3 buildOrthonormalBasis(vec3 n) {
    float s = n.z >= 0.0 ? 1.0 : -1.0;
    float a = -1.0 / (s + n.z);
    float b = n.x * n.y * a;
    vec3 t = vec3(1.0 + s * n.x * n.x * a, s * b, -s * n.x);
    vec3 bi = vec3(b, s + n.y * n.y * a, -n.y);
    return mat3(t, bi, n);
}

vec3 cosineSampleHemisphere(vec2 u) {
    float r = sqrt(u.x);
    float theta = TAU * u.y;
    return vec3(r * cos(theta), r * sin(theta), sqrt(max(1.0 - u.x, 0.0)));
}

// Ultra-Fast Screen-Space Linear SSGI (0 mat4*vec4 in inner loop -> ~4x faster, TAA-converged!)
vec3 computeSSGI(
    sampler2D litTex,
    sampler2D depthTex,
    vec3 viewPos,
    vec3 viewNormal,
    mat4 proj,
    mat4 projInv,
    vec2 pixelPos,
    int frame
) {
    #if SSGI_ENABLED == 0
        return vec3(0.0);
    #else
        float viewDist = max(-viewPos.z, 0.25);
        if (viewDist > 52.0) return vec3(0.0);

        int rayCount   = (SSGI_ENABLED == 2) ? 4 : 2;
        int marchSteps = (SSGI_ENABLED == 2) ? 6 : 5;

        mat3 basis = buildOrthonormalBasis(viewNormal);
        vec3 startView = viewPos + viewNormal * 0.06;
        vec3 startScr  = viewToScreen(startView, proj);

        vec3 giSum = vec3(0.0);

        for (int r = 0; r < 4; r++) {
            if (r >= rayCount) break;

            vec2 rnd = temporalNoise2D(pixelPos + vec2(float(r) * 23.1, float(r) * 11.7), frame + r * 7);
            vec3 rayDirView = safeNormalize(basis * cosineSampleHemisphere(rnd));

            float rayDist = 5.5;
            if (rayDirView.z > 0.01) rayDist = min(rayDist, (-0.06 - startView.z) / rayDirView.z);
            if (rayDist <= 0.15) continue;

            vec3 endScr = viewToScreen(startView + rayDirView * rayDist, proj);
            vec3 deltaScr = endScr - startScr;

            for (int s = 1; s <= 6; s++) {
                if (s > marchSteps) break;
                float t = float(s) / float(marchSteps);
                vec3 scr = startScr + deltaScr * (t * t);
                if (scr.x <= 0.005 || scr.x >= 0.995 || scr.y <= 0.005 || scr.y >= 0.995 || scr.z >= 0.9995 || scr.z <= 0.0) {
                    break;
                }

                float d = textureLod(depthTex, scr.xy, 0.0).r;
                if (d >= 0.9999 || d < 0.565) continue;

                float rayZ = fastViewZ(scr.z, proj);
                float sceneZ = fastViewZ(d, proj);
                float diff = sceneZ - rayZ;

                if (diff > 0.02 && diff < 1.8) {
                    vec3 sampleCol = textureLod(litTex, scr.xy, 0.0).rgb;
                    float luma = luminance(sampleCol);
                    if (luma > 4.5) sampleCol *= 4.5 / luma;

                    vec2 border = min(scr.xy, 1.0 - scr.xy);
                    float edgeFade = smoothstep(0.0, 0.08, min(border.x, border.y));
                    float distAtten = 1.0 / (1.0 + 0.16 * (t * rayDist) * (t * rayDist));
                    giSum += sampleCol * (edgeFade * distAtten);
                    break;
                }
            }
        }

        float farFade = 1.0 - smoothstep(34.0, 52.0, viewDist);
        return (giSum / float(rayCount)) * (0.48 * farFade);
    #endif
}

#endif

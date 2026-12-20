#ifndef SOLIS_SSGI_GLSL
#define SOLIS_SSGI_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"

// Build an orthonormal tangent basis around a normal vector (Duff et al.)
mat3 buildOrthonormalBasis(vec3 n) {
    float s = n.z >= 0.0 ? 1.0 : -1.0;
    float a = -1.0 / (s + n.z);
    float b = n.x * n.y * a;
    vec3 t = vec3(1.0 + s * n.x * n.x * a, s * b, -s * n.x);
    vec3 bi = vec3(b, s + n.y * n.y * a, -n.y);
    return mat3(t, bi, n);
}

// Cosine-weighted hemisphere sample from 2D uniform random u in [0,1)^2
vec3 cosineSampleHemisphere(vec2 u) {
    float r = sqrt(u.x);
    float theta = TAU * u.y;
    return vec3(r * cos(theta), r * sin(theta), sqrt(max(1.0 - u.x, 0.0)));
}

// Single-bounce Screen-Space Diffuse Global Illumination (SSGI)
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
        if (viewDist > 72.0) return vec3(0.0);

        int rayCount  = (SSGI_ENABLED == 2) ? 6 : 3;
        int marchSteps = (SSGI_ENABLED == 2) ? 8 : 6;

        mat3 basis = buildOrthonormalBasis(viewNormal);
        vec3 giSum = vec3(0.0);
        float weightSum = 0.0;

        for (int r = 0; r < 6; r++) {
            if (r >= rayCount) break;

            vec2 rnd = temporalNoise2D(pixelPos + vec2(float(r) * 23.1, float(r) * 11.7), frame + r * 7);
            vec3 rayDirView = safeNormalize(basis * cosineSampleHemisphere(rnd));

            // Push slightly along normal to avoid self-intersection
            vec3 currPos = viewPos + viewNormal * 0.06;
            float stepLen = 0.38;

            vec3 hitRadiance = vec3(0.0);
            float hitWeight = 0.0;

            for (int s = 0; s < 8; s++) {
                if (s >= marchSteps) break;
                currPos += rayDirView * (stepLen * (1.0 + float(s) * 0.35));
                vec3 scr = viewToScreen(currPos, proj);
                if (scr.x <= 0.005 || scr.x >= 0.995 || scr.y <= 0.005 || scr.y >= 0.995 || scr.z >= 0.9995 || scr.z <= 0.0) {
                    break;
                }

                float d = texture(depthTex, scr.xy).r;
                if (d >= 0.9999) continue;

                vec3 sampleView = screenToView(vec3(scr.xy, d), projInv);
                float diff = sampleView.z - currPos.z;
                if (diff > 0.02 && diff < stepLen * (2.5 + float(s) * 0.6)) {
                    vec3 sampleCol = texture(litTex, scr.xy).rgb;
                    // Clamp extreme specular spikes to prevent firefly noise
                    float luma = luminance(sampleCol);
                    if (luma > 4.5) sampleCol *= 4.5 / luma;

                    vec2 border = min(scr.xy, 1.0 - scr.xy);
                    float edgeFade = smoothstep(0.0, 0.08, min(border.x, border.y));
                    float distAtten = 1.0 / (1.0 + 0.08 * dot(sampleView - viewPos, sampleView - viewPos));
                    hitRadiance = sampleCol * (edgeFade * distAtten);
                    hitWeight = 1.0;
                    break;
                }
            }

            giSum += hitRadiance;
            weightSum += 1.0;
        }

        float farFade = 1.0 - smoothstep(48.0, 72.0, viewDist);
        return (giSum / max(weightSum, 1.0)) * (0.48 * farFade);
    #endif
}

#endif

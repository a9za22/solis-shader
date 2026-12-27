#ifndef SOLIS_TAA_GLSL
#define SOLIS_TAA_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/space.glsl"

// Sharp 5-tap Catmull-Rom filter for crisp TAA history sampling without blur
vec3 sampleCatmullRom(sampler2D tex, vec2 uv, vec2 texSize) {
    vec2 samplePos = uv * texSize;
    vec2 tc1 = floor(samplePos - 0.5) + 0.5;
    vec2 f = samplePos - tc1;
    vec2 f2 = f * f;
    vec2 f3 = f2 * f;

    vec2 w0 = f2 - 0.5 * (f3 + f);
    vec2 w1 = 1.5 * f3 - 2.5 * f2 + 1.0;
    vec2 w3 = 0.5 * (f3 - f2);
    vec2 w2 = 1.0 - w0 - w1 - w3;

    vec2 w12 = w1 + w2;
    vec2 offset12 = w2 / max(w12, vec2(1e-5));

    vec2 invSize = 1.0 / texSize;
    vec2 first = 0.5 * invSize, last = 1.0 - first;
    vec2 tc0  = (tc1 - 1.0) * invSize;
    vec2 tc3  = (tc1 + 2.0) * invSize;
    vec2 tc12 = (tc1 + offset12) * invSize;

    vec3 result = vec3(0.0);
    result += texture(tex, clamp(vec2(tc12.x, tc0.y),  first, last)).rgb * (w12.x * w0.y);
    result += texture(tex, clamp(vec2(tc0.x,  tc12.y), first, last)).rgb * (w0.x  * w12.y);
    result += texture(tex, clamp(vec2(tc12.x, tc12.y), first, last)).rgb * (w12.x * w12.y);
    result += texture(tex, clamp(vec2(tc3.x,  tc12.y), first, last)).rgb * (w3.x  * w12.y);
    result += texture(tex, clamp(vec2(tc12.x, tc3.y),  first, last)).rgb * (w12.x * w3.y);

    float norm = (w12.x * w0.y) + (w0.x * w12.y) + (w12.x * w12.y) + (w3.x * w12.y) + (w12.x * w3.y);
    return result / max(norm, 1e-5);
}

// Reproject current screen coordinate into previous frame's UV
vec2 reprojectToPreviousUV(
    vec2 uv,
    float depth,
    mat4 projInv,
    mat4 mvInv,
    mat4 prevMV,
    mat4 prevProj,
    vec3 camPos,
    vec3 prevCamPos
) {
    vec3 viewPos = screenToView(vec3(uv, depth), projInv);
    vec3 feetPos = viewToFeet(viewPos, mvInv);

    vec3 prevFeet = (depth >= 0.9999) ? feetPos : (feetPos + (camPos - prevCamPos));
    vec4 prevView = prevMV * vec4(prevFeet, 1.0);
    vec4 prevClip = prevProj * prevView;
    if (prevClip.w <= 1e-6) return vec2(-2.0);
    return (prevClip.xy / max(prevClip.w, 1e-6)) * 0.5 + 0.5;
}

vec3 compressHDR(vec3 c) {
    return c / (1.0 + luminance(c));
}

vec3 expandHDR(vec3 c) {
    return c / max(1.0 - luminance(c), 1e-4);
}

vec3 computeTAA(
    sampler2D currTex,
    sampler2D historyTex,
    sampler2D depthTex,
    vec2 uv,
    vec2 viewSize,
    mat4 projInv,
    mat4 mvInv,
    mat4 prevMV,
    mat4 prevProj,
    vec3 camPos,
    vec3 prevCamPos,
    float entityHandFlag,
    int frame
) {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec3 current = texelFetch(currTex, px, 0).rgb;
    #if TAA_ENABLED == 0
        return current;
    #else
        // Discard both sky and geometry history after teleports and coordinate rebases.
        if (entityHandFlag > 0.75 || frame < 2 || distance(camPos, prevCamPos) >= 32.0) return current;

        vec2 texel = 1.0 / viewSize;
        ivec2 last = textureSize(currTex, 0) - 1;
        float closestDepth = 1.0;
        vec2 closestUV = uv;
        vec3 m1 = vec3(0.0);
        vec3 m2 = vec3(0.0);

        // Cross-5 + 3x3 variance clamp preserves crisp 16x16 pixel boundaries
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                ivec2 tap = clamp(px + ivec2(x,y), ivec2(0), last);
                float d = texelFetch(depthTex, tap, 0).r;
                if (d < closestDepth) {
                    closestDepth = d;
                    closestUV = (vec2(tap) + 0.5) * texel;
                }
                vec3 sCol = rgbToYCoCg(compressHDR((x == 0 && y == 0) ? current : texelFetch(currTex, tap, 0).rgb));
                m1 += sCol;
                m2 += sCol * sCol;
            }
        }

        // Remove current-frame subpixel jitter BEFORE reprojecting -> zero static pixel swim!
        // Deferred sky rays are evaluated at the pixel center, not at a jittered vertex.
        vec2 currJitterUV = closestDepth >= 0.99999 ? vec2(0.0) : getTaaJitterNdc(frame, viewSize) * 0.5;
        vec2 unjitteredUV = closestUV - currJitterUV;
        vec2 prevUV = reprojectToPreviousUV(unjitteredUV, closestDepth, projInv, mvInv, prevMV, prevProj, camPos, prevCamPos);
        // Apply delta back to pixel center (not closestUV corner)
        prevUV += (uv - closestUV);

        if (!(prevUV.x > 0.0 && prevUV.x < 1.0 && prevUV.y > 0.0 && prevUV.y < 1.0)) {
            return current;
        }

        vec3 mean = m1 / 9.0;
        vec3 stdDev = sqrt(max(m2 / 9.0 - mean * mean, vec3(0.0)));
        float gamma = (entityHandFlag > 0.25) ? 0.65 : 0.92;
        vec3 boxMin = mean - stdDev * gamma;
        vec3 boxMax = mean + stdDev * gamma;

        vec3 historyRaw = sampleCatmullRom(historyTex, prevUV, viewSize);
        if (any(isnan(historyRaw)) || any(isinf(historyRaw))) return current;
        vec3 historyYCoCg = rgbToYCoCg(compressHDR(max(historyRaw, vec3(0.0))));
        historyYCoCg = clamp(historyYCoCg, boxMin, boxMax);

        vec3 currComp = compressHDR(current);
        vec3 histComp = yCoCgToRgb(historyYCoCg);

        // Keep blend crisp so 16x16 block textures never turn muddy during movement
        float velocity = length((uv - prevUV) * viewSize);
        float blend = mix(0.76, 0.38, saturate(velocity * 0.18));
        if (entityHandFlag > 0.25) blend *= 0.50;
        #if OVERLAY_GUARD == 1
            // Limit stale coverage on thin, high-contrast lines. No material-ID guesses.
            vec3 delta = abs(rgbToYCoCg(currComp) - historyYCoCg);
            float isolated = smoothstep(0.065, 0.24, abs(rgbToYCoCg(currComp).x - mean.x));
            blend *= 1.0 - 0.86 * isolated * smoothstep(0.06, 0.25, max3(delta));
        #endif

        return max(expandHDR(mix(currComp, histComp, blend)), vec3(0.0));
    #endif
}

#endif

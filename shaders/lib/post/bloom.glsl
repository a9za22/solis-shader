#ifndef SOLIS_BLOOM_GLSL
#define SOLIS_BLOOM_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"

float karisWeight(vec3 c) {
    return 1.0 / (1.0 + luminance(c));
}

// Soft-knee bright pass extraction + 5-tap Karis prefilter
vec3 extractBloomPrefilter(sampler2D sceneTex, vec2 uv, vec2 texel) {
    vec2 offsets[5] = vec2[5](
        vec2( 0.0,  0.0),
        vec2(-1.5, -1.5),
        vec2( 1.5, -1.5),
        vec2(-1.5,  1.5),
        vec2( 1.5,  1.5)
    );

    vec3 sum = vec3(0.0);
    float wSum = 0.0;
    const float THRESHOLD = 1.05;
    const float KNEE = 0.65;

    for (int i = 0; i < 5; i++) {
        vec3 c = max(textureLod(sceneTex, clamp(uv + offsets[i] * texel, vec2(0.001), vec2(0.999)), 0.0).rgb, vec3(0.0));
        float br = max3(c);
        float soft = clamp(br - THRESHOLD + KNEE, 0.0, 2.0 * KNEE);
        soft = (soft * soft) / (4.0 * KNEE + 1e-5);
        float contrib = max(soft, br - THRESHOLD) / max(br, 1e-5);
        vec3 bright = c * contrib;
        float w = karisWeight(bright) * (i == 0 ? 0.5 : 0.125);
        sum += bright * w;
        wSum += w;
    }

    return sum / max(wSum, 1e-5);
}

// Separable Gaussian, sigma 5.1 px. Combine adjacent weights in a
// single linear sample. Each axis covers all 25 texels with no gaps.
vec3 softHalo(sampler2D tex, vec2 uv, vec2 axis) {
    vec3 sum = textureLod(tex, uv, 0.0).rgb * 0.079342056;
    sum += (textureLod(tex, uv + axis * 1.4855865, 0.0).rgb + textureLod(tex, uv - axis * 1.4855865, 0.0).rgb) * 0.151301230;
    sum += (textureLod(tex, uv + axis * 3.4664098, 0.0).rgb + textureLod(tex, uv - axis * 3.4664098, 0.0).rgb) * 0.125071433;
    sum += (textureLod(tex, uv + axis * 5.4473318, 0.0).rgb + textureLod(tex, uv - axis * 5.4473318, 0.0).rgb) * 0.088781779;
    sum += (textureLod(tex, uv + axis * 7.4284077, 0.0).rgb + textureLod(tex, uv - axis * 7.4284077, 0.0).rgb) * 0.054117210;
    sum += (textureLod(tex, uv + axis * 9.4096907, 0.0).rgb + textureLod(tex, uv - axis * 9.4096907, 0.0).rgb) * 0.028326098;
    sum += (textureLod(tex, uv + axis * 11.3912317, 0.0).rgb + textureLod(tex, uv - axis * 11.3912317, 0.0).rgb) * 0.012731223;
    return sum;
}

#endif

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

// Hardware-bilinear 4-tap Dual-Kawase blur (2.25x fewer fetches than 9-tap, identical smooth kernel!)
vec3 kawaseBlur4(sampler2D tex, vec2 uv, vec2 texel, float radius) {
    vec2 d = texel * (radius + 0.5);
    vec3 c = textureLod(tex, clamp(uv + vec2(-d.x, -d.y), vec2(0.001), vec2(0.999)), 0.0).rgb;
    c     += textureLod(tex, clamp(uv + vec2( d.x, -d.y), vec2(0.001), vec2(0.999)), 0.0).rgb;
    c     += textureLod(tex, clamp(uv + vec2(-d.x,  d.y), vec2(0.001), vec2(0.999)), 0.0).rgb;
    c     += textureLod(tex, clamp(uv + vec2( d.x,  d.y), vec2(0.001), vec2(0.999)), 0.0).rgb;
    return max(c * 0.25, vec3(0.0));
}

#endif

#ifndef SOLIS_BLOOM_GLSL
#define SOLIS_BLOOM_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"

// Karis Average prevents single bright pixels from flickering in Bloom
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
        vec3 c = max(texture(sceneTex, clamp(uv + offsets[i] * texel, vec2(0.001), vec2(0.999))).rgb, vec3(0.0));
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

// Wide Dual-Kawase multi-radius tent blur (used in composite4 & composite5)
vec3 kawaseBlur9(sampler2D tex, vec2 uv, vec2 texel, float radius) {
    vec2 d = texel * radius;
    vec3 c = vec3(0.0);
    c += texture(tex, clamp(uv,                     vec2(0.001), vec2(0.999))).rgb * 0.2500;
    c += texture(tex, clamp(uv + vec2(-d.x, -d.y),  vec2(0.001), vec2(0.999))).rgb * 0.0625;
    c += texture(tex, clamp(uv + vec2( d.x, -d.y),  vec2(0.001), vec2(0.999))).rgb * 0.0625;
    c += texture(tex, clamp(uv + vec2(-d.x,  d.y),  vec2(0.001), vec2(0.999))).rgb * 0.0625;
    c += texture(tex, clamp(uv + vec2( d.x,  d.y),  vec2(0.001), vec2(0.999))).rgb * 0.0625;
    c += texture(tex, clamp(uv + vec2(-d.x,  0.0),  vec2(0.001), vec2(0.999))).rgb * 0.1250;
    c += texture(tex, clamp(uv + vec2( d.x,  0.0),  vec2(0.001), vec2(0.999))).rgb * 0.1250;
    c += texture(tex, clamp(uv + vec2( 0.0, -d.y),  vec2(0.001), vec2(0.999))).rgb * 0.1250;
    c += texture(tex, clamp(uv + vec2( 0.0,  d.y),  vec2(0.001), vec2(0.999))).rgb * 0.1250;
    return max(c, vec3(0.0));
}

#endif

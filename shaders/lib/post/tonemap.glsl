#ifndef SOLIS_TONEMAP_GLSL
#define SOLIS_TONEMAP_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"

// =============================================================================
// AgX Filmic Tonemapper (Troy Sobotka / Blender 4.0+ standard)
// Smooth highlight desaturation without ugly yellow/magenta channel clipping
// =============================================================================
vec3 agxDefaultContrastApprox(vec3 x) {
    vec3 x2 = x * x;
    vec3 x4 = x2 * x2;
    return + 15.5     * x4 * x2
           - 40.14    * x4 * x
           + 31.96    * x4
           - 6.868    * x2 * x
           + 0.4298   * x2
           + 0.1191   * x
           - 0.00232;
}

vec3 agxTonemap(vec3 val) {
    const mat3 agx_mat = mat3(
        0.842479062253094, 0.0423282422610123, 0.0423756549057051,
        0.0784335999999992, 0.878468636469772, 0.0784336,
        0.0792237451477643, 0.0791661274605434, 0.879142973793104
    );
    const mat3 agx_mat_inv = mat3(
        1.19687900512017, -0.0528968517574562, -0.0529716355144438,
       -0.0980208811401368, 1.15190312990417, -0.0980434501171241,
       -0.0990297440797205, -0.0989611768448433, 1.15107367264116
    );

    const float min_ev = -12.47393;
    const float max_ev = 4.026069;

    val = agx_mat * max(val, vec3(1e-6));
    val = clamp(log2(val), min_ev, max_ev);
    val = (val - min_ev) / (max_ev - min_ev);
    val = agxDefaultContrastApprox(val);
    val = agx_mat_inv * val;
    return saturate(val);
}

// Adjust color saturation cleanly in linear space
vec3 adjustSaturation(vec3 c, float sat) {
    float l = luminance(c);
    return max(mix(vec3(l), c, sat), vec3(0.0));
}

// Apply one of the 4 curated SolisShader Color Grading Styles
vec3 applySolisColorGrade(vec3 hdrColor, float exposure) {
    vec3 c = hdrColor * exposure;

    #if COLOR_STYLE == 0
        // Style 0 (Default - D): Sunlit Natural - Bright, airy, vibrant foliage & turquoise clarity
        c *= 1.12;
        vec3 mapped = agxTonemap(c);
        // Subtle sunlit warmth in highlights + fresh crisp greens/blues
        mapped = pow(mapped, vec3(0.96, 0.97, 0.99));
        mapped = adjustSaturation(mapped, 1.16);
        return saturate(mapped);

    #elif COLOR_STYLE == 1
        // Style 1 (A): Balanced Filmic AgX - Silky cinematic contrast, rich golden-vs-blue balance
        vec3 mapped = agxTonemap(c * 1.02);
        mapped = pow(mapped, vec3(1.02, 1.01, 1.00));
        mapped = adjustSaturation(mapped, 1.08);
        return saturate(mapped);

    #elif COLOR_STYLE == 2
        // Style 2 (B): Hardcore Dark Filmic - Deep blacks, punchy firelight contrast
        vec3 mapped = agxTonemap(c * 0.95);
        mapped = pow(mapped, vec3(1.14, 1.13, 1.11));
        mapped = adjustSaturation(mapped, 1.10);
        return saturate(mapped);

    #else
        // Style 3 (C): Nordic Cold Cinema - Restrained saturation, slate-blue shadows, filmic tone
        vec3 mapped = agxTonemap(c * 0.96);
        // Cool slate tint in shadows, restrained neutral highlights
        vec3 shadowTint = vec3(0.92, 0.97, 1.05);
        vec3 highTint   = vec3(1.01, 0.99, 0.97);
        mapped *= mix(shadowTint, highTint, smoothstep(0.05, 0.75, luminance(mapped)));
        mapped = adjustSaturation(mapped, 0.80);
        mapped = pow(mapped, vec3(1.05));
        return saturate(mapped);
    #endif
}

// Contrast-Adaptive Sharpening (CAS-inspired) to keep 16x block textures razor crisp after TAA
vec3 applyMicroSharpen(sampler2D tex, vec2 uv, vec2 texel, vec3 center, float strength) {
    if (strength <= 0.001) return center;
    vec3 n = texture(tex, clamp(uv + vec2(0.0,  texel.y), vec2(0.001), vec2(0.999))).rgb;
    vec3 s = texture(tex, clamp(uv + vec2(0.0, -texel.y), vec2(0.001), vec2(0.999))).rgb;
    vec3 e = texture(tex, clamp(uv + vec2( texel.x, 0.0), vec2(0.001), vec2(0.999))).rgb;
    vec3 w = texture(tex, clamp(uv + vec2(-texel.x, 0.0), vec2(0.001), vec2(0.999))).rgb;

    vec3 avg = 0.25 * (n + s + e + w);
    vec3 detail = center - avg;
    // Clamp sharpening delta to prevent ringing halos on high-contrast silhouettes
    float lumaC = luminance(center);
    vec3 maxDelta = vec3(max(0.08, lumaC * 0.35));
    detail = clamp(detail, -maxDelta, maxDelta);
    return max(center + detail * (strength * 1.15), vec3(0.0));
}

#endif

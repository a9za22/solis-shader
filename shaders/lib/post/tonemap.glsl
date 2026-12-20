#ifndef SOLIS_TONEMAP_GLSL
#define SOLIS_TONEMAP_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"

// =============================================================================
// AgX Filmic Tonemapper (Troy Sobotka / Blender 4.0+ standard)
// NOTE: agxDefaultContrastApprox outputs sRGB-encoded [0..1]; we decode back to
// LINEAR before returning so final.fsh performs linear->sRGB strictly ONCE!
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

vec3 agxTonemapLinear(vec3 val) {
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
    val = saturate(agx_mat_inv * val);

    // Crucial: AgX curve output is display sRGB -> decode to true LINEAR so there is ZERO double-gamma haze!
    return pow(val, vec3(2.2));
}

// Adjust color saturation cleanly in linear space
vec3 adjustSaturation(vec3 c, float sat) {
    float l = luminance(c);
    return max(mix(vec3(l), c, sat), vec3(0.0));
}

// Apply one of the 4 curated SolisShader Color Grading Styles (returns LINEAR [0..1])
vec3 applySolisColorGrade(vec3 hdrColor, float exposure) {
    vec3 c = max(hdrColor * exposure, vec3(0.0));

    #if COLOR_STYLE == 0
        // Style 0 (Default - D): Sunlit Natural - Crystal clear, punchy contrast, lush vibrant foliage & azure sky
        vec3 mapped = agxTonemapLinear(c * 1.15);
        // Punchy micro-contrast + clean golden highlight warmth + vibrant natural saturation
        mapped = pow(mapped, vec3(1.10, 1.11, 1.13));
        mapped = adjustSaturation(mapped, 1.24);
        return saturate(mapped);

    #elif COLOR_STYLE == 1
        // Style 1 (A): Balanced Filmic AgX - Rich golden-vs-cool cinema contrast
        vec3 mapped = agxTonemapLinear(c * 1.05);
        mapped = pow(mapped, vec3(1.14, 1.13, 1.11));
        mapped = adjustSaturation(mapped, 1.16);
        return saturate(mapped);

    #elif COLOR_STYLE == 2
        // Style 2 (B): Hardcore Dark Filmic - Deep dramatic shadows & glowing firelight tension
        vec3 mapped = agxTonemapLinear(c * 0.92);
        mapped = pow(mapped, vec3(1.26, 1.24, 1.22));
        mapped = adjustSaturation(mapped, 1.18);
        return saturate(mapped);

    #else
        // Style 3 (C): Nordic Cold Cinema - Crisp restrained saturation, slate-blue shadows
        vec3 mapped = agxTonemapLinear(c * 0.98);
        vec3 shadowTint = vec3(0.88, 0.96, 1.08);
        vec3 highTint   = vec3(1.02, 1.00, 0.97);
        mapped *= mix(shadowTint, highTint, smoothstep(0.04, 0.72, luminance(mapped)));
        mapped = pow(mapped, vec3(1.16));
        mapped = adjustSaturation(mapped, 0.84);
        return saturate(mapped);
    #endif
}

// AMD FidelityFX CAS-inspired Contrast-Adaptive Sharpening for razor-sharp 16x textures
vec3 applyMicroSharpen(sampler2D tex, vec2 uv, vec2 texel, vec3 center, float strength) {
    if (strength <= 0.001) return center;
    vec3 n = texture(tex, clamp(uv + vec2(0.0,  texel.y), vec2(0.001), vec2(0.999))).rgb;
    vec3 s = texture(tex, clamp(uv + vec2(0.0, -texel.y), vec2(0.001), vec2(0.999))).rgb;
    vec3 e = texture(tex, clamp(uv + vec2( texel.x, 0.0), vec2(0.001), vec2(0.999))).rgb;
    vec3 w = texture(tex, clamp(uv + vec2(-texel.x, 0.0), vec2(0.001), vec2(0.999))).rgb;

    vec3 mn = min(center, min(min(n, s), min(e, w)));
    vec3 mx = max(center, max(max(n, s), max(e, w)));

    // Local contrast weight (stronger sharpening on crisp edges, gentle on flat sky)
    vec3 amp = saturate(min(mn, max(vec3(1.0) - mx, vec3(0.0))) / max(mx, vec3(1e-4)));
    amp = sqrt(amp);
    vec3 weight = amp * (-0.18 * strength);

    vec3 sharpened = (center + (n + s + e + w) * weight) / max(vec3(1.0) + 4.0 * weight, vec3(0.25));
    // Also add subtle high-frequency unsharp mask clamped to neighborhood bounds (zero halo)
    vec3 avg = 0.25 * (n + s + e + w);
    vec3 crisp = sharpened + (center - avg) * (0.45 * strength);
    return clamp(crisp, mn * 0.92, mx * 1.08);
}

#endif

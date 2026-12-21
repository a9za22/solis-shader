#include "/lib/common/math.glsl"

uniform sampler2D gtexture;
uniform float sunAngle;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in float vViewDist;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    #if defined(DIMENSION_NETHER) || defined(DIMENSION_END)
        discard;
    #endif

    vec4 col = texture(gtexture, vTexCoord) * vColor;
    if (col.a < 0.04) discard;

    float dayFactor = smoothstep(-0.08, 0.20, sin(sunAngle * TAU));
    bool isRain = (col.b > col.r * 1.12);

    if (isRain) {
        // Delicate silver-mist rain streaks with near-camera clearance so close drops don't block view
        float nearFade = smoothstep(2.4, 6.2, vViewDist);
        float farFade  = 1.0 - smoothstep(14.0, 26.0, vViewDist);
        float alpha = pow(saturate(col.a), 1.35) * 0.20 * nearFade * farFade;
        if (alpha < 0.01) discard;

        vec3 skyLit = mix(vec3(0.14, 0.19, 0.28), vec3(0.74, 0.80, 0.88), dayFactor);
        vec3 blockLit = vec3(1.0, 0.68, 0.36) * pow2(vLmCoord.x) * 1.15;
        vec3 lit = (skyLit * (0.28 + 0.72 * vLmCoord.y) + blockLit) * mix(0.85, 1.15, luminance(col.rgb));
        outColor = vec4(lit, alpha);
    } else {
        // Soft natural snowflakes
        float nearFade = smoothstep(1.2, 3.2, vViewDist);
        float farFade  = 1.0 - smoothstep(18.0, 34.0, vViewDist);
        float alpha = saturate(col.a) * 0.62 * nearFade * farFade;
        if (alpha < 0.01) discard;

        vec3 snowTint = mix(vec3(0.20, 0.25, 0.34), vec3(0.92, 0.95, 1.00), dayFactor);
        vec3 blockLit = vec3(1.0, 0.72, 0.42) * pow2(vLmCoord.x) * 1.1;
        vec3 lit = srgbToLinear(col.rgb) * (snowTint * (0.30 + 0.70 * vLmCoord.y) + blockLit);
        outColor = vec4(lit, alpha);
    }
}

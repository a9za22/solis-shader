#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"

uniform sampler2D gtexture;
uniform float alphaTestRef;
uniform float sunAngle;
uniform float rainStrength;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    vec4 col = texture(gtexture, vTexCoord) * vColor;
    if (col.a < max(alphaTestRef, OVERLAY_GUARD == 1 ? 0.001 : 0.01)) discard;

    vec3 albedo = srgbToLinear(col.rgb);

    // Forward lighting for particles (runs in translucent stage after deferred)
    #if defined(DIMENSION_NETHER)
        vec3 skyLight = vec3(0.42, 0.16, 0.10);
    #elif defined(DIMENSION_END)
        vec3 skyLight = vec3(0.24, 0.20, 0.36);
    #else
        float dayFactor = smoothstep(-0.08, 0.18, sin(sunAngle * TAU));
        vec3 daySky   = mix(vec3(1.15, 1.08, 0.96), vec3(0.55, 0.60, 0.68), rainStrength);
        vec3 nightSky = vec3(0.06, 0.09, 0.16);
        vec3 skyLight = mix(nightSky, daySky, dayFactor) * (0.20 + 0.80 * pow2(vLmCoord.y));
    #endif

    vec3 blockLight = vec3(1.0, 0.60, 0.25) * pow2(vLmCoord.x) * 1.4;
    vec3 lit = albedo * (skyLight + blockLight + vec3(0.04));
    outColor = vec4(lit, col.a);
}

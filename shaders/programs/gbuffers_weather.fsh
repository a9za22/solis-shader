#include "/lib/common/math.glsl"

uniform sampler2D gtexture;
uniform float sunAngle;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    vec4 col = texture(gtexture, vTexCoord) * vColor;
    if (col.a < 0.05) discard;

    float dayFactor = smoothstep(-0.08, 0.20, sin(sunAngle * TAU));
    vec3 rainTint = mix(vec3(0.08, 0.11, 0.17), vec3(0.62, 0.68, 0.76), dayFactor);
    vec3 lit = srgbToLinear(col.rgb) * (rainTint * (0.35 + 0.65 * vLmCoord.y) + vec3(1.0, 0.6, 0.25) * pow2(vLmCoord.x));
    outColor = vec4(lit, col.a * 0.42);
}

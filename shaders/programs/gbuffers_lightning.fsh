#include "/lib/common/math.glsl"

in vec2 vTexCoord;
in vec4 vColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    if (vColor.a < 0.01) discard;
    outColor = vec4(vec3(1.8, 2.2, 3.2) * (srgbToLinear(vColor.rgb) + vec3(0.35)), vColor.a);
}

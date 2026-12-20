#include "/lib/common/math.glsl"

in vec2 vLmCoord;
in vec4 vColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    outColor = vec4(srgbToLinear(vColor.rgb), vColor.a);
}

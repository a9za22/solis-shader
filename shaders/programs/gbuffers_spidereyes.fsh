#include "/lib/common/math.glsl"

uniform sampler2D gtexture;

in vec2 vTexCoord;
in vec4 vColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    vec4 col = texture(gtexture, vTexCoord) * vColor;
    if (col.a < 0.01) discard;
    outColor = vec4(srgbToLinear(col.rgb) * 2.2, col.a);
}

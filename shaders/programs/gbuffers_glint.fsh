#include "/lib/common/math.glsl"

uniform sampler2D gtexture;

in vec2 vTexCoord;
in vec4 vColor;

/* RENDERTARGETS: 1 */
layout(location = 0) out vec4 outAlbedo;

void main() {
    vec4 col = texture(gtexture, vTexCoord) * vColor;
    if (col.a < 0.01) discard;
    // Additive enchantment shimmer into albedo only without corrupting armor normals
    outAlbedo = vec4(saturate(col.rgb * 0.85), col.a * 0.65);
}

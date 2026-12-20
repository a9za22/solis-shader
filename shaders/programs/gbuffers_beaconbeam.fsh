#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/materials/block_ids.glsl"

uniform sampler2D gtexture;
uniform float alphaTestRef;

in vec2 vTexCoord;
in vec4 vColor;

/* RENDERTARGETS: 1,2,3,4 */
layout(location = 0) out vec4 outAlbedoAO;
layout(location = 1) out vec4 outNormals;
layout(location = 2) out vec4 outPBR;
layout(location = 3) out vec4 outMeta;

void main() {
    vec4 col = texture(gtexture, vTexCoord) * vColor;
    if (col.a < max(alphaTestRef, 0.05)) discard;

    outAlbedoAO = vec4(saturate(col.rgb), 1.0);
    outNormals  = packNormals(vec3(0.0, 1.0, 0.0), vec3(0.0, 1.0, 0.0));
    outPBR      = vec4(0.2, 0.04, 0.0, 1.0); // Full self-emission for beacon glow + Bloom
    outMeta     = vec4(1.0, 1.0, encodeMatId(MAT_EMIT_WARM), 0.0);
}

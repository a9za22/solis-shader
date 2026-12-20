#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/materials/block_ids.glsl"

uniform sampler2D gtexture;
uniform float alphaTestRef;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vNormalWorld;

/* RENDERTARGETS: 1,2,3,4 */
layout(location = 0) out vec4 outAlbedoAO;
layout(location = 1) out vec4 outNormals;
layout(location = 2) out vec4 outPBR;
layout(location = 3) out vec4 outMeta;

void main() {
    vec4 texCol = texture(gtexture, vTexCoord) * vColor;
    float cutoff = max(alphaTestRef, 0.1);
    if (texCol.a < cutoff) discard;

    vec3 N = safeNormalize(vNormalWorld);
    outAlbedoAO = vec4(saturate(texCol.rgb), 1.0);
    outNormals  = packNormals(N, N);
    outPBR      = vec4(0.28, 0.04, 0.05, 0.0);
    outMeta     = vec4(vLmCoord.x, vLmCoord.y, encodeMatId(MAT_HAND), 1.0);
}

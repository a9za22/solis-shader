#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/materials/block_ids.glsl"

uniform sampler2D gtexture;
uniform vec4 entityColor;
uniform int entityId;
uniform float alphaTestRef;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in mat3 vTBNWorld;

/* RENDERTARGETS: 1,2,3,4 */
layout(location = 0) out vec4 outAlbedoAO;
layout(location = 1) out vec4 outNormals;
layout(location = 2) out vec4 outPBR;
layout(location = 3) out vec4 outMeta;

void main() {
    vec4 texCol = texture(gtexture, vTexCoord) * vColor;
    float cutoff = max(alphaTestRef, 0.1);
    if (texCol.a < cutoff) discard;

    // Hurt flash / creeper white flash
    vec3 albedo = mix(texCol.rgb, entityColor.rgb, entityColor.a);
    vec3 N = safeNormalize(vTBNWorld[2]);

    float emission = 0.0;
    if (entityId == 20001) emission = 0.45;
    if (entityId == 20002) emission = 0.95;

    outAlbedoAO = vec4(saturate(albedo), 1.0);
    outNormals  = packNormals(N, N);
    outPBR      = vec4(0.18, 0.04, 0.10, emission);
    outMeta     = vec4(vLmCoord.x, vLmCoord.y, encodeMatId(MAT_ENTITY), 0.5);
}

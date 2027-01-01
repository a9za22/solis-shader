#include "/lib/settings.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/materials/block_ids.glsl"

uniform sampler2D gtexture;
uniform mat4 gbufferModelViewInverse;
uniform float alphaTestRef;
in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;

/* RENDERTARGETS: 1,2,3,4 */
layout(location = 0) out vec4 outAlbedoAO;
layout(location = 1) out vec4 outNormals;
layout(location = 2) out vec4 outPBR;
layout(location = 3) out vec4 outMeta;

// Iris draws depth-writing cutouts before the deferred passes. Replace the
// underlying material as well as its depth, including inside the water volume.
void main() {
    vec4 col = texture(gtexture, vTexCoord) * vColor;
    if (col.a < max(alphaTestRef, 0.001)) discard;
    vec3 normal = safeNormalize(gbufferModelViewInverse[2].xyz);
    outAlbedoAO = vec4(saturate(col.rgb), 1.0);
    outNormals = packNormals(normal, normal);
    outPBR = vec4(0.0, 0.04, 0.0, 0.0);
    outMeta = vec4(vLmCoord, encodeMatId(MAT_PARTICLE), 0.5);
}

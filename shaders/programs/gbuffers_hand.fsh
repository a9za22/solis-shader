#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/materials/block_ids.glsl"
#include "/lib/materials/pbr.glsl"

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;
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

    vec3 colSrgb = texCol.rgb;
    float maxC = max3(colSrgb);
    float minC = min3(colSrgb);
    float sat  = (maxC > 1e-4) ? (maxC - minC) / maxC : 0.0;

    float smoothness = 0.26;
    float f0 = 0.04;
    float emission = 0.0;

    vec4 specSample = texture(specular, vTexCoord);
    vec4 normSample = texture(normals, vTexCoord);
    bool useLab = false;
    #if LABPBR_ENABLED == 1
        useLab = hasExternalLabPBR(normSample, specSample);
    #endif

    if (useLab) {
        smoothness = saturate(specSample.r);
        f0 = saturate(specSample.g);
        emission = (specSample.a > 0.004 && specSample.a < 0.999) ? specSample.a : 0.0;
    } else {
        #if AUTO_PBR == 1
            bool isDiamond = (colSrgb.b > colSrgb.r * 1.38 && colSrgb.g > colSrgb.r * 1.25 && maxC > 0.35);
            bool isGold    = (colSrgb.r > colSrgb.b * 1.65 && colSrgb.g > colSrgb.b * 1.35 && maxC > 0.45);
            bool isIron    = (sat < 0.16 && maxC > 0.45);
            if (isDiamond || isGold || isIron) {
                smoothness = 0.85;
                f0 = 0.92;
            }
        #endif
    }

    vec3 N = safeNormalize(vNormalWorld);
    outAlbedoAO = vec4(saturate(colSrgb), 1.0);
    outNormals  = packNormals(N, N);
    outPBR      = vec4(smoothness, f0, 0.05, emission);
    outMeta     = vec4(vLmCoord.x, vLmCoord.y, encodeMatId(MAT_HAND), 1.0);
}

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/materials/block_ids.glsl"
#include "/lib/materials/pbr.glsl"

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;
uniform float alphaTestRef;
uniform int heldItemId;
uniform int heldItemId2;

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

    // Default bare hand, skin, sleeves, and non-metallic blocks to strictly matte (below deferred2 0.28 threshold!)
    float smoothness = 0.12;
    float f0 = 0.03;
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
        emission = (specSample.a > 0.004 && specSample.a < 0.996) ? specSample.a : 0.0;
    } else {
        #if AUTO_PBR == 1
            bool holdingMetal   = (heldItemId == 30001 || heldItemId2 == 30001);
            bool holdingCrystal = (heldItemId == 30002 || heldItemId2 == 30002);
            if (holdingMetal) {
                bool isIron      = (sat < 0.14 && maxC > 0.46 && maxC < 0.92);
                bool isGold      = (colSrgb.r > colSrgb.b * 1.65 && colSrgb.g > colSrgb.b * 1.35 && maxC > 0.45);
                bool isNetherite = (sat < 0.18 && maxC > 0.14 && maxC < 0.36);
                if (isIron || isGold || isNetherite) {
                    smoothness = 0.72;
                    f0 = 0.92;
                } else {
                    smoothness = 0.14;
                    f0 = 0.04;
                }
            } else if (holdingCrystal) {
                bool isDiamond  = (colSrgb.b > colSrgb.r * 1.35 && colSrgb.g > colSrgb.r * 1.22 && maxC > 0.35);
                bool isEmerald  = (colSrgb.g > colSrgb.r * 1.32 && colSrgb.g > colSrgb.b * 1.18 && maxC > 0.32);
                bool isAmethyst = (colSrgb.b > colSrgb.g * 1.20 && colSrgb.r > colSrgb.g * 1.08 && maxC > 0.32);
                bool isGlassPix = (sat < 0.18 && maxC > 0.72);
                if (isDiamond || isEmerald || isAmethyst || isGlassPix) {
                    smoothness = 0.80;
                    f0 = 0.92;
                } else {
                    smoothness = 0.14;
                    f0 = 0.04;
                }
            }
        #endif
    }

    vec3 N = safeNormalize(vNormalWorld);
    outAlbedoAO = vec4(saturate(colSrgb), 1.0);
    outNormals  = packNormals(N, N);
    outPBR      = vec4(smoothness, f0, 0.05, emission);
    outMeta     = vec4(vLmCoord.x, vLmCoord.y, encodeMatId(MAT_HAND), 1.0);
}

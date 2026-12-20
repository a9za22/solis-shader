#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/materials/block_ids.glsl"
#include "/lib/materials/pbr.glsl"

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;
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

// Heuristic detector for metallic & crystalline armor / tools / golems / trims on vanilla textures
void detectEntityAutoPBR(vec3 colSrgb, int entId, out float smoothness, out float f0) {
    float maxC = max3(colSrgb);
    float minC = min3(colSrgb);
    float sat  = (maxC > 1e-4) ? (maxC - minC) / maxC : 0.0;
    float luma = luminance(srgbToLinear(colSrgb));

    // Diamond / Aqua crystal armor (high cyan/blue saturation)
    bool isDiamond = (colSrgb.b > colSrgb.r * 1.38 && colSrgb.g > colSrgb.r * 1.25 && maxC > 0.35);
    // Gold armor / trims (bright warm yellow)
    bool isGold    = (colSrgb.r > colSrgb.b * 1.65 && colSrgb.g > colSrgb.b * 1.35 && maxC > 0.45);
    // Iron / Chainmail / Steel armor (bright neutral silver-grey)
    bool isIron    = (sat < 0.16 && maxC > 0.42);
    // Netherite / dark forged armor on armor stands or players (low sat, dark charcoal metallic)
    bool isNetherite = (entId == 20003 && sat < 0.22 && maxC > 0.14 && maxC <= 0.42);
    // Copper / Emerald / Amethyst armor trims
    bool isGemOrCopper = (entId == 20003 && sat > 0.35 && maxC > 0.32);

    if (isDiamond) {
        smoothness = 0.88;
        f0 = 0.92; // Glossy crystalline metallic reflection
    } else if (isGold) {
        smoothness = 0.86;
        f0 = 0.94;
    } else if (isIron) {
        smoothness = (entId == 20003) ? 0.84 : 0.72;
        f0 = 0.92;
    } else if (isNetherite) {
        smoothness = 0.74;
        f0 = 0.90;
    } else if (isGemOrCopper) {
        smoothness = 0.76;
        f0 = 0.90;
    } else if (entId == 20003) {
        // Wood stand / leather trim still gets gentle sculpted polish
        smoothness = 0.32 + 0.18 * luma;
        f0 = 0.06;
    } else {
        smoothness = 0.20 + 0.16 * luma;
        f0 = 0.04;
    }
}

void main() {
    vec4 texCol = texture(gtexture, vTexCoord) * vColor;
    float cutoff = max(alphaTestRef, 0.1);
    if (texCol.a < cutoff) discard;

    vec3 albedoSrgb = mix(texCol.rgb, entityColor.rgb, entityColor.a);
    vec3 albedoLin  = srgbToLinear(albedoSrgb);

    vec3 geoN = safeNormalize(vTBNWorld[2]);
    vec3 pertN = geoN;
    float smoothness = 0.22;
    float f0 = 0.04;
    float porosityOrSSS = 0.10;
    float emission = 0.0;
    float ao = 1.0;

    vec4 normalSample = texture(normals, vTexCoord);
    vec4 specSample   = texture(specular, vTexCoord);

    bool useLab = false;
    #if LABPBR_ENABLED == 1
        useLab = hasExternalLabPBR(normalSample, specSample);
    #endif

    if (useLab) {
        vec2 nXY = normalSample.xy * 2.0 - 1.0;
        vec3 tN = safeNormalize(vec3(nXY, sqrt(max(1.0 - dot(nXY, nXY), 0.0))));
        pertN = safeNormalize(vTBNWorld * tN);
        ao = saturate(normalSample.z);
        smoothness = saturate(specSample.r);
        f0 = saturate(specSample.g);
        porosityOrSSS = saturate(specSample.b);
        emission = (specSample.a > 0.004 && specSample.a < 0.999) ? specSample.a : 0.0;
    } else {
        #if AUTO_PBR == 1
            detectEntityAutoPBR(albedoSrgb, entityId, smoothness, f0);
            vec3 microN = computeAutoMicroNormal(gtexture, vTexCoord, vec2(64.0), float(AUTO_NORMAL_STRENGTH) * 0.45);
            pertN = safeNormalize(vTBNWorld * microN);
        #endif
    }

    if (entityId == 20001) emission = max(emission, 0.45);
    if (entityId == 20002) emission = max(emission, 0.95);

    outAlbedoAO = vec4(saturate(albedoSrgb), ao);
    outNormals  = packNormals(pertN, geoN);
    outPBR      = vec4(smoothness, f0, porosityOrSSS, emission);
    outMeta     = vec4(vLmCoord.x, vLmCoord.y, encodeMatId(MAT_ENTITY), 0.5);
}

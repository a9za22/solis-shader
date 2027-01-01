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
uniform int blockEntityId;
in vec3 vEntityViewPos;
#include "/lib/materials/model_relief.glsl"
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

// Tight heuristic detector for metallic & crystalline armor / tools / golems on vanilla textures
void detectEntityAutoPBR(vec3 colSrgb, int entId, out float smoothness, out float f0) {
    float maxC = max3(colSrgb);
    float minC = min3(colSrgb);
    float sat  = (maxC > 1e-4) ? (maxC - minC) / maxC : 0.0;

    // Non-metal/armor entities stay cleanly matte (prevents white sheep/cloth/skin from turning chrome!)
    if (entId != 20003) {
        smoothness = 0.16;
        f0 = 0.04;
        return;
    }

    // Diamond / Aqua crystal armor
    bool isDiamond   = (colSrgb.b > colSrgb.r * 1.32 && colSrgb.g > colSrgb.r * 1.20 && maxC > 0.32);
    // Gold armor / trims
    bool isGold      = (colSrgb.r > colSrgb.b * 1.60 && colSrgb.g > colSrgb.b * 1.32 && maxC > 0.42);
    // Iron / Chainmail / Steel armor (captures both bright steel highlights and darker plates)
    bool isIron      = (sat < 0.11 && maxC > 0.44 && maxC <= 0.98);
    // Netherite forged armor
    bool isNetherite = (sat < 0.18 && maxC > 0.14 && maxC <= 0.44);
    // Emerald / Amethyst / Copper trims (strictly excludes armor-stand warm brown wood)
    bool isEmerald   = (colSrgb.g > colSrgb.r * 1.30 && colSrgb.g > colSrgb.b * 1.25 && maxC > 0.30);
    bool isAmethyst  = (colSrgb.r > colSrgb.g * 1.20 && colSrgb.b > colSrgb.g * 1.20 && maxC > 0.30);
    bool isCopper    = (colSrgb.r > colSrgb.b * 1.65 && colSrgb.g < colSrgb.r * 0.76 && maxC > 0.40);
    bool isGemOrCopper = isEmerald || isAmethyst || isCopper;

    if (isDiamond) {
        smoothness = clamp(0.82 + maxC * 0.10, 0.82, 0.92);
        f0 = 0.93;
    } else if (isGold) {
        smoothness = clamp(0.84 + maxC * 0.08, 0.84, 0.92);
        f0 = 0.95;
    } else if (isIron) {
        smoothness = clamp(0.76 + (maxC - 0.44) * 0.28, 0.76, 0.91);
        f0 = 0.93;
    } else if (isNetherite) {
        smoothness = 0.72;
        f0 = 0.91;
    } else if (isGemOrCopper) {
        smoothness = 0.78;
        f0 = 0.90;
    } else {
        smoothness = 0.16;
        f0 = 0.04;
    }
}

void main() {
    #if AUTO_PBR == 1 && BLOCK_RELIEF > 0
        vec2 headDx=dFdx(vTexCoord), headDy=dFdy(vTexCoord);
    #endif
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
            // With Iris some placed heads use the entity program. Match
            // the block-entity ID as well, so mobs and worn skins stay intact.
            #if BLOCK_RELIEF > 0
                if (blockEntityId == MC_BLOCK_CARVING && entityId == 0
                    && dot(vEntityViewPos,vEntityViewPos) < 169.) {
                    vec2 sz = vec2(textureSize(gtexture,0));
                    vec2 slope = modelReliefSlope(vTexCoord*sz,headDx*sz,headDy*sz,
                                                  length(vEntityViewPos),SURFACE_CARVING,luminance(texCol.rgb));
                    pertN = safeNormalize(vTBNWorld * safeNormalize(vec3(slope,1.)));
                }
            #endif
        #endif
    }

    if (entityId == 20001) emission = max(emission, 0.45);
    if (entityId == 20002) emission = max(emission, 0.95);

    outAlbedoAO = vec4(saturate(albedoSrgb), ao);
    outNormals  = packNormals(pertN, geoN);
    outPBR      = vec4(smoothness, f0, porosityOrSSS, emission);
    outMeta     = vec4(vLmCoord.x, vLmCoord.y, encodeMatId(MAT_ENTITY), 0.5);
}

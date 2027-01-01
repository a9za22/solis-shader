#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/materials/block_ids.glsl"
#include "/lib/materials/pbr.glsl"
#include "/lib/materials/model_relief.glsl"
#include "/lib/materials/pom.glsl"

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;
uniform mat4 gbufferModelViewInverse;
uniform ivec2 atlasSize;
uniform float alphaTestRef;

in vec2 vTexCoord;
in vec2 vMidTexCoord;
in vec2 vTileHalfSize;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vViewPos;
in mat3 vTBNWorld;
flat in int vMatId;

/* RENDERTARGETS: 1,2,3,4 */
layout(location = 0) out vec4 outAlbedoAO;
layout(location = 1) out vec4 outNormals;
layout(location = 2) out vec4 outPBR;
layout(location = 3) out vec4 outMeta;

void main() {
    vec2 uv = vTexCoord;
    vec2 uvDx = dFdx(vTexCoord), uvDy = dFdy(vTexCoord);
    float pomShadow = 1.0;

    // View direction in tangent space for LabPBR POM
    vec3 viewDirWorld = safeNormalize(mat3(gbufferModelViewInverse) * (-vViewPos));
    vec3 viewDirTS = safeNormalize(transpose(vTBNWorld) * viewDirWorld);
    float viewDist = length(vViewPos);

    // Use one normal lookup for both the height test and the material.
    vec4 normalSample = vec4(0.5, 0.5, 1.0, 1.0);
    #if LABPBR_ENABLED == 1
        normalSample = textureGrad(normals, vTexCoord, uvDx, uvDy);
    #endif
    if (!isFoliageMat(vMatId)) {
        uv = applyLabPBRParallax(normals, normalSample, vTexCoord, uvDx, uvDy, vMidTexCoord, vTileHalfSize, viewDirTS, viewDist, pomShadow);
    }

    vec4 texCol = textureGrad(gtexture, uv, uvDx, uvDy);
    float cutoff = max(alphaTestRef, 0.1);
    if (texCol.a < cutoff) discard;

    // With separateAo=true: vColor.rgb is biome/vertex tint, vColor.a is vanilla AO
    vec3 albedoSrgb = texCol.rgb * vColor.rgb;
    vec3 albedoLin  = srgbToLinear(albedoSrgb);
    float vanillaAO = saturate(vColor.a) * pomShadow;


    vec4 specSample   = vec4(0.0);
    #if LABPBR_ENABLED == 1
        if (any(notEqual(uv, vTexCoord))) normalSample = textureGrad(normals, uv, uvDx, uvDy);
        specSample   = textureGrad(specular, uv, uvDx, uvDy);
    #endif

    vec2 atlasSz = vec2(max(atlasSize.x, 256), max(atlasSize.y, 256));
    vec2 extent = max(vTileHalfSize - 0.5 / atlasSz, vec2(0.0));
    vec4 bounds = vec4(vMidTexCoord - extent, vMidTexCoord + extent);
    if (any(lessThanEqual(extent, vec2(0.0))) || any(greaterThan(abs(uv-vMidTexCoord), vTileHalfSize + 1e-5))) {
        bounds = vec4(0.0, 0.0, 1.0, 1.0);
    }
    PBRMaterial mat = decodeMaterial(gtexture, uv, albedoLin, normalSample, specSample, vMatId, atlasSz, viewDist, uvDx, uvDy, bounds, texCol);

    #if AUTO_PBR == 1 && BLOCK_RELIEF > 0
        // A one-texel-wide rod or a partial cutout may have no safe
        // neighbouring texel on this face. Keep its local roll analytic.
        if (vMatId != MAT_DEFAULT && (bounds.z-bounds.x >= .999 || texCol.a < .999)
                && viewDist < 13. && texCol.a >= .1) {
            bool externalData = false;
            #if LABPBR_ENABLED == 1
                externalData = hasExternalLabPBR(normalSample,specSample);
            #endif
            if (!externalData) {
                vec2 slope = modelReliefSlope(uv*atlasSz,uvDx*atlasSz,uvDy*atlasSz,
                                              viewDist,vMatId,luminance(texCol.rgb));
                mat.tangentNormal = safeNormalize(mat.tangentNormal + vec3(slope,0.));
            }
        }
    #endif
    vec3 geoNormalWorld = safeNormalize(vTBNWorld[2]);
    vec3 perturbedWorld = safeNormalize(vTBNWorld * mat.tangentNormal);

    // Grass / foliage planes use softened upward normal blend for lush natural sunlight
    if (vMatId == MAT_GRASS_PLANT) {
        geoNormalWorld = safeNormalize(mix(geoNormalWorld, vec3(0.0, 1.0, 0.0), 0.72));
        perturbedWorld = safeNormalize(mix(perturbedWorld, vec3(0.0, 1.0, 0.0), 0.65));
    }

    outAlbedoAO = vec4(saturate(albedoSrgb * mat.microOcclusion), vanillaAO * mat.ao);
    outNormals  = packNormals(perturbedWorld, geoNormalWorld);
    outPBR      = vec4(mat.smoothness, mat.f0, mat.porosityOrSSS, mat.emission);
    outMeta     = vec4(vLmCoord.x, vLmCoord.y, encodeMatId(isReliefSurface(vMatId) ? MAT_DEFAULT : vMatId), 0.0);
}

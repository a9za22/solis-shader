#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/materials/block_ids.glsl"
#include "/lib/materials/pbr.glsl"

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;
uniform int blockEntityId;
uniform float alphaTestRef;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in mat3 vTBNWorld;
in vec3 vBlockViewPos;
#include "/lib/materials/model_relief.glsl"

/* RENDERTARGETS: 1,2,3,4 */
layout(location = 0) out vec4 outAlbedoAO;
layout(location = 1) out vec4 outNormals;
layout(location = 2) out vec4 outPBR;
layout(location = 3) out vec4 outMeta;

void main() {
    vec2 dx = dFdx(vTexCoord), dy = dFdy(vTexCoord);
    vec4 texCol = texture(gtexture, vTexCoord);
    float cutoff = max(alphaTestRef, 0.1);
    if (texCol.a < cutoff) discard;

    vec3 albedoSrgb = texCol.rgb * vColor.rgb;
    vec3 albedoLin  = srgbToLinear(albedoSrgb);
    int matId = classifyBlockId(blockEntityId);

    vec4 nSample = textureGrad(normals, vTexCoord, dx, dy);
    vec4 sSample = textureGrad(specular, vTexCoord, dx, dy);
    PBRMaterial mat = decodeMaterial(gtexture, vTexCoord, albedoLin, nSample, sSample, matId, vec2(textureSize(gtexture, 0)), 12.0, dx, dy, vec4(0.0,0.0,1.0,1.0), vec4(0.0));

    #if AUTO_PBR == 1 && BLOCK_RELIEF > 0
        bool externalData = false;
        #if LABPBR_ENABLED == 1
            externalData = hasExternalLabPBR(nSample,sSample);
        #endif
        if (!externalData && dot(vBlockViewPos,vBlockViewPos) < 169. && texCol.a > .01) {
            vec2 size = vec2(textureSize(gtexture,0));
            vec2 slope = modelReliefSlope(vTexCoord*size,dx*size,dy*size,length(vBlockViewPos),
                                          classifyTerrainId(blockEntityId),luminance(texCol.rgb));
            mat.tangentNormal = safeNormalize(mat.tangentNormal + vec3(slope,0.));
        }
    #endif
    vec3 geoN = safeNormalize(vTBNWorld[2]);
    vec3 pertN = safeNormalize(vTBNWorld * mat.tangentNormal);

    outAlbedoAO = vec4(saturate(albedoSrgb), saturate(vColor.a) * mat.ao);
    outNormals  = packNormals(pertN, geoN);
    outPBR      = vec4(mat.smoothness, mat.f0, mat.porosityOrSSS, mat.emission);
    outMeta     = vec4(vLmCoord.x, vLmCoord.y, encodeMatId(matId), 0.0);
}

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/space.glsl"
#include "/lib/materials/block_ids.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"
#include "/lib/atmosphere/nether_env.glsl"
#include "/lib/atmosphere/end_sky.glsl"
#include "/lib/lighting/shadows.glsl"
#include "/lib/lighting/brdf.glsl"

// =============================================================================
// Forward Post-Deferred Translucent Block Entity Shader
// Ensures banners, beds, chests, shulkers, signs & translucent BE layers write HDR colortex0!
// =============================================================================

#include "/lib/materials/model_relief.glsl"
#include "/lib/materials/pbr.glsl"
uniform sampler2D normals;
uniform sampler2D specular;
uniform sampler2D gtexture;
uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;
uniform sampler2D shadowcolor0;

uniform mat4 gbufferModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 shadowLightPosition;
uniform vec3 fogColor;
uniform float rainStrength;
uniform float nightVision;
uniform int frameCounter;
uniform int blockEntityId;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vFeetPos;
in vec3 vGeoNormalWorld;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    #if (AUTO_PBR == 1 && BLOCK_RELIEF > 0) || LABPBR_ENABLED == 1
        vec2 surfaceDx = dFdx(vTexCoord), surfaceDy = dFdy(vTexCoord);
        vec3 faceDx = dFdx(vFeetPos), faceDy = dFdy(vFeetPos);
    #endif
    vec4 texCol = texture(gtexture, vTexCoord) * vColor;
    if (texCol.a < (OVERLAY_GUARD == 1 ? 0.001 : 0.01)) discard;

    vec3 albedo = srgbToLinear(texCol.rgb);
    int matId = classifyBlockId(blockEntityId);

    vec3 N = safeNormalize(vGeoNormalWorld);
    vec3 V = safeNormalize(-vFeetPos);
    #if (AUTO_PBR == 1 && BLOCK_RELIEF > 0) || LABPBR_ENABLED == 1
        // No relief on the clear centre of a pane, the fluid interface or
        // unclassified translucent overlays. Preserve every alpha value.
        if (blockEntityId > 0 && texCol.a >= .08) {
            bool externalData = false;
            #if LABPBR_ENABLED == 1
                vec4 modelN = textureGrad(normals,vTexCoord,surfaceDx,surfaceDy);
                vec4 modelS = textureGrad(specular,vTexCoord,surfaceDx,surfaceDy);
                externalData = hasExternalLabPBR(modelN,modelS);
                // A specular-only map can have a black or flat filler in the
                // normal atlas. Decode only a true, non-neutral XY normal.
                if (externalData && dot(modelN.xy,modelN.xy) > .001 &&
                    dot(abs(modelN.xy-.5),vec2(1.)) > .02) {
                    vec2 xy = modelN.xy*2.-1.;
                    vec3 mapped = vec3(xy,sqrt(max(1.-dot(xy,xy),0.)));
                    N = solisFaceNormal(N,mapped,surfaceDx,surfaceDy,faceDx,faceDy);
                }
            #endif
            #if AUTO_PBR == 1 && BLOCK_RELIEF > 0
            if (!externalData && dot(vFeetPos,vFeetPos)<169.) {
                vec2 size = vec2(textureSize(gtexture,0));
                vec2 slope = modelReliefSlope(vTexCoord*size,surfaceDx*size,surfaceDy*size,
                                              length(vFeetPos),classifyTerrainId(blockEntityId),luminance(texCol.rgb));
                N = solisFaceNormal(N,vec3(slope,1.),surfaceDx,surfaceDy,faceDx,faceDy);
            }
            #endif
        }
    #endif
    if (dot(N, V) < 0.0) N = -N;

    float emission = 0.0;
    if (isEmissiveMat(matId)) {
        float luma = luminance(albedo);
        emission = (matId == MAT_EMIT_LAVA) ? clamp(0.65 + luma * 0.35, 0.65, 1.0) : smoothstep(0.15, 0.60, luma) * 0.90;
    }

    float blockLight = vLmCoord.x;
    float skyLight   = vLmCoord.y;
    vec3 lit = vec3(0.0);

    #if defined(DIMENSION_NETHER)
        vec3 netherAmb = getNetherAmbientLighting(N, fogColor);
        lit += albedo * netherAmb;
        lit += evaluateBlockLight(blockLight, albedo, matId, emission);
        lit += evaluateHandheldLight(vFeetPos, N, albedo, heldBlockLightValue, heldBlockLightValue2);

    #elif defined(DIMENSION_END)
        vec3 endKeyDir = getEndKeyLightDir();
        vec3 endAmb = getEndAmbientLighting(N);
        lit += albedo * endAmb;
        lit += evaluateDirectLighting(albedo, N, V, endKeyDir, vec3(0.82, 0.62, 1.18), vec3(1.0), 0.18, 0.04, 0.05, matId);
        lit += evaluateBlockLight(blockLight, albedo, matId, emission);
        lit += evaluateHandheldLight(vFeetPos, N, albedo, heldBlockLightValue, heldBlockLightValue2);

    #else
        vec3 sunDir   = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
        vec3 moonDir  = safeNormalize(mat3(gbufferModelViewInverse) * moonPosition);
        vec3 shadDir  = safeNormalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
        bool isDay    = sunDir.y >= 0.0;
        float flipFade = smoothstep(0.0, 0.055, abs(sunDir.y));
        vec3 lightRad = (isDay ? getSunIrradiance(sunDir, rainStrength) : getMoonIrradiance(moonDir, rainStrength)) * flipFade;

        vec3 shadowVis = computeShadow(
            shadowtex0, shadowtex1, shadowcolor0,
            vFeetPos, N, shadDir,
            shadowModelView, shadowProjection,
            gl_FragCoord.xy, frameCounter, 0.0, skyLight
        );
        lit += evaluateDirectLighting(albedo, N, V, shadDir, lightRad, shadowVis, 0.18, 0.04, 0.05, matId);

        float caveBase = 0.014;
        #if MIN_CAVE_LIGHT == 0
            caveBase = 0.004;
        #elif MIN_CAVE_LIGHT == 2
            caveBase = 0.032;
        #endif
        #if COLOR_STYLE == 2
            caveBase *= 0.45;
        #elif COLOR_STYLE == 0
            caveBase *= 1.25;
        #endif
        caveBase += nightVision * 0.25;

        vec3 skyAmb = getSkyAmbient(N, sunDir, rainStrength);
        float skyMask = pow(saturate(skyLight), 1.45);
        lit += albedo * skyAmb * (skyMask * 1.05);
        lit += albedo * vec3(caveBase);
        lit += evaluateBlockLight(blockLight, albedo, matId, emission);
        lit += evaluateHandheldLight(vFeetPos, N, albedo, heldBlockLightValue, heldBlockLightValue2);
    #endif

    outColor = vec4(max(lit, vec3(0.0)), texCol.a);
}

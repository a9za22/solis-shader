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
// Forward Post-Deferred Translucent Entity Shader
// Ensures MC 26.3 / Iris entityTranslucent entities (Piglins, Zombified Piglins,
// Slimes, Ghasts, Allays, ETF/FreshAnimations layers) write directly into HDR colortex0!
// =============================================================================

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
uniform vec4 entityColor;
uniform float rainStrength;
uniform float nightVision;
uniform int frameCounter;
uniform int entityId;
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
    vec4 texCol = texture(gtexture, vTexCoord) * vColor;
    if (texCol.a < (OVERLAY_GUARD == 1 ? 0.001 : 0.01)) discard;

    vec3 albedoSrgb = mix(texCol.rgb, entityColor.rgb, entityColor.a);
    vec3 albedo = srgbToLinear(albedoSrgb);

    vec3 N = safeNormalize(vGeoNormalWorld);
    vec3 V = safeNormalize(-vFeetPos);
    if (dot(N, V) < 0.0) N = -N;

    float smoothness = 0.16;
    float f0 = 0.04;
    float emission = 0.0;
    if (entityId == 20001) emission = 0.45;
    if (entityId == 20002) emission = 0.95;

    if (entityId == 20003) {
        float maxC = max3(albedoSrgb);
        float minC = min3(albedoSrgb);
        float sat  = (maxC > 1e-4) ? (maxC - minC) / maxC : 0.0;
        bool isDiamond = (albedoSrgb.b > albedoSrgb.r * 1.32 && albedoSrgb.g > albedoSrgb.r * 1.20 && maxC > 0.32);
        bool isGold    = (albedoSrgb.r > albedoSrgb.b * 1.60 && albedoSrgb.g > albedoSrgb.b * 1.32 && maxC > 0.42);
        bool isIron    = (sat < 0.11 && maxC > 0.44 && maxC <= 0.98);
        if (isDiamond || isGold || isIron) {
            smoothness = 0.80;
            f0 = 0.92;
        }
    }

    float blockLight = vLmCoord.x;
    float skyLight   = vLmCoord.y;
    vec3 lit = vec3(0.0);

    #if defined(DIMENSION_NETHER)
        vec3 netherAmb = getNetherAmbientLighting(N, fogColor);
        lit += albedo * netherAmb;
        lit += evaluateBlockLight(blockLight, albedo, MAT_ENTITY, emission);
        lit += evaluateHandheldLight(vFeetPos, N, albedo, heldBlockLightValue, heldBlockLightValue2);

    #elif defined(DIMENSION_END)
        vec3 endKeyDir = getEndKeyLightDir();
        vec3 endAmb = getEndAmbientLighting(N);
        lit += albedo * endAmb;
        lit += evaluateDirectLighting(albedo, N, V, endKeyDir, vec3(0.82, 0.62, 1.18), vec3(1.0), smoothness, f0, 0.10, MAT_ENTITY);
        lit += evaluateBlockLight(blockLight, albedo, MAT_ENTITY, emission);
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
        lit += evaluateDirectLighting(albedo, N, V, shadDir, lightRad, shadowVis, smoothness, f0, 0.10, MAT_ENTITY);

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
        lit += evaluateBlockLight(blockLight, albedo, MAT_ENTITY, emission);
        lit += evaluateHandheldLight(vFeetPos, N, albedo, heldBlockLightValue, heldBlockLightValue2);
    #endif

    outColor = vec4(max(lit, vec3(0.0)), texCol.a);
}

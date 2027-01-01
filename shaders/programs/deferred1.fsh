#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/space.glsl"
#include "/lib/materials/block_ids.glsl"
#ifdef DIMENSION_OVERWORLD
#define AMBER_SKY_FRAGMENT
#endif
#define AMBER_GALACTIC_SKY
#include "/lib/atmosphere/sky_overworld.glsl"
#include "/lib/atmosphere/clouds.glsl"
#include "/lib/atmosphere/nether_env.glsl"
#include "/lib/atmosphere/end_sky.glsl"
#include "/lib/lighting/shadows.glsl"
#include "/lib/lighting/brdf.glsl"
#include "/lib/lighting/ao.glsl"
#include "/lib/lighting/ssr.glsl"
#include "/lib/lighting/water.glsl"

#include "/lib/lighting/sprite.glsl"
uniform float sunAngle;

uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex3;
uniform sampler2D colortex4;
uniform sampler2D depthtex0;

uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;
uniform sampler2D shadowcolor0;
uniform sampler2D colortex11; // Pre-baked 512x512 Weather/Cirrus/Caustics LUT

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;

uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 shadowLightPosition;
uniform vec3 fogColor;
uniform float rainStrength;
uniform float wetness;
uniform float frameTimeCounter;
uniform float nightVision;
uniform int frameCounter;
uniform int isEyeInWater;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;

in vec2 vTexCoord;

/* RENDERTARGETS: 0,2,3 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outNormals;
layout(location = 2) out vec4 outPBR;

vec3 backgroundSky() {
    vec3 viewPos = screenToView(vec3(vTexCoord, 1.0), gbufferProjectionInverse);
    vec3 rayDir = safeNormalize(mat3(gbufferModelViewInverse) * viewPos);

    #if defined(DIMENSION_NETHER)
        vec3 sky = evaluateNetherSky(colortex11, rayDir, fogColor, frameTimeCounter);
    #elif defined(DIMENSION_END)
        vec3 sky = evaluateEndSky(colortex11, rayDir, frameTimeCounter);
    #else
        vec3 sunDir  = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
        vec3 moonDir = safeNormalize(mat3(gbufferModelViewInverse) * moonPosition);
        vec3 sky = evaluateOverworldSky(rayDir, sunDir, moonDir, rainStrength, frameTimeCounter, true);
    #endif

    return sky;
}

void main() {
    float depth = texture(depthtex0, vTexCoord).r;
    if (depth >= 0.99999) {
        outColor   = vec4(backgroundSky(), 1.0);
        // Deferred2 returns at the same sky depth. No material sample
        // belongs to a sky ray. Initializing both attachments keeps a
        // deterministic boundary for the following draw.
        outNormals = vec4(0.);
        outPBR     = vec4(0.);
        return;
    }

    vec4 col2 = texture(colortex2, vTexCoord);
    vec4 col3 = texture(colortex3, vTexCoord);

    vec4 col1 = texture(colortex1, vTexCoord);
    vec4 col4 = texelFetch(colortex4, ivec2(gl_FragCoord.xy), 0);

    vec3 albedo     = srgbToLinear(col1.rgb);
    float vanillaAO = saturate(col1.a);
    vec3 N          = unpackPerturbedNormal(col2);
    vec3 geoN       = unpackGeoNormal(col2);

    float smoothness    = col3.r;
    float labF0         = col3.g;
    float porosityOrSSS = col3.b;
    float emission      = col3.a;

    float blockLight = col4.r;
    float skyLight   = col4.g;
    int   matId      = decodeMatId(col4.b);
    float handFlag   = col4.a;

    if (matId == MAT_PARTICLE) {
        outColor = vec4(solisSpriteLighting(albedo,col4.rg,sunAngle,rainStrength),1.0);
        outNormals = col2;
        outPBR = col3;
        return;
    }

    vec3 viewPos  = screenToView(vec3(vTexCoord, depth), gbufferProjectionInverse);
    vec3 feetPos  = viewToFeet(viewPos, gbufferModelViewInverse);
    vec3 worldPos = feetPos + cameraPosition;
    vec3 V        = safeNormalize(-feetPos);

    // Rain wetness & dynamic puddles (Overworld outdoor top faces only)
    #if !defined(DIMENSION_NETHER) && !defined(DIMENSION_END)
        if (handFlag < 0.75 && !isFoliageMat(matId)) {
            applyRainPuddles(worldPos, geoN, skyLight, wetness, rainStrength, frameTimeCounter, albedo, N, smoothness);
        }
    #endif

    // Screen-Space Ground-Truth AO (GTAO) combined cleanly with vanilla AO
    vec3 viewNormal = safeNormalize(mat3(gbufferModelView) * N);
    float gtao = (handFlag > 0.75) ? 1.0 : computeGTAO(depthtex0, vTexCoord, viewPos, viewNormal, gbufferProjection, gbufferProjectionInverse, gl_FragCoord.xy, frameCounter);
    float totalAO = saturate(mix(0.45, 1.0, vanillaAO) * gtao);

    vec3 lit = vec3(0.0);

    // Cave / unlit dark floor calibrated by MIN_CAVE_LIGHT & COLOR_STYLE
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

    #if defined(DIMENSION_NETHER)
        // Biome-adaptive volcanic Nether lighting
        vec3 netherAmb = getNetherAmbientLighting(N, fogColor);
        lit += albedo * netherAmb * totalAO;
        lit += evaluateBlockLight(blockLight, albedo, matId, emission);
        lit += evaluateHandheldLight(feetPos, N, albedo, heldBlockLightValue, heldBlockLightValue2);

    #elif defined(DIMENSION_END)
        // Cosmic End Island lighting (Black Hole key direction + nebula ambient)
        vec3 endKeyDir = getEndKeyLightDir();
        vec3 endAmb = getEndAmbientLighting(N);
        lit += albedo * endAmb * totalAO;
        // Crisp specular glint on End Stone / Obsidian / Metals from the accretion disk
        lit += evaluateDirectLighting(albedo, N, V, endKeyDir, vec3(0.82, 0.62, 1.18), vec3(1.0), smoothness, labF0, porosityOrSSS, matId);
        lit += evaluateBlockLight(blockLight, albedo, matId, emission);
        lit += evaluateHandheldLight(feetPos, N, albedo, heldBlockLightValue, heldBlockLightValue2);

    #else
        // Full Physical Overworld Lighting (Sun/Moon + PCSS Shadows + Cloud Shadows + BRDF + SSS)
        vec3 sunDir   = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
        vec3 moonDir  = safeNormalize(mat3(gbufferModelViewInverse) * moonPosition);
        vec3 shadDir  = safeNormalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
        bool isDay    = sunDir.y >= 0.0;
        vec3 L        = shadDir;
        float flipFade = smoothstep(0.0, 0.055, abs(sunDir.y));
        vec3 lightRad = (isDay ? getSunIrradiance(sunDir, rainStrength) : getMoonIrradiance(moonDir, rainStrength)) * flipFade;

        float sssMask = (isFoliageMat(matId) || porosityOrSSS > 0.28) ? 1.0 : 0.0;
        vec3 shadowVis = vec3(1.0);
        if (handFlag < 0.75 && flipFade > 0.0) {
            shadowVis = computeShadow(
                shadowtex0, shadowtex1, shadowcolor0,
                feetPos, geoN, shadDir,
                shadowModelView, shadowProjection,
                gl_FragCoord.xy, frameCounter, sssMask, skyLight
            );
            if (skyLight > 0.02) {
                float cloudShad = evaluateCloudShadow(colortex11, worldPos, shadDir, frameTimeCounter, rainStrength);
                shadowVis *= cloudShad;
            }
        }

        // Direct sunlit/moonlit Cook-Torrance PBR + Foliage/Snow SSS (soften close-up hand direct glare)
        #if SOLIS_RADIANCE > 0 && FOLIAGE_SSS == 1
            if (isFoliageMat(matId) && handFlag < 0.75) {
                float transmission = pow4(saturate(dot(-V, L))) * pow2(skyLight);
                lit += sqrt(albedo) * vec3(1.0, 0.89, 0.34) * lightRad * shadowVis
                    * (transmission * (SOLIS_RADIANCE == 2 ? 0.095 : 0.062));
            }
        #endif
        // A hand is excluded from the shadow map. It still needs sky access.
        vec3 handAtten = (handFlag >= 0.75) ? vec3(0.68 * smoothstep(0.01,0.80,skyLight)) : vec3(1.0);
        lit += evaluateDirectLighting(albedo, N, V, L, lightRad * handAtten, shadowVis, smoothness, labF0, porosityOrSSS, matId);

        // Reconstruct the moving underwater caustic pattern from the LUT.
        if (isEyeInWater == 1 && isDay && handFlag < 0.75 && skyLight > 0.02) {
            float caustics = computeWaterCausticsFast(colortex11, worldPos, sunDir, frameTimeCounter);
            float upMask = saturate(N.y * 0.85 + 0.15);
            lit += albedo * lightRad * shadowVis * (caustics * upMask * pow2(skyLight) * 0.55);
        }

        // Hemispheric sky ambient modulated by skylight & GTAO (energy-conserving on metals, gentle shadow fill!)
        vec3 skyAmb = getSkyAmbient(N, sunDir, rainStrength);
        float skyMask = pow(saturate(skyLight), 1.45);
        bool isMetal = (labF0 >= 0.90);
        lit += albedo * skyAmb * (skyMask * totalAO * (isMetal ? 0.16 : 1.05));

        #if SOLIS_RADIANCE > 0
            // Cool skylight and a grazing warm return on exposed surfaces.
            // Both vanish in enclosed rooms and under storm clouds.
            float openSky = skyMask*totalAO*(1.0-rainStrength)*(isMetal?0.14:1.0);
            float dusk = exp2(-pow2((sunDir.y - 0.095)*6.3));
            float night = 1.0 - smoothstep(-0.25,-0.04,sunDir.y);
            float horizon = 1.0-abs(N.y);
            vec3 bounce = vec3(0.019,0.060,0.131) * (night*(0.36 + 0.64*saturate(N.y)));
            bounce += vec3(0.12,0.040,0.018)*(dusk*(0.20+0.80*horizon));
            // Split low-angle return into a warm grazing side and cool
            // skylight. Occlusion, metalness, rain and access to the sky
            // bound both lobes. No artificial sun on an enclosed wall.
            float toward = saturate(.5 + .5*dot(N,sunDir));
            float wrap = dusk*horizon;
            bounce += vec3(.087,.028,.008)*(wrap*toward*toward);
            bounce += vec3(.008,.020,.060)*(wrap*(1.-toward));
            lit += albedo * bounce * openSky;
            // A broad grazing highlight on sun-facing porous surfaces.
            float edge = pow4(1. - saturate(dot(N,V)));
            float sunsetKey = openSky*dusk*edge*saturate(dot(N,sunDir))*smoothstep(.0,.08,sunDir.y);
            lit += sqrt(albedo)*lightRad*shadowVis*(sunsetKey*.074);
        #endif

        // Cave / night minimum readable bounce + Night Vision
        lit += albedo * vec3(caveBase) * totalAO;

        // Multi-temperature Blocklight + Self-Emission + Handheld Dynamic Light
        // Occlude local bounce at contacts, keep the emitter itself unoccluded.
        float contact = mix(0.50,1.0,totalAO);
        float localAO = mix(contact,1.0,saturate(emission));
        vec3 lamp = evaluateBlockLight(blockLight, albedo, matId, emission);
        #if SOLIS_RADIANCE > 0
            // Keep the hot emitter intact. The dim surround picks up a
            // neutral fill and the warm shoulder follows the relief normals.
            float shoulder = blockLight*(1.-blockLight)*(1.-saturate(emission));
            float wrapLight = clamp(N.y-geoN.y,-.42,.42);
            lamp *= 1. + shoulder * (vec3(.01,.10,.21) + vec3(.48,.38,.32)*wrapLight);
        #endif
        lit += lamp * localAO;
        lit += evaluateHandheldLight(feetPos, N, albedo, heldBlockLightValue, heldBlockLightValue2) * contact;
    #endif

    outColor   = vec4(max(lit, vec3(0.0)), 1.0);
    // Write updated puddle-perturbed normal & smoothness back for deferred2 SSR
    outNormals = packNormals(N, geoN);
    outPBR     = vec4(smoothness, labF0, porosityOrSSS, emission);
}

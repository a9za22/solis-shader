#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"
#include "/lib/materials/block_ids.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"
#include "/lib/lighting/brdf.glsl"
#include "/lib/lighting/ssr.glsl"
#include "/lib/lighting/water.glsl"

uniform sampler2D gtexture;
uniform sampler2D colortex7; // Pre-water fully lit opaque HDR snapshot
uniform sampler2D depthtex1; // Opaque-only depth behind translucent surface

uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform float viewWidth;
uniform float viewHeight;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform int frameCounter;
uniform int isEyeInWater;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vViewPos;
in vec3 vFeetPos;
in vec3 vGeoNormalWorld;
flat in int vMatId;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    vec2 screenUV = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    vec3 worldPos = vFeetPos + cameraPosition;
    vec3 V = safeNormalize(-vFeetPos);
    vec3 sunDir = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
    vec3 moonDir = safeNormalize(mat3(gbufferModelViewInverse) * moonPosition);

    // =========================================================================
    // Case 1: Physically-Based Realistic Water (Refraction + Absorption + Caustics + SSR)
    // =========================================================================
    if (vMatId == MAT_WATER) {
        vec3 N = computeWaterNormal(worldPos, vGeoNormalWorld, frameTimeCounter, rainStrength);
        if (dot(N, V) < 0.0) N = -N; // Flip normal when viewing water surface from underwater
        vec3 Nview = safeNormalize(mat3(gbufferModelView) * N);

        float opaqueDepth = texture(depthtex1, screenUV).r;
        vec3 opaqueView = screenToView(vec3(screenUV, opaqueDepth), gbufferProjectionInverse);
        float rawWaterDepth = max(length(opaqueView) - length(vViewPos), 0.05);

        // Screen-space refraction UV perturbation (clamped to shallow edges to prevent leaks)
        vec2 refractOffset = Nview.xy * (0.024 * clamp(rawWaterDepth * 0.35, 0.0, 1.0) * float(WATER_WAVE_STRENGTH));
        vec2 refractUV = clamp(screenUV + refractOffset, vec2(0.002), vec2(0.998));

        // Anti-leak check: only accept refracted sample if behind the water surface
        float refrDepth = texture(depthtex1, refractUV).r;
        if (refrDepth <= gl_FragCoord.z) {
            refractUV = screenUV;
            refrDepth = opaqueDepth;
        }

        vec3 refrView = screenToView(vec3(refractUV, refrDepth), gbufferProjectionInverse);
        float waterDepth = max(length(refrView) - length(vViewPos), 0.05);
        vec3 bedWorldPos = viewToFeet(refrView, gbufferModelViewInverse) + cameraPosition;

        vec3 bgColor = texture(colortex7, refractUV).rgb;

        // Sunlit riverbed caustics
        #if !defined(DIMENSION_NETHER) && !defined(DIMENSION_END)
            float caustics = computeWaterCaustics(bedWorldPos, sunDir, frameTimeCounter);
            vec3 sunRad = getSunIrradiance(sunDir, rainStrength);
            float causticFade = exp(-waterDepth * 0.16) * vLmCoord.y;
            bgColor += bgColor * sunRad * (caustics * causticFade * 0.42);
        #endif

        // Beer-Lambert depth absorption + underwater scatter volume
        vec3 transmittance = computeWaterTransmittance(waterDepth);
        #if defined(DIMENSION_NETHER)
            vec3 waterScatter = vec3(0.18, 0.06, 0.04);
        #elif defined(DIMENSION_END)
            vec3 waterScatter = vec3(0.05, 0.04, 0.11);
        #else
            float dayWeight = smoothstep(-0.10, 0.22, sunDir.y);
            vec3 waterScatter = mix(vec3(0.008, 0.022, 0.045), vec3(0.048, 0.215, 0.285), dayWeight) * (0.25 + 0.75 * vLmCoord.y);
        #endif
        vec3 refracted = bgColor * transmittance + waterScatter * (1.0 - transmittance);

        // Reflection: Sky fallback + Screen-Space Reflection (SSR)
        vec3 R = reflect(-V, N);
        #if defined(DIMENSION_NETHER)
            vec3 skyRefl = vec3(0.24, 0.08, 0.05);
        #elif defined(DIMENSION_END)
            vec3 skyRefl = vec3(0.06, 0.04, 0.14);
        #else
            vec3 skyRefl = evaluateOverworldSky(vec3(R.x, max(R.y, 0.02), R.z), sunDir, moonDir, rainStrength, frameTimeCounter, false);
            skyRefl *= (0.18 + 0.82 * pow2(vLmCoord.y));
        #endif

        vec3 reflection = skyRefl;
        #if WATER_SSR == 1
            vec3 viewReflDir = safeNormalize(mat3(gbufferModelView) * R);
            vec4 ssr = traceScreenSpaceReflection(colortex7, depthtex1, vViewPos, viewReflDir, gbufferProjection, gbufferProjectionInverse, gl_FragCoord.xy, frameCounter, 0.04);
            reflection = mix(skyRefl, ssr.rgb, ssr.a);
        #endif

        // Crisp sun/moon specular glints dancing on ripples
        #if !defined(DIMENSION_NETHER) && !defined(DIMENSION_END)
            vec3 lightDir = (sunDir.y > -0.04) ? sunDir : moonDir;
            vec3 lightCol = (sunDir.y > -0.04) ? getSunIrradiance(sunDir, rainStrength) : getMoonIrradiance(moonDir, rainStrength);
            vec3 H = safeNormalize(V + lightDir);
            float spec = distributionGGX(saturate(dot(N, H)), 0.032) * 0.18;
            reflection += lightCol * spec * pow2(vLmCoord.y);
        #endif

        // Physical Fresnel (F0 = 0.02 for water)
        float NdotV = max(dot(N, V), 0.02);
        float fresnel = fresnelSchlick(NdotV, vec3(0.02)).r;
        fresnel = (isEyeInWater == 1) ? saturate(fresnel * 1.35) : fresnel;

        // Soft shoreline foam blend at ultra-shallow depth
        float shoreFade = smoothstep(0.0, 0.18, waterDepth);
        vec3 finalWater = mix(refracted, reflection, fresnel * shoreFade);

        outColor = vec4(finalWater, 1.0);
        return;
    }

    // =========================================================================
    // Case 2: Stained Glass, Ice, Portals, Slime/Honey Translucent Blocks
    // =========================================================================
    vec4 texCol = texture(gtexture, vTexCoord) * vColor;
    if (texCol.a < 0.01) discard;

    vec3 albedo = srgbToLinear(texCol.rgb);
    vec3 N = safeNormalize(vGeoNormalWorld);
    vec3 R = reflect(-V, N);

    #if defined(DIMENSION_NETHER)
        vec3 skyRefl = vec3(0.24, 0.08, 0.05);
        vec3 direct = vec3(0.45, 0.18, 0.10);
    #elif defined(DIMENSION_END)
        vec3 skyRefl = vec3(0.07, 0.05, 0.15);
        vec3 direct = vec3(0.32, 0.26, 0.48);
    #else
        vec3 skyRefl = evaluateOverworldSky(R, sunDir, moonDir, rainStrength, frameTimeCounter, false);
        vec3 lightDir = (sunDir.y > -0.04) ? sunDir : moonDir;
        vec3 direct = ((sunDir.y > -0.04) ? getSunIrradiance(sunDir, rainStrength) : getMoonIrradiance(moonDir, rainStrength)) * saturate(dot(N, lightDir));
        direct += getSkyAmbient(N, sunDir, rainStrength);
    #endif

    vec3 blockLit = vec3(1.0, 0.62, 0.28) * pow2(vLmCoord.x) * 1.4;
    vec3 surface = albedo * (direct * (0.25 + 0.75 * vLmCoord.y) + blockLit);

    // Portal glow
    if (vMatId == MAT_PORTAL) {
        surface = albedo * 3.2;
    }

    float fresnel = fresnelSchlick(max(dot(N, V), 0.02), vec3(0.05)).r;
    vec3 result = mix(surface, skyRefl, fresnel * 0.65);

    outColor = vec4(result, saturate(texCol.a + fresnel * 0.25));
}

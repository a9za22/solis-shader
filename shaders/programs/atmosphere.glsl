#include "/lib/settings.glsl"
#include "/lib/buffers.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/space.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"
#include "/lib/atmosphere/fog.glsl"
#include "/lib/atmosphere/nether_env.glsl"
#include "/lib/atmosphere/end_sky.glsl"

/*
const int colortex0Format = RGBA16F;
const int colortex1Format = RGBA8;
const int colortex2Format = RGBA16;
const int colortex3Format = RGBA8;
const int colortex4Format = RGBA8;
const int colortex5Format = RGBA16F;
const int colortex6Format = RGBA16F;
const int colortex7Format = RGBA16F;
const int colortex8Format = RGBA16F;
*/

uniform sampler2D colortex0;
uniform sampler2D colortex4;
uniform sampler2D colortex11; // Pre-baked seamless Voronoi caustics LUT (.a)
uniform sampler2D depthtex0;
uniform sampler2D shadowtex0;
#if SOLIS_RADIANCE != 2 || COLORED_SHADOWS != 1
uniform sampler2D shadowtex1;
#endif

uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 fogColor;
uniform float far;
uniform float rainStrength;
uniform float frameTimeCounter;
uniform int frameCounter;
uniform int isEyeInWater;

in vec2 vTexCoord;

vec3 solisAtmosphere(float depth) {
    vec3 color = texture(colortex0, vTexCoord).rgb;

    vec3 viewPos = screenToView(vec3(vTexCoord, depth), gbufferProjectionInverse);
    vec3 feetPos = viewToFeet(viewPos, gbufferModelViewInverse);
    vec3 rayDir  = safeNormalize(feetPos);

    #if defined(DIMENSION_NETHER)
        if (depth >= 0.565) {
            if (depth < 0.99999) {
                color = applyNetherFog(color, feetPos, rayDir, fogColor, far, frameTimeCounter);
            }
            float emberMaxDist = (depth >= 0.99999) ? 38.0 : min(length(feetPos), 38.0);
            color += evaluateNetherEmbers(cameraPosition, rayDir, emberMaxDist, frameTimeCounter);
        }
    #elif defined(DIMENSION_END)
        if (depth >= 0.565 && depth < 0.99999) {
            color = applyEndFog(color, feetPos, rayDir, far, frameTimeCounter);
        }
    #else
        vec3 sunDir  = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
        vec3 moonDir = safeNormalize(mat3(gbufferModelViewInverse) * moonPosition);

        if (isEyeInWater == 1) {
            // Full underwater Beer-Lambert absorption + shimmering Tyndall volumetric godrays!
            vec3 marchEnd = (depth >= 0.99999) ? (rayDir * 44.0) : feetPos;
            color = applyUnderwaterVolumetricFog(
                shadowtex1, colortex11, color, marchEnd, cameraPosition,
                sunDir, moonDir, shadowModelView, shadowProjection,
                far, rainStrength, frameTimeCounter,
                gl_FragCoord.xy, frameCounter
            );
        } else if (depth >= 0.565) {
            // Do not inject outdoor haze or a solar shaft on a sealed wall.
            // Preserve far boundary fog and sky behind translucent surfaces.
            float access = 1.0;
            float reflectedLight = 0.0;
            if (depth < 0.99999) {
                vec2 surface = texelFetch(colortex4, ivec2(gl_FragCoord.xy), 0).gb;
                float skylight = surface.x;
                // Encoded water and ice already reflect a lit sky. Temper additive
                // forward scattering in clear weather, keeping all medium samples.
                float material = floor(surface.y * 255.0 + 0.5);
                reflectedLight = (material == 1.0 || material == 2.0) ? 1.0 : 0.0;
                access = max(smoothstep(0.002,0.48,skylight),smoothstep(0.54*far,0.90*far,length(feetPos)));
                if (access == 0.0) return max(color,vec3(0.0));
            }
            if (depth < 0.99999) {
                color = mix(color,applyOverworldAerialFog(color, feetPos, rayDir, sunDir, moonDir, far, rainStrength, frameTimeCounter),access);
            }
            vec3 marchEnd = (depth >= 0.99999) ? (rayDir * 145.0) : feetPos;
            float lowLight = 1.0 - smoothstep(0.12,0.50,abs(sunDir.y));
            float glareWeight = 1.0 - reflectedLight * lowLight * (1.0 - rainStrength)
                              * (1.0 - smoothstep(0.40*far,0.90*far,length(feetPos))) * 0.78;
            color += (access * glareWeight) * computeVolumetricGodrays(
                shadowtex0, marchEnd, sunDir, moonDir,
                shadowModelView, shadowProjection,
                rainStrength, gl_FragCoord.xy, frameCounter
            );
        }
    #endif

    return max(color, vec3(0.0));
}

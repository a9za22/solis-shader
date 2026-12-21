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
uniform sampler2D colortex11; // Pre-baked seamless Voronoi caustics LUT (.a)
uniform sampler2D depthtex0;
uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;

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

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    vec3 color = texture(colortex0, vTexCoord).rgb;
    float depth = texture(depthtex0, vTexCoord).r;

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
            if (depth < 0.99999) {
                color = applyOverworldAerialFog(color, feetPos, rayDir, sunDir, moonDir, far, rainStrength, frameTimeCounter);
            }
            vec3 marchEnd = (depth >= 0.99999) ? (rayDir * 145.0) : feetPos;
            color += computeVolumetricGodrays(
                shadowtex0, marchEnd, sunDir, moonDir,
                shadowModelView, shadowProjection,
                rainStrength, gl_FragCoord.xy, frameCounter
            );
        }
    #endif

    outColor = vec4(max(color, vec3(0.0)), 1.0);
}

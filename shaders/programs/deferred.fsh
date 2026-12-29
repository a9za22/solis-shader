#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/space.glsl"
#ifdef DIMENSION_OVERWORLD
#define AMBER_SKY_FRAGMENT
#endif
#define AMBER_GALACTIC_SKY
#include "/lib/atmosphere/sky_overworld.glsl"
#include "/lib/atmosphere/nether_env.glsl"
#include "/lib/atmosphere/end_sky.glsl"

uniform sampler2D depthtex0;
uniform sampler2D colortex11; // Pre-baked smooth Perlin FBM LUT for silky End Nebula & Nether Smoke

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 fogColor;
uniform float rainStrength;
uniform float frameTimeCounter;

in vec2 vTexCoord;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    float depth = texture(depthtex0, vTexCoord).r;
    if (depth < 0.99999) {
        outColor = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    }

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

    outColor = vec4(sky, 1.0);
}

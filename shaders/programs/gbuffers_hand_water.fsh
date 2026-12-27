#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/space.glsl"
#include "/lib/materials/block_ids.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"
#include "/lib/lighting/brdf.glsl"

// =============================================================================
// Dedicated First-Person Translucent Hand / Skin Overlay Shader
// Fixes MC 26.3 / CustomSkinLoader translucent sleeve & overlay layers from
// incorrectly entering gbuffers_water.fsh and gaining mirror/glass sky reflections!
// =============================================================================

uniform sampler2D gtexture;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform mat4 gbufferModelViewInverse;
uniform float rainStrength;
uniform float frameTimeCounter;
uniform int heldItemId;
uniform int heldItemId2;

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
    vec4 texCol = texture(gtexture, vTexCoord) * vColor;
    if (texCol.a < 0.01) discard;

    vec3 albedo = srgbToLinear(texCol.rgb);
    vec3 N = safeNormalize(vGeoNormalWorld);
    vec3 V = safeNormalize(-vFeetPos);
    if (dot(N, V) < 0.0) N = -N;

    vec3 direct;
    #if defined(DIMENSION_NETHER)
        direct = vec3(0.55, 0.24, 0.14);
    #elif defined(DIMENSION_END)
        direct = vec3(0.32, 0.28, 0.50);
    #else
        vec3 sunDir  = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
        vec3 moonDir = safeNormalize(mat3(gbufferModelViewInverse) * moonPosition);
        vec3 lDir    = (sunDir.y >= 0.0) ? sunDir : moonDir;
        vec3 lCol    = (sunDir.y >= 0.0) ? getSunIrradiance(sunDir, rainStrength) : getMoonIrradiance(moonDir, rainStrength);
        lCol *= smoothstep(0.0, 0.025, abs(sunDir.y));
        float ndotl  = saturate(dot(N, lDir) * 0.72 + 0.28);
        direct = lCol * (ndotl * INV_PI * 0.75) + getSkyAmbient(N, sunDir, rainStrength) * 0.85;
    #endif

    vec3 blockLit = vec3(1.0, 0.60, 0.25) * pow2(vLmCoord.x) * 1.4;
    vec3 surface  = albedo * (direct * (0.20 + 0.80 * pow2(vLmCoord.y)) + blockLit);

    // Only genuinely held glass/crystal items get a very subtle Fresnel glint; bare skin/sleeves stay 100% matte!
    bool holdingGlass = (heldItemId == 30002 || heldItemId2 == 30002);
    if (holdingGlass && vMatId == MAT_GLASS) {
        float fresnel = fresnelSchlick(max(dot(N, V), 0.02), vec3(0.04)).r;
        #if !defined(DIMENSION_NETHER) && !defined(DIMENSION_END)
            vec3 sunDir  = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
            vec3 moonDir = safeNormalize(mat3(gbufferModelViewInverse) * moonPosition);
            vec3 skyRefl = evaluateOverworldSky(reflect(-V, N), sunDir, moonDir, rainStrength, frameTimeCounter, false);
            surface = mix(surface, skyRefl, fresnel * 0.25);
        #endif
    }

    outColor = vec4(max(surface, vec3(0.0)), texCol.a);
}

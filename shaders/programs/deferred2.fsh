#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/space.glsl"
#include "/lib/materials/block_ids.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"
#include "/lib/atmosphere/nether_env.glsl"
#include "/lib/atmosphere/end_sky.glsl"
#include "/lib/lighting/brdf.glsl"
#include "/lib/lighting/ssr.glsl"
#include "/lib/lighting/ssgi.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex3;
uniform sampler2D colortex4;
uniform sampler2D depthtex0;
uniform sampler2D colortex11;

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 fogColor;
uniform float rainStrength;
uniform float frameTimeCounter;
uniform int frameCounter;

in vec2 vTexCoord;

/* RENDERTARGETS: 0,7 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outOpaqueSnapshot;

void main() {
    vec3 lit = texture(colortex0, vTexCoord).rgb;
    float depth = texture(depthtex0, vTexCoord).r;

    if (depth >= 0.99999) {
        outColor = vec4(lit, 1.0);
        outOpaqueSnapshot = vec4(lit, 1.0);
        return;
    }

    vec4 col1 = texture(colortex1, vTexCoord);
    vec4 col2 = texture(colortex2, vTexCoord);
    vec4 col3 = texture(colortex3, vTexCoord);
    vec4 col4 = texture(colortex4, vTexCoord);

    vec3 albedo     = srgbToLinear(col1.rgb);
    vec3 N          = unpackPerturbedNormal(col2);
    float smoothness = col3.r;
    float labF0      = col3.g;
    float skyLight   = col4.g;
    float handFlag   = col4.a;

    vec3 viewPos    = screenToView(vec3(vTexCoord, depth), gbufferProjectionInverse);
    vec3 feetPos    = viewToFeet(viewPos, gbufferModelViewInverse);
    vec3 V          = safeNormalize(-feetPos);
    vec3 viewNormal = safeNormalize(mat3(gbufferModelView) * N);

    // 1. Single-Bounce Screen-Space Diffuse Global Illumination (SSGI)
    #if SSGI_ENABLED >= 1
        if (handFlag < 0.75) {
            vec3 gi = computeSSGI(colortex0, depthtex0, viewPos, viewNormal, gbufferProjection, gbufferProjectionInverse, gl_FragCoord.xy, frameCounter);
            lit += albedo * gi * (0.85 * (1.0 - (labF0 >= 0.90 ? 0.85 : 0.0)));
        }
    #endif

    // 2. Opaque Specular Reflections (Metals, Armor, Polished Stone, Ice, Rain Puddles, Held Metallic Tools)
    float roughness = clamp(1.0 - smoothness, 0.04, 1.0);
    if (smoothness > 0.28) {
        vec3 R = reflect(-V, N);
        bool isMetal = labF0 >= 0.90;
        vec3 F0 = isMetal ? mix(albedo, vec3(0.95), 0.12) : vec3(clamp(labF0, 0.03, 0.20));
        float NdotV = max(dot(N, V), 0.02);
        vec3 F = fresnelSchlickRoughness(NdotV, F0, roughness);

        // Sky / Environment fallback reflection (includeCelestial=false prevents unshadowed double sun-disc glare!)
        #if defined(DIMENSION_NETHER)
            vec3 envRefl = evaluateNetherSky(colortex11, R, fogColor, frameTimeCounter);
        #elif defined(DIMENSION_END)
            vec3 envRefl = evaluateEndNebula(colortex11, R, frameTimeCounter);
        #else
            vec3 sunDir  = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
            vec3 moonDir = safeNormalize(mat3(gbufferModelViewInverse) * moonPosition);
            vec3 skyEnv  = evaluateOverworldSky(R, sunDir, moonDir, rainStrength, frameTimeCounter, false);
            vec3 nightIndoorFloor = vec3(0.045, 0.062, 0.098) * (0.35 + 0.65 * saturate(R.y * 0.5 + 0.5));
            vec3 envRefl = max(skyEnv * (0.18 + 0.82 * pow2(skyLight)), nightIndoorFloor);
            // Blocklight specular sheen on glossy armor/metals indoors or at night
            float blockL = col4.r;
            if (blockL > 0.05) {
                envRefl += vec3(1.0, 0.62, 0.28) * (pow2(blockL) * 0.45);
            }
        #endif

        // Physically attenuate environment reflection by AO and roughness
        float aoVis = mix(0.45, 1.0, saturate(col1.a));
        float roughAtten = mix(1.0, 0.42, roughness * roughness);
        envRefl *= aoVis * roughAtten;
        if (handFlag >= 0.75) {
            envRefl *= 0.55;
        }

        vec3 reflColor = envRefl;
        #if SSR_ENABLED == 1
            // Trace screen-space reflections on world metals, armor stands, entities, and puddles (skip hand self-hit)
            if (handFlag < 0.75) {
                vec3 viewRefl = safeNormalize(mat3(gbufferModelView) * R);
                vec4 ssr = traceScreenSpaceReflection(colortex0, depthtex0, viewPos, viewRefl, gbufferProjection, gbufferProjectionInverse, gl_FragCoord.xy, frameCounter, roughness);
                reflColor = mix(envRefl, ssr.rgb, ssr.a);
            }
        #endif

        float reflWeight = smoothstep(0.28, 0.82, smoothness);
        lit += reflColor * F * reflWeight;
    }

    vec4 finalOpaque = vec4(max(lit, vec3(0.0)), 1.0);
    outColor = finalOpaque;
    // Snapshot fully-lit opaque HDR into colortex7 for gbuffers_water refraction & SSR!
    outOpaqueSnapshot = finalOpaque;
}

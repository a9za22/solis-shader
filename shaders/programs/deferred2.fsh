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

    // 2. Opaque Specular Reflections (Metals, Polished Stone, Ice, Rain Puddles)
    float roughness = clamp(1.0 - smoothness, 0.04, 1.0);
    if (smoothness > 0.35 && handFlag < 0.75) {
        vec3 R = reflect(-V, N);
        bool isMetal = labF0 >= 0.90;
        vec3 F0 = isMetal ? albedo : vec3(clamp(labF0, 0.03, 0.25));
        float NdotV = max(dot(N, V), 0.02);
        vec3 F = fresnelSchlickRoughness(NdotV, F0, roughness);

        // Sky / Environment fallback reflection
        #if defined(DIMENSION_NETHER)
            vec3 envRefl = evaluateNetherSky(R, fogColor, frameTimeCounter);
        #elif defined(DIMENSION_END)
            vec3 envRefl = evaluateEndNebula(R, frameTimeCounter);
        #else
            vec3 sunDir  = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
            vec3 moonDir = safeNormalize(mat3(gbufferModelViewInverse) * moonPosition);
            vec3 envRefl = evaluateOverworldSky(R, sunDir, moonDir, rainStrength, frameTimeCounter, false) * pow2(skyLight);
        #endif

        vec3 reflColor = envRefl;
        #if SSR_ENABLED == 1
            vec3 viewRefl = safeNormalize(mat3(gbufferModelView) * R);
            vec4 ssr = traceScreenSpaceReflection(colortex0, depthtex0, viewPos, viewRefl, gbufferProjection, gbufferProjectionInverse, gl_FragCoord.xy, frameCounter, roughness);
            reflColor = mix(envRefl, ssr.rgb, ssr.a);
        #endif

        float reflWeight = smoothstep(0.35, 0.88, smoothness);
        lit += reflColor * F * reflWeight;
    }

    vec4 finalOpaque = vec4(max(lit, vec3(0.0)), 1.0);
    outColor = finalOpaque;
    // Snapshot fully-lit opaque HDR into colortex7 for gbuffers_water refraction & SSR!
    outOpaqueSnapshot = finalOpaque;
}

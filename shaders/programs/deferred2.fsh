#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/space.glsl"
#include "/lib/materials/block_ids.glsl"
#include "/lib/atmosphere/sky_overworld.glsl"
#include "/lib/atmosphere/nether_env.glsl"
#include "/lib/atmosphere/end_sky.glsl"
#include "/lib/lighting/brdf.glsl"
#define SOLIS_OPAQUE_REFL
#include "/lib/lighting/ssr.glsl"
#undef SOLIS_OPAQUE_REFL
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
    vec3 geoN       = unpackGeoNormal(col2);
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
        if (handFlag < 0.75 && decodeMatId(col4.b) != MAT_PARTICLE) {
            vec3 gi = computeSSGI(colortex0, depthtex0, viewPos, viewNormal, gbufferProjection, gbufferProjectionInverse, gl_FragCoord.xy, frameCounter);
            lit += albedo * gi * (0.85 * (1.0 - (labF0 >= 0.90 ? 0.85 : 0.0)));
        }
    #endif

    // 2. Opaque Specular Reflections (Metals, Armor, Polished Stone, Ice, Rain Puddles, Held Metallic Tools)
    float roughness = clamp(1.0 - smoothness, 0.04, 1.0);
    if (smoothness > 0.28) {
        if (dot(geoN, V) < 0.0) geoN = -geoN;
        vec3 R = reflect(-V, N);
        float rDotGeo = dot(R, geoN);
        if (rDotGeo < 0.03) {
            R = safeNormalize(R + geoN * (0.03 - rDotGeo));
        }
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
            float dayW = smoothstep(-0.08, 0.22, sunDir.y);

            // Drifting cloud-band specular reflection + silvery overcast lift in rain
            // The cloud mask and the rain boost are both weighted by daylight.
            if (R.y > 0.02 && dayW > 0.) {
                vec2 clUV = R.xz / (R.y + 0.32) * 0.14 + vec2(frameTimeCounter * 0.0025, frameTimeCounter * 0.0012);
                float clMask = smoothstep(0.38, 0.78, texture(colortex11, clUV).r) * smoothstep(0.02, 0.22, R.y);
                skyEnv = mix(skyEnv, vec3(0.95, 0.97, 1.02) * (0.95 + 0.35 * dayW), clMask * 0.45 * (1.0 - rainStrength * 0.6) * dayW);
                skyEnv *= mix(1.0, mix(1.05, 1.65, smoothstep(0.0, 0.65, R.y)), rainStrength * dayW);
            }

            vec3 nightIndoorFloor = vec3(0.045, 0.062, 0.098) * mix(0.075,1.0,skyLight) * (0.35 + 0.65 * saturate(R.y * 0.5 + 0.5));
            // Balanced desaturation keeps brushed steel crisp silver-white without blue/green plastic cast
            float envLuma = luminance(skyEnv);
            vec3 roughSky = mix(skyEnv, vec3(envLuma) * vec3(0.97, 0.98, 1.00), saturate(roughness * 0.78 + (isMetal ? 0.34 : 0.08)));
            vec3 metalGround = mix(vec3(0.020, 0.026, 0.036), mix(vec3(0.16, 0.18, 0.16), vec3(0.09, 0.10, 0.10), rainStrength), dayW);
            vec3 groundedSky = mix(metalGround, roughSky, smoothstep(-0.16, 0.10, R.y));
            float sunSpec = pow(saturate(dot(R, sunDir)), mix(28.0, 8.0, roughness)) * dayW * (1.0 - rainStrength * 0.78);
            groundedSky += vec3(1.15, 1.05, 0.92) * sunSpec * 0.55;
            vec3 envRefl = max(groundedSky * (skyLight * (0.22 + 0.78 * skyLight)), nightIndoorFloor);
            // Blocklight specular sheen on glossy armor/metals indoors or at night
            float blockL = col4.r;
            if (blockL > 0.05) {
                envRefl += vec3(1.0, 0.62, 0.28) * (pow4(blockL) * 0.28);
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
            // Trace clean zero-banding SSR on world terrain AND entity armor (excludes first-person hand >= 0.75).
            if (handFlag < 0.75) {
                vec3 viewRefl = safeNormalize(mat3(gbufferModelView) * R);
                vec3 viewGeoNormal = safeNormalize(mat3(gbufferModelView) * geoN);
                vec4 ssr = traceScreenSpaceReflection(colortex0, depthtex0, viewPos, viewRefl, viewGeoNormal, gbufferProjection, gbufferProjectionInverse, gl_FragCoord.xy, frameCounter, roughness);
                // Keep forged iron/armor clearly metallic rather than overly tinted green by nearby grass
                vec3 ssrCol = isMetal ? mix(ssr.rgb, vec3(luminance(ssr.rgb)) * mix(vec3(1.0), albedo, 0.45), 0.38) : ssr.rgb;
                float ssrBlend = (handFlag > 0.25) ? (ssr.a * 0.45) : (ssr.a * 0.68);
                reflColor = mix(envRefl, ssrCol, ssrBlend);
            }
        #endif

        float reflWeight = smoothstep(0.28, 0.82, smoothness) * (isMetal ? 0.78 : 1.0);
        lit += reflColor * F * reflWeight;
    }

    vec4 finalOpaque = vec4(max(lit, vec3(0.0)), 1.0);
    outColor = finalOpaque;
    // Snapshot fully-lit opaque HDR into colortex7 for gbuffers_water refraction & SSR!
    outOpaqueSnapshot = finalOpaque;
}

#ifndef SOLIS_BRDF_GLSL
#define SOLIS_BRDF_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/materials/block_ids.glsl"

// GGX / Trowbridge-Reitz Normal Distribution Function
float distributionGGX(float NdotH, float alpha) {
    float a2 = alpha * alpha;
    float d = (NdotH * NdotH) * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-6);
}

// Smith-GGX Correlated Visibility Term (Heitz)
float visibilitySmithGGX(float NdotV, float NdotL, float alpha) {
    float a2 = alpha * alpha;
    float ggxV = NdotL * sqrt(NdotV * NdotV * (1.0 - a2) + a2);
    float ggxL = NdotV * sqrt(NdotL * NdotL * (1.0 - a2) + a2);
    return 0.5 / max(ggxV + ggxL, 1e-5);
}

vec3 fresnelSchlick(float cosTheta, vec3 F0) {
    return F0 + (1.0 - F0) * pow5(saturate(1.0 - cosTheta));
}

vec3 fresnelSchlickRoughness(float cosTheta, vec3 F0, float roughness) {
    return F0 + (max(vec3(1.0 - roughness), F0) - F0) * pow5(saturate(1.0 - cosTheta));
}

// Direct Sunlight / Moonlight Cook-Torrance BRDF + Foliage/Snow Subsurface Scattering
vec3 evaluateDirectLighting(
    vec3 albedo,
    vec3 N,
    vec3 V,
    vec3 L,
    vec3 lightRadiance,
    vec3 shadowTint,
    float smoothness,
    float labF0,
    float porosityOrSSS,
    int matId
) {
    float perceptualRoughness = clamp(1.0 - smoothness, 0.045, 1.0);
    float alpha = perceptualRoughness * perceptualRoughness;

    bool isMetal = labF0 >= 0.90;
    vec3 F0 = isMetal ? albedo : vec3(clamp(labF0, 0.02, 0.25));

    float NdotV = max(dot(N, V), 1e-4);
    float NdotL = max(dot(N, L), 0.0);
    vec3 H = safeNormalize(V + L);
    float NdotH = saturate(dot(N, H));
    float VdotH = saturate(dot(V, H));

    vec3 direct = vec3(0.0);

    if (NdotL > 0.0) {
        float D = distributionGGX(NdotH, alpha);
        float G = visibilitySmithGGX(NdotV, NdotL, alpha);
        vec3  F = fresnelSchlick(VdotH, F0);

        vec3 specular = (D * G) * F;
        vec3 kD = isMetal ? vec3(0.0) : (vec3(1.0) - F);
        vec3 diffuse = kD * albedo * INV_PI;

        direct = (diffuse + specular) * lightRadiance * shadowTint * NdotL;
    }

    // Vibrant Subsurface Scattering for leaves, grass, crops, ice, and snow
    #if FOLIAGE_SSS == 1
        float sssWeight = 0.0;
        if (porosityOrSSS > 0.255) {
            sssWeight = saturate((porosityOrSSS - 0.255) / 0.745);
        }
        if (isFoliageMat(matId)) {
            sssWeight = max(sssWeight, 0.75);
        } else if (matId == MAT_SNOW_SAND) {
            sssWeight = max(sssWeight, 0.35);
        }

        if (sssWeight > 0.01) {
            // Backlit transmission + soft wrapped diffuse
            float backLight = pow(saturate(dot(V, -L)), 3.0) * 0.75 + 0.25;
            float wrap = saturate((dot(N, L) + 0.55) / 1.55);
            vec3 sssTint = isFoliageMat(matId) ? (albedo * vec3(1.18, 1.25, 0.75)) : (albedo * vec3(0.92, 0.97, 1.05));
            direct += sssTint * lightRadiance * shadowTint * (sssWeight * (0.42 * backLight + 0.22 * wrap)) * INV_PI;
        }
    #endif

    return direct;
}

// Physically-curved blocklight contribution with optional per-block temperature
vec3 evaluateBlockLight(float blockLight, vec3 albedo, int matId, float emissionStrength) {
    // The vanilla lightmap stores the strongest level, not the colour or
    // distance to a lamp. Let the warm core fall into a neutral penumbra.
    float level = saturate(blockLight);
    float l2 = level * level;
    float l4 = l2 * l2;
    float bl = l2 * (0.09 + 0.78 * l2) + l4 * (0.86 * level + 5.9 * l4);
    vec3 tint = mix(vec3(1.0,0.64,0.40),vec3(1.0,0.54,0.265),smoothstep(0.07,0.78,level));
    #if BLOCKLIGHT_TEMP_ENABLED == 1
        if (isEmissiveMat(matId)) tint = getEmissiveTint(matId);
    #endif
    // Keep the source's own texture readable under bloom.
    vec3 lit = albedo * tint * bl * (1.0 - 0.72 * saturate(emissionStrength));

    // Self-emissive surface glow (feeds physical Bloom cleanly)
    if (emissionStrength > 0.01) {
        vec3 emColor = isEmissiveMat(matId) ? mix(albedo, getEmissiveTint(matId), 0.45) : albedo;
        float emScale = (matId == MAT_EMIT_LAVA) ? (3.6 * float(NETHER_LAVA_GLOW)) : 2.8;
        float flame = smoothstep(0.14, 0.66, max3(albedo));
        if (matId == MAT_EMIT_FIRE || matId == MAT_EMIT_SOUL) {
            // Boost the luminous portion of a flame without turning the handle white.
            emScale *= 0.38 + 16.5 * flame;
        } else if (matId == MAT_EMIT_AQUA) {
            emScale *= 0.85 + 1.48 * flame;
        }
        lit += emColor * (emissionStrength * emScale);
    }

    return lit;
}

// Dynamic handheld point light around player
vec3 evaluateHandheldLight(vec3 feetPos, vec3 N, vec3 albedo, int lightVal1, int lightVal2) {
    #if HANDHELD_LIGHT == 0
        return vec3(0.0);
    #else
        float power = float(max(lightVal1, lightVal2)) / 15.0;
        if (power <= 0.01) return vec3(0.0);

        float dist = length(feetPos);
        float range = 14.0 * power;
        if (dist >= range) return vec3(0.0);

        float atten = pow2(saturate(1.0 - dist / range)) / (1.0 + 0.14 * dist * dist);
        vec3 L = safeNormalize(-feetPos);
        float ndotl = saturate(dot(N, L) * 0.75 + 0.25);
        vec3 handTint = vec3(1.00, 0.62, 0.26);
        return albedo * handTint * (atten * ndotl * power * 2.4);
    #endif
}

#endif

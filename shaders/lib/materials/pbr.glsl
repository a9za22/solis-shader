#ifndef SOLIS_PBR_GLSL
#define SOLIS_PBR_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/materials/block_ids.glsl"

struct PBRMaterial {
    vec3  tangentNormal;
    float smoothness;   // [0..1] Perceptual smoothness (roughness = (1 - smoothness)^2)
    float f0;           // [0..1] < 0.9 dielectric F0, >= 0.9 metallic flag (LabPBR 230/255)
    float porosityOrSSS;// [0..1] LabPBR blue channel: 0..0.25 porosity, 0.25..1.0 SSS
    float emission;     // [0..1] Normalized emission strength
    float ao;           // Normal map ambient occlusion [0..1]
};

// Detect if an external LabPBR 1.3 normal/specular resource pack is active on this texture
bool hasExternalLabPBR(vec4 normalSample, vec4 specSample) {
    bool hasNorm = (dot(normalSample.xy, normalSample.xy) > 0.001) && (abs(normalSample.x - 0.5) + abs(normalSample.y - 0.5) > 0.02);
    bool hasSpec = ((specSample.r + specSample.g + specSample.b) > 0.01 &&
                    !(abs(specSample.r - 1.0) < 0.01 && abs(specSample.g - 1.0) < 0.01 && abs(specSample.b - 1.0) < 0.01)) ||
                   (specSample.a > 0.004 && specSample.a < 0.996);
    return hasNorm || hasSpec;
}

// Synthesize subtle Sobel micro-normal from vanilla albedo texture luminance
vec3 computeAutoMicroNormal(sampler2D texSampler, vec2 uv, vec2 atlasSize, float strength, vec2 dx, vec2 dy, vec4 bounds, vec4 center, float bevel, int surfaceId, inout float ao) {
    if (strength <= 0.001) return vec3(0.0, 0.0, 1.0);
    vec2 texel = 1.0 / max(atlasSize, vec2(256.0));
    vec4 tL = textureGrad(texSampler, clamp(uv + vec2(-texel.x, 0.0), bounds.xy, bounds.zw), dx, dy);
    vec4 tR = textureGrad(texSampler, clamp(uv + vec2( texel.x, 0.0), bounds.xy, bounds.zw), dx, dy);
    vec4 tD = textureGrad(texSampler, clamp(uv + vec2(0.0, -texel.y), bounds.xy, bounds.zw), dx, dy);
    vec4 tU = textureGrad(texSampler, clamp(uv + vec2(0.0,  texel.y), bounds.xy, bounds.zw), dx, dy);

    float lL = luminance(tL.rgb), lR = luminance(tR.rgb);
    float lD = luminance(tD.rgb), lU = luminance(tU.rgb);
    vec2 grad = vec2(lL - lR, lD - lU) * (strength * 2.2);
    #if BLOCK_RELIEF > 0
        // Shape only a narrow strip *inside* each texel. Untinted differences
        // keep biome colours from adding slopes. Reuse the four normal taps.
        if (bevel > 0.0 && min(min(tL.a,tR.a),min(tD.a,tU.a)) >= 0.999) {
            vec2 p = fract(uv * atlasSize) - 0.5;
            vec2 edge = smoothstep(vec2(0.13), vec2(0.49), abs(p));
            vec2 neighbour = mix(vec2(lL, lD), vec2(lR, lU), step(vec2(0.0), p));
            vec2 dh = clamp(luminance(center.rgb) - neighbour, vec2(-0.18), vec2(0.18));
            float gain = bevel * min(strength * 2.5, 1.0);
            // Glossy blocks retain the flat interiors and high specular
            // response. Roll the normal only at the lip of a complete tile.
            if (surfaceId == MAT_POLISHED || surfaceId == MAT_METAL) {
                vec2 span = (bounds.zw-bounds.xy)*atlasSize + 1.;
                vec2 pos = (uv-.5*(bounds.xy+bounds.zw))*atlasSize;
                float weight = bevel * min(1., float(AUTO_NORMAL_STRENGTH)*2.5);
                if (min(span.x,span.y) >= 15.5 && abs(span.x-span.y) < .1) {
                    vec2 rim = 1.-smoothstep(vec2(.02),vec2(.60),.5*span-abs(pos));
                    grad += sign(pos)*rim*weight*(surfaceId == MAT_METAL ? .105 : .080);
                    ao *= 1. - .035*weight*max(rim.x,rim.y);
                }
                gain = weight * (surfaceId == MAT_METAL ? .34 : .58);
            }
            if (surfaceId == MAT_SNOW_SAND) gain *= 1.30;
            grad += sign(p) * edge * dh * (1.45 * gain);
            ao *= 1.0 - min(0.12, dot(edge, max(-dh, vec2(0.0))) * (0.49 * gain));
        }
    #endif
    grad = clamp(grad, vec2(-0.55), vec2(0.55));
    return safeNormalize(vec3(grad.x, grad.y, 1.0));
}

// Dual-Track PBR decoder: uses LabPBR 1.3 when present, otherwise smart Auto-PBR from block class
PBRMaterial decodeMaterial(
    sampler2D albedoTex,
    vec2 uv,
    vec3 albedoLinear,
    vec4 normalSample,
    vec4 specSample,
    int matId,
    vec2 atlasSize,
    float viewDist,
    vec2 dx, vec2 dy, vec4 bounds, vec4 center
) {
    PBRMaterial mat;
    mat.tangentNormal = vec3(0.0, 0.0, 1.0);
    mat.smoothness    = 0.08;
    mat.f0            = 0.04;
    mat.porosityOrSSS = 0.15;
    mat.emission      = 0.0;
    mat.ao            = 1.0;

    bool useLabPBR = false;
    #if LABPBR_ENABLED == 1
        useLabPBR = hasExternalLabPBR(normalSample, specSample);
    #endif

    if (useLabPBR) {
        // LabPBR 1.3 decoding
        vec2 nXY = normalSample.xy * 2.0 - 1.0;
        float nZ = sqrt(max(1.0 - dot(nXY, nXY), 0.0));
        mat.tangentNormal = safeNormalize(vec3(nXY, nZ));
        mat.ao            = saturate(normalSample.z);
        mat.smoothness    = saturate(specSample.r);
        mat.f0            = saturate(specSample.g);
        mat.porosityOrSSS = saturate(specSample.b);
        mat.emission      = (specSample.a > 0.004 && specSample.a < 0.999) ? specSample.a : 0.0;
    } else {
        #if AUTO_PBR == 1
            float luma = luminance(albedoLinear);
            // Distance-cull 4-tap micro-normal beyond 26 blocks (0 visual loss, saves 4 texture reads/pixel!)
            float bumpMul = (viewDist < 26.0) ? (float(AUTO_NORMAL_STRENGTH) * (1.0 - smoothstep(18.0, 26.0, viewDist))) : 0.0;
            if (isFoliageMat(matId)) {
                bumpMul *= 0.35;
                mat.smoothness    = 0.22 + 0.12 * luma;
                mat.f0            = 0.03;
                mat.porosityOrSSS = 0.78; // Strong subsurface scattering
            } else if (matId == MAT_SNOW_SAND) {
                bumpMul *= 0.45;
                mat.smoothness    = 0.28 + 0.18 * luma;
                mat.f0            = 0.035;
                mat.porosityOrSSS = 0.55; // Crisp snow translucency
            } else if (matId == MAT_METAL) {
                bumpMul *= 0.12;
                mat.smoothness    = 0.74 + 0.18 * luma;
                mat.f0            = 0.92; // LabPBR metallic flag
                mat.porosityOrSSS = 0.0;
            } else if (matId == MAT_POLISHED || matId == MAT_ICE) {
                bumpMul *= 0.25;
                mat.smoothness    = (matId == MAT_ICE) ? 0.88 : (0.58 + 0.20 * luma);
                mat.f0            = 0.06;
                mat.porosityOrSSS = (matId == MAT_ICE) ? 0.62 : 0.02;
            } else if (matId == MAT_GLASS) {
                bumpMul = 0.0;
                mat.smoothness    = 0.94;
                mat.f0            = 0.05;
                mat.porosityOrSSS = 0.0;
            } else {
                mat.smoothness    = clamp(0.08 + luma * 0.22, 0.06, 0.38);
                mat.f0            = 0.04;
                mat.porosityOrSSS = 0.18;
            }
            float bevel = 0.0;
            #if BLOCK_RELIEF > 0
                // Block entities supply a zero alpha sentinel. Require a valid tile.
                bool reliefMaterial = matId == MAT_DEFAULT || matId == MAT_POLISHED ||
                                      matId == MAT_METAL || matId == MAT_SNOW_SAND;
                if (reliefMaterial && center.a >= 0.999 && bounds.z - bounds.x < 0.999) {
                    float footprint = max(length(dx * atlasSize), length(dy * atlasSize));
                    bevel = float(BLOCK_RELIEF) * (1.0 - smoothstep(0.20, 0.90, footprint))
                          * (1.0 - smoothstep(5.0, 13.0, viewDist));
                }
            #endif
            mat.tangentNormal = computeAutoMicroNormal(albedoTex, uv, atlasSize, bumpMul, dx, dy, bounds, center, bevel, matId, mat.ao);
        #endif
    }

    // Ensure emissive blocks glow reliably even without LabPBR emission maps
    if (isEmissiveMat(matId) && mat.emission < 0.05) {
        float luma = luminance(albedoLinear);
        if (matId == MAT_EMIT_LAVA) {
            mat.emission = clamp(0.65 + luma * 0.35, 0.65, 1.0);
        } else if (matId == MAT_EMIT_REDSTONE) {
            mat.emission = smoothstep(0.10, 0.45, albedoLinear.r) * 0.85;
        } else {
            mat.emission = smoothstep(0.18, 0.65, luma) * 0.95;
        }
    }

    return mat;
}

#endif

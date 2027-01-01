#ifndef SOLIS_PBR_GLSL
#define SOLIS_PBR_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/materials/block_ids.glsl"

struct PBRMaterial {
    float microOcclusion; // recessed lip shadow, Auto-PBR terrain only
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

float gemChroma(vec3 rgb) {
    return max(max(rgb.r,rgb.g),rgb.b)-min(min(rgb.r,rgb.g),rgb.b);
}

// Synthesize subtle Sobel micro-normal from vanilla albedo texture luminance
vec3 computeAutoMicroNormal(sampler2D texSampler, vec2 uv, vec2 atlasSize, float strength, vec2 dx, vec2 dy, vec4 bounds, vec4 center, float bevel, int surfaceId, inout float ao, inout float microOcclusion) {
    if (strength <= 0.001) return vec3(0.0, 0.0, 1.0);
    vec2 texel = 1.0 / max(atlasSize, vec2(256.0));
    vec4 tL = textureGrad(texSampler, clamp(uv + vec2(-texel.x, 0.0), bounds.xy, bounds.zw), dx, dy);
    vec4 tR = textureGrad(texSampler, clamp(uv + vec2( texel.x, 0.0), bounds.xy, bounds.zw), dx, dy);
    vec4 tD = textureGrad(texSampler, clamp(uv + vec2(0.0, -texel.y), bounds.xy, bounds.zw), dx, dy);
    vec4 tU = textureGrad(texSampler, clamp(uv + vec2(0.0,  texel.y), bounds.xy, bounds.zw), dx, dy);

    #if BLOCK_RELIEF > 0
        // Cutouts and the edges of leaf clusters often neighbour transparent
        // atlas texels. Extend the last visible pigment, never a black fringe.
        if (bevel > 0.0 && min(min(tL.a,tR.a),min(tD.a,tU.a)) < .999) {
            if (tL.a < .999) tL = center;
            if (tR.a < .999) tR = center;
            if (tD.a < .999) tD = center;
            if (tU.a < .999) tU = center;
        }
    #endif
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
            if (isFoliageMat(surfaceId)) {
                // A very shallow midrib. The billboard still waves as before.
                vec2 thread = p*(1.-4.*p*p);
                grad += gain * thread * vec2(.20,.075);
                gain *= .62;
            }
            // Preserve self-emission, ice reflections and luminous centres.
            if (isEmissiveMat(surfaceId) || surfaceId == MAT_PORTAL || surfaceId == MAT_ICE) {
                gain *= surfaceId == MAT_EMIT_LAVA ? .20 : .46;
                grad += p*(1.-4.*p*p)*gain*.12;
            }
            if (isReliefSurface(surfaceId)) {
                // Signed curvature from the four original taps. Grain follows
                // local contrast, so end grain and rotated faces stay aligned.
                vec2 groove = 0.5*vec2(lL+lR,lD+lU) - luminance(center.rgb);
                vec2 relief = smoothstep(vec2(.025),vec2(.145),abs(groove));
                float concave = smoothstep(.025,.16,max(groove.x,groove.y));
                float weight = min(gain,1.0);
                float cavity = 0.0;
                if (surfaceId == SURFACE_PLANKS || surfaceId == SURFACE_BARK) {
                    bool bark = surfaceId == SURFACE_BARK;
                    vec2 grain = relief + .35*abs(vec2(lL-lR,lD-lU));
                    grad += sign(p)*edge*dh*grain*(weight*(bark ? 1.52 : 1.12));
                    gain *= bark ? 1.50 : 1.23;
                    cavity = concave * (bark ? .070 : .053);
                } else if (surfaceId == SURFACE_MASONRY || surfaceId == SURFACE_JOINERY) {
                    // Mortar channels and inset panel joints. An asymmetric
                    // shoulder on the raised side leaves flat centres intact.
                    if (surfaceId == SURFACE_MASONRY) {
                        // Light mortar is often less saturated than fired clay.
                        // Recover its recessed profile even on bright grout.
                        vec2 mortar = mix(vec2(gemChroma(tL.rgb),gemChroma(tD.rgb)),
                                          vec2(gemChroma(tR.rgb),gemChroma(tU.rgb)),step(vec2(0.),p));
                        vec2 pigment = clamp(gemChroma(center.rgb)-mortar,vec2(-.28),vec2(.28));
                        dh = clamp(dh + pigment*.82,vec2(-.18),vec2(.18));
                    }
                    vec2 lip = smoothstep(vec2(.025),vec2(.12),dh);
                    vec2 shoulder = smoothstep(vec2(.055),vec2(.42),abs(p));
                    grad += sign(p)*shoulder*lip*(surfaceId == SURFACE_MASONRY ? .185 : .138)*weight;
                    cavity = concave*(surfaceId == SURFACE_MASONRY ? .095 : .065);
                } else if (surfaceId == SURFACE_RUBBLE) {
                    vec2 facet = vec2(lL-lR,lD-lU) * (.26+.34*relief);
                    grad += weight*clamp(facet,vec2(-.095),vec2(.095));
                    gain *= 1.18;
                    cavity = .060*concave;
                } else if (surfaceId == SURFACE_WOOL) {
                    // A broad thread with zero slope at the texel boundary.
                    vec2 thread = p * (1.-4.*p*p);
                    bool warp = mod(dot(floor(uv*atlasSize),vec2(1.)),2.)<.5;
                    grad += weight * thread * (warp ? vec2(.51,.17) : vec2(.17,.51));
                    gain *= 1.07;
                    cavity = .022*concave;
                } else if (surfaceId == SURFACE_INLAY) {
                    // Saturated mineral flecks stand slightly proud of stone.
                    // Neutral ores retain the original luminance relief.
                    float c = gemChroma(center.rgb);
                    vec2 around = mix(vec2(gemChroma(tL.rgb),gemChroma(tD.rgb)),
                                      vec2(gemChroma(tR.rgb),gemChroma(tU.rgb)),step(vec2(0.),p));
                    vec2 vein = clamp(c-around,vec2(-.38),vec2(.38));
                    grad += weight*sign(p)*edge*vein*.62;
                    gain *= 1.24;
                    cavity = .042*concave;
                } else {
                    // Added surface families use the same four albedo taps.
                    // All dimensions are in material texels, not screen space.
                    vec2 ridge = p*(1.-4.*p*p);
                    if (surfaceId == SURFACE_EARTH || surfaceId == SURFACE_FINE) {
                        bool compact = surfaceId == SURFACE_EARTH;
                        vec2 grain = vec2(lL-lR,lD-lU);
                        grad += weight*(ridge*(compact ? .17 : .083) + clamp(grain*relief,vec2(-.14),vec2(.14))*(compact ? .48 : .27));
                        gain *= compact ? 1.08 : .64;
                        cavity = concave*(compact ? .052 : .023);
                    } else if (surfaceId == SURFACE_BOTANICAL) {
                        grad += weight*ridge*vec2(.19,.075);
                        gain *= .46;
                        cavity = concave*.017;
                    } else if (surfaceId == SURFACE_CRYSTAL || surfaceId == SURFACE_GEL) {
                        float facet = surfaceId == SURFACE_CRYSTAL ? .135 : .045;
                        grad += weight*ridge*facet;
                        grad += weight*facet*sign(p)*edge*smoothstep(vec2(.035),vec2(.165),dh);
                        gain *= surfaceId == SURFACE_CRYSTAL ? .89 : .36;
                        cavity = concave*.028;
                    } else {
                        // Cast edges, ceramic lips and the rims of moving parts.
                        // Only a complete tile gets a perimeter. Partial UVs on
                        // stairs, rails and redstone components keep their seams.
                        bool hard = surfaceId == SURFACE_MECHANISM || surfaceId == SURFACE_PATINA;
                        vec2 span = (bounds.zw-bounds.xy)*atlasSize + 1.;
                        if (min(span.x,span.y) >= 15.5 && abs(span.x-span.y) < .1) {
                            vec2 pos = (uv-.5*(bounds.xy+bounds.zw))*atlasSize;
                            vec2 rim = 1.-smoothstep(vec2(.04),vec2(.66),.5*span-abs(pos));
                            grad += weight*sign(pos)*rim*(hard ? .111 : .069);
                            ao *= 1.-weight*.022*max(rim.x,rim.y);
                        }
                        grad += weight*ridge*(hard ? .048 : .063);
                        gain *= hard ? .90 : .63;
                        cavity = concave*(hard ? .059 : .038);
                    }
                }
                // Sub-texel cavity shadows roll off before minification.
                // A small rounded lip catches light without raising the
                // whole block's contrast or changing any LabPBR input.
                vec2 stepEdge = edge*dh;
                float heightEdge = max(stepEdge.x,stepEdge.y);
                float trough = max(-stepEdge.x,-stepEdge.y);
                float accent = .024*smoothstep(.015,.15,heightEdge);
                float recess = .053*smoothstep(.01,.16,trough) + .50*cavity;
                microOcclusion = 1. + (accent-recess)*weight;
                ao *= 1.0 - cavity*weight;
            }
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
    mat.microOcclusion = 1.0;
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
                // A valid tile and an opaque texel are required. Models with
                // a separate texture use a face-local profile in gbuffers_block.
                if (center.a >= .999 && bounds.z - bounds.x < .999) {
                    float footprint = max(length(dx * atlasSize), length(dy * atlasSize));
                    bevel = float(BLOCK_RELIEF) * (1.0 - smoothstep(0.20, 0.90, footprint))
                          * (1.0 - smoothstep(5.0, 13.0, viewDist));
                }
            #endif
            mat.tangentNormal = computeAutoMicroNormal(albedoTex, uv, atlasSize, bumpMul, dx, dy, bounds, center, bevel, matId, mat.ao, mat.microOcclusion);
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

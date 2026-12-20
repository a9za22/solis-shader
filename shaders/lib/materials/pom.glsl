#ifndef SOLIS_POM_GLSL
#define SOLIS_POM_GLSL

#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"

// Parallax Occlusion Mapping (LabPBR 1.3 height stored in normals.a)
vec2 applyLabPBRParallax(
    sampler2D normalSampler,
    vec2 texCoord,
    vec2 midTexCoord,
    vec2 tileHalfSize,
    vec3 viewDirTS,
    float viewDist,
    out float pomShadow
) {
    pomShadow = 1.0;

    #if POM_ENABLED == 0 || LABPBR_ENABLED == 0
        return texCoord;
    #else
        if (viewDist > 36.0) return texCoord;
        vec4 baseN = texture(normalSampler, texCoord);
        // If height channel is flat 1.0 or 0.0 everywhere, skip raymarch
        if (baseN.a >= 0.995 || baseN.a <= 0.005) return texCoord;

        float fade = 1.0 - smoothstep(20.0, 36.0, viewDist);
        float pomDepth = 0.06 * fade;

        int steps = POM_SAMPLES;
        float layerDepth = 1.0 / float(steps);
        float currentLayerDepth = 0.0;

        vec2 p = (viewDirTS.xy / max(abs(viewDirTS.z), 0.25)) * pomDepth;
        vec2 deltaUV = p / float(steps);

        vec2 tileMin = midTexCoord - tileHalfSize;
        vec2 tileSize = max(tileHalfSize * 2.0, vec2(1e-5));

        vec2 currUV = texCoord;
        float currHeight = baseN.a;

        for (int i = 0; i < 64; i++) {
            if (i >= steps) break;
            if (currentLayerDepth >= (1.0 - currHeight)) break;

            currUV -= deltaUV;
            // Tile cleanly within single Minecraft atlas sprite
            vec2 localUV = fract((currUV - tileMin) / tileSize);
            vec2 wrappedUV = tileMin + localUV * tileSize;

            currHeight = textureGrad(normalSampler, wrappedUV, dFdx(texCoord), dFdy(texCoord)).a;
            currentLayerDepth += layerDepth;
        }

        // Linear interpolation with previous step for smooth silhouettes
        vec2 prevUV = currUV + deltaUV;
        vec2 prevWrapped = tileMin + fract((prevUV - tileMin) / tileSize) * tileSize;
        vec2 currWrapped = tileMin + fract((currUV - tileMin) / tileSize) * tileSize;

        float afterDepth  = (1.0 - currHeight) - currentLayerDepth;
        float prevHeight  = textureGrad(normalSampler, prevWrapped, dFdx(texCoord), dFdy(texCoord)).a;
        float beforeDepth = (1.0 - prevHeight) - (currentLayerDepth - layerDepth);
        float weight = saturate(afterDepth / min(afterDepth - beforeDepth, -1e-4));

        vec2 finalUV = mix(currWrapped, prevWrapped, weight);
        pomShadow = saturate(1.0 - currentLayerDepth * 0.45);
        return finalUV;
    #endif
}

#endif

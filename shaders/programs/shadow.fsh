#include "/lib/settings.glsl"
#include "/lib/materials/block_ids.glsl"

uniform sampler2D gtexture;
uniform float alphaTestRef;

in vec2 vTexCoord;
in vec4 vColor;
flat in int vMatId;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outShadowColor0;

void main() {
    vec4 albedo = texture(gtexture, vTexCoord) * vColor;

    // Water casts clean translucent caustics-ready color tint into shadowcolor0
    if (vMatId == MAT_WATER) {
        outShadowColor0 = vec4(0.55, 0.85, 0.96, 0.50);
        return;
    }

    float cutoff = max(alphaTestRef, 0.1);
    if (albedo.a < cutoff) discard;

    outShadowColor0 = vec4(albedo.rgb, albedo.a);
}

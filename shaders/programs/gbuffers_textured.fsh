#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"

#include "/lib/lighting/sprite.glsl"

uniform sampler2D gtexture;
uniform float alphaTestRef;
uniform float sunAngle;
uniform float rainStrength;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    vec4 col = texture(gtexture, vTexCoord) * vColor;
    if (col.a < max(alphaTestRef, OVERLAY_GUARD == 1 ? 0.001 : 0.01)) discard;

    vec3 albedo = srgbToLinear(col.rgb);

    // Forward lighting for particles (runs in translucent stage after deferred)
    vec3 lit = solisSpriteLighting(albedo,vLmCoord,sunAngle,rainStrength);
    outColor = vec4(lit, col.a);
}

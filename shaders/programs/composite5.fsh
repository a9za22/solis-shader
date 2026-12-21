#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/post/bloom.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex8;
uniform float viewWidth;
uniform float viewHeight;

in vec2 vTexCoord;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    vec3 scene = textureLod(colortex0, vTexCoord, 0.0).rgb;

    #if BLOOM_ENABLED == 1
        vec2 texel = 1.0 / vec2(viewWidth, viewHeight);
        vec3 wideHalo  = kawaseBlur4(colortex8, vTexCoord, texel, 15.0);
        vec3 tightGlow = kawaseBlur4(colortex8, vTexCoord, texel, 4.5);
        vec3 bloom = (tightGlow * 0.55 + wideHalo * 0.45) * (0.065 * float(BLOOM_STRENGTH));
        scene += bloom;
    #endif

    outColor = vec4(max(scene, vec3(0.0)), 1.0);
}

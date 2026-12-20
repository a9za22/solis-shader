#include "/lib/settings.glsl"
#include "/lib/post/bloom.glsl"

uniform sampler2D colortex0;
uniform float viewWidth;
uniform float viewHeight;

in vec2 vTexCoord;

/* RENDERTARGETS: 8 */
layout(location = 0) out vec4 outBloom;

void main() {
    #if BLOOM_ENABLED == 0
        outBloom = vec4(0.0);
    #else
        vec2 texel = 1.0 / vec2(viewWidth, viewHeight);
        vec3 pre = extractBloomPrefilter(colortex0, vTexCoord, texel);
        outBloom = vec4(pre, 1.0);
    #endif
}

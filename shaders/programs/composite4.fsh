#include "/lib/settings.glsl"
#include "/lib/post/bloom.glsl"

uniform sampler2D colortex8;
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
        outBloom = vec4(softHalo(colortex8, vTexCoord, vec2(texel.x, 0.0)), 1.0);
    #endif
}

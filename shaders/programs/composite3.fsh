#include "/lib/settings.glsl"
#include "/lib/post/bloom.glsl"

uniform sampler2D colortex5;
uniform float viewWidth;
uniform float viewHeight;

in vec2 vTexCoord;

/* RENDERTARGETS: 8,5 */
layout(location = 0) out vec4 outBloom;

layout(location = 1) out vec4 outHistory;

void main() {
    // The prefilter already reads this resolve. Preserve the exact centre
    // texel on the other side of buffer 5, even if bloom is disabled.
    outHistory = texelFetch(colortex5,ivec2(gl_FragCoord.xy),0);
    #if BLOOM_ENABLED == 0
        outBloom = vec4(0.0);
    #else
        vec2 texel = 1.0 / vec2(viewWidth, viewHeight);
        vec3 pre = extractBloomPrefilter(colortex5, vTexCoord, texel);
        outBloom = vec4(pre, 1.0);
    #endif
}

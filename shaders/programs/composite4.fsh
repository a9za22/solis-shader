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
        // Hardware-bilinear 4-tap Dual-Kawase blur (2.25x faster than 9-tap, identical smooth glow!)
        vec3 b1 = kawaseBlur4(colortex8, vTexCoord, texel, 3.0);
        vec3 b2 = kawaseBlur4(colortex8, vTexCoord, texel, 8.0);
        outBloom = vec4(b1 * 0.55 + b2 * 0.45, 1.0);
    #endif
}

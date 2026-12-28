#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/post/bloom.glsl"

uniform sampler2D colortex5;
uniform sampler2D colortex8;
uniform float viewWidth;
uniform float viewHeight;

in vec2 vTexCoord;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

uniform ivec2 eyeBrightnessSmooth;
uniform vec3 sunPosition;
uniform mat4 gbufferModelViewInverse;

void main() {
    vec3 scene = textureLod(colortex5, vTexCoord, 0.0).rgb;

    #if BLOOM_ENABLED == 1
        vec2 texel = 1.0 / vec2(viewWidth, viewHeight);
        vec3 halo = softHalo(colortex8, vTexCoord, vec2(0.0, texel.y)) * float(BLOOM_STRENGTH);
        vec3 bloom = halo * 0.065;
        #if defined(DIMENSION_OVERWORLD) && SOLIS_RADIANCE > 0
            // At low sky access, keep light from large sources bounded.
            // The response is bounded even for a large lava field.
            float indoor = 1.0 - smoothstep(0.04,0.78,float(eyeBrightnessSmooth.y)/240.0);
            float daylight = (mat3(gbufferModelViewInverse) * sunPosition).y / max(length(sunPosition),1.0e-5);
            float moonlit = (1.0-smoothstep(-0.28,0.06,daylight))*(1.0-indoor);
            vec3 glow = 0.205 * halo;
            bloom += (moonlit*glow)/(1.0+2.0*glow);
            vec3 local = 0.112 * halo;
            bloom += local * indoor / (1.0 + local * 2.4);
        #endif
        scene += bloom;
    #endif

    outColor = vec4(max(scene, vec3(0.0)), 1.0);
}

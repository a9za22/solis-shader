#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/space.glsl"
#include "/lib/atmosphere/clouds.glsl"

uniform sampler2D depthtex0;
uniform sampler2D noisetex;
uniform sampler3D colortex9;  // Pre-baked 128^3 3D Perlin-Worley cloud shape volume
uniform sampler3D colortex10; // Pre-baked 32^3 3D Worley cloud detail volume
uniform sampler2D colortex11; // Pre-baked 512^2 Weather/Type/Cirrus/Caustics LUT

uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float rainStrength;
uniform float frameTimeCounter;
uniform int frameCounter;
uniform int isEyeInWater;

in vec2 vTexCoord;

#include "/programs/cloud_ray.glsl"
/* RENDERTARGETS: 7 */
layout(location = 0) out vec4 outBatch;
// Water has consumed the opaque snapshot. Reuse its RGBA16F buffer pair
// for the packed cloud samples, so both transient pairs end on their initial side.
// No frame history depends on either the cloud batch or the bloom scratch.
void main() {
#if CLOUD_BATCH == 1 && VOLUMETRIC_CLOUDS > 0
    if (isEyeInWater == 1 || frameCounter <= 4) discard;
    ivec2 dim = textureSize(depthtex0, 0);
    int phase = ((frameCounter & 3) ^ ((frameCounter >> 2) & 1));
    ivec2 src = ivec2(gl_FragCoord.xy) * 2 + ivec2(phase & 1, (phase >> 1) & 1);
    if (any(greaterThanEqual(src, dim))) discard;
    float depth = texelFetch(depthtex0, src, 0).r;
    if (depth < 0.99999 && (cameraPosition.y < 480.0 || depth < 0.565)) discard;
    vec2 pixel = vec2(src) + 0.5;
    outBatch = solisCloudRay(pixel / vec2(dim), pixel, depth);
#else
    discard;
#endif
}

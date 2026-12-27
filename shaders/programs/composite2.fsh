#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/post/taa.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex4;
uniform sampler2D colortex5; // TAA persistent history buffer
uniform sampler2D depthtex0;

uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;
uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
uniform float viewWidth;
uniform float viewHeight;
uniform int frameCounter;

in vec2 vTexCoord;

/* RENDERTARGETS: 5 */
// Bloom reads the just-resolved RGBA16F history. Avoid a duplicate full-resolution HDR write.
layout(location = 0) out vec4 outHistory;

void main() {
    float entityHandFlag = texture(colortex4, vTexCoord).a;
    vec3 resolved = computeTAA(
        colortex0, colortex5, depthtex0,
        vTexCoord, vec2(viewWidth, viewHeight),
        gbufferProjectionInverse, gbufferModelViewInverse,
        gbufferPreviousModelView, gbufferPreviousProjection,
        cameraPosition, previousCameraPosition,
        entityHandFlag,
        frameCounter
    );

    vec4 outVal = vec4(max(resolved, vec3(0.0)), 1.0);
    outHistory = outVal;
}

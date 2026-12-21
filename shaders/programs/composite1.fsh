#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/space.glsl"
#include "/lib/atmosphere/clouds.glsl"
#include "/lib/post/taa.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex6;  // Temporal volumetric cloud history
uniform sampler2D depthtex0;
uniform sampler2D noisetex;
uniform sampler3D colortex9;  // Pre-baked 64^3 3D Perlin-Worley cloud shape volume
uniform sampler3D colortex10; // Pre-baked 32^3 3D Worley cloud detail volume

uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;
uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float rainStrength;
uniform float frameTimeCounter;
uniform int frameCounter;
uniform int isEyeInWater;

in vec2 vTexCoord;

/* RENDERTARGETS: 0,6 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outCloudHistory;

void main() {
    vec3 scene = texture(colortex0, vTexCoord).rgb;

    #if defined(DIMENSION_NETHER) || defined(DIMENSION_END) || VOLUMETRIC_CLOUDS == 0
        outColor = vec4(scene, 1.0);
        outCloudHistory = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    #else
        if (isEyeInWater == 1) {
            outColor = vec4(scene, 1.0);
            outCloudHistory = vec4(0.0, 0.0, 0.0, 1.0);
            return;
        }

        float depth = texture(depthtex0, vTexCoord).r;
        vec3 viewPos = screenToView(vec3(vTexCoord, depth), gbufferProjectionInverse);
        vec3 feetPos = viewToFeet(viewPos, gbufferModelViewInverse);
        vec3 rayDir  = safeNormalize(feetPos);
        float maxDist = (depth >= 0.99999) ? 4000.0 : length(feetPos);

        vec3 sunDir  = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
        vec3 moonDir = safeNormalize(mat3(gbufferModelViewInverse) * moonPosition);

        vec4 clouds = renderVolumetricClouds(
            noisetex, colortex9, colortex10,
            rayDir, cameraPosition, sunDir, moonDir,
            maxDist, frameTimeCounter, rainStrength,
            gl_FragCoord.xy, frameCounter
        );

        // Crisp temporal cloud convergence (balanced 0.52 blend keeps cauliflower edges razor-sharp!)
        vec4 finalClouds = clouds;
        if (depth >= 0.99999 && frameCounter > 2) {
            vec2 prevUV = reprojectToPreviousUV(
                vTexCoord, 1.0,
                gbufferProjectionInverse, gbufferModelViewInverse,
                gbufferPreviousModelView, gbufferPreviousProjection,
                cameraPosition, previousCameraPosition
            );
            if (prevUV.x > 0.002 && prevUV.x < 0.998 && prevUV.y > 0.002 && prevUV.y < 0.998) {
                vec4 prevClouds = texture(colortex6, prevUV);
                if (prevClouds.a > 0.001) {
                    // Reject stale history on fast camera pan so clouds never ghost
                    float camMove = length(prevUV - vTexCoord);
                    float histWeight = mix(0.54, 0.20, saturate(camMove * 40.0));
                    finalClouds = mix(clouds, prevClouds, histWeight);
                }
            }
        }

        vec3 blended = scene * finalClouds.a + finalClouds.rgb;
        outColor = vec4(max(blended, vec3(0.0)), 1.0);
        // Mark non-sky terrain pixels with negative alpha sentinel so disoccluded sky never blends stale zeros
        outCloudHistory = (depth >= 0.99999) ? finalClouds : vec4(0.0, 0.0, 0.0, -1.0);
    #endif
}

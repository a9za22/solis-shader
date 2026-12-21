#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/space.glsl"
#include "/lib/atmosphere/clouds.glsl"
#include "/lib/post/taa.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex6;  // Temporal volumetric cloud history
uniform sampler2D depthtex0;
uniform sampler2D noisetex;
uniform sampler3D colortex9;  // Pre-baked 128^3 3D Perlin-Worley cloud shape volume
uniform sampler3D colortex10; // Pre-baked 32^3 3D Worley cloud detail volume
uniform sampler2D colortex11; // Pre-baked 512^2 Weather/Type/Cirrus/Caustics LUT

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
    vec3 scene = textureLod(colortex0, vTexCoord, 0.0).rgb;

    #if defined(DIMENSION_NETHER) || defined(DIMENSION_END) || VOLUMETRIC_CLOUDS == 0
        outColor = vec4(scene, 1.0);
        outCloudHistory = vec4(0.0, 0.0, 0.0, -1.0);
        return;
    #else
        if (isEyeInWater == 1) {
            outColor = vec4(scene, 1.0);
            outCloudHistory = vec4(0.0, 0.0, 0.0, -1.0);
            return;
        }

        float depth = textureLod(depthtex0, vTexCoord, 0.0).r;
        // Fast sky-only early out for foreground terrain when camera is below the cloud deck
        if (depth < 0.99999 && cameraPosition.y < 480.0) {
            outColor = vec4(scene, 1.0);
            outCloudHistory = vec4(0.0, 0.0, 0.0, -1.0);
            return;
        }

        // =====================================================================
        // 2x2 Checkerboard Temporal Cloud Upsampling (Horizon Zero Dawn / Photon!)
        // Raymarches 1/4 pixels per frame at full 3D quality -> 4x speedup, 0 loss!
        // =====================================================================
        ivec2 px = ivec2(gl_FragCoord.xy);
        bool activeCloudPx = (((px.x & 1) + ((px.y & 1) << 1)) == (frameCounter & 3));

        vec2 prevUV = reprojectToPreviousUV(
            vTexCoord, 1.0,
            gbufferProjectionInverse, gbufferModelViewInverse,
            gbufferPreviousModelView, gbufferPreviousProjection,
            cameraPosition, previousCameraPosition
        );
        bool validHistory = (frameCounter > 4) &&
                            (prevUV.x > 0.002 && prevUV.x < 0.998 && prevUV.y > 0.002 && prevUV.y < 0.998);
        vec4 prevClouds = validHistory ? textureLod(colortex6, prevUV, 0.0) : vec4(0.0, 0.0, 0.0, -1.0);
        if (prevClouds.a < 0.0) validHistory = false;

        vec4 finalClouds;
        if (!activeCloudPx && validHistory) {
            // Reuse subpixel-reprojected cloud result on 3/4 of sky pixels (converges to 100% full res in 4 frames!)
            finalClouds = prevClouds;
        } else {
            vec3 viewPos = screenToView(vec3(vTexCoord, 1.0), gbufferProjectionInverse);
            vec3 feetPos = viewToFeet(viewPos, gbufferModelViewInverse);
            vec3 rayDir  = safeNormalize(feetPos);

            vec3 sunDir  = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
            vec3 moonDir = safeNormalize(mat3(gbufferModelViewInverse) * moonPosition);

            vec4 fresh = renderVolumetricClouds(
                noisetex, colortex11, colortex9, colortex10,
                rayDir, cameraPosition, sunDir, moonDir,
                4000.0, frameTimeCounter, rainStrength,
                gl_FragCoord.xy, frameCounter >> 2
            );

            if (validHistory) {
                float camMove = length(prevUV - vTexCoord);
                float histW = mix(0.72, 0.10, saturate(camMove * 38.0));
                finalClouds = mix(fresh, prevClouds, histW);
            } else {
                finalClouds = fresh;
            }
        }

        vec3 blended = scene * finalClouds.a + finalClouds.rgb;
        outColor = vec4(max(blended, vec3(0.0)), 1.0);
        outCloudHistory = finalClouds;
    #endif
}

#include "/programs/atmosphere.glsl"
#include "/lib/atmosphere/clouds.glsl"
#include "/lib/post/taa.glsl"
uniform sampler2D colortex6;  // Temporal volumetric cloud history
uniform sampler2D noisetex;
uniform sampler3D colortex9;  // Pre-baked 128^3 3D Perlin-Worley cloud shape volume
uniform sampler3D colortex10; // Pre-baked 32^3 3D Worley cloud detail volume
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;
uniform vec3 previousCameraPosition;
uniform float frameTime;
uniform sampler2D colortex7;
#include "/programs/cloud_ray.glsl"
/* RENDERTARGETS: 0,6 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outCloudHistory;

void main() {
    float depth = texelFetch(depthtex0, ivec2(gl_FragCoord.xy), 0).r;
    vec3 scene = solisAtmosphere(depth);

    #if defined(DIMENSION_NETHER) || defined(DIMENSION_END) || VOLUMETRIC_CLOUDS == 0
        outColor = vec4(scene, 1.0);
        outCloudHistory = vec4(0.0, 0.0, 0.0, -512.0);
        return;
    #else
        if (isEyeInWater == 1) {
            outColor = vec4(scene, 1.0);
            outCloudHistory = vec4(0.0, 0.0, 0.0, -512.0);
            return;
        }

        // Fast sky-only early out for foreground terrain when camera is below the cloud deck
        if (depth < 0.99999 && (cameraPosition.y < 480.0 || depth < 0.565)) {
            outColor = vec4(scene, 1.0);
            outCloudHistory = vec4(0.0, 0.0, 0.0, -512.0);
            return;
        }

        // Two consecutive phase cycles cover both column parities even when
        // the camera translates by exactly one screen pixel on every frame.
        ivec2 px = ivec2(gl_FragCoord.xy);
        bool activeCloudPx = (((px.x & 1) + ((px.y & 1) << 1)) == ((frameCounter & 3) ^ ((frameCounter >> 2) & 1)));

        // Use a direction (w=0), so head bob and camera translation don't move
        // a far sky as if it were terrain. Match the 1.45x cloud origin and wind.
        vec3 skyRay = mat3(gbufferModelViewInverse) *
                      (gbufferProjectionInverse * vec4(vTexCoord * 2.0 - 1.0, 1.0, 1.0)).xyz;
        vec3 delta = (cameraPosition - previousCameraPosition) * vec3(1.45, 1.0, 1.45);
        delta.xz += vec2(8.5, -3.4) * clamp(frameTime, 0.0, 0.10);
        // Approximate the centroid of the visible cloud deck below the layer.
        // High altitude, near-horizontal and downward rays use rotation only.
        float deck = mix(792.0, 735.0, rainStrength);
        float invD = max(skyRay.y, 0.0) / max(deck - cameraPosition.y, 200.0);
        invD *= 1.0 - smoothstep(400.0, 520.0, cameraPosition.y);
        vec3 previousRay = mat3(gbufferPreviousModelView) * (skyRay + delta * invD);
        vec4 prevClip = gbufferPreviousProjection * vec4(previousRay, 0.0);
        vec2 prevUV = prevClip.w > 1e-6 ? prevClip.xy * (0.5 / prevClip.w) + 0.5 : vec2(-2.0);
        vec2 dim = vec2(textureSize(colortex6,0));
        vec2 margin = vec2(0.125) / dim;
        bool validHistory = (frameCounter > 4) && depth >= 0.99999 &&
                            distance(cameraPosition, previousCameraPosition) < 32.0 &&
                            all(greaterThanEqual(prevUV,margin)) && all(lessThanEqual(prevUV,1.0 - margin));
        vec4 prevClouds = validHistory ? textureLod(colortex6, clamp(prevUV,0.5/dim,1.0-0.5/dim), 0.0) : vec4(0.0, 0.0, 0.0, -512.0);
        if (!(prevClouds.a >= 0.0 && prevClouds.a <= 1.0) || any(isnan(prevClouds.rgb)) || any(isinf(prevClouds.rgb))) validHistory = false;

        // Compensate the bilinear footprint in the direction with the largest
        // fractional motion. The history sentinel keeps silhouettes out of this filter.
        vec2 drift = (prevUV - vTexCoord) * dim;
        if (validHistory && dot(drift,drift) > 0.0001) {
            vec2 f = fract(drift);
            vec2 blur = f * (1.0 - f);
            vec2 dx = blur.x > blur.y ? vec2(1.0/dim.x,0) : vec2(0,1.0/dim.y);
            vec4 a = textureLod(colortex6, clamp(prevUV - dx, 0.5/dim, 1.0-0.5/dim), 0.0);
            vec4 b = textureLod(colortex6, clamp(prevUV + dx, 0.5/dim, 1.0-0.5/dim), 0.0);
            if (a.a >= 0.0 && b.a >= 0.0 && a.a <= 1.0 && b.a <= 1.0 &&
                !any(isnan(a.rgb)) && !any(isnan(b.rgb)) && !any(isinf(a.rgb)) && !any(isinf(b.rgb))) {
                vec4 adjust = (2.0 * prevClouds - a - b) * (0.42 * max(blur.x,blur.y));
                prevClouds = clamp(prevClouds + adjust, vec4(0.0), vec4(65000.0,65000.0,65000.0,1.0));
            }
        }

        vec4 finalClouds;
        if (!activeCloudPx && validHistory) {
            // Reuse history only for inactive pixels with valid reprojection.
            finalClouds = prevClouds;
        } else {
            vec4 fresh;
            #if CLOUD_BATCH == 1
                if (activeCloudPx && frameCounter > 4) {
                    fresh = texelFetch(colortex7, px / 2, 0);
                } else
            #endif
            {
                // New silhouettes, first frames and disocclusions need a full fresh ray.
                fresh = solisCloudRay(gl_FragCoord.xy / vec2(textureSize(depthtex0, 0)), gl_FragCoord.xy, depth);
            }
            if (validHistory) {
                float camMove = length(prevUV - vTexCoord);
                float histW = mix(mix(0.82, 0.80, smoothstep(0.04, 0.80, length(drift))),
                                  0.10, saturate(camMove * 38.0));
                finalClouds = mix(fresh, prevClouds, histW);
            } else {
                finalClouds = fresh;
            }
        }

        vec3 blended = scene * finalClouds.a + finalClouds.rgb;
        outColor = vec4(max(blended, vec3(0.0)), 1.0);
        outCloudHistory = depth < 0.99999 ? vec4(0.0, 0.0, 0.0, -512.0) : finalClouds;
    #endif
}

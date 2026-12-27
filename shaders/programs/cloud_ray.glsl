vec4 solisCloudRay(vec2 uv, vec2 pixel, float depth) {
    // Match the deferred sky's rotation. A translation would shift clouds when walking.
    vec3 viewDir = (gbufferProjectionInverse * vec4(uv * 2.0 - 1.0, 1.0, 1.0)).xyz;
    vec3 rayDir = safeNormalize(mat3(gbufferModelViewInverse) * viewDir);
    vec3 sunDir = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
    vec3 moonDir = safeNormalize(mat3(gbufferModelViewInverse) * moonPosition);
    float limit = 1e8;
    if (depth < 0.99999) {
        limit = length(viewToFeet(screenToView(vec3(uv, depth), gbufferProjectionInverse), gbufferModelViewInverse));
    }
    return renderVolumetricClouds(noisetex, colortex11, colortex9, colortex10,
        rayDir, cameraPosition, sunDir, moonDir, limit, frameTimeCounter,
        rainStrength, pixel, frameCounter >> 2);
}

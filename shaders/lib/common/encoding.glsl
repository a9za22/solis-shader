#ifndef SOLIS_ENCODING_GLSL
#define SOLIS_ENCODING_GLSL

#include "/lib/common/math.glsl"

// Octahedral unit-vector encoding into [0, 1]^2 (high precision for RGBA16)
vec2 octEncode(vec3 n) {
    n = safeNormalize(n);
    n /= (abs(n.x) + abs(n.y) + abs(n.z) + 1e-7);
    if (n.z < 0.0) {
        vec2 signs = vec2(n.x >= 0.0 ? 1.0 : -1.0, n.y >= 0.0 ? 1.0 : -1.0);
        n.xy = (1.0 - abs(n.yx)) * signs;
    }
    return n.xy * 0.5 + 0.5;
}

vec3 octDecode(vec2 f) {
    f = f * 2.0 - 1.0;
    vec3 n = vec3(f.x, f.y, 1.0 - abs(f.x) - abs(f.y));
    float t = max(-n.z, 0.0);
    n.x += (n.x >= 0.0 ? -t : t);
    n.y += (n.y >= 0.0 ? -t : t);
    return safeNormalize(n);
}

vec4 packNormals(vec3 perturbedNormal, vec3 geoNormal) {
    return vec4(octEncode(perturbedNormal), octEncode(geoNormal));
}

vec3 unpackPerturbedNormal(vec4 col2) {
    return octDecode(col2.xy);
}

vec3 unpackGeoNormal(vec4 col2) {
    return octDecode(col2.zw);
}

// Convert Minecraft lightmap texture coordinate [1/32 .. 31/32] -> [0 .. 1]
vec2 normalizeLightmap(vec2 lmUV) {
    return saturate((lmUV - 0.03125) / 0.9375);
}

#endif

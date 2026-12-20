#ifndef SOLIS_NOISE_GLSL
#define SOLIS_NOISE_GLSL

#include "/lib/common/math.glsl"

// Hash functions (Dave Hoskins style, artifact-free on NVIDIA & AMD)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

// Interleaved Gradient Noise (Jorge Jimenez) + Golden Ratio temporal offset
float ign(vec2 pixelPos) {
    return fract(52.9829189 * fract(dot(pixelPos, vec2(0.06711056, 0.00583715))));
}

float temporalIGN(vec2 pixelPos, int frame) {
    vec2 p = pixelPos + 5.588238 * float(frame & 63);
    return ign(p);
}

vec2 temporalNoise2D(vec2 pixelPos, int frame) {
    float n1 = temporalIGN(pixelPos, frame);
    float n2 = temporalIGN(pixelPos + vec2(37.0, 17.0), frame + 19);
    return vec2(n1, n2);
}

// Quintic C2-continuous interpolation eliminates square grid creases in clouds & water
vec2 quintic(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 quintic(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }

// Smooth 2D value noise (quintic)
float valueNoise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = quintic(f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Smooth 2D Perlin gradient noise (organic billowy cloud macro structure)
float gradNoise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = quintic(f);

    vec2 g00 = hash22(i + vec2(0.0, 0.0)) * 2.0 - 1.0;
    vec2 g10 = hash22(i + vec2(1.0, 0.0)) * 2.0 - 1.0;
    vec2 g01 = hash22(i + vec2(0.0, 1.0)) * 2.0 - 1.0;
    vec2 g11 = hash22(i + vec2(1.0, 1.0)) * 2.0 - 1.0;

    float d00 = dot(g00, f - vec2(0.0, 0.0));
    float d10 = dot(g10, f - vec2(1.0, 0.0));
    float d01 = dot(g01, f - vec2(0.0, 1.0));
    float d11 = dot(g11, f - vec2(1.0, 1.0));

    return mix(mix(d00, d10, u.x), mix(d01, d11, u.x), u.y) * 0.5 + 0.5;
}

// Smooth 3D value noise (quintic)
float valueNoise3D(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = quintic(f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);

    float nxy0 = mix(nx00, nx10, u.y);
    float nxy1 = mix(nx01, nx11, u.y);

    return mix(nxy0, nxy1, u.z);
}

float fbm2D(vec2 p, int octaves) {
    float sum = 0.0;
    float amp = 0.5;
    float norm = 0.0;
    for (int i = 0; i < 6; i++) {
        if (i >= octaves) break;
        sum += amp * gradNoise2D(p);
        norm += amp;
        p = rot2D(0.62) * p * 2.04 + vec2(17.3, 9.1);
        amp *= 0.5;
    }
    return sum / max(norm, 1e-5);
}

float fbm3D(vec3 p, int octaves) {
    float sum = 0.0;
    float amp = 0.5;
    float norm = 0.0;
    for (int i = 0; i < 5; i++) {
        if (i >= octaves) break;
        sum += amp * valueNoise3D(p);
        norm += amp;
        p = p * 2.05 + vec3(13.1, 7.7, 19.3);
        amp *= 0.5;
    }
    return sum / max(norm, 1e-5);
}

// 2D Cellular / Worley F1 and F2-F1 edge distance for sharp sunlit water caustics
vec2 worleyF1F2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    float f1 = 8.0;
    float f2 = 8.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 neighbor = vec2(float(x), float(y));
            vec2 pt = hash22(i + neighbor);
            vec2 diff = neighbor + pt - f;
            float d = dot(diff, diff);
            if (d < f1) {
                f2 = f1;
                f1 = d;
            } else if (d < f2) {
                f2 = d;
            }
        }
    }
    return vec2(sqrt(f1), sqrt(f2));
}

float worley2D(vec2 p) {
    return worleyF1F2(p).x;
}

// 3D Inverted Worley for puffy cauliflower volumetric cumulus domes
float worley3D(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    float minDist = 1.0;
    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                vec3 neighbor = vec3(float(x), float(y), float(z));
                vec3 pt = hash33(i + neighbor);
                vec3 diff = neighbor + pt - f;
                minDist = min(minDist, dot(diff, diff));
            }
        }
    }
    return 1.0 - saturate(sqrt(minDist));
}

#endif

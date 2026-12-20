#ifndef SOLIS_MATH_GLSL
#define SOLIS_MATH_GLSL

const float PI      = 3.14159265359;
const float TAU     = 6.28318530718;
const float HALF_PI = 1.57079632679;
const float INV_PI  = 0.31830988618;
const float EPSILON = 1e-5;

float saturate(float x) { return clamp(x, 0.0, 1.0); }
vec2  saturate(vec2 x)  { return clamp(x, vec2(0.0), vec2(1.0)); }
vec3  saturate(vec3 x)  { return clamp(x, vec3(0.0), vec3(1.0)); }
vec4  saturate(vec4 x)  { return clamp(x, vec4(0.0), vec4(1.0)); }

float pow2(float x) { return x * x; }
vec3  pow2(vec3 x)  { return x * x; }
float pow3(float x) { return x * x * x; }
float pow4(float x) { float x2 = x * x; return x2 * x2; }
float pow5(float x) { float x2 = x * x; return x2 * x2 * x; }

float luminance(vec3 c) {
    return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

vec3 srgbToLinear(vec3 c) {
    return pow(max(c, vec3(0.0)), vec3(2.2));
}

vec3 linearToSrgb(vec3 c) {
    return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

vec3 rgbToYCoCg(vec3 rgb) {
    float Y  = dot(rgb, vec3( 0.25,  0.50,  0.25));
    float Co = dot(rgb, vec3( 0.50,  0.00, -0.50));
    float Cg = dot(rgb, vec3(-0.25,  0.50, -0.25));
    return vec3(Y, Co, Cg);
}

vec3 yCoCgToRgb(vec3 ycocg) {
    float Y  = ycocg.x;
    float Co = ycocg.y;
    float Cg = ycocg.z;
    return vec3(Y + Co - Cg, Y + Cg, Y - Co - Cg);
}

mat2 rot2D(float a) {
    float s = sin(a);
    float c = cos(a);
    return mat2(c, -s, s, c);
}

vec3 safeNormalize(vec3 v) {
    float lenSq = dot(v, v);
    return lenSq > 1e-10 ? v * inversesqrt(lenSq) : vec3(0.0, 1.0, 0.0);
}

float max3(vec3 v) {
    return max(v.x, max(v.y, v.z));
}

float min3(vec3 v) {
    return min(v.x, min(v.y, v.z));
}

#endif

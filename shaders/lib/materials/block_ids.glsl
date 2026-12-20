#ifndef SOLIS_BLOCK_IDS_GLSL
#define SOLIS_BLOCK_IDS_GLSL

// Strictly synchronized with shaders/block.properties (verified by validate_shader.py)
#define MC_BLOCK_WATER          10008
#define MC_BLOCK_ICE            10009
#define MC_BLOCK_GLASS          10010
#define MC_BLOCK_PORTAL         10011

#define MC_BLOCK_GRASS_PLANT    10020
#define MC_BLOCK_LEAVES         10021
#define MC_BLOCK_SNOW_SAND      10022

#define MC_BLOCK_METAL          10030
#define MC_BLOCK_POLISHED       10031

#define MC_BLOCK_EMIT_FIRE      10040
#define MC_BLOCK_EMIT_WARM      10041
#define MC_BLOCK_EMIT_LAVA      10042
#define MC_BLOCK_EMIT_SOUL      10043
#define MC_BLOCK_EMIT_AQUA      10044
#define MC_BLOCK_EMIT_REDSTONE  10045
#define MC_BLOCK_EMIT_MYSTIC    10046

// Compact 8-bit Material IDs stored in colortex4.b (value / 255.0)
const int MAT_DEFAULT       = 0;
const int MAT_WATER         = 1;
const int MAT_ICE           = 2;
const int MAT_GLASS         = 3;
const int MAT_PORTAL        = 4;
const int MAT_GRASS_PLANT   = 5;
const int MAT_LEAVES        = 6;
const int MAT_SNOW_SAND     = 7;
const int MAT_METAL         = 8;
const int MAT_POLISHED      = 9;
const int MAT_EMIT_FIRE     = 10;
const int MAT_EMIT_WARM     = 11;
const int MAT_EMIT_LAVA     = 12;
const int MAT_EMIT_SOUL     = 13;
const int MAT_EMIT_AQUA     = 14;
const int MAT_EMIT_REDSTONE = 15;
const int MAT_EMIT_MYSTIC   = 16;
const int MAT_ENTITY        = 20;
const int MAT_HAND          = 21;

int classifyBlockId(int rawId) {
    if (rawId == MC_BLOCK_WATER)         return MAT_WATER;
    if (rawId == MC_BLOCK_ICE)           return MAT_ICE;
    if (rawId == MC_BLOCK_GLASS)         return MAT_GLASS;
    if (rawId == MC_BLOCK_PORTAL)        return MAT_PORTAL;
    if (rawId == MC_BLOCK_GRASS_PLANT)   return MAT_GRASS_PLANT;
    if (rawId == MC_BLOCK_LEAVES)        return MAT_LEAVES;
    if (rawId == MC_BLOCK_SNOW_SAND)     return MAT_SNOW_SAND;
    if (rawId == MC_BLOCK_METAL)         return MAT_METAL;
    if (rawId == MC_BLOCK_POLISHED)      return MAT_POLISHED;
    if (rawId == MC_BLOCK_EMIT_FIRE)     return MAT_EMIT_FIRE;
    if (rawId == MC_BLOCK_EMIT_WARM)     return MAT_EMIT_WARM;
    if (rawId == MC_BLOCK_EMIT_LAVA)     return MAT_EMIT_LAVA;
    if (rawId == MC_BLOCK_EMIT_SOUL)     return MAT_EMIT_SOUL;
    if (rawId == MC_BLOCK_EMIT_AQUA)     return MAT_EMIT_AQUA;
    if (rawId == MC_BLOCK_EMIT_REDSTONE) return MAT_EMIT_REDSTONE;
    if (rawId == MC_BLOCK_EMIT_MYSTIC)   return MAT_EMIT_MYSTIC;
    return MAT_DEFAULT;
}

float encodeMatId(int matId) {
    return (float(matId) + 0.5) / 255.0;
}

int decodeMatId(float encoded) {
    return int(floor(encoded * 255.0));
}

bool isFoliageMat(int matId) {
    return matId == MAT_GRASS_PLANT || matId == MAT_LEAVES;
}

bool isEmissiveMat(int matId) {
    return matId >= MAT_EMIT_FIRE && matId <= MAT_EMIT_MYSTIC;
}

// Per-block emission color temperature tint (linear RGB)
vec3 getEmissiveTint(int matId) {
    if (matId == MAT_EMIT_FIRE)     return vec3(1.00, 0.52, 0.16); // 2400K Warm Torch/Lantern
    if (matId == MAT_EMIT_WARM)     return vec3(1.00, 0.74, 0.36); // 3200K Glowstone/Shroomlight
    if (matId == MAT_EMIT_LAVA)     return vec3(1.00, 0.30, 0.05); // 1800K Molten Lava
    if (matId == MAT_EMIT_SOUL)     return vec3(0.22, 0.85, 1.00); // 9000K Spectral Soul Cyan
    if (matId == MAT_EMIT_AQUA)     return vec3(0.55, 0.96, 0.92); // 6800K Sea Lantern Aqua
    if (matId == MAT_EMIT_REDSTONE) return vec3(1.00, 0.12, 0.10); // Deep Redstone Crimson
    if (matId == MAT_EMIT_MYSTIC)   return vec3(0.84, 0.62, 1.00); // End Rod / Amethyst Violet
    return vec3(1.00, 0.64, 0.30);
}

#endif

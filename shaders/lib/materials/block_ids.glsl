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

#define MC_BLOCK_PLANKS        10050
#define MC_BLOCK_BARK          10051
#define MC_BLOCK_MASONRY       10052
#define MC_BLOCK_RUBBLE        10053
#define MC_BLOCK_WOOL          10054
#define MC_BLOCK_INLAY         10055
#define MC_BLOCK_JOINERY       10056

#define MC_BLOCK_EARTH             10057
#define MC_BLOCK_CERAMIC           10058
#define MC_BLOCK_MECHANISM         10059
#define MC_BLOCK_BOTANICAL         10060
#define MC_BLOCK_PATINA            10061
#define MC_BLOCK_CRYSTAL           10062
#define MC_BLOCK_GEL               10063
#define MC_BLOCK_CARVING           10064
#define MC_BLOCK_FINE              10065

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
const int MAT_PARTICLE      = 22;

const int MAT_GEL           = 23;

int classifyBlockId(int rawId) {
    #if BLOCK_RELIEF > 0 && AUTO_PBR == 1
        if (rawId == MC_BLOCK_GEL) return MAT_GEL;
    #endif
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

// Relief classes are local shading inputs on terrain and block models.
// The G-buffer keeps its original material encoding.
const int SURFACE_PLANKS    = 32;
const int SURFACE_BARK      = 33;
const int SURFACE_MASONRY   = 34;
const int SURFACE_RUBBLE    = 35;
const int SURFACE_WOOL      = 36;
const int SURFACE_INLAY     = 37;
const int SURFACE_JOINERY   = 38;

const int SURFACE_EARTH       = 39;
const int SURFACE_CERAMIC     = 40;
const int SURFACE_MECHANISM   = 41;
const int SURFACE_BOTANICAL   = 42;
const int SURFACE_PATINA      = 43;
const int SURFACE_CRYSTAL     = 44;
const int SURFACE_GEL         = 45;
const int SURFACE_CARVING     = 46;
const int SURFACE_FINE        = 47;

int classifyTerrainId(int rawId) {
    #if BLOCK_RELIEF > 0 && AUTO_PBR == 1
        if (rawId >= MC_BLOCK_PLANKS && rawId <= MC_BLOCK_FINE)
            return SURFACE_PLANKS + (rawId - MC_BLOCK_PLANKS);
    #endif
    return classifyBlockId(rawId);
}

bool isReliefSurface(int id) {
    return id >= SURFACE_PLANKS && id <= SURFACE_FINE;
}

float encodeMatId(int matId) {
    return float(matId) / 255.0;
}

int decodeMatId(float encoded) {
    return int(floor(encoded * 255.0 + 0.5));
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

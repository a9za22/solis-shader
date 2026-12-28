#ifndef SOLIS_SETTINGS_GLSL
#define SOLIS_SETTINGS_GLSL

// =============================================================================
// SolisShader - User-Configurable Shader Options
// Defaults match HIGH profile + Style 0 (Sunlit Natural)
// =============================================================================

#define SOLIS_RADIANCE 1 // [0 1 2]
#define NIGHT_SKY 0 // [0 1 2]
#define METEORS 1 // [0 1 2]
#define CLOUD_BATCH 1 // [0 1]
#define OVERLAY_GUARD 1 // [0 1]

// --- Color Style ---
#define COLOR_STYLE 0 // [0 1 2 3]

// --- Lighting & Shadows ---
const int shadowMapResolution = 2048; // [1024 1536 2048 3072 4096]
const float shadowDistance = 160.0; // [96.0 128.0 160.0 192.0 256.0]
const float sunPathRotation = -32.0; // [-45.0 -32.0 -20.0 0.0 32.0]

#define SHADOW_QUALITY 2 // [0 1 2 3]
#define COLORED_SHADOWS 1 // [0 1]
#define GTAO_ENABLED 1 // [0 1]
#define SSR_ENABLED 1 // [0 1]
#define SSGI_ENABLED 1 // [0 1 2]
#define HANDHELD_LIGHT 1 // [0 1]
#define BLOCKLIGHT_TEMP_ENABLED 1 // [0 1]
#define MIN_CAVE_LIGHT 1 // [0 1 2]

// --- Atmosphere & Volumetrics ---
#define VOLUMETRIC_CLOUDS 2 // [0 1 2]
#define CLOUD_QUALITY 2 // [0 1 2 3]
#define CLOUD_SHADOWS 1 // [0 1]
#define VOLUMETRIC_FOG 2 // [0 1 2]
#define GODRAY_STRENGTH 1.0 // [0.5 1.0 1.5 2.0]
#define FOG_DENSITY 1.0 // [0.5 1.0 1.5 2.0]

// --- Water & Rain ---
#define WATER_SSR 1 // [0 1]
#define WATER_CAUSTICS 1 // [0 1]
#define WATER_WAVE_STRENGTH 1.0 // [0.5 1.0 1.5]
#define WATER_CLARITY 1.0 // [0.6 1.0 1.5]
#define RAIN_PUDDLES 1 // [0 1]

// --- Materials & Dual-Track PBR ---
#define BLOCK_RELIEF 1 // [0 1 2]
#define AUTO_PBR 1 // [0 1]
#define AUTO_NORMAL_STRENGTH 0.4 // [0.0 0.4 0.8 1.2]
#define LABPBR_ENABLED 1 // [0 1]
#define POM_ENABLED 1 // [0 1]
#define POM_SAMPLES 32 // [16 32 64]
#define WAVING_FOLIAGE 1 // [0 1]
#define FOLIAGE_SSS 1 // [0 1]

// --- Nether & End ---
#define NETHER_BIOME_ADAPT 1 // [0 1]
#define NETHER_HEAT_HAZE 1 // [0 1]
#define NETHER_LAVA_GLOW 1.0 // [0.7 1.0 1.4]
#define END_BLACKHOLE 1 // [0 1]
#define END_NEBULA_BRIGHTNESS 1.0 // [0.6 1.0 1.4]

// --- Post-Processing ---
#define TAA_ENABLED 1 // [0 1]
#define BLOOM_ENABLED 1 // [0 1]
#define BLOOM_STRENGTH 1.0 // [0.5 1.0 1.5]
#define AUTO_EXPOSURE 1 // [0 1]
#define EXPOSURE_BIAS 1.0 // [0.75 0.9 1.0 1.15 1.3]
#define SHARPEN_STRENGTH 0.7 // [0.0 0.35 0.7]
#define VIGNETTE_STRENGTH 0.25 // [0.0 0.25 0.55]

// --- Fixed Pipeline Constants ---
const float shadowDistanceRenderMul = 0.85;
const float shadowIntervalSize = 2.0;
const bool shadowHardwareFiltering0 = false;
const bool shadowHardwareFiltering1 = false;
const bool generateShadowMipmap = false;
const float wetnessHalflife = 90.0;
const float drynessHalflife = 60.0;
const float eyeBrightnessHalflife = 6.0;
const float centerDepthHalflife = 1.5;
const int noiseTextureResolution = 256;

#endif

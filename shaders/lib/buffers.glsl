#ifndef SOLIS_BUFFERS_GLSL
#define SOLIS_BUFFERS_GLSL

// =============================================================================
// SolisShader - Colortex Buffer Formats & Persistence Declarations
// Included in composite.fsh so Iris / Oculus parses all 9 buffer specs once.
// =============================================================================

/*
const int colortex0Format = RGBA16F;  // Main HDR Radiance
const int colortex1Format = RGBA8;    // Albedo.rgb + Vanilla AO.a
const int colortex2Format = RGBA16;   // Perturbed Normal (oct.rg) + Geo Normal (oct.ba)
const int colortex3Format = RGBA8;    // LabPBR: Smoothness, F0/Metal, Porosity/SSS, Emissive
const int colortex4Format = RGBA8;    // Blocklight, Skylight, MatID/255, Flags
const int colortex5Format = RGBA16F;  // TAA Temporal History (persistent)
const int colortex6Format = RGBA16F;  // Volumetric Cloud / SSGI Temporal History (persistent)
const int colortex7Format = RGBA16F;  // Pre-Water Opaque HDR Snapshot (for Refraction/SSR)
const int colortex8Format = RGBA16F;  // Physical Bloom Pyramid Scratch
*/

const bool colortex5Clear = false;
const bool colortex6Clear = false;
// Snapshot 7 is fully rewritten before water. Cloud batching later reuses it.
// Both scratch pairs (7 and 8) change sides twice per overworld frame.
const bool colortex7Clear = false;
const bool colortex8Clear = false;

#endif

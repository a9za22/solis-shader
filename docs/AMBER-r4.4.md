# Amber r4.4 · validation snapshot

This branch contains the 355 files from the tested pack. For Iris, place `shaders/`, `README.md`, `UPSTREAM.md` and `LICENSE` at the root of the ZIP. GitHub's source archive has a wrapper directory. Repacking changes the archive checksum.

Original file `SolisShader-Amber-1.13.0-r4.4.zip` · SHA-256 `fae466572f3a37c05fbc024f74e9d330fa2dcf86466c3728017e8cc851d1c4b6`.

## Changes

- Combine sky and surface lighting and reuse existing outputs for cloud and antialiasing history. Preserve the HIGH preset, textures, shadow distance and sample settings.
- Account for cloud colour and transmission in water reflections. Check depth and height when viewing nearby structures from underwater. Screen edges, off-screen geometry and layered glass remain approximate.
- Extend subtle relief to vanilla block models while respecting recognized LabPBR normals. The effect changes shading and leaves geometry and collision unchanged. The registry audit covered 1,286 IDs and 35,723 states. All 1,274 visible models showed a material response from at least one representative view. Six IDs use special rendering and six lack a normal visible surface.

## Validation

Minecraft 26.3, Iris 1.12.3, Sodium 0.9.4, Litematica 0.29.2, MaLiLib 0.30.3 and LitematicaPass 1.1.0. RTX 4070 Laptop, 1920 × 1080, HIGH, 12 chunks, FOV 70.

The four versions contributed 736 timed segments and 738,563 frames across the main, extended and natural terrain tests. Compare each scene within its own group. Across the 15 main conditions, pooled FPS increased by 3.62–11.70% over r4.3 and pooled P99 frame times fell in every condition. Individual runs sometimes regressed.

### Extended tests

Average FPS / pooled P99 frame time in milliseconds. Each scene used eight 30-second segments per version across four launches in balanced orders. The r1 sky follows its own rendering for the same world time.

| Scene | r1 | r4.2 | r4.3 | r4.4 |
|---|---:|---:|---:|---:|
| Translucent schematic | 84.85 / 15.01 | 83.98 / 15.10 | 84.03 / 15.03 | 88.87 / 14.62 |
| Underwater | 86.08 / 14.86 | 84.96 / 15.10 | 84.73 / 14.93 | 91.31 / 13.94 |
| Aurora over water | 82.56 / 15.29 | 82.81 / 15.36 | 81.76 / 15.53 | 87.98 / 14.52 |
| Milky Way over water | 81.51 / 15.66 | 83.14 / 15.18 | 82.51 / 15.30 | 87.55 / 14.95 |

### Known issues

The small translucent schematic produced consecutive frames of about 492 and 1,582 ms in one r4.4 run. Both remain in the results. Two complete diagnostic repeats recorded no frames above 40 ms across both versions, but an interrupted diagnostic recorded an 832 ms interval. The cause remains unresolved.

Three JVM crashes occurred before sampling during development and validation, including two with the final pack. Retries completed. Mod compatibility warnings remain, and the checks do not cover every driver, mod or resource pack.

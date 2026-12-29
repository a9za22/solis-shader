# Amber r4.3 · validation snapshot

This branch preserves the 335 files from the tested shader pack. For installation, put shaders/, README.md, UPSTREAM.md and LICENSE at the root of a ZIP. The original ZIP SHA-256 is 5c704055042c75084fe3954d3a3b5b74bea7b794070f748cbdd42940ec57916a. Repacking can change the archive metadata and checksum.

## Changes

- Reflect the Milky Way, aurora and meteors along the wave normal. Use cloud transmission when available and a weather estimate outside the previous view. Screen-space occlusion and rapid camera turns remain approximate.
- Move shared night sky calculations to the overworld deferred vertex shader. Keep the HIGH texture and sampling settings.
- Extend close-range relief to metals, quartz, polished stone, sand and snow.

## Validation

Minecraft 26.3, Iris 1.12.3, Sodium 0.9.4, Litematica 0.29.2, MaLiLib 0.30.3 and LitematicaPass 1.1.0. RTX 4070 Laptop, 1080p, HIGH, 12 chunks, FOV 70. Checked weather, water, material close-ups and shader reloads with a translucent schematic.

Average FPS / pooled P99 frame time in milliseconds. Two rounds in mirrored order, 84 timed segments, 55,611 frame intervals. Each version has 26 seconds per scene. The r1 aurora row uses the same in-game day with its original sky.

| Scene | r1 | r4.2 | r4.3 |
|---|---:|---:|---:|
| Milky Way | 105.91 / 12.02 | 110.90 / 13.85 | 113.73 / 11.65 |
| Aurora | 106.66 / 11.48 | 122.35 / 11.24 | 117.10 / 11.12 |
| Night river | 93.08 / 13.02 | 98.97 / 13.52 | 92.90 / 13.84 |
| Daytime riverbank | 97.06 / 13.14 | 102.49 / 12.73 | 101.38 / 13.21 |
| Sunset | 95.26 / 13.29 | 101.89 / 13.13 | 101.54 / 13.28 |
| Underwater | 96.35 / 12.96 | 99.49 / 14.60 | 95.15 / 14.23 |
| Translucent schematic | 95.45 / 12.97 | 99.27 / 13.57 | 90.45 / 15.14 |

GPU load varied between runs. Only the Milky Way improved both pooled metrics over r4.2. The night river and translucent schematic regressed on both metrics.

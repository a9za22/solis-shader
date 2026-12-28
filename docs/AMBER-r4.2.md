# Amber r4.2 · validation snapshot

This branch contains the exact files from the locally tested pack. To install, zip shaders/, README.md, UPSTREAM.md and LICENSE at the archive root. The original ZIP SHA-256 is aa6ae72a07d0f1f3a01314c98fd3229856927ca59a1fdc8ecf459c1747529ce8. Repacking may change ZIP metadata.

## Changes

- Select between a detailed Milky Way and a two-layer aurora by game day. Add intermittent meteors and adjustable sky settings.
- Open gaps between clouds on clear nights. Keep the existing cloud sample counts.

## Validation

Minecraft 26.3, Iris 1.12.3, Sodium 0.9.4, Litematica 0.29.2, MaLiLib 0.30.3 and LitematicaPass 1.1.0. RTX 4070 Laptop, 1080p, HIGH, 12 chunks, FOV 70. Tested days 0 to 7, rain, daylight, dusk, dawn, underwater, translucent schematic and shader reloads.

ABBA and BAAB, 16 intervals of 7 seconds, 9,288 frame intervals. FPS and pooled P99 in ms. Both days in r4.1 use the original sky.

| Scene | r4.1 | r4.2 |
|---|---:|---:|
| Day 0 night | 83.40 / 15.727 | 76.39 / 16.230 |
| Day 1 night | 89.15 / 15.262 | 82.47 / 15.342 |

Performance varied considerably by run. The pooled results show a regression. The animated sky has no dedicated water reflection in this version.

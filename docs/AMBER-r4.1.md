# Amber r4.1 · validation snapshot

This branch contains the exact files from the locally tested pack, including the r4 sky and reflection changes. To install, zip shaders/, README.md, UPSTREAM.md and LICENSE at the archive root. The original ZIP SHA-256 is 163465e8c8607613a9c7b0451f67d785c7567960cc2161eed812c64c54bfd949. Repacking may change ZIP metadata.

## Changes

- Improve distant reflections and avoid repeating the bed texture against foreground shorelines. Preserve dynamic waves and underwater total internal reflection.
- Replace sparse diagonal bloom with a separable Gaussian for small emissive blocks.
- Add adjustable subtle relief on nearby vanilla blocks. Materials with detected LabPBR maps retain their own normals.

## Test results

Minecraft 26.3, Iris 1.12.3, Sodium 0.9.4, Litematica 0.29.2, MaLiLib 0.30.3 and LitematicaPass 1.1.0. RTX 4070 Laptop, 1080p, HIGH, 12 chunks, FOV 70. Two opposite orders (ABBA and BAAB), 32 intervals of 7 seconds, 16,900 frame intervals. FPS and pooled P99 in ms.

| Scene | r4 | r4.1 |
|---|---:|---:|
| Shore | 67.70 / 18.373 | 67.01 / 17.617 |
| Torches | 70.79 / 17.271 | 70.96 / 16.571 |
| Wood and stone | 85.07 / 14.855 | 84.91 / 14.346 |
| Underwater | 78.30 / 14.928 | 78.21 / 14.924 |

The direction of the differences varied by run. One launch exited with 0xC0000005 before world creation. A complete rerun and both performance runs finished normally. The cause is unresolved. Screen-space effects can still bend near obstructions.

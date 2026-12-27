# Amber r3 · validation snapshot

The tested shader files are under [shaders](../shaders). Package shaders, README.md, UPSTREAM.md and LICENSE at the archive root. The SHA-256 of the original locally tested ZIP is `ae349e4aac5fd9aa3396dd049d54fdc29df94aaf9a6e0733b41a2c242df2901a`. GitHub source archives have different container metadata.

Minecraft 26.3, Fabric Loader 0.20.1, Iris 1.12.3, Sodium 0.9.4, Litematica 0.29.2, MaLiLib 0.30.3 and LitematicaPass 1.1.0. RTX 4070 Laptop, 1080p, HIGH, FOV 70, render distance 12. Six fixed scenes, pairwise ABBA plus reversed order, 144 ten-second intervals. Values are client FPS / P99 frame time in ms. Background load varied. Results apply only to this setup.

| Scene | Amber r1 | Amber r2.1 | Amber r3 |
|---|---:|---:|---:|
| dive | 83.40 / 15.074 | 83.32 / 14.937 | 85.59 / 14.755 |
| ghost | 77.76 / 14.313 | 78.62 / 14.431 | 78.83 / 14.347 |
| interior | 95.60 / 11.771 | 96.50 / 11.781 | 100.06 / 11.782 |
| night | 80.77 / 16.135 | 79.87 / 15.983 | 77.47 / 14.752 |
| sky | 81.14 / 14.020 | 86.81 / 13.475 | 83.09 / 13.533 |
| sunset | 74.88 / 15.940 | 74.35 / 15.794 | 77.18 / 15.306 |
| combined | 82.26 / 15.688 | 83.24 / 15.493 | 83.70 / 14.685 |

The new shore refraction, solar limb and lunar phases were tested in the game. Sunset improved in both orders. The night scene had lower mean FPS but better P99 than r1. In a separate 24-interval underwater check, mean FPS / P99 was 86.17 / 14.405 for r1, 86.00 / 14.321 for r2.1 and 88.98 / 14.674 for r3. Direct underwater pairs and aggregate FPS rankings differed. There is no consistent underwater win. Distant reflections are still limited by screen space.

Additional smoke tests included transparent schematics with and without LitematicaPass, Iris reloads, rain, water transitions, Nether and End. These results do not guarantee compatibility on other setups.

Static validation passed on 317 shader files. The Windows OpenGL checks included 976 program links and 153 pairs each before and after Iris transformation.

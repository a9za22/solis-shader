# Amber r2.1 · validation snapshot

The tested shader files are under [shaders](../shaders). Use the repository ZIP for this branch in Iris or package shaders, README.md, UPSTREAM.md and LICENSE at the archive root. The SHA-256 of the original locally tested ZIP is `78d0d9227e79b6924289008ceff72c7c5c91a6d06a36763c578bd5c0957b27d3`. GitHub source archives have different container metadata.

Minecraft 26.3, Fabric Loader 0.20.1, Iris 1.12.3, Sodium 0.9.4, Litematica 0.29.2, MaLiLib 0.30.3 and LitematicaPass 1.1.0. RTX 4070 Laptop, 1080p, HIGH, FOV 70, render distance 12. Six fixed scenes, pairwise ABBA plus reversed order, 144 ten-second intervals. Values are client FPS / P99 frame time in ms. Background load varied. Results apply only to this setup.

| Scene | 1.13.0 | Amber r1 | Amber r2.1 |
|---|---:|---:|---:|
| dive | 84.48 / 15.816 | 85.32 / 16.374 | 75.85 / 16.737 |
| ghost | 71.43 / 16.868 | 72.60 / 16.431 | 76.06 / 16.317 |
| interior | 97.44 / 11.828 | 97.87 / 11.872 | 110.56 / 11.554 |
| night | 66.76 / 17.558 | 75.71 / 17.072 | 75.38 / 16.768 |
| sky | 73.39 / 15.318 | 80.98 / 14.092 | 82.85 / 13.854 |
| sunset | 78.65 / 17.841 | 96.82 / 16.633 | 71.68 / 16.934 |
| combined | 78.69 / 17.218 | 84.88 / 16.608 | 82.06 / 16.595 |

Underwater and sunset performance need further work. Across all scenes r2.1 had three frames above 33.33 ms. Separate tests covered transparent schematics, toggling Iris, rain, underwater transitions, and the Overworld, Nether and End. In two earlier development runs the client exited with an unresolved access violation before scene testing. Both passed on retry. No claim of universal compatibility.

Static validation passed on 317 shader files. The Windows OpenGL checks included 976 program links and 153 pairs each before and after Iris transformation.

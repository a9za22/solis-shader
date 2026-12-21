# Changelog

All notable changes to **SolisShader（曜阳）** are documented in this file.

## [1.13.0] - 2026-12-21
### Fixed
- Replaced cylindrical `atan(dir.z, dir.x)` sky mapping with 3D triplanar sphere projection (`pow(abs(dir), vec3(4.0))`) in `end_sky.glsl` and `nether_env.glsl`, eliminating the `-X` meridian seam and zenith polar pinch.
- Added automated GPU continuity assertion for End sky meridian and polar sampling in `tools/bench_gpu.py`.

## [1.12.0] - 2026-12-21
### Added
- Replaced view-locked Nether embers with `evaluateNetherEmbers`, a true 3D world-space DDA ember field (`4.0 m` cells, 16 steps, `baseCell + localOrigin` precision split, thermal rise, real terrain depth occlusion, and first-person hand exclusion).

## [1.11.0] - 2026-12-21
### Fixed
- Fixed invisible Piglins, Zombified Piglins, and other post-deferred translucent entities on MC 26.3 / Iris 1.12.3 by adding dedicated forward HDR (`colortex0`) passes: `gbuffers_entities_translucent`, `gbuffers_block_translucent`, `gbuffers_spidereyes`, `gbuffers_lightning`, and `gbuffers_damagedblock`.
- Enabled `separateEntityDraws=true` and `particles.ordering=after` in `shaders.properties` for consistent Iris 1.7+ ~ 1.12+ ordering.

## [1.10.0] - 2026-12-21
### Fixed
- Fixed horizontal zebra banding on vertical iron blocks in `ssr.glsl` by offsetting ray origins along `viewGeoNormal`, clamping reflection rays above the geometric normal, and running 5-step binary refinement before applying tight `fineThickness`.
- Restored gleaming metallic SSR reflections on iron, diamond, and gold armor while tightening gem/copper detection to exclude warm wooden armor stands.
- Softened rain streaks in `gbuffers_weather` with subtle wind tilt, near-camera clearance fade (`2.4–6.2 m`), far mist fade, and lower opacity.
- Added an automated SSR angled-mirror continuity assertion to `tools/bench_gpu.py`.

## [1.9.0] - 2026-12-21
### Fixed
- Added dedicated `gbuffers_hand_water.fsh` to eliminate unintended glass reflections on the player's sleeve/hand.
- Refined SSR sign-crossing detection, brushed metal sky grounding, slope shadows, horizon water wave attenuation, storm clouds, and solar halo balance.

## [1.8.0] - 2026-12-21
### Fixed
- Added `.mcmeta` descriptors (`blur: true`, `clamp: false`) for pre-baked cloud/weather LUTs to eliminate clamp streaking.
- Fixed missing sign inversion in `space.glsl` `fastViewZ` causing inverted SSR/SSGI depth reconstruction.
- Added `item.properties` to isolate bare hand shading and fixed armor micro-normal tearing and glass refraction offsets.

## [1.7.0] - 2026-12-21
### Changed
- Upgraded pre-baked cloud textures to `128³` RGBA8 base volume (`colortex9`) and `512²` 5-octave anisotropic domain-warped fibrous cirrus (`colortex11`).
- Switched to `4×4` isotropic Bayer dithering with exact 4-phase `{0, 0.25, 0.50, 0.75}` temporal stratification to eliminate vertical banding.

## [1.6.0] - 2026-12-21
### Performance
- Introduced `2×2` checkerboard temporal cloud upsampling, linear screen-space SSR/SSGI using `fastViewZ`, shadow cave/non-glass early-outs, `fastAcos` GTAO, and 4-tap Dual-Kawase Bloom (measured ~4.89× GPU speedup in heavy passes).
### Changed
- Overhauled Nether and End sky rendering using smooth pre-baked LUTs and an equatorial gravitational black hole accretion disk.

## [1.5.0] - 2026-12-21
### Added
- GPU-baked 3D Perlin-Worley and Worley detail volume textures (`TEXTURE_3D colortex9/10`) with vertical sky AO.

## [1.4.0] - 2026-12-21
### Added
- Wide cumulus cloud shaping, feathery cirrus layer, seamless horizon fade, and offscreen GPU preview renderer (`tools/preview_clouds.py`).

## [1.3.0] - 2026-12-21
### Changed
- Upgraded volumetric cloud engine with Hermite 3D noise, cauliflower edge carving, 6-step sun optical depth, and 3-octave multi-scattering.

## [1.2.0] - 2026-12-21
### Added
- Crisp unjittered TAA with CAS sharpening, clear/stained glass SSR, and metallic armor/tool reflections.

## [1.1.0] - 2026-12-21
### Fixed
- Fixed AgX double-gamma haze, upgraded spherical clouds, added 5-octave water ripples, Snell's Window total internal reflection, and underwater Tyndall godrays.

## [1.0.0] - 2026-12-20
### Added
- Initial SolisShader release with pure-deferred 9-buffer pipeline, Overworld/Nether/End shaders, 4 color presets, 4 performance profiles (`LOW`/`MEDIUM`/`HIGH`/`ULTRA`), dual-track LabPBR/Auto-PBR, and Iris 1.12 Core Profile compatibility (`gbuffers_basic`, zero `ftransform()`).

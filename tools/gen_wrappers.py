#!/usr/bin/env python3
"""Generate thin dimension wrapper entry files for root, world0, world-1, world1."""

from pathlib import Path

SHADERS = Path(__file__).resolve().parent.parent / "shaders"

PROGRAMS = [
    ("gbuffers_terrain",      "gbuffers_terrain.vsh",         "gbuffers_terrain.fsh"),
    ("gbuffers_water",        "gbuffers_water.vsh",           "gbuffers_water.fsh"),
    ("gbuffers_hand_water",   "gbuffers_water.vsh",           "gbuffers_hand_water.fsh"),
    ("gbuffers_entities",             "gbuffers_entities.vsh",              "gbuffers_entities.fsh"),
    ("gbuffers_entities_translucent", "gbuffers_entities_translucent.vsh",  "gbuffers_entities_translucent.fsh"),
    ("gbuffers_block",                "gbuffers_block.vsh",                 "gbuffers_block.fsh"),
    ("gbuffers_block_translucent",    "gbuffers_entities_translucent.vsh",  "gbuffers_block_translucent.fsh"),
    ("gbuffers_lightning",            "gbuffers_emissive_overlay.vsh",      "gbuffers_lightning.fsh"),
    ("gbuffers_damagedblock",         "gbuffers_emissive_overlay.vsh",      "gbuffers_damagedblock.fsh"),
    ("gbuffers_hand",                 "gbuffers_hand.vsh",                  "gbuffers_hand.fsh"),
    ("gbuffers_beaconbeam",           "gbuffers_emissive_overlay.vsh",      "gbuffers_beaconbeam.fsh"),
    ("gbuffers_spidereyes",           "gbuffers_emissive_overlay.vsh",      "gbuffers_spidereyes.fsh"),
    ("gbuffers_armor_glint",  "gbuffers_emissive_overlay.vsh","gbuffers_glint.fsh"),
    ("gbuffers_skybasic",     "gbuffers_skybasic.vsh",        "gbuffers_skybasic.fsh"),
    ("gbuffers_skytextured",  "gbuffers_skytextured.vsh",     "gbuffers_skytextured.fsh"),
    ("gbuffers_clouds",       "gbuffers_clouds.vsh",          "gbuffers_clouds.fsh"),
    ("gbuffers_textured",     "gbuffers_textured.vsh",        "gbuffers_textured.fsh"),
    ("gbuffers_textured_lit", "gbuffers_textured.vsh",        "gbuffers_textured.fsh"),
    ("gbuffers_weather",      "gbuffers_weather.vsh",         "gbuffers_weather.fsh"),
    ("gbuffers_basic",        "gbuffers_basic.vsh",           "gbuffers_basic.fsh"),
    ("deferred",              "fullscreen.vsh",               "deferred.fsh"),
    ("deferred1",             "fullscreen.vsh",               "deferred1.fsh"),
    ("deferred2",             "fullscreen.vsh",               "deferred2.fsh"),
    ("composite",             "fullscreen.vsh",               "composite.fsh"),
    ("composite1",            "fullscreen.vsh",               "composite1.fsh"),
    ("composite2",            "fullscreen.vsh",               "composite2.fsh"),
    ("composite3",            "fullscreen.vsh",               "composite3.fsh"),
    ("composite4",            "fullscreen.vsh",               "composite4.fsh"),
    ("composite5",            "fullscreen.vsh",               "composite5.fsh"),
    ("final",                 "fullscreen.vsh",               "final.fsh"),
]

DIMS = [
    (SHADERS,             "DIMENSION_OVERWORLD", True),
    (SHADERS / "world0",  "DIMENSION_OVERWORLD", True),
    (SHADERS / "world-1", "DIMENSION_NETHER",    False),
    (SHADERS / "world1",  "DIMENSION_END",       False),
]


def main() -> None:
    count = 0
    for folder, dim_macro, has_shadow in DIMS:
        folder.mkdir(parents=True, exist_ok=True)
        dim_progs = ([("shadow", "shadow.vsh", "shadow.fsh")] if has_shadow else []) + PROGRAMS
        for name, vsh_src, fsh_src in dim_progs:
            (folder / f"{name}.vsh").write_text(
                f'#version 330 compatibility\n#define {dim_macro}\n#include "/programs/{vsh_src}"\n',
                encoding="utf-8",
            )
            (folder / f"{name}.fsh").write_text(
                f'#version 330 compatibility\n#define {dim_macro}\n#include "/programs/{fsh_src}"\n',
                encoding="utf-8",
            )
            count += 2
    print(f"Generated {count} dimension wrapper entry files.")


if __name__ == "__main__":
    main()

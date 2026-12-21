#!/usr/bin/env python3
"""
SolisShader Static Validator
Checks:
  1. All #include directives resolve with zero missing files or cycles.
  2. All .vsh/.fsh entry programs declare #version 330 compatibility.
  3. Balanced #if/#ifdef/#ifndef ... #endif blocks and braces/parens.
  4. No legacy gl_FragColor / gl_FragData in fragment shaders.
  5. Every non-final .fsh has matching RENDERTARGETS count and layout(location=N) out declarations.
  6. Three-way consistency between shaders.properties, lib/settings.glsl, lang/zh_CN.lang, lang/en_US.lang.
  7. Consistency between block.properties IDs and lib/materials/block_ids.glsl constants.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SHADERS_DIR = ROOT / "shaders"


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"//.*", "", text)
    return text


def check_includes(errors: list[str]) -> None:
    shader_files = list(SHADERS_DIR.rglob("*.glsl")) + list(SHADERS_DIR.rglob("*.vsh")) + list(SHADERS_DIR.rglob("*.fsh"))
    graph: dict[Path, list[Path]] = {}

    for path in shader_files:
        content = path.read_text(encoding="utf-8")
        deps: list[Path] = []
        for lineno, line in enumerate(content.splitlines(), 1):
            m = re.match(r'^\s*#include\s+"([^"]+)"', line)
            if not m:
                continue
            inc = m.group(1)
            target = (SHADERS_DIR / inc.lstrip("/")) if inc.startswith("/") else (path.parent / inc)
            target = target.resolve()
            if not target.is_file():
                errors.append(f"[INCLUDE] {path.relative_to(ROOT)}:{lineno} -> missing '{inc}'")
            else:
                deps.append(target)
        graph[path.resolve()] = deps

    # Cycle detection
    visiting: set[Path] = set()
    visited: set[Path] = set()

    def dfs(node: Path, stack: list[Path]) -> None:
        visiting.add(node)
        for nxt in graph.get(node, []):
            if nxt in visiting:
                cycle = " -> ".join(str(p.relative_to(ROOT)) for p in stack[stack.index(nxt):] + [nxt])
                errors.append(f"[CYCLE] Include cycle detected: {cycle}")
            elif nxt not in visited:
                dfs(nxt, stack + [nxt])
        visiting.remove(node)
        visited.add(node)

    for node in graph:
        if node not in visited:
            dfs(node, [node])


def resolve_full_source(path: Path, seen: set[Path] | None = None) -> str:
    if seen is None:
        seen = set()
    p = path.resolve()
    if p in seen:
        return ""
    seen.add(p)
    out = []
    for line in p.read_text(encoding="utf-8").splitlines():
        m = re.match(r'^\s*#include\s+"([^"]+)"', line)
        if m:
            inc = m.group(1)
            target = (SHADERS_DIR / inc.lstrip("/")) if inc.startswith("/") else (p.parent / inc)
            if target.is_file():
                out.append(resolve_full_source(target, set(seen)))
        else:
            out.append(line)
    return "\n".join(out)


def check_glsl_syntax_and_targets(errors: list[str]) -> None:
    all_code = list(SHADERS_DIR.rglob("*.glsl")) + list(SHADERS_DIR.rglob("*.vsh")) + list(SHADERS_DIR.rglob("*.fsh"))

    for path in all_code:
        raw = path.read_text(encoding="utf-8")
        rel = path.relative_to(ROOT)

        # Check preprocessor #if / #endif balance per file
        depth = 0
        for lineno, line in enumerate(raw.splitlines(), 1):
            s = line.strip()
            if re.match(r"^#(if|ifdef|ifndef)\b", s):
                depth += 1
            elif re.match(r"^#endif\b", s):
                depth -= 1
                if depth < 0:
                    errors.append(f"[PREPROC] {rel}:{lineno} unexpected #endif")
        if depth != 0:
            errors.append(f"[PREPROC] {rel} unbalanced #if/#endif (depth={depth})")

        clean = strip_comments(raw)
        if clean.count("{") != clean.count("}"):
            errors.append(f"[BRACES] {rel} unbalanced '{{' ({clean.count('{')}) vs '}}' ({clean.count('}')})")
        if clean.count("(") != clean.count(")"):
            errors.append(f"[PARENS] {rel} unbalanced '(' ({clean.count('(')}) vs ')' ({clean.count(')')})")

        if path.suffix in (".vsh", ".fsh"):
            first_nonempty = next((l.strip() for l in raw.splitlines() if l.strip()), "")
            if not first_nonempty.startswith("#version 330 compatibility") and "programs" not in path.parts:
                errors.append(f"[VERSION] {rel} must start with '#version 330 compatibility', got: {first_nonempty}")
        if path.suffix == ".vsh":
            if re.search(r"\bftransform\s*\(", clean):
                errors.append(f"[LEGACY] {rel} uses ftransform() which fails Iris 1.12 Core Profile compilation")
            if path.name == "gbuffers_line.vsh":
                errors.append(f"[IRIS] {rel} must not use compatibility gbuffers_line.vsh (use gbuffers_basic instead)")

        if path.suffix == ".fsh":
            if re.search(r"\bgl_FragColor\b|\bgl_FragData\b", clean):
                errors.append(f"[LEGACY] {rel} uses legacy gl_FragColor/gl_FragData instead of layout(location=N) out")

            # For top-level / world* entry fragment shaders, check RENDERTARGETS vs layout(location=N) out
            if "programs" not in path.parts:
                full = resolve_full_source(path)
                rt_matches = re.findall(r"/\*\s*RENDERTARGETS\s*:\s*([0-9,\s]+)\*/", full)
                clean_full = strip_comments(full)
                out_locs = [int(x) for x in re.findall(r"layout\s*\(\s*location\s*=\s*(\d+)\s*\)\s*out\b", clean_full)]

                is_final = path.name == "final.fsh"
                if is_final:
                    if rt_matches:
                        errors.append(f"[TARGET] {rel} is final.fsh and must NOT declare RENDERTARGETS")
                    if out_locs != [0]:
                        errors.append(f"[TARGET] {rel} must declare exactly layout(location = 0) out, got {out_locs}")
                else:
                    if not rt_matches:
                        errors.append(f"[TARGET] {rel} missing /* RENDERTARGETS: ... */ directive")
                    else:
                        targets = [t.strip() for t in rt_matches[-1].split(",") if t.strip()]
                        expected_locs = list(range(len(targets)))
                        if sorted(set(out_locs)) != expected_locs or len(out_locs) != len(targets):
                            errors.append(
                                f"[TARGET] {rel} RENDERTARGETS={targets} (count {len(targets)}) "
                                f"does not match layout locations {out_locs}"
                            )


def check_options_and_lang(errors: list[str]) -> None:
    props_path = SHADERS_DIR / "shaders.properties"
    settings_path = SHADERS_DIR / "lib" / "settings.glsl"
    zh_path = SHADERS_DIR / "lang" / "zh_CN.lang"
    en_path = SHADERS_DIR / "lang" / "en_US.lang"

    for p in (props_path, settings_path, zh_path, en_path):
        if not p.is_file():
            errors.append(f"[MISSING] Required file missing: {p.relative_to(ROOT)}")
            return

    # Parse settings.glsl options
    settings_opts: dict[str, list[str]] = {}
    for line in settings_path.read_text(encoding="utf-8").splitlines():
        m_def = re.match(r"^\s*#define\s+([A-Za-z0-9_]+)\s+([^\s/]+)\s*//\s*\[([^\]]+)\]", line)
        m_const = re.match(r"^\s*const\s+(?:int|float|bool)\s+([A-Za-z0-9_]+)\s*=\s*([^;]+);\s*//\s*\[([^\]]+)\]", line)
        m = m_def or m_const
        if m:
            name, default_val, vals = m.group(1), m.group(2).strip(), m.group(3).split()
            settings_opts[name] = vals
            if default_val not in vals:
                errors.append(f"[OPTION] settings.glsl: {name} default '{default_val}' not in choices {vals}")

    # Parse shaders.properties screens & profiles
    props_text = props_path.read_text(encoding="utf-8")
    screens: set[str] = set()
    profiles: set[str] = set()
    referenced_opts: set[str] = set()

    for line in props_text.splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = [x.strip() for x in line.split("=", 1)]
        if k.startswith("profile."):
            profiles.add(k.split(".", 1)[1])
            for token in v.split():
                if ":" in token:
                    opt, val = token.split(":", 1)
                    referenced_opts.add(opt)
                    if opt not in settings_opts:
                        errors.append(f"[PROFILE] {k} references unknown option '{opt}'")
                    elif val not in settings_opts[opt]:
                        errors.append(f"[PROFILE] {k} sets {opt}={val}, not in {settings_opts[opt]}")
        elif k == "screen" or k.startswith("screen."):
            if k.startswith("screen."):
                screens.add(k.split(".", 1)[1])
            for token in v.split():
                if token.startswith("[") and token.endswith("]"):
                    screens.add(token[1:-1])
                elif token.startswith("<") and token.endswith(">"):
                    continue
                else:
                    referenced_opts.add(token)
                    if token not in settings_opts:
                        errors.append(f"[SCREEN] {k} references unknown option '{token}'")

    for opt in settings_opts:
        if opt not in referenced_opts:
            errors.append(f"[OPTION] settings.glsl option '{opt}' is never exposed in shaders.properties")

    # Parse lang files
    for lang_path in (zh_path, en_path):
        keys: set[str] = set()
        for line in lang_path.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            keys.add(line.split("=", 1)[0].strip())

        rel = lang_path.relative_to(ROOT)
        for prof in profiles:
            if f"profile.{prof}" not in keys:
                errors.append(f"[LANG] {rel} missing profile.{prof}")
        for scr in screens:
            if f"screen.{scr}" not in keys:
                errors.append(f"[LANG] {rel} missing screen.{scr}")
        for opt, vals in settings_opts.items():
            if f"option.{opt}" not in keys:
                errors.append(f"[LANG] {rel} missing option.{opt}")
            for val in vals:
                if f"value.{opt}.{val}" not in keys:
                    errors.append(f"[LANG] {rel} missing value.{opt}.{val}")


def check_block_ids(errors: list[str]) -> None:
    bp_path = SHADERS_DIR / "block.properties"
    bi_path = SHADERS_DIR / "lib" / "materials" / "block_ids.glsl"
    if not bp_path.is_file() or not bi_path.is_file():
        errors.append("[BLOCK_ID] Missing block.properties or lib/materials/block_ids.glsl")
        return

    prop_ids = set(re.findall(r"^\s*block\.(\d+)\s*=", bp_path.read_text(encoding="utf-8"), flags=re.M))
    glsl_ids = set(re.findall(r"^\s*#define\s+MC_BLOCK_[A-Z0-9_]+\s+(\d+)", bi_path.read_text(encoding="utf-8"), flags=re.M))

    missing_in_glsl = prop_ids - glsl_ids
    missing_in_props = glsl_ids - prop_ids
    if missing_in_glsl:
        errors.append(f"[BLOCK_ID] IDs in block.properties missing from block_ids.glsl: {sorted(missing_in_glsl)}")
    if missing_in_props:
        errors.append(f"[BLOCK_ID] IDs in block_ids.glsl missing from block.properties: {sorted(missing_in_props)}")


def check_custom_textures(errors: list[str]) -> None:
    import json

    props_path = SHADERS_DIR / "shaders.properties"
    if not props_path.is_file():
        return
    checked: set[str] = set()
    for line in props_path.read_text(encoding="utf-8").splitlines():
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        m = re.match(r"^texture\.[^=]+\.colortex\d+\s*=\s*(\S+\.dat)\b", s)
        if not m:
            continue
        rel_tex = m.group(1)
        if rel_tex in checked:
            continue
        checked.add(rel_tex)
        tex_path = SHADERS_DIR / rel_tex
        if not tex_path.is_file():
            errors.append(f"[TEXTURE] Missing custom texture: {rel_tex}")
            continue
        mcmeta_path = tex_path.with_name(tex_path.name + ".mcmeta")
        if not mcmeta_path.is_file():
            errors.append(f"[TEXTURE] Missing .mcmeta (Iris defaults to CLAMP+NEAREST): {rel_tex}.mcmeta")
            continue
        try:
            meta = json.loads(mcmeta_path.read_text(encoding="utf-8"))
            tcfg = meta.get("texture", {})
            if tcfg.get("blur") is not True or tcfg.get("clamp") is not False:
                errors.append(f"[TEXTURE] {rel_tex}.mcmeta must set blur:true and clamp:false, got {tcfg}")
        except Exception as exc:
            errors.append(f"[TEXTURE] Invalid JSON in {rel_tex}.mcmeta: {exc}")


def main() -> int:
    errors: list[str] = []
    check_includes(errors)
    check_glsl_syntax_and_targets(errors)
    check_options_and_lang(errors)
    check_block_ids(errors)
    check_custom_textures(errors)

    shader_count = len(list(SHADERS_DIR.rglob("*.glsl"))) + len(list(SHADERS_DIR.rglob("*.vsh"))) + len(list(SHADERS_DIR.rglob("*.fsh")))
    if errors:
        print(f"VALIDATION FAILED ({len(errors)} error(s) across {shader_count} shader files):")
        for err in errors:
            print("  -", err)
        return 1

    print(f"VALIDATION PASSED: {shader_count} shader files, 0 errors.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

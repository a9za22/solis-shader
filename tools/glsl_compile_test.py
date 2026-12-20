#!/usr/bin/env python3
"""
Real GPU GLSL Compiler & Linker Verification Harness (Windows OpenGL via ctypes)
Creates a hidden Win32 OpenGL context on the local GPU driver (NVIDIA RTX 4070),
expands Iris #include directives, injects profile/style overrides, and compiles +
links every shader program pair (.vsh + .fsh) across Overworld, Nether, and End!
"""

from __future__ import annotations

import ctypes
from ctypes import wintypes
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SHADERS = ROOT / "shaders"

# OpenGL constants
GL_FRAGMENT_SHADER = 0x8B30
GL_VERTEX_SHADER = 0x8B31
GL_COMPILE_STATUS = 0x8B81
GL_LINK_STATUS = 0x8B82
GL_INFO_LOG_LENGTH = 0x8B84
GL_VENDOR = 0x1F00
GL_RENDERER = 0x1F01
GL_VERSION = 0x1F02


class PIXELFORMATDESCRIPTOR(ctypes.Structure):
    _fields_ = [
        ("nSize", wintypes.WORD),
        ("nVersion", wintypes.WORD),
        ("dwFlags", wintypes.DWORD),
        ("iPixelType", wintypes.BYTE),
        ("cColorBits", wintypes.BYTE),
        ("cRedBits", wintypes.BYTE),
        ("cRedShift", wintypes.BYTE),
        ("cGreenBits", wintypes.BYTE),
        ("cGreenShift", wintypes.BYTE),
        ("cBlueBits", wintypes.BYTE),
        ("cBlueShift", wintypes.BYTE),
        ("cAlphaBits", wintypes.BYTE),
        ("cAlphaShift", wintypes.BYTE),
        ("cAccumBits", wintypes.BYTE),
        ("cAccumRedBits", wintypes.BYTE),
        ("cAccumGreenBits", wintypes.BYTE),
        ("cAccumBlueBits", wintypes.BYTE),
        ("cAccumAlphaBits", wintypes.BYTE),
        ("cDepthBits", wintypes.BYTE),
        ("cStencilBits", wintypes.BYTE),
        ("cAuxBuffers", wintypes.BYTE),
        ("iLayerType", wintypes.BYTE),
        ("bReserved", wintypes.BYTE),
        ("dwLayerMask", wintypes.DWORD),
        ("dwVisibleMask", wintypes.DWORD),
        ("dwDamageMask", wintypes.DWORD),
    ]


class GLContext:
    def __init__(self) -> None:
        self.user32 = ctypes.windll.user32
        self.gdi32 = ctypes.windll.gdi32
        self.opengl32 = ctypes.windll.opengl32

        self.user32.CreateWindowExW.restype = wintypes.HWND
        self.user32.GetDC.argtypes = [wintypes.HWND]
        self.user32.GetDC.restype = wintypes.HDC
        self.user32.ReleaseDC.argtypes = [wintypes.HWND, wintypes.HDC]
        self.user32.DestroyWindow.argtypes = [wintypes.HWND]
        self.gdi32.ChoosePixelFormat.argtypes = [wintypes.HDC, ctypes.POINTER(PIXELFORMATDESCRIPTOR)]
        self.gdi32.ChoosePixelFormat.restype = ctypes.c_int
        self.gdi32.SetPixelFormat.argtypes = [wintypes.HDC, ctypes.c_int, ctypes.POINTER(PIXELFORMATDESCRIPTOR)]
        self.gdi32.SetPixelFormat.restype = wintypes.BOOL
        self.opengl32.wglCreateContext.argtypes = [wintypes.HDC]
        self.opengl32.wglCreateContext.restype = wintypes.HANDLE
        self.opengl32.wglMakeCurrent.argtypes = [wintypes.HDC, wintypes.HANDLE]
        self.opengl32.wglMakeCurrent.restype = wintypes.BOOL
        self.opengl32.wglDeleteContext.argtypes = [wintypes.HANDLE]
        self.opengl32.wglDeleteContext.restype = wintypes.BOOL
        self.opengl32.wglGetProcAddress.argtypes = [ctypes.c_char_p]
        self.opengl32.wglGetProcAddress.restype = ctypes.c_void_p
        self.opengl32.glGetString.restype = ctypes.c_char_p

        self.hwnd = self.user32.CreateWindowExW(
            0, "STATIC", "SolisGLCheck", 0, 0, 0, 64, 64, 0, 0, 0, 0
        )
        if not self.hwnd:
            raise RuntimeError("Failed to create hidden Win32 window")

        self.hdc = self.user32.GetDC(self.hwnd)
        pfd = PIXELFORMATDESCRIPTOR()
        pfd.nSize = ctypes.sizeof(PIXELFORMATDESCRIPTOR)
        pfd.nVersion = 1
        pfd.dwFlags = 0x00000004 | 0x00000020 | 0x00000001  # DRAW_TO_WINDOW | SUPPORT_OPENGL | DOUBLEBUFFER
        pfd.iPixelType = 0
        pfd.cColorBits = 32
        pfd.cDepthBits = 24

        fmt = self.gdi32.ChoosePixelFormat(self.hdc, ctypes.byref(pfd))
        if not fmt or not self.gdi32.SetPixelFormat(self.hdc, fmt, ctypes.byref(pfd)):
            raise RuntimeError("Failed to set OpenGL pixel format")

        self.hglrc = self.opengl32.wglCreateContext(self.hdc)
        if not self.hglrc or not self.opengl32.wglMakeCurrent(self.hdc, self.hglrc):
            raise RuntimeError("Failed to create/activate WGL context")

        def proc(name: bytes, restype, *argtypes):
            addr = self.opengl32.wglGetProcAddress(name)
            if not addr:
                raise RuntimeError(f"Missing OpenGL entry point: {name.decode()}")
            return ctypes.WINFUNCTYPE(restype, *argtypes)(addr)

        self.glCreateShader = proc(b"glCreateShader", ctypes.c_uint, ctypes.c_uint)
        self.glShaderSource = proc(
            b"glShaderSource", None, ctypes.c_uint, ctypes.c_int,
            ctypes.POINTER(ctypes.c_char_p), ctypes.POINTER(ctypes.c_int)
        )
        self.glCompileShader = proc(b"glCompileShader", None, ctypes.c_uint)
        self.glGetShaderiv = proc(b"glGetShaderiv", None, ctypes.c_uint, ctypes.c_uint, ctypes.POINTER(ctypes.c_int))
        self.glGetShaderInfoLog = proc(
            b"glGetShaderInfoLog", None, ctypes.c_uint, ctypes.c_int,
            ctypes.POINTER(ctypes.c_int), ctypes.c_char_p
        )
        self.glDeleteShader = proc(b"glDeleteShader", None, ctypes.c_uint)
        self.glCreateProgram = proc(b"glCreateProgram", ctypes.c_uint)
        self.glAttachShader = proc(b"glAttachShader", None, ctypes.c_uint, ctypes.c_uint)
        self.glLinkProgram = proc(b"glLinkProgram", None, ctypes.c_uint)
        self.glGetProgramiv = proc(b"glGetProgramiv", None, ctypes.c_uint, ctypes.c_uint, ctypes.POINTER(ctypes.c_int))
        self.glGetProgramInfoLog = proc(
            b"glGetProgramInfoLog", None, ctypes.c_uint, ctypes.c_int,
            ctypes.POINTER(ctypes.c_int), ctypes.c_char_p
        )
        self.glDeleteProgram = proc(b"glDeleteProgram", None, ctypes.c_uint)

    def info(self) -> str:
        vendor = (self.opengl32.glGetString(GL_VENDOR) or b"").decode(errors="replace")
        renderer = (self.opengl32.glGetString(GL_RENDERER) or b"").decode(errors="replace")
        version = (self.opengl32.glGetString(GL_VERSION) or b"").decode(errors="replace")
        return f"{vendor} | {renderer} | OpenGL {version}"

    def compile_shader(self, src: str, stage: int) -> tuple[int, bool, str]:
        sh = self.glCreateShader(stage)
        data = src.encode("utf-8")
        c_str = ctypes.c_char_p(data)
        c_len = ctypes.c_int(len(data))
        self.glShaderSource(sh, 1, ctypes.byref(c_str), ctypes.byref(c_len))
        self.glCompileShader(sh)
        status = ctypes.c_int(0)
        self.glGetShaderiv(sh, GL_COMPILE_STATUS, ctypes.byref(status))
        log_len = ctypes.c_int(0)
        self.glGetShaderiv(sh, GL_INFO_LOG_LENGTH, ctypes.byref(log_len))
        log = ""
        if log_len.value > 1:
            buf = ctypes.create_string_buffer(log_len.value)
            self.glGetShaderInfoLog(sh, log_len.value, None, buf)
            log = buf.value.decode(errors="replace").strip()
        return sh, bool(status.value), log

    def compile_and_link(self, vsh_src: str, fsh_src: str) -> tuple[bool, str]:
        vs, v_ok, v_log = self.compile_shader(vsh_src, GL_VERTEX_SHADER)
        fs, f_ok, f_log = self.compile_shader(fsh_src, GL_FRAGMENT_SHADER)
        if not v_ok or not f_ok:
            msgs = []
            if not v_ok:
                msgs.append(f"[VSH ERROR]\n{v_log}")
            if not f_ok:
                msgs.append(f"[FSH ERROR]\n{f_log}")
            self.glDeleteShader(vs)
            self.glDeleteShader(fs)
            return False, "\n".join(msgs)

        prog = self.glCreateProgram()
        self.glAttachShader(prog, vs)
        self.glAttachShader(prog, fs)
        self.glLinkProgram(prog)
        status = ctypes.c_int(0)
        self.glGetProgramiv(prog, GL_LINK_STATUS, ctypes.byref(status))
        log_len = ctypes.c_int(0)
        self.glGetProgramiv(prog, GL_INFO_LOG_LENGTH, ctypes.byref(log_len))
        p_log = ""
        if log_len.value > 1:
            buf = ctypes.create_string_buffer(log_len.value)
            self.glGetProgramInfoLog(prog, log_len.value, None, buf)
            p_log = buf.value.decode(errors="replace").strip()

        self.glDeleteProgram(prog)
        self.glDeleteShader(vs)
        self.glDeleteShader(fs)
        if not status.value:
            return False, f"[LINK ERROR]\n{p_log}"
        return True, ""

    def close(self) -> None:
        self.opengl32.wglMakeCurrent(0, 0)
        self.opengl32.wglDeleteContext(self.hglrc)
        self.user32.ReleaseDC(self.hwnd, self.hdc)
        self.user32.DestroyWindow(self.hwnd)


def expand_includes(path: Path, overrides: dict[str, str], seen: set[Path] | None = None) -> str:
    if seen is None:
        seen = set()
    p = path.resolve()
    if p in seen:
        return ""
    seen.add(p)
    lines = []
    for line in p.read_text(encoding="utf-8").splitlines():
        m = re.match(r'^\s*#include\s+"([^"]+)"', line)
        if m:
            inc = m.group(1)
            target = (SHADERS / inc.lstrip("/")) if inc.startswith("/") else (p.parent / inc)
            lines.append(expand_includes(target, overrides, seen))
            continue

        # Apply Iris profile/option overrides to settings.glsl lines
        if p.name == "settings.glsl":
            m_def = re.match(r"^(\s*#define\s+)([A-Za-z0-9_]+)(\s+)([^\s/]+)(.*)$", line)
            if m_def and m_def.group(2) in overrides:
                line = f"{m_def.group(1)}{m_def.group(2)}{m_def.group(3)}{overrides[m_def.group(2)]}{m_def.group(5)}"
            else:
                m_const = re.match(r"^(\s*const\s+(?:int|float|bool)\s+)([A-Za-z0-9_]+)(\s*=\s*)([^;]+)(;.*)$", line)
                if m_const and m_const.group(2) in overrides:
                    line = f"{m_const.group(1)}{m_const.group(2)}{m_const.group(3)}{overrides[m_const.group(2)]}{m_const.group(5)}"

        lines.append(line)
    return "\n".join(lines)


def parse_profiles() -> dict[str, dict[str, str]]:
    profiles: dict[str, dict[str, str]] = {}
    for line in (SHADERS / "shaders.properties").read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line.startswith("profile.") and "=" in line:
            k, v = line.split("=", 1)
            name = k.split(".", 1)[1].strip()
            opts = {}
            for tok in v.split():
                if ":" in tok:
                    ok, ov = tok.split(":", 1)
                    opts[ok.strip()] = ov.strip()
            profiles[name] = opts
    return profiles


def main() -> int:
    ctx = GLContext()
    print(f"GPU Context: {ctx.info()}")

    profiles = parse_profiles()
    # Test matrix:
    # - All 3 dimensions (world0, world-1, world1) under HIGH profile
    # - world0 under LOW, MEDIUM, ULTRA profiles
    # - world0 final/deferred1/composite under all 4 COLOR_STYLE values
    test_cases: list[tuple[str, Path, dict[str, str]]] = [
        ("world0 [HIGH / Style 0]", SHADERS / "world0", dict(profiles["HIGH"], COLOR_STYLE="0")),
        ("world-1 [HIGH / Style 0]", SHADERS / "world-1", dict(profiles["HIGH"], COLOR_STYLE="0")),
        ("world1 [HIGH / Style 0]", SHADERS / "world1", dict(profiles["HIGH"], COLOR_STYLE="0")),
        ("world0 [LOW / Style 1]", SHADERS / "world0", dict(profiles["LOW"], COLOR_STYLE="1")),
        ("world0 [MEDIUM / Style 2]", SHADERS / "world0", dict(profiles["MEDIUM"], COLOR_STYLE="2")),
        ("world0 [ULTRA / Style 3]", SHADERS / "world0", dict(profiles["ULTRA"], COLOR_STYLE="3")),
    ]

    total_programs = 0
    failures: list[str] = []

    try:
        for label, dim_dir, overrides in test_cases:
            vsh_files = sorted(dim_dir.glob("*.vsh"))
            passed = 0
            for vsh in vsh_files:
                fsh = vsh.with_suffix(".fsh")
                if not fsh.is_file():
                    continue
                total_programs += 1
                v_src = expand_includes(vsh, overrides)
                f_src = expand_includes(fsh, overrides)
                ok, err = ctx.compile_and_link(v_src, f_src)
                if ok:
                    passed += 1
                else:
                    failures.append(f"=== {label} :: {vsh.stem} ===\n{err}")
            print(f"  {label}: {passed}/{len(vsh_files)} programs compiled & linked OK")
    finally:
        ctx.close()

    if failures:
        print(f"\nGLSL COMPILE/LINK FAILED ({len(failures)} / {total_programs} programs):")
        for f in failures:
            print(f)
        return 1

    print(f"\nALL {total_programs} SHADER PROGRAM BUILDS COMPILED & LINKED CLEANLY ON REAL GPU DRIVER!")
    return 0


if __name__ == "__main__":
    sys.exit(main())

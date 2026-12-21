#!/usr/bin/env python3
"""
Offscreen RTX 4070 OpenGL GPU Preview Renderer (v1.6.0 — Overworld + End Black Hole + Nether!)
Loads real cloud_shape3d.dat (64^3), cloud_detail3d.dat (32^3), cloud_weather2d.dat (256^2)
and renders Overworld Noon, Overworld Sunset, End Gravitational Black Hole, and Nether Skies!
"""

from __future__ import annotations

import ctypes
import random
import struct
import zlib
from pathlib import Path

from glsl_compile_test import GLContext, expand_includes, SHADERS

OUT_DIR = Path(r"C:\Users\1\.gemini\antigravity\brain\f06adbb6-6d53-4fda-b829-16bbda3ce020\scratch")


def write_png(path: Path, w: int, h: int, rgb_bytes: bytes) -> None:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    rows = []
    stride = w * 3
    for y in range(h - 1, -1, -1):
        rows.append(b"\x00" + rgb_bytes[y * stride:(y + 1) * stride])
    raw = b"".join(rows)
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 6))
    png += chunk(b"IEND", b"")
    path.write_bytes(png)


def main() -> None:
    W, H = 960, 540
    ctx = GLContext()
    print("GPU:", ctx.info())

    gl = ctx.opengl32
    def proc(name: bytes, restype, *argtypes):
        return ctypes.WINFUNCTYPE(restype, *argtypes)(gl.wglGetProcAddress(name))

    glGenFramebuffers = proc(b"glGenFramebuffers", None, ctypes.c_int, ctypes.POINTER(ctypes.c_uint))
    glBindFramebuffer = proc(b"glBindFramebuffer", None, ctypes.c_uint, ctypes.c_uint)
    glFramebufferTexture2D = proc(b"glFramebufferTexture2D", None, ctypes.c_uint, ctypes.c_uint, ctypes.c_uint, ctypes.c_uint, ctypes.c_int)
    glUseProgram = proc(b"glUseProgram", None, ctypes.c_uint)
    glGetUniformLocation = proc(b"glGetUniformLocation", ctypes.c_int, ctypes.c_uint, ctypes.c_char_p)
    glUniform1i = proc(b"glUniform1i", None, ctypes.c_int, ctypes.c_int)
    glUniform1f = proc(b"glUniform1f", None, ctypes.c_int, ctypes.c_float)
    glUniform3f = proc(b"glUniform3f", None, ctypes.c_int, ctypes.c_float, ctypes.c_float, ctypes.c_float)
    glActiveTexture = proc(b"glActiveTexture", None, ctypes.c_uint)
    glTexImage3D = proc(
        b"glTexImage3D", None, ctypes.c_uint, ctypes.c_int, ctypes.c_int,
        ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_uint, ctypes.c_uint, ctypes.c_void_p
    )
    glGenVertexArrays = proc(b"glGenVertexArrays", None, ctypes.c_int, ctypes.POINTER(ctypes.c_uint))
    glBindVertexArray = proc(b"glBindVertexArray", None, ctypes.c_uint)

    def bind_tex2d(unit: int, size: int, data: bytes) -> None:
        tex = ctypes.c_uint(0)
        gl.glGenTextures(1, ctypes.byref(tex))
        glActiveTexture(0x84C0 + unit)
        gl.glBindTexture(0x0DE1, tex.value)
        gl.glTexParameteri(0x0DE1, 0x2800, 0x2601)
        gl.glTexParameteri(0x0DE1, 0x2801, 0x2601)
        gl.glTexParameteri(0x0DE1, 0x2802, 0x2901)
        gl.glTexParameteri(0x0DE1, 0x2803, 0x2901)
        gl.glTexImage2D(0x0DE1, 0, 0x8058, size, size, 0, 0x1908, 0x1401, data)

    def bind_tex3d(unit: int, path: Path, size: int) -> None:
        tex = ctypes.c_uint(0)
        gl.glGenTextures(1, ctypes.byref(tex))
        glActiveTexture(0x84C0 + unit)
        gl.glBindTexture(0x806F, tex.value)
        gl.glTexParameteri(0x806F, 0x2800, 0x2601)
        gl.glTexParameteri(0x806F, 0x2801, 0x2601)
        gl.glTexParameteri(0x806F, 0x2802, 0x2901)
        gl.glTexParameteri(0x806F, 0x2803, 0x2901)
        gl.glTexParameteri(0x806F, 0x8072, 0x2901)
        glTexImage3D(0x806F, 0, 0x8058, size, size, size, 0, 0x1908, 0x1401, path.read_bytes())

    rng = random.Random(42)
    bind_tex2d(0, 256, bytes(rng.randint(0, 255) for _ in range(256 * 256 * 4)))
    bind_tex3d(1, SHADERS / "textures/cloud_shape3d.dat", 64)
    bind_tex3d(2, SHADERS / "textures/cloud_detail3d.dat", 32)
    bind_tex2d(3, 256, (SHADERS / "textures/cloud_weather2d.dat").read_bytes())

    color_tex = ctypes.c_uint(0)
    gl.glGenTextures(1, ctypes.byref(color_tex))
    glActiveTexture(0x84C4)
    gl.glBindTexture(0x0DE1, color_tex.value)
    gl.glTexImage2D(0x0DE1, 0, 0x8058, W, H, 0, 0x1908, 0x1401, None)
    fbo = ctypes.c_uint(0)
    glGenFramebuffers(1, ctypes.byref(fbo))
    glBindFramebuffer(0x8D40, fbo.value)
    glFramebufferTexture2D(0x8D40, 0x8CE0, 0x0DE1, color_tex.value, 0)

    vsh_src = """#version 330 core
out vec2 vUV;
void main() {
    vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
    vUV = p;
    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}
"""
    clouds_inc = expand_includes(SHADERS / "lib/atmosphere/clouds.glsl", {"COLOR_STYLE": "0", "CLOUD_QUALITY": "2", "VOLUMETRIC_CLOUDS": "2"})
    end_inc = expand_includes(SHADERS / "lib/atmosphere/end_sky.glsl", {"END_BLACKHOLE": "1", "END_NEBULA_BRIGHTNESS": "1.0"})
    nether_inc = expand_includes(SHADERS / "lib/atmosphere/nether_env.glsl", {"NETHER_BIOME_ADAPT": "1"})
    tonemap_inc = expand_includes(SHADERS / "lib/post/tonemap.glsl", {"COLOR_STYLE": "0"})

    fsh_src = f"""#version 330 core
in vec2 vUV;
out vec4 fragColor;
uniform sampler2D noisetex;
uniform sampler3D colortex9;
uniform sampler3D colortex10;
uniform sampler2D colortex11;
uniform vec3 uSunDir;
uniform float uTime;
uniform int uMode;

{clouds_inc}
{end_inc}
{nether_inc}
{tonemap_inc}

void main() {{
    vec2 ndc = vUV * 2.0 - 1.0;
    float aspect = float({W}) / float({H});
    vec3 rd = normalize(vec3(ndc.x * aspect * 0.78, ndc.y * 0.78 + 0.34, -1.0));
    vec3 hdr;

    if (uMode == 0) {{
        vec3 sunDir = normalize(uSunDir);
        vec3 sky = evaluateOverworldSky(rd, sunDir, -sunDir, 0.0, uTime, true);
        vec4 clouds = renderVolumetricClouds(noisetex, colortex11, colortex9, colortex10, rd, vec3(0.0, 64.0, 0.0), sunDir, -sunDir, 4000.0, uTime, 0.0, gl_FragCoord.xy, 1);
        hdr = sky * clouds.a + clouds.rgb;
    }} else if (uMode == 1) {{
        // Aim directly toward the End Black Hole!
        vec3 bhDir = normalize(END_BH_DIR);
        vec3 right = normalize(cross(bhDir, vec3(0.0, 1.0, 0.0)));
        vec3 up    = normalize(cross(right, bhDir));
        vec3 endRd = normalize(bhDir + right * (ndc.x * aspect * 0.55) + up * (ndc.y * 0.55));
        hdr = evaluateEndSky(colortex11, endRd, uTime);
    }} else {{
        hdr = evaluateNetherSky(colortex11, rd, vec3(0.28, 0.05, 0.03), uTime);
    }}

    vec3 ldr = applySolisColorGrade(hdr, uMode == 1 ? 1.25 : 1.0);
    fragColor = vec4(linearToSrgb(ldr), 1.0);
}}
"""
    vs, v_ok, v_log = ctx.compile_shader(vsh_src, 0x8B31)
    fs, f_ok, f_log = ctx.compile_shader(fsh_src, 0x8B30)
    if not v_ok or not f_ok:
        raise RuntimeError(f"Compile failed:\nVSH:{v_log}\nFSH:{f_log}")

    prog = ctx.glCreateProgram()
    ctx.glAttachShader(prog, vs)
    ctx.glAttachShader(prog, fs)
    ctx.glLinkProgram(prog)
    glUseProgram(prog)

    vao = ctypes.c_uint(0)
    glGenVertexArrays(1, ctypes.byref(vao))
    glBindVertexArray(vao.value)

    glUniform1i(glGetUniformLocation(prog, b"noisetex"), 0)
    glUniform1i(glGetUniformLocation(prog, b"colortex9"), 1)
    glUniform1i(glGetUniformLocation(prog, b"colortex10"), 2)
    glUniform1i(glGetUniformLocation(prog, b"colortex11"), 3)
    gl.glViewport(0, 0, W, H)

    scenes = [
        ("v16_overworld_noon.png",   0, (0.32, 0.68, -0.66), 14.0),
        ("v16_overworld_sunset.png", 0, (0.18, 0.07, -0.98), 14.0),
        ("v16_end_blackhole.png",    1, (0.0,  1.0,   0.0),  14.0),
        ("v16_nether_sky.png",       2, (0.0,  1.0,   0.0),  14.0),
    ]

    buf = (ctypes.c_ubyte * (W * H * 3))()
    for fname, mode, sun, t in scenes:
        glUniform1i(glGetUniformLocation(prog, b"uMode"), mode)
        glUniform3f(glGetUniformLocation(prog, b"uSunDir"), *sun)
        glUniform1f(glGetUniformLocation(prog, b"uTime"), t)
        gl.glDrawArrays(0x0004, 0, 3)
        gl.glFinish()
        gl.glPixelStorei(0x0D05, 1)
        gl.glReadPixels(0, 0, W, H, 0x1907, 0x1401, buf)
        out_p = OUT_DIR / fname
        write_png(out_p, W, H, bytes(buf))
        print("Rendered", out_p)

    ctx.close()


if __name__ == "__main__":
    main()

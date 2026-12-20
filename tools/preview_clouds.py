#!/usr/bin/env python3
"""
Offscreen RTX 4070 OpenGL GPU Cloud & Sky Preview Renderer
Compiles the REAL SolisShader sky_overworld.glsl + clouds.glsl + tonemap.glsl
on the local NVIDIA OpenGL 4.6 driver and renders Noon / Sunset / Night sky domes
to PNG so we can visually inspect actual cloud geometry before deploying to MC!
"""

from __future__ import annotations

import ctypes
from ctypes import wintypes
import math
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
    # OpenGL glReadPixels is bottom-up -> flip vertically
    for y in range(h - 1, -1, -1):
        rows.append(b"\x00" + rgb_bytes[y * stride:(y + 1) * stride])
    raw = b"".join(rows)
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 6))
    png += chunk(b"IEND", b"")
    path.write_bytes(png)


def main() -> None:
    W, H = 800, 450
    ctx = GLContext()
    print("GPU:", ctx.info())

    gl = ctx.opengl32
    def proc(name: bytes, restype, *argtypes):
        addr = gl.wglGetProcAddress(name)
        return ctypes.WINFUNCTYPE(restype, *argtypes)(addr)

    glGenFramebuffers = proc(b"glGenFramebuffers", None, ctypes.c_int, ctypes.POINTER(ctypes.c_uint))
    glBindFramebuffer = proc(b"glBindFramebuffer", None, ctypes.c_uint, ctypes.c_uint)
    glFramebufferTexture2D = proc(b"glFramebufferTexture2D", None, ctypes.c_uint, ctypes.c_uint, ctypes.c_uint, ctypes.c_uint, ctypes.c_int)
    glUseProgram = proc(b"glUseProgram", None, ctypes.c_uint)
    glGetUniformLocation = proc(b"glGetUniformLocation", ctypes.c_int, ctypes.c_uint, ctypes.c_char_p)
    glUniform1i = proc(b"glUniform1i", None, ctypes.c_int, ctypes.c_int)
    glUniform1f = proc(b"glUniform1f", None, ctypes.c_int, ctypes.c_float)
    glUniform3f = proc(b"glUniform3f", None, ctypes.c_int, ctypes.c_float, ctypes.c_float, ctypes.c_float)
    glActiveTexture = proc(b"glActiveTexture", None, ctypes.c_uint)
    glGenVertexArrays = proc(b"glGenVertexArrays", None, ctypes.c_int, ctypes.POINTER(ctypes.c_uint))
    glBindVertexArray = proc(b"glBindVertexArray", None, ctypes.c_uint)

    # Create 256x256 random tileable noisetex identical to Iris's built-in noisetex
    rng = random.Random(42)
    noise_data = bytes(rng.randint(0, 255) for _ in range(256 * 256 * 4))
    noise_tex = ctypes.c_uint(0)
    gl.glGenTextures(1, ctypes.byref(noise_tex))
    glActiveTexture(0x84C0)
    gl.glBindTexture(0x0DE1, noise_tex.value)
    gl.glTexParameteri(0x0DE1, 0x2800, 0x2601)  # MAG LINEAR
    gl.glTexParameteri(0x0DE1, 0x2801, 0x2601)  # MIN LINEAR
    gl.glTexParameteri(0x0DE1, 0x2802, 0x2901)  # WRAP_S REPEAT
    gl.glTexParameteri(0x0DE1, 0x2803, 0x2901)  # WRAP_T REPEAT
    gl.glTexImage2D(0x0DE1, 0, 0x8058, 256, 256, 0, 0x1908, 0x1401, noise_data)

    # Create offscreen color FBO
    color_tex = ctypes.c_uint(0)
    gl.glGenTextures(1, ctypes.byref(color_tex))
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
    # Include REAL SolisShader clouds.glsl + tonemap.glsl
    clouds_inc = expand_includes(SHADERS / "lib/atmosphere/clouds.glsl", {"COLOR_STYLE": "0", "CLOUD_QUALITY": "2", "VOLUMETRIC_CLOUDS": "2"})
    tonemap_inc = expand_includes(SHADERS / "lib/post/tonemap.glsl", {"COLOR_STYLE": "0"})

    fsh_src = f"""#version 330 core
in vec2 vUV;
out vec4 fragColor;
uniform sampler2D noisetex;
uniform vec3 uSunDir;
uniform float uTime;
uniform float uRain;

{clouds_inc}
{tonemap_inc}

void main() {{
    // Wide-angle camera pitched slightly upward (+22 deg) looking across sky & clouds
    vec2 ndc = vUV * 2.0 - 1.0;
    float aspect = float({W}) / float({H});
    vec3 rd = normalize(vec3(ndc.x * aspect * 0.85, ndc.y * 0.85 + 0.36, -1.0));
    vec3 sunDir = normalize(uSunDir);
    vec3 moonDir = -sunDir;

    vec3 sky = evaluateOverworldSky(rd, sunDir, moonDir, uRain, uTime, true);
    vec4 clouds = renderVolumetricClouds(noisetex, rd, vec3(0.0, 64.0, 0.0), sunDir, moonDir, 4000.0, uTime, uRain, gl_FragCoord.xy, 1);
    vec3 hdr = sky * clouds.a + clouds.rgb;
    vec3 ldr = applySolisColorGrade(hdr, 1.0);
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

    glActiveTexture(0x84C0)
    gl.glBindTexture(0x0DE1, noise_tex.value)
    glUniform1i(glGetUniformLocation(prog, b"noisetex"), 0)
    gl.glViewport(0, 0, W, H)

    scenes = [
        ("cloud_preview_noon.png",   (0.35, 0.65, -0.68), 10.0, 0.0),
        ("cloud_preview_sunset.png", (0.20, 0.08, -0.97), 10.0, 0.0),
        ("cloud_preview_night.png",  (0.30, -0.45, -0.84), 10.0, 0.0),
    ]

    buf = (ctypes.c_ubyte * (W * H * 3))()
    for fname, sun, t, rain in scenes:
        glUniform3f(glGetUniformLocation(prog, b"uSunDir"), *sun)
        glUniform1f(glGetUniformLocation(prog, b"uTime"), t)
        glUniform1f(glGetUniformLocation(prog, b"uRain"), rain)
        gl.glDrawArrays(0x0004, 0, 3)
        gl.glFinish()
        gl.glPixelStorei(0x0D05, 1)  # GL_PACK_ALIGNMENT = 1
        gl.glReadPixels(0, 0, W, H, 0x1907, 0x1401, buf)  # GL_RGB, GL_UNSIGNED_BYTE
        out_p = OUT_DIR / fname
        write_png(out_p, W, H, bytes(buf))
        print("Rendered", out_p)

    ctx.close()


if __name__ == "__main__":
    main()

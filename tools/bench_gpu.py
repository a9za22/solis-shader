#!/usr/bin/env python3
"""
RTX 4070 Hardware OpenGL GPU Frame-Time Benchmark (GL_TIMESTAMP queries)
Measures exact GPU execution time (ms) at 1920x1080 for:
  1. Volumetric Clouds (composite1 core)
  2. Screen-Space Reflections (ssr.glsl core)
  3. Underwater Volumetric Tyndall Godrays (fog.glsl core)
  4. Physical Bloom Dual-Pass (bloom.glsl core)
"""

from __future__ import annotations

import ctypes
import random
from pathlib import Path
from glsl_compile_test import GLContext, expand_includes, SHADERS

W, H = 1920, 1080
GL_TIME_ELAPSED = 0x88BF
GL_QUERY_RESULT = 0x8866


def main() -> None:
    ctx = GLContext()
    print(f"GPU Benchmark ({W}x{H}): {ctx.info()}")
    gl = ctx.opengl32

    def proc(name: bytes, restype, *argtypes):
        return ctypes.WINFUNCTYPE(restype, *argtypes)(gl.wglGetProcAddress(name))

    glGenFramebuffers = proc(b"glGenFramebuffers", None, ctypes.c_int, ctypes.POINTER(ctypes.c_uint))
    glBindFramebuffer = proc(b"glBindFramebuffer", None, ctypes.c_uint, ctypes.c_uint)
    glFramebufferTexture2D = proc(b"glFramebufferTexture2D", None, ctypes.c_uint, ctypes.c_uint, ctypes.c_uint, ctypes.c_uint, ctypes.c_int)
    glUseProgram = proc(b"glUseProgram", None, ctypes.c_uint)
    glGetUniformLocation = proc(b"glGetUniformLocation", ctypes.c_int, ctypes.c_uint, ctypes.c_char_p)
    glUniform1i = proc(b"glUniform1i", None, ctypes.c_int, ctypes.c_int)
    glActiveTexture = proc(b"glActiveTexture", None, ctypes.c_uint)
    glTexImage3D = proc(
        b"glTexImage3D", None, ctypes.c_uint, ctypes.c_int, ctypes.c_int,
        ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_uint, ctypes.c_uint, ctypes.c_void_p
    )
    glGenVertexArrays = proc(b"glGenVertexArrays", None, ctypes.c_int, ctypes.POINTER(ctypes.c_uint))
    glBindVertexArray = proc(b"glBindVertexArray", None, ctypes.c_uint)
    glGenQueries = proc(b"glGenQueries", None, ctypes.c_int, ctypes.POINTER(ctypes.c_uint))
    glBeginQuery = proc(b"glBeginQuery", None, ctypes.c_uint, ctypes.c_uint)
    glEndQuery = proc(b"glEndQuery", None, ctypes.c_uint)
    glGetQueryObjectui64v = proc(b"glGetQueryObjectui64v", None, ctypes.c_uint, ctypes.c_uint, ctypes.POINTER(ctypes.c_uint64))

    # Bind test textures (0=noisetex 256, 1=shape3d 128^3, 2=detail3d 32^3, 3=weather2d 512^2 if exists, 4=dummy scene/depth)
    rng = random.Random(7)
    noise_data = bytes(rng.randint(0, 255) for _ in range(256 * 256 * 4))

    def bind_tex2d(unit: int, w: int, h: int, data: bytes) -> None:
        t = ctypes.c_uint(0)
        gl.glGenTextures(1, ctypes.byref(t))
        glActiveTexture(0x84C0 + unit)
        gl.glBindTexture(0x0DE1, t.value)
        gl.glTexParameteri(0x0DE1, 0x2800, 0x2601)
        gl.glTexParameteri(0x0DE1, 0x2801, 0x2601)
        gl.glTexParameteri(0x0DE1, 0x2802, 0x2901)
        gl.glTexParameteri(0x0DE1, 0x2803, 0x2901)
        gl.glTexImage2D(0x0DE1, 0, 0x8058, w, h, 0, 0x1908, 0x1401, data)

    def bind_tex3d(unit: int, path: Path, size: int) -> None:
        t = ctypes.c_uint(0)
        gl.glGenTextures(1, ctypes.byref(t))
        glActiveTexture(0x84C0 + unit)
        gl.glBindTexture(0x806F, t.value)
        gl.glTexParameteri(0x806F, 0x2800, 0x2601)
        gl.glTexParameteri(0x806F, 0x2801, 0x2601)
        gl.glTexParameteri(0x806F, 0x2802, 0x2901)
        gl.glTexParameteri(0x806F, 0x2803, 0x2901)
        gl.glTexParameteri(0x806F, 0x8072, 0x2901)
        glTexImage3D(0x806F, 0, 0x8058, size, size, size, 0, 0x1908, 0x1401, path.read_bytes())

    bind_tex2d(0, 256, 256, noise_data)
    bind_tex3d(1, SHADERS / "textures/cloud_shape3d.dat", 128)
    bind_tex3d(2, SHADERS / "textures/cloud_detail3d.dat", 32)
    weather_path = SHADERS / "textures/cloud_weather2d.dat"
    bind_tex2d(3, 512, 512, weather_path.read_bytes() if weather_path.is_file() else noise_data)
    bind_tex2d(4, 256, 256, noise_data)

    # Offscreen 1080p FBO
    out_tex = ctypes.c_uint(0)
    gl.glGenTextures(1, ctypes.byref(out_tex))
    glActiveTexture(0x84C5)
    gl.glBindTexture(0x0DE1, out_tex.value)
    gl.glTexImage2D(0x0DE1, 0, 0x881A, W, H, 0, 0x1908, 0x1406, None)  # RGBA16F
    fbo = ctypes.c_uint(0)
    glGenFramebuffers(1, ctypes.byref(fbo))
    glBindFramebuffer(0x8D40, fbo.value)
    glFramebufferTexture2D(0x8D40, 0x8CE0, 0x0DE1, out_tex.value, 0)
    gl.glViewport(0, 0, W, H)

    vao = ctypes.c_uint(0)
    glGenVertexArrays(1, ctypes.byref(vao))
    glBindVertexArray(vao.value)

    q = ctypes.c_uint(0)
    glGenQueries(1, ctypes.byref(q))

    vsh = """#version 330 core
out vec2 vUV;
void main() {
    vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
    vUV = p;
    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}
"""

    def bench_pass(name: str, fsh_body: str, iters: int = 20) -> float:
        vs, vok, vlog = ctx.compile_shader(vsh, 0x8B31)
        fs, fok, flog = ctx.compile_shader(fsh_body, 0x8B30)
        if not vok or not fok:
            raise RuntimeError(f"{name} compile error:\n{vlog}\n{flog}")
        prog = ctx.glCreateProgram()
        ctx.glAttachShader(prog, vs)
        ctx.glAttachShader(prog, fs)
        ctx.glLinkProgram(prog)
        glUseProgram(prog)
        for uname, uval in [(b"noisetex", 0), (b"colortex9", 1), (b"colortex10", 2), (b"colortex11", 3), (b"dummyTex", 4)]:
            loc = glGetUniformLocation(prog, uname)
            if loc >= 0:
                glUniform1i(loc, uval)
        # Warmup
        for _ in range(3):
            gl.glDrawArrays(0x0004, 0, 3)
        gl.glFinish()
        times = []
        for _ in range(iters):
            glBeginQuery(GL_TIME_ELAPSED, q.value)
            gl.glDrawArrays(0x0004, 0, 3)
            glEndQuery(GL_TIME_ELAPSED)
            ns = ctypes.c_uint64(0)
            glGetQueryObjectui64v(q.value, GL_QUERY_RESULT, ctypes.byref(ns))
            times.append(ns.value / 1e6)
        ctx.glDeleteProgram(prog)
        ctx.glDeleteShader(vs)
        ctx.glDeleteShader(fs)
        times.sort()
        med = times[len(times) // 2]
        print(f"  {name:<36s}: {med:7.3f} ms  ({1000.0/max(med,1e-4):7.1f} FPS equiv)")
        return med

    clouds_inc = expand_includes(SHADERS / "lib/atmosphere/clouds.glsl", {"CLOUD_QUALITY": "2", "VOLUMETRIC_CLOUDS": "2"})
    has_weather_arg = "sampler2D weatherTex" in clouds_inc
    cloud_call = (
        "renderVolumetricClouds(noisetex, colortex11, colortex9, colortex10, rd, vec3(0,64,0), sunDir, -sunDir, 4000.0, 12.0, 0.0, gl_FragCoord.xy, 1)"
        if has_weather_arg else
        "renderVolumetricClouds(noisetex, colortex9, colortex10, rd, vec3(0,64,0), sunDir, -sunDir, 4000.0, 12.0, 0.0, gl_FragCoord.xy, 1)"
    )
    # Simulate checkerboard (1/4 pixels active) if composite1 uses checkerboard
    comp1_src = (SHADERS / "programs/composite1.fsh").read_text(encoding="utf-8")
    cb_guard = "bool activePx = (((int(gl_FragCoord.x) & 1) + ((int(gl_FragCoord.y) & 1) << 1)) == 1); if (!activePx) { fragColor = texture(dummyTex, vUV); return; }" if "checkerboard" in comp1_src.lower() or "activeCloudPx" in comp1_src else ""

    t_clouds = bench_pass("1. Volumetric Clouds (HIGH, sky)", f"""#version 330 core
in vec2 vUV; out vec4 fragColor;
uniform sampler2D noisetex; uniform sampler3D colortex9; uniform sampler3D colortex10; uniform sampler2D colortex11; uniform sampler2D dummyTex;
{clouds_inc}
void main() {{
    {cb_guard}
    vec2 ndc = vUV * 2.0 - 1.0;
    vec3 rd = normalize(vec3(ndc.x * 1.4, ndc.y * 0.8 + 0.35, -1.0));
    vec3 sunDir = normalize(vec3(0.32, 0.65, -0.68));
    fragColor = {cloud_call};
}}
""")

    ssr_inc = expand_includes(SHADERS / "lib/lighting/ssr.glsl", {"SSR_ENABLED": "1"})
    t_ssr = bench_pass("2. Screen-Space Reflections (SSR)", f"""#version 330 core
in vec2 vUV; out vec4 fragColor;
uniform sampler2D dummyTex;
{ssr_inc}
void main() {{
    mat4 proj = mat4(1.2,0,0,0, 0,2.1,0,0, 0,0,-1.001,-1.0, 0,0,-0.1,0);
    mat4 projInv = inverse(proj);
    vec3 vp = vec3((vUV - 0.5) * 10.0, -8.0);
    vec3 vr = normalize(vec3(0.15, 0.25, -0.95));
    fragColor = traceScreenSpaceReflection(dummyTex, dummyTex, vp, vr, proj, projInv, gl_FragCoord.xy, 1, 0.05);
}}
""")

    fog_inc = expand_includes(SHADERS / "lib/atmosphere/fog.glsl", {"VOLUMETRIC_FOG": "2"})
    t_fog = bench_pass("3. Underwater Tyndall Godrays", f"""#version 330 core
in vec2 vUV; out vec4 fragColor;
uniform sampler2D dummyTex; uniform sampler2D colortex11;
{fog_inc}
void main() {{
    mat4 id = mat4(1.0);
    vec3 feet = normalize(vec3(vUV - 0.5, -1.0)) * 32.0;
    vec3 sunDir = normalize(vec3(0.3, 0.65, -0.68));
    vec3 c = applyUnderwaterVolumetricFog(dummyTex, colortex11, vec3(0.2,0.4,0.5), feet, vec3(0,55,0), sunDir, -sunDir, id, id, 192.0, 0.0, 12.0, gl_FragCoord.xy, 1);
    fragColor = vec4(c, 1.0);
}}
""")

    bloom_inc = expand_includes(SHADERS / "lib/post/bloom.glsl", {"BLOOM_ENABLED": "1"})
    has_fast_bloom = "kawaseBlur4" in bloom_inc
    bloom_call = "kawaseBlur4(dummyTex, vUV, vec2(1.0/1920.0, 1.0/1080.0), 4.0) + kawaseBlur4(dummyTex, vUV, vec2(1.0/1920.0, 1.0/1080.0), 10.0)" if has_fast_bloom else "kawaseBlur9(dummyTex, vUV, vec2(1.0/1920.0, 1.0/1080.0), 3.0) + kawaseBlur9(dummyTex, vUV, vec2(1.0/1920.0, 1.0/1080.0), 8.0)"
    t_bloom = bench_pass("4. Bloom Blur Pass", f"""#version 330 core
in vec2 vUV; out vec4 fragColor;
uniform sampler2D dummyTex;
{bloom_inc}
void main() {{
    fragColor = vec4({bloom_call}, 1.0);
}}
""")

    total = t_clouds + t_ssr + t_fog + t_bloom
    print(f"  ----------------------------------------------------")
    print(f"  TOTAL (4 Heavy Passes)              : {total:7.3f} ms  ({1000.0/max(total,1e-4):7.1f} FPS ceiling)")

    # Real-GPU mathematical assertion: verify fastViewZ returns exact negative view-space Z!
    space_inc = expand_includes(SHADERS / "lib/common/space.glsl", {})
    vs, vok, vlog = ctx.compile_shader(vsh, 0x8B31)
    fs, fok, flog = ctx.compile_shader(f"""#version 330 core
in vec2 vUV; out vec4 fragColor;
{space_inc}
void main() {{
    mat4 proj = mat4(1.2,0,0,0, 0,2.1,0,0, 0,0,-1.001,-1.0, 0,0,-0.1,0);
    float d = viewToScreen(vec3(0.0, 0.0, -10.0), proj).z;
    float vz = fastViewZ(d, proj);
    fragColor = vec4(vz, d, abs(vz + 10.0), 1.0);
}}
""", 0x8B30)
    if not vok or not fok:
        raise RuntimeError(f"fastViewZ check compile error:\n{vlog}\n{flog}")
    prog = ctx.glCreateProgram()
    ctx.glAttachShader(prog, vs)
    ctx.glAttachShader(prog, fs)
    ctx.glLinkProgram(prog)
    glUseProgram(prog)
    gl.glDrawArrays(0x0004, 0, 3)
    gl.glFinish()
    px = (ctypes.c_float * 4)()
    gl.glReadPixels(W // 2, H // 2, 1, 1, 0x1908, 0x1406, px)
    vz, d_val, err_val = px[0], px[1], px[2]
    ctx.glDeleteProgram(prog)
    ctx.glDeleteShader(vs)
    ctx.glDeleteShader(fs)
    print(f"  [ASSERT] fastViewZ(depth={d_val:.6f}) = {vz:.6f} (expected -10.0, err={err_val:.6f})")
    if err_val >= 1e-3:
        raise RuntimeError(f"fastViewZ FAILED: got {vz}, expected -10.0 (err={err_val})")

    ctx.close()


if __name__ == "__main__":
    main()

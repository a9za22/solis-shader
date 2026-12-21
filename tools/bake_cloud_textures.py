#!/usr/bin/env python3
"""
RTX 4070 GPU 3D Seamless Tileable Cloud Volume Texture Baker (Nubis / HZD Standard)
Generates two 100% original, seamlessly tileable 3D textures:
  1. shaders/textures/cloud_shape3d.dat  (128x128x128 RGBA8):
       R = Perlin-Worley Base Shape (bold convex macro cumulus structure)
       G = Inverted Worley FBM (period 6, medium cumulus turrets)
       B = Inverted Worley FBM (period 12, sculpted cauliflower puffs)
       A = Inverted Worley FBM (period 24, fine billowing lobes)
  2. shaders/textures/cloud_detail3d.dat (32x32x32 RGBA8):
       R = Inverted Worley FBM (period 4)
       G = Inverted Worley FBM (period 8)
       B = Inverted Worley (period 16)
       A = Seamless 3D Perlin Curl-Warp Noise (period 4)
  3. shaders/textures/cloud_weather2d.dat (512x512 RGBA8):
       R = Smooth periodic Perlin FBM (period 3, macro weather fronts)
       G = Smooth periodic Perlin FBM (period 4, cloud height/type map)
       B = 5-octave Golden-Angle Anisotropic Domain-Warped Fibrous Cirrus
       A = Seamless F2-F1 Voronoi water caustic filament tile (period 12)
"""

from __future__ import annotations

import ctypes
from pathlib import Path
from glsl_compile_test import GLContext, SHADERS

OUT_TEX_DIR = SHADERS / "textures"

BAKER_VSH = """#version 330 core
out vec2 vUV;
void main() {
    vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
    vUV = p;
    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}
"""

BAKER_COMMON = """#version 330 core
in vec2 vUV;
out vec4 fragColor;
uniform float uSliceZ;

// Integer-periodic 3D hash for 100% seamless tiling across [0, period)
vec3 hash33Periodic(vec3 p, float period) {
    p = mod(p, period);
    vec3 p3 = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

// Seamless periodic 3D Gradient (Perlin) noise in [0, 1]
float perlin3D(vec3 uvw, float period) {
    vec3 x = uvw * period;
    vec3 i = floor(x);
    vec3 f = fract(x);
    vec3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);

    float n000 = dot(hash33Periodic(i + vec3(0,0,0), period) * 2.0 - 1.0, f - vec3(0,0,0));
    float n100 = dot(hash33Periodic(i + vec3(1,0,0), period) * 2.0 - 1.0, f - vec3(1,0,0));
    float n010 = dot(hash33Periodic(i + vec3(0,1,0), period) * 2.0 - 1.0, f - vec3(0,1,0));
    float n110 = dot(hash33Periodic(i + vec3(1,1,0), period) * 2.0 - 1.0, f - vec3(1,1,0));
    float n001 = dot(hash33Periodic(i + vec3(0,0,1), period) * 2.0 - 1.0, f - vec3(0,0,1));
    float n101 = dot(hash33Periodic(i + vec3(1,0,1), period) * 2.0 - 1.0, f - vec3(1,0,1));
    float n011 = dot(hash33Periodic(i + vec3(0,1,1), period) * 2.0 - 1.0, f - vec3(0,1,1));
    float n111 = dot(hash33Periodic(i + vec3(1,1,1), period) * 2.0 - 1.0, f - vec3(1,1,1));

    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    float nxy0 = mix(nx00, nx10, u.y);
    float nxy1 = mix(nx01, nx11, u.y);
    return clamp(mix(nxy0, nxy1, u.z) * 0.72 + 0.5, 0.0, 1.0);
}

// Seamless periodic 3D Perlin FBM
float perlinFbm(vec3 uvw, float basePeriod) {
    float sum = 0.0;
    float amp = 0.5;
    float norm = 0.0;
    float p = basePeriod;
    for (int i = 0; i < 4; i++) {
        sum += amp * perlin3D(uvw, p);
        norm += amp;
        p *= 2.0;
        amp *= 0.5;
    }
    return sum / norm;
}

// Seamless periodic 3D Inverted Worley (1.0 at billow sphere centers, 0.0 at cell seams)
float worley3D(vec3 uvw, float period) {
    vec3 x = uvw * period;
    vec3 i = floor(x);
    vec3 f = fract(x);
    float minDistSq = 1.5;
    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int gx = -1; gx <= 1; gx++) {
                vec3 nb = vec3(float(gx), float(y), float(z));
                vec3 pt = hash33Periodic(i + nb, period);
                vec3 d = nb + pt - f;
                minDistSq = min(minDistSq, dot(d, d));
            }
        }
    }
    return clamp(1.0 - sqrt(minDistSq), 0.0, 1.0);
}

float worleyFbm(vec3 uvw, float basePeriod) {
    float w0 = worley3D(uvw, basePeriod);
    float w1 = worley3D(uvw, basePeriod * 2.0);
    float w2 = worley3D(uvw, basePeriod * 4.0);
    return w0 * 0.625 + w1 * 0.25 + w2 * 0.125;
}

float remap(float v, float lo, float hi, float nlo, float nhi) {
    return clamp(nlo + (v - lo) * (nhi - nlo) / max(hi - lo, 1e-5), nlo, nhi);
}
"""

SHAPE_FSH = BAKER_COMMON + """
void main() {
    vec3 uvw = vec3(vUV, uSliceZ);
    float pfbm = perlinFbm(uvw, 4.0);
    float w4   = worleyFbm(uvw, 4.0);
    float w6   = worleyFbm(uvw, 6.0);
    float w12  = worleyFbm(uvw, 12.0);
    float w24  = worleyFbm(uvw, 24.0);

    // High-contrast Schneider/Nubis Perlin-Worley synthesis spanning full [0..1]:
    // pfbm provides broad coherent cloud masses; inverted w4 carves billowing spherical domes
    float pStretched = clamp((pfbm - 0.5) * 2.1 + 0.5, 0.0, 1.0);
    float rawPW = remap(pStretched, 0.0, 1.0, 0.0, 0.58) + remap(w4, 0.08, 0.90, 0.0, 0.56) - 0.08;
    float perlinWorley = smoothstep(0.06, 0.94, clamp(rawPW, 0.0, 1.0));

    fragColor = vec4(perlinWorley, w6, w12, w24);
}
"""

DETAIL_FSH = BAKER_COMMON + """
void main() {
    vec3 uvw = vec3(vUV, uSliceZ);
    float w4  = worleyFbm(uvw, 4.0);
    float w8  = worleyFbm(uvw, 8.0);
    float w16 = worley3D(uvw, 16.0);
    float p4  = perlinFbm(uvw + vec3(0.17, 0.31, 0.53), 4.0);
    fragColor = vec4(w4, w8, w16, p4);
}
"""

WEATHER_2D_FSH = BAKER_COMMON + """
// Periodic 2D Voronoi F2-F1 sharp caustic filament web
float worley2DCaustic(vec2 uv, float period) {
    vec2 x = uv * period;
    vec2 i = floor(x);
    vec2 f = fract(x);
    float f1 = 8.0;
    float f2 = 8.0;
    for (int y = -1; y <= 1; y++) {
        for (int gx = -1; gx <= 1; gx++) {
            vec2 nb = vec2(float(gx), float(y));
            vec2 pt = hash33Periodic(vec3(i + nb, 3.0), period).xy;
            vec2 d = nb + pt - f;
            float dist = dot(d, d);
            if (dist < f1) { f2 = f1; f1 = dist; }
            else if (dist < f2) { f2 = dist; }
        }
    }
    return clamp(exp(-(sqrt(f2) - sqrt(f1)) * 7.8), 0.0, 1.0);
}

// Seamless periodic 2D Perlin (evaluated via integer-periodic 3D slice)
float perlin2DPeriodic(vec2 uv, float period, float zSeed) {
    return perlin3D(vec3(fract(uv), zSeed), period);
}

// Seamless integer-matrix rotated 2D domain-warped fibrous cirrus octave
float cirrusOctave(vec2 uv, float pX, float pY, float zSeed) {
    vec2 u = fract(uv);
    float x = perlin2DPeriodic(vec2(u.x, fract(u.y * (pY / pX))), pX, zSeed);
    return x;
}

void main() {
    vec3 uvw = vec3(vUV, 0.25);
    // R: Seamless smooth multi-octave macro cloud coverage (wide dynamic range, balanced mean ~0.5)
    float cov = clamp((perlinFbm(uvw, 3.0) - 0.5) * 1.85 + 0.5, 0.0, 1.0);
    // G: Independent cloud height/type map (stratocumulus -> towering cumulus congestus)
    float ctype = clamp((perlinFbm(vec3(fract(vUV + vec2(0.37, 0.61)), 0.75), 4.0) - 0.5) * 1.75 + 0.5, 0.0, 1.0);

    // B: 5-octave Golden-Angle Anisotropic Domain-Warped Fibrous Cirrus (100% seamless!)
    // Use 3-octave periodic domain warp so silk streaks twist organically without grid seams
    vec2 warp = vec2(
        perlin2DPeriodic(vUV, 2.0, 0.11) * 0.57 + perlin2DPeriodic(vUV, 4.0, 0.23) * 0.29 + perlin2DPeriodic(vUV, 8.0, 0.37) * 0.14 - 0.5,
        perlin2DPeriodic(vUV, 2.0, 0.51) * 0.57 + perlin2DPeriodic(vUV, 4.0, 0.67) * 0.29 + perlin2DPeriodic(vUV, 8.0, 0.83) * 0.14 - 0.5
    ) * 0.16;

    // Combine 5 periodic integer-sheared anisotropic silk octaves (aspect ~1 : 2.6, golden-angle inspired shear)
    vec2 wuv = fract(vUV + warp);
    // Integer lattice shears guarantee exact 1.0-periodic wrapping across [0, 1]^2!
    vec2 u0 = fract(vec2(wuv.x * 1.0 + wuv.y * 0.0, wuv.y * 2.0));
    vec2 u1 = fract(vec2(wuv.x * 1.0 + wuv.y * 1.0, wuv.y * 3.0));
    vec2 u2 = fract(vec2(wuv.x * 2.0 - wuv.y * 1.0, wuv.y * 4.0));
    vec2 u3 = fract(vec2(wuv.x * 1.0 + wuv.y * 2.0, wuv.y * 5.0));
    vec2 u4 = fract(vec2(wuv.x * 3.0 - wuv.y * 1.0, wuv.y * 6.0));

    float f0 = perlin2DPeriodic(u0, 4.0, 0.15);
    float f1 = perlin2DPeriodic(u1, 6.0, 0.29);
    float f2 = perlin2DPeriodic(u2, 8.0, 0.43);
    float f3 = perlin2DPeriodic(u3, 10.0, 0.61);
    float f4 = perlin2DPeriodic(u4, 14.0, 0.79);

    // Ridge-sharpen high octaves for crisp delicate horse-tail cirrus filaments
    float fiber = f0 * 0.36 + f1 * 0.26 + f2 * 0.18 + (1.0 - abs(f3 * 2.0 - 1.0)) * 0.12 + (1.0 - abs(f4 * 2.0 - 1.0)) * 0.08;
    // Macro clear-sky lane mask so cirrus forms sweeping graceful bands rather than uniform fog
    float macroLane = smoothstep(0.36, 0.76, perlin2DPeriodic(fract(vUV + warp * 0.35), 2.0, 0.91));
    float cirrus = clamp(pow(clamp((fiber - 0.30) / 0.52, 0.0, 1.0), 1.35) * macroLane * 1.55, 0.0, 1.0);

    // A: Seamless sharp F2-F1 Voronoi water caustic filament tile
    float caustic = worley2DCaustic(vUV, 12.0);
    fragColor = vec4(cov, ctype, cirrus, caustic);
}
"""


def bake_volume(ctx: GLContext, fsh_src: str, size: int, out_path: Path, depth: int | None = None) -> None:
    if depth is None:
        depth = size
    gl = ctx.opengl32
    def proc(name: bytes, restype, *argtypes):
        return ctypes.WINFUNCTYPE(restype, *argtypes)(gl.wglGetProcAddress(name))

    glGenFramebuffers = proc(b"glGenFramebuffers", None, ctypes.c_int, ctypes.POINTER(ctypes.c_uint))
    glBindFramebuffer = proc(b"glBindFramebuffer", None, ctypes.c_uint, ctypes.c_uint)
    glFramebufferTexture2D = proc(b"glFramebufferTexture2D", None, ctypes.c_uint, ctypes.c_uint, ctypes.c_uint, ctypes.c_uint, ctypes.c_int)
    glUseProgram = proc(b"glUseProgram", None, ctypes.c_uint)
    glGetUniformLocation = proc(b"glGetUniformLocation", ctypes.c_int, ctypes.c_uint, ctypes.c_char_p)
    glUniform1f = proc(b"glUniform1f", None, ctypes.c_int, ctypes.c_float)
    glGenVertexArrays = proc(b"glGenVertexArrays", None, ctypes.c_int, ctypes.POINTER(ctypes.c_uint))
    glBindVertexArray = proc(b"glBindVertexArray", None, ctypes.c_uint)

    vs, v_ok, v_log = ctx.compile_shader(BAKER_VSH, 0x8B31)
    fs, f_ok, f_log = ctx.compile_shader(fsh_src, 0x8B30)
    if not v_ok or not f_ok:
        raise RuntimeError(f"Baker compile failed:\nVSH:{v_log}\nFSH:{f_log}")

    prog = ctx.glCreateProgram()
    ctx.glAttachShader(prog, vs)
    ctx.glAttachShader(prog, fs)
    ctx.glLinkProgram(prog)
    glUseProgram(prog)

    tex = ctypes.c_uint(0)
    gl.glGenTextures(1, ctypes.byref(tex))
    gl.glBindTexture(0x0DE1, tex.value)
    gl.glTexImage2D(0x0DE1, 0, 0x8058, size, size, 0, 0x1908, 0x1401, None)

    fbo = ctypes.c_uint(0)
    glGenFramebuffers(1, ctypes.byref(fbo))
    glBindFramebuffer(0x8D40, fbo.value)
    glFramebufferTexture2D(0x8D40, 0x8CE0, 0x0DE1, tex.value, 0)

    vao = ctypes.c_uint(0)
    glGenVertexArrays(1, ctypes.byref(vao))
    glBindVertexArray(vao.value)
    gl.glViewport(0, 0, size, size)
    gl.glPixelStorei(0x0D05, 1)

    u_slice = glGetUniformLocation(prog, b"uSliceZ")
    slice_buf = (ctypes.c_ubyte * (size * size * 4))()
    all_bytes = bytearray()

    for z in range(depth):
        glUniform1f(u_slice, (z + 0.5) / float(max(depth, 1)))
        gl.glDrawArrays(0x0004, 0, 3)
        gl.glFinish()
        gl.glReadPixels(0, 0, size, size, 0x1908, 0x1401, slice_buf)
        all_bytes.extend(slice_buf)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(bytes(all_bytes))
    mcmeta_path = out_path.with_name(out_path.name + ".mcmeta")
    mcmeta_path.write_text('{\n  "texture": {\n    "blur": true,\n    "clamp": false\n  }\n}\n', encoding="utf-8")
    # Print channel min/mean/max stats (sampled cleanly so even 8MB takes <50ms)
    step = max(1, (size * size * depth) // 65536) * 4
    ch_names = ("R", "G", "B", "A")
    stats = []
    for c_idx in range(4):
        vals = all_bytes[c_idx::step]
        stats.append(f"{ch_names[c_idx]}={min(vals)}/{sum(vals)/len(vals):.1f}/{max(vals)}")
    print(f"Baked {out_path.name}: {size}x{size}x{depth} RGBA8 ({len(all_bytes):,} bytes) [{' '.join(stats)}]")

    ctx.glDeleteProgram(prog)
    ctx.glDeleteShader(vs)
    ctx.glDeleteShader(fs)


def main() -> None:
    ctx = GLContext()
    print("GPU Baker:", ctx.info())
    try:
        bake_volume(ctx, SHAPE_FSH, 128, OUT_TEX_DIR / "cloud_shape3d.dat", 128)
        bake_volume(ctx, DETAIL_FSH, 32, OUT_TEX_DIR / "cloud_detail3d.dat", 32)
        bake_volume(ctx, WEATHER_2D_FSH, 512, OUT_TEX_DIR / "cloud_weather2d.dat", 1)
    finally:
        ctx.close()


if __name__ == "__main__":
    main()

# SolisShader（曜阳）

> An original, modular, cinema-photorealistic Minecraft GLSL shaderpack for **Iris 1.7+ ~ 1.12+** and **Oculus 1.8** (`#version 330 compatibility`, MIT License).

[![Version](https://img.shields.io/badge/version-v1.13.0-orange.svg)](https://github.com/a9za22/solis-shader/releases/tag/v1.13.0)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Iris](https://img.shields.io/badge/Iris-1.7%2B%20~%201.12%2B-brightgreen.svg)](#兼容性)
[![Minecraft](https://img.shields.io/badge/Minecraft-1.20.1%20%7C%2026.3-success.svg)](#兼容性)

**SolisShader（曜阳）** 是一套 100% 原创编写的电影写实系 Minecraft 光影包，基于 9 缓冲纯延迟管线（`colortex0`–`colortex8`）与 GPU 预烘焙 3D/2D 体积纹理（`colortex9`–`colortex11`），兼顾明快通透的写实观感、全三维度专属视觉设计与高帧率表现。

---

## 实机截图展示

| 主世界 · 正午体积云与水体反射 | 主世界 · 日落丁达尔光束与云彩 |
| :---: | :---: |
| ![正午体积云](docs/images/overworld-noon-clouds.jpg) | ![日落丁达尔光束](docs/images/overworld-sunset-godrays.jpg) |
| **主世界 · 铁块/玻璃/盔甲 PBR 金属反射** | **主世界 · 雨天氛围与柔和斜向雨丝** |
| ![金属与玻璃反射](docs/images/overworld-pbr-reflections.jpg) | ![雨天氛围](docs/images/overworld-rain-atmosphere.jpg) |
| **下界 · 绯红森林与 3D 世界空间火星** | **末地 · 三平面无缝星云与引力黑洞** |
| ![下界绯红森林](docs/images/nether-crimson-embers.jpg) | ![末地黑洞与星云](docs/images/end-blackhole-nebula.jpg) |

---

## 核心特性

### 主世界（Overworld）
- **多层体积云与纤维卷云**：GPU 预烘焙 `128³` Perlin-Worley 基础体积（`colortex9`）、`32³` 高频细节体积（`colortex10`）与 `512²` 域扭曲纤维卷云/天气/Voronoi 焦散贴图（`colortex11`），配合 `4×4` 各向同性 Bayer + 4 相位时域分层，无竖向条纹与拉丝。
- **物理大气与光照**：PCSS 软阴影、彩色半透明阴影、地面云影、体积雾与丁达尔光束、GTAO 环境光遮蔽、手持动态光源与分色温方块光。
- **写实水体**：折射与水下色散、Voronoi 水底焦散、水下丁达尔光柱与斯涅尔窗（Snell's Window）全反射。
- **双轨智能 PBR**：完整支持 **LabPBR 1.3** 与 **POM 视差贴图**；无 PBR 材质包时自动识别金属、玻璃、发光体与植物，生成微法线/粗糙度/雨天湿润效果。
- **精准反射（SSR / SSGI）**：屏幕空间 32 步非线性光线步进 + **先 5 步二分精修再校验 `fineThickness`**，根除竖向金属方块斑马纹；支持铁/金/钻石盔甲拉丝金属反射与玻璃反射，并独立隔离第一人称空手避免误反射。
- **后期管线**：4 套电影调色预设（明快暖阳 / 通透平衡 AgX / 硬核写实暗夜 / 冷峻北欧胶片）、无抖动清晰 TAA + CAS 锐化、4-tap Dual-Kawase Bloom 与自动曝光。

### 下界（Nether）
- **生物群系自适应氛围**：按生物群系动态调节雾色、熔岩辉光与热浪扰动。
- **真 3D 世界空间 DDA 火星**：采用 `4.0 m` 单元格 16 步世界空间 DDA 与 `baseCell + localOrigin` 精度拆分，火星完全锁定在 3D 世界坐标中，支持真实地形遮挡，转头零漂移。
- **完整后置半透明通道**：独立提供 `gbuffers_entities_translucent`、`gbuffers_block_translucent`、`gbuffers_spidereyes`、`gbuffers_lightning`、`gbuffers_damagedblock` 前向着色器，并启用 `separateEntityDraws=true` 与 `particles.ordering=after`，解决 MC 26.3 / Iris 1.12 下猪灵/僵尸猪灵等实体隐身问题。

### 末地（The End）
- **3D 三平面无缝星云天穹**：使用 `pow(abs(dir), vec3(4.0))` 归一化三平面球面采样替代柱状 `atan` 投影，彻底消除 `-X` 经线接缝与天顶极点旋涡。
- **引力透镜黑洞**：横向吸积盘与纯黑事件视界，搭配紫青星云背景。

---

## 兼容性

| 组件 | 支持范围 |
| :--- | :--- |
| 光影加载器 | **Iris 1.7+ ~ 1.12+**、**Oculus 1.8**（现代 `#version 330 compatibility`，零 `ftransform()`） |
| 已验证环境 | **MC 26.3 / Fabric / Iris 1.12.3**（实机运行与多维度截图验收）；同时兼容 **MC 1.20.1 / Fabric / Iris 1.7.6** |
| 材质包支持 | 原版材质包（Auto-PBR 自动增强） / LabPBR 1.3 材质包 |

---

## 性能预设与实测参考

| 档位 | 阴影分辨率 / 距离 | 体积云 / 雾 | GTAO / SSR / SSGI | POM 视差 |
| :--- | :---: | :---: | :---: | :---: |
| `LOW` | `1024` / `96` | 基础 / 关 | 关 / 关 / 关 | 关 |
| `MEDIUM` | `2048` / `128` | 标准 / 中 | 开 / 关 / 关 | 关 |
| `HIGH` | `2048` / `160` | 高质量 / 高 | 开 / 开 / 标准 | `32` 步 |
| `ULTRA` | `3072` / `192` | 高质量 / 高 | 开 / 开 / 增强 | `64` 步 |

> **实测参考**（NVIDIA GeForce RTX 4070 Laptop GPU，OpenGL 4.6）：
> - 1080p 四大重负载阶段硬件计时（`GL_TIMESTAMP`）：合计约 **`3.6–5.0 ms`**
> - MC 26.3 / Iris 1.12.3 `HIGH` 预设（`1280×720`）：主世界晴/雨 **`197–202 FPS`**、下界 **`191–302 FPS`**、末地 **`149–282 FPS`**

---

## 安装方法

### 方式一：玩家直接安装（推荐）
1. 前往 [GitHub Releases](https://github.com/a9za22/solis-shader/releases/latest) 下载 **`SolisShader-v1.13.0.zip`**。
2. 将压缩包**直接放入** Minecraft 实例目录下的 `shaderpacks/` 文件夹（无需解压）。
3. 启动安装有 Iris 或 Oculus 的 Minecraft，在「视频设置 → 光影包」中选择 **SolisShader** 并应用。

### 方式二：从源码克隆
```bash
git clone https://github.com/a9za22/solis-shader.git
```
将克隆得到的 `solis-shader` 文件夹放入 `shaderpacks/` 目录即可加载。

---

## 开发者工具与构建校验

仓库 `tools/` 内置完整的静态校验、真机 OpenGL 编译测试、GPU 基准测试与打包脚本（全部使用相对路径，不依赖本机写死目录）：

```powershell
# 1. 静态检查全部 GLSL #include、配置项、.mcmeta 与中英双语翻译
python .\tools\validate_shader.py

# 2. 在本机 OpenGL 驱动上编译并链接全部 184 组着色器程序
python .\tools\glsl_compile_test.py

# 3. GPU 性能基准与回归断言（fastViewZ 符号、SSR 连续反射、末地天空无缝性）
python .\tools\bench_gpu.py

# 4. 打包即用 Release ZIP（仅包含 README.md、LICENSE 与 shaders/）
pwsh -NoProfile -ExecutionPolicy Bypass -File .\tools\pack.ps1 -Version 1.13.0

# 5. 一键全流程校验 + 打包（可选设置 SOLIS_MC_PROFILES 联动本地 MC 实例）
pwsh -NoProfile -ExecutionPolicy Bypass -File .\tools\verify_all.ps1 -Version 1.13.0
```

如需联动本地 Minecraft 实例热重载联接（`deploy.ps1`）与日志检查（`check_iris_log.ps1`），请通过环境变量传入实例路径（多个实例用 `;` 分隔）：

```powershell
$env:SOLIS_MC_PROFILES = "D:\path\to\profile1;D:\path\to\profile2"
pwsh -NoProfile -ExecutionPolicy Bypass -File .\tools\deploy.ps1
pwsh -NoProfile -ExecutionPolicy Bypass -File .\tools\check_iris_log.ps1

# mc_pilot.py 日志监听（可选）
$env:SOLIS_MC_LOG = "D:\path\to\profile1\logs\latest.log"
# preview_clouds.py 离线预览输出目录（可选，默认 dist\previews）
$env:SOLIS_PREVIEW_OUT = "D:\path\to\previews"
```

---

## 项目结构

```text
solis-shader/
├── shaders/
│   ├── shaders.properties       # 管线标志、性能预设与 UI 菜单布局
│   ├── block.properties         # 自动 PBR 方块分类映射
│   ├── item.properties          # 手持物品与空手材质隔离
│   ├── lang/                    # 中英双语菜单文本（en_us / zh_cn）
│   ├── lib/                     # 核心算法库（大气、云、光照、SSR、PBR、下界、末地）
│   ├── programs/                # 延迟与前向渲染主程序
│   ├── textures/                # GPU 预烘焙 3D/2D 纹理及 .mcmeta
│   ├── world0/ world-1/ world1/ # 主世界 / 下界 / 末地入口包装
│   └── *.vsh / *.fsh            # 根入口包装
├── tools/                       # 静态校验、OpenGL 编译测试、基准测试与打包工具
├── docs/images/                 # README 实机展示截图
├── CHANGELOG.md                 # 版本更新日志
├── LICENSE                      # MIT License
└── README.md
```

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。全部 GLSL 着色器代码与预烘焙纹理均为原创编写。

# SolisShader（曜阳）

原创电影写实系 Minecraft 光影包，面向 **Iris 1.7+ ~ 1.12+ / Oculus 1.8** 现代 GLSL 管线（兼容 MC 1.20.1 与 MC 26.3）。

## 视觉与技术特性
- **默认主调**：明快暖阳自然系（Sunlit Natural），内置 4 套电影调色预设（明快暖阳 / 通透平衡 AgX / 硬核写实暗夜 / 冷峻北欧胶片）。
- **全档位可调**：`LOW` / `MEDIUM` / `HIGH` / `ULTRA` 四档预设，涵盖 PCSS 软阴影、物理大气散射、多层时域体积云与地面云影、体积雾与丁达尔光束、折射与水底焦散写实水体、GTAO、SSR、SSGI、雨天动态积水、TAA 与物理 Dual-Kawase Bloom。
- **双轨智能 PBR**：完整支持 LabPBR 1.3 与 POM 视差；无 PBR 材质包时自动通过 `block.properties` 与程序化微法线/粗糙度/雨天湿润增强原版 16×16 贴图，并按发光方块区分色温。
- **全三维度专属设计**：主世界物理大气与体积云雾、下界生物群系自适应炽热氛围与熔岩辉光、末地星云天穹与引力弯曲黑洞吸积盘。

## 开发与校验命令（PowerShell 7）
```powershell
# 静态校验全部 GLSL、配置与双语翻译一致性
python D:\mc-shaders\SolisShader\tools\validate_shader.py

# 建立双 MC 实例热重载联接（游戏内按 R 秒级重载）
pwsh -NoProfile -ExecutionPolicy Bypass -File D:\mc-shaders\SolisShader\tools\deploy.ps1

# 打包发布 ZIP
pwsh -NoProfile -ExecutionPolicy Bypass -File D:\mc-shaders\SolisShader\tools\pack.ps1 -Version 1.0.0

# 检查两个 MC 实例最新的 Iris 编译日志
pwsh -NoProfile -ExecutionPolicy Bypass -File D:\mc-shaders\SolisShader\tools\check_iris_log.ps1
```

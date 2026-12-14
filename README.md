# WMyezi-MPV

基于 [akFace/mpv.config](https://github.com/akFace/mpv.config)（`v1.9.34` · `modern_glass` 液态玻璃主题）深度定制的 Windows MPV 播放器配置整合方案。

## 定制特性

1. **全菜单准确汉化**（不曲解技术原意）：
   - 完整汉化右键菜单（[input.conf](config/input.conf)）中的 Anime4K、FSRCNNX、CuNNy（含 dp4a 量化加速）、ArtCNN、独立着色器、解码方式、帧同步模式、360°VR 等专业条目，并修正上游 `ArtCNN/48`（实际为 `C4F8` 极轻量模型及计算着色器版）的标注误差。
   - 同步汉化动态菜单（轨道/章节/版本/播放列表/内置配置预设）、文件打开与保存对话框、最近播放提示及插帧 OSD 提示。
2. **直觉化菜单选中标识与淡蓝半透明样式**（[dyn_menu.lua](config/scripts/menu/dyn_menu.lua)、[menu.lua](config/scripts/menu/menu.lua)）：
   - 所有有状态菜单项（着色器预设、独立着色器、插帧模式、解码方式、帧同步、速度、画面比例、HDR、360°VR、声道、弹幕开关、主题等）均实时显示状态标识。
   - 选中标识采用冰蓝色 `·` 与淡蓝半透明玻璃条及通透微边框，并支持 `视频增强` → 子分类 → 具体预设的逐级联动高亮。
   - 修复上游 `Anime4K` / `FSRCNNX` 使用 `glsl-shaders set ""` 残留空项导致随后首次 `toggle` 独立着色器失效的问题。
3. **默认单视频无限循环**（[custom-opts.conf](config/custom-opts.conf)）：
   - 默认开启 `loop-file=inf`，播放时仍可用 `Shift + L` 临时切换。
4. **精确记住上次窗口大小与屏幕位置**（[remember-window-size.lua](config/scripts/remember-window-size.lua)）：
   - 固定窗口尺寸（`auto-window-resize=no`、`keepaspect-window=no`），跨横屏/竖屏/空窗口零像素偏移还原上次调整的宽高与坐标（支持 HiDPI 与多屏负坐标），最大化/全屏/最小化关闭不污染正常窗口尺寸。
5. **集成 RIFE（TensorRT）+ Open-SVPflow 补帧并严格互斥**（[interp_switch.lua](config/scripts/interp_switch.lua)、[config/vs](config/vs)）：
   - 统一状态机管理内置插帧、RIFE TensorRT（`v4.25 Lite` 2× / 60fps、`v4.26` 2×，4K 自动回退 `v4.6 scale=0.5`）与 Open-SVPflow GPU（60fps 轻量/均衡/高画质、120fps 高画质）。
   - 使用唯一命名滤镜槽 `@vs_interp`，确保任意时刻至多生效一种补帧引擎，杜绝 RIFE 与 Open-SVPflow 叠加冲突；开启 VapourSynth 补帧时自动切为 `auto-copy-safe` 回拷硬解，关闭后自动还原原解码设置；可与 Anime4K 超分着色器同时开启。

## 常用补帧快捷键

| 快捷键 | 功能 |
| :--- | :--- |
| `Alt+0` | 关闭插帧 |
| `n` | 循环切换 MPV 内置时间轴插帧（电影 / 动漫 / 极致丝滑） |
| `Alt+1` | RIFE Lite · 2× 补帧（推荐，24fps → 48fps，整除 240Hz 显示器） |
| `Alt+2` | RIFE Lite · 60fps |
| `Alt+3` | RIFE 高画质（v4.26）· 2× 补帧 |
| `Alt+4` / `Alt+5` / `Alt+6` | Open-SVPflow · 60fps 轻量 / 均衡 / 高画质 |
| `Alt+7` | Open-SVPflow · 120fps 高画质 |
| `Alt+c` | 一键关闭所有着色器与插帧 |

## Windows 一键安装

在管理员权限的 PowerShell 中执行：

```powershell
# 1. 仅安装 MPV 本体 + 全套配置（含桌面快捷方式、文件关联、PATH）
.\install.ps1

# 2. 完整安装（含独立便携 VapourSynth R73 + Open-SVPflow + RIFE TensorRT 补帧，NVIDIA 显卡）
.\install.ps1 -WithAllVFI

# 3. 仅装轻量化 Open-SVPflow 补帧（不下载 TensorRT）
.\install.ps1 -WithOpenSVP

# 4. 仅将本仓库配置同步到当前系统的 %APPDATA%\mpv（保留播放历史与 TRT 缓存）
.\install.ps1 -ConfigOnly
```

> 注：本仓库不包含 `recent.json`、`danmaku-history.json`、`window-state.conf` 等个人运行记录，也不提交大体积二进制运行时；相关组件均由 `install.ps1` 自动获取。

## 致谢与许可证

本项目配置主体基于 [akFace/mpv.config](https://github.com/akFace/mpv.config) 修改，沿用其 **LGPL-2.1** 许可证（见 [LICENSE.LGPL](LICENSE.LGPL)）。补帧管线依赖 [VapourSynth](https://github.com/vapoursynth/vapoursynth)、[AmusementClub/vs-mlrt](https://github.com/AmusementClub/vs-mlrt)、[Z1xus/open-svpflow](https://github.com/Z1xus/open-svpflow) 与 [vs-miscfilters-obsolete](https://github.com/vapoursynth/vs-miscfilters-obsolete)。

<div align="center">

# HIMI Sync Watch

**HIMI — 跨平台媒体客户端**

全平台媒体库客户端（Emby / 飞牛影视） · 原生 MPV 内核 · 画质增强超分 · 弹幕 · 多人同步观影 · TV 模式

[![Release](https://img.shields.io/github/v/release/JzeroM/himi-syncwatch?style=flat-square&color=orange)](https://github.com/JzeroM/himi-syncwatch/releases)
[![CI](https://img.shields.io/github/actions/workflow/status/JzeroM/himi-syncwatch/release.yml?branch=main&style=flat-square)](https://github.com/JzeroM/himi-syncwatch/actions)
[![Flutter](https://img.shields.io/badge/Flutter-3.47-blue?style=flat-square&logo=flutter)](https://flutter.dev)
[![License](https://img.shields.io/badge/license-open%20source-green?style=flat-square)](https://github.com/JzeroM/himi-syncwatch)

</div>

---

## 项目简介

HIMI 是一款基于 **[Flutter](https://flutter.dev)** 的跨平台**媒体客户端**，覆盖 Android / Android TV / iOS / Windows / HarmonyOS。

支持的媒体服务器：

- **[Emby](https://emby.media)** — 完整媒体库体验：登录、浏览、搜索、收藏、详情页、选集、多线路播放
- **飞牛影视**（飞牛 NAS fnOS 自带影视管理）— 同样支持浏览/搜索/筛选/播放，筛选面板为飞牛官方八维（类型 / 分辨率 / 视频动态范围 / 音频规格等）

核心是完整的媒体库体验，加上高品质解码（HDR 全链路、原生位图字幕 PGS、低延迟起播）和**实时画质增强**（超分 + 线条修复，会占用 GPU）。多人异地同步观影、弹幕、液态玻璃 UI 是附加增强功能。

## 核心功能

| 功能 | 说明 |
|------|------|
| **多服务器** | Emby 与飞牛影视同列一个「服务器」页，可并存多台，一键切换 |
| **媒体库** | 登录、浏览、搜索、收藏、详情页、选集、播放线路；飞牛筛选为官方八维单选 |
| **媒体库封面工作室** | 每库自定义封面：模板工作室（文字/形状/描边/折缝渲染）+ 模板商店（在线/离线导入），可上传到服务器 |
| **TMDB 榜单墙** | TMDB 榜单与流媒体平台海报墙浏览（设置扫码配置 TMDB） |
| **高品质播放** | HDR 全链路、原生位图字幕/PGS、低延迟起播 |
| **画质增强（超分）** | 低分辨率片源实时超分 + 线条修复：**Anime4K / ArtCNN**（A/A+/B/B+/C/C+ 六种链 × 快速/均衡/高画质三档）+ **动态亮度增强**（HDR 输出时生效）；iOS 走内核原生超分，另有 **MetalFX 空间超分 / 视频超分 VSR / FSR 1.0**；默认关闭，4K、HDR/DV 内容默认跳过防过热（可强开） |
| **多人同步房间** | 房间码 / 二维码加入，播放控制全员同步 |
| **房间双窗协作**（Windows） | 视频窗 + 资源面板窗并排，双向跟随移动/缩放 |
| **弹幕** | [弹弹 Play](https://www.dandanplay.com) 协议兼容（免签名）；弹幕弹窗搜索/绑定弹幕源，多服务器匹配、自动记忆绑定 |
| **液态玻璃 UI** | 真折射 shader，参数可调（强度/折射率/色散），基于 [liquid_glass_widgets](https://github.com/sdegenaar/liquid_glass_widgets) |
| **TV 模式** | 遥控器焦点导航、顶部横排导航、底栏引擎切换 |
| **多图标集** | 默认 / 艺术 / 玻璃 / 霓虹，运行时切换 |

## 播放引擎

各平台引擎已按实际使用场景收敛，**播放器内只在需要时显示切换控件**：

| 平台 | 引擎 | 播放器内切换 | 说明 |
|------|------|-------------|------|
| **Android 手机** | 仅 **MPV** | ❌ | 原生 Surface + HDR 直出，统一体验 |
| **Android TV** | **MDK / MPV** | ✅ 底栏 | 不同盒子硬解能力差异大，MDK / MPV 可选 |
| **HarmonyOS** | 仅 **MPV** | ❌ | XComponent + Vulkan（ohosvk） |
| **Windows** | 仅 **MPV** | ❌ | Qt 独立播放窗 + `vo=gpu-next` HDR 直出（单人带原生窗口按钮） |
| **iOS / iPadOS** | 仅 **Erika** | ❌ | Rust 内核，HDR10 + 原生位图字幕 |

播放器内控件：

- **引擎胶囊**（Android TV 底栏）：点击开面板切换 MDK / MPV，文案随当前引擎联动
- **解码模式胶囊**（SW / HW / HW+ 点击循环）：仅 MPV 引擎显示（MDK 恒硬解、无档位）（安卓手机 / TV、Windows）
- **默认播放器**：设置 → 播放器 → 默认播放器可选引擎，每次进入播放器从默认引擎开始

引擎说明：

- **MPV**（[mpv](https://mpv.io)）— 主力内核。原生 Surface / 独立窗口直出，HDR 零拷贝，格式覆盖最广。
- **MDK**（[fvp](https://github.com/wang-bin/fvp)）— Android TV 备选，兼容性优先，恒硬解。
- **Erika**（[Erika](https://github.com/AimesSoft/Erika)）— Rust 内核，iOS 唯一选择。

> 设置 → 播放器配置：单引擎平台只显示对应引擎一页（解码 / HDR / 渲染器选项仍可调）；多引擎平台（Android TV）每个引擎独立设置页。

## HDR 与杜比视界

全链路 HDR：自动识别 HDR10 / HDR10+ / HLG / 杜比视界内容，按屏幕能力选择输出——HDR 屏直出真 HDR（BT.2100 PQ / HLG），SDR 屏走感知 tone map（不发白、不丢帧）。

- **直出通道**：Windows Qt 独立窗口 `vo=gpu-next` HDR 直出；Android SurfaceView 独立显示层（TV 全分辨率输出）；HarmonyOS XComponent
- **杜比视界**：P5 / P8 逐场景动态元数据（RPU）映射，高光细节完整保留；P7 解码基础层（不做 FEL）
- **DV 感知映射**：DV 动态元数据使用 BT.2390 感知曲线（hybrid）逐场景亮度自适应；普通 HDR10 保持标准映射
- **能力探测**：启动自动检测显示器 HDR 类型（HDR10 / HLG / DV / HDR10+）与峰值亮度（nits）、DV 硬解 profile，自动选择解码与输出路径

## 画质增强（实时超分）

低码率 / 低分辨率片源在播放时实时超分与线条修复，画面更锐利干净。默认关闭，按需在 **设置 → 播放器配置 → 画质增强** 打开。

**Anime4K / ArtCNN**（MPV 引擎：Android / Android TV / Windows / HarmonyOS，走 `glsl-shaders` 管线）：

| 模式 | 链 |
|------|-----|
| A / A+ | 2x 超分 + 线条修复（A+ 为柔和修复，少锐化）|
| B / B+ | 2x 超分 + 降噪 + 线条修复（B+ 为柔和修复）|
| C / C+ | 抗噪链 + 高光钳制（更完整）|
| ArtCNN | 端到端 CNN 超分（画质最好，耗电最高）|

- **画质档**：快速（S）/ 均衡（M）/ 高画质（L）——CNN 尺寸越大越清晰、越耗 GPU
- 另有 **动态亮度增强**（与 Anime4K 单选互斥，HDR 输出时生效）
- **保护性跳过**：4K+、HDR/DV 内容默认不增强（防过热、防管线不兼容），可分别「强开」

**iOS / Erika 内核原生超分**（不走着色器，GPU 开销更低）：可选择 **跟随画质增强**（把上面的模式/档位映射为内核原生档位）、**MetalFX 空间超分**、**视频超分（VSR）**、**FSR 1.0**；播放器调试面板可查看当前超分档位与生效状态（以及未生效原因）。

> 画质增强实打实占用 GPU：中低端设备长时间开启可能发热降频，4K/HDR 内容建议保持默认跳过。

## 平台支持

| 平台 | 最低要求 | 播放内核 | 房间模式 |
|------|---------|---------|---------|
| Android | 8.0（API 26） | MPV | ✅ 原生双窗（视频 + 资源面板） |
| Android TV | 8.0+ | MDK / MPV | ✅ |
| iOS / iPadOS | 13.0+ | Erika | ✅ |
| Windows x64 | 10+ | MPV（Qt 独立窗口 + HDR 直出） | ✅ 双窗并排 + 双向跟随 |
| HarmonyOS | 6.0+（API 26） | MPV（XComponent + Vulkan） | ✅ 原生双窗 |

补充说明：

- Windows 7 不支持（Flutter 桌面运行时基线限制）。
- HarmonyOS 包不随 GitHub Release 发布，通过 AppGallery 邀测分发；DoVi 支持详见「HDR 与杜比视界」一节。
- macOS / Linux 暂停支持（多人观影 RTM 无对应原生实现，已从发版产物移除）。

## 房间模式

多人同步观影的两种形态：

### 通用（全平台）

- 房间码 / 二维码邀请，房主播放/暂停/进度/倍速全员同步
- 心跳纠偏（<0.3s 不动 / <1s 微调倍速 / 其余 seek）
- 房间内资源面板：季-集折叠、当前集高亮、播报板
- 观众权限：不能播放控制、拖进度、切集、标记片头片尾；可调音量/亮度/弹幕/字幕/音轨/全屏

### Windows 双窗协作

Qt 播放窗（左）+ Flutter 资源面板窗（右）并排：

- **双向跟随**：拖任意一窗，另一窗平移并严格等高；拉伸任一窗高度，两窗始终等高
- 面板宽度保持自身宽度（拖动时不抽动），最小 320 / 视频区最小 480
- 面板高度可自由调高或压矮
- 两窗都出现在任务栏，各有独立图标
- 关闭面板窗 = 退出房间（弹确认）；房主解散时观众端播放窗自动关闭并回首页
- 全屏时覆盖面板窗，退出全屏精确回到并排位置

## 液态玻璃 UI

- 真折射 shader（强度 / 折射率 / 色散可调），基于 [liquid_glass_widgets](https://github.com/sdegenaar/liquid_glass_widgets)
- 房间面板：黑底轻磨砂 + 微透，头部/分组/集行/播报板均为玻璃卡片
- 关闭「液态玻璃」设置时自动降级为深色实底（保证可读性）
- 资源分组展开：220ms 高度渐变 + 淡入 + 箭头旋转 90°

## 下载安装

**正式版**：前往 [Releases](https://github.com/JzeroM/himi-syncwatch/releases) 下载：

| 产物 | 适用 | 说明 |
|------|------|------|
| `himi-sync-<版本>-phone-arm64-v8a.apk` | Android 手机 | 直接安装 |
| `himi-sync-<版本>-tv-arm64-v8a.apk` / `-tv-armeabi-v7a.apk` | Android TV | 按 TV 架构选装 |
| `himi-sync-windows-<版本>-setup.exe` | Windows x64 | 安装包 |
| `himi-sync-windows-<版本>.zip` | Windows x64 | 免安装便携包 |
| `himi-sync-ios-unsigned-<版本>.ipa` | iOS / iPadOS | 未签名，需自签工具侧载（AltStore / Sideloadly / TrollStore 等） |

**测试包**：新批次改动先出测试包（不发 Release）。到 [Actions](https://github.com/JzeroM/himi-syncwatch/actions) 打开 `Build & Release` 的最新运行记录，在 **Artifacts** 区下载（需登录 GitHub 账号）：

- `android-phone` — 安卓手机包（仅 arm64，瘦身后）
- `android-tv` — 安卓 TV 包（arm64 + armeabi-v7a 各一份）
- `ios-build` — 内含未签名 ipa
- `windows-exe` — 免安装便携包
- `windows-setup` — 安装包

**HarmonyOS**：可前往 [AppGallery 邀测](https://appgallery.huawei.com/apptest/7aFOio5UcOP) 参与体验（需华为账号）；鸿蒙包不随 GitHub Release 发布，AppGallery 正式上架以官方公告为准。

> 注：早期版本（v1.5 及以前）安卓产物为 `himi-sync-<版本>-<abi>.apk` 命名（不分 phone/tv，含 x86_64）。

## 快速开始

1. 启动媒体服务器（Emby，或飞牛 NAS 上的飞牛影视），确认可访问。
2. 打开 HIMI，进入 **服务器** 页，选择服务器类型（Emby / 飞牛影视），填写地址与账号添加。
3. 浏览媒体库，点击影片进入详情页即可播放。
4. （可选）低分辨率片源想要更清晰：设置 → 播放器配置 → 画质增强。
5. （可选）多人同步观影：详情页 **创建房间**，邀请好友输入房间码或扫描二维码加入，房主播放后全员自动同步。

## 技术栈

| 类别 | 技术 | 来源 |
|------|------|------|
| 框架 | Flutter 3.47（Dart SDK ^3.6） | https://flutter.dev |
| 状态管理 | Riverpod 2 | https://github.com/rrousselGit/riverpod |
| 播放引擎（主力） | MPV（原生 Surface / Qt 独立窗口，HDR 直出） | https://mpv.io |
| 播放引擎（备选，Android TV） | MDK（fvp 插件封装 [Bilibili MDK](https://github.com/bilibili/MDK)） | https://github.com/wang-bin/fvp |
| 播放引擎（iOS） | Erika（Rust 播放内核） | https://github.com/AimesSoft/Erika |
| Windows 播放窗 | Qt Quick + libmpv（本仓库 `native/windows_qt_player`） | https://www.qt.io |
| 实时通信 | Agora RTM 2 | https://github.com/AgoraIO-Extensions/Agora-Flutter-RTM-SDK |
| Windows RTM | himi_windows_rtm 插件（本仓库） | 本地插件 |
| 弹幕 | 弹弹 Play 协议兼容 | https://www.dandanplay.com |
| 网络 | Dio | https://pub.dev/packages/dio |
| UI | liquid_glass_widgets（vendored + 本地补丁） | https://github.com/sdegenaar/liquid_glass_widgets |
| 路由 | GoRouter | https://pub.dev/packages/go_router |

## 项目结构

```
lib/
├── main.dart      # 入口
├── core/          # 路由、TV 壳层等基建
├── models/        # 数据模型（AppSettings 等）
├── player_core/   # player_core 迁移层（统一引擎抽象 + 适配器）
├── providers/     # Riverpod providers
├── screens/       # 页面（home/detail/player/room/settings/cover_studio/tmdb/...）
├── services/      # 业务服务
│   ├── player/    #   多引擎抽象与平台会话（mpv_session_platform 等）
│   ├── danmaku/   #   弹弹 Play 弹幕
│   ├── cover_studio/  # 封面工作室 / 模板商店
│   └── rtm/       #   声网 RTM 房间
├── theme/         # 主题与配色
├── utils/         # 工具
└── widgets/       # 通用组件

native/
└── windows_qt_player/   # Windows Qt + libmpv 独立播放窗（QML 控件 + 玻璃 UI）

plugins/
├── himi_mpv_core/     # MPV 会话接口（跨平台抽象）
├── himi_mpv_android/  # Android MPV（Surface / 原生 UI）
├── himi_mpv_ohos/     # HarmonyOS MPV（XComponent / 原生 UI）
├── himi_mpv_windows/  # Windows MPV（原生窗口 / HDR 直出）
├── himi_ohos_rtm/     # HarmonyOS RTM（NAPI 直连）
└── himi_windows_rtm/  # Windows RTM
```

## 许可

本项目为公开项目，欢迎 Star 与 Issue 反馈。

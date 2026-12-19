# AGENTS.md

## 开发规范

1. 全程中文交流
2. 要求项目功能模块化设计，低耦合度，分布式开发
3. 每次完成一个功能或者修复完一个bug，务必编写相关测试并验证，交付用户之前，确保所有测试完整全部通过
4. 回答用户问题时，使用ask-question标签提问，不用plain text提问
5. 不要把安全隐私类文件传github,比如的github Api不要泄露，因为项目是公开库
6. 版本号各段（major/minor/patch）取值范围 0-99（如 1.2.0；不再出现 1.1.255 这类三位数补丁），构建号 `+N` 保持单调递增以保证 Android versionCode 可覆盖安装
7. 发布基础设施：`deps-mirror` release（存改名副本 `mdk-sdk-windows-x64.7z`）是 Windows 构建依赖，**严禁删除**；清理旧版本时只删 `v*` 标签/Release，勿动 `deps-mirror`。**测试包只随 tag / 手动触发**：出 app 测试包（android-phone/android-tv/windows-exe/windows-setup/ios）的 `release.yml`（Build & Release）**不随 push 自动跑**，push 后需手动 `gh workflow run release.yml --ref <branch>` 触发；push 自动跑的 `Windows Qt Player Build` 只是 Qt 播放器编译检查，**不出 app 测试包**。每次 push 后手动触发出测试包。**鸿蒙包不发 GitHub Release**（拍板 2026-12-01）——Release 只挂 android/ipa/windows 产物，鸿蒙 hap/app 走本地构建（`scripts/build_ohos_local.sh` → `dist/ohos/local/`）单独分发，勿上传到 Release
8. **发布说明写简短**：只列出**新增了哪些功能**；修复项一笔带过（统一写「修复一些已知问题」），不写根因分析和实现细节。**不按平台分章节**——相同功能/修复合并成一条，平台差异用括号注明（如「（安卓 TV）」）。`docs/release_notes_by_platform.md` 面向最终用户，不是技术报告

## 构建环境陷阱

### 鸿蒙 SDK 会串改依赖解析（必读）

`flutter_ohos` 的 `pub get` / `analyze` / `build` 会把
`.dart_tool/package_config.json` 里的 `flutter` 指向 `flutter_ohos`。
之后用 **stock Flutter** 跑 `flutter test` / `flutter analyze` 会报一堆：

```
The getter 'hasSelectedState' isn't defined for the type 'SemanticsFlags'
A value of type 'Tristate' can't be assigned to a variable of type 'bool'
```

**这不是代码坏了**，只是两套 SDK 的 `dart:ui` 不兼容。同理，鸿蒙 SDK
编译过的 `build/test_cache` 也会让 stock 测试报诡异编译错误。

**处理**：
- 手工用过鸿蒙 SDK 后，务必用 stock Flutter 重跑 `flutter pub get`
- `scripts/build_ohos_local.sh` 已内置 `trap`：构建结束（成功或失败）自动
  还原 `package_config.json` 并清 `build/test_cache`

### 安卓 libmpv 的 Vulkan 开关在 mpv-android 上游

libplacebo 的 Vulkan 后端（DV 元数据处理需要 compute shader）由
mpv-android 的 `buildscripts/scripts/libplacebo.sh` 控制：

    meson setup $build ... -Dvulkan=disabled

`build_android.sh` 在构建前 sed 替换为 `-Dvulkan=enabled`，并在构建后
用 `grep_binary libplacebo.so pl_gpu_vk` 验证。**改这个前先看上游**，
不要凭印象改 mpv.sh 或 ffmpeg.sh——Vulkan 开关只在 libplacebo.sh。

运行时由 `HimiMpvPlugin.isVulkanAvailable()`（Kotlin `System.loadLibrary`
验证）决定 `gpu-api=vulkan` 还是 `opengl`。

**CI 构建陷阱**：`release.yml` 的 `kernels` 任务复用最近一次成功的
`mpv-kernels.yml` 产物。改了 `scripts/mpv/**` 后必须等 kernels 构建完
再跑 release，否则 APK 里是旧 libmpv。

**内核查找别钉死分支（699 真因）**：release 的 kernels 查找曾写死
`branch=main`——feat 分支上新构建的内核（含 dovi_split 集成）永远被
忽略，release 一直复用 main 的旧内核（`libmpv.so` 零 dovi_split →
P7 EL 轨永不创建，真机恒报「未检测到增强层」）。现已改为当前分支优先、
main 兜底。**判断内核新旧别看构建号，直接查二进制**：

    unzip -p full-arm64-v8a.jar lib/arm64-v8a/libmpv.so > libmpv.so
    grep -ac 'dovi_split' libmpv.so     # 0 = 旧内核，P7 FEL 不可用

同理：`libavcodec.so` 有 `dovi_split` BSF **≠** mpv 会用它——
`libmpv.so` 侧集成（`mp_dovi_split_create`）才是 EL 轨创建的开关，
构建期两侧都要断言（`build_android.sh` 现有双断言）。

**mpv 0.42 `tls-verify` 默认翻转（700 真因）**：2026-05-28 起 mpv 默认
**开** TLS 验证，而内核不带 CA bundle → **合法证书也验证失败**
（mpv 报 `outdated CA bundle`）→ https 流全打不开 → 错误路径连锁闪退。
旧内核默认关验证所以一直侥幸正常。修法：`TlsCaService` 解包 vendored
Mozilla `assets/certs/cacert.pem` 到沙盒，`prepare` 写 `tls-ca-file`
（安卓 stream_curl→CURLOPT_CAINFO；鸿蒙 stream_lavf→ca_file；Windows
shinchiro 自带 CA 不受影响）。**别用 `tls-verify=no` 关验证了事**——
证书合法，恢复验证通过才是正解。服务器证书疑云先 `openssl s_client`
在线验证，别被 Dart 侧 `badCertificateCallback => true` 的防御写法误导
成「自签」错判。

**鸿蒙 P7 进度冻结（700 真因）**：ohcodec 零拷贝**双路**硬解（BL+EL 两个
AMediaCodec 实例）在部分设备挂起解码链 → 整机定格、进度不动，**开关两态
全冻**（EL 解码器创建与开关无关——配对滤镜 `update_vo_chain_el_pair`
只看有没有双层搭档）。安卓 mediacodec-copy / Windows d3d11 第二实例正常
故唯鸿蒙中招。修法（`ohos-mpv-el-guard.patch`，只动鸿蒙内核）：
1. EL 解码器强制软解（EL 仅 BL/2 分辨率，软解便宜；BL 照旧硬解）；
2. `dovi-el-split` 总闸——关 = EL 包不 dispatch + 配对滤镜不建
   （真省双流），开 = 恢复合成；Dart 仅鸿蒙下发（`MpvSessionPlatform.isOhos`）。
配套陷阱：两个补丁同改 `demux_mkv.c` 时**合成一个补丁**——
`apply_kernel_patch` 的恢复分支 `git checkout` 会把先应用的也抹掉。

**700 拍板：鸿蒙 EL 链路撤下等上游**。EL 补丁（dovi_split 移植 +
el-guard）虽已验证可编译，但 EL 双路解码整体在鸿蒙不稳，按拍板默认
**不启用**：`build_ohos.sh` 里 `OHOS_ENABLE_DV_EL=1` 才打补丁，默认
只播基础层（Kazumi 同款，天然不冻结）。Dart 侧鸿蒙短路（状态行
「— 鸿蒙 EL 等上游（现播基础层）」，不下发 vf/selected）。上游
（mpv-ohos / mpv）解决 EL 后一键 `OHOS_ENABLE_DV_EL=1` 重启或换
上游方案。安卓/Windows EL 照常（实测正常，不动）。

**音频直通（700，三端）**：设置「音频直通」主开关 +「PCM 转 AC3 兜底」
子开关（默认全关；子开关置灰依赖主开关）。下发在
`player_screen._applyAudioPassthrough`：`audio-spdif=<编码清单>`（鸿蒙
`ac3,eac3`——AC3 裸帧走 E-AC-3 兼容通路即 Kodi 技巧）+ 兜底
`af=lavcac3enc`（鸿蒙 `encoder=eac3`）。鸿蒙内核补丁
`ohos-mpv-ohaudio-passthrough.patch`（ao_ohaudio E-AC-3 直通，API 19+）：
IEC61937 burst 解析 + 16 位还原剥出裸帧（`ohaudio-passthrough-mode`：
2=裸帧默认 / 1=封装原样；**验证期双喂法**，`--dart-define=OHOS_PT_MODE=1`
切；验过即定稿）。安卓 AudioTrack IEC61937 / Windows WASAPI 原生吃
封装流，零内核改动。坑两条：①补丁 apply 调用**必须放 OHOS_ENABLE_DV_EL
门之外**（曾误入门内 → 补丁从未应用、产物无直通代码，钉子只查变量定义
没查调用点就会瞎）；②C 补丁的前置声明要放**调用点之前**（放在定义前
没用，-Werror=implicit-function-declaration 直接挂）。

### 安卓启用 Vulkan 的三个必踩坑

697 真机回归：启用 libplacebo Vulkan 后 app **启动即白屏**。链路是：

1. media_kit 插件静态初始化块 `System.loadLibrary("mpv")`
   （在 Flutter 插件注册时执行，即启动阶段）
2. `System.loadLibrary` 用 **RTLD_NOW** —— 要求所有符号立即可解析
3. libmpv.so 里有未定义 Vulkan 符号 → `UnsatisfiedLinkError`
4. Flutter 生成的 `GeneratedPluginRegistrant` 只 `catch (Exception)`，
   而 `NoClassDefFoundError` 是 **Error** → 冒泡 → 首帧不出 → 白屏

必踩的三个坑：

| 坑 | 现象 | 解法 |
|---|---|---|
| meson 交叉编译只走 pkg-config，NDK 无 `vulkan.pc` | `vulkan found: NO` | 手写 `vulkan.pc` |
| NDK 只有 API 24+ 目录才有 `libvulkan.so` stub（编译用 API 23） | 链接器 `unable to find library -lvulkan` | 倒序搜 36→24 拷到 prefix/lib |
| `VK_KHR_display` 是桌面扩展，连 API 35 stub 都没有 | RTLD_NOW 失败 → 白屏 | `-Wl,--defsym=<sym>=0` 定义为绝对 0 |

验证手段：用 Python 解析 APK 里 `libmpv.so` 的 `SHT_DYNSYM` 段，
列出 `shndx==0` 的符号。**必须为 0 个 Vulkan 符号未定义。**

**第四个坑（黑屏有声的真凶）**：mpv 的 Android 上下文名按 API 区分——

    视频输出 API      上下文名
    OpenGL            android
    Vulkan            androidvk

`gpu-api=vulkan` + `gpu-context=android` 等于拿 GL 上下文配 Vulkan API，
必然报 `Failed initializing any suitable GPU context!` → vo 起不来
→ **有音频无画面**。正确写法用优先级列表（逗号分隔，依次尝试）：

    gpu-api      = vulkan,opengl
    gpu-context  = androidvk,android

这样 Vulkan 可用就走 Vulkan（DV 的 libplacebo compute），失败自动回落
OpenGL，不会黑屏。

**注意 mpv 的遍历顺序**（`video/out/gpu/context.c` 的 `ra_ctx_create`）：
它按 **`gpu-context` 列表**逐个 `create_in_contexts`，再用 `gpu-api`
的类型列表过滤。所以顺序由 `gpu-context` 决定，两个列表必须成对写。

**坑 4.5：`gpu-api` / `gpu-context` 读回来是「配置列表」，不是实际值。**
两者都是 `OPT_SETTINGSLIST` 类型，`getProperty` 返回完整候选串
（`vulkan,opengl` / `androidvk,android`）。想看**实际生效**的后端必须读

    current-gpu-context      // → vo->context_name，如 `androidvk`

697 真机回归：面板拿 `gpu-context` 判 DV 能力，又叠加「`androidvk`
不含 `vulkan` 子串」的坑，于是把跑在 Vulkan 上的 P5 内容标成
「后端不支持 DV，画面会偏色」。判定逻辑现统一在
`lib/services/debug/render_backend.dart`（四端同构），关键词用 **`vk`**
覆盖 `androidvk` / `ohosvk`，并且**实际值优先**。

**第五个坑：Vulkan 能初始化但渲染不出帧**。优先级列表只覆盖「上下文
创建失败」。若 Vulkan 上下文创建成功、呈现却失败，mpv 不会回退 → 仍然
是有声无画。适配器因此加了第二级看门狗
（`MpvPlayerAdapter._maybeFallbackToSoftwareDecode`）：

    软解(hwdec=no) 下 3s 仍无画面
      + vo-configured == "no"
      + 安卓
    → 显式 gpu-api=opengl / gpu-context=android 并重载一次
    → 同时 HimiMpvAndroidSession.disableVulkanRendering()
      （本次运行内后续会话直接 opengl，不再每次黑 3 秒）

另外两条硬化措施：
- Manifest 加 `<uses-native-library android:name="libvulkan.so"
  android:required="false"/>`（Android 12+ 可见性策略）
- `hwdec` 保持 `auto` / `auto-copy`，**不要**显式写 `mediacodec`：
  显式值要求硬解直写 Surface，部分设备直写失败且不回退 → 黑屏有声。
  `hwdec=auto` 时 mpv 虽把 vulkan 硬解纳入候选，但只有在 Vulkan 上下文
  初始化成功后才用，且 `hwdec-software-fallback=yes` 会兜底。
- MainActivity 用 `catch (Throwable)` 包住 `super.configureFlutterEngine`
  ——再出问题也不会白屏，至少能打出可诊断日志

**第六个坑（Vulkan 起不来的真因）：libplacebo 有 Vulkan 后端 ≠ Vulkan 能用。**

`pl_gpu_create_vk()` 里第一件事是建 GLSL→SPIR-V 编译器
（`src/vulkan/gpu.c` → `pl_spirv_create()`）。libplacebo 只在

    #ifdef PL_HAVE_SHADERC   → src/glsl/spirv_shaderc.c
    #ifdef PL_HAVE_GLSLANG   → src/glsl/spirv_glslang.c

两个宏之一存在时才把编译器放进 `compilers[]`；都没有时：

    pl_fatal("Failed initializing any SPIR-V compiler! ...");
    return NULL;            // → pl_gpu_create_vk() 失败
                            // → mpv: Failed initializing any suitable GPU context!
                            // → 静默回落 OpenGL（有声有画，只是 DV 退化成静态峰值）

上游 mpv-android 的 `libplacebo.sh` 是 `-Dvulkan=disabled`，所以它从不需要
SPIR-V 编译器；**我们只把 vulkan 改成 enabled、没补 shaderc，就等于开了个
永远起不来的 Vulkan**。正确做法（照抄 mpv-ohos 的构建）：

    -Dvulkan=enabled -Dshaderc=enabled   # libplacebo
    # 另需独立构建 shaderc（CMake+Ninja，静态），并把
    # shaderc_combined.pc 改名成 shaderc.pc（默认那个指向 -lshaderc_shared）

**怎么判断编没编进去**（比看 meson 日志可靠）：

    grep -a 'Initialized SPIR-V compiler' libmpv.so

这条 slog 在 `compilers[]` 为空时是死代码，字符串会被编译器消除。所以
**有 = 至少一个编译器在；没有 = Vulkan 必然起不来**。`build_android.sh`
已把这条做成构建期断言（还有 `shaderc_compile_into_spv`）。

> 反例参考：`NextPlayerCloud/NeoPlayer` 自带的 libmpv 两个字符串都有、
> 并且链了 glslang（`_ZN7glslang` 上千个符号），所以它的 `androidvk` 能用。

**Vulkan 下 hwdec 必须 copy-back**：MediaCodec 直通（HW+）输出的是
ANativeWindow Surface，Vulkan 没有帧导入互操作 → 解码成功但出不了画面。
`_sessionHwdec()` 因此收敛到 `mediacodec,mediacodec-copy,no`。

### Impeller 全开拍板（703，勿回退）

「都开 Impeller，播放器问题再解决」——**安卓 Manifest 的
`io.flutter.embedding.android.EnableImpeller` = `true` 是单一事实源**，
fvp（`FvpPlugin.java:57`）读同一 meta-data 成对注册 SurfaceProducer。
动机：导航水滴的**原生抬起透镜**（彩边/双位移折射）硬依赖
`ImageFilter.isShaderFilterSupported`（Impeller 专属），Skia 下整条路径
静默跳过 → 水滴只剩淡椭圆。鸿蒙侧事实源 =
`ohos/entry/src/main/resources/rawfile/buildinfo.json5` 的
`enable_impeller`（已 true；`flutter build hap` 无 `--enable-impeller`
flag，只有 run/test 有，构建不改写该文件）。

历史风险已拍板接受：v1.1.61 开 Impeller 曾在 RK3528 盒子黑屏有声
（旧引擎外部纹理合成不出帧）；现 media_kit(vendored) 走
`createSurfaceProducer`、fvp 自动成对、himi_mpv 走 PlatformView，三条
链路均 Impeller 就绪。**播放器回归出问题再逐个解决，别把 Impeller 关回去**
（守卫测试 `test/android/manifest_impeller_test.dart` 锁 `true`；XML 注释
禁止连续 `--`，`ManifestMerger2` 会挂）。

### mpv 属性字段名必须查源码，不能凭印象

697 真机回归：面板把杜比 P5 显示成「非 DV 内容」。根因是凭空写了
`video-params` 里不存在的 `dovi-profile` 字段。事实是：

| 想读 | 错误写法 | 正确路径 |
|---|---|---|
| DV Profile | `video-params/dovi-profile` | `current-tracks/video/dolby-vision-profile` |
| DV Level | `video-params/dovi-level` | `current-tracks/video/dolby-vision-level` |
| 信号峰值 | 直接当 nits | `video-params/sig-peak` 是 `max_luma/100` 的**倍数**，×100 才是 nits |

**更隐蔽的坑**：测试会「通过」——因为断言的是自己的错误假设
（`jsonEncode({'dovi-profile': 5})` 当然能解析出 5）。防法是把 mpv
真实字段表固化进 `test/services/mpv_field_names_697_test.dart`。

**鸿蒙限制**：`MpvLib` 只暴露 `getProperty`(number) / `getPropertyBool`
/ `getPropertyString`，**不支持 NODE**——整块 `video-params` 读出来是
空串。必须走**标量子属性**路径（`video-params/primaries` 这种）。

### QML 的 `font.pixelSize` 只接受整数

写 `font.pixelSize: 10.5`（想对齐 Flutter 的 10.5px）不会「四舍五入」，
而是报：

    Invalid property assignment: int expected

后果不是字号不准，而是**整个 Overlay.qml 加载失败** → Windows Qt 播放窗
启动即回退到 Flutter 内置窗口。CI 的「QML 冒烟自检」能抓到，但装机前
就该避免：需要小数时用整数近似。

**更隐蔽的变体（699 真机）**：同样的错误写在 `Repeater` 的 delegate 里
**不会崩整个 Overlay**，只会让**该 delegate 创建失败**：

    面板显示「弹幕 总 3353 · 在屏 20」，画面里一条弹幕都没有

根因是 `fontSize = 25 × danmakuFontSize(0.5) = 12.5`。排查线索：同文件
里其他字号（`Theme.captionSize`=12 等）全是整数，**只有弹幕那处是算出来
的小数**。所以凡是「算出来的字号」，一律

    readonly property int fontSize: Math.round(base * scale)

声明类型也要写 `int`（写 `real` 会让 QML 认为可能收到小数）。

### QML 属性名不能遮蔽全局单例（`playerState`）

`playerState` 是 `qmlRegisterSingletonInstance` 注册的**全局单例**。
在子组件里再声明同名属性会**遮蔽**它：

```qml
// DanmakuLayer.qml —— 错
property var playerState: null
// Overlay.qml
DanmakuLayer { playerState: playerState }   // ← 自赋值！
```

QML 报 `Binding loop detected for property "playerState"`，然后读到 null。
699 真机的后果是**弹幕时钟恒 0**（`currentPos()` 拿不到
`danmakuPositionMs`）→ 时间窗全被判「超前过多」丢弃 → 一条都不画，
而面板仍然显示「在屏 20」（那个数由 Dart 侧算，与 QML 无关）。

**正确做法**：换个名字传引用，例如 `stateRef: playerState`。
CI 的 QML 冒烟自检会把这条 `WARN` 打出来——**别忽略冒烟日志里的
Binding loop**，它不是噪音。

### 弹幕数据源要跟着播放位置推进（两条推送链路不同）

安卓/鸿蒙与 Windows Qt 走**完全不同**的推送链路：

| 端 | 链路 | 节拍 |
|---|---|---|
| 安卓 / 鸿蒙 | `_pushNativeUiState()`（同进程原生宿主） | **200ms 轮询**（`_pollTimer`） |
| Windows Qt | `_syncNativePanelData()` → `qt.pushNativeState()` | 仅**事件**触发 |

所以给安卓/鸿蒙加「每帧重算」的东西（如弹幕时间窗 `_buildDanmakuWindow`），
在 Qt 侧**不会自动生效**——必须显式挂到 `_positionTimer`（500ms）里。
699 真机症状：面板「总 3353 · 在屏 0 · 时钟 145030ms」（时钟对、窗口死）。

> 排查口诀：**时钟对 + 在屏 0** ⇒ 数据窗口没跟着位置重算，不是渲染问题。

### 弹幕匹配与弹幕弹窗（694 M1–M5，借鉴 NeoPlayer 只抄设计）

匹配链路（四端同构，Dart 单实现）：

```
匹配记忆（持久，manual 永久/auto 30 天）→ 6h 内存缓存
  → match(剧名.SxxExx，619 系列名重试) + search 并行
  → 8 桶排序（集号命中+同年/错源排除/年份降权）+ 同桶相似度 tiebreak
  → 逐候选试（上限 12）
```

多服务器：**并发**搜索 + 严格优先级仲裁（`runDanmakuServers`——低优先级
先到也等高优先级定局；高优先级命中立即返回）+ 每源 15s 超时。
记忆仓库（`DanmakuMatchMemory`）写操作串行化，防并发命中丢条目。

**弹幕弹窗**：全平台「点击弹幕开关按钮 → 弹窗」（不搞长按）。弹窗内含
动效开关（视觉主角）+ 绑定状态 + 搜索/换绑 + 解除绑定；入口按钮图标随
开关状态变色。四壳同构：Flutter `DanmakuControlSheet` / Windows Qt
`DanmakuPanel.qml` / Android TV `PANEL_DANMAKU` / 鸿蒙 ArkTS
`DanmakuPanel.ets`（挂 `NativePlayerPanel` 分发），搜索绑定全在
`DanmakuSearchController`（壳只发命令 + 渲染状态回流
`danmakuBinding`/`danmakuSearchResults`）。TV 无输入法：空关键词 = Dart
用预填标题直接搜索。绑定 = 写 manual 记忆 + `_loadDanmaku(force)`，
走「记忆优先」路径立即生效；匹配失败文案指向弹窗入口。

> 鸿蒙壳教训：**播放器 UI 是 ArkTS 原生**（`himi_mpv_ohos` HAR 的
> `HimiNativePlayerView` 子窗口），不是 Flutter——弹幕弹窗这类播放器内
> UI 改动必须四壳齐改，鸿蒙壳别漏。ArkTS 不踩 QML 的 pixelSize/属性
> 遮蔽坑，但 @State 必须 build 显式读取（589 教训，本壳经 @Prop
> revision + 宿主快照驱动）。

### Anime4K 实时画质增强（694，借鉴 NeoPlayer 只抄设计）

mpv `glsl-shaders` 管线。着色器资产按 **MIT vendor**（`third_party/anime4k/`，
16 文件：14×bloc97/Anime4K + 2×Artoriuz/ArtCNN，见 `NOTICE.md` + 双 LICENSE）。
**链组装/守卫/接入代码全自写**（`lib/services/player/anime4k/`），只抄语义。

**链组装**（`anime4k_catalog.dart` 纯表驱动，可单测）：8 模式 × 3 质量
（Fast/Balanced/High→CNN 尺寸 S/M/L）。链语义（mpv 有序执行：超分在前、
修复在后、钳制收尾）：

| 模式 | 链 |
|---|---|
| A  | AutoDownscalePre_x2 → Upscale_CNN_x2 → Restore_CNN |
| A+ | A 但 Restore 换 Soft 变体 |
| B  | A 但 Upscale 换 Denoise 变体 |
| B+ | A 但 Upscale→Denoise、Restore→Soft |
| C  | A 的链 → Clamp_Highlights |
| C+ | B+ 的链 → Clamp_Highlights |
| ArtCNN | 端到端（Fast=C4F16，其余=C4F32） |

> **坑**：C+ 的 `denoise` 判定要含 `cPlus`（C+ = B+ 的链 + Clamp，B+ 含
> Denoise）。初版漏了 `cPlus`，被链矩阵单测抓住——**别信注释，跑测试**。

**守卫**（`Anime4KGuard`，借鉴 NeoPlayer QualityGuard）：关/`off` 短路 ·
4K+（长边 ≥3840）默认跳过（`anime4kIn4k` 强开）· HDR/DV 默认跳过
（`anime4kOnHdr` 强开）。拦截/关闭一律 `glsl-shaders=''`（换内容不残留）。

**解包**（`Anime4KAssets.ensureUnpacked`）：mpv 只吃**文件路径**，故把
Flutter assets 解包到 `getApplicationSupportDirectory()/anime4k$assetVersion/`
（幂等，`.ok` 标记；换着色器递增 `assetVersion` 触发重解包）。测试用
`debugDirOverride` + fake `AssetBundle` 注入（`Anime4KPipeline.apply` 也留
`bundle` 参数，默认 `rootBundle`）。

**属性写入**：`glsl-shaders` 值 = 绝对路径列表，分隔符 unix `:` / windows
`;`（`Anime4KPipeline.listSeparator`）。四端路由：Windows Qt 走
`QtPlayerAdapter.setMpvProperty`（管道 `setProperty` 命令），其余走
`_player.setProperty`。应用时机（`player_screen._applyAnime4K`，签名变化才
重放）：初始化尾 + `_videoNativeSize` 就绪后 + 500ms `_positionTimer` 签名检查。

**真机验证入口**：三端调试面板（QML/ArkTS/Kotlin）都加了 **A4K 状态行 +
点击 `toggleAnime4K`** 隐藏开关（正式 UI 鸿蒙一期按拍板项 C 隐藏，
`!isOhos` 门控）。状态串 `anime4kStatus` 是 Dart 管线产物（跨端一致），经
`NativePlayerState`/`PlayerState`(C++)/`NativePlayerUiState`(ArkTS)/
`AndroidNativePlayerState` 透传到各面板。

### Windows：Qt 逻辑像素 ↔ Win32 物理像素，交界必换算 dpr

Qt 6 高 DPI 缩放恒开：`QWindow::setGeometry`/`QScreen::geometry` 是
**逻辑像素**；Win32 `GetClientRect`/`MapWindowPoints`/`SetWindowPos`/
`CreateWindowEx` 是**物理像素**。**100% 缩放两者相等 = 侥幸正确，不是
对**——125%/150% 混用即乱（694 真机回归：Win11 控件层放大偏移飘出宿主、
视频避让错位，Win10 100% 全正常）。

换算约定（`native/windows_qt_player`）：物理 → 逻辑 **÷dpr + qRound**
（`followParentOnce` / `syncOverlayGeometry`）；逻辑 → 物理 **×dpr**
（`MpvWindow::insetToPx`）。新写任何 Win32 ↔ Qt 交界先问单位；自检日志
带 `dpr=`（截图即诊断）。回归测试：`windows_dpi_overlay_test.dart`。

### `opaque:false` 路由的下层「可见却点不到」——ModalBarrier 吞点击（698）

`ModalRoute.buildModalBarrier` **无条件**返回全屏 `ModalBarrier`（即使
`barrierColor` 为 null），其内部 `_ModalBarrierGestureDetector` 用
`HitTestBehavior.opaque` 吞掉**所有**点击；`dismissible=false` 时被点还会
`SystemSound.play(alert)`（系统 beep）。

所以「上层路由 `opaque:false` + `SizedBox.shrink`，让下层详情页透出」
这个设计**只能让下层可见、不能让它可交互**——点击全被上层的透明 barrier
吸收，下层按钮 `onPressed` 根本不触发（ESC 是键盘事件，不受 barrier 影响，
所以「点返回没用、ESC 能返回」）。曾误判为导航逻辑问题，连换 pop 两次 /
popUntil / context.pop / go('/') 都无效，根因在 barrier。

修法（`lib/core/no_barrier_page.dart`）：自定义 `Page`/`PageRoute` 覆写
`buildModalBarrier()` 返回 `SizedBox.shrink()`，仅用于「上层零尺寸、须把
交互让给下层」的单人 Qt 播放页（`/player` 在 Windows 非房间时）；房间/
常规全屏内容自带 hit-test，barrier 照旧挡下层，**别全局移除**。回归测试：
`test/core/go_root_deep_stack_test.dart`（含 `CustomTransitionPage` 复现组）。

### media_kit 不是引擎（694 引擎收敛，别再混）

引擎收敛表（`PlayerEngineFactory.supportedEngines`，681 起）：

| 平台 | 引擎 | 播放器内切换 |
|---|---|---|
| Android 手机 | 仅 MPV | ✗ |
| Android TV | MDK / MPV（694 移除 Erika） | ✓ 底栏 |
| HarmonyOS | 仅 MPV | ✗ |
| Windows | 仅 MPV（Qt 独立播放窗） | ✗ |
| iOS / iPadOS | 仅 Erika | ✗ |

**`media_kit` / `media_kit_video` 包 ≠ media_kit 引擎**。media_kit 引擎层
（`NipaMediaKitAdapter` / `MediaKitPlayerAdapter` / `PlayerEngine.mediaKit`）
已随 694 死码清理整体移除——它不属于表中任何平台。但这两个包**活得很好**：
它们是 **himi_mpv（MPV 引擎）的 libmpv 驱动 + 纹理通道底层库**，
`himi_mpv_android` / `himi_mpv_windows` 直接使用其 `Player` /
`VideoController`（"libmpv 由 media_kit 驱动"）。同理
`media_kit_libs_android_video` / `media_kit_libs_windows_video` 是
**libmpv 原生库供给包**（安卓 `System.loadLibrary("mpv")` 的 jar、
Windows `libmpv-2.dll`），CI 经 `MEDIA_KIT_ANDROID_LIBMPV_DIR` /
`MEDIA_KIT_LIBMPV_DIR` 换自建完整版。**删依赖前先问：谁在消费 libmpv？**

连带事实：MPV 引擎 **texture 档路径恒为 `vo=gpu`**（`resolveMpvVo`）——
media_kit 的 Android `VideoController` 走 TextureRegistry Surface + wid +
vo=gpu，传别的值 `VideoOutput.Resize` 永不触发 → 纹理 id 恒 null。
iOS 走 Erika 不消费 libmpv，**不带** `media_kit_libs_ios_video`，
`MediaKit.ensureInitialized()` 只在安卓/Windows 调。

### 鸿蒙本地构建所需工具链

`scripts/build_ohos_local.sh` 会自动探测，但需知道这些位置：

| 依赖 | 位置 | 缺失时的报错 |
|---|---|---|
| `npm` | `~/harmonyos-clt/tool/node/bin` | `ProcessException: Failed to find "npm"`（栈全是 flutter_tools 内部帧） |
| `java` | `~/.local/jdk-17.0.21+9-jre/bin` 或 DevEco JDK | `Error Code: 00308018 / spawn java ENOENT` |
| `hvigorw` | `~/harmonyos-clt/bin` 或 `~/harmonyos-clt/hvigor/bin` | `ProcessException: Failed to find "hvigorw"`（`assembleHap` 直接 exec 它） |
| SDK 根 | `~/harmonyos-clt/sdk` | `ohos_pack.sh` 直接退出 |

`OHOS_BASE_SDK_HOME` 与 `DEVECO_SDK_HOME` 需**同时**设置。

**内核构建（`scripts/mpv/build_ohos.sh`）额外工具链**——裸机/无 sudo 时
`~/.local/bin` 自举（700 实测）：

| 缺失 | 现象 | 无 sudo 解法 |
|---|---|---|
| `readelf` | `缺少命令: readelf` | 软链 `~/ohos-sdk/.../llvm/bin/llvm-readelf` |
| `bzip2` | `tar (child): bzip2：无法 exec` | Python `bz2` 写 shim（tar 只走管道） |
| `make` | `make: 未找到命令` | `apt-get download make` + `dpkg -x` 拷 `usr/bin/make` |
| `meson/ninja/cmake` | meson wrap 报缺 | `pip install --user --break-system-packages` |
| `gperf` | `Subproject gperf is buildable: NO` | `apt-get download gperf` + `dpkg -x` |
| host `gcc`/`ld` | FFmpeg configure `Host compiler lacks C11` | `gcc/cc/g++` shim → SDK clang（`--rtlib=compiler-rt`）+ `dpkg -x binutils binutils-x86-64-linux-gnu libbinutils binutils-common libsframe1 libctf0 libctf-nobfd0`，库拷 `~/.local/lib` 并 `LD_LIBRARY_PATH` |
| `python3-venv` | mbedtls `ensurepip is not available` | `python3` wrapper 拦 `-m venv`：`--without-pip` 创建 + PYTHONPATH 注入 ensurepip shim 引导 pip（venv 子进程会 `pop PYTHONPATH` 且禁 user-site，**只有 wrapper 一条路**） |
| rustup | `curl sh.rustup.rs` 挂 | 已装则跳过——`build_ohos.sh` 现已 PATH 前置再判缺失 |

**鸿蒙 SDK 必须 ≥ 3.41（liquid_glass_widgets 1.25.2 硬要求，1.6.39 起）**：
①款导航栏照搬官方 iOS27 液态玻璃，`liquid_glass_widgets` 1.25.2 用了
Flutter 3.41+ 的 `FilterQuality`/`PageTransitionsBuilder`/`overlayLocation`
等 API，**旧的 `oh-3.35.7-release` 编译不过**（一屏 `filterQuality` /
`PageTransitionsBuilder not found`）。做法：
1. `~/flutter_ohos` 切官方 `oh-3.41.9-release` 分支（`git fetch origin oh-3.41.9-release` 后 checkout）；
2. 该分支**未含** 3.35.7 上的 **hybrid platform view 本地补丁**
   （`_HybridOhosViewControllerInternals` 的 `setSize`/`setOffset` 实现，原版直接
   `throw UnimplementedError`）——`himi_mpv_ohos` 播放器用 `PlatformViewLink`
   走 hybrid，**不补 = 运行时播放器崩**。需按 3.41.9 基类签名重打（`setOffset`
   已无 `transform` 参数，只发 `offset` 的 id/top/left）；
3. **`pub.dev hosted ^1.25.2` 不能用**：`flutter_ohos` 的版本串恒报 `3.35.7`
   （即使 3.41.9 分支，实际 Dart 3.11），hosted 的 `flutter: ">=3.41.0"` 会被
   拒。故 `pubspec.yaml` 用 **path 依赖 `third_party/liquid_glass_widgets`**
   （官方 **1.27.0** 源码原样 + 三处本地补丁：①pubspec `flutter` 下限放宽到
   `>=3.35.0`；②`shaders/progressive_blur.frag` `kMaxTaps` 128→64
   （`[PATCH himi 713]` 编译瘦身，`test/services/shader_diet_guard_test.dart`
   钉死）；③`glass_text_magnifier.dart` 穷举 `switch(defaultTargetPlatform)`
   改桌面名单 if（`[PATCH himi 766]`——flutter_ohos 枚举含 `TargetPlatform.ohos`，
   穷举 switch 鸿蒙编译失败；重同步官方包后三补丁必须重打））。
   升级 SDK 后需 `rm -rf ohos/oh_modules ohos/entry/build` 清旧缓存再构建；
4. `ohos/entry/src/main/ets/pages/Index.ets` 的 `FlutterPage` 在 3.41 已移除
   `xComponentOpaque` 参数，需删（向后兼容旧 SDK）。

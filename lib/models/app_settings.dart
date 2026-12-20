import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:himi_syncwatch/models/top_bar_clock_format.dart';
import 'package:himi_syncwatch/services/danmaku/danmaku_server.dart';
import 'package:himi_syncwatch/models/version_preference.dart';

class AppSettings {
  /// 存档数值归一：缺失/非法回退 [fallback]，越界钳到 [min]/[max]。
  static int _clampInt(Object? raw, int fallback, int min, int max) {
    final value = raw is num ? raw.toInt() : fallback;
    return value < min ? min : (value > max ? max : value);
  }

  static double _clampDouble(
      Object? raw, double fallback, double min, double max) {
    final value = raw is num ? raw.toDouble() : fallback;
    return value < min ? min : (value > max ? max : value);
  }

  // ── 首页来源 / TMDB 聚合模式 ──
  /// 首页来源：'server'（默认，当前服务器）/ 'tmdb'（跨服务器 TMDB 聚合）。
  static const List<String> homeSourceModes = ['server', 'tmdb'];

  /// TMDB 观看区域（watch/providers 与 discover 的 watch_region）。
  static const List<String> tmdbWatchRegions = [
    'US',
    'GB',
    'CA',
    'AU',
    'JP',
    'KR',
    'HK',
    'TW',
    'SG',
  ];

  // ── MDK 网络流缓冲（setBufferRange / demux.buffer.ranges，下次起播生效）──
  /// 最小缓冲（setBufferRange min，ms）：队列排空进入 Buffering 后需再
  /// 攒够该时长才恢复 → 越大越不易"一顿一顿"、起播/恢复越慢。
  static const mdkBufferMinMsLower = 100;
  static const mdkBufferMinMsUpper = 8000;
  static const mdkBufferMinMsDefault = 3000;

  /// 最大缓冲（setBufferRange max，ms）：缓冲上限，`0` = 无限；越大越扛
  /// 网络抖动（官方称不影响延迟），代价是内存占用。
  static const mdkBufferMaxMsLower = 0;
  static const mdkBufferMaxMsUpper = 60000;
  static const mdkBufferMaxMsDefault = 10000;

  /// 段缓存区间数（demux.buffer.ranges）可选档位，`0` = 关闭。
  static const demuxCacheRangeOptions = <int>[0, 2, 4, 8, 16, 32];
  static const demuxCacheRangesDefault = 8;

  /// 归一缓冲上限：`max != 0` 且 `max < min` 时抬到 min（0 = 无限不处理）。
  static int normalizeBufferMax({required int minMs, required int maxMs}) =>
      (maxMs != 0 && maxMs < minMs) ? minMs : maxMs;

  final String decodeMode; // 'auto', 'hw', 'sw'

  /// 用户是否手动设置过解码方式（TV 模式默认硬解不覆盖手动选择）。
  final bool decodeModeUserSet;

  /// 播放内核 id：'' = 平台默认；'mdk' / 'erika' / 'mpv'。
  final String playerKernel;

  // ── 694：Anime4K 实时画质增强（mpv glsl-shaders；默认关）──
  /// 总开关。
  final bool anime4kEnabled;

  /// 模式 id（见 `Anime4KMode`：off/a/a_plus/b/b_plus/c/c_plus/artcnn）。
  final String anime4kMode;

  /// 质量 id（fast/balanced/high → S/M/L）。
  final String anime4kQuality;

  /// 4K+ 内容强开（默认关：防过热）。
  final bool anime4kIn4k;

  /// HDR/DV 内容强开（默认关：管线兼容未实测）。
  final bool anime4kOnHdr;
  final bool showSyncDebug;

  // ── 698：SDR→HDR 增强（mpv 直出 + 可选动态上映射着色器）──
  /// ① SDR→HDR 直出（mpv `target-trc=pq` + `target-peak`；独立开关）。
  final bool sdrToHdr;

  /// ① 目标峰值亮度（nits，默认 1000）。
  final int sdrToHdrTargetNits;

  /// ② 动态亮度增强着色器（移植 ReShade HDR Dynamic Up-Mapping；与
  /// Anime4K **单选互斥**，UI 走「增强着色器」单选）。699 起与开关①
  /// 解耦：跟随「输出是否 HDR」生效（HDR 片源或开直出），SDR 输出不应用。
  final bool dynamicBrightness;

  /// 699：杜比视界 P7 FEL 增强层合成（mpv 0.42+ / gpu-next）。
  ///
  /// 【默认关】FEL 逐帧合成有 GPU 开销（低端设备保守）；P7 内容默认播
  /// 基础层，手动开启才合成增强层。开关 = 选中/取消 EL dependent 轨。
  final bool dvFel;

  /// 音频直通（bitstream passthrough）：AC3/E-AC3/DTS/TrueHD 不本地解码，
  /// IEC61937 封装直发功放/回音壁。
  ///
  /// 【默认关】部分盒子 IEC61937 AudioTrack 创建会失败（mpv 有回落但
  /// 保守起见默认关）；需外接功放/回音壁且系统输出设 RAW/直通才有意义。
  /// 鸿蒙仅支持 E-AC3（Dolby Digital+/Atmos，API 19+）。
  final bool audioPassthrough;

  /// PCM 转 AC3 兜底（子开关，仅 [audioPassthrough] 开时有效）：
  /// 多声道 PCM（AAC 5.1/FLAC 等）转 AC3 640k 透传——老功放兜底。
  ///
  /// 【默认关】转码有 CPU 开销 + 略损音质；现代无损功放不需要。
  /// 鸿蒙侧转 E-AC3（系统仅 E_AC3 接口）。
  final bool audioPassthroughFallback;

  // ── MDK 引擎专属（网络流缓冲，下次起播生效）──
  /// setBufferRange 的 min（ms，默认 3000）：网络流抗抖动垫。
  final int mdkBufferMinMs;

  /// setBufferRange 的 max（ms，默认 10000，0 = 无限）：缓冲上限。
  final int mdkBufferMaxMs;

  /// demux.buffer.ranges（默认 8，0 = 关闭）：demuxer 段缓存区间数。
  final int mdkDemuxCacheRanges;

  // ── 检测更新（v1.2.30）──
  /// 上次自动/手动检查更新的时间（ms since epoch，0 = 从未）。
  final int lastUpdateCheckAt;

  /// 用户选择「忽略此版本」的版本号（空串 = 未忽略）；只拦该版本。
  final String skipUpdateVersion;

  /// 新版本自动提醒开关（false = 弹层里选过「永不提醒」，
  /// 连检查都不再发起；可在关于页重新打开，保留手动检查）。
  final bool updatePromptEnabled;

  /// 播放页顶栏显示网速（真实下载速度，MB/s）。
  final bool showNetworkSpeed;

  /// 跳过片头/片尾总开关（默认关；关闭时不检测、不提示、不显示手动标记）。
  final bool skipIntroOutroEnabled;

  /// 709：读取服务器官方片头片尾标记（Emby Segments API）。
  /// 默认关闭——手动设置始终优先；开启后仅在手动未设置的类型上采用
  ///（与同类软件同源：Emby/Jellyfin/Infuse 官方客户端读的即此标记）。
  final bool useServerSegments;

  /// 检测到片头/片尾后自动跳过（默认关；需总开关同时开启）。
  final bool autoSkipIntroOutroEnabled;

  /// 播放页顶栏正中的系统时间格式；默认关闭。
  final TopBarClockFormat topBarClockFormat;

  /// 播放倍速（0.5~3.0，跨会话持久化；房间联播时由房主节奏接管）。
  final double playbackSpeed;
  final bool stereoDownmix;

  /// 766：Erika（iOS）后台播放——切后台/锁屏继续播音频（控制中心可遥控）。
  /// 需 Info.plist UIBackgroundModes: audio（已就位）。
  final bool erikaBackgroundPlayback;

  /// 766 阶段 4：Erika（iOS）超分档（follow/MetalFX/VSR/FSR1）。
  /// 默认 follow = 复用现有 Anime4K 画质增强设置映射。
  final String erikaUpscalerChoice;

  /// 823：iOS/Erika 网络预读窗口（MB）→ `httpReadAheadBytes`。
  ///
  /// Erika 原生默认仅 2 MiB：40 Mbps 片源只够 0.4 秒，点「继续播放」时
  /// 网络一抖就报「播放失败」。默认提到 32 MB（≈6.5 秒 @40 Mbps），
  /// 与 MPV 侧的 `demuxer-max-bytes` 对齐。
  final int erikaReadAheadMb;

  /// 823：iOS/Erika 回退缓存（MB）→ `httpBackBufferBytes`（往回拖免重下）。
  final int erikaBackBufferMb;
  final String audioRenderer; // 'auto', 'aaudio', 'opensl', 'audiotrack'
  /// 用户是否手动设置过音频后端（用于把旧版落盘默认值 'AudioTrack'
  /// 迁移为新默认 'auto'，同时保护用户主动选择的 AudioTrack）。
  final bool audioRendererUserSet;
  final bool deepDiagnostics; // 深度诊断：抓取 mdk 内部日志以获取实测帧率
  final bool glassUi;

  /// 698 N15-E：底部导航栏样式（NavBarStyle.name，注册表式）。
  /// 默认 `glassCapsule`（玻璃水滴款）；未知值容错回默认。
  final String navBarStyle; // 液态玻璃特效开关（低端设备可关闭）

  /// 698 N43 明暗模式三档：经典模式(明)='light' / 深色模式(暗)='dark' /
  /// 跟随系统='system'（默认）。
  final String appearanceMode;


  // ── 液态玻璃可调参数（v1.1.84，null = 使用 liquid_glass_widgets 默认）──
  /// 磨砂模糊强度（逻辑像素，包默认 5）。
  final double? glassBlur;

  /// 玻璃厚度/折射深度（包默认 20）。
  final double? glassThickness;

  /// 折射范围（shader edgeZone，逻辑 px；null = 应用默认 20，
  /// 滑杆 20~24，仅 Skia standard 路径生效）。
  final double? glassEdgeZone;

  /// 玻璃内饱和增强（1.0 = 关，包默认 1.5）。
  final double? glassSaturation;

  /// 色散强度（0 = 关，包默认 0.01）。
  final double? glassChromatic;

  /// 高光强度（0~1，包默认 0.5）。
  final double? glassLightIntensity;

  /// 折射率（standard 路径弱作用于 uData3.z，观感影响很小；保留字段兼容持久化）。
  final double? glassRefractiveIndex;
  final int? themeColor; // 主题色 ARGB（首页/壳层背景），null = 跟随默认底色

  /// 应用图标 id：null = 默认（default）；'artistic'/'mint'/'glass' = 备用图标。
  /// 仅 Android/iOS 生效；写入后由 AppIconService 应用到系统。
  final String? appIcon;

  /// 分类页网格每行海报数（全平台）：null = 自动跟随屏幕，
  /// 数字 = 指定列数（屏幕放不下时按最小列宽自动压回）。
  final int? categoryColumns;

  /// 视频版本偏好（多版本排序/默认选用的优先级），逗号分隔的
  /// [VersionPreference.name]；空 = 用默认顺序（[VersionPreference.decode] 补齐）。
  final String versionPreference;

  /// 服务器页视图模式：'list'（列表，默认）/ 'grid'（网格）。
  final String serverViewMode;

  /// 首页来源模式：'server'（当前服务器）/ 'tmdb'（TMDB 聚合模式）。
  final String homeSourceMode;

  /// TMDB v3 API Key 或 v4 Read Access Token（保存在安全存储；空 = 未配置）。
  final String tmdbApiKey;

  /// TMDB API 基地址（可填反代），空 = 官方 `https://api.themoviedb.org/3`。
  final String tmdbApiBase;

  /// TMDB 图片基地址（可填反代），空 = 官方 `https://image.tmdb.org/t/p`。
  final String tmdbImageBase;

  /// TMDB watch region（流媒体平台可用区域），默认 US。
  final String tmdbWatchRegion;

  /// OMDb API Key（可选；评分徽章 IMDb/烂番茄影评/Metacritic 数据源）。
  /// 留空使用内置免费 key（698 N3）。
  final String omdbApiKey;

  final bool traktAutoSync;

  final int traktSyncIntervalMinutes;

  final String traktDisabledServerIds;

  final bool tvMode; // TV 模式：遥控器 D-pad 操控适配（Android TV/盒子）

  /// 手机同步到 TV 功能开关（服务器页电视机控件显示；关闭仅藏 UI）。
  final bool tvSyncEnabled;

  /// 首页顶部轮播开关（随机海报，每 5 秒切换；非 TV 模式生效）。
  final bool homeCarousel;

  /// 用户是否手动设置过 TV 开关（策略 A：设置过则自动识别不再覆盖）。
  final bool tvModeUserSet;

  /// Android 视频输出通道：
  /// 'texture'      — Flutter 纹理（默认，mdk GL 渲染 → SurfaceTexture → Flutter 合成）
  /// 'tunnel'       — 纹理+直通（解码器直写 SurfaceTexture，绕过 mdk GL 渲染器）
  /// 'surfaceView'  — SurfaceView platform view（绕过 Flutter 合成，TV 全分辨率扫描输出）
  /// 'surfaceViewDirect' — SurfaceView 直写（解码器直写 ANativeWindow，绕开
  ///                  mdk GL 与 Flutter 纹理，4K HDR 高负载下最省）
  final String videoOutput;

  /// 用户是否手动设置过视频输出（设置过则 EGL 故障归一不再覆盖
  /// 手动选择，用于 texture 档对照实验与用户自主逃生）。
  final bool videoOutputUserSet;

  /// 695：MPV 最大缓冲大小（MB）→ `demuxer-max-bytes`
  ///（`demuxer-max-back-bytes` 取半联动）。设置 → 播放器配置 → MPV。
  /// 698 N12-D：默认 500→200——TV 盒低内存，卡住时缓存涨满是「遥控闪退」
  ///（LMK 低内存杀进程）头号嫌疑；TV 模式另有 200MB 保护上限（见播放器
  /// 应用处），桌面/手机按设置值。
  final int mpvMaxBufferMb;

  /// 695：MPV 最大缓冲时长（秒，三端统一默认 30）→ `cache-secs`
  ///（698 N12-D 默认 60→30，同上防低内存杀进程）。
  final int mpvMaxBufferSecs;

  /// MPV 专属视频路径：'surface' = 原生 Surface 直出；'texture' = Flutter 纹理。
  /// 默认值统一存 'surface'，Windows 未手动设置时按 'texture' 生效。
  final String mpvVideoOutput;

  /// 用户是否手动设置过 MPV 视频路径。
  final bool mpvVideoOutputUserSet;

  /// MPV 渲染器（Android Surface 路径）：'auto' / 'gpu-next' / 'gpu'。
  ///
  /// 655：从「按 GLES 版本自动探测」改为**手动选择**。
  ///
  /// 【为什么删除自动探测】`queryGlEsVersion` 查的是驱动**声明的版本号**，
  /// 而 `vo=gpu-next` 能否真正跑起来取决于驱动实现质量、扩展集、带宽等
  /// 版本号无法反映的因素。640 提交说明自己也承认「驱动可能虚报版本」——
  /// Mali-450 报告 GLES 3.1/3.2，但 mpv 自建上下文仍然失败。
  ///
  /// 探测还有两个具体缺陷：
  /// 1. 探测用 1×1 pbuffer（最宽松的 EGL 配置），与 mpv 实际用的
  ///    ANativeWindow + 可能 10bit 配置差距很大；
  /// 2. 探测结束时 `eglTerminate(EGL_DEFAULT_DISPLAY)`，而该 display 是
  ///    进程级共享的（Flutter 引擎可能正在用），有破坏渲染状态的风险。
  ///
  /// 现在：`auto` = 用 `gpu-next`（新设备默认，支持 HDR 直出）；
  /// 用户若遇到黑屏/花屏，手动切 `gpu`。
  final String mpvRenderer;

  /// 656：是否使用独立的 Qt 播放器窗口（Windows 专用）。
  ///
  /// `true` 时 Flutter 会 `Process.start` 拉起 `himi_qt_player.exe`，
  /// 由 Qt 进程负责 mpv 渲染 + 控件（顶栏/底栏/面板），Flutter 只做
  /// 状态同步与逻辑决策（Emby / 房间 / 弹幕）。
  ///
  /// `false`（默认）走现有 646 路径：Flutter 插件内的原生顶层窗口，
  /// 只有视频、没有控件。
  ///
  /// 【为什么做成开关而不是直接替换】Qt 是独立进程 + IPC，链路更长，
  /// 出问题时不好定位。保留开关可以随时回退到 646，也能让用户自行
  /// 选择（有人可能更在意稳定性而非控件）。
  final bool useQtPlayer;

  /// 渲染兼容模式（实验，Android）：以 mdk 全局选项启用
  /// `gl.yuv_sampler=1`（mdk wiki 注明 for android/rockchip 硬解渲染）
  /// 与 `surfacetexture.glcontext=1`（SurfaceTexture 无有效上下文时
  /// 创建 GL context），针对 RK3528 类设备视频全黑的渲染层 workaround。
  /// 全局选项仅启动时读取注入，**修改后需重启应用生效**。
  final bool renderCompatMode;

  /// HDR 禁用 AImageReader（实验，`video.decoder image=0`，1.1.189）：
  /// Android AMediaCodec 默认 image=1（AImageReader/AHardwareBuffer 路径，
  /// 低延迟）。HDR10 P010 4K60 在 Adreno 740 上疑似该路径慢，导致
  /// 渲染端簇状丢帧（SurfaceView/纹理均复现，其他播放器不丢）。
  /// 开启后 HDR 内容注入 image=0 回退旧 Surface/BufferQueue 输出。
  /// A/B 实验用：不丢帧则实锤 AImageReader P010 瓶颈。
  final bool videoDecoderNoImage;

  /// 硬解 low_latency=1（实验，1.1.192）：AMediaCodec 解码器属性
  /// （mdk 0.34+，默认 0，需 API 30+），改变硬解器内部 buffer 管理
  /// 路径。用于 A/B 验证 10-bit P010 4K60 在 Adreno 740 上簇状丢帧
  /// 是否为 Qualcomm 硬解 buffer 管理 bug（硬解丢帧、软解不丢）。
  final bool videoDecoderLowLatency;

  /// 8-bit 渲染表面（实验，1.1.193）：设置环境变量 EGL_SDR_DEPTH=8，
  /// 强制 mdk 为 SDR 输出创建 8-bit EGL 表面（默认 10-bit RGB10A2）。
  /// Adreno 740 的 10-bit 表面跨上下文采样疑似损坏（类似 fvp#374
  /// PowerVR/Realtek），导致 HDR10 tone map 后仍丢帧。此开关仅
  /// Android EGL 生效，iOS Metal 不适用。修改后需重启应用生效。
  final bool renderDepth8;

  /// HDR GL 渲染方案（fvp#379 workaround，1.1.198 引入，1.1.199 默认关）：
  /// 单一开关控制完整的 HDR 直写降级 + SurfaceView buffer 夹紧 +
  /// setColorSpace。
  ///
  /// - 开：HDR 内容自动从直写档降级到同载体 GL 路径
  ///   （surfaceViewDirect→surfaceView、tunnel→texture）；SurfaceView
  ///   buffer contain-fit 到显示器物理尺寸（降低 GPU 合成负载）；
  ///   Android 上调用 setColorSpace(bt709) 强制 tone map 到 SDR。
  /// - 关（默认）：不干预 mdk。
  ///
  /// 参考：wang-bin/fvp#379（platform view GL vs direct surface）、
  /// wang-bin/mdk-sdk#361（HDR 直写 wedge）。
  /// 下次起播/切集生效。
  final bool hdrGlWorkaround;

  /// 音频自适应同步（实验，默认关）：mdk 全局 `avsync.audio.adaptive`。
  /// 视频落后于音频时放慢音频速度保同步（mdk 0.37+ 生效），1.1.186
  /// 曾为 4K60 手机簇状丢帧缓解而恒开；升级 mdk 0.39.0 后该选项
  /// 首次真正生效，盒子 SDR 卡顿疑似与它相关 → 改开关 + 默认关，
  /// 手机 4K60 场景可手动开启。修改后需重启应用生效（全局选项）。
  final bool avsyncAudioAdaptive;

  /// EGL 故障已确认（跨重启持久化，H96_Max_RK3528 黑屏自愈）。
  ///
  /// 首次检测到 `EGL ERROR (3004)`/`No EGL config found` 时落盘 true；
  /// `_bootstrap` 启动时读取并置位 `eglFaultDetector` → 故障设备
  /// 从第二次启动起进片直接 SurfaceView 直写，全程不创建 texture GL，
  /// 根除「3004 两轮全败 → 自愈 stop 与 EGL 创建流程并发 → 偶发
  /// native crash（卡 00:00 后闪退回桌面）」。
  final bool eglFaultSeen;

  /// 655：640 的 surface→texture 自动回退是否已迁移。
  ///
  /// 【为什么需要这个字段】640 的自动回退会把 `mpvVideoOutput` 写成
  /// `texture`，而 `settings_provider.update()` 会把任何写入都标成
  /// `mpvVideoOutputUserSet = true`（最高优先级）。结果是一旦误判，
  /// 该设备就**永久锁定纹理**，重启也不恢复。
  ///
  /// 655 删除自动回退后，需要把这些被锁死的设备一次性迁回 `surface`。
  /// 用这个标记保证迁移**只执行一次**：迁移后用户再手动选纹理，不会被
  /// 后续启动反复重置。
  final bool mpvTextureAutoMigrated;

  // ── 弹幕（v1.1.134，自定义 danmu_api 源）──

  /// 播放器弹幕默认打开（每次起播的初始开关状态）。
  final bool danmakuDefaultOn;

  /// 弹幕 API 根地址（LogVar danmu_api，可含 token 路径，如
  /// `http://192.168.1.7:9321/TOKEN`；空 = 未配置）。
  final String danmakuApiUrl;

  /// 滚动 / 顶部 / 底部弹幕行数（[danmakuRowsMin]~[danmakuRowsMax]）。
  final int danmakuScrollRows;
  final int danmakuTopRows;
  final int danmakuBottomRows;

  /// 屏蔽顶部 / 底部固定弹幕。
  final bool danmakuBlockTop;
  final bool danmakuBlockBottom;

  /// 屏蔽词（英文逗号分隔，子串匹配）。
  final String danmakuBlockWords;

  /// 弹幕速度倍率（穿屏时长 = 8s ÷ speed）。
  final double danmakuSpeed;

  /// 弹幕字号倍率（基准 25px）。
  final double danmakuFontSize;

  /// 弹幕整体透明度。
  final double danmakuOpacity;

  /// 弹幕服务器列表（JSON 数组串）。
  ///
  /// 【为什么是字符串】`AppSettings` 是纯值模型，列表以 JSON 串存储可以
  /// 免去为嵌套对象写一套序列化；解析失败一律回退空列表（不崩）。
  final String danmakuServersJson;

  /// 解析后的服务器列表（按优先级升序；解析失败返回空）。
  List<DanmakuServer> get danmakuServers => parseDanmakuServers(
        danmakuServersJson,
        legacyApiUrl: danmakuApiUrl,
      );

  /// 当前生效的服务器：优先级最小且启用的那条；都没有则回退老字段。
  DanmakuServer? get activeDanmakuServer {
    final list = danmakuServers.where((s) => s.enabled).toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    if (list.isNotEmpty) return list.first;
    final legacy = danmakuApiUrl.trim();
    if (legacy.isEmpty) return null;
    return DanmakuServer(id: 'legacy', name: '默认', baseUrl: legacy);
  }

  /// 解析服务器列表；空串时用老 `danmakuApiUrl` 迁移出一条。
  static List<DanmakuServer> parseDanmakuServers(
    String raw, {
    String? legacyApiUrl,
  }) {
    final out = <DanmakuServer>[];
    if (raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final e in decoded) {
            final srv = DanmakuServer.fromJson(e);
            if (srv != null) out.add(srv);
          }
        }
      } catch (_) {
        // 存档损坏：忽略，走下面的迁移兜底。
      }
    }
    if (out.isEmpty) {
      final legacy = (legacyApiUrl ?? '').trim();
      if (legacy.isNotEmpty) {
        out.add(DanmakuServer(
          id: 'legacy',
          name: '默认',
          baseUrl: legacy,
        ));
      }
    }
    out.sort((a, b) => a.priority.compareTo(b.priority));
    return out;
  }

  /// 序列化服务器列表（供设置页写回）。
  static String encodeDanmakuServers(List<DanmakuServer> servers) =>
      jsonEncode(servers.map((e) => e.toJson()).toList());

  /// 弹幕颜色模式：`color`（源色，默认）/ `white`（统一白）/ `custom`。
  final String danmakuColorMode;

  /// 自定义弹幕颜色（`0xAARRGGBB`，`colorMode == custom` 时生效）。
  final int danmakuCustomColor;

  /// 弹幕描边宽度（0~4，0 = 无描边）。
  final double danmakuOutlineWidth;

  /// 弹幕描边颜色（`0xAARRGGBB`）。
  final int danmakuOutlineColor;

  static const List<String> danmakuColorModes = ['color', 'white', 'custom'];
  static const double danmakuOutlineWidthMin = 0.0;
  static const double danmakuOutlineWidthMax = 4.0;

  /// 弹幕行数范围（滑杆/存档钳制共用）。
  /// 滚动行数为「最大行数上限」：实际按画面高度自动铺满，
  /// 不超过该上限；默认给到上限即默认铺满，下压可减少密度。
  static const int danmakuRowsMin = 1;
  static const int danmakuRowsMax = 30;

  /// 速度 / 字号 / 透明度范围。
  static const double danmakuSpeedMin = 0.5;
  static const double danmakuSpeedMax = 2.0;
  static const double danmakuFontSizeMin = 0.5;
  static const double danmakuFontSizeMax = 2.0;
  static const double danmakuOpacityMin = 0.1;
  static const double danmakuOpacityMax = 1.0;

  /// 生效的音频后端：AAudio/OpenSL/AudioTrack 均为 Android 专属后端
  /// （fvp 文档明确 "on android"），iOS/macOS/Linux/Windows 上设置会
  /// 导致 mdk 找不到音频渲染器（iOS 无声根因），故仅 Android 放行
  /// 用户设置，其余平台固定自动；设置项也只在 Android 展示。
  static String effectiveAudioRenderer(String setting) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return setting;
    }
    return 'auto';
  }

  /// copyWith/update 区分「未传」与「显式清空为 null」的占位值。
  static const Object unsetValue = Object();

  const AppSettings({
    // 694：默认解码模式改为「硬解+」（Direct Surface，低功耗）；DV/增强
    // 内容自动回硬解（copy-back）。用户可切软解/硬解。
    this.decodeMode = 'hwplus',
    this.decodeModeUserSet = false,
    this.playerKernel = '',
    this.anime4kEnabled = false,
    this.anime4kMode = 'b',
    this.anime4kQuality = 'balanced',
    this.anime4kIn4k = false,
    this.anime4kOnHdr = false,
    this.sdrToHdr = false,
    this.sdrToHdrTargetNits = 1000,
    this.dynamicBrightness = false,
    this.dvFel = false,
    this.audioPassthrough = false,
    this.audioPassthroughFallback = false,
    this.mdkBufferMinMs = mdkBufferMinMsDefault,
    this.mdkBufferMaxMs = mdkBufferMaxMsDefault,
    this.mdkDemuxCacheRanges = demuxCacheRangesDefault,
    this.lastUpdateCheckAt = 0,
    this.skipUpdateVersion = '',
    this.updatePromptEnabled = true,
    this.showSyncDebug = false,
    this.showNetworkSpeed = true,
    this.skipIntroOutroEnabled = false,
    this.useServerSegments = false,
    this.autoSkipIntroOutroEnabled = false,
    this.topBarClockFormat = TopBarClockFormat.off,
    this.playbackSpeed = 1.0,
    this.stereoDownmix = false,
    this.erikaBackgroundPlayback = true,
    this.erikaUpscalerChoice = 'follow',
    this.erikaReadAheadMb = 32,
    this.erikaBackBufferMb = 64,
    this.audioRenderer = 'auto',
    this.audioRendererUserSet = false,
    this.deepDiagnostics = false,
    this.glassUi = true,
    this.navBarStyle = 'glassCapsule',
    this.appearanceMode = 'dark',
    this.glassBlur,
    this.glassThickness,
    this.glassEdgeZone,
    this.glassSaturation,
    this.glassChromatic,
    this.glassLightIntensity,
    this.glassRefractiveIndex,
    this.themeColor,
    this.appIcon,
    this.categoryColumns,
    this.versionPreference = '',
    this.serverViewMode = 'list',
    this.homeSourceMode = 'server',
    this.tmdbApiKey = '',
    this.tmdbApiBase = 'https://api.tmdb.org',
    this.tmdbImageBase = 'https://wsrv.nl/?url=https://image.tmdb.org',
    this.tmdbWatchRegion = 'US',
    this.omdbApiKey = '',
    this.traktAutoSync = true,
    this.traktSyncIntervalMinutes = defaultTraktSyncIntervalMinutes,
    this.traktDisabledServerIds = '',
    this.tvMode = false,
    this.tvSyncEnabled = true,
    this.homeCarousel = true,
    this.tvModeUserSet = false,
    this.videoOutput = 'surfaceView',
    this.videoOutputUserSet = false,
    this.mpvMaxBufferMb = 200,
    this.mpvMaxBufferSecs = 30,
    this.mpvVideoOutput = 'surface',
    this.mpvVideoOutputUserSet = false,
    this.mpvRenderer = defaultMpvRenderer,
    this.useQtPlayer = false,
    this.renderCompatMode = false,
    this.videoDecoderNoImage = false,
    this.videoDecoderLowLatency = false,
    this.renderDepth8 = false,
    this.hdrGlWorkaround = false,
    this.avsyncAudioAdaptive = false,
    this.eglFaultSeen = false,
    this.mpvTextureAutoMigrated = false,
    this.danmakuDefaultOn = true,
    this.danmakuApiUrl = '',
    this.danmakuScrollRows = 30,
    this.danmakuTopRows = 4,
    this.danmakuBottomRows = 4,
    this.danmakuBlockTop = false,
    this.danmakuBlockBottom = false,
    this.danmakuBlockWords = '',
    this.danmakuSpeed = 0.7,
    this.danmakuFontSize = 0.5,
    this.danmakuOpacity = 0.8,
    this.danmakuServersJson = '',
    this.danmakuColorMode = 'color',
    this.danmakuCustomColor = 0xFFFFFFFF,
    this.danmakuOutlineWidth = 1.0,
    this.danmakuOutlineColor = 0xFF000000,
  });

  bool get hardwareDecoding => decodeMode != 'sw';

  /// 是否处于 TMDB 聚合首页模式。
  bool get isTmdbHome => homeSourceMode == 'tmdb';

  /// TMDB 是否已配置凭据（不校验有效性）。
  bool get hasTmdbCredentials => tmdbApiKey.trim().isNotEmpty;

  static const defaultTraktSyncIntervalMinutes = 30;
  static const traktSyncIntervalOptions = [10, 20, 30, 40, 50, 60];

  static int normalizeTraktSyncInterval(Object? value) {
    if (value is! num) return defaultTraktSyncIntervalMinutes;
    final rounded = (value.toInt() / 10).round() * 10;
    return rounded.clamp(10, 60).toInt();
  }

  Duration get traktSyncInterval => Duration(minutes: traktSyncIntervalMinutes);

  Set<String> get traktDisabledServerIdSet => traktDisabledServerIds
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet();

  bool isTraktServerEnabled(String serverConfigId) =>
      !traktDisabledServerIdSet.contains(serverConfigId);

  /// TMDB API 基地址：用户填代理根地址即可，自动补齐 `/3`。
  String get effectiveTmdbApiBase {
    final v = _trimTrailingSlashes(tmdbApiBase.trim());
    if (v.isEmpty) return 'https://api.themoviedb.org/3';
    return v.endsWith('/3') ? v : '$v/3';
  }

  /// TMDB 图片基地址：用户填代理根地址即可，自动补齐 `/t/p`。
  String get effectiveTmdbImageBase {
    final v = _trimTrailingSlashes(tmdbImageBase.trim());
    if (v.isEmpty) return 'https://image.tmdb.org/t/p';
    return v.endsWith('/t/p') ? v : '$v/t/p';
  }

  static String _trimTrailingSlashes(String value) {
    var result = value;
    while (result.endsWith('/')) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }

  /// 视频版本偏好顺序（已补齐默认维度）。
  List<VersionPreference> get versionPreferenceOrder =>
      VersionPreference.decode(versionPreference);

  AppSettings copyWith({
    String? decodeMode,
    bool? decodeModeUserSet,
    String? playerKernel,
    bool? anime4kEnabled,
    String? anime4kMode,
    String? anime4kQuality,
    bool? anime4kIn4k,
    bool? anime4kOnHdr,
    bool? sdrToHdr,
    int? sdrToHdrTargetNits,
    bool? dynamicBrightness,
    bool? dvFel,
    bool? audioPassthrough,
    bool? audioPassthroughFallback,
    int? mdkBufferMinMs,
    int? mdkBufferMaxMs,
    int? mdkDemuxCacheRanges,
    int? lastUpdateCheckAt,
    String? skipUpdateVersion,
    bool? updatePromptEnabled,
    bool? showSyncDebug,
    bool? showNetworkSpeed,
    bool? skipIntroOutroEnabled,
    bool? useServerSegments,
    bool? autoSkipIntroOutroEnabled,
    TopBarClockFormat? topBarClockFormat,
    double? playbackSpeed,
    bool? stereoDownmix,
    bool? erikaBackgroundPlayback,
    String? erikaUpscalerChoice,
    int? erikaReadAheadMb,
    int? erikaBackBufferMb,
    String? audioRenderer,
    bool? audioRendererUserSet,
    bool? deepDiagnostics,
    bool? glassUi,
    String? navBarStyle,
    String? appearanceMode,
    String? versionPreference,
    String? serverViewMode,
    String? homeSourceMode,
    String? tmdbApiKey,
    String? tmdbApiBase,
    String? tmdbImageBase,
    String? tmdbWatchRegion,
    String? omdbApiKey,
    bool? traktAutoSync,
    int? traktSyncIntervalMinutes,
    String? traktDisabledServerIds,
    bool? tvMode,
    bool? tvSyncEnabled,
    bool? homeCarousel,
    bool? tvModeUserSet,
    String? videoOutput,
    bool? videoOutputUserSet,
    int? mpvMaxBufferMb,
    int? mpvMaxBufferSecs,
    String? mpvVideoOutput,
    bool? mpvVideoOutputUserSet,
    String? mpvRenderer,
    bool? useQtPlayer,
    bool? renderCompatMode,
    bool? videoDecoderNoImage,
    bool? videoDecoderLowLatency,
    bool? renderDepth8,
    bool? hdrGlWorkaround,
    bool? avsyncAudioAdaptive,
    bool? eglFaultSeen,
    bool? mpvTextureAutoMigrated,
    bool? danmakuDefaultOn,
    String? danmakuApiUrl,
    int? danmakuScrollRows,
    int? danmakuTopRows,
    int? danmakuBottomRows,
    bool? danmakuBlockTop,
    bool? danmakuBlockBottom,
    String? danmakuBlockWords,
    double? danmakuSpeed,
    double? danmakuFontSize,
    double? danmakuOpacity,
    String? danmakuServersJson,
    String? danmakuColorMode,
    int? danmakuCustomColor,
    double? danmakuOutlineWidth,
    int? danmakuOutlineColor,
    Object? themeColor = unsetValue,
    Object? appIcon = unsetValue,
    Object? categoryColumns = unsetValue,
    Object? glassBlur = unsetValue,
    Object? glassThickness = unsetValue,
    Object? glassEdgeZone = unsetValue,
    Object? glassSaturation = unsetValue,
    Object? glassChromatic = unsetValue,
    Object? glassLightIntensity = unsetValue,
    Object? glassRefractiveIndex = unsetValue,
  }) {
    return AppSettings(
      decodeMode: decodeMode ?? this.decodeMode,
      decodeModeUserSet: decodeModeUserSet ?? this.decodeModeUserSet,
      playerKernel: playerKernel ?? this.playerKernel,
      anime4kEnabled: anime4kEnabled ?? this.anime4kEnabled,
      anime4kMode: anime4kMode ?? this.anime4kMode,
      anime4kQuality: anime4kQuality ?? this.anime4kQuality,
      anime4kIn4k: anime4kIn4k ?? this.anime4kIn4k,
      anime4kOnHdr: anime4kOnHdr ?? this.anime4kOnHdr,
      sdrToHdr: sdrToHdr ?? this.sdrToHdr,
      sdrToHdrTargetNits: sdrToHdrTargetNits ?? this.sdrToHdrTargetNits,
      dynamicBrightness: dynamicBrightness ?? this.dynamicBrightness,
      dvFel: dvFel ?? this.dvFel,
      audioPassthrough: audioPassthrough ?? this.audioPassthrough,
      audioPassthroughFallback:
          audioPassthroughFallback ?? this.audioPassthroughFallback,
      mdkBufferMinMs: mdkBufferMinMs ?? this.mdkBufferMinMs,
      mdkBufferMaxMs: mdkBufferMaxMs ?? this.mdkBufferMaxMs,
      mdkDemuxCacheRanges: mdkDemuxCacheRanges ?? this.mdkDemuxCacheRanges,
      lastUpdateCheckAt: lastUpdateCheckAt ?? this.lastUpdateCheckAt,
      skipUpdateVersion: skipUpdateVersion ?? this.skipUpdateVersion,
      updatePromptEnabled: updatePromptEnabled ?? this.updatePromptEnabled,
      showSyncDebug: showSyncDebug ?? this.showSyncDebug,
      showNetworkSpeed: showNetworkSpeed ?? this.showNetworkSpeed,
      skipIntroOutroEnabled:
          skipIntroOutroEnabled ?? this.skipIntroOutroEnabled,
      useServerSegments: useServerSegments ?? this.useServerSegments,
      autoSkipIntroOutroEnabled:
          autoSkipIntroOutroEnabled ?? this.autoSkipIntroOutroEnabled,
      topBarClockFormat: topBarClockFormat ?? this.topBarClockFormat,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      stereoDownmix: stereoDownmix ?? this.stereoDownmix,
      erikaBackgroundPlayback:
          erikaBackgroundPlayback ?? this.erikaBackgroundPlayback,
      erikaUpscalerChoice: erikaUpscalerChoice ?? this.erikaUpscalerChoice,
      erikaReadAheadMb: erikaReadAheadMb ?? this.erikaReadAheadMb,
      erikaBackBufferMb: erikaBackBufferMb ?? this.erikaBackBufferMb,
      audioRenderer: audioRenderer ?? this.audioRenderer,
      audioRendererUserSet: audioRendererUserSet ?? this.audioRendererUserSet,
      deepDiagnostics: deepDiagnostics ?? this.deepDiagnostics,
      glassUi: glassUi ?? this.glassUi,
      navBarStyle: navBarStyle ?? this.navBarStyle,
      appearanceMode: appearanceMode ?? this.appearanceMode,
      versionPreference: versionPreference ?? this.versionPreference,
      serverViewMode: serverViewMode ?? this.serverViewMode,
      homeSourceMode: homeSourceMode ?? this.homeSourceMode,
      tmdbApiKey: tmdbApiKey ?? this.tmdbApiKey,
      tmdbApiBase: tmdbApiBase ?? this.tmdbApiBase,
      tmdbImageBase: tmdbImageBase ?? this.tmdbImageBase,
      tmdbWatchRegion: tmdbWatchRegion ?? this.tmdbWatchRegion,
      omdbApiKey: omdbApiKey ?? this.omdbApiKey,
      traktAutoSync: traktAutoSync ?? this.traktAutoSync,
      traktSyncIntervalMinutes:
          traktSyncIntervalMinutes ?? this.traktSyncIntervalMinutes,
      traktDisabledServerIds:
          traktDisabledServerIds ?? this.traktDisabledServerIds,
      tvMode: tvMode ?? this.tvMode,
      tvSyncEnabled: tvSyncEnabled ?? this.tvSyncEnabled,
      homeCarousel: homeCarousel ?? this.homeCarousel,
      tvModeUserSet: tvModeUserSet ?? this.tvModeUserSet,
      videoOutput: videoOutput ?? this.videoOutput,
      videoOutputUserSet: videoOutputUserSet ?? this.videoOutputUserSet,
      mpvMaxBufferMb: mpvMaxBufferMb ?? this.mpvMaxBufferMb,
      mpvMaxBufferSecs: mpvMaxBufferSecs ?? this.mpvMaxBufferSecs,
      mpvVideoOutput: mpvVideoOutput ?? this.mpvVideoOutput,
      mpvVideoOutputUserSet:
          mpvVideoOutputUserSet ?? this.mpvVideoOutputUserSet,
      mpvRenderer: mpvRenderer ?? this.mpvRenderer,
      useQtPlayer: useQtPlayer ?? this.useQtPlayer,
      renderCompatMode: renderCompatMode ?? this.renderCompatMode,
      videoDecoderNoImage: videoDecoderNoImage ?? this.videoDecoderNoImage,
      videoDecoderLowLatency:
          videoDecoderLowLatency ?? this.videoDecoderLowLatency,
      renderDepth8: renderDepth8 ?? this.renderDepth8,
      hdrGlWorkaround: hdrGlWorkaround ?? this.hdrGlWorkaround,
      avsyncAudioAdaptive: avsyncAudioAdaptive ?? this.avsyncAudioAdaptive,
      eglFaultSeen: eglFaultSeen ?? this.eglFaultSeen,
      mpvTextureAutoMigrated:
          mpvTextureAutoMigrated ?? this.mpvTextureAutoMigrated,
      danmakuDefaultOn: danmakuDefaultOn ?? this.danmakuDefaultOn,
      danmakuApiUrl: danmakuApiUrl ?? this.danmakuApiUrl,
      danmakuScrollRows: danmakuScrollRows ?? this.danmakuScrollRows,
      danmakuTopRows: danmakuTopRows ?? this.danmakuTopRows,
      danmakuBottomRows: danmakuBottomRows ?? this.danmakuBottomRows,
      danmakuBlockTop: danmakuBlockTop ?? this.danmakuBlockTop,
      danmakuBlockBottom: danmakuBlockBottom ?? this.danmakuBlockBottom,
      danmakuBlockWords: danmakuBlockWords ?? this.danmakuBlockWords,
      danmakuSpeed: danmakuSpeed ?? this.danmakuSpeed,
      danmakuFontSize: danmakuFontSize ?? this.danmakuFontSize,
      danmakuOpacity: danmakuOpacity ?? this.danmakuOpacity,
      danmakuServersJson: danmakuServersJson ?? this.danmakuServersJson,
      danmakuColorMode: danmakuColorMode ?? this.danmakuColorMode,
      danmakuCustomColor: danmakuCustomColor ?? this.danmakuCustomColor,
      danmakuOutlineWidth:
          danmakuOutlineWidth ?? this.danmakuOutlineWidth,
      danmakuOutlineColor:
          danmakuOutlineColor ?? this.danmakuOutlineColor,
      themeColor: identical(themeColor, unsetValue)
          ? this.themeColor
          : themeColor as int?,
      appIcon:
          identical(appIcon, unsetValue) ? this.appIcon : appIcon as String?,
      categoryColumns: identical(categoryColumns, unsetValue)
          ? this.categoryColumns
          : categoryColumns as int?,
      glassBlur: identical(glassBlur, unsetValue)
          ? this.glassBlur
          : (glassBlur as num?)?.toDouble(),
      glassThickness: identical(glassThickness, unsetValue)
          ? this.glassThickness
          : (glassThickness as num?)?.toDouble(),
      glassEdgeZone: identical(glassEdgeZone, unsetValue)
          ? this.glassEdgeZone
          : (glassEdgeZone as num?)?.toDouble(),
      glassSaturation: identical(glassSaturation, unsetValue)
          ? this.glassSaturation
          : (glassSaturation as num?)?.toDouble(),
      glassChromatic: identical(glassChromatic, unsetValue)
          ? this.glassChromatic
          : (glassChromatic as num?)?.toDouble(),
      glassLightIntensity: identical(glassLightIntensity, unsetValue)
          ? this.glassLightIntensity
          : (glassLightIntensity as num?)?.toDouble(),
      glassRefractiveIndex: identical(glassRefractiveIndex, unsetValue)
          ? this.glassRefractiveIndex
          : (glassRefractiveIndex as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
        'decodeMode': decodeMode,
        'decodeModeUserSet': decodeModeUserSet,
        'playerKernel': playerKernel,
        'anime4kEnabled': anime4kEnabled,
        'anime4kMode': anime4kMode,
        'anime4kQuality': anime4kQuality,
        'anime4kIn4k': anime4kIn4k,
        'anime4kOnHdr': anime4kOnHdr,
        'sdrToHdr': sdrToHdr,
        'sdrToHdrTargetNits': sdrToHdrTargetNits,
        'dynamicBrightness': dynamicBrightness,
        'dvFel': dvFel,
        'audioPassthrough': audioPassthrough,
        'audioPassthroughFallback': audioPassthroughFallback,
        'mdkBufferMinMs': mdkBufferMinMs,
        'mdkBufferMaxMs': mdkBufferMaxMs,
        'mdkDemuxCacheRanges': mdkDemuxCacheRanges,
        'lastUpdateCheckAt': lastUpdateCheckAt,
        'skipUpdateVersion': skipUpdateVersion,
        'updatePromptEnabled': updatePromptEnabled,
        'showSyncDebug': showSyncDebug,
        'showNetworkSpeed': showNetworkSpeed,
        'skipIntroOutroEnabled': skipIntroOutroEnabled,
        'useServerSegments': useServerSegments,
        'autoSkipIntroOutroEnabled': autoSkipIntroOutroEnabled,
        'topBarClockFormat': topBarClockFormat.storageValue,
        'playbackSpeed': playbackSpeed,
        'stereoDownmix': stereoDownmix,
        'erikaBackgroundPlayback': erikaBackgroundPlayback,
        'erikaUpscalerChoice': erikaUpscalerChoice,
        'erikaReadAheadMb': erikaReadAheadMb,
        'erikaBackBufferMb': erikaBackBufferMb,
        'audioRenderer': audioRenderer,
        'audioRendererUserSet': audioRendererUserSet,
        'deepDiagnostics': deepDiagnostics,
        'glassUi': glassUi,
        'navBarStyle': navBarStyle,
        'appearanceMode': appearanceMode,
        'versionPreference': versionPreference,
        'serverViewMode': serverViewMode,
        'homeSourceMode': homeSourceMode,
        'tmdbApiKey': tmdbApiKey,
        'tmdbApiBase': tmdbApiBase,
        'tmdbImageBase': tmdbImageBase,
        'tmdbWatchRegion': tmdbWatchRegion,
        'omdbApiKey': omdbApiKey,
        'traktAutoSync': traktAutoSync,
        'traktSyncIntervalMinutes': traktSyncIntervalMinutes,
        'traktDisabledServerIds': traktDisabledServerIds,
        'tvMode': tvMode,
        'tvSyncEnabled': tvSyncEnabled,
        'homeCarousel': homeCarousel,
        'tvModeUserSet': tvModeUserSet,
        'videoOutput': videoOutput,
        'videoOutputUserSet': videoOutputUserSet,
        'mpvMaxBufferMb': mpvMaxBufferMb,
        'mpvMaxBufferSecs': mpvMaxBufferSecs,
        'mpvVideoOutput': mpvVideoOutput,
        'mpvVideoOutputUserSet': mpvVideoOutputUserSet,
        'mpvRenderer': mpvRenderer,
        'useQtPlayer': useQtPlayer,
        'renderCompatMode': renderCompatMode,
        'videoDecoderNoImage': videoDecoderNoImage,
        'videoDecoderLowLatency': videoDecoderLowLatency,
        'renderDepth8': renderDepth8,
        'hdrGlWorkaround': hdrGlWorkaround,
        'avsyncAudioAdaptive': avsyncAudioAdaptive,
        'eglFaultSeen': eglFaultSeen,
        'mpvTextureAutoMigrated': mpvTextureAutoMigrated,
        'danmakuDefaultOn': danmakuDefaultOn,
        'danmakuApiUrl': danmakuApiUrl,
        'danmakuScrollRows': danmakuScrollRows,
        'danmakuTopRows': danmakuTopRows,
        'danmakuBottomRows': danmakuBottomRows,
        'danmakuBlockTop': danmakuBlockTop,
        'danmakuBlockBottom': danmakuBlockBottom,
        'danmakuBlockWords': danmakuBlockWords,
        'danmakuSpeed': danmakuSpeed,
        'danmakuFontSize': danmakuFontSize,
        'danmakuOpacity': danmakuOpacity,
        'danmakuServersJson': danmakuServersJson,
        'danmakuColorMode': danmakuColorMode,
        'danmakuCustomColor': danmakuCustomColor,
        'danmakuOutlineWidth': danmakuOutlineWidth,
        'danmakuOutlineColor': danmakuOutlineColor,
        if (themeColor != null) 'themeColor': themeColor,
        if (appIcon != null) 'appIcon': appIcon,
        if (categoryColumns != null) 'categoryColumns': categoryColumns,
        if (glassBlur != null) 'glassBlur': glassBlur,
        if (glassThickness != null) 'glassThickness': glassThickness,
        if (glassEdgeZone != null) 'glassEdgeZone': glassEdgeZone,
        if (glassSaturation != null) 'glassSaturation': glassSaturation,
        if (glassChromatic != null) 'glassChromatic': glassChromatic,
        if (glassLightIntensity != null)
          'glassLightIntensity': glassLightIntensity,
        if (glassRefractiveIndex != null)
          'glassRefractiveIndex': glassRefractiveIndex,
      };

  /// 655：一次性迁移 640 自动回退留下的「锁死纹理」设置。
  ///
  /// 返回三个字段的最终值（`mpvVideoOutput` / `mpvVideoOutputUserSet` /
  /// `mpvTextureAutoMigrated`），供 [fromJson] 直接取用。
  ///
  /// 【为什么需要迁移】640 的自动回退把 `mpvVideoOutput` 写成 `texture`，
  /// 而 `settings_provider.update()` 会把任何写入都标成
  /// `mpvVideoOutputUserSet = true`。`userSet == true` 是最高优先级，
  /// `effectiveVideoOutput` 会完全跳过平台默认值 → 一次误判 = 该设备
  /// **永久锁定纹理，重启也不恢复**。
  ///
  /// 触发条件（三个必须同时满足）：
  ///   1. 存档为 `texture`
  ///   2. `mpvVideoOutputUserSet == true`（640 的自动回退会置 true）
  ///   3. `mpvTextureAutoMigrated` 不为 true（保证只迁移一次）
  ///
  /// 不满足条件时原样返回存档值（含「用户真的手动选了纹理」的情形）。
  ///
  /// 代价：极少数真的手动选过 texture 的用户会被重置一次，需要重新选。
  /// 这个代价远小于「误判后永远卡在纹理」。
  static Map<String, Object> mpvTextureMigration(Map<String, dynamic> json) {
    final stored = json['mpvVideoOutput'];
    final userSet = json['mpvVideoOutputUserSet'] == true;
    final alreadyMigrated = json['mpvTextureAutoMigrated'] == true;

    // 685：**Windows 恒为 surface**（设置页已移除该选项）。
    //
    // 【为什么在这里清理】texture 路径在 Windows 会 0xc0000005 闪退。
    // 历史配置里若存了 texture / userSet=true，必须一次性纠正并回写，
    // 否则升级用户一开播就崩。运行时 `effectiveMpvVideoOutput` 也恒返回
    // surface（双保险，防迁移未及时生效）。
    if (defaultTargetPlatform == TargetPlatform.windows) {
      return const <String, Object>{
        'mpvVideoOutput': 'surface',
        'mpvVideoOutputUserSet': false,
        'mpvTextureAutoMigrated': true,
      };
    }

    if (stored == 'texture' && userSet && !alreadyMigrated) {
      return const <String, Object>{
        'mpvVideoOutput': 'surface',
        'mpvVideoOutputUserSet': false,
        'mpvTextureAutoMigrated': true,
      };
    }

    return <String, Object>{
      'mpvVideoOutput':
          const ['surface', 'texture'].contains(stored) ? stored as String : 'surface',
      'mpvVideoOutputUserSet': userSet,
      'mpvTextureAutoMigrated': alreadyMigrated,
    };
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    // 655：640 锁死纹理的一次性迁移（详见 [mpvTextureMigration] 注释）。
    final mpvTextureMigration = AppSettings.mpvTextureMigration(json);
    final raw = json['decodeMode'];
    // 640：默认解码模式改为「硬解」（与构造器默认值保持一致）。
    // 未存过设置的新用户 / 旧版无该字段 → 'hw'；显式存过则按存档。
    String mode;
    if (raw is String && ['hwplus', 'hw', 'sw'].contains(raw)) {
      mode = raw;
    } else if (raw == 'auto' || raw == 'hw+') {
      // 694：旧 'auto'/'hw+' → 'hw+'（Direct Surface，默认档）。
      mode = 'hwplus';
    } else if (raw == true || json['hardwareDecoding'] == true) {
      mode = 'hw';
    } else if (raw == false || json['hardwareDecoding'] == false) {
      mode = 'sw';
    } else {
      mode = 'hwplus';
    }
    // 未显式标记时，只有**明确非默认**才算「用户手动设置」。
    //
    // 694：默认值改为 'hwplus'；旧 'auto'/'hw+' 迁移而来视为未手动设置，
    // 让默认档仍可随版本演进。
    final decodeModeUserSet = json['decodeModeUserSet'] as bool? ??
        (mode != const AppSettings().decodeMode);
    final bufferMin = _clampInt(
      json['mdkBufferMinMs'],
      mdkBufferMinMsDefault,
      mdkBufferMinMsLower,
      mdkBufferMinMsUpper,
    );
    final bufferMax = normalizeBufferMax(
      minMs: bufferMin,
      maxMs: _clampInt(
        json['mdkBufferMaxMs'],
        mdkBufferMaxMsDefault,
        mdkBufferMaxMsLower,
        mdkBufferMaxMsUpper,
      ),
    );
    final rawRenderer = json['audioRenderer'] as String?;
    final rendererUserSet = json['audioRendererUserSet'] as bool? ?? false;
    // 旧版默认值迁移：存盘值为 'AudioTrack' 且用户从未手动设置过
    // → 新默认 'auto'（AudioTrack ERROR 是 Android 卡顿诱因之一）。
    // 用户主动选过 AudioTrack（audioRendererUserSet=true）则保留。
    String renderer = rawRenderer ?? 'auto';
    if (!rendererUserSet && renderer == 'AudioTrack') {
      renderer = 'auto';
    }
    return AppSettings(
      decodeMode: mode,
      decodeModeUserSet: decodeModeUserSet,
      anime4kEnabled: json['anime4kEnabled'] == true,
      anime4kMode: json['anime4kMode'] is String
          ? json['anime4kMode'] as String
          : 'b',
      anime4kQuality: json['anime4kQuality'] is String
          ? json['anime4kQuality'] as String
          : 'balanced',
      anime4kIn4k: json['anime4kIn4k'] == true,
      anime4kOnHdr: json['anime4kOnHdr'] == true,
      sdrToHdr: json['sdrToHdr'] == true,
      sdrToHdrTargetNits: json['sdrToHdrTargetNits'] is int
          ? json['sdrToHdrTargetNits'] as int
          : 1000,
      // 旧存档 key `sdrToHdrUpMapping`（699 改名前）容错迁移。
      dynamicBrightness: json['dynamicBrightness'] == true ||
          json['sdrToHdrUpMapping'] == true,
      dvFel: json['dvFel'] == true,
      audioPassthrough: json['audioPassthrough'] == true,
      audioPassthroughFallback: json['audioPassthroughFallback'] == true,
      // 'media_kit' 为已移除引擎（694 引擎收敛死码清理），旧存档容错。
      playerKernel:
          const ['mdk', 'erika', 'mpv'].contains(json['playerKernel'])
              ? json['playerKernel'] as String
              : '',
      mdkBufferMinMs: bufferMin,
      mdkBufferMaxMs: bufferMax,
      mdkDemuxCacheRanges: _clampInt(
        json['mdkDemuxCacheRanges'],
        demuxCacheRangesDefault,
        0,
        32,
      ),
      lastUpdateCheckAt: _clampInt(json['lastUpdateCheckAt'], 0, 0, 1 << 62),
      skipUpdateVersion: json['skipUpdateVersion'] as String? ?? '',
      updatePromptEnabled: json['updatePromptEnabled'] as bool? ?? true,
      showSyncDebug: json['showSyncDebug'] as bool? ?? false,
      showNetworkSpeed: json['showNetworkSpeed'] as bool? ?? true,
      skipIntroOutroEnabled: json['skipIntroOutroEnabled'] as bool? ?? false,
      useServerSegments: json['useServerSegments'] as bool? ?? false,
      autoSkipIntroOutroEnabled:
          json['autoSkipIntroOutroEnabled'] as bool? ?? false,
      topBarClockFormat:
          TopBarClockFormat.fromStorage(json['topBarClockFormat']),
      playbackSpeed: (json['playbackSpeed'] as num?)?.toDouble() ?? 1.0,
      stereoDownmix: json['stereoDownmix'] as bool? ?? false,
      erikaBackgroundPlayback:
          json['erikaBackgroundPlayback'] as bool? ?? true,
      erikaUpscalerChoice:
          json['erikaUpscalerChoice'] as String? ?? 'follow',
      // 823：旧存档无这两项 → 回落到与默认一致（32/64 MB）。
      erikaReadAheadMb: (json['erikaReadAheadMb'] as num?)?.toInt() ?? 32,
      erikaBackBufferMb: (json['erikaBackBufferMb'] as num?)?.toInt() ?? 64,
      audioRenderer: renderer,
      audioRendererUserSet: rendererUserSet,
      deepDiagnostics: json['deepDiagnostics'] as bool? ?? false,
      glassUi: json['glassUi'] as bool? ?? true,
      navBarStyle: switch (json['navBarStyle'] as String?) {
        'fluidGlass' => 'fluidGlass',
        'squircle' => 'squircle', // 698 N36：漏写此枚举 → 重启回退第一款 bug
        _ => 'glassCapsule', // 未知值/缺省容错回默认款（698 N15-E）
      },
      appearanceMode: switch (json['appearanceMode'] as String?) {
        'light' => 'light',
        'dark' => 'dark',
        'system' => 'system',
        _ => 'dark', // 795：未知值/缺省回暗色系（保持既有暗色观感）
      },
      versionPreference: json['versionPreference'] as String? ?? '',
      // 旧数据无此字段 / 非法值 → 列表视图
      serverViewMode: const ['list', 'grid'].contains(json['serverViewMode'])
          ? json['serverViewMode'] as String
          : 'list',
      homeSourceMode: homeSourceModes.contains(json['homeSourceMode'])
          ? json['homeSourceMode'] as String
          : 'server',
      tmdbApiKey: json['tmdbApiKey'] as String? ?? '',
      tmdbApiBase: json['tmdbApiBase'] as String? ?? 'https://api.tmdb.org',
      tmdbImageBase: json['tmdbImageBase'] as String? ??
          'https://wsrv.nl/?url=https://image.tmdb.org',
      tmdbWatchRegion: tmdbWatchRegions.contains(json['tmdbWatchRegion'])
          ? json['tmdbWatchRegion'] as String
          : 'US',
      omdbApiKey: json['omdbApiKey'] as String? ?? '',
      traktAutoSync: json['traktAutoSync'] as bool? ?? true,
      traktSyncIntervalMinutes: normalizeTraktSyncInterval(
        json['traktSyncIntervalMinutes'],
      ),
      traktDisabledServerIds: json['traktDisabledServerIds'] as String? ?? '',
      tvMode: json['tvMode'] as bool? ?? false,
      // 旧数据无此字段 → 默认开（v1.1.249 上线时行为不变）
      tvSyncEnabled: json['tvSyncEnabled'] as bool? ?? true,
      homeCarousel: json['homeCarousel'] as bool? ?? true,
      // 旧数据无此字段：tvMode=true 说明用户当时手动开过 → 视为已设置，
      // 避免自动识别把用户手动关掉的 TV 模式重新打开。
      tvModeUserSet: json['tvModeUserSet'] as bool? ?? (json['tvMode'] == true),
      themeColor: json['themeColor'] as int?,
      // 旧图标集 neon 已由薄荷绿 mint 取代，旧存档一次性迁移。
      appIcon: json['appIcon'] == 'neon' ? 'mint' : json['appIcon'] as String?,
      // 旧数据无此字段 / 非法值 → null（自动）；存盘 int 也可能被
      // 外部写成 double，统一转 int
      categoryColumns: (json['categoryColumns'] as num?)?.toInt(),
      // 旧数据无此字段 / 非法值 → 默认纹理通道
      videoOutput: const [
        'texture',
        'tunnel',
        'surfaceView',
        'surfaceViewDirect'
      ].contains(json['videoOutput'])
          ? json['videoOutput'] as String
          : 'surfaceView',
      // 旧数据无此字段 → 默认 false（未手动设置）
      videoOutputUserSet: json['videoOutputUserSet'] as bool? ?? false,
      mpvMaxBufferMb:
          ((json['mpvMaxBufferMb'] as num?) ?? 200).toInt().clamp(32, 2048),
      mpvMaxBufferSecs:
          ((json['mpvMaxBufferSecs'] as num?) ?? 30).toInt().clamp(5, 600),
      // 旧数据无此字段 → 默认 Surface；Windows 未手动设置时按 Texture 生效
      //
      // 655：`mpvVideoOutput` / `mpvVideoOutputUserSet` /
      // `mpvTextureAutoMigrated` 三个字段由 [mpvTextureMigration] 统一算好
      // （含 640 锁死纹理的一次性迁移，见该变量的注释）。
      mpvVideoOutput: mpvTextureMigration['mpvVideoOutput'] as String,
      mpvVideoOutputUserSet:
          mpvTextureMigration['mpvVideoOutputUserSet'] as bool,
      mpvTextureAutoMigrated:
          mpvTextureMigration['mpvTextureAutoMigrated'] as bool,
      // 655：渲染器改为手动选择。
      // 697：移除 `auto` 档（与 `gpu-next` 等价），旧存档的 `auto`
      // 由 normalizeMpvRenderer 静默迁移到 `gpu-next`（行为不变）。
      mpvRenderer: AppSettings.normalizeMpvRenderer(json['mpvRenderer']),
      // 656：Qt 播放器开关。旧数据无此字段 → false（走现有 646 路径）。
      //
      // 685：**Windows 硬编码为 true**——设置页已移除该开关，Qt 窗口是
      // Windows 上唯一完整的播放器。历史配置里若存了 false，这里直接
      // 纠正（加载后会回写，等于一次性迁移）。
      useQtPlayer: defaultTargetPlatform == TargetPlatform.windows
          ? true
          : (json['useQtPlayer'] as bool? ?? false),
      renderCompatMode: json['renderCompatMode'] as bool? ?? false,
      // 旧数据无此字段 → 默认 false（保持 mdk 默认 image=1）
      videoDecoderNoImage: json['videoDecoderNoImage'] as bool? ?? false,
      // 旧数据无此字段 → 默认 false（保持 mdk 默认 low_latency=0）
      videoDecoderLowLatency: json['videoDecoderLowLatency'] as bool? ?? false,
      // 旧数据无此字段 → 默认 false（保持 mdk 默认 EGL_SDR_DEPTH=10）
      renderDepth8: json['renderDepth8'] as bool? ?? false,
      // 旧数据无此字段 → 默认 false（1.1.199 起默认关闭，A/B 验证中）
      hdrGlWorkaround: json['hdrGlWorkaround'] as bool? ?? false,
      // 旧数据无此字段 → 默认 false（默认关，规避升级后 SDR 卡顿疑似回归）
      avsyncAudioAdaptive: json['avsyncAudioAdaptive'] as bool? ?? false,
      // 旧数据无此字段 → 默认 false（未确认故障）
      eglFaultSeen: json['eglFaultSeen'] as bool? ?? false,
      // ── 弹幕：旧数据缺字段全部回退默认；数值按范围钳制防脏数据 ──
      danmakuDefaultOn: json['danmakuDefaultOn'] as bool? ?? true,
      danmakuApiUrl: json['danmakuApiUrl'] as String? ?? '',
      danmakuScrollRows: _clampInt(
          json['danmakuScrollRows'], 30, danmakuRowsMin, danmakuRowsMax),
      danmakuTopRows:
          _clampInt(json['danmakuTopRows'], 4, danmakuRowsMin, danmakuRowsMax),
      danmakuBottomRows: _clampInt(
          json['danmakuBottomRows'], 4, danmakuRowsMin, danmakuRowsMax),
      danmakuBlockTop: json['danmakuBlockTop'] as bool? ?? false,
      danmakuBlockBottom: json['danmakuBlockBottom'] as bool? ?? false,
      danmakuBlockWords: json['danmakuBlockWords'] as String? ?? '',
      // 迁移：旧默认 1.0 → 0.7（全平台弹幕默认速度，无「是否手动设过」
      // 记录，一并迁移；其余值按用户所选保留）。
      danmakuSpeed: (json['danmakuSpeed'] is num &&
              ((json['danmakuSpeed'] as num).toDouble() - 1.0).abs() < 1e-6)
          ? 0.7
          : _clampDouble(
              json['danmakuSpeed'],
              0.7,
              danmakuSpeedMin,
              danmakuSpeedMax,
            ),
      danmakuFontSize: _clampDouble(
        json['danmakuFontSize'],
        0.5,
        danmakuFontSizeMin,
        danmakuFontSizeMax,
      ),
      // 迁移：旧默认 0.6 → 0.8（无「是否手动设过」记录，一并迁移）
      danmakuOpacity: (json['danmakuOpacity'] is num &&
              ((json['danmakuOpacity'] as num).toDouble() - 0.6).abs() < 1e-6)
          ? 0.8
          : _clampDouble(
              json['danmakuOpacity'],
              0.8,
              danmakuOpacityMin,
              danmakuOpacityMax,
            ),
      danmakuServersJson: (json['danmakuServersJson'] as String?) ??
          // 迁移：老存档只有 danmakuApiUrl → 合成一条服务器
          ((json['danmakuApiUrl'] as String?)?.trim().isNotEmpty == true
              ? encodeDanmakuServers([
                  DanmakuServer(
                    id: 'legacy',
                    name: '默认',
                    baseUrl: json['danmakuApiUrl'] as String,
                  ),
                ])
              : ''),
      danmakuColorMode: (json['danmakuColorMode'] is String &&
              danmakuColorModes.contains(json['danmakuColorMode']))
          ? json['danmakuColorMode'] as String
          : 'color',
      danmakuCustomColor:
          (json['danmakuCustomColor'] as num?)?.toInt() ?? 0xFFFFFFFF,
      danmakuOutlineWidth: _clampDouble(
        json['danmakuOutlineWidth'],
        1.0,
        danmakuOutlineWidthMin,
        danmakuOutlineWidthMax,
      ),
      danmakuOutlineColor:
          (json['danmakuOutlineColor'] as num?)?.toInt() ?? 0xFF000000,
      // 玻璃可调参数：缺失/null = 走包默认；存盘可能为 int → num 归一
      glassBlur: (json['glassBlur'] as num?)?.toDouble(),
      glassThickness: (json['glassThickness'] as num?)?.toDouble(),
      glassEdgeZone: (json['glassEdgeZone'] as num?)?.toDouble(),
      glassSaturation: (json['glassSaturation'] as num?)?.toDouble(),
      glassChromatic: (json['glassChromatic'] as num?)?.toDouble(),
      glassLightIntensity: (json['glassLightIntensity'] as num?)?.toDouble(),
      glassRefractiveIndex: (json['glassRefractiveIndex'] as num?)?.toDouble(),
    );
  }

  static const decodeModeLabels = {
    'sw': 'SW',
    'hw': 'HW',
    'hwplus': 'HW+',
  };

  static const audioRendererLabels = {
    'auto': '自动',
    'AAudio': 'AAudio',
    'OpenSL': 'OpenSL',
    'AudioTrack': 'AudioTrack',
  };

  static const videoOutputLabels = {
    'texture': '纹理',
    'tunnel': '纹理+直通',
    'surfaceView': 'SurfaceView',
    'surfaceViewDirect': 'SurfaceView 直写',
  };

  static const mpvVideoOutputLabels = {
    'surface': 'Surface',
    'texture': '纹理',
  };

  /// 655：MPV 渲染器选项（仅 Android Surface 路径有意义）。
  ///
  /// 697：移除 `auto` 档——它运行时等价于 `gpu-next`（见 [resolveMpvVo]），
  /// 留着只会让用户以为两者有区别。默认值直接改为 `gpu-next`。
  static const mpvRendererLabels = {
    'gpu-next': 'gpu-next',
    'gpu': 'gpu（兼容）',
  };

  /// 渲染器默认值（697：原 `auto` 与 `gpu-next` 等价，统一为 `gpu-next`）。
  static const defaultMpvRenderer = 'gpu-next';

  /// 归一渲染器值：`gpu` 保留（老 GPU 兼容档），其余一律 `gpu-next`。
  ///
  /// 用于 [fromJson] 与设置项写入——旧存档里的 `auto` 会被静默迁移到
  /// `gpu-next`（行为不变，只是去掉冗余档位）。
  static String normalizeMpvRenderer(Object? raw) =>
      raw == 'gpu' ? 'gpu' : defaultMpvRenderer;

  /// 解析渲染器设置 → 实际传给 mpv 的 `vo` 值。
  ///
  /// 655：从「按 GLES 版本自动探测」改为手动。见 [mpvRenderer] 注释。
  ///
  /// 697：`auto` 档已移除（运行时等价 `gpu-next`），只有 `gpu` / `gpu-next`
  /// 两种输入；未知值一律按 `gpu-next` 处理。
  ///
  /// 纹理路径**恒为 `gpu`**（不受此设置影响）：MPV 引擎 texture 档走
  /// media_kit 的 Android VideoController（TextureRegistry Surface + wid +
  /// vo=gpu，非 libmpv 渲染 API），传别的值会让 `VideoOutput.Resize` 事件
  /// 永不触发 → 纹理 id 恒 null → 超时。
  static String resolveMpvVo({
    required String renderer,
    required bool nativeSurface,
  }) {
    if (!nativeSurface) return 'gpu';
    return renderer == 'gpu' ? 'gpu' : 'gpu-next';
  }

  /// MPV 实际生效的视频路径。
  ///
  /// 646.1：Windows 从 texture 改为 surface。原生顶层窗口（WS_POPUP）需要
  /// `vo=gpu-next` + `wid` 才能 HDR 直出；texture 路径在 Windows 上会崩
  /// （`flutter_windows.dll` 0xc0000005 @ 0x1551f，三次真机实证）。
  ///
  /// 685：**Windows 恒返回 surface**（不再是「未手动设置时才默认」）。
  ///
  /// 【为什么硬编码】设置页已移除这一项——Windows 只有 Surface 可用，
  /// 留着下拉框等于给用户一个「点了就闪退」的选项。历史配置里若存了
  /// `texture`（或 `userSet=true`），也必须被这里兜住，否则升级用户
  /// 一开播就崩。
  ///
  /// Android/鸿蒙保持可配置（Surface / 纹理都能跑）。
  static String effectiveMpvVideoOutput(
    String configured, {
    required bool userSet,
    TargetPlatform? platform,
  }) {
    if ((platform ?? defaultTargetPlatform) == TargetPlatform.windows) {
      return 'surface';
    }
    return configured == 'texture' ? 'texture' : 'surface';
  }

  /// SurfaceView 系列档位（载体=SurfaceView）：普通档与直写档。
  static bool isSurfaceViewMode(String output) =>
      output == 'surfaceView' || output == 'surfaceViewDirect';

  /// 生效的视频输出通道：tunnel（AMediaCodec sideband）与 SurfaceView
  /// 均为 Android 专属能力，其余平台固定纹理通道；设置项也只在
  /// Android 展示。
  static String effectiveVideoOutput(String setting) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return setting;
    }
    return 'texture';
  }

  /// EGL 故障感知的生效输出通道：设备 EGL 损坏（`eglChooseConfig`
  /// 3004，进程级持久）后纹理/直通档必走坏 GL → 黑屏，强制归一为
  /// SurfaceView 直写；**用户手动改过输出（[userSet]=true）时尊重
  /// 手动选择**（哪怕 texture 黑也由用户自行负责，可随时切回），
  /// 用于 texture 档对照实验与自主逃生；无故障时按 [setting] 归一
  /// （非 Android 固定纹理，故障分支经同一归一避免返回不存在的通道）。
  static String eglAwareVideoOutput(
    String setting, {
    required bool eglFault,
    bool userSet = false,
  }) {
    if (eglFault && !userSet) return effectiveVideoOutput('surfaceView');
    return effectiveVideoOutput(setting);
  }

  /// EGL 故障触发时应写回的视频输出档位（null = 不改写设置值）。
  ///
  /// - 用户手动改过输出（[userSet]=true）→ null，尊重手动选择
  ///   （texture 档对照实验逃生口，v1.1.72：修掉老自愈无条件把
  ///   `videoOutput` 写回 surfaceView 覆盖手动设置的 bug）；
  /// - 未手动且当前非 SurfaceView → 'surfaceView'（老自愈行为）；
  /// - 非 Android → null（无 SurfaceView 通道，不写回无效值）。
  static String? eglFaultWriteBack(String current, {required bool userSet}) {
    if (userSet) return null;
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    return current != 'surfaceView' ? 'surfaceView' : null;
  }

  /// 是否走 fvp/video-view platform view（SurfaceView）通道。
  bool get usesSurfaceView =>
      isSurfaceViewMode(effectiveVideoOutput(videoOutput));

  /// 是否强制解码器直写 SurfaceView（真·零 Flutter 纹理/零 GL）。仅在
  /// Android 生效（其余平台 effectiveVideoOutput 归一为 texture）。
  bool get surfaceViewDirect =>
      effectiveVideoOutput(videoOutput) == 'surfaceViewDirect';

  /// 按内容自动路由视频输出（fvp#379 / mdk#361，1.1.198 加开关）：
  /// AMediaCodec 直写 surface（surfaceViewDirect / tunnel 的直写语义）
  /// 在 HDR10/DV 内容上会 wedge/卡顿，需降级到「同载体」的 GL 渲染路径。
  ///
  /// - [enabled]（`hdrGlWorkaround` 开关）关 → 不降级（A/B 基线）；
  /// - HDR 且档位为直写 → 降级：surfaceViewDirect→surfaceView、tunnel→texture；
  /// - SDR 或本就走 GL → 原样返回。
  static String routeVideoOutput(String output,
      {required bool isHdr, bool enabled = true}) {
    if (!enabled || !isHdr) return output;
    if (output == 'surfaceViewDirect') return 'surfaceView';
    if (output == 'tunnel') return 'texture';
    return output;
  }

  /// 纹理深度是否 10-bit 以上（p010/p210/p410/10le/16le 等）。
  ///
  /// **不是 HDR 判定**（本次修正）：10-bit SDR（bt709 的 p010/
  /// yuv420p10le）同样命中本函数，早期把它当 HDR 导致误路由/误降级。
  /// HDR 判定只看 colorSpace（bt2100PQ/HLG）、doviProfile 与 Emby
  /// 元数据；本函数只用于「10-bit 纹理渲染能力」相关的输出决策。
  static bool is10BitPixelFormat(String? formatName) {
    final n = (formatName ?? '').toLowerCase();
    return n.contains('p010') ||
        n.contains('p210') ||
        n.contains('p410') ||
        n.contains('10le') ||
        n.contains('10be') ||
        n.contains('16le') ||
        n.contains('16be');
  }

  /// 10-bit 内容输出兜底（启动能力评估）：10-bit 内容 + 设备 GL 无法
  /// 上传 10-bit 纹理（EGL 损坏 / 探针失败）时，强制 SurfaceView 直写
  /// （解码器直写 surface，绕开 GL 渲染器）；其余情况原样返回。
  /// 用户手动设置过输出（[userSet]）时尊重手动选择（逃生口）。
  static String tenBitAwareVideoOutput(
    String output, {
    required bool tenBit,
    required bool gl10BitOk,
    bool userSet = false,
  }) {
    if (!tenBit || gl10BitOk || userSet) return output;
    if (defaultTargetPlatform != TargetPlatform.android) return output;
    return 'surfaceViewDirect';
  }

  /// 纹理通道是否启用解码器直通（tunnel）。
  bool get textureTunnel => effectiveVideoOutput(videoOutput) == 'tunnel';

  /// 渲染兼容模式生效值：相关 mdk 全局选项均为 Android/rockchip 能力，
  /// 其余平台固定关闭；设置项也只在 Android 展示。
  static bool effectiveRenderCompatMode(bool setting) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return setting;
    }
    return false;
  }
}

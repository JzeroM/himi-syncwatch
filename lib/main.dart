import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fvp/fvp.dart' as fvp;
import 'package:fvp/mdk.dart' as mdk;
import 'package:media_kit/media_kit.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:himi_syncwatch/services/window_bounds_store.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/core/edition.dart';
import 'package:himi_syncwatch/core/app.dart';
import 'package:himi_syncwatch/core/app_close_gate.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/device_profile_provider.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/agora_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/services/device_profile.dart';
import 'package:himi_syncwatch/services/emby_auth_service.dart';
import 'package:himi_syncwatch/services/egl_fault_detector.dart';
import 'package:himi_syncwatch/services/himi_secure_storage.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_store_service.dart';
import 'package:himi_syncwatch/services/cover_studio/local_library_cover_store.dart';
import 'package:himi_syncwatch/services/local_avatar_store.dart';
import 'package:himi_syncwatch/services/app_icon_service.dart';
import 'package:himi_syncwatch/services/cache/himi_image_cache_manager.dart';
import 'package:himi_syncwatch/services/cache/image_cache_tuning.dart';
import 'package:himi_syncwatch/services/debug/page_open_trace.dart';
import 'package:himi_syncwatch/services/fvp_options.dart';
import 'package:himi_syncwatch/services/env_service.dart';
import 'package:himi_syncwatch/services/local_media_proxy.dart';
import 'package:himi_syncwatch/services/log_service.dart';
import 'package:himi_syncwatch/services/player/mpv_session_platform.dart';
import 'package:himi_syncwatch/services/room/room_exit_request.dart';
import 'package:himi_syncwatch/services/update/update_package_cleaner.dart';
import 'package:himi_windows_rtm/himi_windows_rtm.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:window_manager/window_manager.dart';

/// RTM 冒烟自检（CI/故障排查用）：设置环境变量 HIMI_RTM_SMOKE=1 后启动，
/// 直连插件跑 initialize → login → subscribe → publish → release，
/// 进度实时写入 LogService（himi_runtime.log 闪退后可取证），退出码 0=通过。
Future<int> _runRtmSmoke() async {
  final env = Platform.environment;
  const fallbackAppId = '0123456789abcdef0123456789abcdef';
  final appId = env['HIMI_RTM_SMOKE_APP_ID'] ?? fallbackAppId;
  var stepNo = 0;
  void step(String msg) {
    stepNo++;
    // 走 LogService → himi_runtime.log（落盘）+ 控制台（stdout）。
    LogService().log('SMOKE', '[$stepNo] $msg');
  }

  try {
    final userId = 'smoke${DateTime.now().millisecondsSinceEpoch % 1000000}';
    step('initialize start userId=$userId appId=$appId');
    final initOk =
        await WindowsRtmClient.initialize(appId: appId, userId: userId);
    step('initialize ok=$initOk');
    if (!initOk) return 2;

    step('login start');
    final loginResult =
        await WindowsRtmClient.invokeForResult('login', {'token': ''});
    step('login ok=${loginResult['ok']} reason=${loginResult['reason']}');
    final loginOk = loginResult['ok'] == true;

    step('subscribe start');
    final subResult = await WindowsRtmClient.invokeForResult(
        'subscribe', {'channel': 'smoke_channel'});
    step('subscribe ok=${subResult['ok']} reason=${subResult['reason']}');

    // 在线人数查询链路（rid/回调/解析）。仅在真实 AppId 登录成功时硬断言；
    // CI 未配 HIMI_RTM_SMOKE_APP_ID 时 login 会 Invalid App id，此环境只验不崩。
    step('getOnlineUsers start');
    int? onlineCount;
    for (var i = 0; i < 5; i++) {
      final usersResult = await WindowsRtmClient.invokeForResult(
          'getOnlineUsers', {'channel': 'smoke_channel'});
      onlineCount =
          usersResult['count'] is int ? usersResult['count'] as int : null;
      step('getOnlineUsers try=${i + 1} ok=${usersResult['ok']} '
          'reason=${usersResult['reason']} count=$onlineCount');
      if (usersResult['ok'] == true &&
          onlineCount != null &&
          onlineCount >= 1) {
        break;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    if (loginOk) {
      if (onlineCount == null || onlineCount < 1) {
        step('getOnlineUsers ASSERT FAILED (count=$onlineCount)');
        return 3;
      }
    } else {
      step('login 未成功(未配置真实 AppId?), 跳过 getOnlineUsers 硬断言');
    }

    step('publish start');
    final pubOk = await WindowsRtmClient.publish('smoke_channel',
        '{"type":"smoke","ts":${DateTime.now().millisecondsSinceEpoch}}');
    step('publish ok=$pubOk');

    // 覆盖 SDK 首轮网络回调/心跳窗口（悬垂类崩溃多在数秒内触发）
    step('wait 20s for async callbacks/heartbeats');
    await Future<void>.delayed(const Duration(seconds: 20));

    step('release start');
    await WindowsRtmClient.release();
    step('release done');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    step('SMOKE PASS');
    return 0;
  } catch (e, st) {
    step('EXCEPTION: $e\n$st');
    return 1;
  }
}

bool get _isOhos => Platform.operatingSystem == 'ohos';

class _SelfSignedHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback =
          (X509Certificate cert, String host, int port) => true;
  }
}

/// 闪退取证与存活兜底：
/// - 未捕获异步/框架异常全部落盘 `himi_runtime.log`（原生闪退也可用
///   最后一条日志定位阶段）
/// - [PlatformDispatcher.onError] 返回 true = 应用已处理，进程不直接终止
void _installErrorHooks() {
  final prevPresent = FlutterError.onError;
  FlutterError.onError = (details) {
    LogService().log('FATAL',
        'FlutterError: ${details.exceptionAsString()}\n${details.stack}',
        sync: true);
    prevPresent?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    LogService().log('FATAL', 'Uncaught async error: $error\n$stack',
        sync: true);
    return true;
  };
  // 645：把 debugPrint 也接入运行时日志。
  //
  // 【教训】排查 644/643 时，media_kit 适配器内部全部用 debugPrint 输出
  // （如 `media_kit teardown: native dispose`）。而 release 版 debugPrint
  // 不产生任何输出，也不进 himi_runtime.log → 无法判断 dispose 是否执行，
  // 直接导致我误判过一次根因（以为 teardown 从未发生）。
  //
  // 【限流】media_kit 在高频路径也会 debugPrint（位置更新等），
  // 同步写盘不能无节制。这里做两件事：
  // 1. 总量上限 2000 行（超过后静默丢弃，避免日志文件无限膨胀）；
  // 2. 相同内容 1 秒内只记一次（去掉高频重复噪音）。
  var debugForwarded = 0;
  String lastDebugMessage = '';
  DateTime lastDebugAt = DateTime.fromMillisecondsSinceEpoch(0);
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message == null || message.isEmpty) return;
    if (debugForwarded >= 2000) return;
    final now = DateTime.now();
    if (message == lastDebugMessage &&
        now.difference(lastDebugAt) < const Duration(seconds: 1)) {
      return;
    }
    lastDebugMessage = message;
    lastDebugAt = now;
    debugForwarded++;
    LogService().log('debug', message);
  };
}

Future<void> _cleanupInstalledUpdatePackages() async {
  try {
    final info = await PackageInfo.fromPlatform();
    await UpdatePackageCleaner().cleanup(currentVersion: info.version);
  } catch (e) {
    LogService().log('Update', '更新包启动清理失败: $e');
  }
}

Future<void> _bootstrap() async {
  // 711：启动分段计时——每段耗时落日志，「等好久」直接看哪段最贵。
  final bootWatch = Stopwatch()..start();
  int bootMarkMs = 0;
  void bootStage(String name) {
    final now = bootWatch.elapsedMilliseconds;
    LogService()
        .log('Boot', '$name +${now - bootMarkMs}ms（累计 ${now}ms）');
    bootMarkMs = now;
  }

  if (Platform.isWindows &&
      Platform.environment.containsKey('HIMI_RTM_SMOKE')) {
    final smokeCode = await _runRtmSmoke();
    exit(smokeCode);
  }
  bootStage('基础初始化（缓存/代理/更新清理已派发）');
  HimiImageCacheManager.install();
  // 700（流畅度）：图片内存缓存按设备内存分档放宽（海报墙滚动少驱逐少重解码，
  // 见 image_cache_tuning.dart）。探测失败传 0 → 最低档。
  applyImageCacheTuning(estimateTotalMemoryMb());
  // 700：本机媒体代理（图片鉴权转发 / 云盘续签 302，官方 fnproxy 同款）。
  // 启动期初始化；未启动时改写函数优雅降级（原 URL / 续签不可用）。
  // 不在业务路径自动启动：HttpServer 构造会挂 idle 定时器，测试 FakeAsync
  // 域内启动会以「Timer 未清」炸测试。
  unawaited(LocalMediaProxy.instance.start());
  unawaited(_cleanupInstalledUpdatePackages());
  // 751 P5：本地头像目录预热（飞牛「上传头像」本地存/本地显示；
  // serverAvatarUrl 同步读，须在首帧前备好目录）。
  unawaited(LocalAvatarStore.ensureReady());
  // 752：本地自定义库封面目录预热（getLibraries 映射同步读）。
  unawaited(LocalLibraryCoverStore.ensureReady());
  // 753：社区模板目录预热（模板选择器预览路径同步读）。
  unawaited(ImportedTemplateStore.ensureReady());
  // 桌面三端：窗口管理（播放器窗口全屏）依赖
  final isDesktopHost = Platform.isWindows ||
      Platform.isMacOS ||
      Platform.isLinux;
  if (isDesktopHost) {
    try {
      await windowManager.ensureInitialized();
      // 796：窗口控制通道（自绘标题条）+ **启动即启用自绘无边框**
      //（shell 首页属非房间；进房间时播放页会立刻置回 false = 系统标题栏）。
      WindowControls.ensureInitialized();
      unawaited(WindowControls.setFrameless(true));
      // 708：最小窗口尺寸（防拖太小布局崩坏）。
      await windowManager.setMinimumSize(const Size(960, 600));
      // 708：窗口关闭时保存几何（fire-and-forget，不阻塞退出）。
      windowManager.addListener(_WindowBoundsListener());
    } catch (_) {}
  }

  // 710 启动提速：几何恢复与下面的加载项并行（原串行拖首帧数秒）。
  Future<void> restoreWindowBounds() async {
    try {
      // 712：旧 secure storage 几何一次性迁移（读失败静默；引擎活着时
      // 读通道安全，关闭链上已不再碰 secure storage）。
      // 713（G2）：迁移读也走门面串行队列（全项目零裸插件调用）。
      final legacy = HimiSecureStorage();
      WindowBoundsStore.legacyRead =
          (key) => legacy.read(key: key);
      final bounds =
          await WindowBoundsStore().load().timeout(const Duration(seconds: 3));
      if (bounds == null) return;
      if (bounds.maximized) {
        await windowManager.setBounds(
            Rect.fromLTWH(bounds.x, bounds.y, bounds.width, bounds.height));
        await windowManager.maximize();
      } else {
        await windowManager.setBounds(Rect.fromLTWH(
            bounds.x, bounds.y, bounds.width, bounds.height));
      }
    } catch (e) {
      LogService().log('Diag', '窗口几何恢复失败/超时（用默认位置）: $e');
    }
  }
  // 676：主窗口关闭 → Qt 播放窗**跟随退出**。
  //
  // Qt 进程由 `Process.start(mode: detached)` 拉起，父进程退出**不会**
  // 带走子进程（真机：关掉详情窗口后播放窗还挂在桌面上）。双保险：
  //   ① 这里 onWindowClose 主动 kill（正常关闭路径，立刻生效）；
  //   ② Qt 侧 `--parent-pid` 句柄守卫（崩溃/被任务管理器杀掉也能收）。
  if (Platform.isWindows) {
    try {
      windowManager.addListener(_QtPlayerWindowCloseListener());
    } catch (_) {}
  }
  HttpOverrides.global = _SelfSignedHttpOverrides();

  final authService = EmbyAuthService();
  final agoraNotifier = AgoraConfigNotifier();
  final settingsNotifier = SettingsNotifier();
  DeviceProfile deviceProfile = const DeviceProfile();

  // 709 白屏加固 + 710 启动提速：启动项**并行**执行——
  // ① 每项独立 try + 3s 超时（低端盒子 KeyStore 阉割 → secure storage
  //    可能挂起，无超时则 runApp 永不执行 → 纯白屏）；
  // ② 原先 auth → agora → settings → probe 四段串行累加秒级延迟，
  //    互不依赖的四段改 Future.wait 并行，首帧显著提前。
  Future<void> guard(String name, Future<void> Function() run) async {
    try {
      await run().timeout(const Duration(seconds: 3));
    } catch (e, st) {
      LogService().log('FATAL', '$name 失败/超时（降级继续）: $e\n$st');
    }
  }

  await Future.wait([
    guard('EmbyAuthService.init', () => authService.init()),
    guard('AgoraConfigNotifier.load', () => agoraNotifier.load()),
    guard('SettingsNotifier.load', () => settingsNotifier.load()),
    guard('设备能力评估', () async {
      final p = await DeviceProfileService.instance.probe();
      deviceProfile = p;
      LogService().log('Diag', '设备能力评估: ${p.summary}');
    }),
    if (isDesktopHost) restoreWindowBounds(),
  ]);
  bootStage('并行启动项（auth/agora/settings/probe/窗口几何）');
  // EGL 故障跨重启持久化（H96_Max_RK3528）：已确认故障的设备启动即
  // 置位检测器 → 首次进片走 SurfaceView 直写，跳过 texture GL 创建，
  // 根除「3004 → 自愈 stop 与 EGL 创建并发 → native crash」链路。
  if (settingsNotifier.snapshot.eglFaultSeen) {
    eglFaultDetector.markFault();
    LogService().log('Diag', 'EGL 故障持久化标记命中 → 直写模式启动');
  } else if (deviceProfile.eglBroken(eglFaultSeen: false)) {
    // 启动评估发现 EGL 明确不可用：提前落盘持久标记，首次进片即
    // 直写（无需先失败一轮）；卡片「清除兼容标记」可复位重测。
    eglFaultDetector.markFault();
    await settingsNotifier.update(eglFaultSeen: true);
    LogService().log('Diag',
        '启动能力评估: EGL 不可用（${deviceProfile.gl.error ?? deviceProfile.gl.windowError ?? "?"}）→ 已持久化直写标记');
  }
  // 709：TV/手机彻底分离——模式由安装包决定，不再运行时自动识别：
  // tv 包恒 TV 模式、phone 包恒非 TV（含旧存档迁移，标 userSet 防翻回）。
  try {
    // update(tvMode:) 内部自动置 tvModeUserSet=true（防旧自动识别翻回）。
    if (kTvEdition && !settingsNotifier.snapshot.tvMode) {
      await settingsNotifier
          .update(tvMode: true)
          .timeout(const Duration(seconds: 3));
    } else if (kPhoneEdition && settingsNotifier.snapshot.tvMode) {
      await settingsNotifier
          .update(tvMode: false)
          .timeout(const Duration(seconds: 3));
    }
  } catch (e, st) {
    LogService().log('FATAL', 'EDITION 模式写入失败（继续启动）: $e\n$st');
  }

  // fvp/mdk 全局选项：registerWith 全局生效一次且须在首个播放器创建
  // 前调用 → 移到设置加载后，按已存盘设置注入（audio.xa2.persistent：
  // Windows XAudio2 引擎不销毁，切集换源无瞬态；renderCompatMode：
  // rockchip GL 渲染变体，视频全黑机型实验开关）。videoout.hdr 恒 0
  // （HDR/DV 输出改由 Player.set(ColorSpace) 逐内容控制）。
  // 详见 fvp_options.dart。
  //
  // EGL_SDR_DEPTH=8（1.1.193 实验）：环境变量须在 mdk 读取前设置，
  // 故在 registerWith 之前通过 FFI setenv() 注入。强制 8-bit SDR
  // 渲染表面，修复 Adreno 740 10-bit 表面跨上下文采样损坏丢帧。
  if (Platform.isAndroid && settingsNotifier.snapshot.renderDepth8) {
    final ok = EnvService.instance.applyRenderDepth8();
    LogService().log('Diag', 'EGL_SDR_DEPTH=8: ${ok ? "已设置" : "设置失败"}');
  }
  if (_isOhos) {
    LogService().log('Diag', 'HarmonyOS: 仅 MPV 内核，跳过 fvp/mdk 初始化');
  } else if (Platform.isIOS) {
    // 817：iOS 单用 Erika（vendored fvp 的 ios 平台已裁掉）——不能再调
    // fvp.registerWith（插件未注册会抛），也无需 mdk / MediaKit 初始化。
    LogService().log('Diag', 'iOS: Erika 单引擎，跳过 fvp/mdk 初始化');
  } else {
    final fvpOptions = buildFvpOptions(
      xa2Persistent: Platform.isWindows,
      renderCompatMode: AppSettings.effectiveRenderCompatMode(
          settingsNotifier.snapshot.renderCompatMode),
      avsyncAudioAdaptive: settingsNotifier.snapshot.avsyncAudioAdaptive,
    );
    fvp.registerWith(options: fvpOptions);
    // media_kit 底层库初始化（himi_mpv 的 Player / VideoController 依赖）。
    // iOS 走 Erika 不建 media_kit Player，libmpv 也未随包，不能初始化。
    if (Platform.isAndroid || Platform.isWindows) {
      MediaKit.ensureInitialized();
    }
    // 注入取证行：真机上无法从其他途径证明 global 选项已生效
    LogService().log('Diag', 'fvp options: $fvpOptions');

    // mdk 初始 log handler（深度诊断未开时生效，开启后由播放器接管）：
    // EGL 故障签名检测（黑屏自愈，见 EglFaultDetector）+ error 行转发。
    // 不用 setLogHandler(null)：那会永久关闭 mdk 内部日志。
    mdk.setLogHandler((level, message) {
      if (eglFaultDetector.feed(message)) {
        LogService().log('mdk', message.trim());
      } else if (level == mdk.LogLevel.error) {
        LogService().log('mdk', message.trim());
      }
    });
  }

  bootStage('fvp/media_kit 初始化' + (_isOhos ? '（鸿蒙跳过）' : ''));

  // 液态玻璃 shader 预热——710 移出阻塞链（原注释即承诺「不阻塞窗口
  // 首帧」，实现却在 runApp 前 await）：首帧画完立即后台跑，首次出现
  // 玻璃面板时大概率已就绪（未就绪则占位帧/白闪一次，与旧版最坏一致）。
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    final warmupSw = Stopwatch()..start();
    try {
      await LiquidGlassWidgets.initialize(
        // 766：显式 always——1.26.0 起 `auto` 在安卓跳过全部 shader 预载
        // （防 Flutter 3.50+ GLES 后端阻塞图片解码，#616）。HIMI 固定
        // Flutter 3.47 不受该问题影响，且本调用已在首帧后后台跑（710 脱离
        // 阻塞链）——保持既有「启动期编译完、首用零编译」语义，不让升级
        // 静默改变预热行为。
        // 767：warmUpMode 平台化（**Windows 启动黑屏回归修复**）——`always`
        // 会强制预载 Windows 永不绘制的 premium 着色器（liquid_glass_render
        // 1564 行 + lens_content_warp），FXC 编译风暴 = 714 杀掉的「给不用
        // 的功能付启动费」原样回归。仅安卓保留 always（1.26.0 起 auto 会
        // 跳过安卓全部 shader 预载），其余平台 auto。
      warmUpMode: (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          ? GlassWarmUpMode.always
          : GlassWarmUpMode.auto,
      ).timeout(const Duration(seconds: 3));
      // 832：GlassPerf 打点——预载实际耗时（定位「启动期被 shader 编译
      // 拖住」；配合 PagePerf 首开打点交叉裁决）。
      LogService().log('GlassPerf',
          'shader 预载完成 耗时=${warmupSw.elapsedMilliseconds}ms');
    } catch (e, st) {
      LogService().log('FATAL',
          '液态玻璃预热失败/超时（降级继续）耗时=${warmupSw.elapsedMilliseconds}ms: $e\n$st');
    }
  });

  // 670：Qt 播放器**启动即预热**（隐藏待命）——冷启动的数秒被完全
  // 掩盖，起播窗口秒出。失败静默（起播时再试/回退 646）。
  //
  // 685：Windows 恒预热（Qt 播放器已硬编码启用，不再看设置开关）。
  if (Platform.isWindows) {
    unawaited(MpvSessionPlatform.prewarmQtPlayer());
    LogService().log('Diag', 'Qt 播放器预热已触发（隐藏待命）');
  }

  bootStage('runApp 前置（Qt 预热派发等）');

  // 713（P0）：帧级打点——addPostFrameCallback 的「首帧完成」只是 UI 线程
  // 提交绘制指令；**像素上屏**耗时在 raster 线程（着色器编译就发生在这）。
  // 逐帧落 build/raster 耗时（前 12 帧），启动黑箱直接看 rasterDuration。
  // 832：持续喂 PageOpenTrace（[PagePerf] 首开打点）——前 12 帧的 Boot
  // 打点保留，之后帧只在有活跃首开追踪时消费（每路由只报一次，不刷屏）。
  {
    var frameNo = 0;
    WidgetsBinding.instance.addTimingsCallback((timings) {
      for (final t in timings) {
        PageOpenTrace.instance.onFrame(
          buildMs: t.buildDuration.inMilliseconds,
          rasterMs: t.rasterDuration.inMilliseconds,
        );
        if (frameNo >= 12) continue;
        frameNo++;
        LogService().log(
            'Boot',
            '帧#$frameNo build=${t.buildDuration.inMilliseconds}ms '
            'raster=${t.rasterDuration.inMilliseconds}ms '
            'total=${t.totalSpan.inMilliseconds}ms');
      }
    });
  }

  runApp(
    ProviderScope(
      overrides: [
        embyAuthServiceProvider.overrideWithValue(authService),
        agoraConfigProvider.overrideWith((ref) => agoraNotifier),
        settingsProvider.overrideWith((ref) => settingsNotifier),
        deviceProfileProvider.overrideWith((ref) => deviceProfile),
      ],
      child: const HimiSyncApp(),
    ),
  );

  // 803：Agora RTM SDK **启动期预热**（Windows）。
  //
  // 房间首开的「卡几秒」= 首次 `createAgoraRtmClient`（含 SDK 冷初始化）
  // 同步跑在平台线程（Win32 消息泵被堵 → 窗口看得见点不动）。C++ 侧已把
  // initialize 挪到工作线程（不再堵消息泵），这里再把一次性成本提前到
  // 启动空闲期——进房时 RTM 建连显著变快。失败静默（进房会再试）。
  if (Platform.isWindows) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final appId = agoraNotifier.snapshot?.appId;
      if (appId == null || appId.isEmpty) return;
      try {
        final sw = Stopwatch()..start();
        await WindowsRtmClient.initialize(
          appId: appId,
          userId: 'himi_rtm_prewarm',
        );
        LogService().log('RTM', '启动预热完成（${sw.elapsedMilliseconds}ms）');
      } catch (e) {
        LogService().log('RTM', '启动预热失败（进房重试）: $e');
      }
    });
  }

  // 711：首帧完成打点。713 勘误：addPostFrameCallback = UI 线程**提交**
  // 绘制指令，不代表像素上屏（窗口 Show 已在 713 与首帧解耦，见
  // flutter_window.cpp；上屏耗时看上面的帧级 rasterDuration）。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    bootStage('首帧提交完成（UI 线程绘制指令已提交）');
  });

  // 应用图标启动自愈：已存设置与系统当前图标不一致时重应用
  // （首帧后执行，确保插件 Activity 已附着）。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(AppIconService.syncOnStart(settingsNotifier.snapshot.appIcon));
  });
}

void main() async {
  // 711：启动耗时取证首行——native wWinMain 已把进程入口墙钟写进
  // HIMI_BOOT_WALL_MS。此前日志首条就是 bootstrap 中段，「双击 →
  // Dart VM」这段黑箱（真机 160552：首条 21.755，前面无从判断）。
  _logBootEntry();
  WidgetsFlutterBinding.ensureInitialized();
  _installErrorHooks();
  runZonedGuarded(_bootstrap, (error, stack) {
    LogService().log('FATAL', 'Zone error: $error\n$stack', sync: true);
  }, zoneSpecification: ZoneSpecification(
    // 694：全项目所有 print 也进 himi_logs（限流防刷盘，同 debugPrint）。
    print: (self, parent, zone, line) {
      LogService().log('print', line);
    },
  ));
}

/// 711：进程入口 → Dart main() 耗时打点（仅 Windows 写了该环境变量；
/// 其他平台静默跳过）。负值/超 120s 视为时钟异常不打，避免误导。
///
/// 712：拆**三段**——真机 183740 实测 Dart 侧全程只 ~1.4s，「等 15 秒」
/// 的 ~13.6s 落在「进程创建 → wWinMain」（EXE/DLL 映像加载 + 杀软扫描），
/// 要靠 GetProcessTimes 的进程创建墙钟才能看见：
///   ① 进程创建 → wWinMain 入口（HIMI_BOOT_PROC_CREATE_MS → WALL）
///   ② wWinMain 入口 → Dart main（WALL → now）
///   （③ Dart main → 首帧在 _bootstrap 的 bootStage 里）
void _logBootEntry() {
  try {
    final now = DateTime.now().millisecondsSinceEpoch;
    final wallRaw = Platform.environment['HIMI_BOOT_WALL_MS'];
    final wallMs = wallRaw == null ? null : int.tryParse(wallRaw);
    if (wallMs == null || wallMs <= 0) return;
    final toMain = now - wallMs;
    if (toMain < 0 || toMain > 120000) return;

    final procRaw = Platform.environment['HIMI_BOOT_PROC_CREATE_MS'];
    final procMs = procRaw == null ? null : int.tryParse(procRaw);
    if (procMs != null && procMs > 0) {
      final loadImage = wallMs - procMs;
      if (loadImage >= 0 && loadImage <= 120000) {
        LogService().log('Boot',
            '进程创建 → wWinMain: ${loadImage}ms（EXE/DLL 加载+杀软扫描段）');
      }
    }
    LogService().log('Boot', '进程入口 → Dart main: ${toMain}ms');
  } catch (_) {}
}

/// 676：主窗口关闭事件 → 收掉 Qt 播放器进程（幂等）。
///
/// 679/680：**`window_manager` 的 WM_CLOSE 是先发 `close` 事件、再检查
/// `IsPreventClose()`**（见插件源码）——所以拦截态下本回调**也会**被调用。
/// 早期实现误以为它不会触发，导致「房间模式点 X 直接关掉 Qt 播放窗、
/// 房间悬空」（真机回归「退出房间没生效」）。
///
/// 正确分工：
/// - 房间播放中（[RoomExitRequest.hasRoomListener]）→ 只发退出请求，
///   **不关 Qt**；由播放页弹确认框决定后续
/// - 单人播放 → 直接关 Qt（保持原语义）
///
/// 708：窗口关闭时保存几何（fire-and-forget）。
///
/// 711（关闭崩溃根治）：**关闭链零异步、零通道调用**——
/// 旧实现在 onWindowClose 里 `await windowManager.getBounds()` +
/// secure storage 写盘，与引擎拆除（WM_DESTROY → flutter_controller_
/// 销毁）赛跑，通道应答打到已释放引擎 → flutter_windows.dll
/// 0xc0000005（真机 1000 事件 ×2，固定偏移 0x1551f）。
/// 现改为：**移动/缩放/最大化事件里节流缓存**几何（运行期调用，引擎活着），
/// onWindowClose 只做一次**同步**文件写（零 await）。
class _WindowBoundsListener with WindowListener {
  _WindowBoundsListener();

  /// 运行期缓存的几何（事件里更新，关闭时同步写出）。
  WindowBounds? _cached;
  DateTime _lastPersist = DateTime.fromMillisecondsSinceEpoch(0);

  /// 运行期事件里更新缓存 + 节流落盘（2s）。
  Future<void> _refreshCache() async {
    try {
      final rect = await windowManager.getBounds();
      final maximized = await windowManager.isMaximized();
      _cached = WindowBounds(
        x: rect.left,
        y: rect.top,
        width: rect.width,
        height: rect.height,
        maximized: maximized,
      );
      final now = DateTime.now();
      if (now.difference(_lastPersist) > const Duration(seconds: 2)) {
        _lastPersist = now;
        await WindowBoundsStore().save(_cached!);
      }
    } catch (_) {}
  }

  @override
  void onWindowMoved() => unawaited(_refreshCache());

  @override
  void onWindowResized() => unawaited(_refreshCache());

  @override
  void onWindowMaximize() => unawaited(_refreshCache());

  @override
  void onWindowUnmaximize() => unawaited(_refreshCache());

  @override
  void onWindowRestore() => unawaited(_refreshCache());

  @override
  void onWindowClose() {
    // 711：同步写出（零 await/零通道）——绝不与引擎拆除竞态。
    // 没缓存（未移动过窗口）→ 直接跳过，下次用默认几何，无损失。
    final b = _cached;
    if (b != null) {
      WindowBoundsStore().saveSync(b);
    }
  }
}

class _QtPlayerWindowCloseListener with WindowListener {
  @override
  void onWindowClose() {
    if (RoomExitRequest.hasRoomListener) {
      // 房间模式：交给播放页弹「退出房间」确认框
      RoomExitRequest.request();
      return;
    }
    // 713（H1）：真走关闭 → 第一件事落闩——此后 secure storage/RTM 一律
    // 不再发起通道类调用（应答撞引擎拆除即 flutter_windows.dll 崩溃）。
    AppCloseGate.seal();
    unawaited(MpvSessionPlatform.closeQtPlayer());
  }
}

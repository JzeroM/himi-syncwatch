import 'dart:convert';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/top_bar_clock_format.dart';
import 'package:himi_syncwatch/services/himi_secure_storage.dart';

const _storageKey = 'himi_app_settings';

final settingsProvider =
    StateNotifierProvider<SettingsNotifier, AppSettings>((ref) {
  throw UnimplementedError();
});

class SettingsNotifier extends StateNotifier<AppSettings> {
  SettingsNotifier({FlutterSecureStorage? storage})
      // 713（G1）：设置非机密 → 门面路由普通 JSON 文件（原子写），
      // 免疫 .dat 损坏风暴；旧值经门面一次性迁移。
      : _storage = storage ?? HimiSecureStorage(plainKeys: {_storageKey}),
        super(const AppSettings());

  final FlutterSecureStorage _storage;

  /// 当前设置快照（bootstrap 在 runApp 前读取注入 fvp 全局选项，
  /// `state` 为 protected 成员，子类内访问合法）。
  AppSettings get snapshot => state;

  Future<void> load() async {
    final raw = await _storage.read(key: _storageKey);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final loaded = AppSettings.fromJson(decoded);
      state = loaded;
      // 655：640 锁死纹理的一次性迁移若已生效，立刻回写存档。
      //
      // 【为什么要回写】`fromJson` 的迁移是**纯函数**（只改内存值）。
      // 不回写的话存档里仍是 `texture + userSet=true`，每次启动都会重新
      // 计算一遍——结果虽然一致（幂等），但存档与实际行为长期不一致，
      // 排查问题时会看到「设置页显示 Surface，存档里却是 texture」的
      // 误导性现象。回写后存档立即反映迁移结果，且
      // `mpvTextureAutoMigrated=true` 落盘保证迁移不再重复。
      if (loaded.mpvTextureAutoMigrated &&
          decoded['mpvTextureAutoMigrated'] != true) {
        await _storage.write(
          key: _storageKey,
          value: jsonEncode(loaded.toJson()),
        );
      }
    } catch (_) {}
  }

  Future<void> update({
    String? decodeMode,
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
    int? mpvMaxBufferMb,
    int? mpvMaxBufferSecs,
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
    String? videoOutput,
    String? mpvVideoOutput,
    String? mpvRenderer,
    bool? useQtPlayer,
    bool? renderCompatMode,
    bool? videoDecoderNoImage,
    bool? videoDecoderLowLatency,
    bool? renderDepth8,
    bool? hdrGlWorkaround,
    bool? avsyncAudioAdaptive,
    bool? eglFaultSeen,
    Object? themeColor = AppSettings.unsetValue,
    Object? appIcon = AppSettings.unsetValue,
    Object? categoryColumns = AppSettings.unsetValue,
    Object? glassBlur = AppSettings.unsetValue,
    Object? glassThickness = AppSettings.unsetValue,
    Object? glassEdgeZone = AppSettings.unsetValue,
    Object? glassSaturation = AppSettings.unsetValue,
    Object? glassChromatic = AppSettings.unsetValue,
    Object? glassLightIntensity = AppSettings.unsetValue,
    Object? glassRefractiveIndex = AppSettings.unsetValue,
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
  }) async {
    final wasTvMode = state.tvMode;
    state = state.copyWith(
      decodeMode: decodeMode,
      // 手动改动解码方式即标记「用户已设置」，TV 模式默认硬解不再覆盖
      decodeModeUserSet: decodeMode != null ? true : null,
      playerKernel: playerKernel,
      anime4kEnabled: anime4kEnabled,
      anime4kMode: anime4kMode,
      anime4kQuality: anime4kQuality,
      anime4kIn4k: anime4kIn4k,
      anime4kOnHdr: anime4kOnHdr,
      sdrToHdr: sdrToHdr,
      sdrToHdrTargetNits: sdrToHdrTargetNits,
      dynamicBrightness: dynamicBrightness,
      dvFel: dvFel,
      audioPassthrough: audioPassthrough,
      audioPassthroughFallback: audioPassthroughFallback,
      mdkBufferMinMs: mdkBufferMinMs,
      mdkBufferMaxMs: mdkBufferMaxMs,
      mdkDemuxCacheRanges: mdkDemuxCacheRanges,
      lastUpdateCheckAt: lastUpdateCheckAt,
      skipUpdateVersion: skipUpdateVersion,
      updatePromptEnabled: updatePromptEnabled,
      showSyncDebug: showSyncDebug,
      showNetworkSpeed: showNetworkSpeed,
      mpvMaxBufferMb: mpvMaxBufferMb,
      mpvMaxBufferSecs: mpvMaxBufferSecs,
      skipIntroOutroEnabled: skipIntroOutroEnabled,
      useServerSegments: useServerSegments,
      autoSkipIntroOutroEnabled: autoSkipIntroOutroEnabled,
      topBarClockFormat: topBarClockFormat,
      playbackSpeed: playbackSpeed,
      stereoDownmix: stereoDownmix,
      erikaBackgroundPlayback: erikaBackgroundPlayback,
      erikaUpscalerChoice: erikaUpscalerChoice,
      erikaReadAheadMb: erikaReadAheadMb,
      erikaBackBufferMb: erikaBackBufferMb,
      audioRenderer: audioRenderer,
      // 手动改动音频后端即标记「用户已设置」，旧默认值迁移不再覆盖
      audioRendererUserSet: audioRenderer != null ? true : null,
      deepDiagnostics: deepDiagnostics,
      glassUi: glassUi,
      navBarStyle: navBarStyle,
      appearanceMode: appearanceMode,
      versionPreference: versionPreference,
      serverViewMode: serverViewMode,
      homeSourceMode: homeSourceMode,
      tmdbApiKey: tmdbApiKey,
      tmdbApiBase: tmdbApiBase,
      tmdbImageBase: tmdbImageBase,
      tmdbWatchRegion: tmdbWatchRegion,
      omdbApiKey: omdbApiKey,
      traktAutoSync: traktAutoSync,
      traktSyncIntervalMinutes: traktSyncIntervalMinutes,
      traktDisabledServerIds: traktDisabledServerIds,
      tvMode: tvMode,
      tvSyncEnabled: tvSyncEnabled,
      homeCarousel: homeCarousel,
      // 手动改动 TV 开关即标记「用户已设置」，此后自动识别不再覆盖
      tvModeUserSet: tvMode != null ? true : null,
      videoOutput: videoOutput,
      // 手动改动视频输出即标记「用户已设置」，EGL 故障归一不再覆盖
      videoOutputUserSet: videoOutput != null ? true : null,
      mpvVideoOutput: mpvVideoOutput,
      mpvRenderer: mpvRenderer,
      useQtPlayer: useQtPlayer,
      mpvVideoOutputUserSet: mpvVideoOutput != null ? true : null,
      renderCompatMode: renderCompatMode,
      videoDecoderNoImage: videoDecoderNoImage,
      videoDecoderLowLatency: videoDecoderLowLatency,
      renderDepth8: renderDepth8,
      hdrGlWorkaround: hdrGlWorkaround,
      avsyncAudioAdaptive: avsyncAudioAdaptive,
      eglFaultSeen: eglFaultSeen,
      themeColor: themeColor,
      appIcon: appIcon,
      categoryColumns: categoryColumns,
      glassBlur: glassBlur,
      glassThickness: glassThickness,
      glassEdgeZone: glassEdgeZone,
      glassSaturation: glassSaturation,
      glassChromatic: glassChromatic,
      glassLightIntensity: glassLightIntensity,
      glassRefractiveIndex: glassRefractiveIndex,
      danmakuDefaultOn: danmakuDefaultOn,
      danmakuApiUrl: danmakuApiUrl,
      danmakuScrollRows: danmakuScrollRows,
      danmakuTopRows: danmakuTopRows,
      danmakuBottomRows: danmakuBottomRows,
      danmakuBlockTop: danmakuBlockTop,
      danmakuBlockBottom: danmakuBlockBottom,
      danmakuBlockWords: danmakuBlockWords,
      danmakuSpeed: danmakuSpeed,
      danmakuFontSize: danmakuFontSize,
      danmakuOpacity: danmakuOpacity,
      danmakuServersJson: danmakuServersJson,
      danmakuColorMode: danmakuColorMode,
      danmakuCustomColor: danmakuCustomColor,
      danmakuOutlineWidth: danmakuOutlineWidth,
      danmakuOutlineColor: danmakuOutlineColor,
    );
    // 手动开启 TV 模式：立即应用 TV 专属默认（硬解/AudioTrack/SurfaceView，
    // 未手动设置过才改写）；关闭 TV 不回写（单向默认）。
    if (!wasTvMode && state.tvMode) {
      state = _applyTvDefaults(state);
    }
    await persist();
  }

  /// TV 模式专属默认：TV 模式开启时，用户从未手动设置过的解码方式/
  /// 音频后端/视频输出落盘为 TV 实测更稳的组合（硬解 + AudioTrack +
  /// SurfaceView）。单向默认：关闭 TV 模式不回写（回改需手动设置）；
  /// 手动设置一律优先。
  static AppSettings _applyTvDefaults(AppSettings s) {
    if (!s.tvMode) return s;
    var next = s;
    if (!next.decodeModeUserSet && next.decodeMode != 'hw') {
      next = next.copyWith(decodeMode: 'hw');
    }
    if (!next.audioRendererUserSet && next.audioRenderer != 'AudioTrack') {
      next = next.copyWith(audioRenderer: 'AudioTrack');
    }
    if (!next.videoOutputUserSet &&
        !AppSettings.isSurfaceViewMode(next.videoOutput)) {
      next = next.copyWith(videoOutput: 'surfaceView');
    }
    return next;
  }

  /// TV 自动识别（策略 A）+ TV 专属默认（v1.1.75 起 videoOutput、
  /// v1.1.176 增 audioRenderer，v1.2.64 增硬解默认，`tvMode` 键控）：
  /// - 检测为 TV 设备且用户从未手动设置过、当前未开启 → 静默开启 TV 模式；
  /// - TV 模式开启且用户从未手动选过音频后端/视频输出 → 落盘
  ///   硬解 + AudioTrack + SurfaceView（RK3528 等盒子 texture 档 3004 全黑，
  ///   首播即出画，免黑屏自愈一轮）。走 copyWith+persist 而非 update()，
  ///   避免误标 [AppSettings.decodeModeUserSet]/[AppSettings.audioRendererUserSet]/
  ///   [AppSettings.videoOutputUserSet]；
  ///   关闭 TV 模式不回写（单向默认，回改需手动设置）。
  ///
  /// 其余情况无任何副作用（手动设置一律优先）。
  Future<void> applyTvAutoDetection({required bool isTelevision}) async {
    var next = state;
    var changed = false;
    // 642：TV 模式**只有安卓有**（遥控器 D-pad 适配）。
    //
    // 原实现只强制关 Windows，鸿蒙/iOS 的旧存档若 `tvMode=true` 会一直
    // 按 TV 观感渲染，而设置页开关在 642 起已隐藏 → 用户**无法关闭**，
    // 卡死在「TV 布局 + 无遥控」。故非安卓一律强制关闭并标记 userSet
    // （避免后续 `isTelevision` 又把它打开）。
    final platformSupportsTv =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    if (!platformSupportsTv && next.tvMode) {
      next = next.copyWith(tvMode: false, tvModeUserSet: true);
      changed = true;
    }
    if (isTelevision && !next.tvModeUserSet && !next.tvMode) {
      next = next.copyWith(tvMode: true);
      changed = true;
    }
    final withDefaults = _applyTvDefaults(next);
    if (!identical(withDefaults, next)) {
      next = withDefaults;
      changed = true;
    }
    if (!changed) return;
    state = next;
    await persist();
  }

  /// 落盘当前设置（测试中可覆写以绕过平台通道）。
  Future<void> persist() async {
    await _storage.write(key: _storageKey, value: jsonEncode(state.toJson()));
  }
}

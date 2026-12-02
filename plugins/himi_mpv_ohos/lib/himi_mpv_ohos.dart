import 'dart:async';

import 'package:flutter/services.dart';
import 'package:himi_mpv_core/himi_mpv_core.dart';

export 'package:himi_mpv_core/himi_mpv_core.dart'
    show
        MpvEvent,
        MpvHdrCapabilities,
        MpvPollResult,
        MpvPropertyEvent,
        MpvSession;
export 'himi_mpv_surface_view.dart';

/// HIMI HarmonyOS MPV 播放器的 Dart 侧接口。
///
/// 与 ohos 侧 `HimiMpvOhosPlugin` 一一对应：MethodChannel `himi_mpv` 下发
/// 命令，EventChannel `himi_mpv/events` 回传 mpv 属性/事件/日志。
///
/// 线程模型：所有方法都是异步的，且不阻塞 UI 线程；原生侧 mpv 自带事件
/// 线程，属性观察由 mpv 主动推送。
class HimiMpvPlayer implements MpvSession {
  @override
  Future<void> command(List<String> args) async {
    // 700：mpv 原生命令通道（ASR 听译字幕轨 sub-reload 等）——鸿蒙二期
    // 接入；一期 no-op 降级。
  }

  HimiMpvPlayer._({
    required int textureId,
    required bool nativeSurface,
    required bool hdrOutput,
  })  : _textureId = textureId,
        _nativeSurface = nativeSurface,
        _hdrOutput = hdrOutput;

  static const MethodChannel _methods = MethodChannel('himi_mpv');
  static const EventChannel _events = EventChannel('himi_mpv/events');
  static const EventChannel _nativeUiEvents =
      EventChannel('himi_mpv/native_ui');

  /// Flutter 纹理 id（用于 `Texture(textureId: ...)` 渲染视频）。
  /// 0 = 原生 Surface（平台视图）模式。
  final int _textureId;

  /// 原生确认的实际渲染路径，不再由 textureId 反推。
  final bool _nativeSurface;

  /// 原生确认的 HDR 直出状态。
  final bool _hdrOutput;
  @override
  int get textureId => _textureId;

  @override
  bool get usesNativeSurface => _nativeSurface;

  @override
  bool? get hdrOutputActive => _hdrOutput;

  @override
  Stream<Map<Object?, Object?>> get events => HimiMpvPlayer.eventStream;

  /// 原生属性/事件流（全局单例广播流）。
  static Stream<Map<Object?, Object?>>? _eventStream;

  /// 创建播放器。
  ///
  /// 原生返回 `{textureId, nativeSurface, hdrOutput}`：
  /// - nativeSurface=true：XComponent 原生 Surface；
  /// - nativeSurface=false：Flutter 纹理，textureId>0；
  /// - hdrOutput：原生确认的 HDR 直出状态。
  ///
  /// [hwdecMode] 硬解渲染档位：'standard'（完整画质：插值补帧+大缓冲）/
  /// 'performance'（高性能，默认）/ 'extreme'（极速）。
  /// [width]/[height] 仅作为初始尺寸提示，实际以纹理/布局为准。
  static Future<HimiMpvPlayer> create({
    int width = 1920,
    int height = 1080,
    String hwdecMode = 'performance',
    bool nativeSurface = false,
    bool nativeUi = false,
    bool hdr = false,
    bool hlg = false,
    /// 697：杜比视界内容（决定 tone-mapping 策略）。
    bool dv = false,
  }) async {
    final raw = await _methods.invokeMethod<Object?>('create', {
      'width': width,
      'height': height,
      'hwdecMode': hwdecMode,
      'nativeSurface': nativeSurface,
      'nativeUi': nativeUi,
      'hdr': hdr,
      'hlg': hlg,
      'dv': dv,
    });
    if (raw == null) {
      throw StateError('mpv create failed');
    }

    // 兼容旧原生包：旧版只返回 int（0=平台视图，>0=纹理）。
    if (raw is int) {
      return HimiMpvPlayer._(
        textureId: raw,
        nativeSurface: raw == 0,
        hdrOutput: hdr && raw == 0,
      );
    }
    if (raw is! Map) {
      throw StateError('mpv create returned unexpected type: $raw');
    }
    final textureId = (raw['textureId'] as num?)?.toInt() ?? 0;
    final actualNativeSurface = raw['nativeSurface'] == true;
    return HimiMpvPlayer._(
      textureId: textureId,
      nativeSurface: actualNativeSurface,
      hdrOutput: raw['hdrOutput'] == true,
    );
  }

  /// 查询当前显示 HDR 能力（鸿蒙 display.hdrFormats）。
  static Future<MpvHdrCapabilities> queryHdrCapabilities() async {
    try {
      final raw = await _methods.invokeMapMethod<String, Object?>(
        'queryHdrCapabilities',
      );
      final formats = (raw?['formats'] as List<Object?>?) ?? const [];
      return MpvHdrCapabilities(
        hdr10: formats.contains('hdr10'),
        hlg: formats.contains('hlg'),
        hdrVivid: formats.contains('hdrVivid'),
        displayHdr: formats.contains('hdr10') ||
            formats.contains('hlg') ||
            formats.contains('hdrVivid'),
      );
    } catch (e) {
      return MpvHdrCapabilities(error: '$e');
    }
  }

  /// 实时切换渲染档位（播放中生效；无会话时静默忽略，下次 create 生效）。
  static Future<void> setHwdecMode(String mode) =>
      _methods.invokeMethod<void>('setHwdecMode', {'mode': mode});

  /// 订阅原生事件流（全局单例，首个订阅者触发 onListen）。
  ///
  /// 用 `asBroadcastStream` 而非 `receiveBroadcastStream` 的返回值直接广播：
  /// 后者每次 listen 都会向原生发一次 listen 请求，多播放器场景会互相顶掉。
  static Stream<Map<Object?, Object?>> get eventStream {
    final existing = _eventStream;
    if (existing != null) return existing;
    final stream = _events
        .receiveBroadcastStream()
        .map((e) => (e as Map<Object?, Object?>))
        .asBroadcastStream();
    _eventStream = stream;
    return stream;
  }

  /// 打开媒体。
  ///
  /// [headers] 用于 Emby 鉴权（mpv `http-header-fields`）。
  /// [startMs] 起播位置，走 loadfile 的 `start` 选项（原生定位，避免
  /// 事后 seek 在可 seek 性未就绪时被丢弃）。
  ///
  /// 注意：鸿蒙上 surface 可能尚未就绪，此时原生侧会**缓存** URL，
  /// 等 XComponent 的 surface 就绪后自动加载。调用方不需要重试。
  Future<void> open(
    String url, {
    Map<String, String> headers = const {},
    int startMs = 0,
    bool pause = false,
  }) {
    return _methods.invokeMethod<void>('open', {
      'url': url,
      'headers': headers,
      'startMs': startMs,
      'pause': pause,
    });
  }

  /// 查询原生侧是否已完成 mpv 初始化且 surface 已就绪。
  ///
  /// 用于上层判断「现在能不能读属性」，避免在初始化完成前读到空值。
  Future<bool> isReady() async {
    final v = await _methods.invokeMethod<bool>('isReady');
    return v ?? false;
  }

  /// 踢一脚开始播放（playlist-pos=0）。
  ///
  /// `stop` 之后 loadFile 追加的条目不会自动开播，必须显式指派
  /// playlist-pos 才开始加载（参考 Player.ets 的 open() 序列）。
  Future<void> kickStart() => _methods.invokeMethod<void>('kick');

  Future<void> play() => _methods.invokeMethod<void>('play');

  Future<void> pause() => _methods.invokeMethod<void>('pause');

  Future<void> stop() => _methods.invokeMethod<void>('stop');

  Future<void> seek(int positionMs) =>
      _methods.invokeMethod<void>('seek', {'positionMs': positionMs});

  /// 音量 0.0–1.0（原生侧换算为 mpv 的 0–100）。
  Future<void> setVolume(double volume) =>
      _methods.invokeMethod<void>('setVolume', {'volume': volume});

  Future<void> setSpeed(double speed) =>
      _methods.invokeMethod<void>('setSpeed', {'speed': speed});

  /// 选音轨（mpv `aid`；0 = 关闭）。
  Future<void> setAudioTrack(int id) =>
      _methods.invokeMethod<void>('setAudioTrack', {'id': id});

  /// 选字幕轨（mpv `sid`；0 = 关闭）。
  Future<void> setSubtitleTrack(int id) =>
      _methods.invokeMethod<void>('setSubtitleTrack', {'id': id});

  /// 外挂字幕。
  Future<void> addSubtitle(String url,
          {String title = 'external', String lang = 'auto'}) =>
      _methods.invokeMethod<void>('addSubtitle', {
        'url': url,
        'title': title,
        'lang': lang,
      });

  Future<void> setProperty(String name, Object value) => _methods
      .invokeMethod<void>('setProperty', {'name': name, 'value': value});

  Future<String?> getProperty(String name) =>
      _methods.invokeMethod<String>('getProperty', {'name': name});

  /// 按真实视频分辨率重建纹理缓冲（拿到 video-params 后调用）。
  Future<void> resizeTexture(int width, int height) =>
      _methods.invokeMethod<void>('resizeTexture', {
        'width': width,
        'height': height,
      });

  /// 截图（BGRA 原始字节，需上层自行组装像素格式）。
  Future<Uint8List?> screenshot() =>
      _methods.invokeMethod<Uint8List>('screenshot');

  /// 轨道列表（mpv `track-list` 的 JSON 字符串）。
  Future<String?> getTracks() => _methods.invokeMethod<String>('getTracks');

  /// 视频参数（mpv `video-params` 的 JSON 字符串）。
  Future<String?> getVideoParams() =>
      _methods.invokeMethod<String>('getVideoParams');

  /// 音频参数（mpv `audio-params` 的 JSON 字符串）。
  Future<String?> getAudioParams() =>
      _methods.invokeMethod<String>('getAudioParams');

  /// 主动轮询播放状态（不依赖 EventChannel）。
  ///
  /// 原生事件流经 mpv 的 JSBind 回调派发，在某些设备/时机可能不生效；
  /// 该接口直接同步读取 mpv 属性并返回，作为 UI 的兜底数据源。
  /// 未创建/未初始化时返回 null。
  Future<MpvPollResult?> pollState() async {
    final raw = await _methods.invokeMethod<Map<Object?, Object?>>('pollState');
    return raw == null ? null : MpvPollResult.fromMap(raw);
  }

  /// 鸿蒙只有单个 XComponent surface（子窗口/平台视图互斥），无需
  /// 来源过滤与主动重同步；保留空实现以符合 [MpvSession] 契约。
  @override
  void setNativeUiActive(bool active) {}

  @override
  Future<void> refreshSurface() async {}

  /// 销毁播放器并释放纹理。
  Future<void> dispose() => _methods.invokeMethod<void>('dispose');

  // ── 原生播放器 UI（全屏子窗口）────────────────────────────

  /// 原生 UI 命令流（原生 → Dart；同 [eventStream] 的单例广播模式）。
  static Stream<Map<Object?, Object?>>? _nativeUiStream;

  static Stream<Map<Object?, Object?>> get nativeUiCommandStream {
    final existing = _nativeUiStream;
    if (existing != null) return existing;
    final stream = _nativeUiEvents
        .receiveBroadcastStream()
        .map((e) => (e as Map<Object?, Object?>))
        .asBroadcastStream();
    _nativeUiStream = stream;
    return stream;
  }

  /// 打开全屏原生播放器子窗口（幂等；静态方法，经 MpvSessionPlatform 分发）。
  static Future<void> openNativeUi() =>
      _methods.invokeMethod<void>('openNativeUi');

  /// 关闭原生播放器子窗口（幂等）。
  static Future<void> closeNativeUi() =>
      _methods.invokeMethod<void>('closeNativeUi');

  /// 临时隐藏原生子窗口（**不销毁** session / surface 绑定，603）。
  ///
  /// 用于需要在 Flutter 层显示界面的场景（资源搜索页 / 离房确认框）：
  /// 原生子窗口 z-order 在 Flutter 页面之上，不隐藏会盖住它们。
  /// 与 [closeNativeUi] 的区别：只 hide，[resumeNativeUi] 恢复时零白屏。
  static Future<void> suspendNativeUi() =>
      _methods.invokeMethod<void>('suspendNativeUi');

  /// 恢复被 [suspendNativeUi] 隐藏的原生子窗口（幂等）。
  static Future<void> resumeNativeUi() =>
      _methods.invokeMethod<void>('resumeNativeUi');

  /// Dart → 原生：推送权威状态 JSON 快照。
  static Future<void> pushNativeState(String stateJson) =>
      _methods.invokeMethod<void>('pushNativeState', {'state': stateJson});
}

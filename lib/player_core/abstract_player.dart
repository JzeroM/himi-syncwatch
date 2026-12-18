import 'dart:typed_data' show Uint8List;
import 'dart:ui' show Size;


import 'package:flutter/foundation.dart' show ValueListenable;

import 'player_data_models.dart';
import 'player_enums.dart';

const int networkMediaLoadMaxAttempts = 5;

abstract interface class PlayerAsyncDisposable {
  Future<void> disposeAsync();
}

/// 底层播放器是否已释放（644）。
///
/// 调用方在异步间隙后操作播放器前应先判断——原生访问违例
/// （Windows `0xc0000005`）是 SEH 异常，Dart 的 `try/catch` 抓不到，
/// 进程会直接终止。
abstract interface class PlayerDisposableState {
  bool get isDisposed;
}

abstract interface class PlayerAsyncSeek {
  Future<void> seekAndWait({required int position});
}

abstract interface class PlayerBufferingAware {
  ValueListenable<bool> get buffering;
}

abstract interface class MediaStatusPlayer {
  PlayerMediaStatus get mediaStatus;
}

abstract interface class PlayerAsyncExternalSubtitle {
  Future<void> setExternalSubtitleAsync(String path);
}

abstract interface class PlayerAsyncSetMedia {
  Future<void> setMediaAsync(String path, PlayerMediaType type);
}

abstract interface class PlayerMediaLoadAware {
  bool get isMediaReady;
  bool get hasReceivedRealPosition;
  bool get hasMediaLoadFailed;
  String? get mediaLoadError;

  Future<bool> waitUntilMediaReady({required Duration timeout});
  Future<bool> retryCurrentMediaLoad();
}

enum PlayerGifExportQuality { normal, high }

class PlayerGifExportRequest {
  const PlayerGifExportRequest({
    required this.inputUri,
    required this.outputPath,
    required this.start,
    required this.end,
    required this.framesPerSecond,
    required this.outputWidth,
    required this.outputHeight,
    this.quality = PlayerGifExportQuality.normal,
    this.httpHeaders = const <String, String>{},
  });

  final String inputUri;
  final String outputPath;
  final Duration start;
  final Duration end;
  final int framesPerSecond;
  final int outputWidth;
  final int outputHeight;
  final PlayerGifExportQuality quality;
  final Map<String, String> httpHeaders;
}

class PlayerGifExportResult {
  const PlayerGifExportResult({
    required this.outputPath,
    required this.width,
    required this.height,
    required this.frameCount,
    required this.fileSize,
  });

  final String outputPath;
  final int width;
  final int height;
  final int frameCount;
  final int fileSize;
}

abstract interface class PlayerGifExportCapable {
  bool get supportsGifExport;
  Future<PlayerGifExportResult> exportGif(PlayerGifExportRequest request);
}

/// 引擎无关事件源。HIMI 播放页依赖这三条流。
abstract interface class PlayerEventSource {
  Stream<({PlayerPlaybackState oldValue, PlayerPlaybackState newValue})>
      get onStateChanged;
  Stream<({PlayerMediaStatus oldValue, PlayerMediaStatus newValue})>
      get onMediaStatus;
  Stream<PlayerMediaEvent> get onEvent;
}

abstract interface class NativeHandlePlayer {
  int get nativeHandle;
}

abstract interface class TextureSizePlayer {
  Future<Size?> get textureSize;
}

abstract interface class HttpHeadersPlayer {
  void setHttpHeaders(Map<String, String> headers);
}

abstract interface class ColorSpacePlayer {
  void setColorSpace(PlayerColorSpace colorSpace);
}

abstract interface class AudioBackendsPlayer {
  set audioBackends(List<String> backends);
}

abstract interface class RenderVideoPlayer {
  void renderVideo();
}

abstract interface class ErikaViewPlayer {
  Object get erikaPlayer;
}

/// 调试快照能力（766）：输出引擎内部的详细媒体/管线状态 map。
///
/// NipaMdkAdapter / NipaErikaAdapter 均已实现同名方法——提为接口后
/// player_screen / DebugMetricsCollector 可按能力探测取数（Erika 的
/// 调试面板数据源即 `getDetailedMediaInfoAsync()`）。
abstract interface class DetailedMediaInfoPlayer {
  Map<String, dynamic> getDetailedMediaInfo();
  Future<Map<String, dynamic>> getDetailedMediaInfoAsync();
}

/// 系统媒体集成能力（766 阶段 3，Erika 专属）：锁屏/控制中心 Now Playing。
///
/// 引擎自带 Remote Command Center 接管播放/暂停/进度；本接口补两件事：
/// 元数据（片名/剧名/季集/封面）与上一集/下一集按钮可用性（按钮事件经
/// `PlayerMediaEvent(category: 'erika.systemMediaNavigation')` 回传）。
abstract interface class ErikaSystemMediaCapable {
  Future<void> setNowPlaying({
    required String title,
    String? artist,
    String? album,
    Uint8List? artwork,
  });

  Future<void> setSystemMediaNavigation({
    required bool previousEnabled,
    required bool nextEnabled,
  });
}

/// 超分能力（766 阶段 4）：设置档位 → 引擎，状态回读（含 inactive 原因）。
abstract interface class UpscalerCapable {
  Future<void> setUpscaler(PlayerUpscalerMode mode);
  Future<PlayerUpscalerStatus> getUpscalerStatus();
}

abstract interface class ErikaDanmakuCapable {
  Future<void> loadDanmakuJsonString(String json);
  Future<void> setDanmakuEnabled(bool enabled);
  Future<void> setDanmakuConfigHimi({
    double? fontSize,
    double? opacity,
    double? scrollDurationSeconds,
    double? displayArea,
    int? maxLinesPerMode,
    int? maxQuantity,
    bool? blockTop,
    bool? blockBottom,
    bool? blockScroll,
    List<String>? blockWords,
  });
}

abstract class AbstractPlayer {
  /// 694：静止渲染/解码线程（三段式释放第一段：静止 → 卸视图 → 删除）。
  /// 默认 no-op；MDK 覆写为 stop + waitFor(stopped)。释放前先静止，后续
  /// 的视图销毁与 native delete 就都不再与活跃渲染相撞（UAF 闪退根因）。
  Future<void> quiesce() async {}

  double get volume;
  set volume(double value);

  double get playbackRate;
  set playbackRate(double value);

  PlayerPlaybackState get state;
  set state(PlayerPlaybackState value);

  ValueListenable<int?> get textureId;

  String get media;
  set media(String value);

  PlayerMediaInfo get mediaInfo;

  List<int> get activeSubtitleTracks;
  set activeSubtitleTracks(List<int> value);

  List<int> get activeAudioTracks;
  set activeAudioTracks(List<int> value);

  int get position;
  int get bufferedPosition;

  void setBufferRange({int minMs = -1, int maxMs = -1, bool drop = false});

  bool get supportsExternalSubtitles;

  Future<int?> updateTexture({int? width, int? height, bool? tunnel});

  void setMedia(String path, PlayerMediaType type);

  Future<void> prepare({int startMs = 0});

  void seek({required int position});

  void dispose();

  Future<PlayerFrame?> snapshot({int width = 0, int height = 0});

  void setDecoders(PlayerMediaType type, List<String> decoders);
  List<String> getDecoders(PlayerMediaType type);
  String? getProperty(String key);
  void setProperty(String key, String value);

  void setUserAgent(String ua) {}
  Future<void> setVideoSurfaceSize({int? width, int? height}) async {}
  Future<void> setChapter(int index) async {}

  Future<void> playDirectly();
  Future<void> pauseDirectly();
  void setPlaybackRate(double rate);
  void stepForward();
  void stepBackward();
}

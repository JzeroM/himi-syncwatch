import 'package:erika_flutter/erika_flutter.dart' show ErikaPlayer;
import 'package:flutter/foundation.dart';
import 'dart:typed_data' show Uint8List;
import 'dart:ui' show Size;

import 'package:himi_syncwatch/player_core/player_data_models.dart'
    show PlayerUpscalerMode, PlayerUpscalerStatus;

/// 播放器引擎标识。
///
/// 平台分布（见 player_engine.dart 的引擎收敛表）：
/// - mdk：Android TV 备选内核
/// - erika：iOS 默认 + Android TV 备选（Rust 内核，原生位图字幕/PGS）
/// - mpv：Android 手机 / 鸿蒙 / Windows（原生 Surface + 原生播放器 UI / Qt 窗）
enum PlayerEngine {
  mdk('mdk', 'MDK'),
  erika('erika', 'Erika'),
  mpv('mpv', 'MPV');

  const PlayerEngine(this.id, this.label);

  final String id;
  final String label;

  /// 播放器顶栏胶囊用的短名。
  String get shortLabel => switch (this) {
        PlayerEngine.mdk => 'MDK',
        PlayerEngine.erika => 'Erika',
        PlayerEngine.mpv => 'MPV',
      };

  static PlayerEngine fromId(String? id) => PlayerEngine.values
      .firstWhere((e) => e.id == id, orElse: () => PlayerEngine.mdk);
}

/// 播放状态（引擎无关）。
enum AdapterPlaybackState { playing, paused, stopped }

/// 媒体状态标志位（引擎无关，位标志语义与 mdk.MediaStatus 对齐）。
class AdapterMediaStatus {
  const AdapterMediaStatus(this.rawValue);

  static const unloaded = AdapterMediaStatus(0x01);
  static const loading = AdapterMediaStatus(0x02);
  static const loaded = AdapterMediaStatus(0x04);
  static const prepared = AdapterMediaStatus(0x08);
  static const stalled = AdapterMediaStatus(0x10);
  static const buffering = AdapterMediaStatus(0x20);
  static const buffered = AdapterMediaStatus(0x40);
  static const end = AdapterMediaStatus(0x80);
  static const seeking = AdapterMediaStatus(0x100);
  static const invalid = AdapterMediaStatus(0x200);

  final int rawValue;

  bool test(AdapterMediaStatus s) => (rawValue & s.rawValue) != 0;

  AdapterMediaStatus operator |(AdapterMediaStatus other) =>
      AdapterMediaStatus(rawValue | other.rawValue);

  @override
  String toString() => 'AdapterMediaStatus(0x${rawValue.toRadixString(16)})';
}

/// 色彩空间（引擎无关）。
enum AdapterColorSpace { unknown, bt709, bt2100PQ, bt2100hlg }

/// 媒体类型（引擎无关，仅用到 audio / subtitle）。
enum AdapterMediaType { audio, subtitle }

/// 媒体事件（引擎无关）。
class AdapterMediaEvent {
  const AdapterMediaEvent(this.error, this.category, this.detail);

  /// 进度值 [0, 100]（category == 'reader.buffering' 时有效）。
  final int error;
  final String category;
  final String detail;
}

/// 音轨流信息（简化，覆盖 player_screen 使用的字段）。
class AdapterAudioStream {
  const AdapterAudioStream({
    required this.codec,
    this.bitRate = 0,
    this.channels = 0,
    this.sampleRate = 0,
  });

  /// 编码名（小写，如 'aac' / 'truehd'）。
  final String codec;
  final int bitRate;
  final int channels;
  final int sampleRate;
}

/// 视频流信息（简化，覆盖 player_screen 使用的字段）。
class AdapterVideoStream {
  const AdapterVideoStream({
    required this.codec,
    required this.width,
    required this.height,
    this.par = 1.0,
    this.rotation = 0,
    this.colorSpace = AdapterColorSpace.unknown,
    this.doviProfile = 0,
    this.formatName = '',
    this.bitRate = 0,
  });

  /// 编码名（小写，如 'hevc' / 'av1'）。
  final String codec;
  final int width;
  final int height;
  final double par;
  final int rotation;
  final AdapterColorSpace colorSpace;
  final int doviProfile;
  final String formatName;
  final int bitRate;
}

/// 媒体信息（简化，覆盖 player_screen 使用的字段）。
class AdapterMediaInfo {
  const AdapterMediaInfo({
    this.duration = 0,
    this.format,
    this.audio = const [],
    this.video = const [],
    this.subtitleCount = 0,
  });

  /// 时长（ms）。
  final int duration;
  final String? format;
  final List<AdapterAudioStream> audio;
  final List<AdapterVideoStream> video;
  final int subtitleCount;

  static const empty = AdapterMediaInfo();
}

/// 原生 teardown 可等待的引擎能力（用于引擎热切换时**先等旧引擎释放**，
/// 避免新引擎在旧引擎释放窗口内创建 → 音频输出争用/状态回调劣化）。
///
/// fvp(mdk) 的 `dispose()` 是 `void async`（无 Future），不实现本接口。
abstract interface class AsyncDisposablePlayer {
  Future<void> disposeAsync();
}

/// 694：可静止接口——三段式释放（静止 → 卸视图 → 删除）的第一段。
/// 释放旧引擎前先静止渲染/解码线程，视图销毁与 native delete 就都不再与
/// 活跃渲染相撞（UAF 闪退根因）。
abstract interface class PlayerQuiesceable {
  Future<void> quiesce();
}

/// 播放器抽象接口：统一 mdk / erika 的播放控制、属性、轨道、渲染、事件面。
///
/// 设计原则：
/// - 刻度统一：position/duration/buffered 用 ms；volume 用 0.0–1.0；
///   playbackRate 用倍率（1.0 = 原速）。
/// - 事件模型：onStateChanged / onMediaStatus 为广播 Stream；
///   position 轮询由调用方负责（fvp 无 position stream，
///   统一走轮询避免全帧率事件洪水）。
/// - 渲染通道：textureId 驱动 Flutter Texture；nativeHandle 供
///   SurfaceView platform view 挂载。

/// 可选能力：暴露 Erika 原生播放器（给 ErikaVideoView）。
abstract interface class ErikaPlayerProvider {
  ErikaPlayer? get erikaPlayer;
}

/// 可选能力：等待媒体就绪（MPV 延迟 native surface 场景）。
abstract interface class MediaLoadWaitPlayer {
  Future<bool> waitUntilMediaReady({required Duration timeout});
}

/// 可选能力：Erika 原生弹幕。
abstract interface class ErikaDanmakuPlayer {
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

/// 可选能力：Erika 系统媒体集成（锁屏/控制中心 Now Playing + 遥控上/下集）。
///
/// 播放/暂停/进度由引擎的 Remote Command Center 直达；上一集/下一集按钮
/// 事件经 [PlayerAdapter.onEvent] 的 `erika.systemMediaNavigation` 类别回传。
abstract interface class ErikaSystemMediaPlayer {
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

/// 可选能力：Erika 超分（766 阶段 4，画质增强在 iOS 的落点）。
abstract interface class ErikaUpscalerPlayer {
  Future<void> setUpscaler(PlayerUpscalerMode mode);
  Future<PlayerUpscalerStatus> getUpscalerStatus();
}

abstract class PlayerAdapter {
  // ── 播放控制 ──────────────────────────────────────────────

  AdapterPlaybackState get state;
  set state(AdapterPlaybackState value);

  Future<void> seek({required int positionMs});

  // ── 媒体加载 ──────────────────────────────────────────────

  set media(String uri);

  /// 加载并准备媒体。
  ///
  /// [startMs] 初始播放位置（ms）；引擎支持原生定位的（mdk prepare
  /// position）直接用，其余 open 后 seek。切引擎恢复进度走此参数——
  /// 事后 seek 在流刚 open 时易因可 seek 性未就绪被丢弃（进度归 0）。
  Future<void> prepare({int startMs = 0});

  // ── 属性（高频）────────────────────────────────────────────

  /// 当前播放位置（ms）。
  int get position;

  /// 699：引擎 eof 活跃位（`eof-reached` 当前是否成立）。
  ///
  /// 【用途】播放页 EOF 防抖后复核——seek 瞬态假 eof 会翻回 false，
  /// 真中断/播完保持 true。**不支持该查询的引擎返回 true**（由位置
  /// 推进判据兜底），语义保守不漏报。
  bool get eofActive => true;

  /// 媒体时长（ms）；未加载完成时为 0。
  int get duration;

  /// 媒体流信息（简化）；未加载完成时为 [AdapterMediaInfo.empty]。
  AdapterMediaInfo get mediaInfo;

  /// 音量（0.0–1.0 统一刻度）。
  double get volume;
  set volume(double value);

  /// 播放倍速。
  double get playbackRate;
  set playbackRate(double value);

  AdapterMediaStatus get mediaStatus;

  /// 已缓冲时长（ms，播放头前方）。
  int buffered();

  /// Flutter 纹理 id（texture 档渲染驱动源）。
  ValueListenable<int?> get textureId;

  /// 原生播放器句柄（SurfaceView platform view 挂载用）。
  int get nativeHandle;

  // ── 渲染 ──────────────────────────────────────────────────

  Future<int> updateTexture({int? width, int? height, bool? tunnel});
  Future<Size?> get textureSize;
  void setColorSpace(AdapterColorSpace cs);

  /// 强制渲染一帧（mdk 渲染驱动补偿；其他引擎空实现）。
  void renderVideo();

  // ── 轨道 ──────────────────────────────────────────────────

  List<int> get activeAudioTracks;
  set activeAudioTracks(List<int> tracks);

  List<int> get activeSubtitleTracks;
  set activeSubtitleTracks(List<int> tracks);

  // ── 事件 ──────────────────────────────────────────────────

  Stream<({AdapterPlaybackState oldValue, AdapterPlaybackState newValue})>
      get onStateChanged;
  Stream<({AdapterMediaStatus oldValue, AdapterMediaStatus newValue})>
      get onMediaStatus;
  Stream<AdapterMediaEvent> get onEvent;

  // ── 属性通道（设置 / 诊断）────────────────────────────────

  void setProperty(String name, String value);
  String? getProperty(String name);

  /// 设置 HTTP 鉴权头（播放源请求）。
  ///
  /// mdk：写 `avio.headers` 属性；Erika：`open(httpHeaders:)`。
  void setHttpHeaders(Map<String, String> headers);

  List<String> get videoDecoders;
  set videoDecoders(List<String> decoders);
  List<String> get audioDecoders;
  set audioDecoders(List<String> decoders);
  set audioBackends(List<String> backends);

  void setBufferRange({int min = -1, int max = -1, bool drop = false});

  // ── 字幕 / 截图 ───────────────────────────────────────────

  Future<void> setMedia(String uri, {required AdapterMediaType type});
  Future<Uint8List?> snapshot({int? width, int? height});

  // ── 生命周期 ──────────────────────────────────────────────

  /// 适配器是否已释放（644）。
  ///
  /// 【真机崩溃背景】调用方在异步间隙（await）之后仍可能操作适配器，
  /// 此时底层原生资源（libmpv ctx / mdk handle / D3D 纹理）已被释放。
  /// 再调用会触发**原生访问违例**（`0xc0000005`）——这是 Windows SEH
  /// 异常，Dart 的 `try/catch` **无法捕获**，进程直接终止。
  ///
  /// 实测崩溃链（1.5.63，日志最后一行「内容路由重建引擎」之后立刻崩）：
  /// `_recreateEngineForLoad` → `_player.state = stopped`
  /// → media_kit 适配器 `state` setter → `_player.stop()`
  /// → mpv ctx 已释放 → 0xc0000005。
  ///
  /// 故所有适配器必须实现本 getter，调用方在跨 await 操作前应先判断。
  bool get isDisposed;

  void dispose();
}

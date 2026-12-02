import 'dart:async' show unawaited;
import 'dart:io' show Platform;
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:fvp/mdk.dart' as mdk;

import 'player_adapter.dart';
import 'subtitle_font_loader.dart';

/// mdk（fvp）播放器适配器：包装 mdk.Player，实现 [PlayerAdapter] 接口。
///
/// 纯委托层，不引入任何业务逻辑。所有 mdk 特有类型（PlaybackState /
/// MediaStatus / ColorSpace / SeekFlag / MediaType / MediaEvent）在
/// 此层完成与 Adapter 抽象类型的双向映射。
class MdkPlayerAdapter implements PlayerAdapter, AsyncDisposablePlayer {
  MdkPlayerAdapter() : _player = mdk.Player() {
    _configureSubtitleFonts();
  }

  final mdk.Player _player;

  void _configureSubtitleFonts() {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    unawaited(() async {
      final info = await ensureSubtitleFontFromAsset(
        assetPath: 'assets/subfont.ttf',
      );
      if (_disposed || info == null) return;
      final dir = info['directory'];
      final file = info['filePath'];
      if (dir == null || file == null) return;
      try {
        _player.setProperty('subtitle.font', 'Droid Sans Fallback');
        _player.setProperty('subtitle.fonts.dir', dir);
        _player.setProperty('subtitle.fonts.file', file);
        mdk.setGlobalOption('subtitle.font', 'Droid Sans Fallback');
        mdk.setGlobalOption('subtitle.fonts.dir', dir);
        mdk.setGlobalOption('subtitle.fonts.file', file);
      } catch (_) {}
    }());
  }

  bool _disposed = false;

  /// 并发调用 [disposeAsync] 时共享同一个释放 Future，后到者等待前一个完成。
  Future<void>? _disposeFuture;

  /// 进行中的原生异步操作（prepare / updateTexture 等）。
  ///
  /// dispose 必须先等这些操作落定再 delete native player：加载中返回页面
  /// 时 prepare 仍在原生线程运行，直接释放会造成 use-after-free 闪退。
  final Set<Future<void>> _pendingNativeOps = <Future<void>>{};

  Future<T> _trackNative<T>(Future<T> op) {
    final done = op.then<void>((_) {}, onError: (_) {});
    _pendingNativeOps.add(done);
    unawaited(done.whenComplete(() => _pendingNativeOps.remove(done)));
    return op;
  }

  /// seek flags（v1.1.222）：keyFrame（快速关键帧定位）+ inCache（命中
  /// demux 缓存区间免重下，对齐 fvp 默认缓存行为）。仅 keyFrame 时
  /// TV 盒子 surfaceView 关键帧 seek 窗口长，期间原生 position 可能
  /// 报 0/负值 → 上层进度条跳回开头（配合 player_screen 的
  /// `_isSeekingPlayback` 守卫双保险）。
  static final mdk.SeekFlag seekFlags =
      mdk.SeekFlag(mdk.SeekFlag.keyFrame | mdk.SeekFlag.inCache);

  /// lowLatency=1 等效 avformat 属性（起播加速，纯常量可单测）。
  ///
  /// 对齐 fvp `registerWith('lowLatency': 1)` 在
  /// `MdkVideoPlayerPlatform.create()` 内的应用：
  /// - `avformat.fflags +fastseek`：加速 seek；**不再叠加 `+nobuffer`**
  ///   （v1.2.4）：`+nobuffer` 会丢弃首个关键帧包，导致起播瞬间画面/声音
  ///   短暂卡顿（全平台 MDK 复现），去掉后起播即顺，代价是起播延迟极小回升
  /// - `avformat.analyzeduration 100000`（100ms，原 500ms）
  /// - `avformat.fpsprobesize 0`（跳过 fps 探测）
  ///
  /// 注意：himi 绕过 video_player 插件层直用 mdk.Player FFI，故
  /// registerWith 的 lowLatency 选项无效，须在此层显式写入。
  /// 缓冲垫（`setBufferRange`）与段缓存不在此处：自 v1.2.29 起改由用户
  /// 设置 `mdkBufferMinMs` / `mdkBufferMaxMs` / `mdkDemuxCacheRanges`
  /// 控制（见 player_screen._initPlayerProperties）。
  static const lowLatencyProperties = <String, String>{
    'avformat.fflags': '+fastseek',
    'avformat.analyzeduration': '100000',
    'avformat.fpsprobesize': '0',
  };

  /// 段缓存属性键（`demux.buffer.ranges`，v1.2.29 起由设置 mdkDemuxCacheRanges
  /// 控制，`0` = 关闭；`demux.buffer.protocols` 默认已含 http,https 无需设）。
  static const demuxBufferRangesKey = 'demux.buffer.ranges';

  /// 段缓存区间数的属性值（纯函数，便于单测；`0` = 关闭）。
  static String demuxBufferRangesValue(int ranges) => ranges.toString();

  /// 诊断面板 / SurfaceView 直接访问底层 mdk.Player（仅 mdk 档）。
  mdk.Player get raw => _player;

  // ── 播放控制 ──────────────────────────────────────────────

  @override
  AdapterPlaybackState get state =>
      _disposed ? AdapterPlaybackState.stopped : _mapState(_player.state);

  @override
  set state(AdapterPlaybackState value) {
    if (_disposed) return;
    _player.state = _unmapState(value);
  }

  @override
  Future<void> seek({required int positionMs}) async {
    if (_disposed) return;
    await _trackNative(_player.seek(position: positionMs, flags: seekFlags));
  }

  // ── 媒体加载 ──────────────────────────────────────────────

  @override
  set media(String uri) {
    if (_disposed) return;
    _player.media = uri;
  }

  @override
  Future<void> prepare({int startMs = 0}) {
    if (_disposed) return Future.value();
    return _trackNative(_player.prepare(position: startMs));
  }

  // ── 属性 ──────────────────────────────────────────────────

  @override
  int get position => _disposed ? 0 : _player.position;

  /// 699：引擎 eof 活跃位（mdk 不暴露 eof-reached → 恒 true，
  /// 由上层位置判据兜底；mdk 的 end 判定走 [PlayerScreen.shouldHandleEngineEnd]）。
  @override
  bool get eofActive => true;

  @override
  int get duration => _disposed ? 0 : _player.mediaInfo.duration;

  @override
  AdapterMediaInfo get mediaInfo {
    if (_disposed) return AdapterMediaInfo.empty;
    final mi = _player.mediaInfo;
    return AdapterMediaInfo(
      duration: mi.duration,
      format: mi.format,
      audio: (mi.audio ?? const [])
          .map((a) => AdapterAudioStream(
                codec: a.codec.codec,
                bitRate: a.codec.bitRate,
                channels: a.codec.channels,
                sampleRate: a.codec.sampleRate,
              ))
          .toList(),
      video: (mi.video ?? const [])
          .map((v) => AdapterVideoStream(
                codec: v.codec.codec,
                width: v.codec.width,
                height: v.codec.height,
                par: v.codec.par,
                rotation: v.rotation,
                colorSpace: _mapColorSpace(v.codec.colorSpace),
                doviProfile: v.codec.doviProfile,
                formatName: v.codec.formatName ?? '',
                bitRate: v.codec.bitRate,
              ))
          .toList(),
      subtitleCount: mi.subtitle?.length ?? 0,
    );
  }

  @override
  double get volume => _disposed ? 0 : _player.volume;

  @override
  set volume(double value) {
    if (_disposed) return;
    _player.volume = value;
  }

  @override
  double get playbackRate => _disposed ? 1.0 : _player.playbackRate;

  @override
  set playbackRate(double value) {
    if (_disposed) return;
    _player.playbackRate = value;
  }

  @override
  AdapterMediaStatus get mediaStatus => _disposed
      ? AdapterMediaStatus.invalid
      : mapMediaStatus(_player.mediaStatus);

  @override
  int buffered() => _disposed ? 0 : _player.buffered();

  @override
  ValueListenable<int?> get textureId => _player.textureId;

  @override
  int get nativeHandle => _player.nativeHandle;

  // ── 渲染 ──────────────────────────────────────────────────

  @override
  Future<int> updateTexture({int? width, int? height, bool? tunnel}) {
    if (_disposed) return Future.value(-1);
    return _trackNative(
        _player.updateTexture(width: width, height: height, tunnel: tunnel));
  }

  @override
  Future<Size?> get textureSize =>
      _disposed ? Future.value() : _trackNative(_player.textureSize);

  @override
  void setColorSpace(AdapterColorSpace cs) {
    if (_disposed) return;
    _player.setColorSpace(_unmapColorSpace(cs));
  }

  @override
  void renderVideo() {
    if (_disposed) return;
    _player.renderVideo();
  }

  // ── 轨道 ──────────────────────────────────────────────────

  @override
  List<int> get activeAudioTracks =>
      _disposed ? const [] : _player.activeAudioTracks;

  @override
  set activeAudioTracks(List<int> tracks) {
    if (_disposed) return;
    _player.activeAudioTracks = tracks;
  }

  @override
  List<int> get activeSubtitleTracks =>
      _disposed ? const [] : _player.activeSubtitleTracks;

  @override
  set activeSubtitleTracks(List<int> tracks) {
    if (_disposed) return;
    _player.activeSubtitleTracks = tracks;
  }

  // ── 事件 ──────────────────────────────────────────────────

  @override
  Stream<({AdapterPlaybackState oldValue, AdapterPlaybackState newValue})>
      get onStateChanged => _player.onStateChanged.map((e) =>
          (oldValue: _mapState(e.oldValue), newValue: _mapState(e.newValue)));

  @override
  Stream<({AdapterMediaStatus oldValue, AdapterMediaStatus newValue})>
      get onMediaStatus => _player.onMediaStatus.map((e) => (
            oldValue: mapMediaStatus(e.oldValue),
            newValue: mapMediaStatus(e.newValue),
          ));

  @override
  Stream<AdapterMediaEvent> get onEvent => _player.onEvent
      .map((e) => AdapterMediaEvent(e.error, e.category, e.detail));

  // ── 属性通道 ──────────────────────────────────────────────

  @override
  Future<void> mpvCommand(List<String> args) async {
    // 700：MDK 引擎无 mpv 命令通道（ASR 听译显示等）；no-op 降级。
  }

  @override
  void setProperty(String name, String value) {
    // fvp 的 setProperty 是裸 FFI，无 _pp/disposed 检查；dispose 后
    // _player 字段仍指向已 mdkPlayerAPI_delete 的原生对象 → use-after-free。
    // Windows 引擎重建窗口（字幕滑杆回调）曾因此闪退，这里加守卫。
    if (_disposed) return;
    _player.setProperty(name, value);
  }

  @override
  String? getProperty(String name) {
    if (_disposed) return null;
    return _player.getProperty(name);
  }

  @override
  void setHttpHeaders(Map<String, String> headers) {
    if (_disposed || headers.isEmpty) return;
    _player.setProperty(
      'avio.headers',
      headers.entries.map((e) => '${e.key}: ${e.value}').join(','),
    );
  }

  @override
  List<String> get videoDecoders =>
      _disposed ? const [] : _player.videoDecoders;

  @override
  set videoDecoders(List<String> decoders) {
    if (_disposed) return;
    _player.videoDecoders = decoders;
  }

  @override
  List<String> get audioDecoders =>
      _disposed ? const [] : _player.audioDecoders;

  @override
  set audioDecoders(List<String> decoders) {
    if (_disposed) return;
    _player.audioDecoders = decoders;
  }

  @override
  set audioBackends(List<String> backends) {
    if (_disposed) return;
    _player.audioBackends = backends;
  }

  @override
  void setBufferRange({int min = -1, int max = -1, bool drop = false}) {
    if (_disposed) return;
    _player.setBufferRange(min: min, max: max, drop: drop);
  }

  // ── 字幕 / 截图 ───────────────────────────────────────────

  @override
  Future<void> setMedia(String uri, {required AdapterMediaType type}) async {
    if (_disposed) return;
    _player.setMedia(uri, _unmapMediaType(type));
  }

  @override
  Future<Uint8List?> snapshot({int? width, int? height}) {
    if (_disposed) return Future.value();
    return _trackNative(_player.snapshot(width: width, height: height));
  }

  // ── 生命周期 ──────────────────────────────────────────────

  @override
  @override
  bool get isDisposed => _disposed;

  void dispose() => unawaited(disposeAsync());

  /// 确定性释放（v1.1.222）：fvp 的 `dispose()` 是 `void async`
  /// （fire-and-forget：releaseTexture → unregister → mdkPlayerAPI_delete），
  /// 外部无法 await 其原生 teardown 落定。引擎重建（MDK→Erika/MPV）
  /// 时若旧 MDK 的原生释放（D3D/GL/AudioTrack）与新引擎初始化重叠 →
  /// 原生竞争闪退。
  ///
  /// 顺序：先确定性 await 释放 Flutter 纹理（幂等，fvp dispose 内部同
  /// 一步骤提前做掉）→ 触发原生 delete → settle 等待其完成。
  @override
  Future<void> disposeAsync() {
    final existing = _disposeFuture;
    if (existing != null) return existing;
    final future = _disposeImpl();
    _disposeFuture = future;
    return future;
  }

  Future<void> _disposeImpl() async {
    // 先置销毁位：此后所有 setter 直接忽略，避免 prepare 晚到后继续写
    // 已释放的原生对象（加载中返回播放页闪退根因之一）。
    _disposed = true;
    // 主动 stop 让可能卡在网络/解码的 prepare 尽快收尾。
    try {
      _player.state = mdk.PlaybackState.stopped;
    } catch (_) {}
    // 等进行中的 prepare/updateTexture 落定（有界，防永久卡住返回）。
    if (_pendingNativeOps.isNotEmpty) {
      try {
        await Future.wait(List<Future<void>>.of(_pendingNativeOps))
            .timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    try {
      await _player
          .updateTexture(width: -1)
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      _player.dispose();
    } catch (_) {}
    // mdkPlayerAPI_delete 无 Future 可等：settle 等待原生资源
    // （纹理/AudioTrack/渲染线程）落定后再允许新引擎创建。
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }

  // ── 映射 ──────────────────────────────────────────────────

  static AdapterColorSpace _mapColorSpace(mdk.ColorSpace cs) {
    switch (cs) {
      case mdk.ColorSpace.bt709:
        return AdapterColorSpace.bt709;
      case mdk.ColorSpace.bt2100PQ:
        return AdapterColorSpace.bt2100PQ;
      case mdk.ColorSpace.bt2100hlg:
        return AdapterColorSpace.bt2100hlg;
      default:
        return AdapterColorSpace.unknown;
    }
  }

  /// mdk.MediaStatus → AdapterMediaStatus 位翻译。
  ///
  /// **不可透传 rawValue**：mdk 原生位布局与 AdapterMediaStatus 的顺序位
  /// 不同——mdk `prepared=0x100`、`end=0x40`、`seeking=0x80`，而
  /// AdapterMediaStatus 为 `prepared=0x08`、`buffered=0x40`、`end=0x80`、
  /// `seeking=0x100`。直接透传会让 mdk 的 `end(0x40)` 被读成 `buffered`、
  /// `seeking(0x80)` 被读成 `end`，导致 mdk 永不上报播完（不自动下一集），
  /// 且 buffering/stalled/buffered 卡顿位全部错位。故逐位翻译。
  @visibleForTesting
  static AdapterMediaStatus mapMediaStatus(mdk.MediaStatus s) {
    var v = 0;
    if (s.test(mdk.MediaStatus.unloaded)) {
      v |= AdapterMediaStatus.unloaded.rawValue;
    }
    if (s.test(mdk.MediaStatus.loading)) {
      v |= AdapterMediaStatus.loading.rawValue;
    }
    if (s.test(mdk.MediaStatus.loaded)) {
      v |= AdapterMediaStatus.loaded.rawValue;
    }
    if (s.test(mdk.MediaStatus.prepared)) {
      v |= AdapterMediaStatus.prepared.rawValue;
    }
    if (s.test(mdk.MediaStatus.stalled)) {
      v |= AdapterMediaStatus.stalled.rawValue;
    }
    if (s.test(mdk.MediaStatus.buffering)) {
      v |= AdapterMediaStatus.buffering.rawValue;
    }
    if (s.test(mdk.MediaStatus.buffered)) {
      v |= AdapterMediaStatus.buffered.rawValue;
    }
    if (s.test(mdk.MediaStatus.end)) {
      v |= AdapterMediaStatus.end.rawValue;
    }
    if (s.test(mdk.MediaStatus.seeking)) {
      v |= AdapterMediaStatus.seeking.rawValue;
    }
    if (s.test(mdk.MediaStatus.invalid)) {
      v |= AdapterMediaStatus.invalid.rawValue;
    }
    return AdapterMediaStatus(v);
  }

  static AdapterPlaybackState _mapState(mdk.PlaybackState s) {
    switch (s) {
      case mdk.PlaybackState.playing:
        return AdapterPlaybackState.playing;
      case mdk.PlaybackState.paused:
        return AdapterPlaybackState.paused;
      default:
        return AdapterPlaybackState.stopped;
    }
  }

  static mdk.PlaybackState _unmapState(AdapterPlaybackState s) {
    switch (s) {
      case AdapterPlaybackState.playing:
        return mdk.PlaybackState.playing;
      case AdapterPlaybackState.paused:
        return mdk.PlaybackState.paused;
      case AdapterPlaybackState.stopped:
        return mdk.PlaybackState.stopped;
    }
  }

  static mdk.ColorSpace _unmapColorSpace(AdapterColorSpace cs) {
    switch (cs) {
      case AdapterColorSpace.bt709:
        return mdk.ColorSpace.bt709;
      case AdapterColorSpace.bt2100PQ:
        return mdk.ColorSpace.bt2100PQ;
      case AdapterColorSpace.bt2100hlg:
        return mdk.ColorSpace.bt2100hlg;
      case AdapterColorSpace.unknown:
        return mdk.ColorSpace.unknown;
    }
  }

  static mdk.MediaType _unmapMediaType(AdapterMediaType t) {
    switch (t) {
      case AdapterMediaType.audio:
        return mdk.MediaType.audio;
      case AdapterMediaType.subtitle:
        return mdk.MediaType.subtitle;
    }
  }
}

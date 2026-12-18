import '../services/emby_user_agent.dart';
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Size;


import 'package:erika_flutter/erika_flutter.dart' show ErikaPlayer;
import 'package:flutter/foundation.dart' show ValueListenable;

import '../services/player/erika_player_adapter.dart';
import '../services/player/player_adapter.dart' as himi;
import 'abstract_player.dart';
import 'himi_player_core_adapter.dart';
import 'player_data_models.dart';
import 'player_enums.dart';

/// 把 NipaPlay 风格的 [AbstractPlayer] 适配成 HIMI 播放页使用的
/// [himi.PlayerAdapter]。HIMI UI 不需要直接依赖 player_core。
class PlayerCoreBridge
    implements
        himi.PlayerAdapter,
        himi.AsyncDisposablePlayer,
        himi.PlayerQuiesceable,
        himi.ErikaPlayerProvider,
        himi.MediaLoadWaitPlayer,
        himi.ErikaDanmakuPlayer,
        himi.ErikaSystemMediaPlayer,
        himi.ErikaUpscalerPlayer {
  PlayerCoreBridge(this.core) {
    // 699：默认 User-Agent（媒体中转网关 UA 白名单拦截，见 kEmbyUserAgent）。
    // mdk（avformat/avio.user_agent，sticky）与 Erika（请求头）各自实现。
    core.setUserAgent(kEmbyUserAgent);
  }

  /// 699：按服务器自定义 UA 覆盖（空 = 回默认）。
  void applyUserAgent(String ua) {
    core.setUserAgent(resolveEmbyUserAgent(ua));
  }

  final AbstractPlayer core;

  /// 694：三段式释放第一段——静止渲染/解码线程（MDK 实做 stop+waitFor）。
  @override
  Future<void> quiesce() => core.quiesce();

  /// 迁移期访问底层 HIMI adapter（Erika 原生 view）。
  himi.PlayerAdapter? get wrappedAdapter => core is HimiPlayerCoreAdapter
      ? (core as HimiPlayerCoreAdapter).delegate
      : null;

  /// 699：引擎 eof 活跃位——转发给底层 HIMI adapter（mpv 有 eof-reached），
  /// 无从查询时恒 true（由上层位置判据兜底，保守不漏报）。
  @override
  bool get eofActive => wrappedAdapter?.eofActive ?? true;

  T? wrappedAs<T extends himi.PlayerAdapter>() {
    final adapter = wrappedAdapter;
    return adapter is T ? adapter : null;
  }

  @override
  himi.AdapterPlaybackState get state => _mapState(core.state);

  @override
  set state(himi.AdapterPlaybackState value) {
    core.state = _unmapState(value);
  }

  @override
  Future<void> seek({required int positionMs}) async {
    final core = this.core;
    if (core is PlayerAsyncSeek) {
      await (core as PlayerAsyncSeek).seekAndWait(position: positionMs);
    } else {
      core.seek(position: positionMs);
    }
  }

  @override
  Future<bool> waitUntilMediaReady({required Duration timeout}) async {
    final core = this.core;
    if (core is PlayerMediaLoadAware) {
      return (core as PlayerMediaLoadAware)
          .waitUntilMediaReady(timeout: timeout);
    }
    return true;
  }

  @override
  set media(String uri) => core.media = uri;

  @override
  Future<void> prepare({int startMs = 0}) async {
    await core.prepare(startMs: startMs);
  }

  @override
  int get position => core.position;

  @override
  int get duration => core.mediaInfo.duration;

  @override
  himi.AdapterMediaInfo get mediaInfo {
    final info = core.mediaInfo;
    return himi.AdapterMediaInfo(
      duration: info.duration,
      audio: (info.audio ?? const <PlayerAudioStreamInfo>[])
          .map((a) => himi.AdapterAudioStream(
                codec: a.codec.name ?? '',
                bitRate: a.codec.bitRate ?? 0,
                channels: a.codec.channels ?? 0,
                sampleRate: a.codec.sampleRate ?? 0,
              ))
          .toList(),
      video: (info.video ?? const <PlayerVideoStreamInfo>[])
          .map((v) => himi.AdapterVideoStream(
                codec: v.codec.name ?? v.codecName ?? '',
                width: v.codec.width,
                height: v.codec.height,
                par: v.par,
                rotation: v.rotation,
                colorSpace: _toHimiColorSpace(v.colorSpace),
                doviProfile: v.doviProfile,
                formatName: v.formatName,
                bitRate: v.bitRate,
              ))
          .toList(),
      subtitleCount: info.subtitle?.length ?? 0,
    );
  }

  @override
  double get volume => core.volume;

  @override
  set volume(double value) => core.volume = value;

  @override
  double get playbackRate => core.playbackRate;

  @override
  set playbackRate(double value) => core.playbackRate = value;

  @override
  himi.AdapterMediaStatus get mediaStatus {
    final status = core is MediaStatusPlayer
        ? (core as MediaStatusPlayer).mediaStatus
        : _deriveStatus();
    return himi.AdapterMediaStatus(status.rawValue);
  }

  @override
  int buffered() => core.bufferedPosition;

  @override
  ValueListenable<int?> get textureId => core.textureId;

  @override
  int get nativeHandle => core is NativeHandlePlayer
      ? (core as NativeHandlePlayer).nativeHandle
      : 0;

  @override
  Future<int> updateTexture({int? width, int? height, bool? tunnel}) async =>
      await core.updateTexture(width: width, height: height, tunnel: tunnel) ??
      -1;

  @override
  Future<Size?> get textureSize async => core is TextureSizePlayer
      ? (core as TextureSizePlayer).textureSize
      : null;

  @override
  void setColorSpace(himi.AdapterColorSpace cs) {
    if (core is ColorSpacePlayer) {
      (core as ColorSpacePlayer).setColorSpace(_mapColorSpace(cs));
    }
  }

  @override
  void renderVideo() {
    if (core is RenderVideoPlayer) {
      (core as RenderVideoPlayer).renderVideo();
    }
  }

  @override
  List<int> get activeAudioTracks => core.activeAudioTracks;

  @override
  set activeAudioTracks(List<int> tracks) => core.activeAudioTracks = tracks;

  @override
  List<int> get activeSubtitleTracks => core.activeSubtitleTracks;

  @override
  set activeSubtitleTracks(List<int> tracks) =>
      core.activeSubtitleTracks = tracks;

  @override
  Stream<
      ({
        himi.AdapterPlaybackState oldValue,
        himi.AdapterPlaybackState newValue
      })> get onStateChanged {
    if (core is! PlayerEventSource) return const Stream.empty();
    return (core as PlayerEventSource).onStateChanged.map((e) => (
          oldValue: _mapState(e.oldValue),
          newValue: _mapState(e.newValue),
        ));
  }

  @override
  Stream<({himi.AdapterMediaStatus oldValue, himi.AdapterMediaStatus newValue})>
      get onMediaStatus {
    if (core is! PlayerEventSource) return const Stream.empty();
    return (core as PlayerEventSource).onMediaStatus.map((e) => (
          oldValue: himi.AdapterMediaStatus(e.oldValue.rawValue),
          newValue: himi.AdapterMediaStatus(e.newValue.rawValue),
        ));
  }

  @override
  Stream<himi.AdapterMediaEvent> get onEvent {
    if (core is! PlayerEventSource) return const Stream.empty();
    return (core as PlayerEventSource).onEvent.map(
          (e) => himi.AdapterMediaEvent(e.error, e.category, e.detail),
        );
  }

  @override
  void setProperty(String name, String value) => core.setProperty(name, value);

  @override
  String? getProperty(String name) => core.getProperty(name);

  @override
  void setHttpHeaders(Map<String, String> headers) {
    if (core is HttpHeadersPlayer) {
      (core as HttpHeadersPlayer).setHttpHeaders(headers);
    }
  }

  @override
  List<String> get videoDecoders => core.getDecoders(PlayerMediaType.video);

  @override
  set videoDecoders(List<String> decoders) =>
      core.setDecoders(PlayerMediaType.video, decoders);

  @override
  List<String> get audioDecoders => core.getDecoders(PlayerMediaType.audio);

  @override
  set audioDecoders(List<String> decoders) =>
      core.setDecoders(PlayerMediaType.audio, decoders);

  @override
  set audioBackends(List<String> backends) {
    if (core is AudioBackendsPlayer) {
      (core as AudioBackendsPlayer).audioBackends = backends;
    }
  }

  @override
  void setBufferRange({int min = -1, int max = -1, bool drop = false}) =>
      core.setBufferRange(minMs: min, maxMs: max, drop: drop);

  @override
  Future<void> setMedia(String uri,
      {required himi.AdapterMediaType type}) async {
    core.setMedia(uri, _unmapMediaType(type));
  }

  @override
  Future<Uint8List?> snapshot({int? width, int? height}) async {
    final frame = await core.snapshot(
      width: width ?? 0,
      height: height ?? 0,
    );
    return frame?.bytes;
  }

  @override
  ErikaPlayer? get erikaPlayer {
    if (core is ErikaViewPlayer) {
      final value = (core as ErikaViewPlayer).erikaPlayer;
      return value is ErikaPlayer ? value : null;
    }
    return wrappedAs<ErikaPlayerAdapter>()?.erikaPlayer;
  }

  @override
  Future<void> loadDanmakuJsonString(String json) async {
    if (core is ErikaDanmakuCapable) {
      await (core as ErikaDanmakuCapable).loadDanmakuJsonString(json);
    }
  }

  @override
  Future<void> setNowPlaying({
    required String title,
    String? artist,
    String? album,
    Uint8List? artwork,
  }) async {
    if (core is ErikaSystemMediaCapable) {
      await (core as ErikaSystemMediaCapable).setNowPlaying(
        title: title,
        artist: artist,
        album: album,
        artwork: artwork,
      );
    }
  }

  @override
  Future<void> setSystemMediaNavigation({
    required bool previousEnabled,
    required bool nextEnabled,
  }) async {
    if (core is ErikaSystemMediaCapable) {
      await (core as ErikaSystemMediaCapable).setSystemMediaNavigation(
        previousEnabled: previousEnabled,
        nextEnabled: nextEnabled,
      );
    }
  }

  @override
  Future<void> setUpscaler(PlayerUpscalerMode mode) async {
    if (core is UpscalerCapable) {
      await (core as UpscalerCapable).setUpscaler(mode);
    }
  }

  @override
  Future<PlayerUpscalerStatus> getUpscalerStatus() {
    if (core is UpscalerCapable) {
      return (core as UpscalerCapable).getUpscalerStatus();
    }
    return Future.value(const PlayerUpscalerStatus.off());
  }

  @override
  Future<void> setDanmakuEnabled(bool enabled) async {
    if (core is ErikaDanmakuCapable) {
      await (core as ErikaDanmakuCapable).setDanmakuEnabled(enabled);
    }
  }

  @override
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
  }) async {
    if (core is ErikaDanmakuCapable) {
      await (core as ErikaDanmakuCapable).setDanmakuConfigHimi(
        fontSize: fontSize,
        opacity: opacity,
        scrollDurationSeconds: scrollDurationSeconds,
        displayArea: displayArea,
        maxLinesPerMode: maxLinesPerMode,
        maxQuantity: maxQuantity,
        blockTop: blockTop,
        blockBottom: blockBottom,
        blockScroll: blockScroll,
        blockWords: blockWords,
      );
    }
  }

  /// 适配器是否已释放（644）：转发给底层 core。
  ///
  /// 底层若实现了 [PlayerDisposableState] 则用其权威值；否则回退到
  /// 本桥自身的 `_disposed` 标记（[dispose] 被调用过即视为已释放）。
  @override
  bool get isDisposed {
    final c = core;
    if (c is PlayerDisposableState) return (c as PlayerDisposableState).isDisposed;
    return _disposed;
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    core.dispose();
  }

  @override
  Future<void> disposeAsync() async {
    if (core is PlayerAsyncDisposable) {
      await (core as PlayerAsyncDisposable).disposeAsync();
    } else {
      core.dispose();
    }
  }

  PlayerMediaStatus _deriveStatus() {
    if (core.state == PlayerPlaybackState.playing) {
      return PlayerMediaStatus.loaded;
    }
    if (core.state == PlayerPlaybackState.paused) {
      return PlayerMediaStatus.prepared;
    }
    return PlayerMediaStatus.unloaded;
  }

  static himi.AdapterPlaybackState _mapState(PlayerPlaybackState s) =>
      switch (s) {
        PlayerPlaybackState.playing => himi.AdapterPlaybackState.playing,
        PlayerPlaybackState.paused => himi.AdapterPlaybackState.paused,
        PlayerPlaybackState.stopped => himi.AdapterPlaybackState.stopped,
      };

  static PlayerPlaybackState _unmapState(himi.AdapterPlaybackState s) =>
      switch (s) {
        himi.AdapterPlaybackState.playing => PlayerPlaybackState.playing,
        himi.AdapterPlaybackState.paused => PlayerPlaybackState.paused,
        himi.AdapterPlaybackState.stopped => PlayerPlaybackState.stopped,
      };

  static PlayerMediaType _unmapMediaType(himi.AdapterMediaType type) =>
      switch (type) {
        himi.AdapterMediaType.audio => PlayerMediaType.audio,
        himi.AdapterMediaType.subtitle => PlayerMediaType.subtitle,
      };

  static himi.AdapterColorSpace _toHimiColorSpace(PlayerColorSpace cs) =>
      switch (cs) {
        PlayerColorSpace.bt709 => himi.AdapterColorSpace.bt709,
        PlayerColorSpace.bt2100PQ => himi.AdapterColorSpace.bt2100PQ,
        PlayerColorSpace.bt2100hlg => himi.AdapterColorSpace.bt2100hlg,
        PlayerColorSpace.unknown => himi.AdapterColorSpace.unknown,
      };

  static PlayerColorSpace _mapColorSpace(himi.AdapterColorSpace cs) =>
      switch (cs) {
        himi.AdapterColorSpace.bt709 => PlayerColorSpace.bt709,
        himi.AdapterColorSpace.bt2100PQ => PlayerColorSpace.bt2100PQ,
        himi.AdapterColorSpace.bt2100hlg => PlayerColorSpace.bt2100hlg,
        himi.AdapterColorSpace.unknown => PlayerColorSpace.unknown,
      };
}

/// Erika 调试指标数据源（iOS）——把 `getDetailedMediaInfo()` 的调试 map
/// 合成 [DebugMetricsSource] 的属性面（766）。
///
/// 数据来源：`NipaErikaAdapter.getDetailedMediaInfoAsync()`（含
/// `getOutputStatus()` / `getPresenterStats()` 刷新）——**只用真实存在的
/// 字段**（map 键与 adapter `_outputStatusToMap` / `_erikaTrackToDebugMap`
/// 对齐），合成层不臆造引擎字段（697「dovi-profile」教训）。
///
/// 合成规则（纯函数 [synthesizeErikaDebugProperties]，可单测）：
/// - `target-trc` ← `outputStatus.activeEncoding`（srgb/edr/pq/linear-scrgb）；
/// - `tone-mapping` 恒 `bt.2390`（Erika 的 libplacebo 风格 L1 自适应管线）；
/// - `gpu-context`/`current-vo` 恒 `metal`（iOS 兄弟 CAMetalLayer）；
/// - `hwdec-current` ← `decoder.activeBackend`（videotoolbox 等）。
library;

import 'debug_metrics_source.dart';

/// `NipaErikaAdapter.getDetailedMediaInfoAsync` 形态的取数探针。
typedef ErikaDebugInfoProbe = Future<Map<String, dynamic>> Function();

/// 渲染后端结论文案（iOS Erika = Metal 兄弟层）。
const String kErikaRenderBackend = 'metal';

/// Erika 引擎的色调映射管线（L1 自适应，BT.2390；见 harmonyos_plan §3.3）。
const String kErikaToneMapping = 'bt.2390';

/// 把调试 map 合成 mpv 形态的属性键值（只填 [names] 涉及的键）。
Map<String, String> synthesizeErikaDebugProperties({
  required Map<String, dynamic> info,
  required List<String> names,
}) {
  final wanted = names.toSet();
  final out = <String, String>{};

  final outputStatus = info['outputStatus'];
  final output = outputStatus is Map ? outputStatus : const {};
  final encoding = output['activeEncoding'] as String? ?? '';
  final headroomKnown = output['activeHeadroomKnown'] == true;
  final headroom = output['activeHeadroom'];

  final decoderStatus = info['decoder'];
  final decoder = decoderStatus is Map ? decoderStatus : const {};
  final activeBackend = decoder['activeBackend'] as String? ?? '';

  final tracks = info['tracks'];
  final videoTracks = tracks is Map ? tracks['video'] : null;
  final audioTracks = tracks is Map ? tracks['audio'] : null;
  final firstVideo =
      videoTracks is List && videoTracks.isNotEmpty ? videoTracks.first : null;
  final firstAudio =
      audioTracks is List && audioTracks.isNotEmpty ? audioTracks.first : null;

  void put(String key, String value) {
    if (wanted.contains(key)) out[key] = value;
  }

  put('target-trc', _targetTrcOf(encoding));
  put('target-prim', _targetPrimOf(encoding));
  put('tone-mapping', kErikaToneMapping);
  put('tone-mapping-mode', 'auto');
  put(
    'hdr-compute-peak',
    headroomKnown && headroom is num ? '${headroom}x' : '-',
  );
  put('current-vo', kErikaRenderBackend);
  put('gpu-context', kErikaRenderBackend);
  put('current-gpu-context', kErikaRenderBackend);
  put('hwdec-current', activeBackend.isEmpty ? '-' : activeBackend);
  put(
    'video-format',
    firstVideo is Map ? '${firstVideo['codec'] ?? '-'}' : '-',
  );
  put(
    'audio-codec-name',
    firstAudio is Map ? '${firstAudio['codec'] ?? '-'}' : '-',
  );
  put(
    'audio-params',
    firstAudio is Map
        ? '${firstAudio['sampleRate'] ?? '-'}Hz'
            '/${firstAudio['channels'] ?? '-'}ch'
        : '-',
  );
  // 帧率/丢帧在 Erika 统计里没有同义字段（presenterStats 是累计帧数），
  // 保持 '-'（别拿累计数冒充瞬时值）。
  put('estimated-vf-fps', '-');
  put('frame-drop-count', '-');
  put('decoder-frame-drop-count', '-');
  return out;
}

/// 输出路径结论文案（`mpvHdrOutputStatus` 语义：一行「实际输出是什么」）。
String erikaHdrOutputLabel(Map<String, dynamic> info) {
  final outputStatus = info['outputStatus'];
  final output = outputStatus is Map ? outputStatus : const {};
  final encoding = output['activeEncoding'] as String? ?? '';
  final fallbackReason = output['fallbackReason'] as String? ?? '';
  final label = switch (encoding) {
    'hdr10Pq' => 'Metal · HDR10（PQ）',
    'appleEdr' => 'Metal · EDR',
    'androidExtendedLinearScRgb' || 'linuxExtendedLinearScRgb' =>
      'Metal · scRGB 线性',
    'sdrSrgb' => 'Metal · SDR',
    '' => '未就绪',
    _ => 'Metal · $encoding',
  };
  // 回退原因（如「显示端无 HDR」导致 SDR tone map）显在路径行，别塞
  // tone-mapping-mode（那是色调映射语义，混淆两者会误导判读）。
  return fallbackReason.isEmpty ? label : '$label（回退：$fallbackReason）';
}

/// activeEncoding → mpv `target-trc` 同义串（面板直接展示）。
String _targetTrcOf(String encoding) {
  return switch (encoding) {
    'hdr10Pq' => 'pq',
    'appleEdr' => 'edr',
    'androidExtendedLinearScRgb' || 'linuxExtendedLinearScRgb' => 'linear-scrgb',
    'sdrSrgb' => 'srgb',
    _ => '-',
  };
}

/// target-trc → 色域结论：HDR10 恒 bt.2020 容器；EDR/SDR 引擎未声明，
/// 显 '-'（不臆造 display-p3）。
String _targetPrimOf(String encoding) {
  return encoding == 'hdr10Pq' ? 'bt.2020' : '-';
}

/// Erika 实现：探针取数 + UI 级事实回调。
class ErikaDebugSource implements DebugMetricsSource {
  ErikaDebugSource({
    required ErikaDebugInfoProbe debugInfo,
    required bool Function() isDvContent,
    required int Function() embyDoviProfile,
    int Function()? danmakuTotal,
  })  : _debugInfo = debugInfo,
        _isDvContent = isDvContent,
        _embyDoviProfile = embyDoviProfile,
        _danmakuTotal = danmakuTotal;

  final ErikaDebugInfoProbe _debugInfo;
  final bool Function() _isDvContent;
  final int Function() _embyDoviProfile;
  final int Function()? _danmakuTotal;

  /// 最近一次取数（接口的 mpvXxx getter 由它派生，语义同
  /// MpvPlayerAdapter 的 `_debugProps` 缓存）。
  Map<String, dynamic> _lastInfo = const {};

  @override
  Future<Map<String, String>> readDebugProperties(List<String> names) async {
    try {
      _lastInfo = await _debugInfo();
    } catch (_) {
      // 取数失败保持上一份快照（行显 '-'），不让面板整块崩。
    }
    return synthesizeErikaDebugProperties(info: _lastInfo, names: names);
  }

  @override
  bool get isDvContent => _isDvContent();

  @override
  String get mpvHdrOutputStatus => erikaHdrOutputLabel(_lastInfo);

  @override
  bool? get mpvDisplayHdr => null; // 引擎未暴露显示端 HDR 查询。

  @override
  int get embyDoviProfile => _embyDoviProfile();

  @override
  String? get mpvCurrentVo => kErikaRenderBackend;

  @override
  String get mpvActualVideoOutput => 'Metal 兄弟层';

  @override
  String? get mpvSurfaceId => null;

  @override
  String? get mpvSurfaceError => null;

  @override
  String? get mpvGpuContext => kErikaRenderBackend;

  @override
  ({int total, int blocked, int sampled, int onscreen}) get danmakuStats => (
        total: _danmakuTotal?.call() ?? 0,
        blocked: 0,
        sampled: 0,
        onscreen: 0,
      );
}

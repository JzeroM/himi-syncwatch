import 'package:himi_syncwatch/services/debug/debug_metrics.dart';
import 'package:himi_syncwatch/services/local_media_proxy.dart';
import 'package:himi_syncwatch/services/debug/debug_metrics_source.dart';
import 'package:himi_syncwatch/services/debug/render_backend.dart';

/// 697：播放调试面板的指标采集器。
///
/// ## 职责边界
///
/// **只负责「读数据 + 组装」，不碰 UI**。四端（Flutter / Android /
/// HarmonyOS / Windows Qt）都消费同一份 [DebugMetrics]，保证看到的是
/// 同一组数字——避免「Flutter 面板显示 HDR 直出，原生面板显示 SDR」
/// 这种互相矛盾的情况。
///
/// ## HDR / DV 排查的关键三元组
///
/// 排查 HDR/DV 问题必须同时看三层，缺一层就无法定位：
///
/// | 层 | 数据源 | 回答什么问题 |
/// |---|---|---|
/// | **输入** | `video-params` | 片源是什么？（色域/transfer/峰值/DV Profile） |
/// | **决策** | `dvContent` / `hdrContent` | 我们把它识别成什么了？ |
/// | **输出** | `target-prim`/`target-trc`/`tone-mapping`/`current-vo` | 最终怎么渲染的？ |
///
/// 典型故障：
/// - 输入 pq、决策 HDR、输出 auto → **HDR 开关没生效**
/// - 输入 pq、决策 HDR、输出 pq，但画面发灰 → **tone-mapping 算法不对**
/// - 输入 DV P5、决策 HDR（非 DV）→ **DV 未识别，P5 会偏色**
class DebugMetricsCollector {
  DebugMetricsCollector({required DebugMetricsSource adapter})
      : _adapter = adapter;

  /// 引擎数据源（766 起为接口：MPV=MpvPlayerAdapter，Erika=ErikaDebugSource）。
  final DebugMetricsSource _adapter;

  /// mpv 实时属性清单（只读这些，避免无谓 IPC）。
  ///
  /// 【697 真机回归：鸿蒙 P5 显示「非 DV 内容」】色彩元数据必须走
  /// **标量子属性**——鸿蒙的 mpv 封装只支持 number/bool/string，
  /// 整块 `video-params`（NODE）读出来是空串。
  static const _mpvPropertyNames = <String>[
    // 输入色彩（片源真相）——标量子属性，三端通用
    ...VideoColorInfo.propertyNames,
    // 输出色彩（实际渲染）
    'target-prim',
    'target-trc',
    'target-peak',
    'tone-mapping',
    'tone-mapping-mode',
    'hdr-compute-peak',
    // 渲染管线
    'current-vo',
    'gpu-api',
    'gpu-context',
    // 697：实际生效的上下文（`gpu-context` 是配置列表，不可判实际）
    'current-gpu-context',
    'd3d11-output-format',
    'd3d11-output-csp',
    // 性能
    'estimated-vf-fps',
    'frame-drop-count',
    'decoder-frame-drop-count',
    'hwdec-current',
    'video-format',
    'audio-codec-name',
    'audio-params',
  ];

  /// 采集一次完整指标。
  Future<DebugMetrics> collect({
    required String playbackState,
    required int positionMs,
    required int durationMs,
    required int bufferedMs,
    required double speed,
    // 699：DV P7 FEL 增强层合成状态（播放页管线产物，见 DvFelGuard）。
    String dvFelStatus = '— 非 P7',
  }) async {
    final props = await _adapter.readDebugProperties(_mpvPropertyNames);
    // 标量路径优先；整块 JSON 只在 NODE 可读的平台（Windows）兜底。
    final videoParams = VideoColorInfo.fromProperties(props) ??
        VideoColorInfo.tryParse(props['video-params']);

    return DebugMetrics([
      _playbackGroup(
        playbackState: playbackState,
        positionMs: positionMs,
        durationMs: durationMs,
        bufferedMs: bufferedMs,
        speed: speed,
        props: props,
      ),
      _inputColorGroup(videoParams, props),
      _outputColorGroup(videoParams, props),
      _dvGroup(videoParams, props, dvFelStatus),
      _pipelineGroup(props),
      _danmakuGroup(),
      _multiConnGroup(),
    ]);
  }

  // ── 播放状态 ────────────────────────────────────────────────

  DebugMetricGroup _playbackGroup({
    required String playbackState,
    required int positionMs,
    required int durationMs,
    required int bufferedMs,
    required double speed,
    required Map<String, String> props,
  }) {
    final fps = props['estimated-vf-fps'] ?? '-';
    final drop = props['frame-drop-count'] ?? '-';
    final decDrop = props['decoder-frame-drop-count'] ?? '-';
    return DebugMetricGroup(
      title: '播放',
      rows: [
        DebugMetricRow(
          '状态',
          playbackState.toUpperCase(),
          severity: playbackState == 'playing'
              ? Severity.good
              : playbackState == 'paused'
                  ? Severity.warn
                  : Severity.error,
        ),
        DebugMetricRow('位置', '${_fmt(positionMs)} / ${_fmt(durationMs)}'),
        DebugMetricRow('缓冲', '${bufferedMs}ms'),
        DebugMetricRow('倍速', speed.toStringAsFixed(2)),
        DebugMetricRow('实际帧率', fps),
        DebugMetricRow(
          '丢帧',
          '渲染 $drop / 解码 $decDrop',
          severity: _dropSeverity(drop, decDrop),
        ),
      ],
    );
  }

  Severity _dropSeverity(String render, String decode) {
    final r = int.tryParse(render) ?? 0;
    final d = int.tryParse(decode) ?? 0;
    if (r > 100 || d > 100) return Severity.error;
    if (r > 10 || d > 10) return Severity.warn;
    return Severity.good;
  }

  // ── HDR 输入（片源真相）─────────────────────────────────────

  DebugMetricGroup _inputColorGroup(
    VideoColorInfo? v,
    Map<String, String> props,
  ) {
    if (v == null) {
      return const DebugMetricGroup(
        title: 'HDR 输入',
        rows: [DebugMetricRow('状态', '无视频参数（未起播）', severity: Severity.warn)],
        highlight: true,
      );
    }
    return DebugMetricGroup(
      title: 'HDR 输入',
      highlight: true,
      rows: [
        DebugMetricRow(
          '色彩',
          '${v.primaries.isEmpty ? "-" : v.primaries} / '
              '${v.gamma.isEmpty ? "-" : v.gamma}',
          severity: v.isHdr ? Severity.good : Severity.normal,
        ),
        DebugMetricRow(
          '位深',
          '${v.bitDepth}bit · ${v.pixelFormat.isEmpty ? "-" : v.pixelFormat}',
        ),
        DebugMetricRow('分辨率', '${v.width}×${v.height}'),
        // mpv 的 sig-peak 是 max_luma/100 的倍数，必须 ×100 才是 nits
        if (v.sigPeak > 0)
          DebugMetricRow(
            '信号峰值',
            '${v.sigPeakNits.toStringAsFixed(0)} nits',
          ),
        if (v.maxLuma > 0)
          DebugMetricRow(
            '亮度范围',
            '${v.minLuma.toStringAsFixed(4)} ~ '
                '${v.maxLuma.toStringAsFixed(0)} nits',
          ),
        DebugMetricRow(
          '编码',
          props['video-format'] ?? '-',
        ),
        DebugMetricRow(
          '硬解',
          props['hwdec-current'] ?? '-',
          severity: (props['hwdec-current'] ?? '').isEmpty ||
                  props['hwdec-current'] == 'no'
              ? Severity.warn
              : Severity.good,
        ),
      ],
    );
  }

  // ── HDR 输出（实际渲染）─────────────────────────────────────

  DebugMetricGroup _outputColorGroup(
    VideoColorInfo? input,
    Map<String, String> props,
  ) {
    final targetPrim = props['target-prim'] ?? '-';
    final targetTrc = props['target-trc'] ?? '-';
    final toneMapping = props['tone-mapping'] ?? '-';
    final toneMode = props['tone-mapping-mode'] ?? '-';
    final computePeak = props['hdr-compute-peak'] ?? '-';

    // 输出是否真的在 HDR：target-trc 为 pq/hlg
    final isHdrOut = targetTrc == 'pq' || targetTrc == 'hlg';
    // DV 判定必须带 Emby 兜底（mpv 的 profile 可能读不到）
    final isDv = (input?.isDolbyVision ?? false) || _adapter.isDvContent;
    // DV 应使用 bt.2390 + hybrid（697 修复点）
    final dvMappingOk = !isDv || toneMapping == 'bt.2390';

    return DebugMetricGroup(
      title: 'HDR 输出',
      highlight: true,
      rows: [
        // 路径取适配器结论（含「纹理/Surface」「直出/映射」语义），
        // 但状态色按 target-trc 判——两者数据源不同（前者看会话配置，
        // 后者看 mpv 实际属性），用同一个判据才不会自相矛盾。
        DebugMetricRow(
          '路径',
          _adapter.mpvHdrOutputStatus,
          severity: isHdrOut ? Severity.good : Severity.normal,
        ),
        DebugMetricRow(
          '目标色彩',
          '$targetPrim / $targetTrc',
          severity: isHdrOut ? Severity.good : Severity.normal,
        ),
        DebugMetricRow(
          '色调映射',
          isDv ? '$toneMapping ($toneMode)' : toneMapping,
          severity: dvMappingOk ? Severity.good : Severity.error,
        ),
        if (isDv)
          DebugMetricRow(
            'DV 映射',
            dvMappingOk ? 'bt.2390（正确）' : '$toneMapping（应为 bt.2390）',
            severity: dvMappingOk ? Severity.good : Severity.error,
          ),
        DebugMetricRow('峰值计算', computePeak),
        DebugMetricRow('显示 HDR', _fmtBool(_adapter.mpvDisplayHdr)),
      ],
    );
  }

  // ── 杜比视界诊断 ────────────────────────────────────────────

  DebugMetricGroup _dvGroup(
    VideoColorInfo? v,
    Map<String, String> props,
    String dvFelStatus,
  ) {
    // 【697 真机回归：P5 显示「非 DV 内容」】不能只看 mpv 的
    // dolby-vision-profile——鸿蒙读不到该属性（恒 0）。Emby 元数据
    // （`dvContent`）是可靠兜底：Emby 说 DV，它就是 DV。
    final mpvProfile = v?.doviProfile ?? 0;
    final embyProfile = _adapter.embyDoviProfile;
    final isDv = mpvProfile > 0 || _adapter.isDvContent;
    if (!isDv) {
      return const DebugMetricGroup(
        title: '杜比视界',
        rows: [DebugMetricRow('状态', '非 DV 内容')],
      );
    }
    // mpv 优先（逐场景真实值），读不到用 Emby 的静态声明
    final profile = mpvProfile > 0 ? mpvProfile : embyProfile;
    final profileFromEmby = mpvProfile <= 0 && embyProfile > 0;
    // P5 是单层 IPT 色彩，libplacebo 必须处理元数据才能正确显示
    final isP5 = profile == 5;
    final level = v?.doviLevel ?? 0;
    return DebugMetricGroup(
      title: '杜比视界',
      highlight: true,
      rows: [
        DebugMetricRow(
          'Profile',
          profile > 0
              ? 'P$profile${isP5 ? '（单层 IPT）' : ''}'
                  '${profileFromEmby ? ' · Emby 元数据' : ''}'
              : 'DV（Profile 未知）',
          severity: Severity.good,
        ),
        if (level > 0) DebugMetricRow('Level', '$level'),
        DebugMetricRow(
          '识别状态',
          _adapter.isDvContent ? '已识别为 DV' : '未识别（按普通 HDR 处理）',
          severity: _adapter.isDvContent ? Severity.good : Severity.error,
        ),
        DebugMetricRow(
          '渲染后端',
          _renderBackendLabel(props),
          severity: _renderBackendSupportsDv(props)
              ? Severity.good
              : Severity.warn,
        ),
        if (isP5 && !_renderBackendSupportsDv(props))
          const DebugMetricRow(
            'P5 风险',
            '当前后端不支持 DV 元数据，画面会偏色',
            severity: Severity.error,
          ),
        // 699：P7 FEL 增强层合成状态（开关 / 生效判定）——**无条件渲染**
        // （曾按 profile==7 才渲染：属性读空时整行缺席，用户看不到判定）。
        DebugMetricRow(
          'P7 FEL',
          dvFelStatus,
          severity: dvFelStatus.startsWith('✓')
              ? Severity.good
              : (dvFelStatus.startsWith('✗')
                  ? Severity.warn
                  : Severity.normal),
        ),
      ],
    );
  }

  // ── 渲染管线 ────────────────────────────────────────────────

  DebugMetricGroup _pipelineGroup(Map<String, String> props) {
    return DebugMetricGroup(
      title: '渲染管线',
      rows: [
        DebugMetricRow('vo', props['current-vo'] ?? _adapter.mpvCurrentVo ?? '-'),
        DebugMetricRow(
          'gpu-api',
          props['gpu-api'] ?? '-',
        ),
        // 实际值优先（mpv `current-gpu-context`）。配置列表只在没有
        // 实际值时才显示——两者语义不同，混在一起会误导排障。
        DebugMetricRow(
          'gpu-context',
          _effectiveCtx(props).isEmpty ? '-' : _effectiveCtx(props),
          severity: backendSupportsDv(_effectiveCtx(props))
              ? Severity.good
              : Severity.normal,
        ),
        if ((props['gpu-context'] ?? '').contains(',') &&
            (props['current-gpu-context'] ?? '').isNotEmpty)
          DebugMetricRow('gpu-context 配置', props['gpu-context']!),
        if (props['d3d11-output-format'] != null)
          DebugMetricRow('D3D11 格式', props['d3d11-output-format']!),
        if (props['d3d11-output-csp'] != null)
          DebugMetricRow('D3D11 CSP', props['d3d11-output-csp']!),
        DebugMetricRow('视频路径', _adapter.mpvActualVideoOutput),
        if (_adapter.mpvSurfaceId != null)
          DebugMetricRow('Surface', _adapter.mpvSurfaceId!),
        if (_adapter.mpvSurfaceError != null)
          DebugMetricRow(
            'Surface 错误',
            _adapter.mpvSurfaceError!,
            severity: Severity.error,
          ),
      ],
    );
  }

  /// 面板判后端用的上下文：**实际值优先**，没有才退回配置列表。
  ///
  /// 【697 真机回归】曾经直接拿 `gpu-context` 判定，而它读回来是
  /// 优先级列表 `androidvk,android`；再叠加「安卓 Vulkan 上下文名是
  /// `androidvk`、不含 `vulkan` 子串」这个坑，面板把运行在 Vulkan 上
  /// 的 P5 内容误报成「后端不支持 DV，画面会偏色」。
  String _effectiveCtx(Map<String, String> props) => effectiveRenderContext(
        actual: props['current-gpu-context'] ?? '',
        configured: props['gpu-context'] ?? _adapter.mpvGpuContext ?? '',
      );

  // ── 弹幕（P4 实时统计）─────────────────────────────────────

  /// 弹幕统计：总条数 / 在屏 / 屏蔽（698 起采样已移除）。
  ///
  /// 数值由适配器在**构建弹幕窗口时顺带算出**（原生 UI 与 Flutter 面板同源），
  /// 用于排查「弹幕卡顿/丢弹幕/开了屏蔽没生效」。
  // ── 824：多线程加速状态 ──────────────────────────────────────

  DebugMetricGroup _multiConnGroup() {
    final status = LocalMediaProxy.instance.multiConnStatus;
    return DebugMetricGroup(
      title: '多线程加速',
      rows: [
        DebugMetricRow(
          '状态',
          status,
          severity: status.contains('降级') ? Severity.warn : Severity.normal,
        ),
      ],
    );
  }

  DebugMetricGroup _danmakuGroup() {
    final st = _adapter.danmakuStats;
    if (st.total <= 0) {
      return const DebugMetricGroup(
        title: '弹幕',
        rows: [DebugMetricRow('状态', '无弹幕')],
      );
    }
    return DebugMetricGroup(
      title: '弹幕',
      rows: [
        DebugMetricRow('总条数', '${st.total}'),
        DebugMetricRow(
          '在屏',
          '${st.onscreen}',
          severity: st.onscreen > 200 ? Severity.warn : Severity.normal,
        ),
        DebugMetricRow('已屏蔽', '${st.blocked}'),
      ],
    );
  }

  /// 渲染后端标签（带 DV 能力结论，而非光秃秃的 context 名）。
  ///
  /// libplacebo 的 DV 处理需要 compute shader：
  /// - Windows：D3D11 ✅
  /// - 鸿蒙：Vulkan（ohosvk）✅
  /// - 安卓：Vulkan（androidvk）✅ / OpenGL（android）❌
  ///
  /// 面板直接给出「支持/不支持」比让用户自己对照 context 名有用得多。
  String _renderBackendLabel(Map<String, String> props) {
    final ctx = _effectiveCtx(props);
    if (ctx.isEmpty) return '-';
    return '$ctx · ${_renderBackendSupportsDv(props) ? "支持 DV" : "不支持 DV"}';
  }

  /// 当前渲染后端是否支持 DV 元数据（libplacebo compute）。
  bool _renderBackendSupportsDv(Map<String, String> props) =>
      backendSupportsDv(_effectiveCtx(props));

  // ── 格式化 ──────────────────────────────────────────────────

  static String _fmt(int ms) {
    if (ms <= 0) return '00:00';
    final s = ms ~/ 1000;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '${two(h)}:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
  }

  static String _fmtBool(bool? v) => v == null ? '未知' : (v ? '支持' : '不支持');
}

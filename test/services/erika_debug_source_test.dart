import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/debug/erika_debug_source.dart';
import 'package:himi_syncwatch/services/debug/render_backend.dart';

/// 766 阶段 2：Erika 调试面板数据源（iOS DV/HDR 状态上屏）+ Ended 事件收口。
///
/// 背景：调试面板采集器此前硬绑 MpvPlayerAdapter，iOS（Erika）整块不渲染，
/// 「实际输出是 SDR 还是 HDR」无从得知。ErikaDebugSource 把
/// `getDetailedMediaInfoAsync()` 的真实字段合成 mpv 形态属性面。
void main() {
  // 与 NipaErikaAdapter `_outputStatusToMap` / `_erikaTrackToDebugMap`
  // 键名一致的真实样本（0.3.9 字段）。
  Map<String, dynamic> sampleInfo({
    String encoding = 'hdr10Pq',
    bool headroomKnown = true,
    Object? headroom = 3.2,
    String fallbackReason = '',
    String decoderBackend = 'videotoolbox',
  }) =>
      {
        'outputStatus': {
          'requestedMode': 'auto',
          'activeEncoding': encoding,
          'surfaceFormat': 'tenBitUnorm',
          'nativeDataSpace': 142,
          'requestedHeadroom': 1.0,
          'activeHeadroom': headroom,
          'activeHeadroomKnown': headroomKnown,
          'extendedLinearActive': false,
          'fallbackReason': fallbackReason,
          'fallbackCount': 0,
          'dataSpaceFailures': 0,
          'headroomUpdates': 3,
          'extendedLinearFrames': 0,
        },
        'decoder': {
          'stage': 'active',
          'requestedBackend': 'videotoolbox',
          'previousBackend': null,
          'activeBackend': decoderBackend,
          'fallbacks': 0,
        },
        'tracks': {
          'video': [
            {'id': 1, 'kind': 'video', 'codec': 'hevc', 'width': 3840, 'height': 2160},
          ],
          'audio': [
            {'id': 2, 'kind': 'audio', 'codec': 'eac3', 'sampleRate': 48000, 'channels': 6},
          ],
        },
      };

  group('① 属性合成（synthesizeErikaDebugProperties）', () {
    test('HDR10 PQ 输出映射 target-trc=pq / target-prim=bt.2020', () {
      final props = synthesizeErikaDebugProperties(
        info: sampleInfo(),
        names: const ['target-trc', 'target-prim'],
      );
      expect(props['target-trc'], 'pq');
      expect(props['target-prim'], 'bt.2020');
    });

    test('EDR 输出映射 target-trc=edr，色域不臆造（显 -）', () {
      final props = synthesizeErikaDebugProperties(
        info: sampleInfo(encoding: 'appleEdr'),
        names: const ['target-trc', 'target-prim'],
      );
      expect(props['target-trc'], 'edr');
      expect(props['target-prim'], '-', reason: '引擎未声明色域不得编造');
    });

    test('SDR 输出映射 srgb', () {
      final props = synthesizeErikaDebugProperties(
        info: sampleInfo(encoding: 'sdrSrgb'),
        names: const ['target-trc'],
      );
      expect(props['target-trc'], 'srgb');
    });

    test('tone-mapping 恒 bt.2390（Erika L1 管线），DV 判定因此通过', () {
      final props = synthesizeErikaDebugProperties(
        info: sampleInfo(),
        names: const ['tone-mapping', 'tone-mapping-mode'],
      );
      expect(props['tone-mapping'], 'bt.2390');
      expect(props['tone-mapping-mode'], 'auto');
    });

    test('后端恒 metal；hwdec 取 decoder.activeBackend', () {
      final props = synthesizeErikaDebugProperties(
        info: sampleInfo(),
        names: const [
          'current-vo',
          'gpu-context',
          'current-gpu-context',
          'hwdec-current',
        ],
      );
      expect(props['current-vo'], 'metal');
      expect(props['gpu-context'], 'metal');
      expect(props['current-gpu-context'], 'metal');
      expect(props['hwdec-current'], 'videotoolbox');
    });

    test('编码/音频取轨表真实字段', () {
      final props = synthesizeErikaDebugProperties(
        info: sampleInfo(),
        names: const ['video-format', 'audio-codec-name', 'audio-params'],
      );
      expect(props['video-format'], 'hevc');
      expect(props['audio-codec-name'], 'eac3');
      expect(props['audio-params'], '48000Hz/6ch');
    });

    test('帧率/丢帧不拿累计数冒充（恒 -）', () {
      final props = synthesizeErikaDebugProperties(
        info: sampleInfo(),
        names: const [
          'estimated-vf-fps',
          'frame-drop-count',
          'decoder-frame-drop-count',
        ],
      );
      expect(props['estimated-vf-fps'], '-');
      expect(props['frame-drop-count'], '-');
      expect(props['decoder-frame-drop-count'], '-');
    });

    test('headroom 显示倍数；未知显 -', () {
      expect(
        synthesizeErikaDebugProperties(
          info: sampleInfo(headroom: 2.5),
          names: const ['hdr-compute-peak'],
        )['hdr-compute-peak'],
        '2.5x',
      );
      expect(
        synthesizeErikaDebugProperties(
          info: sampleInfo(headroomKnown: false),
          names: const ['hdr-compute-peak'],
        )['hdr-compute-peak'],
        '-',
      );
    });

    test('只填请求的键（其余不泄漏）', () {
      final props = synthesizeErikaDebugProperties(
        info: sampleInfo(),
        names: const ['target-trc'],
      );
      expect(props.keys.toList(), ['target-trc']);
    });

    test('空 info 不崩、缺键显 -', () {
      final props = synthesizeErikaDebugProperties(
        info: const {},
        names: const ['target-trc', 'video-format'],
      );
      expect(props['target-trc'], '-');
      expect(props['video-format'], '-');
    });
  });

  group('② 输出路径结论文案（erikaHdrOutputLabel）', () {
    test('四种编码各有结论', () {
      expect(erikaHdrOutputLabel(sampleInfo()), 'Metal · HDR10（PQ）');
      expect(erikaHdrOutputLabel(sampleInfo(encoding: 'appleEdr')),
          'Metal · EDR');
      expect(erikaHdrOutputLabel(sampleInfo(encoding: 'sdrSrgb')),
          'Metal · SDR');
      expect(
        erikaHdrOutputLabel(sampleInfo(encoding: 'androidExtendedLinearScRgb')),
        'Metal · scRGB 线性',
      );
    });

    test('回退原因附在路径行（不混入 tone-mapping-mode）', () {
      final label = erikaHdrOutputLabel(
        sampleInfo(encoding: 'sdrSrgb', fallbackReason: 'noHdrDisplay'),
      );
      expect(label, contains('回退：noHdrDisplay'));
    });

    test('未就绪', () {
      expect(erikaHdrOutputLabel(const {}), '未就绪');
    });
  });

  group('③ ErikaDebugSource（回调注入）', () {
    test('readDebugProperties 走探针并缓存，getter 派生', () async {
      var probes = 0;
      final source = ErikaDebugSource(
        debugInfo: () async {
          probes++;
          return sampleInfo(encoding: 'appleEdr');
        },
        isDvContent: () => true,
        embyDoviProfile: () => 5,
        danmakuTotal: () => 123,
      );
      final props = await source.readDebugProperties(const ['target-trc']);
      expect(props['target-trc'], 'edr');
      expect(source.mpvHdrOutputStatus, 'Metal · EDR');
      expect(source.isDvContent, isTrue);
      expect(source.embyDoviProfile, 5);
      expect(source.danmakuStats.total, 123);
      expect(source.mpvGpuContext, 'metal');
      expect(probes, 1);
    });

    test('探针异常保持旧快照不崩', () async {
      var fail = false;
      final source = ErikaDebugSource(
        debugInfo: () async {
          if (fail) throw StateError('boom');
          return sampleInfo();
        },
        isDvContent: () => false,
        embyDoviProfile: () => 0,
      );
      await source.readDebugProperties(const ['target-trc']);
      fail = true;
      final props = await source.readDebugProperties(const ['target-trc']);
      expect(props['target-trc'], 'pq', reason: '失败时沿用上一份快照');
    });
  });

  group('④ Metal 后端判定（render_backend）', () {
    test('metal 归类为 Metal 且支持 DV（Erika 管线等价 libplacebo compute）', () {
      expect(renderBackendOf('metal'), RenderBackend.metal);
      expect(backendSupportsDv('metal'), isTrue);
      expect(renderBackendLabel(RenderBackend.metal), 'Metal');
    });

    test('metal 不被 gl 模糊匹配吞掉', () {
      expect(renderBackendOf('metal'), isNot(RenderBackend.opengl));
    });

    test('既有三后端判定不回归', () {
      expect(renderBackendOf('androidvk'), RenderBackend.vulkan);
      expect(renderBackendOf('d3d11'), RenderBackend.d3d11);
      expect(renderBackendOf('android'), RenderBackend.opengl);
      expect(backendSupportsDv('android'), isFalse);
    });
  });

  group('⑤ Ended 事件收口（源码钉死）', () {
    test('适配器消费 ErikaEventKind.ended（自然播完信号）', () {
      final adapter = File(
        'lib/player_core/adapters/nipa_erika_adapter.dart',
      ).readAsStringSync();
      expect(adapter, contains('ErikaEventKind.ended'));
    });

    test('位置猜测兜底对 Erika 关闭（engineEmitsEnd 含 erika）', () {
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      final idx = screen.indexOf('engineEmitsEnd:');
      expect(idx, greaterThan(0));
      final block = screen.substring(idx, idx + 200);
      expect(block, contains('PlayerEngine.erika'),
          reason: 'Erika 0.3.1+ 上报 ended，位置兜底须收口（防拖到结尾误切集）');
    });
  });
}

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/ai_caption/asr/asr_audio_capture.dart';
import 'package:himi_syncwatch/services/ai_caption/asr/asr_capture_pipeline.dart';
import 'package:himi_syncwatch/services/ai_caption/asr/asr_model_store.dart';
import 'package:himi_syncwatch/services/ai_caption/asr/asr_types.dart';
import 'package:himi_syncwatch/services/ai_caption/asr/platform_asr_capture.dart';
import 'dart:io';

void main() {
  Float32List tone(int n, double amp) =>
      Float32List.fromList(List<double>.filled(n, amp));

  group('① 逐帧 VAD（能量 + 噪底 + 余韵）', () {
    test('静音低概率、语音高概率、余韵防词间断流', () {
      final vad = FrameSpeechDetector();
      // 静音若干帧 → 低概率。
      for (var i = 0; i < 10; i++) {
        expect(vad.accept(tone(512, 0.0005)), lessThan(0.5));
      }
      // 语音帧 → 高概率。
      for (var i = 0; i < 5; i++) {
        expect(vad.accept(tone(512, 0.2)), greaterThanOrEqualTo(0.5));
      }
      // 语音刚停：余韵内仍算语音（防词间停顿切碎）。
      expect(vad.accept(tone(512, 0.0005)), greaterThanOrEqualTo(0.5));
      // 余韵耗尽后回到静音判定。
      var last = 0.0;
      for (var i = 0; i < 8; i++) {
        last = vad.accept(tone(512, 0.0005));
      }
      expect(last, lessThan(0.5));
    });

    test('reset 后噪底/余韵清零', () {
      final vad = FrameSpeechDetector();
      vad.accept(tone(512, 0.2));
      vad.reset();
      expect(vad.accept(tone(512, 0.0005)), lessThan(0.5));
    });
  });

  group('② FrameSlicer（任意块长 → 512 定长帧）', () {
    test('跨块拼帧 + 尾数留存', () {
      final slicer = FrameSlicer();
      final a = slicer.push(Float32List(1024 + 100));
      expect(a, hasLength(2));
      final b = slicer.push(Float32List(412));
      expect(b, hasLength(1));
      expect(b.first.length, 512);
    });

    test('reset 清尾数', () {
      final slicer = FrameSlicer();
      slicer.push(Float32List(100));
      slicer.reset();
      expect(slicer.push(Float32List(512)), hasLength(1));
    });
  });

  group('③ 采集管线（帧 → VAD → 分段 → 任务）', () {
    test('说话段产生定稿任务（静音收尾）', () async {
      final ctrl = StreamController<Float32List>();
      final jobs = <AsrJob>[];
      final pipeline = AsrCapturePipeline(
        capture: _FakeCapture(ctrl.stream),
        onJob: jobs.add,
      );
      await pipeline.start();
      // 1s 语音（31 帧）→ 0.5s 静音（16 帧）→ 定稿。
      for (var i = 0; i < 31; i++) {
        ctrl.add(tone(512, 0.25));
      }
      for (var i = 0; i < 16; i++) {
        ctrl.add(tone(512, 0.0005));
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await pipeline.stop();
      final finals = jobs.where((j) => j.isFinal).toList();
      expect(finals, isNotEmpty, reason: '静音应触发定稿');
      // 任务音频来自采集帧（16k 单声道）。
      expect(finals.first.samples.length % 512, 0);
    });
  });

  group('④ 模型仓 resolveReady（随包分发解析）', () {
    test('已解包目录直接用；无供给时安卓解包失败 → null', () async {
      final base = Directory.systemTemp.createTempSync('asr_base');
      addTearDown(() => base.deleteSync(recursive: true));
      // 未解包 + 安卓（测试无 Kotlin 通道 → 解包失败）→ null。
      expect(
          await AsrModelStore.resolveReady(base, isAndroid: true), isNull);
      // 解包完成（文件 + .ok 齐）→ 直接命中。
      final unpacked = Directory('${base.path}${Platform.pathSeparator}asr_models')
        ..createSync(recursive: true);
      for (final name in AsrModelStore.defaultFiles) {
        File('${unpacked.path}${Platform.pathSeparator}$name')
            .writeAsStringSync('x');
      }
      final store = await AsrModelStore.resolveReady(base, isAndroid: true);
      expect(store, isNotNull);
      expect(store!.ready, isTrue);
    });
  });

  group('⑤ 落点（听译端到端接线）', () {
    test('player_screen：管线/引擎自装配/明确文案在位', () {
      final ps = File('lib/screens/player/player_screen.dart')
          .readAsStringSync();
      expect(ps, contains('_startAsrListen'));
      expect(ps, contains('AsrCapturePipeline'));
      expect(ps, contains('SherpaOnnxAsrEngine.open'));
      expect(ps, contains('听译模型未随包'));
      expect(ps, contains('听译音频采集失败'));
      expect(ps, contains('_stopAsrListen'));
    });

    test('Qt 管道：asrPcm 帧 + setAsrCapture 开关在位', () {
      final qt = File('lib/services/player/qt_player_adapter.dart')
          .readAsStringSync();
      expect(qt, contains("'asrPcm'"));
      expect(qt, contains('setAsrCapture'));
      expect(qt, contains('asrPcmFrames'));
    });
  });
}

class _FakeCapture implements AsrAudioCapture {
  _FakeCapture(this._frames);

  final Stream<Float32List> _frames;

  @override
  Stream<Float32List> get frames => _frames;

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}
}

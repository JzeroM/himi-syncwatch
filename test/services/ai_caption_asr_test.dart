import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/ai_caption/ai_caption_settings.dart';
import 'package:himi_syncwatch/services/ai_caption/asr/asr_caption_builder.dart';
import 'package:himi_syncwatch/services/ai_caption/asr/asr_caption_controller.dart';
import 'package:himi_syncwatch/services/ai_caption/asr/asr_engine.dart';
import 'package:himi_syncwatch/services/ai_caption/asr/asr_model_store.dart';
import 'package:himi_syncwatch/services/ai_caption/asr/asr_segmenter.dart';
import 'package:himi_syncwatch/services/ai_caption/asr/asr_types.dart';

void main() {
  // 帧 = 512 采样 @16kHz = 32ms/帧。
  const frameSamples = 512;
  const frameMs = 32;

  group('① Segmenter（simul 语义主线：草稿/定稿/强切/预卷）', () {
    test('草稿节奏：说话中 ~700ms 一份草稿，首个 ≥600ms', () {
      final jobs = <AsrJob>[];
      final seg = AsrSegmenter(emit: jobs.add);
      // 说 3 秒（≈94 帧）。
      final pcm = List<double>.filled(frameSamples, 0.5);
      for (var i = 0; i < 94; i++) {
        seg.accept(pcm, 1.0, (i + 1) * frameMs);
      }
      final drafts = jobs.where((j) => !j.isFinal).toList();
      expect(drafts, isNotEmpty);
      expect(jobs.every((j) => j.isFinal), isFalse);
      // 首个草稿不早于 600ms（minDraftMs）。
      final firstDraftSamples = drafts.first.samples.length;
      expect(firstDraftSamples * 1000 ~/ 16000, greaterThanOrEqualTo(550));
      // 草稿累计音频递增（整段到目前为止）。
      for (var i = 1; i < drafts.length; i++) {
        expect(drafts[i].samples.length, greaterThan(drafts[i - 1].samples.length));
      }
    });

    test('静音定稿：400ms 静音触发定稿，保留 ~100ms 尾静音', () {
      final jobs = <AsrJob>[];
      final seg = AsrSegmenter(emit: jobs.add);
      final speech = List<double>.filled(frameSamples, 0.5);
      final silence = List<double>.filled(frameSamples, 0.0);
      for (var i = 0; i < 31; i++) {
        seg.accept(speech, 1.0, (i + 1) * frameMs); // 1s 语音
      }
      for (var i = 0; i < 13; i++) {
        seg.accept(silence, 0.0, 1000 + (i + 1) * frameMs); // 416ms 静音
      }
      final finals = jobs.where((j) => j.isFinal).toList();
      expect(finals, hasLength(1));
      // 语音 31 帧 + ~3 帧尾静音 ≈ 34 帧（±1）。
      expect(finals.first.samples.length ~/ frameSamples, inInclusiveRange(33, 35));
    });

    test('强切 7s：落在最长停顿中点，定稿总量不丢不重采样', () {
      final jobs = <AsrJob>[];
      final seg = AsrSegmenter(emit: jobs.add);
      final speech = List<double>.filled(frameSamples, 0.5);
      final silence = List<double>.filled(frameSamples, 0.0);
      var fed = 0;
      void feedN(List<double> pcm, int n, bool isSpeech) {
        for (var i = 0; i < n; i++) {
          seg.accept(pcm, isSpeech ? 1.0 : 0.0, (fed + 1) * frameMs);
          fed++;
        }
      }

      // 说 3s → 停 0.25s（8 帧）→ 说 5s（共 8.25s > 7s 强切阈值）。
      feedN(speech, 94, true);
      feedN(silence, 8, false);
      feedN(speech, 156, true);
      seg.flush(); // 收尾：剩余段定稿
      final finals = jobs.where((j) => j.isFinal).toList();
      expect(finals.length, greaterThanOrEqualTo(2));
      // 强切落在最长停顿（94 起 8 帧）中点 ≈ 99 帧处。
      expect(finals.first.samples.length ~/ frameSamples,
          inInclusiveRange(97, 101));
      // 所有定稿的音频总量 = 全部喂入（不丢不重；草稿是累计副本不算）。
      final totalFinalSamples =
          finals.fold<int>(0, (a, j) => a + j.samples.length);
      expect(totalFinalSamples, fed * frameSamples);
    });

    test('预卷：说前 200ms 静音并入首个任务；flush 立即定稿', () {
      final jobs = <AsrJob>[];
      final seg = AsrSegmenter(emit: jobs.add);
      final speech = List<double>.filled(frameSamples, 0.5);
      final silence = List<double>.filled(frameSamples, 0.0);
      var fed = 0;
      // 100ms 静音（3 帧）→ 500ms 语音 → flush。
      for (var i = 0; i < 3; i++) {
        seg.accept(silence, 0.0, (fed + 1) * frameMs);
        fed++;
      }
      for (var i = 0; i < 16; i++) {
        seg.accept(speech, 1.0, (fed + 1) * frameMs);
        fed++;
      }
      seg.flush();
      final finals = jobs.where((j) => j.isFinal).toList();
      expect(finals, hasLength(1));
      // 预卷静音（3 帧）+ 语音（16 帧）全在定稿里。
      expect(finals.first.samples.length, (3 + 16) * frameSamples);
    });
  });

  group('② 听译显示构建（草稿灰/定稿白 +「AI 听译」标注）', () {
    final palette = AiCaptionPalette.presets.first; // ink
    String build(AsrCaptionLine line) => buildAsrAss(
          lines: [line],
          palette: palette,
        );

    test('草稿：标注 + draft 色，无译文行', () {
      final out = build(const AsrCaptionLine(
        segmentId: 1,
        revision: 1,
        text: 'こんにちは',
        isFinal: false,
        startMs: 1000,
        endMs: 7000,
      ));
      expect(out, contains('「AI 听译」'));
      // ink draft 0xFFB9B9C1 → BGR=C1B9B9。
      expect(out, contains(r'\c&HC1B9B9&'));
      expect(out, contains('こんにちは'));
      expect(out, contains('Dialogue: 0,0:00:01.00,0:00:07.00'));
    });

    test('定稿 + 译文：译文上（zh 色）原文下（ja 色），标注同行首', () {
      final out = build(const AsrCaptionLine(
        segmentId: 1,
        revision: 2,
        text: 'こんにちは',
        translation: '你好',
        isFinal: true,
        startMs: 1000,
        endMs: 7000,
      ));
      expect(out, contains('「AI 听译」'));
      expect(out, contains(r'你好{\rOrig}\N'));
      // ink zh=FFFFFF、ja 0xCCDCDCE4 → BGR=E4DCDC。
      expect(out, contains(r'\c&HFFFFFF&'));
      expect(out, contains(r'\c&HE4DCDC&'));
    });

    test('定稿未译：原文走 zh 色（定稿白）', () {
      final out = build(const AsrCaptionLine(
        segmentId: 1,
        revision: 2,
        text: 'こんにちは',
        isFinal: true,
        startMs: 0,
        endMs: 6000,
      ));
      // 无译文：文本直接走 zh 色（\fs48 标签在色标与文本之间）。
      expect(out, contains(r'\c&HFFFFFF&\fs48}こんにちは'));
      expect(out, isNot(contains('E4DCDC')));
    });
  });

  group('③ 听译控制器（草稿→定稿→译文状态机）', () {
    AsrEngine fakeEngine(String text) => _FakeEngine(text);
    AsrCaptionController make({
      required List<String> renders,
      required int Function() pos,
      String text = 'こんにちは',
      Future<String> Function(String)? translate,
    }) =>
        AsrCaptionController(
          engine: fakeEngine(text),
          translateLine: translate,
          positionMs: pos,
          render: renders.add,
          palette: AiCaptionPalette.presets.first,
        );

    test('草稿渲染 → 定稿渲染 → 译文到达再渲染（译文上/原文下）', () async {
      final renders = <String>[];
      var pos = 10000;
      final c = make(
        renders: renders,
        pos: () => pos,
        translate: (s) async => '你好',
      );
      await c.onJob(const AsrJob(
        segmentId: 1,
        revision: 1,
        isFinal: false,
        samples: [],
        endAtMs: 1000,
      ));
      expect(renders.last, contains('C1B9B9')); // 草稿灰
      await c.onJob(const AsrJob(
        segmentId: 1,
        revision: 2,
        isFinal: true,
        samples: [],
        endAtMs: 1500,
      ));
      // 定稿先显原文（翻译未回）。
      expect(renders.last, contains('FFFFFF'));
      expect(renders.last, isNot(contains('你好')));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      // 翻译回来 → 译文上/原文下。
      expect(renders.last, contains('你好'));
      expect(renders.last, contains('こんにちは'));
    });

    test('翻译失败保持原文；clear 清空渲染', () async {
      final renders = <String>[];
      final c = make(
        renders: renders,
        pos: () => 0,
        translate: (s) async => throw Exception('boom'),
      );
      await c.onJob(const AsrJob(
        segmentId: 1,
        revision: 1,
        isFinal: true,
        samples: [],
        endAtMs: 0,
      ));
      await Future<void>.delayed(Duration.zero);
      expect(renders.last, contains('こんにちは'));
      c.clear();
      expect(renders.last, isEmpty);
    });

    test('保留最近 keepLines 行（旧段被剪）', () async {
      final renders = <String>[];
      final c = make(renders: renders, pos: () => 0);
      for (var id = 1; id <= 4; id++) {
        await c.onJob(AsrJob(
          segmentId: id,
          revision: 1,
          isFinal: true,
          samples: const [],
          endAtMs: id * 1000,
        ));
      }
      // 每行一个「AI 听译」标注：只留最近 2 行。
      expect('「AI 听译」'.allMatches(renders.last).length, 2);
    });
  });

  group('④ 链路 B 落点（mpvCommand 通道 + 听译显示接线）', () {
    test('mpvCommand 命令链全通（会话/安卓/适配器/Qt 管道/C++）', () {
      String read(String p) => File(p).readAsStringSync();
      expect(read('plugins/himi_mpv_core/lib/src/mpv_session.dart'),
          contains('Future<void> command(List<String> args)'));
      expect(read('plugins/himi_mpv_android/lib/himi_mpv_android.dart'),
          contains('command?.call(args)'));
      expect(read('lib/services/player/player_adapter.dart'),
          contains('mpvCommand'));
      expect(read('lib/services/player/mpv_player_adapter.dart'),
          contains('mpvCommand'));
      expect(read('lib/services/player/qt_player_adapter.dart'),
          contains("'mpvCommand'"));
      expect(read('native/windows_qt_player/src/main.cpp'),
          contains('mpvCommand'));
    });

    test('player_screen 听译显示通道（稳定 .ass + sub-reload 防堆轨）', () {
      final ps = File('lib/screens/player/player_screen.dart')
          .readAsStringSync();
      expect(ps, contains('_renderAsrCaption'));
      expect(ps, contains("'sub-reload'"));
      expect(ps, contains('AsrCaptionController'));
      expect(ps, contains('himi_ai_caption_asr.ass'));
    });
  });

  group('⑤ ASR 模型仓 + sherpa_onnx 引擎接入', () {
    test('模型齐备校验：缺文件/空文件都算缺', () {
      final dir = Directory.systemTemp.createTempSync('asr_models');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = AsrModelStore(dir: dir);
      expect(store.ready, isFalse);
      expect(store.missing(), AsrModelStore.defaultFiles);
      for (final name in AsrModelStore.defaultFiles) {
        File('${dir.path}${Platform.pathSeparator}$name')
            .writeAsStringSync('x');
      }
      expect(store.ready, isTrue);
      expect(store.missing(), isEmpty);
      // 空文件 = 未供给完。
      File(store.pathOf('tokens.txt')).writeAsStringSync('');
      expect(store.ready, isFalse);
      expect(store.missing(), ['tokens.txt']);
    });

    test('落点：sherpa_onnx 依赖 + 引擎/模型仓文件在位', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('sherpa_onnx'));
      String read(String p) => File(p).readAsStringSync();
      expect(read('lib/services/ai_caption/asr/sherpa_onnx_asr_engine.dart'),
          contains('OfflineRecognizer'));
      // 0.3s 首尾静音填充（simul 实测防吞句首词）。
      expect(read('lib/services/ai_caption/asr/sherpa_onnx_asr_engine.dart'),
          contains('_padSamples'));
      expect(read('lib/services/ai_caption/asr/asr_model_store.dart'),
          contains('encoder-epoch-35-avg-1.int8.onnx'));
    });
  });
}

class _FakeEngine extends AsrEngine {
  _FakeEngine(this.text);

  final String text;

  @override
  Future<String> recognize(List<double> samples) async => text;
}

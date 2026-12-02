import 'dart:async';
import 'dart:typed_data';

import 'asr_audio_capture.dart';
import 'asr_segmenter.dart';
import 'asr_types.dart';

/// 700：听译采集管线（采集帧 → 逐帧 VAD → Segmenter → 识别任务）。
///
/// 一期能量 VAD（[FrameSpeechDetector]）；Segmenter 语义见
/// [AsrSegmenter]（草稿节奏/静音定稿/强切/预卷）。[onJob] 交给
/// `AsrCaptionController.onJob` 走识别 → 翻译 → 显示。
class AsrCapturePipeline {
  AsrCapturePipeline({
    required this.capture,
    required this.onJob,
    FrameSpeechDetector? detector,
    AsrSegmenter? segmenter,
  })  : detector = detector ?? FrameSpeechDetector(),
        segmenter = segmenter ??
            AsrSegmenter(emit: (_) {}); // segmenter 由 start 重挂 emit

  final AsrAudioCapture capture;
  final void Function(AsrJob job) onJob;
  final FrameSpeechDetector detector;

  /// 分段器（构造后 [start] 时把 emit 挂到 [onJob]）。
  AsrSegmenter segmenter;

  StreamSubscription<Float32List>? _sub;
  bool _running = false;

  bool get running => _running;

  Future<void> start() async {
    if (_running) return;
    _running = true;
    detector.reset();
    // AsrSegmenter.emit 是构造期回调——用转发器重挂（同 segmenter 可重启）。
    final seg = AsrSegmenter(
      emit: (job) {
        if (_running) onJob(job);
      },
      frameSize: segmenter.frameSize,
      sampleRate: segmenter.sampleRate,
      endSilenceMs: segmenter.endSilenceMs,
      draftEveryMs: segmenter.draftEveryMs,
      minDraftMs: segmenter.minDraftMs,
      maxUtteranceMs: segmenter.maxUtteranceMs,
      preRollMs: segmenter.preRollMs,
    );
    segmenter = seg;
    await capture.start();
    _sub = capture.frames.listen((frame) {
      final prob = detector.accept(frame);
      seg.accept(frame, prob, DateTime.now().millisecondsSinceEpoch);
    });
  }

  Future<void> stop() async {
    if (!_running) return;
    await _sub?.cancel();
    _sub = null;
    try {
      // flush 必须在 _running=false **之前**：收尾定稿任务照发
      //（emit 守卫是 _running，先翻标志会把最后一个定稿吞掉）。
      segmenter.flush();
    } catch (_) {}
    _running = false;
    await capture.stop();
  }
}

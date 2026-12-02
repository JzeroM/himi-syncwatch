import 'asr_types.dart';

/// 700：链路 B——语音分段器（16 kHz 单声道帧 + VAD 概率 → 识别任务）。
///
/// 语义移植 simul-subtitle（MIT）`core/Segmenter.kt` 主线（砍掉 judged
/// hold / Jev 判定机制，一期用纯 VAD 行为）：
/// - 说话中每 [draftEveryMs] 出一份**草稿**任务（整段到目前为止的音频）；
/// - 静音持续 [endSilenceMs] 或段落到 [maxUtteranceMs] 出**定稿**任务；
/// - 强切落在整段**最长停顿**中点（半词切会丢词，停顿不丢）；
/// - [preRollMs] 预留静音并入下一段开头，尾部静音留给下一段——**不丢
///   不重**任何采样。
class AsrSegmenter {
  AsrSegmenter({
    required this.emit,
    this.sampleRate = 16000,
    this.frameSize = 512,
    this.threshold = 0.5,
    this.endSilenceMs = 400,
    this.draftEveryMs = 700,
    this.minDraftMs = 600,
    this.maxUtteranceMs = 7000,
    this.preRollMs = 200,
  });

  /// 任务出口（识别管线消费）。
  final void Function(AsrJob job) emit;

  final int sampleRate;
  final int frameSize;
  final double threshold;
  final int endSilenceMs;
  final int draftEveryMs;
  final int minDraftMs;
  final int maxUtteranceMs;
  final int preRollMs;

  late final int _frameMs = frameSize * 1000 ~/ sampleRate;
  late final int _preRollFrames = preRollMs ~/ _frameMs;
  static const _tailSilenceFrames = 100 ~/ 32; // ~100ms 尾静音保留

  final List<_Frame> _preRoll = [];
  final List<_Frame> _frames = [];
  bool _inSpeech = false;
  int _silentFrames = 0;
  int _framesSinceDraft = 0;
  int _segmentId = 0;
  int _revision = 0;

  /// 喂一帧（[pcm] 长度 = frameSize；[now] 为本帧末采样的采集时刻毫秒）。
  void accept(List<double> pcm, double speechProb, int now) {
    final f = _Frame(pcm, speechProb >= threshold, now);
    if (!_inSpeech) {
      if (!f.speech) {
        _preRoll.add(f);
        if (_preRoll.length > _preRollFrames) _preRoll.removeAt(0);
        return;
      }
      _inSpeech = true;
      _segmentId++;
      _revision = 0;
      _frames.addAll(_preRoll);
      _preRoll.clear();
      _silentFrames = 0;
      _framesSinceDraft = 0;
    }

    _frames.add(f);
    _framesSinceDraft++;
    _silentFrames = f.speech ? 0 : _silentFrames + 1;

    final durMs = _frames.length * _frameMs;
    final silMs = _silentFrames * _frameMs;
    // 保留 ~100ms 尾静音（语音真实结束点在静音中途）。
    final speechEnd = (_frames.length - _silentFrames + _tailSilenceFrames)
        .clamp(1, _frames.length);

    if (silMs >= endSilenceMs) {
      _finalize(speechEnd, continueSpeech: false);
      return;
    }
    if (durMs >= maxUtteranceMs) {
      _finalize(_forcedCut(), continueSpeech: true);
      return;
    }
    if (_framesSinceDraft * _frameMs >= draftEveryMs &&
        durMs >= minDraftMs &&
        f.speech) {
      _framesSinceDraft = 0;
      _revision++;
      emit(AsrJob(
        segmentId: _segmentId,
        revision: _revision,
        isFinal: false,
        samples: _concat(_frames.length),
        endAtMs: f.endAtMs,
      ));
    }
  }

  /// 强制收尾（停止/暂停/退出）：未完段落立即定稿，音频不丢弃之外无残留。
  void flush() {
    if (_inSpeech && _frames.isNotEmpty) {
      _finalize(_frames.length, continueSpeech: false);
    }
    _preRoll.clear();
  }

  /// 强切点：后 2/3 里最长静音段的中点；没有停顿就切在末尾（下一段全新起）。
  int _forcedCut() {
    var bestStart = -1;
    var bestLen = 0;
    var i = _frames.length ~/ 3;
    while (i < _frames.length) {
      if (_frames[i].speech) {
        i++;
        continue;
      }
      final s = i;
      while (i < _frames.length && !_frames[i].speech) {
        i++;
      }
      if (i - s >= bestLen) {
        bestLen = i - s;
        bestStart = s; // 平手取更晚的停顿
      }
    }
    return bestLen >= 2 ? bestStart + bestLen ~/ 2 + 1 : _frames.length;
  }

  void _finalize(int count, {required bool continueSpeech}) {
    _revision++;
    emit(AsrJob(
      segmentId: _segmentId,
      revision: _revision,
      isFinal: true,
      samples: _concat(count),
      endAtMs: _frames[count - 1].endAtMs,
    ));
    final tail = _frames.sublist(count).toList();
    _frames.clear();
    if (continueSpeech && tail.any((f) => f.speech)) {
      // 强切后的语音并入新段（不丢采样）；静音尾巴计入下一次停顿。
      _segmentId++;
      _revision = 0;
      _frames.addAll(tail);
      _framesSinceDraft = 0;
      _silentFrames = tail.reversed.takeWhile((f) => !f.speech).length;
    } else {
      _inSpeech = false;
      _preRoll.clear();
      // 尾静音成为下一段的预卷（当作它之前就来了：不丢采样）。
      if (continueSpeech && tail.length > _preRollFrames) {
        _preRoll.addAll(tail.sublist(tail.length - _preRollFrames));
      } else if (continueSpeech) {
        _preRoll.addAll(tail);
      }
    }
  }

  List<double> _concat(int count) {
    final out = List<double>.filled(count * frameSize, 0);
    for (var i = 0; i < count; i++) {
      out.setRange(i * frameSize, (i + 1) * frameSize, _frames[i].samples);
    }
    return out;
  }
}

class _Frame {
  const _Frame(this.samples, this.speech, this.endAtMs);

  final List<double> samples;
  final bool speech;
  final int endAtMs;
}

import 'dart:math';
import 'dart:typed_data';

/// 700：逐帧语音概率（Segmenter 的 speechProb 输入）。
///
/// sherpa-onnx 的 Silero VAD 只有**段落级** API（说完才出段，无「正在说」
/// 实时信号），草稿节流需要逐帧信号——故一期用自研**能量 + 自适应噪底 +
/// 余韵保持** VAD（对话为主的影视音频够用）；Silero 逐帧化留作升级缝
///（[FrameSpeechDetector] 接口不变）。
class FrameSpeechDetector {
  FrameSpeechDetector({
    this.frameSize = 512,
    this.sampleRate = 16000,
    this.speechThreshold = 0.5,
    this.marginDb = 9,
    this.holdFrames = 6,
  });

  final int frameSize;
  final int sampleRate;

  /// Segmenter 判「说话中」的概率阈值（同侧约定：≥ 即语音）。
  final double speechThreshold;

  /// 高于噪底多少 dB 算语音。
  final double marginDb;

  /// 语音消失后的余韵保持帧数（~200ms @32ms/帧）：防词间停顿被切碎。
  final int holdFrames;

  double _noiseFloorDb = -60;
  int _hangover = 0;

  /// 喂一帧（-1..1 PCM，长度 = frameSize）→ 语音概率 0..1。
  double accept(List<double> frame) {
    var sum = 0.0;
    for (final v in frame) {
      sum += v * v;
    }
    final rms = sqrt(sum / (frame.isEmpty ? 1 : frame.length));
    final db = 20 * (log(rms + 1e-9) / ln10);
    // 噪底慢跟踪：只在「不像语音」时跟（防语音把噪底抬上去）。
    if (db < _noiseFloorDb + marginDb * 0.5) {
      _noiseFloorDb = _noiseFloorDb * 0.97 + db * 0.03;
      if (_noiseFloorDb < -80) _noiseFloorDb = -80;
    }
    // 噪底上方 marginDb 即饱和为语音。
    final over = (db - _noiseFloorDb - marginDb) / 6;
    var prob = 1 / (1 + exp(-over.clamp(-20.0, 20.0)));
    // 余韵保持：语音一旦成立，短暂停顿不断流。
    if (prob >= speechThreshold) {
      _hangover = holdFrames;
    } else if (_hangover > 0) {
      _hangover--;
      prob = max(prob, speechThreshold + 0.1);
    }
    return prob.clamp(0.0, 1.0);
  }

  /// 重置（换段音频/换采集源）。
  void reset() {
    _noiseFloorDb = -60;
    _hangover = 0;
  }
}

/// 16 kHz 单声道 PCM（-1..1）采集源：安卓 AudioPlaybackCapture /
/// Windows WASAPI loopback 各自实现。
abstract class AsrAudioCapture {
  /// 定长帧流（默认 512 采样 ≈ 32ms）。
  Stream<Float32List> get frames;

  Future<void> start();

  Future<void> stop();
}

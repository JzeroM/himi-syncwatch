import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'asr_engine.dart';

/// 700：链路 B——sherpa_onnx 离线识别引擎（ReazonSpeech k2 v2 ja-en，
/// int8 导出，Apache-2.0；日英双语单模型，simul 选型同款）。
///
/// 模型文件**显式路径**传入（文件名以模型仓库为准，不在此猜）：
/// transducer encoder/decoder/joiner + tokens。集成层负责供给
/// （随包 assets / 首次运行下载），[AsrModelStore] 做齐备校验。
///
/// 识别前首尾各补 0.3s 静音（simul 实测：有效语音从第 0 采样开始时
/// 该模型易吞句首词）。
class SherpaOnnxAsrEngine extends AsrEngine {
  SherpaOnnxAsrEngine._(this._recognizer);

  final sherpa.OfflineRecognizer _recognizer;

  /// 日语/英语识别用（模型无语种参数，双语混识）。
  static const sampleRate = 16000;

  /// 0.3s 静音填充（16 kHz）。
  static const _padSamples = 4800;

  /// 初始化并加载模型（失败抛异常；调用方降级 NullAsrEngine）。
  static Future<SherpaOnnxAsrEngine> open({
    required String encoderPath,
    required String decoderPath,
    required String joinerPath,
    required String tokensPath,
    int numThreads = 2,
  }) async {
    sherpa.initBindings();
    final recognizer = sherpa.OfflineRecognizer(
      sherpa.OfflineRecognizerConfig(
        model: sherpa.OfflineModelConfig(
          transducer: sherpa.OfflineTransducerModelConfig(
            encoder: encoderPath,
            decoder: decoderPath,
            joiner: joinerPath,
          ),
          tokens: tokensPath,
          numThreads: numThreads,
          debug: false,
        ),
      ),
    );
    return SherpaOnnxAsrEngine._(recognizer);
  }

  @override
  Future<String> recognize(List<double> samples) async {
    if (samples.isEmpty) return '';
    final padded = List<double>.filled(samples.length + _padSamples * 2, 0);
    padded.setRange(_padSamples, _padSamples + samples.length, samples);
    final stream = _recognizer.createStream();
    try {
      stream.acceptWaveform(
        samples: Float32List.fromList(padded),
        sampleRate: sampleRate,
      );
      _recognizer.decode(stream);
      return _recognizer.getResult(stream).text.trim();
    } finally {
      stream.free();
    }
  }

  @override
  Future<void> dispose() async {
    _recognizer.free();
  }
}

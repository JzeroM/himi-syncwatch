/// 700：链路 B——ASR 引擎接口（识别一段 16 kHz 单声道 PCM → 文本）。
///
/// 一期接 sherpa_onnx（ReazonSpeech k2 v2 ja-en int8 模型，Apache-2.0）；
/// 接口先把管线（Segmenter → 引擎 → 翻译 → 显示）钉住，引擎实现可插拔。
library;

abstract class AsrEngine {
  /// 识别一段连续语音（16 kHz 单声道，-1..1）；失败抛异常。
  Future<String> recognize(List<double> samples);

  /// 释放模型资源。
  Future<void> dispose() async {}
}

/// 无引擎占位（识别恒空串）——路由到听译但模型未接入时的降级。
class NullAsrEngine extends AsrEngine {

  @override
  Future<String> recognize(List<double> samples) async => '';
}

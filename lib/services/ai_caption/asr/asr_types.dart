/// 700：链路 B（ASR 听译）数据类型。
///
/// 设计参考 simul-subtitle（MIT）`core/`：Segmenter 产 `AsrJob`（一段
/// 连续语音），引擎识别后由控制器产出 `AsrCaptionLine`（草稿/定稿），
/// 最终合成 ASS 显示在正常字幕位置。
library;

/// Segmenter 产出的识别任务：一段连续语音（16 kHz 单声道采样）。
class AsrJob {
  const AsrJob({
    required this.segmentId,
    required this.revision,
    required this.isFinal,
    required this.samples,
    required this.endAtMs,
    this.endOfSpeech = false,
  });

  /// 语音段 id（同一段的草稿/定稿共享）。
  final int segmentId;

  /// 修订号（草稿逐次 +1；定稿为最终号）。
  final int revision;

  /// true = 定稿任务（段落收尾/强制切）；false = 草稿任务（说话中）。
  final bool isFinal;

  /// 16 kHz 单声道 PCM（-1..1）。
  final List<double> samples;

  /// 本任务末样本的采集时刻（毫秒单调钟）。
  final int endAtMs;

  /// 定稿候选（判定机制用；一期恒 false）。
  final bool endOfSpeech;
}

/// 显示行（草稿/定稿 + 可选译文）。
class AsrCaptionLine {
  const AsrCaptionLine({
    required this.segmentId,
    required this.revision,
    required this.text,
    required this.isFinal,
    this.translation,
    required this.startMs,
    required this.endMs,
  });

  final int segmentId;
  final int revision;

  /// ASR 原文（草稿 = 最新识别；定稿 = 确认文本）。
  final String text;

  /// 译文（定稿后异步补；null = 尚未翻译，显示原文）。
  final String? translation;

  final bool isFinal;

  /// 显示窗口（媒体时间轴毫秒）。
  final int startMs;
  final int endMs;

  AsrCaptionLine copyWith({String? translation, bool? isFinal, int? endMs}) =>
      AsrCaptionLine(
        segmentId: segmentId,
        revision: revision,
        text: text,
        translation: translation ?? this.translation,
        isFinal: isFinal ?? this.isFinal,
        startMs: startMs,
        endMs: endMs ?? this.endMs,
      );
}

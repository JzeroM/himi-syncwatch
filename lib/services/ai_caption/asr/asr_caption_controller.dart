import 'dart:async';

import '../ai_caption_settings.dart';
import 'asr_caption_builder.dart';
import 'asr_engine.dart';
import 'asr_types.dart';

/// 700：链路 B——ASR 听译控制器（任务 → 行状态机 → ASS 渲染回调）。
///
/// 行状态机（用户拍板的「草稿灰/定稿白 +『AI 听译』标注」）：
/// - 草稿任务 → 该段草稿行（draft 色，原样识别文本）；
/// - 定稿任务 → 该段定稿行（zh 色原文）→ 异步翻译 → 译文上/原文下；
/// - 显示窗口按媒体时间轴推进：行覆盖「出现 → 最后更新后 [holdMs]」。
///
/// 渲染由 [render] 回调承担（写稳定 .ass + `sub-reload` 节流重载）。
class AsrCaptionController {
  AsrCaptionController({
    required this.engine,
    required this.translateLine,
    required this.positionMs,
    required this.render,
    required this.palette,
    this.bgAlpha = 0.72,
    this.holdMs = 6000,
    this.keepLines = 2,
  });

  final AsrEngine engine;

  /// 逐句翻译入口（`AiTranslator.translateLine` 直接撕方法；null = 不译）。
  final Future<String> Function(String source)? translateLine;

  /// 媒体时间轴时钟（毫秒）。
  final int Function() positionMs;

  /// ASS 渲染出口（每次状态变化调用；调用方自行节流）。
  final void Function(String assText) render;

  final AiCaptionPalette palette;
  final double bgAlpha;
  final int holdMs;
  final int keepLines;

  final Map<int, AsrCaptionLine> _lines = {};
  int _gen = 0;

  /// 消费一个识别任务（草稿/定稿）。
  Future<void> onJob(AsrJob job) async {
    final text = (await engine.recognize(job.samples)).trim();
    if (text.isEmpty && !job.isFinal) return;
    final endMs = positionMs() + holdMs;
    _lines[job.segmentId] = AsrCaptionLine(
      segmentId: job.segmentId,
      revision: job.revision,
      text: text,
      isFinal: job.isFinal,
      startMs: endMs - holdMs < 0 ? 0 : endMs - holdMs,
      endMs: endMs,
    );
    _prune();
    _emit();
    if (job.isFinal && text.isNotEmpty) {
      unawaited(_translate(job.segmentId, text));
    }
  }

  Future<void> _translate(int segmentId, String text) async {
    final t = translateLine;
    if (t == null) return;
    final gen = _gen;
    String out;
    try {
      out = await t(text);
    } catch (_) {
      return; // 翻译失败保持原文
    }
    if (out.trim().isEmpty || gen != _gen) return;
    final cur = _lines[segmentId];
    if (cur == null || !cur.isFinal) return;
    _lines[segmentId] = cur.copyWith(translation: out.trim());
    _emit();
  }

  /// 丢弃过期行（超出 [keepLines] 的旧段）。
  void _prune() {
    if (_lines.length <= keepLines) return;
    final ids = _lines.keys.toList()..sort();
    while (ids.length > keepLines) {
      _lines.remove(ids.removeAt(0));
    }
  }

  /// 重渲染（时钟推进后可主动调：行窗口顺延）。
  void refresh() {
    if (_lines.isEmpty) return;
    _emit();
  }

  /// 清空（停听译/切链路）。
  void clear() {
    _gen++;
    _lines.clear();
    render('');
  }

  void _emit() {
    final ids = _lines.keys.toList()..sort();
    final lines = [for (final id in ids) _lines[id]!];
    render(buildAsrAss(
      lines: lines,
      palette: palette,
      bgAlpha: bgAlpha,
    ));
  }
}

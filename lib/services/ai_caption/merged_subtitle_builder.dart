/// 700：链路 A——「译文在上、原文锚定」合并字幕构建（纯函数，可单测）。
///
/// 布局（用户拍板）：原文行锚定正常字幕位（块底）、译文行挂其上方——
/// libass 对多行事件天然底对齐，块变高只向上长、不挤出屏幕，原文位置
/// 稳定。译文行用配色方案（[AiCaptionPalette]，simul 同款语义）。
///
/// 输入：源字幕（SRT / ASS 文本）+ 逐句译文（逐句译文由翻译客户端批量
/// 输出，行数与 cue 对齐）。输出：标准 ASS 文本（`sub-add` 直接可载）。
library;

import 'ai_caption_settings.dart';
import '../subtitle_shifter.dart';

/// 一条字幕 cue（毫秒时间轴 + 原文）。
class SubtitleCue {
  const SubtitleCue({
    required this.startMs,
    required this.endMs,
    required this.text,
  });

  final int startMs;
  final int endMs;
  final String text;
}

/// 解析源字幕（SRT / ASS）为 cue 列表；纯文本行合并为单 cue 的 text
/// （`\N` 分隔的多行文本保留换行）。
List<SubtitleCue> parseSubtitleCues(String text) {
  if (SubtitleShifter.looksLikeAss(text)) {
    return _parseAss(text);
  }
  return _parseSrt(text);
}

/// 构建合并 ASS：每 cue 一条事件「译文\N原文」（译文在上）。
///
/// [translations] 与 [parseSubtitleCues] 输出一一对应；空译文行回退原文
/// （LLM 失败的句子照常显示）。译文行着色 + 略小字号 + 可选背景块
/// （palette bg + bgAlpha）。
String buildMergedAss({
  required List<SubtitleCue> cues,
  required List<String> translations,
  required AiCaptionPalette palette,
  double bgAlpha = 0.72,
  double transScale = 0.85,
}) {
  final buf = StringBuffer()
    ..writeln('[Script Info]')
    ..writeln('ScriptType: v4.00+')
    ..writeln('PlayResX: 1920')
    ..writeln('PlayResY: 1080')
    ..writeln('WrapStyle: 0')
    ..writeln('ScaledBorderAndShadow: yes')
    ..writeln()
    ..writeln('[V4+ Styles]')
    ..writeln(
        'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, '
        'OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, '
        'ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, '
        'Alignment, MarginL, MarginR, MarginV, Encoding')
    // 原文 style：白色描边（mpv sub-scale 等用户样式照常叠加）。
    ..writeln(
        'Style: Orig,Microsoft YaHei,48,&H00FFFFFF,&H000000FF,&H00000000,'
        '&H80000000,0,0,0,0,100,100,0,0,1,2,1,2,20,20,22,1')
    ..writeln()
    ..writeln('[Events]')
    ..writeln(
        'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, '
        'Effect, Text');
  for (var i = 0; i < cues.length; i++) {
    final cue = cues[i];
    final trans = i < translations.length ? translations[i].trim() : '';
    final origin = cue.text.trim();
    if (origin.isEmpty && trans.isEmpty) continue;
    final zh = assColorBgr(palette.zh);
    // 译文：palette 译文色 + 略小字号（transScale）+ 背景块（palette bg）。
    // 原文：\rOrig 回原文样式（白字描边）。单事件双行 → libass 底对齐：
    // 原文（末行）锚底（正常字幕位），译文挂其上。
    final bg = assColorBgr(palette.bg);
    final bgTrans = (255 * (1 - bgAlpha.clamp(0, 1))).round();
    final transTag = trans.isEmpty
        ? ''
        : '{\\c&H$zh&\\fs${(48 * transScale).round()}'
            '${palette.shadow ? '' : '\\bord0\\shad0'}'
            '\\3c&H000000&\\4c&H$bg&\\4a&H${assHex2(bgTrans)}&'
            '\\bord1.2\\shad0}'
'${escapeAss(trans)}';
    final body = trans.isEmpty
        ? escapeAss(origin)
        : '$transTag\\N{\\rOrig}${escapeAss(origin)}';
    buf.writeln(
        'Dialogue: 0,${assTime(cue.startMs)},${assTime(cue.endMs)},'
        'Orig,,0,0,0,,$body');
  }
  return buf.toString();
}

/// ARGB int → ASS 的 BBGGRR 十六进制（ASS 色序 BGR）。公有：
/// ASR 听译构建器（asr_caption_builder）同用。
String assColorBgr(int argb) {
  final r = (argb >> 16) & 0xFF;
  final g = (argb >> 8) & 0xFF;
  final b = argb & 0xFF;
  return '${assHex2(b)}${assHex2(g)}${assHex2(r)}';
}

String assHex2(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();

/// 转义 ASS 文本段（保留 `\\N` 换行标记——分段转义后重组）。
String escapeAss(String text) => text
    .split('\\N')
    .map((part) => part
        .replaceAll('\\', '\\\\')
        .replaceAll('{', '\\{')
        .replaceAll('}', '\\}'))
    .join('\\N');

String assTime(int ms) {
  final v = ms < 0 ? 0 : ms;
  final h = v ~/ 3600000;
  final m = (v % 3600000) ~/ 60000;
  final s = (v % 60000) ~/ 1000;
  final cs = (v % 1000) ~/ 10;
  return '$h:${m.toString().padLeft(2, '0')}:'
      '${s.toString().padLeft(2, '0')}.${cs.toString().padLeft(2, '0')}';
}

List<SubtitleCue> _parseSrt(String text) {
  final cues = <SubtitleCue>[];
  final blocks = text.split(RegExp(r'\r?\n\s*\r?\n'));
  final timeRe = RegExp(
      r'(\d+):(\d{2}):(\d{2})[,.](\d{1,3})\s*-->\s*(\d+):(\d{2}):(\d{2})[,.](\d{1,3})');
  for (final block in blocks) {
    final lines = block
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trimRight())
        .toList();
    var timeLine = -1;
    for (var i = 0; i < lines.length; i++) {
      if (timeRe.hasMatch(lines[i])) {
        timeLine = i;
        break;
      }
    }
    if (timeLine < 0) continue;
    final m = timeRe.firstMatch(lines[timeLine])!;
    int g(int idx) => int.parse(m.group(idx)!);
    final start =
        g(1) * 3600000 + g(2) * 60000 + g(3) * 1000 + g(4);
    final end = g(5) * 3600000 + g(6) * 60000 + g(7) * 1000 + g(8);
    final text2 = lines
        .sublist(timeLine + 1)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .join('\\N');
    if (text2.isEmpty) continue;
    cues.add(SubtitleCue(startMs: start, endMs: end, text: text2));
  }
  return cues;
}

List<SubtitleCue> _parseAss(String text) {
  final cues = <SubtitleCue>[];
  final lineRe = RegExp(r'^Dialogue:\s*');
  // Dialogue 头：Layer, Start, End, …——时间不在行首，勿锚 ^。
  final timeRe = RegExp(
      r'(\d+):(\d{2}):(\d{2})\.(\d{1,2})\s*,\s*(\d+):(\d{2}):(\d{2})\.(\d{1,2})\s*,');
  for (final raw in text.split(RegExp(r'\r?\n'))) {
    if (!lineRe.hasMatch(raw)) continue;
    final body = raw.replaceFirst(lineRe, '');
    final parts = body.split(',');
    if (parts.length < 10) continue;
    // Text 是第 10 段往后（文本本身可含逗号）。
    final head = parts.sublist(0, 9).join(',');
    final textPart = parts.sublist(9).join(',');
    final m = timeRe.firstMatch(head.trim());
    if (m == null) continue;
    int g(int idx) => int.parse(m.group(idx)!);
    final start =
        g(1) * 3600000 + g(2) * 60000 + g(3) * 1000 + g(4) * 10;
    final end = g(5) * 3600000 + g(6) * 60000 + g(7) * 1000 + g(8) * 10;
    // 剥样式标签/软换行 → 文本。
    var t = textPart
        // 去样式标签；软换行 \n/\h → 空格；硬换行 \N 保留（合并输出同款）。
        .replaceAll(RegExp(r'\{[^}]*\}'), '')
        .replaceAll('\\n', ' ')
        .replaceAll('\\h', ' ')
        .trim();
    if (t.isEmpty) continue;
    cues.add(SubtitleCue(startMs: start, endMs: end, text: t));
  }
  return cues;
}

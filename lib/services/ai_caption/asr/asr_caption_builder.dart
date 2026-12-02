/// 700：链路 B——ASR 听译字幕显示构建（纯函数，可单测）。
///
/// 布局（用户拍板）：ASR 听译字幕放**正常字幕位置**（块底 = 原文/定稿
/// 锚定位，块只向上扩展），带「AI 听译」标注：
/// - **草稿灰**（说话中）：标注 + 草稿文本（palette draft 色）；
/// - **定稿白**（确认后）：标注 + 译文（palette zh 色，略小）+ 原文
///   （palette ja 色）；未翻译完先显原文（zh 色），译文到了再替换。
///
/// 输出标准 ASS（写稳定文件 + `sub-reload` 节流重载；或 `sub-add` 首载）。
library;

import '../ai_caption_settings.dart';
import '../merged_subtitle_builder.dart';
import 'asr_types.dart';

/// 构建 ASR 听译 ASS：[lines] 越新越靠后（最后一行锚底）。
String buildAsrAss({
  required List<AsrCaptionLine> lines,
  required AiCaptionPalette palette,
  double bgAlpha = 0.72,
  double transScale = 0.85,
  String label = 'AI 听译',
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
    ..writeln(
        'Style: Orig,Microsoft YaHei,48,&H00FFFFFF,&H000000FF,&H00000000,'
        '&H80000000,0,0,0,0,100,100,0,0,1,2,1,2,20,20,22,1')
    ..writeln()
    ..writeln('[Events]')
    ..writeln(
        'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, '
        'Effect, Text');

  final stats = assColorBgr(palette.stats);
  final bg = assColorBgr(palette.bg);
  final bgTrans = (255 * (1 - bgAlpha.clamp(0, 1))).round();
  final noShadow = palette.shadow ? '' : '\\bord0\\shad0';
  // 标注 + 背景块（同链路 A 的块样式：palette bg 半透明盒）。
  final head =
      '{\\c&H$stats&\\fs30$noShadow\\3c&H000000&\\4c&H$bg&\\4a&H${assHex2(bgTrans)}&'
      '\\bord1.2\\shad0}「$label」';

  for (final line in lines) {
    final body = line.isFinal
        ? _finalBody(line, palette, transScale, noShadow)
        : _draftBody(line, palette, noShadow);
    buf.writeln(
        'Dialogue: 0,${assTime(line.startMs)},${assTime(line.endMs)},'
        'Orig,,0,0,0,,$head\\N$body');
  }
  return buf.toString();
}

/// 定稿：译文（zh 色略小）在上、原文（ja 色）锚底；无译文先显原文（zh 色）。
String _finalBody(
  AsrCaptionLine line,
  AiCaptionPalette palette,
  double transScale,
  String noShadow,
) {
  final zh = assColorBgr(palette.zh);
  final ja = assColorBgr(palette.ja);
  final trans = (line.translation ?? '').trim();
  final origin = escapeAss(line.text.trim());
  if (trans.isEmpty) {
    return '{\\c&H$zh&\\fs48$noShadow}$origin';
  }
  return '{\\c&H$zh&\\fs${(48 * transScale).round()}$noShadow}'
      '${escapeAss(trans)}{\\rOrig}\\N'
      '{\\c&H$ja&\\fs48$noShadow}$origin';
}

/// 草稿：最新识别文本（draft 色）。
String _draftBody(AsrCaptionLine line, AiCaptionPalette palette,
    String noShadow) {
  final draft = assColorBgr(palette.draft);
  return '{\\c&H$draft&\\fs48$noShadow}${escapeAss(line.text.trim())}';
}

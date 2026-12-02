/// 700：AI 翻译字幕自动路由（纯逻辑，四端共用）。
///
/// 规则（用户拍板）：
/// - 显示中字幕轨 ≠ 目标语言 → **翻译字幕**（译文在上、原文在下）
/// - 显示中字幕轨 = 目标语言 → **无需翻译**
/// - **未选择字幕（有轨但没显示）= 无字幕** → **听译**（ASR，草稿/定稿）
/// - 完全无字幕轨 → **听译**
library;

/// 路由结果。
enum AiCaptionMode {
  /// 有字幕显示且非目标语言 → 字幕轨翻译（译文在上/原文在下）。
  subtitleTranslation,

  /// 字幕显示中即目标语言 → 无需翻译（面板提示）。
  noTranslationNeeded,

  /// 未选择字幕 / 无字幕轨 → ASR 听译（正常字幕位置）。
  asrListening,
}

/// 路由输入（纯数据）。
class AiCaptionRouteInput {
  const AiCaptionRouteInput({
    required this.enabled,
    required this.subtitleVisible,
    required this.hasSubtitleTrack,
    required this.subtitleIsTargetLang,
  });

  /// 「AI 实时翻译」总开关（字幕面板行）。
  final bool enabled;

  /// 字幕是否**正在显示**（含「有轨但没显示」→ false；未选择=无字幕）。
  final bool subtitleVisible;

  /// 是否存在字幕轨（仅用于提示语义；未显示一律走听译）。
  final bool hasSubtitleTrack;

  /// 显示中字幕的语言 = 目标语言（不需要翻译）。
  final bool subtitleIsTargetLang;
}

/// 路由判定（纯函数）。
AiCaptionMode routeAiCaption(AiCaptionRouteInput input) {
  if (!input.enabled) return AiCaptionMode.noTranslationNeeded;
  if (input.subtitleVisible) {
    return input.subtitleIsTargetLang
        ? AiCaptionMode.noTranslationNeeded
        : AiCaptionMode.subtitleTranslation;
  }
  // 未选择字幕（含「有轨但没显示」）= 无字幕 → 听译。
  return AiCaptionMode.asrListening;
}

import 'package:flutter/material.dart';

import 'package:himi_syncwatch/screens/player/widgets/glass_slider_theme.dart';
import 'package:himi_syncwatch/screens/player/widgets/selector_side_panel.dart';
import 'package:himi_syncwatch/screens/player/widgets/style_slider_row.dart';
import 'package:himi_syncwatch/services/ai_caption/ai_caption_settings.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';

/// 字幕样式调节面板：大小 / 位置 / 延迟三行滑杆 + 「恢复默认」。
///
/// 纯参数 widget（不依赖 provider/状态），放进 [SelectorSidePanel] 右侧
/// 浮层；滑杆行为与设置页 `_glassSliderRow` 同款（TV 直接 D-pad 聚焦，
/// 左右键调值）。数值范围/步进集中为静态常量，便于测试与默认值断言。
class SubtitleStylePanel extends StatelessWidget {
  const SubtitleStylePanel({
    super.key,
    required this.scale,
    required this.marginY,
    required this.delayMs,
    required this.onScaleChanged,
    required this.onMarginYChanged,
    required this.onDelayChanged,
    required this.onReset,
    this.aiTranslateEnabled = false,
    this.onAiTranslateChanged,
    this.aiCaptionStatus = '',
    this.paletteId = 'ink',
    this.onPaletteChanged,
    this.delayEnabled = true,
    this.glassEnabled = true,
    this.focusNode,
    this.scrollable = true,
  });

  // ---- 范围与步进 ----
  static const double minScale = 0.5;
  static const double maxScale = 3.0;
  static const double scaleStep = 0.05;
  static const int minMarginY = 0;
  static const int maxMarginY = 200;
  static const int marginStep = 2;
  static const int minDelayMs = -5000;
  static const int maxDelayMs = 5000;
  static const int delayStepMs = 100;

  // ---- 默认值（= mdk 初始化属性）----
  static const double defaultScale = 1.0;
  static const int defaultMarginY = 22;
  static const int defaultDelayMs = 0;

  /// 字幕缩放（mdk `subtitle.scale`）。
  final double scale;

  /// 字幕底部边距 px（mdk `subtitle.margin.y`）。
  final int marginY;

  /// 字幕延迟毫秒（正=晚显示）。
  final int delayMs;

  /// 无任何激活字幕轨时延迟不可调（滑杆禁用）。
  final bool delayEnabled;

  /// 液态玻璃开关（设置页）；false 时滑杆回退纯色观。
  final bool glassEnabled;

  final ValueChanged<double> onScaleChanged;
  final ValueChanged<int> onMarginYChanged;
  final ValueChanged<int> onDelayChanged;
  final VoidCallback onReset;

  /// 【700】AI 实时翻译总开关（字幕面板行；持久化默认关，随时切）。
  final bool aiTranslateEnabled;
  final ValueChanged<bool>? onAiTranslateChanged;

  /// 【700】AI 字幕状态行（「字幕轨翻译 · 就绪」/「翻译中… 12/80」）。
  final String aiCaptionStatus;

  /// 【700】字幕配色方案 id（[AiCaptionPalette.presets]；simul 同款
  /// 五色一体预设，译文/ASR 字幕用）。
  final String paletteId;
  final ValueChanged<String>? onPaletteChanged;

  /// TV 打开面板后精确落焦的控件：第一行（大小）滑杆。
  final FocusNode? focusNode;

  /// true = 自带滚动容器（独立使用）；false = 返回 Column 段落
  /// （组合进 `DisplayAdjustPanel` 的统一 ListView，避免嵌套滚动）。
  final bool scrollable;

  static String formatScale(double v) => '${v.toStringAsFixed(2)}×';

  static String formatMarginY(int v) => '${v}px';

  /// `+0.8s` / `-1.2s` / `0.0s`
  static String formatDelay(int ms) {
    final sign = ms > 0 ? '+' : '';
    return '$sign${(ms / 1000).toStringAsFixed(1)}s';
  }

  Widget _row({
    required String label,
    required String valueText,
    required String valueKey,
    required Widget slider,
  }) =>
      styleSliderRow(
        label: label,
        valueText: valueText,
        valueKey: valueKey,
        slider: slider,
      );

  @override
  Widget build(BuildContext context) {
    final theme = glassSliderTheme(
      thumbRadius: 9,
      overlayRadius: 16,
      glassEnabled: glassEnabled,
    );
    final children = <Widget>[
      // 【700】AI 实时翻译总开关（字幕面板行；随时切、持久化默认关）。
      if (onAiTranslateChanged != null)
        Semantics(
          toggled: aiTranslateEnabled,
          child: InkWell(
            key: const ValueKey('aiTranslateToggle'),
            onTap: () => onAiTranslateChanged!(!aiTranslateEnabled),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'AI 实时翻译',
                      style: TextStyle(
                        fontSize: 14,
                        color: aiTranslateEnabled
                            ? const Color(0xFF7EE0A3)
                            : const Color(0xB3FFFFFF),
                      ),
                    ),
                  ),
                  Switch(
                    value: aiTranslateEnabled,
                    onChanged: onAiTranslateChanged,
                  ),
                ],
              ),
            ),
          ),
        ),
      // 【700】AI 字幕状态行（路由结果/翻译进度）。
      if (onAiTranslateChanged != null && aiCaptionStatus.isNotEmpty)
        Padding(
          key: const ValueKey('aiCaptionStatusText'),
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            aiCaptionStatus,
            style: const TextStyle(fontSize: 11, color: Color(0x99FFFFFF)),
          ),
        ),
      // 【700】字幕配色（simul 同款五色一体预设；译文/听译字幕用）。
      if (onPaletteChanged != null) ...[
        const SizedBox(height: 6),
        const Text(
          '字幕配色',
          style: TextStyle(fontSize: 12, color: Color(0x99FFFFFF)),
        ),
        const SizedBox(height: 6),
        Wrap(
          key: const ValueKey('aiCaptionPaletteWrap'),
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final pal in AiCaptionPalette.presets)
              GestureDetector(
                onTap: () => onPaletteChanged!(pal.id),
                child: Container(
                  key: ValueKey('aiPalette_${pal.id}'),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: pal.id == paletteId
                        ? const Color(0x337EE0A3)
                        : const Color(0x14FFFFFF),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: pal.id == paletteId
                          ? const Color(0xFF7EE0A3)
                          : const Color(0x33FFFFFF),
                      width: pal.id == paletteId ? 2 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: Color(pal.bg),
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: const Color(0x4DFFFFFF)),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '字',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(pal.zh),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        pal.label,
                        style: TextStyle(
                          fontSize: 13,
                          color: pal.id == paletteId
                              ? const Color(0xFF7EE0A3)
                              : const Color(0xB3FFFFFF),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
      ],
      _row(
        label: '大小',
        valueText: formatScale(scale),
        valueKey: 'subtitleStyleScaleValue',
        slider: SliderTheme(
          data: theme,
          child: Slider(
            key: const ValueKey('subtitleStyleScaleSlider'),
            min: minScale,
            max: maxScale,
            divisions: ((maxScale - minScale) / scaleStep).round(),
            value: scale.clamp(minScale, maxScale),
            focusNode: focusNode,
            onChanged: (v) =>
                onScaleChanged(double.parse(v.toStringAsFixed(2))),
          ),
        ),
      ),
      _row(
        label: '位置',
        valueText: formatMarginY(marginY),
        valueKey: 'subtitleStyleMarginValue',
        slider: SliderTheme(
          data: theme,
          child: Slider(
            key: const ValueKey('subtitleStyleMarginSlider'),
            min: minMarginY.toDouble(),
            max: maxMarginY.toDouble(),
            divisions: (maxMarginY - minMarginY) ~/ marginStep,
            value: marginY.clamp(minMarginY, maxMarginY).toDouble(),
            onChanged: (v) => onMarginYChanged(v.round()),
          ),
        ),
      ),
      _row(
        label: '延迟',
        valueText: formatDelay(delayMs),
        valueKey: 'subtitleStyleDelayValue',
        slider: SliderTheme(
          data: theme,
          child: Slider(
            key: const ValueKey('subtitleStyleDelaySlider'),
            min: minDelayMs.toDouble(),
            max: maxDelayMs.toDouble(),
            divisions: (maxDelayMs - minDelayMs) ~/ delayStepMs,
            value: delayMs.clamp(minDelayMs, maxDelayMs).toDouble(),
            onChanged: delayEnabled ? (v) => onDelayChanged(v.round()) : null,
          ),
        ),
      ),
      if (!delayEnabled)
        const Padding(
          padding: EdgeInsets.only(left: 60, top: 4),
          child: Text(
            '当前无激活字幕轨，延迟不可调',
            style: TextStyle(
                fontSize: GlassConfig.playerPanelCaptionSize,
                fontWeight: FontWeight.w500,
                color: GlassConfig.playerPanelTextPrimary),
          ),
        ),
      const Divider(color: GlassConfig.playerPanelDivider, height: 1),
      SideOptionRow(
        label: '恢复默认',
        selected: scale == defaultScale &&
            marginY == defaultMarginY &&
            delayMs == defaultDelayMs,
        onTap: onReset,
      ),
    ];
    if (scrollable) {
      return ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: children,
      );
    }
    // 组合面板：不带滚动与内边距（外层统一容器负责）
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}

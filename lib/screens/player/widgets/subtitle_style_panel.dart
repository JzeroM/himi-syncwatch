import 'package:flutter/material.dart';

import 'package:himi_syncwatch/screens/player/widgets/glass_slider_theme.dart';
import 'package:himi_syncwatch/screens/player/widgets/selector_side_panel.dart';
import 'package:himi_syncwatch/screens/player/widgets/style_slider_row.dart';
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
    this.delayEnabled = true,
    // 766：大小/位置仅文本字幕可调（Erika 位图档置 false），延迟行保留——
    // 0.3.9 引擎级 setSubtitleDelay 对位图同样生效。
    this.styleEnabled = true,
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

  /// false = 隐藏大小/位置两行（位图字幕样式无效），延迟行保留（766）。
  final bool styleEnabled;

  /// 液态玻璃开关（设置页）；false 时滑杆回退纯色观。
  final bool glassEnabled;

  final ValueChanged<double> onScaleChanged;
  final ValueChanged<int> onMarginYChanged;
  final ValueChanged<int> onDelayChanged;
  final VoidCallback onReset;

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
      if (styleEnabled)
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
      if (styleEnabled)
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
            // 大小/位置被隐藏时焦点落延迟行（TV 仅 MDK/MPV，正常不触发）。
            focusNode: styleEnabled ? null : focusNode,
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

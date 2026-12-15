import 'package:flutter/material.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';

/// 795：文字语义色**单点映射**——按主题亮度取 [HimiColors]：
/// 暗色系沿用白系（与暗版完全一致），亮色系切近黑系（高对比可读）。
///
/// 语义分档（承接 N45 灰阶平移档位）：
/// [primary] 主文字/图标 · [secondary] 次文字 · [t75] 淡标 · [t62]
/// · [t54] · [t38] · [t30] · [t24]（弱化态/禁用）。
///
/// 图片上叠字请用 [HimiColors.onMediaPrimary]/[onMediaSecondary]（恒白），
/// 不要走本类（亮色下会变深色导致海报上看不清）。
abstract final class HimiText {
  /// 700（补充 D#8）：卡片区封顶文本缩放——跟随系统字体缩放但钳上限，
  /// 大字体下不撑破固定高度卡片（海报/封面等定高文本区）。
  ///
  /// 系统缩放 ≤ 上限时原样跟随（无障碍仍生效），超上限只封顶。
  static TextScaler clampCardScale(TextScaler base, {double maxScale = 1.15}) {
    final systemScale = base.scale(1.0);
    if (systemScale <= maxScale) return base;
    return TextScaler.linear(maxScale);
  }

  /// 主文字/图标。
  static Color primary(BuildContext context) =>
      HimiColors.of(context).textPrimary;

  /// 次文字。
  static Color secondary(BuildContext context) =>
      HimiColors.of(context).textSecondary;

  /// 淡标。
  static Color t75(BuildContext context) => HimiColors.of(context).textT75;

  /// 三级文字。
  static Color t62(BuildContext context) => HimiColors.of(context).text62;

  /// 弱文字。
  static Color t54(BuildContext context) => HimiColors.of(context).text54;

  /// 更弱。
  static Color t38(BuildContext context) => HimiColors.of(context).text38;

  /// 极弱。
  static Color t30(BuildContext context) => HimiColors.of(context).text30;

  /// 弱化/禁用态。
  static Color t24(BuildContext context) => HimiColors.of(context).text24;
}

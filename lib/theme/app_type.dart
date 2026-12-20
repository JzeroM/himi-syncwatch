import 'package:flutter/material.dart';

/// 全局文字规格（698 N10-B）：字号档 + 字重档 + 行距规范，全 App 一处取值。
///
/// - 碎值已归一（9.5→10、10.5→11、11.5→12、12.5→13…四舍五入取整）——
///   Windows Qt 原生面板的 `font.pixelSize` 只收整数（QML 教训），取整后
///   Flutter 与 QML/ArkTS 面板字号天然对齐；
/// - 新代码一律从这里取值；旧代码大档值（11/12/13/14/15/18）保持不动
///   （观感零变化），逐步收敛；
/// - 数字密集处（评分/年份/分辨率徽章）开 tnum 等宽数字（见
///   [RatingsBadgeRow]/`_MetaRow`），列表滚动数字不跳。
abstract final class AppType {
  /// 微缩标注（角标/极小提示）。
  static const double micro = 10;

  /// 辅助说明（helper/时间戳）。
  static const double caption = 11;

  /// 次级正文（徽章行/次级标签）。
  static const double small = 12;

  /// 正文（简介/元数据/卡片副标题）。
  static const double body = 13;

  /// 强调正文（卡片标题/按钮）。
  static const double emphasis = 15;

  /// 标题（分区标题）。
  static const double title = 18;

  /// 大标题（hero 片名/大数字）。
  static const double display = 24;

  /// 多行正文行距（简介/描述类）：统一 1.5。
  static const double bodyLineHeight = 1.5;

  // ═══════════════════════════════════════════════════════════════
  // 819：字重阶梯 + 大标题光学字距（Apple 风）
  // ═══════════════════════════════════════════════════════════════
  //
  // 大字号必须**收紧**字距才显「贵」：Apple SF / 微软 Segoe 都在 display
  // 档做负 tracking。此前全站大标题字距为 0，视觉松散。小字号保持 0。

  /// 常规正文。
  static const FontWeight weightRegular = FontWeight.w400;

  /// 中等（按钮/强调正文）。
  static const FontWeight weightMedium = FontWeight.w500;

  /// 半粗（卡片标题/分区标题）。
  static const FontWeight weightSemibold = FontWeight.w600;

  /// 粗（页面主标题）。
  static const FontWeight weightBold = FontWeight.w700;

  /// 特粗（819 新增 MiSans Heavy，仅用于首屏/详情/播放器的片名级大标题）。
  static const FontWeight weightHeavy = FontWeight.w900;

  /// 强调正文光学字距（微收）。
  static const double trackingEmphasis = -0.2;

  /// 分区标题光学字距。
  static const double trackingTitle = -0.6;

  /// 大标题（片名级）光学字距。
  static const double trackingDisplay = -1.0;

  /// 819：按字号自动取光学字距（大字号收紧，小字号不动）。
  ///
  /// 供不想逐处挑 tracking 常量的调用点使用：
  /// ≥24px → display，≥18px → title，≥15px → emphasis，其余 0。
  static double opticalTracking(double fontSize) {
    if (fontSize >= 24) return trackingDisplay;
    if (fontSize >= 18) return trackingTitle;
    if (fontSize >= 15) return trackingEmphasis;
    return 0;
  }
}

/// 820：数字排版——全站数字（评分/年份/集号/时长/进度）统一等宽。
///
/// 【为什么需要】比例数字在列表滚动或数值变化时会左右跳动（`1` 比 `8`
/// 窄），等宽数字（tnum）让数值对齐稳定，是细节质感的一部分。
/// 此前 `tabularFigures` 散落在 8 处各自写，收敛到本类单点。
abstract final class HimiNumeric {
  const HimiNumeric._();

  /// 等宽数字（叠在已有 TextStyle 上时用 `copyWith(fontFeatures: ...)`）。
  static const List<FontFeature> figures = [FontFeature.tabularFigures()];

  /// 给任意样式套上等宽数字。
  static TextStyle apply(TextStyle style) => style.copyWith(
        fontFeatures: [
          ...?style.fontFeatures?.where(
            (f) => f.feature != 'tnum',
          ),
          ...figures,
        ],
      );

  /// 常用：数字小标/徽章文字。
  static TextStyle style({
    required double fontSize,
    required Color color,
    FontWeight weight = FontWeight.w500,
    double? letterSpacing,
  }) =>
      TextStyle(
        fontSize: fontSize,
        color: color,
        fontWeight: weight,
        letterSpacing: letterSpacing,
        fontFeatures: figures,
      );
}

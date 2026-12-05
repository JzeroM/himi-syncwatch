import 'package:flutter/material.dart';

import 'package:himi_syncwatch/widgets/glass/glass_config.dart';

/// 播放器控制层「三级磨砂深度」体系（11 玻璃幕布进出配套）。
///
/// 深度自浅到深递进：顶栏 → 底栏 → 弹出面板。三层全部引用 [GlassConfig]
/// 既有玻璃 token（深色系），**不硬编码刺眼白**：
///
/// | 层 | token | 磨砂深度 |
/// |---|---|---|
/// | 顶栏 [topBarTint] | `GlassConfig.barTintSoftOf()` | ≈7% 深色膜 |
/// | 底栏 [bottomBarTint] | `GlassConfig.barTintOf()` | ≈12% 深色膜 |
/// | 弹出面板 [panelTint] | `GlassConfig.playerPanelBase` | 65% 深色磨砂 |
///
/// 弹出面板（`SelectorSidePanel` 等 `GlassContainer(popup: true)`）已内建
/// `GlassConfig.playerPanelBase`，即第三级，无需再叠。
///
/// 动效幅度/时长也收口在此：TV 模式一律减弱（滑移减半、入场缩放变浅）。
class PlayerGlassTiers {
  const PlayerGlassTiers._();

  /// 一级：顶栏磨砂膜（最浅）。
  static Color get topBarTint => GlassConfig.barTintSoftOf();

  /// 二级：底栏磨砂膜（中）。
  static Color get bottomBarTint => GlassConfig.barTintOf();

  /// 三级：弹出面板磨砂（最深；弹层既有基调）。
  static Color get panelTint => GlassConfig.playerPanelBase;

  /// 幕布滑入位移系数（占自身尺寸比例）。
  ///
  /// TV 动效幅度自动减弱：滑移距离约为手机/桌面的一半。
  static double slideExtent({required bool tvMode}) => tvMode ? 0.16 : 0.34;

  /// 幕布进出时长（需求 ~200-250ms easeOut；TV 略短更利落）。
  static Duration curtainDuration({required bool tvMode}) =>
      Duration(milliseconds: tvMode ? 200 : 230);

  /// 入场「缩放淡入」起始缩放（0.92→1.0；TV 幅度减弱到 0.97）。
  static double entranceBeginScale({required bool tvMode}) =>
      tvMode ? 0.97 : 0.92;

  /// 入场「缩放淡入」时长（~250ms）。
  static const Duration entranceDuration = Duration(milliseconds: 250);
}

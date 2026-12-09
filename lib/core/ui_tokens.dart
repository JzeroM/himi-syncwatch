import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import 'package:himi_syncwatch/utils/motion.dart';

/// 703e M5：动效 token——时长/曲线/按压统一常量（全 app 引用此处，
/// 禁散落魔法数；此前 260/300/320ms 混用）。系统「减少动画」时由调用方
/// 经 `Motion.reduced` 短路（无障碍恒优先）。
class UiMotion {
  const UiMotion._();

  /// 按压进入（快落手）。
  static const Duration pressIn = Duration(milliseconds: 60);

  /// 按压回弹。
  static const Duration pressOut = Duration(milliseconds: 140);

  /// 快速反馈（pop / 弹跳）。
  static const Duration quick = Duration(milliseconds: 180);

  /// 基础过渡。
  static const Duration base = Duration(milliseconds: 260);

  /// 舒缓过渡（大件/变形）。
  static const Duration slow = Duration(milliseconds: 400);

  /// 停止后余晃衰减窗（酷安「沉浸光感」）。
  static const Duration settle = Duration(milliseconds: 500);

  /// 滑入（出现，Q 弹）。
  static const Duration slideIn = Duration(milliseconds: 220);

  /// 滑出（隐藏，干脆）。
  static const Duration slideOut = Duration(milliseconds: 180);

  /// 通用缓出。
  static const Curve easeOut = Curves.easeOut;

  /// 弹性回落（pop 弹跳/液态变形）。
  static const Curve springy = Curves.easeOutBack;

  /// 按压缩放量（0.96 = 轻按即缩 4%）。
  static const double pressScale = 0.96;
}

/// 70X：内容页视觉统一 token——4pt 间距体系 + 常用圆角/字号/字重。
///
/// 本轮新建/改造的组件（空状态、Toast、骨架、徽章、Chip、行标题、菜单、
/// TV 焦点环）统一引用本表，不再散落魔数。全站替换不在本轮范围。
class UiTokens {
  const UiTokens._();

  // ═══════════════════════════════════════════════════════════════
  // 间距（4pt 体系：8 / 12 / 16 / 24，另留 4 的最小档）
  // ═══════════════════════════════════════════════════════════════

  /// 最小间隔（图标与文字等紧凑组合）。
  static const double gapXs = 4;

  /// 紧凑间隔。
  static const double gapSm = 8;

  /// 常规间隔（组件内部元素）。
  static const double gapMd = 12;

  /// 区块间隔。
  static const double gapLg = 16;

  /// 大区块间隔。
  static const double gapXl = 24;

  // ═══════════════════════════════════════════════════════════════
  // 首页顶栏胶囊（704+：左右两胶囊共用同一高度基准）
  // ═══════════════════════════════════════════════════════════════

  /// 顶栏胶囊统一高度（左标题胶囊 / 右房间+搜索胶囊）。
  static const double topCapsuleHeight = 44;

  /// 胶囊内图标按钮渲染盒边长（40 + 胶囊上下 2 内距 = 44）。
  static const double topCapsuleButtonSize = 40;

  /// 胶囊内图标尺寸（按钮 40 的 1/2，视觉密度与标题胶囊一致）。
  static const double topCapsuleIconSize = 20;

  /// 717：TV 顶栏图标尺寸——**照手机端比例（搜索比导航项大 2）整体放大**。
  ///
  /// 手机端事实：搜索 20（[topCapsuleIconSize]）、①款导航 18（包内
  /// `GlassTabBar.bottom` 的 iconSize 默认）。TV 是远距离观看，同数值会
  /// 显著偏小，按约 1.3 倍放大：搜索 26 / 导航 23，保留「搜索略大」的
  /// 主次关系。
  ///
  /// 【清晰度】素材 512×512，`cacheWidth = 显示宽 × dpr`（见
  /// [cacheWidthFor]）——TV dpr 通常 1.0~2.0，26px 只需 26~52 物理像素，
  /// 仍是**大幅缩小**采样，无锯齿风险（缩放比远高于手机端的 20×3=60）。
  static const double tvTopSearchIconSize = 26;
  static const double tvTopNavIconSize = 23;

  /// 导航选中态/组件图标主题色回退（705）：未设主题色时的薄荷绿。
  static const Color navFallbackAccent = Color(0xFF86E3D6);

  /// 705：选中态图标颜色**跟随主题色**（外观页「主题色」），未设回薄荷绿。
  /// 五个导航面（①玻璃水滴/②流体/③悬浮方块/桌面侧栏/TV 顶栏）统一走此口。
  static Color navAccent(int? themeColorValue) =>
      themeColorValue != null ? Color(themeColorValue) : navFallbackAccent;

  // ═══════════════════════════════════════════════════════════════
  // 圆角
  // ═══════════════════════════════════════════════════════════════

  /// 小圆角（徽章/小块）。
  static const double radiusSm = 8;

  /// 中圆角（卡片/面板）。
  static const double radiusMd = 12;

  /// 大圆角（浮层菜单/弹层）。
  static const double radiusLg = 18;

  /// 胶囊圆角（任何高度自动收成半圆端）。
  static const double radiusPill = 999;

  // ═══════════════════════════════════════════════════════════════
  // 字号 / 字重（层次：正文 < 标题，辅助 < 正文）
  // ═══════════════════════════════════════════════════════════════

  /// 辅助/徽章字号。
  static const double fontCaption = 12;

  /// 正文字号。
  static const double fontBody = 14;

  /// 行标题/空状态标题字号。
  static const double fontTitle = 18;

  /// 正文字重。
  static const FontWeight weightBody = FontWeight.w500;

  /// 强调字重（按钮文字/徽章）。
  static const FontWeight weightEmphasis = FontWeight.w600;

  /// 标题字重（与「更多」等辅助文字拉开层次）。
  static const FontWeight weightTitle = FontWeight.w800;

  // ═══════════════════════════════════════════════════════════════
  // 选中态统一语言（#10）：主题色描边 + 勾角标
  // ═══════════════════════════════════════════════════════════════

  /// 选中描边宽。
  static const double selectedBorderWidth = 2;

  /// 选中勾角标直径。
  static const double selectedBadgeSize = 22;

  // ═══════════════════════════════════════════════════════════════
  // 危险操作色系（#8）：菜单删除类红字 + 红色微底
  // ═══════════════════════════════════════════════════════════════

  /// 危险文字/图标红（暗底可读、不刺眼）。
  static const Color dangerColor = Color(0xFFFF7A7A);

  /// 危险行底色（红 12% 微底）。
  static const Color dangerTint = Color(0x1FFF7A7A);

  /// 深色底分组隔断线（白 12%，0.5~1dp）。
  static const Color dividerColor = Color(0x1FFFFFFF);
}

/// 70X：循环动效（悬浮/呼吸等**无限循环**）统一准入口。
///
/// 【为什么需要】`pumpAndSettle` 遇无限循环动画会超时失败，全站大量
/// 测试在组件常驻时 settle；悬浮/呼吸这类装饰循环若在 widget 测试里
/// 照常跑会拖垮基线。因此循环动效统一走这里判：
/// - 系统「减少动画」→ 静止（无障碍，硬要求）；
/// - widget 测试环境（`FLUTTER_TEST`）→ 静止（有限动画不受影响）；
/// - [debugEnableLoops] 测试可强制开启验证动画本身。
class UiLoop {
  const UiLoop._();

  /// 测试强制开启循环动效（验证动画用；用完记得复位）。
  @visibleForTesting
  static bool debugEnableLoops = false;

  /// 是否处于 flutter widget 测试环境。
  static bool get inWidgetTest =>
      Platform.environment.containsKey('FLUTTER_TEST');

  /// 循环动效是否允许运行（「减少动画」无障碍恒优先于一切）。
  static bool allowed(BuildContext context) =>
      !Motion.reduced(context) && (debugEnableLoops || !inWidgetTest);
}

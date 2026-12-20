import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/himi_colors.dart';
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
  /// 【718 修正】光放大盒尺寸治不了「搜索突兀 / 其余偏小」——六张 PNG 的
  /// **墨迹占比各不相同（60.2%~71.7%）**，盒子同比例放大后差距原样保留
  /// （实测新旧实际墨迹 3.2px 差 → 仍 2.5px）。改为按**墨迹反算盒尺寸**，
  /// 见 [tvIconSizeFor] / [tvTopIconInkFraction]。
  static const double tvTopSearchIconSize = 26;
  static const double tvTopNavIconSize = 23;

  /// 718：TV 顶栏图标**目标墨迹**（最长边，逻辑像素）。
  ///
  /// 18 = 粗线实心图标（导航项）的目标；搜索单独用
  /// [tvTopSearchInkTarget]。
  static const double tvTopIconInkTarget = 18.0;

  /// 720：搜索图标的**独立目标墨迹**（18px，与导航等大）。
  ///
  /// 【720 真因修正】719 降到 16 是对着假象的过度纠正：真机「搜索还是
  /// 大」的真因是 MediaSearchButton 的 `SizedBox(44)` **紧约束**把
  /// TintableIcon 的 size 钳死成 44 盒（size 是死代码，716~719 四轮
  /// 微调对搜索全部无效）。紧约束修复后恢复墨迹等大 18px，轮廓跨度
  /// 与导航齐平。保留独立常量作为搜索的微调旋钮——真机若仍差一口气，
  /// ±1px 即可，且从此真的会生效。
  static const double tvTopSearchInkTarget = 18.0;

  /// 718：图标素材**墨迹占比**（描边内容最长边 ÷ 512 画布边长）。
  ///
  /// 由 PIL 实测 assets/icons/nav/*.png 的 alpha>32 包围盒得出；守卫
  /// test/widgets/tv_icon_ink_718_test.dart 用真实 PNG 重算，素材被替换即红。
  static const Map<String, double> tvTopIconInkFraction = {
    'assets/icons/nav/search.png': 0.717,
    'assets/icons/nav/nav_home_outline.png': 0.676,
    'assets/icons/nav/nav_home_selected.png': 0.602,
    'assets/icons/nav/nav_favorite_outline.png': 0.699,
    'assets/icons/nav/nav_favorite_selected.png': 0.664,
    'assets/icons/nav/nav_agora_outline.png': 0.750,
    'assets/icons/nav/nav_agora_selected.png': 0.746,
    'assets/icons/nav/nav_resources_outline.png': 0.684,
    'assets/icons/nav/nav_resources_selected.png': 0.684,
    'assets/icons/nav/nav_settings_outline.png': 0.648,
    'assets/icons/nav/nav_settings_selected.png': 0.668,
    // 784：房间双形态自绘图标（用户交付，PIL 实测 0.713/0.713）。
    'assets/icons/nav/nav_room_outline.png': 0.713,
    'assets/icons/nav/nav_room_selected.png': 0.713,
  };

  /// 718/720：按墨迹反算图标盒尺寸 = 目标墨迹 ÷ 墨迹占比（向上取整）。
  ///
  /// 搜索用 [tvTopSearchInkTarget]（独立微调旋钮，720 起与导航同为 18
  /// 等大），其余用 [tvTopIconInkTarget]。查不到表项时退回 [tvTopNavIconSize]。
  static double tvIconSizeFor(String asset) {
    final frac = tvTopIconInkFraction[asset];
    if (frac == null || frac <= 0) return tvTopNavIconSize;
    final target = asset.endsWith('/search.png')
        ? tvTopSearchInkTarget
        : tvTopIconInkTarget;
    return (target / frac).ceilToDouble();
  }

  /// 755：默认主题色（**紫色**，拍板）——未设主题色时全应用回退的单一
  /// 来源（seed / 导航选中态 / 焦点反馈统一引用）。
  static const Color defaultThemeColor = Color(0xFF8B5CF6);

  /// 导航选中态/组件图标主题色回退：未设主题色时 = 默认主题色（紫）。
  static const Color navFallbackAccent = defaultThemeColor;

  /// 705：选中态图标颜色**跟随主题色**（外观页「主题色」），未设回默认紫。
  /// 五个导航面（①玻璃水滴/②流体/③悬浮方块/桌面侧栏/TV 顶栏）统一走此口。
  static Color navAccent(int? themeColorValue) =>
      themeColorValue != null ? Color(themeColorValue) : navFallbackAccent;

  // ═══════════════════════════════════════════════════════════════
  // 圆角（819 Apple 风六档：收敛全站 13 种散值）
  // ═══════════════════════════════════════════════════════════════

  /// 超小圆角（细徽章/图标底）。
  static const double radiusXs = 6;

  /// 小圆角（徽章/小块）。
  static const double radiusSm = 10;

  /// 中圆角（卡片/面板）。
  static const double radiusMd = 14;

  /// 大圆角（浮层菜单/弹层）。
  static const double radiusLg = 20;

  /// 特大圆角（模态/大图容器/抽屉）。
  static const double radiusXl = 28;

  /// 胶囊圆角（任何高度自动收成半圆端）。
  static const double radiusPill = 999;

  /// 819：极细描边宽度（Apple 风「hairline」——卡片/面板 1 逻辑像素分隔）。
  static const double hairline = 1;

  /// 820：焦点描边宽度（TV 遥控/键盘焦点环；2px 比 3px 更精致）。
  static const double focusBorderWidth = 2;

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

/// 819：阴影阶梯（Apple 风——克制、大扩散、低不透明）。
///
/// 【为什么需要】此前全站 `BoxShadow` 各自写死 alpha/blur/offset，卡片层次
/// 不统一：暗色下显灰、亮色下显脏。收敛为四档，按「静置 / 悬停 / 浮层 /
/// 模态」语义取值，亮暗各自一套：
///
/// - 暗色：纯黑低 alpha（叠加在白 6% 描边上，靠描边定界而非黑影）；
/// - 亮色：中性灰低 alpha（避免纯黑显脏，Apple 亮色也用偏冷灰）。
///
/// 用法：`boxShadow: UiShadow.of(context, Elevation.card)`。
enum Elevation {
  /// 静置卡片（海报/列表卡）。
  card,

  /// 悬停/按压后的卡片（上浮态）。
  cardHover,

  /// 浮层（菜单/浮窗/气泡）。
  overlay,

  /// 模态（全屏弹层/抽屉/对话框）。
  modal,
}

abstract final class UiShadow {
  const UiShadow._();

  // ── 暗色（纯黑，低 alpha + 大扩散） ──
  static const List<BoxShadow> _darkCard = [
    BoxShadow(color: Color(0x1A000000), blurRadius: 8, offset: Offset(0, 2)),
  ];
  static const List<BoxShadow> _darkCardHover = [
    BoxShadow(color: Color(0x2E000000), blurRadius: 20, offset: Offset(0, 8)),
  ];
  static const List<BoxShadow> _darkOverlay = [
    BoxShadow(color: Color(0x3D000000), blurRadius: 32, offset: Offset(0, 12)),
  ];
  static const List<BoxShadow> _darkModal = [
    BoxShadow(color: Color(0x52000000), blurRadius: 48, offset: Offset(0, 20)),
  ];

  // ── 亮色（中性冷灰，避免纯黑） ──
  static const List<BoxShadow> _lightCard = [
    BoxShadow(color: Color(0x120C1420), blurRadius: 8, offset: Offset(0, 2)),
  ];
  static const List<BoxShadow> _lightCardHover = [
    BoxShadow(color: Color(0x1F0C1420), blurRadius: 20, offset: Offset(0, 8)),
  ];
  static const List<BoxShadow> _lightOverlay = [
    BoxShadow(color: Color(0x290C1420), blurRadius: 32, offset: Offset(0, 12)),
  ];
  static const List<BoxShadow> _lightModal = [
    BoxShadow(color: Color(0x380C1420), blurRadius: 48, offset: Offset(0, 20)),
  ];

  /// 取当前主题下的阴影列表（空列表 = 不投影）。
  static List<BoxShadow> of(BuildContext context, Elevation e) {
    final dark = HimiColors.of(context).isDark;
    return switch (e) {
      Elevation.card => dark ? _darkCard : _lightCard,
      Elevation.cardHover => dark ? _darkCardHover : _lightCardHover,
      Elevation.overlay => dark ? _darkOverlay : _lightOverlay,
      Elevation.modal => dark ? _darkModal : _lightModal,
    };
  }

  /// 819：卡片统一描边色（Apple 风 hairline：暗色白 6% / 亮色黑 5%）。
  static Color hairlineColor(BuildContext context) =>
      HimiColors.of(context).isDark
          ? const Color(0x0FFFFFFF)
          : const Color(0x0D000000);

  /// 819：卡片悬停态描边提亮（暗色白 10% / 亮色黑 8%）。
  static Color hairlineColorHover(BuildContext context) =>
      HimiColors.of(context).isDark
          ? const Color(0x1AFFFFFF)
          : const Color(0x14000000);
}

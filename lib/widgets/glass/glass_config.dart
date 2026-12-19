import 'dart:ui';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';

/// 液态玻璃视觉参数与布局预留量。
///
/// 保真度 A 近似方案：背景模糊 + 饱和增强 + 半透明着色 + 高光描边，
/// 不做真实折射着色器，保证中低端设备可用。
class GlassConfig {
  const GlassConfig._();

  /// 背景模糊半径（逻辑像素）。
  static const double blurSigma = 20;

  // ═══════════════════════════════════════════════════════════════
  // 819：玻璃分级（近景 / 中景 / 远景）
  // ═══════════════════════════════════════════════════════════════
  //
  // 此前全站只有一档 blurSigma=20，顶栏胶囊与全屏弹层「一样糊」，空间层次
  // 出不来。按 Apple 风「近处轻、远处重」分三档：
  // - [GlassTier.near] 小控件（胶囊按钮/徽章/悬浮操作条）：模糊轻，前景清晰；
  // - [GlassTier.mid]  常规面板/浮层（现状 20，零回归）；
  // - [GlassTier.far]  全屏弹层/抽屉/模态遮罩：模糊重，前景明确「浮在上面」。
  //
  // 【注意】`GlassContainer` 未显式传 tier 时默认 [GlassTier.mid]（与旧观感
  // 完全一致），只有刻意分级的调用点会变——升级零视觉回归。

  /// 按档位取模糊 sigma。
  static double sigmaOf(GlassTier tier) => switch (tier) {
        GlassTier.near => 12,
        GlassTier.mid => blurSigma,
        GlassTier.far => 32,
      };

  /// 按档位取模糊 + 饱和合成滤镜。
  static ImageFilter filterOf(GlassTier tier, {double sat = saturation}) =>
      filter(sigma: sigmaOf(tier), sat: sat);

  /// 模糊后叠加的饱和度增强系数。
  static const double saturation = 1.6;

  /// 面板着色（底部导航胶囊 / 顶栏胶囊 / 浮动底栏），约 12% 以求透亮。
  static const Color panelTint = Color(0x1F1A1D23);

  /// 页面顶栏着色（渐变上深下浅）。
  static const Color barTint = Color(0x1F1A1D23);
  static const Color barTintSoft = Color(0x121A1D23);

  /// iOS(Impeller) 专用更淡着色：包内已走 GlassBodyMode.clear，本层 tint 再
  /// 压到约 5% → 背景更透（12% 深色膜是 iOS 看着「不透」的主因）。
  static const Color panelTintIos = Color(0x0D1A1D23);
  static const Color barTintIos = Color(0x0D1A1D23);
  static const Color barTintSoftIos = Color(0x081A1D23);

  /// 面板着色（按平台）：iOS 用更淡的 [panelTintIos]。
  static Color panelTintOf() =>
      defaultTargetPlatform == TargetPlatform.iOS ? panelTintIos : panelTint;

  /// 顶栏着色（按平台）。
  static Color barTintOf() =>
      defaultTargetPlatform == TargetPlatform.iOS ? barTintIos : barTint;

  static Color barTintSoftOf() => defaultTargetPlatform == TargetPlatform.iOS
      ? barTintSoftIos
      : barTintSoft;

  /// 面板（GlassContainer）关闭玻璃后的半透明着色底（约 90% 透明，
  /// 仅 10% 深色膜，无模糊/折射；配合 rimColor 白描边定界）。
  /// 顶栏 GlassBackdrop 例外：关闭后仍保留普通磨砂模糊。
  static const Color fallbackColor = Color(0x1A1A1D23);

  /// 弹层（操作面板/底部 sheet）着色：94% 不透明深色膜——弹层需压住
  /// 背景内容保证可读，不随全局降级改淡。
  static const Color popupTint = Color(0xF01A1D23);

  /// 弹层关闭玻璃后的降级底（与 [popupTint] 同值，保持 94% 不透明）。
  static const Color popupFallback = Color(0xF01A1D23);

  /// 高光描边基色（约 30% 白）。
  static const Color rimColor = Color(0x4DFFFFFF);

  /// 内侧高光渐变（顶部更亮，底部渐隐）。
  static const Color highlightTop = Color(0xB3FFFFFF);
  static const Color highlightBottom = Color(0x00FFFFFF);

  /// 玻璃厚度暗线（外亮线内侧的 0.5px 折射暗边）。
  static const Color innerRimColor = Color(0x33000000);

  /// 悬浮投影（让玻璃面板与背景产生距离感，轻量不压画面）。
  static const List<BoxShadow> panelShadow = [
    BoxShadow(
      color: Color(0x4A000000),
      blurRadius: 16,
      offset: Offset(0, 6),
    ),
  ];

  /// 底部导航在每个标签页内容区预留的高度（不含安全区）。
  static const double shellBottomReserve = 96;

  // ═══════════════════════════════════════════════════════════════
  // 播放器弹层专用「深色磨砂」调色板
  // ═══════════════════════════════════════════════════════════════
  //
  // 【范围铁律】仅播放器内的弹出面板（右侧侧栏 / 解码 popover /
  // 片头片尾卡）使用；顶栏、底栏、手势提示胶囊、以及 App 其他页面
  // （设置页、缓存页、更新弹窗）**一律沿用上面的深色玻璃常量**。
  //
  // 因此这里**不修改** panelTint / popupTint / fallbackColor 等既有
  // 常量（`test/native_player_layout_test.dart` 有断言锁死 panelTint
  // 仍为 0x1F1A1D23），只维护播放器弹层专用的一组。

  /// 播放器弹层**深色磨砂**基色（65% 不透明）。
  ///
  /// 587 由 585 纯白 → 586 暖白 → 改深色：暖白即使压到 55% 仍是「一块亮
  /// 板」，暗场景下与视频亮度差过大、弹层出现瞬间刺眼，且把磨砂完全盖死。
  /// 深色磨砂（近黑 + 65%）与顶/底栏同族，视频透过模糊层流动可见，
  /// 白字在任意画面（极亮/极暗）都稳。
  static const Color playerPanelBase = Color(0xA61A1D23);

  /// 播放器弹层竖向渐变（顶部提亮 → 基色 → 底部略透 = 菲涅尔高光近似）。
  static const Color playerPanelTop = Color(0xB31A1D23);
  static const Color playerPanelBottom = Color(0x991A1D23);

  /// 深色玻璃定界描边（白 20%；深底必须靠**亮**边才有「玻璃厚度」感）。
  static const Color playerPanelRim = Color(0x33FFFFFF);

  /// 播放器弹层投影（深色面板靠投影与视频分离）。
  static const List<BoxShadow> playerPanelShadow = [
    BoxShadow(
      color: Color(0x66000000),
      blurRadius: 24,
      offset: Offset(0, 8),
    ),
  ];

  /// 面板文字（586 起**取消三色分级**，只留两级）：
  /// - 主：正文一律纯白 [playerPanelTextPrimary]（选项行不再用强调色）；
  /// - 次：说明/占位白 70% [playerPanelTextSecondary]。
  ///
  /// [playerPanelTextTertiary] 保留为别名（历史调用点仍在用），值与次同级，
  /// 避免同一面板里出现三种灰度。
  static const Color playerPanelTextPrimary = Color(0xFFFFFFFF);
  static const Color playerPanelTextSecondary = Color(0xB3FFFFFF);
  static const Color playerPanelTextTertiary = Color(0xB3FFFFFF);

  /// 深色底分隔线（白 12%，0.5dp）。
  static const Color playerPanelDivider = Color(0x1FFFFFFF);

  /// 播放器弹层统一排版（586）：标题 15/w600、正文 14/w500、说明 12/w500。
  ///
  /// 三端逐值对齐（安卓 `NPTheme.PANEL_*` / 鸿蒙 `NativePlayerPanel.PANEL_*`），
  /// 任一改动必须三处同步（`test/native_player_layout_test.dart` 有断言）。
  static const double playerPanelTitleSize = 15;
  static const double playerPanelTitleWeight = 600;
  static const double playerPanelBodySize = 14;
  static const double playerPanelBodyWeight = 500;
  static const double playerPanelCaptionSize = 12;
  static const double playerPanelCaptionWeight = 500;

  /// 深色选中行底色（强调色 20%）——文字恒白，选中只靠行底 + 对勾表达。
  static const Color playerPanelSelectedBg = Color(0x336366F1);

  /// 深色滑杆：轨道（白 24%）/ 已播（强调色）/ 拇指（纯白 + 微投影）。
  static const Color playerPanelTrackInactive = Color(0x3DFFFFFF);
  static const Color playerPanelThumb = Color(0xFFFFFFFF);

  /// 模糊 + 饱和增强合成滤镜。
  static ImageFilter filter({
    double sigma = blurSigma,
    double sat = saturation,
  }) {
    return ImageFilter.compose(
      outer: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      inner: ColorFilter.matrix(saturationMatrix(sat)),
    );
  }

  /// 标准饱和度矩阵（4x5，行主序）。
  static List<double> saturationMatrix(double s) {
    return <double>[
      0.213 + 0.787 * s,
      0.715 - 0.715 * s,
      0.072 - 0.072 * s,
      0,
      0,
      0.213 - 0.213 * s,
      0.715 + 0.285 * s,
      0.072 - 0.072 * s,
      0,
      0,
      0.213 - 0.213 * s,
      0.715 - 0.715 * s,
      0.072 + 0.928 * s,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ];
  }

  /// 顶栏玻璃下方内容的起始纵向位置（需配合 extendBodyBehindAppBar）。
  static double topInsetOf(BuildContext context) {
    return MediaQuery.of(context).padding.top + kToolbarHeight + 8;
  }

  /// 725：按**该页自定义顶栏高度**算内容起始（替代各页手写 viewPadding）。
  ///
  /// 必须用 `MediaQuery.paddingOf`（= 引擎 `view.padding`）——AppBar 的
  /// status bar 内缩同源；而 `viewPadding` 在安卓 edge-to-edge 下实测为 0
  /// （与 padding 是两个独立引擎值），用它会让 body 少算状态栏高度 → 顶栏
  /// 压住首内容（722/723「加了 +8 仍重叠」的真因）。
  ///
  /// ⚠️ 只能在 **Scaffold 之上**的 context 调用（如 build 方法里的
  /// `context`）。此时 `padding.top` 只含状态栏高度，需再补 `barHeight`。
  /// 若在 **Scaffold body 内部**调用，`padding.top` 已被 Scaffold 补成
  /// `AppBar` 底边（含顶栏高），再补 `barHeight` 会**双重计算**、把内容
  /// 压到顶栏下方 ~barHeight 处——这种场景请改用 [bodyTopInsetOf]。
  static double topInsetFor(BuildContext context, double barHeight) {
    return MediaQuery.paddingOf(context).top + barHeight + 8;
  }

  /// 729：**Scaffold body 内部** context 的内容起始（extendBodyBehindAppBar）。
  ///
  /// body 里 `MediaQuery.padding.top` 已等于 AppBar 底边（状态栏 + 顶栏高，
  /// 由 Scaffold 自动补），因此只需再留 8px 缓冲，**不能**再加顶栏常量。
  /// 背景：settings/agora 在 `body: LayoutBuilder(builder:(context,_)=>…)`
  /// 里误用 `topInsetFor(context, barHeight)` → padding.top(含顶栏) + 顶栏
  /// 再加一次 → 内容整体下移一整条顶栏高（agora 书笔被顶到底部导航栏、
  /// 设置页顶部出现大段空白）。
  static double bodyTopInsetOf(BuildContext context) {
    return MediaQuery.paddingOf(context).top + 8;
  }

  /// 标签页内容区底部预留（含安全区，viewPadding 不受 removePadding 影响）。
  static double bottomReserveOf(BuildContext context) {
    return shellBottomReserve + MediaQuery.viewPaddingOf(context).bottom;
  }
}

/// 819：玻璃层级（近景 / 中景 / 远景）。
///
/// 语义见 [GlassConfig.sigmaOf]。默认 [mid]，与升级前观感一致。
enum GlassTier {
  /// 小控件（胶囊按钮 / 徽章 / 悬浮操作条）：模糊轻，前景清晰。
  near,

  /// 常规面板 / 浮层（默认，等于旧行为）。
  mid,

  /// 全屏弹层 / 抽屉 / 模态：模糊重，层次明确。
  far,
}

import 'package:flutter/material.dart';

/// 795：全站语义色板——**暗色系 / 亮色系** 两套独立配色。
///
/// 规则：
/// - 暗色 [dark] 与既有视觉完全一致（零回归）；
/// - 亮色 [light] 采用浅灰蓝页底 + 高不透明度白色面板 + 近黑文字，
///   所有承载信息的文字与表面对比度 ≥ 4.5:1（见对比度单测）；
/// - 图片上叠字（海报/轮播/详情 hero/播放器）仍用 [onMediaPrimary] 等
///   恒白常量，不跟主题走。
class HimiColors {
  const HimiColors({
    required this.isDark,
    required this.pageBg,
    required this.panelBg,
    required this.popupBg,
    required this.cardBg,
    required this.inputFill,
    required this.border,
    required this.divider,
    required this.shadow,
    required this.glassTint,
    required this.glassTintSoft,
    required this.glassRim,
    required this.glassHighlightTop,
    required this.glassHighlightBottom,
    required this.glassInnerRim,
    required this.cardVeil,
    required this.textPrimary,
    required this.textSecondary,
    required this.textT75,
    required this.text62,
    required this.text54,
    required this.text38,
    required this.text30,
    required this.text24,
    required this.iconMuted,
    required this.navIndicator,
    required this.fallbackColor,
  });

  final bool isDark;

  /// 页面/主题 scaffold 底色。
  final Color pageBg;

  /// 玻璃面板默认着色（顶栏/胶囊/面板）。
  final Color panelBg;

  /// 弹层/底部 sheet 高不透明度底色。
  final Color popupBg;

  /// 实心卡片底（设置行/统计卡/列表卡）。
  final Color cardBg;

  /// 输入框/搜索框填充。
  final Color inputFill;

  /// 通用描边。
  final Color border;

  /// 分割线。
  final Color divider;

  /// 浮层投影色。
  final Color shadow;

  /// 玻璃默认着色（GlassContainer 默认 tint）。
  final Color glassTint;

  /// 玻璃顶栏/次级着色。
  final Color glassTintSoft;

  /// 玻璃外圈高光描边。
  final Color glassRim;

  /// 玻璃内高光渐变（上/下）。
  final Color glassHighlightTop;
  final Color glassHighlightBottom;

  /// 玻璃内圈暗线。
  final Color glassInnerRim;

  /// 卡片浮起纱（暗色白纱提亮 / 亮色透明不叠加）。
  final Color cardVeil;

  final Color textPrimary;
  final Color textSecondary;
  final Color textT75;
  final Color text62;
  final Color text54;
  final Color text38;
  final Color text30;
  final Color text24;

  /// 非强调图标/次要图标色。
  final Color iconMuted;

  /// 导航选中指示底。
  final Color navIndicator;

  /// 关闭玻璃时的降级底色。
  final Color fallbackColor;

  /// 图片上叠字（不跟主题，恒白 + 投影/压罩兜底）。
  /// 801：首页胶囊/房间面板/搜索提示/服务器菜单在亮色浅玻璃上的
  /// 原型白色前景（纯白；不加深色膜/描边/投影）。
  static const Color onGlassPrimary = Colors.white;
  static const Color onGlassSecondary = Color(0xB3FFFFFF);
  static const Color onGlassMuted = Color(0x8AFFFFFF);
  static const Color onGlassInactiveIcon = Colors.white;
  static const Color onGlassDivider = Color(0x38FFFFFF);

  static const Color onMediaPrimary = Colors.white;
  static const Color onMediaSecondary = Color(0xB3FFFFFF);
  static const Color onMediaMuted = Color(0x8AFFFFFF);

  static final HimiColors dark = HimiColors(
    isDark: true,
    pageBg: Color(0xFF0F1116),
    panelBg: Color(0x1A1A1D23),
    popupBg: Color(0xF01A1D23),
    cardBg: Color(0x14FFFFFF),
    inputFill: Color(0x14FFFFFF),
    border: Color(0x4DFFFFFF),
    divider: Color(0x1FFFFFFF),
    shadow: Color(0x4A000000),
    // 799：暗色玻璃/胶囊也再透一档（12%→8% / 顶栏 7%→5%），与亮色同级。
    glassTint: Color(0x141A1D23),
    glassTintSoft: Color(0x0D1A1D23),
    glassRim: Color(0x4DFFFFFF),
    glassHighlightTop: Color(0xB3FFFFFF),
    glassHighlightBottom: Color(0x00FFFFFF),
    glassInnerRim: Color(0x33000000),
    cardVeil: Color(0x0FFFFFFF),
    textPrimary: Colors.white,
    textSecondary: Colors.white.withValues(alpha: 0.70),
    textT75: Colors.white.withValues(alpha: 0.75),
    text62: Colors.white.withValues(alpha: 0.62),
    text54: Colors.white.withValues(alpha: 0.54),
    text38: Colors.white.withValues(alpha: 0.38),
    text30: Colors.white.withValues(alpha: 0.30),
    text24: Colors.white.withValues(alpha: 0.24),
    iconMuted: Colors.white.withValues(alpha: 0.62),
    navIndicator: Color(0x33FFFFFF),
    fallbackColor: Color(0x1A1A1D23),
  );

  static const HimiColors light = HimiColors(
    isDark: false,
    pageBg: Color(0xFFD3E2F6),
    // 802：玻璃加回「体感」（801 过透）——胶囊/玻璃 12% / 顶栏 8% /
    // 下拉控件 12% / 降级 14%；玻璃卡片 16%；弹层 popupBg 保持 ~95%。
    panelBg: Color(0x1FFFFFFF),
    popupBg: Color(0xF2FFFFFF),
    cardBg: Color(0x29FFFFFF),
    inputFill: Color(0xFFF2F4F9),
    border: Color(0xE6A9B6CA),
    divider: Color(0xFFD9DFEA),
    shadow: Color(0x2E000000),
    glassTint: Color(0x1FFFFFFF),
    glassTintSoft: Color(0x14FFFFFF),
    glassRim: Color(0xCCFFFFFF),
    glassHighlightTop: Color(0xCCFFFFFF),
    glassHighlightBottom: Color(0x00FFFFFF),
    glassInnerRim: Color(0x14000000),
    cardVeil: Color(0x00000000),
    // 801：背景压暗后深字再加深（新最暗氛围原底仍 ≥4.5:1）。
    textPrimary: Color(0xFF010203),
    textSecondary: Color(0xFF080B10),
    textT75: Color(0xFF04060A),
    text62: Color(0xFF0B0F15),
    text54: Color(0xFF0E1319),
    text38: Color(0xFF11171E),
    text30: Color(0xFF2A323C),
    text24: Color(0xFF444C56),
    iconMuted: Color(0xFF0E1319),
    navIndicator: Color(0xCCFFFFFF),
    fallbackColor: Color(0x24FFFFFF),
  );

  /// 按当前主题亮度取色板（支持 [HimiBrightnessScope] 局部强制暗色——
  /// 播放器/房间等视频场景恒暗，不受亮色系影响）。
  static HimiColors of(BuildContext context) {
    final override = HimiBrightnessScope.maybeOf(context);
    final brightness =
        override ?? Theme.of(context).brightness;
    return forBrightness(brightness);
  }

  static HimiColors forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}

/// 便捷扩展：`context.himi`。
extension HimiColorsContext on BuildContext {
  HimiColors get himi => HimiColors.of(this);
}


/// 局部强制亮度作用域：播放器/视频场景包一层 [Brightness.dark]，
/// 内部所有 `HimiColors.of` / `HimiText.*` / `GlassContainer` 恒走暗色系。
class HimiBrightnessScope extends InheritedWidget {
  const HimiBrightnessScope({
    super.key,
    required this.brightness,
    required super.child,
  });

  final Brightness brightness;

  static Brightness? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HimiBrightnessScope>()?.brightness;

  @override
  bool updateShouldNotify(HimiBrightnessScope oldWidget) =>
      oldWidget.brightness != brightness;
}

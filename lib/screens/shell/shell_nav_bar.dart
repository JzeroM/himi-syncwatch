import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

/// 选中态图标/文字主色（柔和薄荷青，与水珠指示器玻璃观感配套）。
const Color kNavBlobColor = Color(0xFF86E3D6);

/// 五标签底部导航（①款「玻璃水滴」，701 换核）。
///
/// 渲染核心整体换 [lg.GlassTabBar.bottom]（liquid_glass_widgets 成品
/// 玻璃 tab 栏）——不再自研水珠镜片机械：
///
/// - **真实折射透镜**指示器（与 iOS 27 CoreAnimation glassFace 光学
///   对标校准），凹透镜 pinch + jelly 果冻物理 + 拖动切换全成品内建
///   （`TabDragGestureMixin`：横滑跟手、松手落定、`indicatorPinchStrength`
///   果冻过冲）；vendored shader 定制（凸透镜剖面/色散环）经
///   [lg.AnimatedGlassIndicator] 同管线继续生效
/// - **Reduce Motion / 语义标签 / 44pt 点击区** 包内建（缺口 #3/#4 顺带
///   补齐）；选中触感保留
/// - `glassUi` 关闭时降级 [lg.GlassQuality.minimal]（无 shader 磨砂，
///   即旧「纯装饰」双形态语义）
///
/// 共享常量（tab 组/尺寸档）继续供③款悬浮方块与样式注册表消费。
class ShellNavBar extends ConsumerWidget {
  const ShellNavBar({
    super.key,
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  /// 样式注册表共享常量（698 N15-E）：tab 组/尺寸档全款式同源。
  static const int tabCount = 5;
  static const double navHeight = 54;
  static const double blobHeight = 45;

  static const List<String> tabLabels = ['首页', '收藏', '资源', '声网', '设置'];
  static const List<IconData> tabIcons = [
    Icons.home_outlined,
    Icons.favorite_border,
    Icons.dns_outlined,
    Icons.key_outlined,
    Icons.settings_outlined,
  ];
  static const List<IconData> tabSelectedIcons = [
    Icons.home,
    Icons.favorite,
    Icons.dns,
    Icons.key,
    Icons.settings,
  ];

  /// 指示器玻璃调参（701 换核：对齐旧①款观感——清透白纱 + 真实色散
  /// + 无镜面高光；`magnification` 清透微放大即 N74 语义）。
  ///
  /// 光学对标 Kyant0/AndroidLiquidGlass（5k★ Apache-2.0，液态玻璃折射
  /// 正统实现）官方 Glass Bottom Bar 参数：
  /// `vibrancy()` → saturation 1.5；`lens(refractionHeight 16dp,
  /// refractionAmount 32dp)` → 强边缘弯折（thickness/refractiveIndex）；
  /// 凸透镜中心放大由 `indicatorLensZoom`（酷安 N74 对照值 0.32）承担。
  @visibleForTesting
  static lg.LiquidGlassSettings indicatorSettings() {
    return lg.AnimatedGlassIndicator.baseIndicatorSettings.copyWith(
      glassColor: Colors.white.withValues(alpha: 0.14),
      // N49 真实棱镜色散（shader 柯西模型）：弯折处「内蓝外红」彩虹环。
      chromaticAberration: 1.0,
      // 698 N37：去镜面——玻璃观感靠真折射形变 + 物理色散，不靠镜面反光。
      lightIntensity: 0,
      // 柔和中性微边与结构亮圈（补偿包内标准路径归一化）。
      ambientRim: 0.12,
      glowIntensity: 0.7,
      ambientStrength: 0.40,
      edgeAbsorption: 0.06,
      // Kyant0 vibrancy() = 饱和 ×1.5：透镜下图标色彩更透亮。
      saturation: 1.5,
    );
  }

  void _handleSelect(int index) {
    // 测试环境无振动通道实现，忽略失败。
    HapticFeedback.mediumImpact().ignore();
    if (index != currentIndex) onSelect(index);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glassOn = ref.watch(settingsProvider.select((s) => s.glassUi));

    return SizedBox(
      height: navHeight,
      // 701 换核：渲染核心 = liquid_glass_widgets 成品玻璃 tab 栏。
      // 壳层已给水平边距（18）与 bottomGap → 自身 padding 归零；
      // barHeight 钉 [navHeight] 保持壳层布局契约。
      child: lg.GlassTabBar.bottom(
        tabs: [
          for (var i = 0; i < tabCount; i++)
            lg.GlassTab(
              icon: Icon(tabIcons[i], size: 22),
              activeIcon: Icon(tabSelectedIcons[i], size: 22),
              label: tabLabels[i],
              semanticLabel: tabLabels[i],
            ),
        ],
        selectedIndex: currentIndex,
        onTabSelected: _handleSelect,
        barHeight: navHeight,
        verticalPadding: 0,
        horizontalPadding: 0,
        spacing: 0,
        tabPadding: EdgeInsets.zero,
        iconLabelSpacing: 2,
        barBorderRadius: 25,
        iconSize: 22,
        labelFontSize: 11,
        // 选中 = 薄荷青（kNavBlobColor 语言），未选 = 白 70。
        selectedIconColor: kNavBlobColor,
        selectedLabelColor: kNavBlobColor,
        unselectedIconColor: Colors.white70,
        unselectedLabelColor: Colors.white70,
        selectedLabelStyle: const TextStyle(fontWeight: FontWeight.bold),
        // N74 清透微放大（旧 lensZoom 0.32 语义）。
        magnification: 1.06,
        // [PATCH himi] 酷安凸透镜：折射放大镜片下方 tab 图标（N74 对照
        // 值 0.32，经 GlassTabBar → TabIndicator → GlassEffect.lensZoom）。
        indicatorLensZoom: 0.32,
        // 698 N37/48：柔和凹透镜 pinch（果冻过冲收敛）。
        indicatorPinchStrength: 0.32,
        indicatorColor: Colors.white.withValues(alpha: 0.30),
        indicatorSettings: indicatorSettings(),
        settings: indicatorSettings(),
        // glassUi 关 = 无 shader 磨砂（旧「纯装饰」双形态语义）。
        quality: glassOn ? null : lg.GlassQuality.minimal,
        backgroundQuality: glassOn ? null : lg.GlassQuality.minimal,
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

/// 选中态图标/文字主色（柔和薄荷青，沿用应用品牌语言）。
const Color kNavBlobColor = Color(0xFF86E3D6);

/// 五标签底部导航（①款「玻璃水滴」）。
///
/// 701 **重头照搬官方 example iOS 27 整套导航栏与液态玻璃**：
/// - 渲染 = [lg.GlassTabBar.bottom]（官方成品），**光学参数零自研**——
///   真胶囊（`GlassDefaults.capsuleRadius` 哨兵）、`MaskingQuality.high`
///   魔法放大镜（镜下图标物理放大 + 折射）、iOS 27 内建 lensModel 折射剖面、
///   官方默认 pinch/expansion/色散，全部取包默认值，不再做任何自研调参
/// - 壳层接线契约保留（`currentIndex`/`onSelect` + 共享常量，③款/注册表消费）
/// - `glassUi` 双形态：关 = [lg.GlassQuality.minimal]（无 shader 磨砂降级）
class ShellNavBar extends ConsumerWidget {
  const ShellNavBar({
    super.key,
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  /// 样式注册表共享常量（③款/注册表消费，保持不变）。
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
      // 壳层已给水平边距（18）与 bottomGap → 自身 padding 归零；
      // 仅保留壳层布局所必需的高度/内边距适配，光学参数全部原厂默认。
      child: lg.GlassTabBar.bottom(
        tabs: [
          for (var i = 0; i < tabCount; i++)
            lg.GlassTab(
              icon: Icon(tabIcons[i]),
              activeIcon: Icon(tabSelectedIcons[i]),
              label: tabLabels[i],
              semanticLabel: tabLabels[i],
            ),
        ],
        selectedIndex: currentIndex,
        onTabSelected: _handleSelect,
        barHeight: navHeight,
        verticalPadding: 0,
        horizontalPadding: 0,
        // 照搬 example：真胶囊（9999 哨兵）+ 魔法放大镜遮罩。
        barBorderRadius: lg.GlassDefaults.capsuleRadius,
        maskingQuality: lg.MaskingQuality.high,
        // 选中 = 品牌薄荷青，未选 = 白 70。
        selectedIconColor: kNavBlobColor,
        selectedLabelColor: kNavBlobColor,
        unselectedIconColor: Colors.white70,
        unselectedLabelColor: Colors.white70,
        // glassUi 关 = 无 shader 磨砂降级（双形态）。
        quality: glassOn ? null : lg.GlassQuality.minimal,
        backgroundQuality: glassOn ? null : lg.GlassQuality.minimal,
      ),
    );
  }
}

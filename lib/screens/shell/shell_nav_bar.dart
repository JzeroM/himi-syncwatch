import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

/// 选中态品牌色（柔和薄荷青，沿用应用品牌语言）。
/// 702 起①款照搬 example 默认配色不再消费；③款/侧栏/TV 顶栏/下拉刷新仍消费。
const Color kNavBlobColor = Color(0xFF86E3D6);

/// 五标签底部导航（①款「玻璃水滴」）。
///
/// 703c **回归官方 example 全默认**（[lg.GlassTabBar.bottom]）：
/// - 渲染 = [lg.GlassTabBar.bottom]，**只传** tabs / selectedIndex /
///   onTabSelected（+ glassUi 双形态），形态/镜缘/彩边/放大/果冻**全部取
///   包默认配套值**（indicatorExpansion 12,8 / 折叠带 11.2 / 放大 1.16 /
///   彩边 2.7 / spring 过冲）——example 的这些值是**一整套实测配套配方**，
///   单改必坏（703b 按酷安规格调参曾致标签镜缘折出重影，已回退）；
/// - **切页微延 150ms**（703e T1）：选中态立即驱动水滴弹簧滑行，壳层切
///   分支延后执行——点击水滴动效的滑行首段不被路由重活吃帧；连点以
///   最后一次为准；
/// - 703 去掉搜索钮（酷安 5 tab 无搜索槽）：用 .bottom 而非 .searchable；
/// - 壳层接线契约保留（`currentIndex`/`onSelect` + 共享常量，③款/注册表消费）；
/// - `glassUi` 双形态：关 = [lg.GlassQuality.minimal]（无 shader 磨砂降级）
class ShellNavBar extends ConsumerStatefulWidget {
  const ShellNavBar({
    super.key,
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  /// 样式注册表共享常量（②③款/注册表消费，保持不变；①款自身几何照搬
  /// example 默认，不再消费这两个高度常量）。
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

  @override
  ConsumerState<ShellNavBar> createState() => _ShellNavBarState();
}

class _ShellNavBarState extends ConsumerState<ShellNavBar> {
  /// 703e T1：点击切页微延——选中态立即驱动水滴弹簧滑行（snappy 350ms），
  /// 页面切换（_goBranch 路由重活）150ms 后执行，滑行首段不被吃帧
  /// （点击水滴「动效发死」的修复）；拖动松手同样受益。连点以最后一次为准。
  static const Duration _selectDelay = Duration(milliseconds: 150);

  /// 水滴已滑到的目标（与 [widget.currentIndex] 分离）。
  late int _selectedIndex = widget.currentIndex;

  /// 待执行的壳层切分支。
  Timer? _pendingSelect;

  @override
  void didUpdateWidget(ShellNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部切换（返回键/深链/TV 顶栏）：撤销待切并同步内部。
    if (widget.currentIndex != oldWidget.currentIndex &&
        widget.currentIndex != _selectedIndex) {
      _pendingSelect?.cancel();
      _pendingSelect = null;
      setState(() => _selectedIndex = widget.currentIndex);
    }
  }

  @override
  void dispose() {
    _pendingSelect?.cancel();
    super.dispose();
  }

  void _handleSelect(int index) {
    // 测试环境无振动通道实现，忽略失败。
    HapticFeedback.mediumImpact().ignore();
    if (index == _selectedIndex) return;
    setState(() => _selectedIndex = index);
    _pendingSelect?.cancel();
    _pendingSelect = Timer(_selectDelay, () {
      _pendingSelect = null;
      if (!mounted || widget.currentIndex == index) return;
      widget.onSelect(index);
    });
  }

  @override
  Widget build(BuildContext context) {
    final glassOn = ref.watch(settingsProvider.select((s) => s.glassUi));
    // 708：选中态图标 + 标签文字统一跟随主题色。
    final accent =
        UiTokens.navAccent(ref.watch(settingsProvider.select((s) => s.themeColor)));

    // 703c example 全默认：tabs/selectedIndex/onTabSelected 之外一律不传
    // （glassUi 双形态除外）。任何形态/光学/几何实参都会破坏 example 的
    // 配套配方，由 shell_nav_bar_test 的源码守卫断言拦截。
    return lg.GlassTabBar.bottom(
      tabs: [
        for (var i = 0; i < ShellNavBar.tabCount; i++)
          lg.GlassTab(
            // 705：自绘 PNG 图标（TintableIcon 跟随包 IconTheme 着色）。
            // activeIcon 自带主题色（选中态跟随主题）——不传
            // selectedIconColor（example 全默认守卫禁传）。
            icon: TintableIcon(
              NavIcons.outlines[i],
              fallback: ShellNavBar.tabIcons[i],
            ),
            activeIcon: TintableIcon(
              NavIcons.selected[i],
              fallback: ShellNavBar.tabSelectedIcons[i],
              color: accent,
            ),
            label: ShellNavBar.tabLabels[i],
          ),
      ],
      selectedIndex: _selectedIndex,
      onTabSelected: _handleSelect,
      // 708：选中标签文字跟随主题色（守卫对 selectedLabelColor 放行）。
      selectedLabelColor: accent,
      // glassUi 双形态（app 开关功能，开启时 = 包默认质量）。
      quality: glassOn ? null : lg.GlassQuality.minimal,
      backgroundQuality: glassOn ? null : lg.GlassQuality.minimal,
    );
  }
}

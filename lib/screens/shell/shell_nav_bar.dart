import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/media_search_button.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

/// 选中态品牌色（柔和薄荷青，沿用应用品牌语言）。
/// 702 起①款照搬 example 默认配色不再消费；③款/侧栏/TV 顶栏/下拉刷新仍消费。
const Color kNavBlobColor = Color(0xFF86E3D6);

/// 五标签底部导航（①款「玻璃水滴」）。
///
/// 702 **完全照搬官方 example iOS 27**（`example.dart` 的 `GlassTabBar.searchable`
/// 全默认参数）：
/// - 渲染 = [lg.GlassTabBar.searchable]，**只传** tabs / selectedIndex /
///   onTabSelected / searchConfig（+ glassUi 双形态），其余光学/几何/配色
///   **全部取包默认**（bar 62 / 内边距 21/20 / 真胶囊 / MaskingQuality.high
///   魔法放大镜 / 果冻 native / pinch 0.4 / 默认选中色）——「零自研」由测试
///   源码守卫断言；
/// - 壳层接线契约保留（`currentIndex`/`onSelect` + 共享常量，③款/注册表消费）
/// - **切页延后**：点按/拖放时水滴立即滑行（照搬 example 的原生响应），
///   壳层切分支延后 [_selectDelay]（对齐果冻 travel 节拍）——水滴滑行全程
///   背景冻结，复刻 example「滑行中背景不变」的观感；连点以最后一次为准；
/// - 搜索钮 = 现有聚合搜索的启动器（`expandWhenActive: false` 不展开栏内
///   搜索框，搜索界面留在现位）；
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
  /// 切页延后节拍：果冻 travel 拉伸 410ms 的可见落位前段，280ms 时水滴已
  /// 基本到位——此时才换背景，滑行过程不被页面切换打断。
  static const Duration _selectDelay = Duration(milliseconds: 280);

  /// 当前选中格 = 水滴已滑到的目标（与 [widget.currentIndex] 分离）。
  /// 点按/拖放立即更新它驱动水滴滑行；壳层切分支走延后的 [_pendingSelect]。
  late int _selectedIndex = widget.currentIndex;

  /// 待执行的壳层切分支（null = 无待切）。
  Timer? _pendingSelect;

  @override
  void didUpdateWidget(ShellNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部切换（返回键/深链/TV 顶栏）：撤销待切并同步内部选中。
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
    // 切页延后：水滴滑行先行，到位后一次性走壳层 _goBranch 全流程；
    // 连点 = 取消前次待切，以最后一次为准。
    _pendingSelect?.cancel();
    _pendingSelect = Timer(_selectDelay, () {
      _pendingSelect = null;
      if (!mounted || widget.currentIndex == index) return;
      widget.onSelect(index);
    });
  }

  /// 搜索钮 = 现有聚合搜索的启动器（与顶栏 MediaSearchButton 同一入口）。
  void _openSearch() {
    final hasServer = ref.read(embyConfigProvider)?.isAuthenticated ?? false;
    if (!hasServer) return;
    final tvMode = ref.read(settingsProvider.select((s) => s.tvMode));
    openMediaSearch(context, tvMode: tvMode);
  }

  @override
  Widget build(BuildContext context) {
    final glassOn = ref.watch(settingsProvider.select((s) => s.glassUi));

    // 702 照搬 example：五组之外一律不传。任何几何/颜色/光学实参都是
    // 回退自研，由 shell_nav_bar_test 的源码守卫断言拦截。
    return lg.GlassTabBar.searchable(
      tabs: [
        for (var i = 0; i < ShellNavBar.tabCount; i++)
          lg.GlassTab(
            icon: Icon(ShellNavBar.tabIcons[i]),
            activeIcon: Icon(ShellNavBar.tabSelectedIcons[i]),
            label: ShellNavBar.tabLabels[i],
          ),
      ],
      selectedIndex: _selectedIndex,
      onTabSelected: _handleSelect,
      searchConfig: lg.GlassSearchBarConfig(
        hintText: '搜索',
        // 搜索界面留在现位：钮只做启动器，不在栏内展开搜索框。
        expandWhenActive: false,
        onSearchToggle: (active) {
          if (active) _openSearch();
        },
      ),
      // glassUi 双形态（app 开关功能，开启时 = example 全默认）。
      quality: glassOn ? null : lg.GlassQuality.minimal,
      backgroundQuality: glassOn ? null : lg.GlassQuality.minimal,
    );
  }
}

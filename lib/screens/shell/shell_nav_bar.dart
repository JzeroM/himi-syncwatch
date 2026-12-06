import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

/// 选中态品牌色（柔和薄荷青，沿用应用品牌语言）。
/// 702 起①款照搬 example 默认配色不再消费；③款/侧栏/TV 顶栏/下拉刷新仍消费。
const Color kNavBlobColor = Color(0xFF86E3D6);

/// 五标签底部导航（①款「玻璃水滴」）。
///
/// 702/703 **照搬官方 example iOS 27 + 酷安形态对位**（[lg.GlassTabBar.bottom]）：
/// - 渲染 = [lg.GlassTabBar.bottom]，几何/配色/光学**除酷安三件套外包默认**
///   （bar 62 / 内边距 21/20 / 真胶囊 / MaskingQuality.high 魔法放大镜 /
///   果冻 native / pinch 0.4 / 默认选中色）；
/// - **703 酷安三件套**（对位酷安 v16 液态玻璃底栏，参数经逆向规格表核对）：
///   1. 形状 `indicatorExpansion (4,2)` → pill ≈ tabWidth×58 横向全圆胶囊
///      （5 tab 默认 (12,8) 会成竖椭圆）；
///   2. 静止收敛：抬起透镜位移/彩边减半（酷安 p=0 干净胶囊语义近似）；
///   3. 放大 1.2（酷安按压图标 1→1.2）。
///   彩边/双位移折射 = 原生抬起透镜（[lg.IndicatorLensOptics.native] 基底），
///   **硬依赖 Impeller**（703 已全端开启；Skia 下整条静默跳过只剩淡椭圆）；
/// - 703 去掉搜索钮（酷安 5 tab 无搜索槽）：用 .bottom 而非 .searchable
/// - 壳层接线契约保留（`currentIndex`/`onSelect` + 共享常量，③款/注册表消费）
/// - **切页延后**：点按/拖放时水滴立即滑行（照搬 example 的原生响应），
///   壳层切分支延后 [_selectDelay]（对齐果冻 travel 节拍）——水滴滑行全程
///   背景冻结，复刻 example「滑行中背景不变」的观感；连点以最后一次为准；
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

  @override
  Widget build(BuildContext context) {
    final glassOn = ref.watch(settingsProvider.select((s) => s.glassUi));

    // 703 酷安对位（三件套，除此外一律包默认）：
    // - 形状：indicatorExpansion 收窄 → pill ≈ tabWidth×58 横向全圆胶囊
    //   （默认 (12,8) 在 5 tab 下近方形 + 全圆角 = 竖椭圆，酷安是横向胶囊）；
    // - 静止收敛：原生抬起透镜位移/彩边减半（酷安 p=0 干净胶囊语义的近似，
    //   拖动仍保留透镜）；
    // - 放大 1.2（对位酷安按压图标 1→1.2）。
    // 抬起透镜（彩边/双位移折射）硬依赖 Impeller（703 已全端开启）。
    return lg.GlassTabBar.bottom(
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
      indicatorExpansion: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      indicatorLens: lg.IndicatorLensOptics.native.copyWith(
        contentDisplacement: -8,
        backdropDisplacement: 4,
        aberration: 1.2,
        aberrationBand: 8,
      ),
      magnification: 1.2,
      // glassUi 双形态（app 开关功能，开启时 = 包默认质量）。
      quality: glassOn ? null : lg.GlassQuality.minimal,
      backgroundQuality: glassOn ? null : lg.GlassQuality.minimal,
    );
  }
}

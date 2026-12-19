import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/core/ui/liquid_spring.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/shell/shell_nav_bar.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/widgets/glass/connected_title_glass.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/widgets/window_title_bar.dart';

/// 桌面宽度断点：≥ 此宽度走左侧 Dock 导航，否则回退底部胶囊导航。
const double kShellDesktopBreakpoint = 1000.0;

/// 桌面宽度下左侧导航项（与底部胶囊一致的五标签）。
const List<String> kShellNavLabels = ['首页', '收藏', '资源', '声网', '设置'];
const List<IconData> kShellNavIcons = [
  Icons.home_outlined,
  Icons.favorite_border,
  Icons.dns_outlined,
  Icons.key_outlined,
  Icons.settings_outlined,
];
const List<IconData> kShellNavSelectedIcons = [
  Icons.home,
  Icons.favorite,
  Icons.dns,
  Icons.key,
  Icons.settings,
];

/// 687：桌面侧边导航 —— **玻璃 Dock**。
///
/// ## 视觉
///
/// 整条侧边栏包在一整块**大圆角玻璃**里（[GlassContainer]，与底部胶囊
/// 导航同一套液态玻璃管线；设置里关掉玻璃 UI 时自动降级为半透明纯色）。
///
/// 内部每个导航项：
///   - 未选中：极淡玻璃，悬停时提亮 + 图标上浮放大
///   - 选中：主色渐变玻璃 + 外发光 + 顶部内高光（玻璃「厚度」感）
///
/// 选中指示器是一条**竖向光条**，切换时用 [AnimatedPositioned] 平滑
/// 滑到新位置（不是瞬间消失出现）。
///
/// 收起态（72px）当前页图标下方有一枚**主色呼吸圆点**。
///
/// ## 为什么用信号而非换 key 重置
///
/// 见 [AgoraGuideBook] 的同款教训：换 key 会销毁重建整棵子树。
class ShellDesktopLayout extends StatefulWidget {
  const ShellDesktopLayout({
    super.key,
    required this.content,
    required this.currentIndex,
    required this.onSelect,
  });

  final Widget content;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  State<ShellDesktopLayout> createState() => _ShellDesktopLayoutState();
}

class _ShellDesktopLayoutState extends State<ShellDesktopLayout>
    with SingleTickerProviderStateMixin {
  /// 收起态轨道宽（只放图标块）。
  static const double _railWidth = 72;

  /// 展开态轨道宽（图标 + 文字）。
  static const double _expandedWidth = 200;

  /// 图标块尺寸。
  static const double _tileSize = 48;

  /// 图标块圆角。
  static const double _tileRadius = 14;

  /// 687：导航项按语义分两组（首页/收藏 | Emby/声网/设置），
  /// 组间留空隙代替横线分隔。
  static const int _groupSplitAfter = 1;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 220),
  );

  /// 当前悬停的导航项索引（-1 = 无；-2 = 折叠把手）。
  int _hoverIndex = -1;

  /// 768（2）：当前按下的导航项索引（-1 = 无）——按压回缩反馈。
  int _pressedIndex = -1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _expanded =>
      _controller.status == AnimationStatus.forward ||
      _controller.status == AnimationStatus.completed;

  void _toggle() {
    if (_expanded) {
      _controller.reverse();
    } else {
      _controller.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    // 779：房间模式 frameless=false → 整棵 shell 退回普通有边框布局
    //（无 ⌐ 玻璃 / 无 HIMI 横臂 / 内容不下沉）。
    return ValueListenableBuilder<bool>(
      valueListenable: WindowControls.frameless,
      builder: (context, framelessOn, _) =>
          _buildLayout(framelessOn && WindowControls.isSupported),
    );
  }

  /// 767：Windows 无边框 = 自绘玻璃标题条，侧边栏玻璃升到窗口顶、与
  /// 标题横臂合为一块 ⌐ 形连体玻璃（用户诉求「标题条要和侧边栏连接」）。
  /// 768：**shell 不再被全局下沉**（767 的 app 级 Padding 把 ⌐ 玻璃与
  /// 手势层一起拖低 44px——玻璃柱不贴顶/横臂被 hero 盖住/手势层压住
  /// 页面顶部控件吞点击，三现象同源）。⌐ 玻璃贴窗口顶，页面内容在
  /// 右侧自己下沉 44，拖拽由全局 WindowControlsOverlay 全宽手势带承担。
  ///
  /// 779：[connected] 由 [WindowControls.frameless] 驱动——房间模式 false。
  Widget _buildLayout(bool connected) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // 767：⌐ 形连体玻璃背景（柱全高 + 横臂），随抽屉展开动画同宽。
        // 768（C6）：失焦整体减淡。
        // 781：**恒定槽位**——Positioned.fill 两态都在（玻璃 ⇄ 空）。
        // `if (connected)` 条件条目会让子项列表长度变化，无 key 列表按位
        // diff 匹配失败 → 中段（AnimatedBuilder = 内容区）整个重建——
        // 与 WindowChromeInset 同款真因，进/退房时首页/各 tab 状态全清。
        Positioned.fill(
          child: connected
              ? ValueListenableBuilder<bool>(
                  valueListenable: WindowControls.isFocused,
                  builder: (context, focused, _) => AnimatedBuilder(
                    animation: _controller,
                    builder: (context, _) {
                      final width =
                          _railWidth + (_expandedWidth - _railWidth) * _drawerT;
                      return LShapedGlass(
                        railWidth: width,
                        armHeight: WindowTitleBar.defaultHeight,
                        focused: focused,
                      );
                    },
                  ),
                )
              : const SizedBox.shrink(),
        ),
        AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final width = _railWidth + (_expandedWidth - _railWidth) * _drawerT;
            return Row(
              children: [
                SizedBox(
                  width: width,
                  child: Padding(
                    // 687：整块玻璃与屏幕边缘留一点呼吸空间。
                    // 767 连体态：顶部让出标题横臂（玻璃由 L 形背景统一
                    // 提供，柱内只放内容），左右对称 12——折叠态 48px
                    // 图标块正好居中于 72px 轨道（769：原 16/4 不对称
                    // 使图标中心偏右 6px，用户反馈「太靠右」）。
                    padding: connected
                        ? const EdgeInsets.fromLTRB(
                            12, WindowTitleBar.defaultHeight, 12, 8)
                        : const EdgeInsets.fromLTRB(8, 8, 4, 8),
                    child: connected
                        ? _buildDock(_drawerT)
                        : _buildGlassShell(width, _drawerT),
                  ),
                ),
                Expanded(
                  child: KeyedSubtree(
                    key: const ValueKey('shellContentArea'),
                    // 768：页面内容下沉让出标题横臂（原全局下沉的正确
                    // 归宿——只沉内容，不沉窗口结构）。
                    // 769：内容按**缺口**裁剪（[LShapeNotchClipper]）——
                    // 内容盒 z 序在玻璃之上，不裁会把凹弧拐角玻璃盖成
                    // 透明（真机取证的「拐角小区域不一致」真因）；裁后
                    // 内容左上角沿同一条弧内嵌，拐角永远露出连体玻璃。
                    // 781：**恒定包装链**——ClipPath/Padding/
                    // _FadeInOnKeyChange 两态都在，只变 clipBehavior 与
                    // 顶距（0 ⇄ 44）。旧实现 connected 分支换子树根，
                    // 翻转即整棵内容（widget.content）State 重建。
                    child: ClipPath(
                      clipBehavior: connected ? Clip.antiAlias : Clip.none,
                      clipper: const LShapeNotchClipper(
                          armHeight: WindowTitleBar.defaultHeight),
                      child: Padding(
                        padding: EdgeInsets.only(
                            top: connected ? WindowTitleBar.defaultHeight : 0),
                        child: _FadeInOnKeyChange(
                          fadeKey: widget.currentIndex,
                          child: widget.content,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        // 770：标题条品牌——侧边栏品牌整体上移入横臂（用户拍板：去掉
        // 裸「HIMI」文字，把侧边栏的标题移到标题栏）。两态随抽屉状态
        // （展开「HIMI / 同步观影」、收起圆形 H 字标），位置随抽屉宽度
        // 贴柱接壤处右侧、垂直居中于 44px 横臂；C6 失焦随焦点减淡。
        // 拖拽/双击/右键由全局 WindowControlsOverlay 的全宽手势带承担。
        // 781：恒定槽位（同玻璃条目）——Positioned 两态都在（品牌 ⇄ 空），
        // 显隐只切无状态子内容，不改子项列表长度（防内容区重建）。
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: WindowTitleBar.defaultHeight,
          child: connected
              ? ValueListenableBuilder<bool>(
              valueListenable: WindowControls.isFocused,
              builder: (context, focused, _) => AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                opacity: focused ? 1.0 : 0.6,
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final width =
                        _railWidth + (_expandedWidth - _railWidth) * _drawerT;
                    // 771：品牌放侧边栏与标题栏**交界区**（⌐ 玻璃左上角
                    // 方区）——水平居中于柱宽（收起中心 36 / 展开 100，
                    // 与导航组居中同轴），垂直居中于横臂带（用户拍板
                    // 「要放侧边栏和标题栏交界处」）。
                    // Align 松约束：Positioned(left:0,right:0) 是紧约束，
                    // 直接放 SizedBox(width) 会被拉满成全窗居中。
                    // 773：品牌再下移一点（用户反馈）——中线 +6px（padding
                    // 12 在 44 带内把居中基准下移半量），不顶窗沿。
                    return Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: width,
                        height: WindowTitleBar.defaultHeight,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Center(child: _buildBrand(_drawerT)),
                        ),
                      ),
                    );
                  },
                ),
              ),
            )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  /// 768（7）/773（C）：抽屉展开**弹簧曲线**（液态回弹）——玻璃宽/柱宽/
  /// 文字显隐阈值共用同一份变换（`_buildDock`/`_buildTile` 的 `curve`
  /// 参数即此值），宽度与内容不脱节；773 起统一走 [LiquidSpring.gentle]
  /// （全站弹簧语义单源）。
  double get _drawerT => LiquidSpring.gentle.transform(_controller.value);

  /// 687：整条侧边栏包在**一整块大圆角玻璃**里。
  ///
  /// 复用 [GlassContainer] → 自动跟随设置里的「液态玻璃」开关
  /// （关闭后降级为半透明纯色 + 白描边，不会变成不透明色块）。
  Widget _buildGlassShell(double width, double curve) {
    return GlassContainer(
      borderRadius: BorderRadius.circular(UiTokens.radiusLg),
      tint: const Color(0x12FFFFFF),
      showShadow: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(UiTokens.radiusLg),
        child: _buildDock(curve),
      ),
    );
  }

  /// 垂直 Dock 主体（导航方块列 + 折叠把手）。
  ///
  /// 687：选中指示光条用 [Stack] 叠在导航列左侧，`AnimatedPositioned`
  /// 平滑滑动到当前项——不是瞬间消失出现。
  /// 768（6）：导航/把手之间 1px 渐变发丝线（结构层次）。
  /// 770：品牌上移入标题横臂——导航整体上移贴横臂下缘（8px 呼吸），
  /// 侧边栏只留导航（用户拍板）。
  Widget _buildDock(double curve) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(height: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // 每个导航项占「方块 48 + 上下 padding 3*2」= 54，
              // 再加分组空隙；据此算指示光条的 y。
              const itemExtent = _tileSize + 6;
              final splitGap = 10.0;
              var y = 0.0;
              for (var i = 0; i < widget.currentIndex; i++) {
                y += itemExtent;
                if (i == _groupSplitAfter) y += splitGap;
              }
              // 光条在方块内垂直居中：方块高 48，光条高 24 → 偏移 12
              final barTop = y + 3 + (_tileSize - 24) / 2;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  SingleChildScrollView(
                    child: Column(
                      children: [
                        for (var i = 0; i < kShellNavLabels.length; i++) ...[
                          _buildTile(i, curve),
                          if (i == _groupSplitAfter) SizedBox(height: splitGap),
                        ],
                      ],
                    ),
                  ),
                  // 展开态才显示左侧光条（收起态用图标下方圆点）
                  if (curve > 0.5)
                    DockIndicatorBar(
                      top: barTop,
                      visible: widget.currentIndex >= 0,
                    ),
                ],
              );
            },
          ),
        ),
        const _SegmentHairline(),
        _buildToggleHandle(curve),
        const SizedBox(height: 14),
      ],
    );
  }

  /// 品牌区——展开显示「HIMI / 同步观影」，收起显示**单字母 H**。
  ///
  /// 【为什么收起用单字母】旧实现是一个 10px 小圆点，辨识度太低；
  /// 单字母 H 在 72px 轨道里既有品牌感又不占空间。
  ///
  /// 770：品牌整体迁入标题横臂（用户拍板），垂直居中由横臂的 Align
  /// 承担——不再自带上下 padding。
  Widget _buildBrand(double curve) {
    final showText = curve > 0.5;
    return AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: showText
            ? Column(
                key: const ValueKey('brandFull'),
                children: [
                  Text(
                    'HIMI',
                    style: TextStyle(
                      color: kNavBlobColor,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '同步观影',
                    style: TextStyle(color: HimiText.t54(context), fontSize: 11),
                  ),
                ],
              )
            : Container(
                key: const ValueKey('brandLetter'),
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      kNavBlobColor.withValues(alpha: 0.30),
                      kNavBlobColor.withValues(alpha: 0.10),
                    ],
                  ),
                  border: Border.all(
                    color: kNavBlobColor.withValues(alpha: 0.45),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: kNavBlobColor.withValues(alpha: 0.28),
                      blurRadius: 12,
                    ),
                  ],
                ),
                child: Text(
                  'H',
                  style: TextStyle(
                    color: kNavBlobColor,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    height: 1,
                  ),
                ),
              ),
    );
  }

  /// 705：导航图标（自绘 PNG，Material 兜底）。
  Widget _navIcon(int index, {required bool selected, required Color color}) {
    return TintableIcon(
      selected ? NavIcons.selected[index] : NavIcons.outlines[index],
      size: 22,
      fallback: selected
          ? kShellNavSelectedIcons[index]
          : kShellNavIcons[index],
      color: color,
    );
  }

  /// 687：单个导航方块（玻璃 + 选中发光 + 悬停浮起）。
  Widget _buildTile(int index, double curve) {
    final selected = index == widget.currentIndex;
    final hovered = _hoverIndex == index;
    final showLabel = curve > 0.5;

    // 705：图标换自绘 PNG——选中态颜色跟随主题（Consumer 取 themeColor）。
    final navIcon = selected
        ? Consumer(builder: (context, ref, _) {
            final accent = UiTokens.navAccent(
                ref.watch(settingsProvider.select((s) => s.themeColor)));
            return _navIcon(index, selected: true, color: accent);
          })
        : _navIcon(
            index,
            selected: false,
            color:
                hovered ? HimiText.primary(context) : HimiText.secondary(context),
          );

    // ── 底色：选中主色渐变玻璃 / 悬停淡玻璃 / 常态透明 ──
    final BoxDecoration decoration;
    if (selected) {
      decoration = BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            kNavBlobColor.withValues(alpha: 0.28),
            kNavBlobColor.withValues(alpha: 0.10),
          ],
        ),
        borderRadius: BorderRadius.circular(_tileRadius),
        border: Border.all(
          color: kNavBlobColor.withValues(alpha: 0.45),
          width: 1.2,
        ),
        boxShadow: [
          // 外发光
          BoxShadow(
            color: kNavBlobColor.withValues(alpha: 0.30),
            blurRadius: 16,
            spreadRadius: 1,
          ),
          // 内高光：顶部一条亮线，制造玻璃「厚度」感
          BoxShadow(
            color: Colors.white.withValues(alpha: 0.10),
            blurRadius: 1,
            offset: const Offset(0, 1),
          ),
        ],
      );
    } else if (hovered) {
      decoration = BoxDecoration(
        color: const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(_tileRadius),
        border: Border.all(
          color: const Color(0x22FFFFFF),
          width: 1,
        ),
      );
    } else {
      decoration = BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(_tileRadius),
      );
    }

    final tile = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      width: showLabel ? (_expandedWidth - 28) : _tileSize,
      height: _tileSize,
      decoration: decoration,
      child: Row(
        // 770：图标+文字整组居中（两态统一居中语言）——展开态原来
        // MainAxisStart + Expanded 文字把整组推到左边（用户反馈）。
        // 文字用内禀宽度（五标签均 2 字常量，组宽一致，组中心 =
        // 轨道中心）。
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // 687：图标悬停浮起 + 放大（Dock 磁吸感）
          AnimatedSlide(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            offset: hovered ? const Offset(0, -0.04) : Offset.zero,
            child: AnimatedScale(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOut,
              scale: hovered ? 1.08 : 1.0,
              child: navIcon,
            ),
          ),
          if (showLabel) ...[
            const SizedBox(width: 12),
            Consumer(builder: (context, ref, _) {
              // 708：选中态文字跟随主题色（与图标同口）。
              final accent = UiTokens.navAccent(ref.watch(
                  settingsProvider.select((s) => s.themeColor)));
              return Text(
                kShellNavLabels[index],
                style: TextStyle(
                  color: selected
                      ? accent
                      : HimiText.secondary(context),
                  fontSize: 14,
                  fontWeight:
                      selected ? FontWeight.bold : FontWeight.normal,
                ),
                overflow: TextOverflow.ellipsis,
              );
            }),
          ],
        ],
      ),
    );

    // 收起态：当前页图标下方一枚主色呼吸圆点
    final dot = (!showLabel && selected)
        ? Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                color: kNavBlobColor,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: kNavBlobColor.withValues(alpha: 0.8),
                    blurRadius: 6,
                  ),
                ],
              ),
            ),
          )
        : const SizedBox.shrink();

    // 768（2）：按压语言——hover 凸起 1.04 / 按下回缩 0.96（与标题条
    // 三钮 B5 同一条交互曲线）。
    final scaledTile = AnimatedScale(
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOut,
      scale: _pressedIndex == index
          ? 0.96
          : (hovered ? 1.04 : 1.0),
      child: tile,
    );

    final column = Column(
      mainAxisSize: MainAxisSize.min,
      children: [scaledTile, dot],
    );

    // 收起态用 Tooltip 显示名称（展开态文字已常显）。
    // 768（4）：悬停 600ms 浮出名称气泡（收起态不再靠猜图标）。
    final withTip = showLabel
        ? column
        : Tooltip(
            message: kShellNavLabels[index],
            waitDuration: const Duration(milliseconds: 600),
            child: column,
          );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hoverIndex = index),
        onExit: (_) => setState(() {
          _hoverIndex = -1;
          _pressedIndex = -1;
        }),
        // 768（2）：Listener 只做按压反馈（不进手势竞技场，点击照旧归
        // TvFocusable）。
        child: Listener(
          onPointerDown: (_) => setState(() => _pressedIndex = index),
          onPointerUp: (_) => setState(() => _pressedIndex = -1),
          onPointerCancel: (_) => setState(() => _pressedIndex = -1),
          child: TvFocusable(
            key: ValueKey('shellDockItem_$index'),
            onTap: () => widget.onSelect(index),
            child: withTip,
          ),
        ),
      ),
    );
  }

  /// 687：底部折叠把手。
  ///
  /// 769（Option A 双向箭头拉手）：常态 40×6 微光泽玻璃拉丝横条（顶亮
  /// 底暗渐变，像金属拉手）；悬停/展开浮成 56×24 玻璃胶囊，内显双向
  /// 箭头——收起态 »（展开暗示）、展开态 «（收起暗示），150ms 淡切；
  /// 按下回缩 0.92（与三钮/导航方块同一条交互曲线）。
  ///
  /// 保留 `drawerToggle` key（既有测试依赖）。
  Widget _buildToggleHandle(double curve) {
    final open = curve > 0.5;
    final hovered = _hoverIndex == -2;
    final pressed = _pressedIndex == -2;
    final capsule = hovered || open;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hoverIndex = -2),
      onExit: (_) => setState(() {
        _hoverIndex = -1;
        _pressedIndex = -1;
      }),
      child: Listener(
        // 768（2）同款：只做按压反馈，不进手势竞技场（点击照旧归
        // TvFocusable）。
        onPointerDown: (_) => setState(() => _pressedIndex = -2),
        onPointerUp: (_) => setState(() => _pressedIndex = -1),
        onPointerCancel: (_) => setState(() => _pressedIndex = -1),
        child: TvFocusable(
          key: const ValueKey('drawerToggle'),
          onTap: _toggle,
          child: AnimatedScale(
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOut,
            scale: pressed ? 0.92 : 1.0,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              width: capsule ? 56 : 40,
              height: capsule ? 24 : 6,
              decoration: capsule
                  ? BoxDecoration(
                      color: const Color(0x1AFFFFFF),
                      borderRadius: BorderRadius.circular(UiTokens.radiusMd),
                      border: Border.all(
                          color: const Color(0x26FFFFFF), width: 0.8),
                    )
                  : BoxDecoration(
                      // 微光泽玻璃拉丝：顶亮底暗（金属拉手感）。
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x59FFFFFF), Color(0x26FFFFFF)],
                      ),
                      borderRadius: BorderRadius.circular(UiTokens.radiusXs),
                    ),
              alignment: Alignment.center,
              child: capsule
                  ? AnimatedSwitcher(
                      duration: const Duration(milliseconds: 150),
                      child: Icon(
                        open
                            ? Icons.keyboard_double_arrow_left
                            : Icons.keyboard_double_arrow_right,
                        key: ValueKey('drawerArrow_$open'),
                        size: 18,
                        color: open
                            ? kNavBlobColor
                            : HimiText.secondary(context),
                      ),
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// 687：选中指示器光条（展开态贴左侧的竖向渐变条）。
///
/// 用 [AnimatedPositioned] 在切换时平滑滑动到新位置——不是瞬间消失出现。
/// 768（1）：**液态指示**——滑动行程中竖向拉伸、到位归位（iOS tab bar
/// 挤压语言），由 [_travel] 钟形曲线驱动（两端 1×、中段 1.55×）。
class DockIndicatorBar extends StatefulWidget {
  const DockIndicatorBar({
    super.key,
    required this.top,
    required this.visible,
  });

  final double top;
  final bool visible;

  @override
  State<DockIndicatorBar> createState() => _DockIndicatorBarState();
}

class _DockIndicatorBarState extends State<DockIndicatorBar>
    with SingleTickerProviderStateMixin {
  /// 位移行程（250ms，与 [AnimatedPositioned] 同步）。
  late final AnimationController _travel = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );

  @override
  void initState() {
    super.initState();
    _travel.value = 1;
  }

  @override
  void didUpdateWidget(covariant DockIndicatorBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.top != widget.top) {
      // 行程开始：拉伸 → 归位（build 里的 sin 钟形）。
      _travel.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _travel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      left: 0,
      top: widget.top,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: widget.visible ? 1 : 0,
        child: AnimatedBuilder(
          animation: _travel,
          builder: (context, child) {
            // 钟形拉伸：行程中段 1.55×，两端归位 1×。
            final t = _travel.value.clamp(0.0, 1.0);
            final stretch = 1 + 0.55 * math.sin(math.pi * t);
            return Transform.scale(
              scaleY: stretch,
              alignment: Alignment.center,
              child: child,
            );
          },
          child: Container(
            width: 3,
            height: 24,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  kNavBlobColor.withValues(alpha: 0.95),
                  kNavBlobColor.withValues(alpha: 0.45),
                ],
              ),
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(2),
              ),
              boxShadow: [
                BoxShadow(
                  color: kNavBlobColor.withValues(alpha: 0.55),
                  blurRadius: 8,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 773（Option A）：tab 同级切换**淡化**（无方向语义）——分支内容
/// 180ms 淡入。
///
/// 【为什么是淡入而非双层叠化】go_router StatefulShell 用 IndexedStack
/// 保分支状态，「新旧双视图同时存在」需要两个 Navigator 副本（状态复制
/// 风险大）；淡入是安全实现，观感同为「无方向轻过渡」。
/// 曲线 [LiquidSpring.snappy]（临界阻尼无过冲，透明度不过冲）。
class _FadeInOnKeyChange extends StatefulWidget {
  const _FadeInOnKeyChange({required this.fadeKey, required this.child});

  /// 变化即触发淡入（tab index）。
  final Object fadeKey;

  final Widget child;

  @override
  State<_FadeInOnKeyChange> createState() => _FadeInOnKeyChangeState();
}

class _FadeInOnKeyChangeState extends State<_FadeInOnKeyChange>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  @override
  void initState() {
    super.initState();
    _fade.value = 1;
  }

  @override
  void didUpdateWidget(covariant _FadeInOnKeyChange old) {
    super.didUpdateWidget(old);
    if (old.fadeKey != widget.fadeKey) {
      _fade.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: CurvedAnimation(parent: _fade, curve: LiquidSpring.snappy),
        child: widget.child,
      );
}

/// 768（6）：分段光丝——品牌/导航/把手之间的 1px 渐变发丝线
///（两端渐隐，不与玻璃描边抢层次）。
class _SegmentHairline extends StatelessWidget {
  const _SegmentHairline();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Container(
        height: 1,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: 0.18),
              Colors.white.withValues(alpha: 0.0),
            ],
          ),
        ),
      ),
    );
  }
}

/// 687：旧辅助类 `_Pressable` 已移除——按压水波由 `TvFocusable` +
/// `AnimatedContainer` 的悬停/选中态取代（Dock 风格不需要点击波纹）。

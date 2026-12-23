import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/search/global_search_screen.dart';
import 'package:himi_syncwatch/services/global_search_service.dart';
import 'package:himi_syncwatch/screens/shell/shell_side_drawer.dart'
    show kShellDesktopBreakpoint;
import 'package:himi_syncwatch/services/shell/shell_push_observer.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/glass/glass_shader_zone.dart';
import 'package:himi_syncwatch/widgets/room_menu_button.dart';
import 'package:himi_syncwatch/widgets/server_title_dropdown.dart';
import 'package:himi_syncwatch/widgets/slide_hide.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';
import 'package:himi_syncwatch/widgets/window_title_bar.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;
import 'package:himi_syncwatch/core/himi_colors.dart';
import '../../core/ui_tokens.dart';

/// 782（v8 桌面沉浸式壳，784 定稿 v5）：左侧无侧边栏、无连体标题栏。
///
/// 布局（仅 Windows 非房间 frameless 态）：
/// - 顶行（0..44）：全宽拖拽带 + 裸露系统三钮（全局 WindowControlsOverlay）
/// - 第二行（44..96，**仅首页**）：老形态服务器胶囊（`ServerTitleDropdown`，
///   与搜索框同高）+ 裸搜索框（即时建议）
/// - 左侧纵向居中：内容胶囊（首页/收藏/资源，旧 PNG 图标）
/// - 右侧纵向居中：工具胶囊（声网/设置，与左侧对称）
/// - 左下角（**仅首页**）：房间圆胶囊（开房间/加入房间，独立）
///
/// **全宽内容（785）**：安全轨道已移除——桌面内容列全宽；首页 hero
/// 装饰图与顶栏浮层共存，滚动时所有胶囊按手机同款动效收起。
class DesktopShellLayout extends ConsumerStatefulWidget {
  const DesktopShellLayout({
    super.key,
    required this.content,
    required this.currentIndex,
    required this.onSelect,
  });

  final Widget content;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  /// 顶行高度（系统三钮条，与全局 WindowControlsOverlay 同高）。
  static const double topRowHeight = WindowTitleBar.defaultHeight;

  /// 第二行（胶囊行）高度（792：胶囊 44 高 + 上下各 1 呼吸）。
  static const double capsuleRowHeight = 46;

  /// 内容列左右安全带宽度（786 恢复：胶囊常驻，内容行避让；首页轮播除外）。
  /// 792：84 → 76（12 边距 + 44 胶囊 + 20 呼吸）。
  static const double railWidth = 76;

  /// 顶栏胶囊与搜索框的统一高度（782：实测 50；792 瘦身 50 → 44）。
  static const double capsuleHeight = 44;

  @override
  ConsumerState<DesktopShellLayout> createState() => _DesktopShellLayoutState();
}

class _DesktopShellLayoutState extends ConsumerState<DesktopShellLayout> {
  /// 滚动深度（>24 → 顶栏转磨砂，胶囊加深一档）。
  bool _frosted = false;

  /// 786：胶囊**常驻**（不再随滚动收起）；仅当 push 了非弹窗页
  /// （详情/搜索等）时收起，避免 shell 胶囊从透明 push 页底下透出。
  bool _chromeVisible = true;

  void _onOverlayRouteChanged(bool covered) {
    if (!mounted || covered == !_chromeVisible) return;
    setState(() => _chromeVisible = !covered);
  }

  @override
  void initState() {
    super.initState();
    ShellPushObserver.visibility.addListener(_onShellCoveredChanged);
  }

  @override
  void dispose() {
    ShellPushObserver.visibility.removeListener(_onShellCoveredChanged);
    super.dispose();
  }

  void _onShellCoveredChanged() =>
      _onOverlayRouteChanged(ShellPushObserver.visibility.value);

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final f = n.metrics.pixels > 24;
    if (f != _frosted && mounted) setState(() => _frosted = f);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    // 房间（frameless=false）不画浮动壳——系统标题栏 + 普通布局。
    return ValueListenableBuilder<bool>(
      valueListenable: WindowControls.frameless,
      builder: (context, framelessOn, _) {
        if (!framelessOn || !WindowControls.isSupported) return widget.content;
        final isHome = widget.currentIndex == 0;
        // 786：首页 hero 满屏出血（顶部 0，系统钮/胶囊浮图上）；非首页让出顶行。
        final topInset =
            isHome ? 0.0 : DesktopShellLayout.topRowHeight;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            // 内容列：顶部让出顶栏（**顶栏不通栏内缩**——788 安全区改由
            // 页面 `DesktopSafeBody` 只包 body，AppBar 保持通栏）。
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.only(top: topInset),
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScroll,
                  child: KeyedSubtree(
                    key: const ValueKey('shellContentArea'),
                    child: widget.content,
                  ),
                ),
              ),
            ),
            // 第二行胶囊行（仅首页）：手机同款 SlideHide（向上收起）。
            if (isHome)
              Positioned(
                top: DesktopShellLayout.topRowHeight,
                left: 12,
                right: 12,
                height: DesktopShellLayout.capsuleRowHeight,
                child: SlideHide(
                  visible: _chromeVisible,
                  hideOffset: const Offset(0, -1.2),
                  // 832：标题胶囊 + 搜索胶囊（含滚动磨砂态）保留 standard
                  // shader——根层 minimal 钉档在此子树抬回 standard。
                  child: GlassShaderZone(
                    child: Row(
                      children: [
                        const ServerTitleDropdown(
                          height: DesktopShellLayout.capsuleHeight,
                        ),
                        const Spacer(),
                        DesktopSearchCapsule(frosted: _frosted),
                      ],
                    ),
                  ),
                ),
              ),
            // 内容组胶囊：左侧纵向居中（向左收起）。
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: SlideHide(
                  visible: _chromeVisible,
                  hideOffset: const Offset(-2, 0),
                  // 832：内容胶囊坞（首页/收藏/资源）+ 水滴指示保留 shader。
                  child: GlassShaderZone(
                    child: DesktopCapsuleDock(
                      key: const ValueKey('desktopContentDock'),
                      currentIndex: widget.currentIndex,
                      onSelect: widget.onSelect,
                      items: [
                        DesktopCapsuleItem(
                          label: '首页',
                          iconAsset: NavIcons.outlines[0],
                          activeIconAsset: NavIcons.selected[0],
                          tabIndex: 0,
                        ),
                        DesktopCapsuleItem(
                          label: '收藏',
                          iconAsset: NavIcons.outlines[1],
                          activeIconAsset: NavIcons.selected[1],
                          tabIndex: 1,
                        ),
                        DesktopCapsuleItem(
                          label: '资源',
                          iconAsset: NavIcons.outlines[2],
                          activeIconAsset: NavIcons.selected[2],
                          tabIndex: 2,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // 房间圆胶囊：左下角、仅首页、单个 44×44（792 瘦身，向下收起）。
            if (isHome)
              Positioned(
                left: 12,
                bottom: 12,
                child: SlideHide(
                  visible: _chromeVisible,
                  hideOffset: const Offset(0, 1.5),
                  // 832：房间圆胶囊保留 shader。
                  child: GlassShaderZone(
                    child: const _DesktopRoomCapsule(
                      key: ValueKey('desktopRoomDock'),
                    ),
                  ),
                ),
              ),
            // 工具组胶囊：右侧纵向居中（向右收起）——不含房间。
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: SlideHide(
                  visible: _chromeVisible,
                  hideOffset: const Offset(2, 0),
                  // 832：工具胶囊坞（声网/设置）保留 shader。
                  child: GlassShaderZone(
                    child: DesktopCapsuleDock(
                      key: const ValueKey('desktopToolsDock'),
                      currentIndex: widget.currentIndex,
                      onSelect: widget.onSelect,
                      items: [
                        DesktopCapsuleItem(
                          label: '声网',
                          iconAsset: NavIcons.outlines[3],
                          activeIconAsset: NavIcons.selected[3],
                          tabIndex: 3,
                        ),
                        DesktopCapsuleItem(
                          label: '设置',
                          iconAsset: NavIcons.outlines[4],
                          activeIconAsset: NavIcons.selected[4],
                          tabIndex: 4,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 785：房间 = 单个圆胶囊（792 瘦身 52×52 → 44×44）——图标 = 用户交付的
/// 双形态自绘 PNG，点击弹已有的房间卡片面板（开房/加入房/扫码/房间码）；
/// 面板打开期间图标切选中态（实心），关闭后还原描边。
class _DesktopRoomCapsule extends ConsumerStatefulWidget {
  const _DesktopRoomCapsule({super.key});

  @override
  ConsumerState<_DesktopRoomCapsule> createState() =>
      _DesktopRoomCapsuleState();
}

class _DesktopRoomCapsuleState extends ConsumerState<_DesktopRoomCapsule> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final color = _open ? accent : HimiColors.onGlassInactiveIcon;
    return Semantics(
      button: true,
      label: '房间',
      child: Tooltip(
        message: '房间',
        waitDuration: const Duration(milliseconds: 500),
        child: InkResponse(
          key: const ValueKey('desktopCapsule_房间'),
          onTap: () async {
            if (!mounted) return;
            setState(() => _open = true);
            try {
              final hasServer =
                  ref.read(embyConfigProvider)?.isAuthenticated ?? false;
              await RoomMenuButton.showRoomCard(context, ref,
                  hasServer: hasServer);
            } finally {
              if (mounted) setState(() => _open = false);
            }
          },
          radius: 22,
          child: GlassContainer(
            borderRadius: BorderRadius.circular(UiTokens.radiusLg),
            padding: EdgeInsets.zero,
            showShadow: true,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: TintableIcon(
                  _open ? NavIcons.roomSelected : NavIcons.roomOutline,
                  size: 22,
                  color: color,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 788：页面内容安全区——**只包 body，不包 AppBar**（用户反馈：顶栏
/// 也进安全区会两边空出来）。
///
/// 语义：
/// - Windows 非房间 + 桌面宽度 + 胶囊可见 → body 左右各让 [railWidth]
///   （内容不被常驻胶囊压住）；
/// - 房间（frameless=false）/ 手机 / push 页（胶囊已收起）→ 0；
/// - **781 恒定子树**：始终 Padding，只有内缩值变化，页面 State 不重建。
class DesktopSafeBody extends StatelessWidget {
  const DesktopSafeBody({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!WindowControls.isSupported) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: WindowControls.frameless,
      builder: (context, framelessOn, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: ShellPushObserver.visibility,
          builder: (context, covered, _) {
            final desktop = MediaQuery.sizeOf(context).width >=
                kShellDesktopBreakpoint;
            final inset = (framelessOn && desktop && !covered)
                ? DesktopShellLayout.railWidth
                : 0.0;
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: child,
            );
          },
        );
      },
    );
  }
}

/// 悬浮胶囊坞里的一项。
class DesktopCapsuleItem {
  const DesktopCapsuleItem({
    required this.label,
    this.icon,
    this.activeIcon,
    this.iconAsset,
    this.activeIconAsset,
    this.tabIndex = -1,
    this.onTap,
  });

  final String label;

  /// Material 图标（无自绘资产时的兜底）。
  final IconData? icon;
  final IconData? activeIcon;

  /// 自绘 PNG 资产（705 套件：`NavIcons`/`ComponentIcons`）。
  final String? iconAsset;
  final String? activeIconAsset;

  /// 对应 shell 分支下标（-1 = 纯动作项，不参与选中指示）。
  final int tabIndex;

  /// 动作项直接回调（tab 项走 [DesktopCapsuleDock.onSelect]）。
  final VoidCallback? onTap;
}

/// 纵向悬浮玻璃胶囊：图标列 + 水滴选中指示（手机同款液态玻璃 + 弹簧滑行；
/// 质量走包默认判定——Windows Skia 上由引擎封顶 standard 真折射）。
class DesktopCapsuleDock extends ConsumerWidget {
  const DesktopCapsuleDock({
    super.key,
    required this.items,
    required this.currentIndex,
    this.onSelect,
  });

  final List<DesktopCapsuleItem> items;
  final int currentIndex;
  final ValueChanged<int>? onSelect;

  /// 785：瘦长胶囊——内容宽 44（+左右各 4 内边距 = 52），单项高 52；
  /// 比例：3 项 52×164、2 项 52×112（不再是矮胖的 58×150/104）。
  /// 792：厚度再削——内容宽 44 → 36（总宽 52 → 44）；**长度不变**
  /// （单项高仍 52，3 项总高仍 164、2 项仍 112）。
  static const double dockWidth = 36;
  static const double itemHeight = 52;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glassOn = ref.watch(settingsProvider.select((s) => s.glassUi));
    final selectedLocal =
        items.indexWhere((it) => it.tabIndex >= 0 && it.tabIndex == currentIndex);
    final count = items.length;

    Widget indicator;
    if (selectedLocal < 0 || count == 0) {
      indicator = const SizedBox.shrink();
    } else {
      final t = count == 1 ? 0.0 : (-1.0 + 2.0 * selectedLocal / (count - 1));
      indicator = Positioned.fill(
        child: IgnorePointer(
          child: AnimatedAlign(
            // 水滴弹簧滑行：easeOutBack 带过冲，与手机胶囊同观感。
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutBack,
            alignment: Alignment(0, t),
            child: SizedBox(
              width: DesktopCapsuleDock.dockWidth - 4,
              height: DesktopCapsuleDock.itemHeight - 4,
              child: _DropIndicator(glassOn: glassOn),
            ),
          ),
        ),
      );
    }

    return GlassContainer(
      borderRadius: BorderRadius.circular(UiTokens.radiusLg),
      padding: const EdgeInsets.all(4),
      showShadow: true,
      child: SizedBox(
        width: dockWidth,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            indicator,
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < count; i++)
                  _CapsuleButton(
                    item: items[i],
                    selected: i == selectedLocal,
                    onTap: () {
                      final it = items[i];
                      if (it.onTap != null) {
                        it.onTap!();
                      } else if (it.tabIndex >= 0) {
                        onSelect?.call(it.tabIndex);
                      }
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CapsuleButton extends ConsumerWidget {
  const _CapsuleButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final DesktopCapsuleItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = Theme.of(context).colorScheme.primary;
    final color = selected ? accent : HimiColors.onGlassInactiveIcon;
    final asset = selected
        ? (item.activeIconAsset ?? item.iconAsset)
        : item.iconAsset;
    final iconData = selected
        ? (item.activeIcon ?? item.icon)
        : item.icon;
    final Widget glyph;
    if (asset != null) {
      // 784：自绘 PNG（705 套件）优先——TintableIcon 按主题色着色。
      // 792：22 → 20（胶囊内容宽 44 → 36，20 图标左右各 8 才不挤）。
      glyph = TintableIcon(
        asset,
        size: 20,
        color: color,
        semanticLabel: item.label,
      );
    } else if (iconData != null) {
      glyph = Icon(iconData, size: 20, color: color);
    } else {
      glyph = const SizedBox(width: 20, height: 20);
    }
    return Semantics(
      button: true,
      label: item.label,
      child: Tooltip(
        message: item.label,
        waitDuration: const Duration(milliseconds: 500),
        child: InkResponse(
          key: ValueKey('desktopCapsule_${item.label}'),
          onTap: onTap,
          radius: 18,
          containedInkWell: false,
          child: SizedBox(
            width: DesktopCapsuleDock.dockWidth,
            height: DesktopCapsuleDock.itemHeight,
            child: glyph,
          ),
        ),
      ),
    );
  }
}

/// 水滴指示器：与手机导航同判定——玻璃开走包默认质量（Windows Skia 由
/// 引擎封顶 standard 真折射透镜）；关玻璃降级 minimal（零 shader 磨砂）。
class _DropIndicator extends StatelessWidget {
  const _DropIndicator({required this.glassOn});

  final bool glassOn;

  @override
  Widget build(BuildContext context) {
    if (!glassOn) {
      final hc = HimiColors.of(context);
      return DecoratedBox(
        decoration: BoxDecoration(
          color: hc.navIndicator,
          // 792：指示器 32×48 → 圆角 16（半宽）。
          borderRadius: BorderRadius.circular(UiTokens.radiusMd),
        ),
      );
    }
    // AnimatedGlassIndicator 内部用 Positioned 铺满，必须置于 Stack 内。
    return Stack(
      fit: StackFit.expand,
      children: [
        lg.AnimatedGlassIndicator(
          direction: Axis.vertical,
          itemCount: 1,
          alignment: Alignment.center,
          velocity: 0,
          thickness: 1.0,
          // 782/784：不再写死 minimal——与手机 GlassTabBar 同解析
          // （premium 请求在 Skia 由引擎自动封顶 standard，见上游
          // PLATFORM_SUPPORT：Windows = standard 轻量 shader 真玻璃）。
          quality: lg.GlassQuality.premium,
          indicatorColor: HimiColors.of(context).navIndicator,
          isBackgroundIndicator: false,
          paintBackground: true,
          paintGlass: true,
        ),
      ],
    );
  }
}

/// 右上搜索胶囊：即时搜索 + 下拉建议（300ms 防抖）；高度与标题胶囊同高。
class DesktopSearchCapsule extends ConsumerStatefulWidget {
  const DesktopSearchCapsule({super.key, this.frosted = false});

  final bool frosted;

  @override
  ConsumerState<DesktopSearchCapsule> createState() =>
      _DesktopSearchCapsuleState();
}

class _DesktopSearchCapsuleState extends ConsumerState<DesktopSearchCapsule> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  final LayerLink _link = LayerLink();
  final OverlayPortalController _portal = OverlayPortalController();
  Timer? _debounce;
  List<GlobalSearchResult> _results = const [];

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) {
        // 稍候再收，给下拉项的点击留时间。
        Future.delayed(const Duration(milliseconds: 150), () {
          if (mounted && !_focus.hasFocus) {
            if (_portal.isShowing) _portal.hide();
            setState(() {});
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    final q = text.trim();
    if (q.isEmpty) {
      setState(() => _results = const []);
      if (_portal.isShowing) _portal.hide();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final servers = ref.read(embyServerListProvider);
      List<GlobalSearchResult> results = const [];
      try {
        results = await ref.read(globalSearchProvider).search(q, servers);
      } catch (_) {}
      if (!mounted) return;
      setState(() => _results = results.take(4).toList());
      if (_results.isNotEmpty && !_portal.isShowing) _portal.show();
    });
  }

  void _openFull() {
    final q = _controller.text.trim();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GlobalSearchScreen(initialQuery: q),
      ),
    );
  }

  void _openItem(GlobalSearchResult r) {
    if (_portal.isShowing) _portal.hide();
    _focus.unfocus();
    context.push(
      '/detail/${r.item.id}?server=${Uri.encodeComponent(r.server.id)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) {
        return CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: Alignment.bottomRight,
          followerAnchor: Alignment.topRight,
          offset: const Offset(0, 8),
          child: SizedBox(
            width: 340,
            child: _buildSuggestions(context),
          ),
        );
      },
      child: CompositedTransformTarget(
        link: _link,
        child: _CapsulePill(
          frosted: widget.frosted,
          child: SizedBox(
            width: 340,
            height: DesktopShellLayout.capsuleHeight -
                2 * _CapsulePill.verticalPadding,
            child: Row(
              children: [
                const SizedBox(width: 12),
                const TintableIcon(
                  ComponentIcons.search,
                  size: 18,
                  color: HimiColors.onGlassPrimary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const ValueKey('desktopSearchField'),
                    controller: _controller,
                    focusNode: _focus,
                    onChanged: _onChanged,
                    onSubmitted: (_) => _openFull(),
                    textInputAction: TextInputAction.search,
                    cursorColor: Theme.of(context).colorScheme.primary,
                    style: const TextStyle(
                        fontSize: 13, color: HimiColors.onGlassPrimary),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: '搜索影片、剧集、演员…',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: HimiColors.onGlassSecondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSuggestions(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: GlassContainer(
        borderRadius: const BorderRadius.all(Radius.circular(18)),
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final r in _results)
              InkWell(
                onTap: () => _openItem(r),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.movie_outlined,
                          size: 16, color: HimiColors.onGlassMuted),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          r.item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13, color: HimiColors.onGlassPrimary),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        r.server.label,
                        style: const TextStyle(
                            fontSize: 11, color: HimiColors.onGlassMuted),
                      ),
                    ],
                  ),
                ),
              ),
            const Divider(height: 1, color: HimiColors.onGlassDivider),
            InkWell(
              onTap: _openFull,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    const TintableIcon(
                      ComponentIcons.search,
                      size: 16,
                      color: HimiColors.onGlassMuted,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '查看全部结果',
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: HimiColors.onGlassPrimary),
                    ),
                    const Spacer(),
                    const Icon(Icons.keyboard_return,
                        size: 14, color: HimiColors.onGlassMuted),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 顶栏胶囊的玻璃外框（透明 ⇄ 磨砂两种不透明度）。
class _CapsulePill extends StatelessWidget {
  const _CapsulePill({required this.child, this.frosted = false});

  final Widget child;
  final bool frosted;

  static const double verticalPadding = 6;

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      // 792：胶囊高 44 → 圆角 22（半高，严格药丸形）。
      borderRadius: BorderRadius.circular(UiTokens.radiusLg),
      padding: const EdgeInsets.symmetric(
          horizontal: 14, vertical: verticalPadding),
      // 799：亮/暗同为 14% 磨砂态 / 8% 常态（与 hc.glassTint 同级）。
      tint: frosted
          ? (HimiColors.of(context).isDark
              ? const Color(0x24000000)
              : const Color(0x14FFFFFF))
          : HimiColors.of(context).glassTint,
      showShadow: true,
      child: child,
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/search/global_search_screen.dart';
import 'package:himi_syncwatch/services/global_search_service.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/room_menu_button.dart';
import 'package:himi_syncwatch/widgets/server_title_dropdown.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';
import 'package:himi_syncwatch/widgets/window_title_bar.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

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
/// **防遮挡（v5 硬规则）**：非首页内容列左右各留 [kRailWidth] 安全带；
/// 首页 hero 全宽出血（装饰图允许从胶囊下穿过），其余行由首页自加安全带。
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

  /// 第二行（胶囊行）高度。
  static const double capsuleRowHeight = 52;

  /// 内容列左右安全带宽度（容下 60 宽胶囊 + 12 边距 + 12 间隙）。
  static const double railWidth = 84;

  /// 顶栏胶囊与搜索框的统一高度（782：实测 50，两胶囊严格同高）。
  static const double capsuleHeight = 50;

  @override
  ConsumerState<DesktopShellLayout> createState() => _DesktopShellLayoutState();
}

class _DesktopShellLayoutState extends ConsumerState<DesktopShellLayout> {
  /// 滚动深度（>24 → 顶栏转磨砂，胶囊加深一档）。
  bool _frosted = false;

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
        final topInset = DesktopShellLayout.topRowHeight +
            (isHome ? DesktopShellLayout.capsuleRowHeight : 0);
        // 首页 hero 全宽出血（装饰图）；其余 tab 走双轨安全带。
        final sideInset =
            isHome ? 0.0 : DesktopShellLayout.railWidth;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            // 内容列：顶部让出顶栏（首页多让一行），左右安全带。
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.only(
                  top: topInset,
                  left: sideInset,
                  right: sideInset,
                ),
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScroll,
                  child: KeyedSubtree(
                    key: const ValueKey('shellContentArea'),
                    child: widget.content,
                  ),
                ),
              ),
            ),
            // 第二行胶囊行（仅首页）：老形态服务器胶囊居左、搜索胶囊居右。
            if (isHome)
              Positioned(
                top: DesktopShellLayout.topRowHeight,
                left: 12,
                right: 12,
                height: DesktopShellLayout.capsuleRowHeight,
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
            // 内容组胶囊：左侧、纵向居中。
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 12),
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
            // 房间圆胶囊：左下角，**仅首页**。
            if (isHome)
              Positioned(
                left: 12,
                bottom: 12,
                child: DesktopCapsuleDock(
                  key: const ValueKey('desktopRoomDock'),
                  currentIndex: -1,
                  items: [
                    DesktopCapsuleItem(
                      label: '开房间',
                      iconAsset: ComponentIcons.roomCreate,
                      onTap: () =>
                          RoomMenuButton.showCreateRoom(context, ref),
                    ),
                    DesktopCapsuleItem(
                      label: '加入房间',
                      iconAsset: ComponentIcons.roomJoin,
                      onTap: () =>
                          RoomMenuButton.showJoinRoomDialog(context, ref),
                    ),
                  ],
                ),
              ),
            // 工具组胶囊：右侧、纵向居中（与内容胶囊对称）——不含房间。
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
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
          ],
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

  static const double _itemExtent = 46;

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
              width: _itemExtent - 4,
              height: _itemExtent - 4,
              child: _DropIndicator(glassOn: glassOn),
            ),
          ),
        ),
      );
    }

    return GlassContainer(
      borderRadius: BorderRadius.circular(28),
      padding: const EdgeInsets.all(6),
      showShadow: true,
      child: SizedBox(
        width: _itemExtent,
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
    final color = selected ? accent : Colors.white.withValues(alpha: 0.82);
    final asset = selected
        ? (item.activeIconAsset ?? item.iconAsset)
        : item.iconAsset;
    final iconData = selected
        ? (item.activeIcon ?? item.icon)
        : item.icon;
    final Widget glyph;
    if (asset != null) {
      // 784：自绘 PNG（705 套件）优先——TintableIcon 按主题色着色。
      glyph = TintableIcon(
        asset,
        size: 22,
        color: color,
        semanticLabel: item.label,
      );
    } else if (iconData != null) {
      glyph = Icon(iconData, size: 22, color: color);
    } else {
      glyph = const SizedBox(width: 22, height: 22);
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
          radius: 24,
          containedInkWell: false,
          child: SizedBox(
            width: DesktopCapsuleDock._itemExtent,
            height: DesktopCapsuleDock._itemExtent,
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
      return DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(21),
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
          indicatorColor: Colors.white.withValues(alpha: 0.14),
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
      setState(() => _results = results.take(6).toList());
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
            width: 380,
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
                const Icon(Icons.search, size: 18, color: Colors.white70),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const ValueKey('desktopSearchField'),
                    controller: _controller,
                    focusNode: _focus,
                    onChanged: _onChanged,
                    onSubmitted: (_) => _openFull(),
                    textInputAction: TextInputAction.search,
                    cursorColor: Colors.white,
                    style: const TextStyle(fontSize: 13, color: Colors.white),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: '搜索影片、剧集、演员…',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: Colors.white.withValues(alpha: 0.5),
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
                      Icon(Icons.movie_outlined,
                          size: 16,
                          color: Colors.white.withValues(alpha: 0.55)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          r.item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13, color: Colors.white),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        r.server.label,
                        style: TextStyle(
                            fontSize: 11,
                            color: Colors.white.withValues(alpha: 0.5)),
                      ),
                    ],
                  ),
                ),
              ),
            const Divider(height: 1, color: Color(0x22FFFFFF)),
            InkWell(
              onTap: _openFull,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.search,
                        size: 16, color: Colors.white.withValues(alpha: 0.7)),
                    const SizedBox(width: 10),
                    Text(
                      '查看全部结果',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.85)),
                    ),
                    const Spacer(),
                    Icon(Icons.keyboard_return,
                        size: 14, color: Colors.white.withValues(alpha: 0.4)),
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
      borderRadius: BorderRadius.circular(24),
      padding: const EdgeInsets.symmetric(
          horizontal: 14, vertical: verticalPadding),
      tint: frosted ? const Color(0x33000000) : const Color(0x1AFFFFFF),
      showShadow: true,
      child: child,
    );
  }
}
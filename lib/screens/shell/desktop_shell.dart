import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/search/global_search_screen.dart';
import 'package:himi_syncwatch/services/global_search_service.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/room_menu_button.dart';
import 'package:himi_syncwatch/widgets/window_title_bar.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

/// 782（v8 桌面沉浸式壳）：左侧无侧边栏、无连体标题栏——改为
/// 「顶行系统钮 + 第二行（标题胶囊居左 / 搜索胶囊居右）+ 三组悬浮胶囊」。
///
/// 布局（仅 Windows 非房间 frameless 态）：
/// - 顶行（0..44）：全宽拖拽带 + 裸露系统三钮（复用全局 WindowControlsOverlay）
/// - 第二行（44..96）：标题胶囊（HIMI + 服务器切换）居左、搜索胶囊居右
/// - 左侧纵向居中：内容组胶囊（首页/收藏/资源）
/// - 左下角：房间组胶囊（开房/加入房）
/// - 右下角：工具组胶囊（声网/设置）
///
/// **防遮挡（v5 硬规则）**：内容列左右各留 [kRailWidth] 安全带，滚动内容
/// 任何位置都不经过胶囊所在竖带；Hero 大图等装饰可按需在全宽底层自绘。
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
        final topInset = DesktopShellLayout.topRowHeight +
            DesktopShellLayout.capsuleRowHeight;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            // 内容列：左右安全带 + 顶栏下沉（永远不被胶囊遮挡）。
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.only(
                  top: topInset,
                  left: DesktopShellLayout.railWidth,
                  right: DesktopShellLayout.railWidth,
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
            // 第二行胶囊行：标题胶囊居左、搜索胶囊居右。
            Positioned(
              top: DesktopShellLayout.topRowHeight,
              left: 12,
              right: 12,
              height: DesktopShellLayout.capsuleRowHeight,
              child: Row(
                children: [
                  DesktopServerCapsule(frosted: _frosted),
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
                      icon: Icons.home_outlined,
                      activeIcon: Icons.home_rounded,
                      label: '首页',
                      tabIndex: 0,
                    ),
                    DesktopCapsuleItem(
                      icon: Icons.favorite_border,
                      activeIcon: Icons.favorite,
                      label: '收藏',
                      tabIndex: 1,
                    ),
                    DesktopCapsuleItem(
                      icon: Icons.video_library_outlined,
                      activeIcon: Icons.video_library,
                      label: '资源',
                      tabIndex: 2,
                    ),
                  ],
                ),
              ),
            ),
            // 房间组胶囊：左下角。
            Positioned(
              left: 12,
              bottom: 12,
              child: DesktopCapsuleDock(
                key: const ValueKey('desktopRoomDock'),
                currentIndex: -1,
                items: [
                  DesktopCapsuleItem(
                    icon: Icons.add_box_outlined,
                    activeIcon: Icons.add_box,
                    label: '开房间',
                    onTap: () => RoomMenuButton.showCreateRoom(context, ref),
                  ),
                  DesktopCapsuleItem(
                    icon: Icons.login_outlined,
                    activeIcon: Icons.login,
                    label: '加入房间',
                    onTap: () => RoomMenuButton.showJoinRoomDialog(context, ref),
                  ),
                ],
              ),
            ),
            // 工具组胶囊：右下角。
            Positioned(
              right: 12,
              bottom: 12,
              child: DesktopCapsuleDock(
                key: const ValueKey('desktopToolsDock'),
                currentIndex: widget.currentIndex,
                onSelect: widget.onSelect,
                items: [
                  DesktopCapsuleItem(
                    icon: Icons.graphic_eq,
                    activeIcon: Icons.graphic_eq,
                    label: '声网',
                    tabIndex: 3,
                  ),
                  DesktopCapsuleItem(
                    icon: Icons.settings_outlined,
                    activeIcon: Icons.settings,
                    label: '设置',
                    tabIndex: 4,
                  ),
                ],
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
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.tabIndex = -1,
    this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;

  /// 对应 shell 分支下标（-1 = 纯动作项，不参与选中指示）。
  final int tabIndex;

  /// 动作项直接回调（tab 项走 [DesktopCapsuleDock.onSelect]）。
  final VoidCallback? onTap;
}

/// 纵向悬浮玻璃胶囊：图标列 + 水滴选中指示（同手机底部导航的液态玻璃
/// + 弹簧滑行动效 / 设置关玻璃时降级纯色）。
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
            child: Icon(
              selected ? item.activeIcon : item.icon,
              size: 22,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

/// 水滴指示器：玻璃开 = 液态玻璃透镜；关 = 半透明纯色胶囊（降级）。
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
          quality: lg.GlassQuality.minimal,
          indicatorColor: Colors.white.withValues(alpha: 0.14),
          isBackgroundIndicator: false,
          paintBackground: true,
          paintGlass: true,
        ),
      ],
    );
  }
}

/// 左上角「标题 / 服务器切换」胶囊：HIMI + 当前服务器名 + ▾。
class DesktopServerCapsule extends ConsumerWidget {
  const DesktopServerCapsule({super.key, this.frosted = false});

  final bool frosted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(embyConfigProvider);
    final servers = ref.watch(embyServerListProvider);
    final label = current?.label ?? '未连接服务器';
    return PopupMenuButton<EmbyServerConfig>(
      tooltip: '切换服务器',
      offset: const Offset(0, 44),
      color: const Color(0xF01A1D23),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0x33FFFFFF)),
      ),
      onSelected: (server) async {
        if (current?.id == server.id) return;
        ref.read(embyConfigProvider.notifier).setConfig(server);
        await ref.read(embyAuthServiceProvider).saveSelectedServerId(server.id);
      },
      itemBuilder: (context) => [
        for (final s in servers)
          PopupMenuItem<EmbyServerConfig>(
            value: s,
            child: Row(
              children: [
                Icon(
                  s.id == current?.id
                      ? Icons.check_circle
                      : Icons.circle_outlined,
                  size: 18,
                  color: s.id == current?.id
                      ? Theme.of(context).colorScheme.primary
                      : Colors.white54,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
        if (servers.isNotEmpty) const PopupMenuDivider(),
        PopupMenuItem<EmbyServerConfig>(
          onTap: () => context.go('/servers'),
          child: const Row(
            children: [
              Icon(Icons.dns_outlined, size: 18, color: Colors.white70),
              SizedBox(width: 10),
              Text('管理服务器…', style: TextStyle(fontSize: 14)),
            ],
          ),
        ),
      ],
      child: _CapsulePill(
        frosted: frosted,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'HIMI',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 10),
            Container(width: 1, height: 14, color: Colors.white24),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withValues(alpha: 0.9),
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.expand_more, size: 16, color: Colors.white70),
          ],
        ),
      ),
    );
  }
}

/// 顶栏居中/居右的搜索胶囊：即时搜索 + 下拉建议（300ms 防抖）。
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
        results =
            await ref.read(globalSearchProvider).search(q, servers);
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
    final serverId = r.server.id;
    context.push(
      '/detail/${r.item.id}?server=${Uri.encodeComponent(serverId)}',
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
            height: 38,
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

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      borderRadius: BorderRadius.circular(24),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      tint: frosted
          ? const Color(0x33000000)
          : const Color(0x1AFFFFFF),
      showShadow: true,
      child: child,
    );
  }
}

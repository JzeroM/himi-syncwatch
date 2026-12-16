import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:himi_syncwatch/core/himi_colors.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/utils/motion.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';

/// 当前 Emby 服务器标题玻璃胶囊，点击/OK 打开下拉切换首页来源或服务器。
///
/// TV 模式整颗胶囊是**单个焦点**（v1.2.31）：名称与 ▾ 同属一个
/// [TvFocusable]，OK = 打开下拉；回首页不再由标题承担（遥控器
/// 返回键在非首页标签即可回首页，见 `MainShell._handleBack`）。
/// 无服务器时仍可打开下拉，用于选择 TMDB 聚合模式。
class ServerTitleDropdown extends ConsumerWidget {
  const ServerTitleDropdown({super.key, this.height = UiTokens.topCapsuleHeight});

  /// 胶囊高度（782：桌面顶栏对齐搜索框，传 50；TV/手机默认 44 不变）。
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(embyConfigProvider);
    final seenServerIds = <String>{};
    final dedupedServers = <EmbyServerConfig>[];
    for (final s in ref.watch(embyServerListProvider)) {
      if (seenServerIds.add(s.serverId)) {
        dedupedServers.add(s);
      }
    }

    final tmdbActive = ref.watch(settingsProvider.select((s) => s.isTmdbHome));
    final label = tmdbActive ? 'TMDB' : (current?.label ?? 'HIMI');
    final icon = tmdbActive ? Icons.local_movies_outlined : Icons.dns_outlined;

    return Builder(
      builder: (titleContext) => TvFocusable(
        // 整颗胶囊一个焦点环（圆角与胶囊一致），OK 即打开服务器下拉
        radius: 24,
        onTap: () => _showServerMenu(
          titleContext,
          ref,
          current: current,
          servers: dedupedServers,
        ),
        child: GlassContainer(
          borderRadius: const BorderRadius.all(Radius.circular(24)),
          padding: const EdgeInsets.only(left: 10, right: 2),
          showShadow: false,
          // 704+：两胶囊统一显式 44 高（不靠内容撑——左标题字号与右图标
          // 钮尺寸不同，靠内容撑必然一高一矮）。
          child: SizedBox(
            height: height,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: _labelRow(context, label, icon)),
                // ▾ 为纯装饰（不再单独聚焦），点击落点由外层胶囊统一接管
                const Padding(
                  padding: EdgeInsets.only(left: 2, right: 6),
                  // 706：24 → 20（与 15px 标题配重，不再喧宾夺主）。
                  child: Icon(Icons.arrow_drop_down,
                      size: 20, color: HimiColors.onGlassPrimary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _labelRow(BuildContext context, String label, IconData icon) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: HimiColors.onGlassPrimary),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            // 706：显式 15px；801：胶囊前景纯白（亮色浅玻璃同暗色）。
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              height: 1.2,
              color: HimiColors.onGlassPrimary,
            ),
          ),
        ),
      ],
    );
  }

  /// 标题下方锚定的液态玻璃服务器下拉层（替代 Material PopupMenu）。
  void _showServerMenu(
    BuildContext titleContext,
    WidgetRef ref, {
    required EmbyServerConfig? current,
    required List<EmbyServerConfig> servers,
  }) {
    final box = titleContext.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final screenW = MediaQuery.sizeOf(titleContext).width;

    showGeneralDialog<void>(
      context: titleContext,
      barrierDismissible: true,
      barrierLabel: '关闭服务器列表',
      barrierColor: Colors.black.withValues(alpha: 0.30),
      // 700（补充 #2）：弹层转场时长走 [MotionTransition] 全站统一。
      transitionDuration: MotionTransition.modalIn,
      pageBuilder: (dialogContext, _, __) {
        final tmdbActive = ref.read(settingsProvider).isTmdbHome;
        var left = rect.left < 12 ? 12.0 : rect.left;
        var width = math.min(math.max(rect.width, 220.0), screenW - left - 12);
        if (left + width > screenW - 12) {
          left = math.max(12.0, screenW - 12 - width);
        }
        return Stack(
          children: [
            Positioned(
              left: left,
              top: rect.bottom + 8,
              width: width,
              child: Material(
                type: MaterialType.transparency,
                child: GlassContainer(
                  borderRadius: const BorderRadius.all(Radius.circular(20)),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 300),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildTmdbRow(dialogContext, ref),
                          const Divider(height: 1, color: HimiColors.onGlassDivider),
                          if (servers.isEmpty)
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              child: const Text(
                                '未添加服务器',
                                style: TextStyle(color: HimiColors.onGlassMuted),
                              ),
                            )
                          else
                            for (final s in servers)
                              _buildServerRow(
                                dialogContext,
                                ref,
                                s,
                                active: !tmdbActive && current?.id == s.id,
                                autofocus: !tmdbActive && current?.id == s.id,
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.06),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  Widget _buildTmdbRow(BuildContext dialogContext, WidgetRef ref) {
    final active = ref.read(settingsProvider).isTmdbHome;
    // 727：勾选图标跟主题色（拍板，原写死绿色）。
    final accent = UiTokens.navAccent(
        ref.watch(settingsProvider.select((s) => s.themeColor)));
    void select() {
      Navigator.pop(dialogContext);
      if (active) return;
      ref.read(settingsProvider.notifier).update(homeSourceMode: 'tmdb');
    }

    return TvFocusable(
      key: const ValueKey('tmdbSourceRow'),
      radius: 12,
      scale: 1.0,
      autofocus: active,
      onTap: select,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Icon(
              active ? Icons.check_circle : Icons.local_movies_outlined,
              size: 18,
              color: active ? accent : HimiColors.onGlassSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'TMDB 聚合',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: HimiColors.onGlassPrimary,
                  fontWeight: active ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildServerRow(
    BuildContext dialogContext,
    WidgetRef ref,
    EmbyServerConfig server, {
    required bool active,
    required bool autofocus,
  }) {
    // 727：勾选图标跟主题色（拍板，原写死绿色）。
    final accent = UiTokens.navAccent(
        ref.watch(settingsProvider.select((s) => s.themeColor)));
    void select() {
      Navigator.pop(dialogContext);
      _selectServer(ref, server);
    }

    // TV：每行一个焦点（焦点环 + 方向键遍历，v1.2.32 回归；
    // 此前是裸 InkWell，遥控器选服务器时无焦点框）
    return TvFocusable(
      key: ValueKey('serverRow_${server.id}'),
      radius: 12,
      scale: 1.0,
      autofocus: autofocus,
      onTap: select,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            if (active)
              Icon(Icons.check_circle, size: 18, color: accent)
            else
              const Icon(Icons.dns_outlined, size: 18, color: HimiColors.onGlassSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                server.label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: HimiColors.onGlassPrimary,
                  fontWeight: active ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectServer(WidgetRef ref, EmbyServerConfig server) async {
    final current = ref.read(embyConfigProvider);
    final wasTmdb = ref.read(settingsProvider).isTmdbHome;
    if (current?.id == server.id) {
      if (wasTmdb) {
        ref.read(settingsProvider.notifier).update(homeSourceMode: 'server');
      }
      return;
    }
    ref.read(embyConfigProvider.notifier).setConfig(server);
    if (wasTmdb) {
      ref.read(settingsProvider.notifier).update(homeSourceMode: 'server');
    }
    await ref.read(embyAuthServiceProvider).saveSelectedServerId(server.id);
  }
}

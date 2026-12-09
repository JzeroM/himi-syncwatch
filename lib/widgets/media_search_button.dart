import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/search/global_search_screen.dart';
import 'package:himi_syncwatch/screens/search/remote_search_screen.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';

/// 打开聚合搜索页（手机本机 / TV 远程）——首页顶栏搜索钮与①款导航栏
/// 搜索钮共用的唯一入口（702：搜索界面留在现位，导航钮只做启动器）。
void openMediaSearch(BuildContext context, {required bool tvMode}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          tvMode ? const RemoteSearchScreen() : const GlobalSearchScreen(),
    ),
  );
}

/// 顶部「搜索」入口按钮：已认证服务器存在时可点，打开聚合搜索。
///
/// 从首页 AppBar 迁出为共享组件：TV 顶栏与首页顶栏（非 TV）复用。
/// TV 模式打开扫码远程搜索页（手机搜索电视打开，附「电视本机搜索」备选），
/// 非 TV 打开本机搜索页；TV 模式按钮为 [TvFocusable] 焦点环形态。
class MediaSearchButton extends ConsumerWidget {
  const MediaSearchButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 原首页逻辑：仅已认证服务器时展示搜索入口
    final hasServer = ref.watch(embyConfigProvider)?.isAuthenticated ?? false;
    if (!hasServer) return const SizedBox.shrink();

    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    if (!tvMode) {
      return IconButton(
        // 705：换自绘 search PNG（Material 放大镜兜底）。
        icon: const TintableIcon(
          ComponentIcons.search,
          size: UiTokens.topCapsuleIconSize,
          fallback: Icons.search,
        ),
        padding: EdgeInsets.zero,
        // 704：tapTargetSize shrinkWrap——否则 Material 48×48 触控垫把
        // 胶囊撑大（constraints 只是下限，视觉缩不动的根因）。
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        // 704+：渲染盒 40×40（父级 SizedBox 44 内垂直居中），与标题胶囊
        // 同高同视觉密度。
        constraints: const BoxConstraints(
          minWidth: UiTokens.topCapsuleButtonSize,
          minHeight: UiTokens.topCapsuleButtonSize,
        ),
        onPressed: () => _openSearch(context, tvMode: false),
      );
    }
    return TvFocusable(
      radius: 12,
      onTap: () => _openSearch(context, tvMode: true),
      child: const SizedBox(
        width: 44,
        height: 44,
        child: TintableIcon(
          ComponentIcons.search,
          fallback: Icons.search,
          // 716：显式尺寸——此前不传走隐式 IconTheme 默认 24，与导航项
          // 的 20 不一致（「搜索偏大」根因）。
          // 717：照手机端比例（搜索比导航大 2）整体放大 → 26。
          size: UiTokens.tvTopSearchIconSize,
        ),
      ),
    );
  }

  void _openSearch(BuildContext context, {required bool tvMode}) {
    openMediaSearch(context, tvMode: tvMode);
  }
}

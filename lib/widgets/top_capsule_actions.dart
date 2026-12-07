import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/shell/nav_bar_registry.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/media_search_button.dart';
import 'package:himi_syncwatch/widgets/room_menu_button.dart';

/// 首页顶栏右上角胶囊（房间 + 搜索）。
///
/// 704+：与左侧标题胶囊**统一显式 44 高**（[UiTokens.topCapsuleHeight]）。
/// 此前两侧都靠内容撑高度——左标题字号撑 ~42、右图标钮撑 32，必然一高一矮
/// （真机回归：右边明显偏小）。现胶囊壳锁定高度，图标钮取
/// [UiTokens.topCapsuleButtonSize]（40）垂直居中，两侧永久齐平。
///
/// 698 N28：②款水滴分裂导航——房间入口移至「开房/加入」子滴，顶栏只留
/// 搜索，胶囊随单钮自适应收窄；①款保留房间钮。
class TopCapsuleActions extends ConsumerWidget {
  const TopCapsuleActions({super.key, this.qrScan, this.imageScan});

  /// 测试注入点：见 [RoomMenuButton.qrScan]。
  final Future<String?> Function()? qrScan;

  /// 测试注入点：见 [RoomMenuButton.imageScan]。
  final Future<String?> Function()? imageScan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GlassContainer(
      // 全圆 24（≥半高自动钳为胶囊）。
      borderRadius: const BorderRadius.all(Radius.circular(24)),
      padding: const EdgeInsets.symmetric(horizontal: 2),
      showShadow: false,
      child: SizedBox(
        height: UiTokens.topCapsuleHeight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (NavBarStyle.shouldShowRoomMenu(
                ref.watch(settingsProvider.select((s) => s.navBarStyle))))
              RoomMenuButton(qrScan: qrScan, imageScan: imageScan),
            const MediaSearchButton(),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/utils/asset_image.dart';

/// 可染色 PNG 图标（705）：`assets/icons/nav/` 全白 + 透明底（alpha 蒙版），
/// 颜色不烘焙在图里——运行时 `BlendMode.srcIn` 任意染色，选中态跟随主题色
/// （见 [UiTokens.navAccent]）。
///
/// - 按显示尺寸解码（[cacheWidthFor]），512² 原图不直接解码防卡首帧；
/// - [color] 为 null 时**跟随 IconTheme**（①款 GlassTabBar 的包内着色
///   管线经 IconTheme 传色，透传即可）；
/// - 资源缺失/解码失败兜底 [fallback]（Material 图标）——不白屏不塌版。
class TintableIcon extends StatelessWidget {
  const TintableIcon(
    this.asset, {
    super.key,
    this.size,
    this.color,
    this.fallback,
    this.semanticLabel,
  });

  /// 资产路径（`assets/icons/nav/xxx.png`）。
  final String asset;

  /// 显示边长（正方）；null = 跟随 [IconTheme] 尺寸（①款 GlassTabBar 管线）。
  final double? size;

  /// 染色；null = 跟随 [IconTheme]（外层管线定色，如 GlassTabBar）。
  final Color? color;

  /// 资源缺失兜底 Material 图标。
  final IconData? fallback;

  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final tint = color ?? iconTheme.color ?? Colors.white;
    final side = size ?? iconTheme.size ?? 24.0;
    // 【布局坑】Image 不像 Icon 受 size 参数约束布局——cacheWidth 只管
    // 解码分辨率，布局仍按原图 → 512px 图撑爆 Column。必须 SizedBox 固盒。
    return SizedBox(
      width: side,
      height: side,
      child: ColorFiltered(
        colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
        child: assetImage(
          context,
          asset,
          displayWidth: side,
          semanticLabel: semanticLabel,
          errorBuilder: (context, error, stack) => fallback == null
              ? SizedBox(width: side, height: side)
              : Icon(fallback, size: side, color: tint),
        ),
      ),
    );
  }
}

/// 底部导航五格图标资产（705：Material Icons → 自绘 PNG）。
///
/// outline/selected 成对；①②③款导航 + 桌面侧栏 + TV 顶栏共用（各壳
/// 自行决定染色，选中态统一 [UiTokens.navAccent]）。
class NavIcons {
  const NavIcons._();

  static const List<String> outlines = [
    'assets/icons/nav/nav_home_outline.png',
    'assets/icons/nav/nav_favorite_outline.png',
    'assets/icons/nav/nav_resources_outline.png',
    'assets/icons/nav/nav_agora_outline.png',
    'assets/icons/nav/nav_settings_outline.png',
  ];

  static const List<String> selected = [
    'assets/icons/nav/nav_home_selected.png',
    'assets/icons/nav/nav_favorite_selected.png',
    'assets/icons/nav/nav_resources_selected.png',
    'assets/icons/nav/nav_agora_selected.png',
    'assets/icons/nav/nav_settings_selected.png',
  ];
}

/// 房间/组件图标资产（705）。
class ComponentIcons {
  const ComponentIcons._();

  static const String back = 'assets/icons/nav/back.png';
  static const String search = 'assets/icons/nav/search.png';
  static const String roomCreate = 'assets/icons/nav/room_create.png';
  static const String roomJoin = 'assets/icons/nav/room_join.png';
  static const String roomScan = 'assets/icons/nav/room_scan.png';
  static const String roomCode = 'assets/icons/nav/room_code.png';
}

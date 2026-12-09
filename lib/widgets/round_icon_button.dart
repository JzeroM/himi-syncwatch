import 'package:flutter/material.dart';

/// 721：顶栏圆形图标按钮（资源页顶栏用）。
///
/// - 常规态：深色半透明圆底 + 白图标（视图切换/刷新/TV 设备）
/// - [solid]：主题色实心圆底 + 白图标（主操作「添加」）
///
/// 图标沿用现有 Material 图标（拍板「图标不换用现有的」），仅换按钮形态。
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.solid = false,
    this.accent,
    this.size = 46,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String? tooltip;

  /// 主操作：主题色实心圆底。
  final bool solid;

  /// solid 态圆底色（主题色，[UiTokens.navAccent]）；null 回退 primary。
  final Color? accent;

  final double size;

  @override
  Widget build(BuildContext context) {
    final bg = solid
        ? (accent ?? Theme.of(context).colorScheme.primary)
        : Colors.white.withValues(alpha: 0.10);
    Widget btn = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Icon(icon, size: solid ? 24 : 21, color: Colors.white),
    );
    btn = InkWell(
      customBorder: const CircleBorder(),
      onTap: onPressed,
      child: btn,
    );
    if (tooltip != null) {
      btn = Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

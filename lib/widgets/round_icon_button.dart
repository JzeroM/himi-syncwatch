import 'package:flutter/material.dart';
import 'package:himi_syncwatch/core/himi_text.dart';

/// 723 B：顶栏**裸图标按钮**（资源页顶栏用）。
///
/// 拍板：顶栏图标不要圆形包裹，直接用图标；「＋」也用白色、去掉圆底。
/// 因此本组件不再画任何圆底——只渲染 Material 图标 + 点击/tooltip。
/// （类名保留 RoundIconButton 以减小改动面，语义已变为裸图标按钮。）
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.solid = false,
    this.accent,
    this.size = 40,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String? tooltip;

  /// 723：忽略——＋号也白色裸图标，无主题圆底（保留参数兼容调用点）。
  final bool solid;

  /// 723：忽略——不再使用主题色底（保留参数兼容调用点）。
  final Color? accent;

  /// 图标尺寸（723：裸图标 26）。
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget btn = IconButton(
      icon: Icon(icon, size: 26, color: HimiText.primary(context)),
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
      visualDensity: VisualDensity.compact,
      splashRadius: 22,
      tooltip: tooltip,
    );
    // 723：外部 key 落在本组件（RoundIconButton）上即可；内部不再重复
    // 挂同一 key（否则 find.byKey 命中两个 widget，tap 歧义）。
    return SizedBox(width: size, height: size, child: btn);
  }
}

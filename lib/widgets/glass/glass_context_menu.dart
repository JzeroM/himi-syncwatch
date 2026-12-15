import 'package:flutter/material.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/utils/motion.dart';

import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import 'package:himi_syncwatch/core/himi_text.dart';

/// 玻璃浮层菜单里的一个选项。
class GlassMenuAction {
  const GlassMenuAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
    this.dividerBefore = false,
  });

  final IconData icon;
  final String label;

  /// 选中回调（菜单先关闭再执行）。
  final VoidCallback onTap;

  /// 危险项（移除/删除等）：红字 + 红色微底（70X #8 红色系）。
  final bool destructive;

  /// 分组隔断线（70X #8）：本项上方插入细分隔线，
  /// 把「常规操作 / 危险操作」分成两组。
  final bool dividerBefore;
}

/// 锚定卡片的液态玻璃上下文菜单（长按触发）。
///
/// - 锚点 [anchor] 为卡片全局矩形；优先弹在卡片下方，空间不足则上方；
/// - [GlassContainer] 玻璃底 + 选项行 `TvFocusable`（TV 首行落焦、返回归还）；
/// - `barrierDismissible` 点外部关闭。
Future<void> showGlassContextMenu(
  BuildContext context, {
  required Rect anchor,
  required List<GlassMenuAction> actions,
}) {
  // 703e M3：菜单几何一次算好（呈现与转场原点共用）。
  final screen = MediaQuery.sizeOf(context);
  const minWidth = 140.0;
  var width = anchor.width < minWidth ? minWidth : anchor.width;
  final maxWidth = screen.width - 24;
  if (width > maxWidth) width = maxWidth;
  var left = anchor.left;
  if (left + width > screen.width - 12) left = screen.width - 12 - width;
  if (left < 12) left = 12;

  var dividerCount = 0;
  for (var i = 1; i < actions.length; i++) {
    if (actions[i].dividerBefore) dividerCount++;
  }
  final height = actions.length * 48.0 + dividerCount * 11.0 + 12;
  final showBelow = anchor.bottom + 8 + height <= screen.height - 12;

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭菜单',
    barrierColor: Colors.black.withValues(alpha: 0.30),
    // 700（补充 #2）：弹层转场时长走 [MotionTransition] 全站统一。
    transitionDuration: MotionTransition.modalIn,
    pageBuilder: (dialogContext, _, __) {
      final top = showBelow ? anchor.bottom + 8 : null;
      final bottom = showBelow ? null : (screen.height - anchor.top + 8);

      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            bottom: bottom,
            width: width,
            child: Material(
              type: MaterialType.transparency,
              child: GlassContainer(
                borderRadius: const BorderRadius.all(Radius.circular(18)),
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < actions.length; i++) ...[
                      // 70X #8：分组隔断线（首项上方不画）。
                      if (i > 0 && actions[i].dividerBefore)
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          child: GlassMenuDivider(),
                        ),
                      _GlassMenuRow(
                        action: actions[i],
                        autofocus: i == 0,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (context, animation, _, child) {
      // 703e M3：泪滴弹出——从锚点侧弹开（下挂=顶部原点），弹性回落。
      final reduced = Motion.reduced(context);
      final curved = CurvedAnimation(
        parent: animation,
        curve: reduced ? Curves.easeOut : Curves.easeOutBack,
      );
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: Transform.translate(
          offset: Offset(0, (1 - curved.value) * (showBelow ? -8 : 8)),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1.0).animate(curved),
            alignment: showBelow ? Alignment.topCenter : Alignment.bottomCenter,
            child: child,
          ),
        ),
      );
    },
  );
}

/// 70X #8：菜单分组隔断线（深底白 12% 细线）。
class GlassMenuDivider extends StatelessWidget {
  const GlassMenuDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      color: HimiColors.of(context).divider,
    );
  }
}

class _GlassMenuRow extends StatelessWidget {
  const _GlassMenuRow({required this.action, required this.autofocus});

  final GlassMenuAction action;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    // 70X #8：危险项红色系——红字/红图标 + 红色微底，与常规项拉开层级。
    // 795：亮色系常规项用深色字、危险红加深一档保证白底可读。
    final hc = HimiColors.of(context);
    final danger = hc.isDark ? UiTokens.dangerColor : const Color(0xFFB42318);
    final color = action.destructive ? danger : HimiText.primary(context);
    return TvFocusable(
      autofocus: autofocus,
      radius: 12,
      scale: 1.0,
      onTap: () {
        Navigator.of(context).pop();
        action.onTap();
      },
      child: Padding(
        // 外层留出危险项红底的左右气口；与内层 10 相加保持图标距面板
        // 左缘 16px（既有「内容左对齐」布局契约）。
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: action.destructive
                ? (hc.isDark ? UiTokens.dangerTint : const Color(0x14B42318))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(UiTokens.radiusMd),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Icon(action.icon, size: 20, color: color),
                const SizedBox(width: UiTokens.gapMd),
                Expanded(
                  child: Text(
                    action.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 14,
                      fontWeight: action.destructive
                          ? UiTokens.weightEmphasis
                          : FontWeight.normal,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

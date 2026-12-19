import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import '../../core/ui_tokens.dart';

/// 708 桌面详情页：**就地展开的紧凑下拉框**（替代居中弹层）。
///
/// 形态：玻璃圆角块（标签 11 灰 + 当前值 13 白 + ▾），点击在框**下方**
/// 就地弹出 [showMenu] 轻菜单（选完即收），对齐 Windows 桌面 App 习惯。
class DesktopSelectBox extends StatelessWidget {
  const DesktopSelectBox({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  /// 框内小标签（版本 / 音轨 / 字幕）。
  final String label;

  /// 当前选中值（空串 → 显示占位）。
  final String value;

  /// 点击展开就地菜单；回调携带**本框的全局矩形**（菜单锚点）——
  /// 710 修复：此前用详情页 build context 取 rect，锚点跑到页面顶部。
  final ValueChanged<Rect> onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(UiTokens.radiusMd),
        onTap: () {
          // 取**本框**的全局矩形（DesktopSelectBox 的 build context →
          // 自身 RenderBox），菜单从这个框下方展开。
          final box = context.findRenderObject();
          final rect = box is RenderBox && box.attached
              ? box.localToGlobal(Offset.zero) & box.size
              : Rect.zero;
          onTap(rect);
        },
        child: GlassContainer(
          borderRadius: const BorderRadius.all(Radius.circular(14)),
          showShadow: false,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: HimiText.t62(context),
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value.isEmpty ? '—' : value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: value.isEmpty
                            ? HimiText.t38(context)
                            : HimiText.primary(context),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_drop_down,
                  size: 20, color: HimiText.t62(context)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 就地轻菜单：锚定在 [anchor]（框的矩形）下方展开。
///
/// 返回选中项下标（null = 取消）。[entries] 为 (显示文本, 是否当前选中)。
Future<int?> showAnchorMenu(
  BuildContext context, {
  required Rect anchor,
  required List<(String, bool)> entries,
}) async {
  final overlay =
      Overlay.of(context).context.findRenderObject()! as RenderBox;
  final position = RelativeRect.fromRect(
    anchor,
    Offset.zero & overlay.size,
  );
  return showMenu<int>(
    context: context,
    position: position,
    constraints: const BoxConstraints(maxWidth: 320),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(14)),
    ),
    items: [
      for (var i = 0; i < entries.length; i++)
        PopupMenuItem(
          value: i,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 240),
                child: Text(
                  entries[i].$1,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: entries[i].$2 ? FontWeight.w600 : null,
                    color: entries[i].$2
                        ? Theme.of(context).colorScheme.primary
                        : null,
                  ),
                ),
              ),
              if (entries[i].$2) ...[
                const SizedBox(width: 8),
                Icon(Icons.check,
                    size: 16, color: Theme.of(context).colorScheme.primary),
              ],
            ],
          ),
        ),
    ],
  );
}

import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';

/// 70X #1：统一空状态——圆润大图标 + 标题 + 可选副文案/引导按钮。
///
/// - 图标内置轻微上下漂浮循环（#12）：系统「减少动画」或 widget 测试
///   环境下静止（见 [UiLoop]）；
/// - 引导按钮用普通 [ElevatedButton]，不依赖其它组件；
/// - 暗版对比度：标题走 [HimiText.primary]、副文案 [HimiText.t54]。
///
/// ```dart
/// EmptyStateWidget(
///   icon: Icons.inbox_outlined,
///   title: '暂无内容',
///   subtitle: '媒体库为空，或内容尚未同步',
///   actionLabel: '刷新',
///   onAction: _reload,
/// )
/// ```
class EmptyStateWidget extends StatefulWidget {
  const EmptyStateWidget({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.actionKey,
    this.float = true,
    this.iconSize = 64,
  });

  /// 圆润大图标（建议 `*_outlined` / `*_rounded` 变体）。
  final IconData icon;

  /// 主文案。
  final String title;

  /// 可选副文案（null/空则不渲染）。
  final String? subtitle;

  /// 可选引导按钮文案（null 则不渲染按钮，如 TV 端不放可聚焦按钮）。
  final String? actionLabel;

  /// 引导按钮回调（与 [actionLabel] 同时提供才生效）。
  final VoidCallback? onAction;

  /// 按钮 key（既有测试定位用）。
  final Key? actionKey;

  /// 是否启用图标漂浮循环（false = 恒定静止）。
  final bool float;

  /// 图标尺寸。
  final double iconSize;

  @override
  State<EmptyStateWidget> createState() => _EmptyStateWidgetState();
}

class _EmptyStateWidgetState extends State<EmptyStateWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  bool _floating = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncFloat();
  }

  void _syncFloat() {
    final want = widget.float && UiLoop.allowed(context);
    if (want == _floating) return;
    _floating = want;
    if (want) {
      _float.repeat(reverse: true);
    } else {
      _float.stop();
      _float.value = 0.5;
    }
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showAction = widget.actionLabel != null && widget.onAction != null;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: UiTokens.gapXl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // #12：图标轻微上下漂浮循环（±3px），禁用时恒定居中。
              AnimatedBuilder(
                animation: _float,
                builder: (context, child) {
                  final dy = _floating ? (0.5 - _float.value) * 6 : 0.0;
                  return Transform.translate(offset: Offset(0, dy), child: child);
                },
                child: Icon(
                  widget.icon,
                  size: widget.iconSize,
                  color: HimiText.t38(context),
                ),
              ),
              const SizedBox(height: UiTokens.gapLg),
              Text(
                widget.title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: HimiText.primary(context),
                  fontSize: UiTokens.fontTitle,
                  fontWeight: UiTokens.weightEmphasis,
                ),
              ),
              if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
                const SizedBox(height: UiTokens.gapSm),
                Text(
                  widget.subtitle!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: HimiText.t54(context),
                    fontSize: UiTokens.fontBody,
                    height: 1.4,
                  ),
                ),
              ],
              if (showAction) ...[
                const SizedBox(height: UiTokens.gapLg),
                ElevatedButton(
                  key: widget.actionKey,
                  onPressed: widget.onAction,
                  style: ElevatedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(UiTokens.radiusPill),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: UiTokens.gapXl,
                      vertical: UiTokens.gapMd - 2,
                    ),
                  ),
                  child: Text(widget.actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

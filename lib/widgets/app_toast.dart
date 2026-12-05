import 'dart:async';

import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';

/// 当前展示中的提示条目（单例：再次调用会替换上一条）。
OverlayEntry? _currentToast;

/// 70X #2：提示级别——✓ 成功 / ✗ 失败 / ⚠ 警告 / 无图标信息。
enum AppToastLevel {
  /// 成功（✓ 绿）。
  success,

  /// 失败/错误（✗ 红）。
  error,

  /// 警告（⚠ 琥珀）。
  warning,

  /// 中性信息（无图标）。
  info,
}

/// 居中玻璃提示条（替代底部 SnackBar）。
///
/// 70X #2 玻璃化改版：
/// - **玻璃胶囊**：深色磨砂膜 + 高光描边（[GlassConfig] 同族，不刺眼白）；
/// - **✓/✗/⚠ 分级图标**：[level] 显式指定，缺省按文案关键词自动推断，
///   中性信息不带图标；
/// - **入场**：淡入 + 轻微缩放 + 轻微上滑。
///
/// 兼容性：签名与旧版完全兼容（仅新增可选 [level]），`showAppToast`
/// 调用方零改动。`[IgnorePointer]` 不拦截点击；单例：连续调用只保留
/// 最新一条；[duration] 后自动淡出移除。
void showAppToast(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 2),
  AppToastLevel? level,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _currentToast?.remove();
  _currentToast = null;

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _AppToast(
      message: message,
      duration: duration,
      level: level ?? _inferLevel(message),
      onDismissed: () {
        if (identical(_currentToast, entry)) _currentToast = null;
        entry.remove();
      },
    ),
  );
  _currentToast = entry;
  overlay.insert(entry);
}

/// [showAppToast] 的面向对象门面（新调用方可读性更好；旧 API 不变）。
class AppToast {
  const AppToast._();

  /// 同 [showAppToast]。
  static void show(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
    AppToastLevel? level,
  }) =>
      showAppToast(context, message, duration: duration, level: level);

  /// ✓ 成功提示。
  static void success(BuildContext context, String message) =>
      showAppToast(context, message, level: AppToastLevel.success);

  /// ✗ 失败提示。
  static void error(BuildContext context, String message) =>
      showAppToast(context, message, level: AppToastLevel.error);

  /// ⚠ 警告提示。
  static void warning(BuildContext context, String message) =>
      showAppToast(context, message, level: AppToastLevel.warning);
}

/// 按文案关键词推断级别（失败 > 警告 > 成功 > 中性）。
AppToastLevel _inferLevel(String message) {
  if (RegExp(r'失败|错误|异常|无效|不可|不支持|无法|中断|超时|找不到|未找到')
      .hasMatch(message)) {
    return AppToastLevel.error;
  }
  if (RegExp(r'警告|已达上限|请先|请填写|请稍后').hasMatch(message)) {
    return AppToastLevel.warning;
  }
  if (RegExp(r'成功|完成|已保存|已同步|已复制|已添加|已更新|已配对|已开启|已关闭')
      .hasMatch(message)) {
    return AppToastLevel.success;
  }
  return AppToastLevel.info;
}

/// 分级图标（✓/✗/⚠）；[AppToastLevel.info] 无图标。
({IconData icon, Color color})? _levelStyle(AppToastLevel level) {
  switch (level) {
    case AppToastLevel.success:
      return (icon: Icons.check_circle_outline, color: const Color(0xFF8FE3A8));
    case AppToastLevel.error:
      return (icon: Icons.cancel_outlined, color: const Color(0xFFFF8A8A));
    case AppToastLevel.warning:
      return (
        icon: Icons.warning_amber_rounded,
        color: const Color(0xFFFFC978)
      );
    case AppToastLevel.info:
      return null;
  }
}

class _AppToast extends StatefulWidget {
  const _AppToast({
    required this.message,
    required this.duration,
    required this.level,
    required this.onDismissed,
  });

  final String message;
  final Duration duration;
  final AppToastLevel level;
  final VoidCallback onDismissed;

  @override
  State<_AppToast> createState() => _AppToastState();
}

class _AppToastState extends State<_AppToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 160),
  );

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller.forward();
    _timer = Timer(widget.duration, _dismiss);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _dismiss() async {
    if (!mounted) return;
    await _controller.reverse();
    if (!mounted) return;
    widget.onDismissed();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final style = _levelStyle(widget.level);
    return IgnorePointer(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
              // 轻微上滑入场（回落时同向退出）。
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.12),
                  end: Offset.zero,
                ).animate(curved),
                child: _ToastPill(
                  key: const ValueKey('appToast'),
                  message: widget.message,
                  style: style,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 玻璃胶囊本体：深色磨砂膜 + 高光描边 + 轻投影。
class _ToastPill extends StatelessWidget {
  const _ToastPill({
    super.key,
    required this.message,
    required this.style,
  });

  final String message;
  final ({IconData icon, Color color})? style;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(UiTokens.radiusPill),
      child: BackdropFilter(
        filter: GlassConfig.filter(sigma: 12, sat: 1.2),
        child: DecoratedBox(
          decoration: BoxDecoration(
            // 约 85% 不透明深色玻璃膜：透得过背景又压得住文字。
            color: const Color(0xD91A1D23),
            borderRadius: BorderRadius.circular(UiTokens.radiusPill),
            border: Border.all(
              color: GlassConfig.rimColor.withValues(alpha: 0.55),
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x59000000),
                blurRadius: 20,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 11,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (style != null) ...[
                  Icon(style!.icon, size: 18, color: style!.color),
                  const SizedBox(width: UiTokens.gapSm),
                ],
                Flexible(
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xF2FFFFFF),
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                      decoration: TextDecoration.none,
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

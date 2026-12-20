import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/utils/motion.dart';
import 'package:himi_syncwatch/widgets/pressable_scale.dart';

/// TV 模式下的可聚焦交互项。
///
/// - TV 模式关闭：透传为普通 GestureDetector，行为与原样一致（零影响）
/// - TV 模式开启：获得 D-pad 焦点（方向键由框架全局遍历）、聚焦高亮
///   （主题色描边 + 微放大）、遥控器 OK 键（Enter/Select）触发 onTap
/// - 可选 [onLongPress]：触屏长按；TV 端为「长按 OK」（按住 ≥ 阈值）。仅
///   在提供 [onLongPress] 时才启用延迟判定，未提供者保持 OK 立即 onTap。
class TvFocusable extends ConsumerWidget {
  const TvFocusable({
    super.key,
    required this.onTap,
    required this.child,
    this.autofocus = false,
    this.focusNode,
    this.radius = 8,
    this.enabled = true,
    this.scale = 1.06,
    this.onLongPress,
    this.onKeyEvent,
    this.onFocusChange,
  });

  final VoidCallback? onTap;
  final Widget child;
  final bool autofocus;
  final FocusNode? focusNode;
  final double radius;
  final bool enabled;

  /// 焦点获得/失去回调（仅 TV 模式生效；非 TV 透传分支不触发）。
  /// 用于「焦点移到卡片=选中」这类跟随焦点的交互。
  final ValueChanged<bool>? onFocusChange;

  /// 自定义按键处理（在默认 OK/长按处理之前调用）。返回 handled 可拦截
  /// 该事件（如让 ⋮ 按左键把焦点交回卡片主体），返回 ignored 则继续默认
  /// 逻辑与框架方向键遍历。
  final KeyEventResult Function(FocusNode node, KeyEvent event)? onKeyEvent;

  /// 聚焦微放大倍率。满宽行（如设置页整行）传 1.0 关闭缩放，
  /// 避免超宽内容按中心放大后两端文字被推出屏幕裁切。
  final double scale;

  /// 长按回调（触屏长按 / TV 长按 OK）。
  final VoidCallback? onLongPress;

  /// 70X #12/#14：焦点驻留短于该阈值视为「遥控器快速移动」→ 焦点环留短光尾。
  @visibleForTesting
  static Duration fastFocusMoveWindow = const Duration(milliseconds: 280);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 只订阅 tvMode：整对象 watch 会让设置页任何写入导致屏上全部
    // TvFocusable 同帧重建（详情页多卡片时焦点移动掉帧体感来源之一）。
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    // 桌面鼠标端：上下文菜单改用右键（左键长按禁用，避免与拖动冲突）。
    final desktopMouse = defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS;
    final effectiveLongPress = desktopMouse ? null : onLongPress;
    final secondaryTap =
        desktopMouse && onLongPress != null ? onLongPress : null;
    if (!tvMode || !enabled) {
      // 687：非 TV 模式加按压反馈（缩放 0.97）——旧实现直接返回
      // GestureDetector，手机端点卡片毫无视觉回应（真机「点了没反应」）。
      return PressableScale(
        onTap: onTap,
        onLongPress: effectiveLongPress,
        onSecondaryTap: secondaryTap,
        enabled: enabled,
        child: child,
      );
    }

    final highlightColor = Theme.of(context).colorScheme.primary;

    return _TvFocusableActive(
      onTap: onTap,
      onLongPress: effectiveLongPress,
      onSecondaryTap: secondaryTap,
      autofocus: autofocus,
      focusNode: focusNode,
      radius: radius,
      scale: scale,
      highlightColor: highlightColor,
      onKeyEvent: onKeyEvent,
      onFocusChange: onFocusChange,
      child: child,
    );
  }
}

class _TvFocusableActive extends StatefulWidget {
  const _TvFocusableActive({
    required this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    required this.autofocus,
    this.focusNode,
    required this.radius,
    required this.scale,
    required this.highlightColor,
    required this.child,
    this.onKeyEvent,
    this.onFocusChange,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 桌面鼠标右键触发（取代左键长按，用于上下文菜单）。
  final VoidCallback? onSecondaryTap;
  final bool autofocus;
  final FocusNode? focusNode;
  final double radius;
  final double scale;
  final Color highlightColor;
  final Widget child;
  final KeyEventResult Function(FocusNode node, KeyEvent event)? onKeyEvent;
  final ValueChanged<bool>? onFocusChange;

  @override
  State<_TvFocusableActive> createState() => _TvFocusableActiveState();
}

class _TvFocusableActiveState extends State<_TvFocusableActive>
    with SingleTickerProviderStateMixin {
  /// TV 长按 OK 判定阈值。
  static const Duration _longPressThreshold = Duration(milliseconds: 500);

  late final FocusNode _node =
      widget.focusNode ?? FocusNode(debugLabel: 'TvFocusable');

  Timer? _longPressTimer;
  bool _longPressFired = false;

  /// 低调呼吸（焦点微光晕明暗缓变）；循环动效走 [UiLoop] 准入。
  late final AnimationController _breathe = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  bool _breatheOn = false;

  /// 快速移动光尾：残影环 3 帧淡出（无 ticker/Timer，postFrame 链驱动）。
  double _trailAlpha = 0;
  bool _trailRunning = false;

  bool _focused = false;
  DateTime? _focusGainedAt;

  @override
  void initState() {
    super.initState();
    _node.addListener(_onFocusTick);
  }

  void _onFocusTick() {
    final focused = _node.hasFocus;
    if (focused != _focused) {
      if (focused) {
        _focusGainedAt = DateTime.now();
        if (UiLoop.allowed(context)) {
          _breathe.repeat(reverse: true);
          _breatheOn = true;
        }
      } else {
        if (_breatheOn) {
          _breathe.stop();
          _breatheOn = false;
        }
        // 遥控器快速移动：焦点环留短光尾（残影淡出 1-3 帧，轻量不掉帧）。
        final gained = _focusGainedAt;
        final held =
            gained == null ? null : DateTime.now().difference(gained);
        if (held != null &&
            held < TvFocusable.fastFocusMoveWindow &&
            !Motion.reduced(context)) {
          _startTrail();
        }
      }
      _focused = focused;
      widget.onFocusChange?.call(focused);
    }
  }

  /// 光尾残影：postFrame 链逐帧衰减（1.0 → 0.6 → 0.2 → 0），
  /// 有限帧内结束——不挂 ticker/Timer，`pumpAndSettle` 可正常收敛。
  void _startTrail() {
    if (_trailRunning) return;
    _trailRunning = true;
    setState(() => _trailAlpha = 1.0);
    WidgetsBinding.instance.addPostFrameCallback(_trailStep);
  }

  void _trailStep(Duration _) {
    if (!mounted || !_trailRunning) return;
    setState(() {
      _trailAlpha -= 0.4;
      if (_trailAlpha <= 0) {
        _trailAlpha = 0;
        _trailRunning = false;
      }
    });
    if (_trailRunning) {
      WidgetsBinding.instance.addPostFrameCallback(_trailStep);
    }
  }

  @override
  void dispose() {
    _node.removeListener(_onFocusTick);
    _trailRunning = false;
    _longPressTimer?.cancel();
    _breathe.dispose();
    // 仅释放内部创建的节点，外部传入的由持有者管理
    if (widget.focusNode == null) _node.dispose();
    super.dispose();
  }

  bool _isConfirm(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter ||
      key == LogicalKeyboardKey.select;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final custom = widget.onKeyEvent?.call(node, event);
    if (custom == KeyEventResult.handled) return KeyEventResult.handled;
    final key = event.logicalKey;
    if (!_isConfirm(key)) return KeyEventResult.ignored;

    // 无长按：保持原行为（KeyDown 立即 onTap）
    if (widget.onLongPress == null) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      if (widget.onTap != null) {
        widget.onTap!();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (event is KeyDownEvent) {
      _longPressFired = false;
      _longPressTimer?.cancel();
      _longPressTimer = Timer(_longPressThreshold, () {
        if (!mounted) return;
        _longPressFired = true;
        widget.onLongPress?.call();
      });
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) {
      _longPressTimer?.cancel();
      _longPressTimer = null;
      if (_longPressFired) {
        _longPressFired = false;
        return KeyEventResult.handled; // 长按已处理，不再触发 onTap
      }
      widget.onTap?.call();
      return KeyEventResult.handled;
    }
    // KeyRepeatEvent 等：忽略（定时器已在跑）
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _node,
      autofocus: widget.autofocus,
      onKeyEvent: _onKey,
      child: AnimatedBuilder(
        animation: _node,
        builder: (context, _) {
          final focused = _node.hasFocus;
          // 聚焦 120ms 淡入；失焦零时长瞬时移除——否则旧环的 120ms 淡出
          // 与新焦点高亮淡入交叉，同屏出现"两个焦点框"。
          final duration =
              focused ? const Duration(milliseconds: 120) : Duration.zero;
          return GestureDetector(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            onSecondaryTap: widget.onSecondaryTap,
            behavior: HitTestBehavior.opaque,
            // AnimatedScale 在最外层：描边与内容一起缩放，环始终完整
            // 包住放大后的内容（环在缩放内层时内容会溢出环外 3%/侧）。
            child: AnimatedScale(
              scale: focused ? widget.scale : 1.0,
              duration: duration,
              curve: Curves.easeOut,
              child: AnimatedContainer(
                duration: duration,
                curve: Curves.easeOut,
                // foregroundDecoration：描边画在 child 之上且不参与布局。
                // 若用 decoration，border 会按 Container 规则挤占 child 约束，
                // 聚焦时高内容子项（如媒体库卡片）被压缩而触发布局溢出。
                // 820 Apple 风焦点态：细描边（2px，此前 3px 显粗）+ 克制
                // 大扩散光晕（alpha .38、blur 18）+ 轻微上浮（-2px）。
                // 「上浮」是高级感的关键——被选中的卡在纵向「跳出来」一层，
                // 而不是只靠一圈粗描边标记。
                foregroundDecoration: focused
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(widget.radius),
                        border: Border.all(
                          color: widget.highlightColor,
                          width: UiTokens.focusBorderWidth,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: widget.highlightColor
                                .withValues(alpha: 0.38),
                            blurRadius: 18,
                            spreadRadius: 0,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      )
                    : null,
                child: Stack(
                  // passthrough：非定位子项收到与原来完全相同的约束，
                  // 不改变既有卡片/行的布局行为。
                  fit: StackFit.passthrough,
                  children: [
                    // 70X #12：焦点微光晕（内容之下）+ 低调呼吸（明暗缓变；
                    // 循环动效禁用时静态光晕）。
                    if (focused)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: AnimatedBuilder(
                            animation: _breathe,
                            builder: (context, _) {
                              final t = _breatheOn ? _breathe.value : 0.35;
                              return DecoratedBox(
                                key: const ValueKey('tvFocusHalo'),
                                decoration: BoxDecoration(
                                  borderRadius:
                                      BorderRadius.circular(widget.radius),
                                  boxShadow: [
                                    BoxShadow(
                                      color: widget.highlightColor
                                          .withValues(alpha: 0.16 + 0.12 * t),
                                      blurRadius: 12 + 8 * t,
                                      spreadRadius: 1.5 + 1.0 * t,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    widget.child,
                    // 70X #14：快速移动光尾——焦点环残影，3 帧淡出。
                    if (_trailAlpha > 0)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Opacity(
                            opacity: _trailAlpha,
                            child: DecoratedBox(
                              key: const ValueKey('tvFocusTrail'),
                              decoration: BoxDecoration(
                                borderRadius:
                                    BorderRadius.circular(widget.radius),
                                border: Border.all(
                                  color: widget.highlightColor,
                                  width: 3,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: widget.highlightColor
                                        .withValues(alpha: 0.30),
                                    blurRadius: 10,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

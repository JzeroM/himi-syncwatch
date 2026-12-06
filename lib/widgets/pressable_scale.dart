import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:himi_syncwatch/utils/motion.dart';

/// 687：通用按压反馈——按下缩到 0.97，松开弹回。
///
/// ## 为什么需要
///
/// 旧实现非 TV 模式下 `TvFocusable` 直接返回 `GestureDetector`，
/// **手机端点卡片毫无视觉反馈**——用户不确定是否点中（真机体感
/// 「点了没反应」）。
///
/// TV 模式本来有焦点缩放，但那是遥控器场景；触屏需要的是「按下即
/// 反馈、松开即回弹」。
///
/// ## 行为
///
/// - 按下：`scale 1.0 → 0.97`（90ms，`easeOut`）
/// - 松开/取消：`0.97 → 1.0`（140ms，`easeOut` 带回弹感）
/// - 系统开启「减少动画」：不缩放（直接无过渡）
///
/// ## 果冻按压（701：squash & stretch）
///
/// 除整体缩放外叠加双轴果冻形变：按下轻微**压扁**（横向略伸、纵向
/// 略压），松开经弹簧**过冲回弹**（先反向拉伸一下再回位）——按压手感
/// 从「机械缩放」变「果冻」。幅度克制（默认 ±4.5%），TV/低端机不掉
/// 帧；`squash` 传 0 或系统「减少动画」时完全关闭（零开销：不挂任何
/// 动画/Transform）。
///
/// 形变只影响视觉（`Transform`），不影响命中测试与布局。
///
/// ## 用法
///
/// ```dart
/// PressableScale(
///   onTap: () => ...,
///   child: PosterCard(...),
/// )
/// ```
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.pressedScale = 0.97,
    this.enabled = true,
    this.haptic = true,
    this.squash = 0.045,
    this.squashPressDuration = const Duration(milliseconds: 90),
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 桌面右键（上下文菜单）。
  final VoidCallback? onSecondaryTap;

  /// 按下时的缩放比例（默认 0.97）。
  final double pressedScale;

  final bool enabled;

  /// 703e M1：按压轻触感开关（列表行可传 false 防连排误震）。
  final bool haptic;

  /// 果冻形变幅度（701）：按下时横向 `1 + squash`、纵向 `1 - squash`
  /// （松开弹簧过冲时短暂反向）。默认 0.045（±4.5%，克制）；传 0 关闭
  /// 果冻形变（零开销）。
  final double squash;

  /// 按下压扁到位的时长（默认 90ms，与整体缩放同步）。
  final Duration squashPressDuration;

  /// 果冻形变 Transform 的测试定位键（[Transform.transform] 为
  /// `Matrix4.diagonal3Values(scaleX, scaleY, 1)`）。
  static const Key squashKey = ValueKey<String>('pressable_scale_squash');

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale>
    with SingleTickerProviderStateMixin {
  bool _pressed = false;

  /// 果冻形变驱动：0 = 自然态，1 = 按下压扁；松开用弹簧回 0（带过冲）。
  late final AnimationController _squash = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  /// 复用矩阵，避免每帧新建重对象。
  final Matrix4 _squashMatrix = Matrix4.identity();

  /// 回弹弹簧：阻尼比 < 1 → 轻微过冲（果冻感）。
  static final SpringDescription _jellySpring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 260, ratio: 0.62);

  bool get _jellyEnabled => widget.squash > 0 && !Motion.reduced(context);

  /// 703e M1：按压轻触感（列表行可传 false 防连排误震；
  /// 系统「减少动画」时恒静音）。
  void _onTapWithHaptic() {
    if (widget.haptic && !Motion.reduced(context)) {
      HapticFeedback.lightImpact().ignore();
    }
    widget.onTap?.call();
  }

  void _onLongPressWithHaptic() {
    if (widget.haptic && !Motion.reduced(context)) {
      HapticFeedback.mediumImpact().ignore();
    }
    widget.onLongPress?.call();
  }

  void _setPressed(bool v) {
    if (!widget.enabled) return;
    if (_pressed == v) return;
    setState(() => _pressed = v);
    if (!_jellyEnabled) {
      _squash.value = 0;
      return;
    }
    if (v) {
      // 压下：快速压扁到位（与整体缩放同节奏）。
      _squash.animateTo(
        1,
        duration: Motion.of(context, widget.squashPressDuration),
        curve: Curves.easeOut,
      );
    } else {
      // 松开：弹簧回弹，过冲一下再回位（果冻回弹）。
      _squash.animateWith(SpringSimulation(_jellySpring, _squash.value, 0, 0));
    }
  }

  @override
  void didUpdateWidget(covariant PressableScale old) {
    super.didUpdateWidget(old);
    if (!widget.enabled && _pressed) {
      _pressed = false;
      _squash.value = 0;
    }
  }

  @override
  void dispose() {
    _squash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 系统要求减少动画时不缩放（保留点击功能）
    final scale = _pressed && !Motion.reduced(context)
        ? widget.pressedScale
        : 1.0;
    Widget content = AnimatedScale(
      // 700（批3-E）：按下快、回弹带弹性感——曲线走 [MotionCurve] 全站统一。
      duration: Motion.of(
        context,
        Duration(milliseconds: _pressed ? 90 : 140),
      ),
      curve: _pressed ? MotionCurve.pressIn : MotionCurve.pressOut,
      scale: scale,
      child: widget.child,
    );
    if (_jellyEnabled) {
      content = AnimatedBuilder(
        animation: _squash,
        builder: (context, child) {
          final s = _squash.value * widget.squash;
          _squashMatrix
            ..setEntry(0, 0, 1 + s)
            ..setEntry(1, 1, 1 - s);
          return Transform(
            key: PressableScale.squashKey,
            transform: _squashMatrix,
            alignment: Alignment.center,
            child: child,
          );
        },
        child: content,
      );
    }
    return GestureDetector(
      onTap: widget.onTap == null ? null : _onTapWithHaptic,
      onLongPress: widget.onLongPress == null ? null : _onLongPressWithHaptic,
      onSecondaryTap: widget.onSecondaryTap,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      onLongPressEnd: (_) => _setPressed(false),
      behavior: HitTestBehavior.opaque,
      child: content,
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:himi_syncwatch/utils/motion.dart';

/// 错误抖动控制器（701）：调用 [shake] 触发一次「左右轻抖」。
///
/// 值驱动（[ChangeNotifier]）：多个触发源（校验失败、后端报错……）
/// 共用一个控制器即可。
class ShakeController extends ChangeNotifier {
  int _seq = 0;

  /// 已触发次数（值驱动语义：每次 [shake] 自增，监听者可据此响应）。
  int get value => _seq;

  /// 触发一次抖动。
  void shake() {
    _seq++;
    notifyListeners();
  }
}

/// GlobalKey 直接触发扩展：
///
/// ```dart
/// final key = GlobalKey<ShakeWidgetState>();
/// ShakeWidget(key: key, child: TextField(...));
/// ...
/// key.shake(); // 校验失败时
/// ```
extension ShakeTrigger on GlobalKey<ShakeWidgetState> {
  /// 触发一次抖动（组件已挂载时生效）。
  void shake() => currentState?.shake();
}

/// 错误抖动包装（701）：触发时子项左右轻抖（衰减振荡），供输入框/
/// 卡片错误态使用。
///
/// - 两种触发方式：[ShakeController.shake] 或 `GlobalKey<ShakeWidgetState>` 的
///   [ShakeTrigger.shake]（[ShakeWidgetState.shake] 也可直接调）
/// - 默认幅度 ±6px、380ms 两个来回、快速衰减
/// - 系统「减少动画」：抖动被忽略（无位移、无动画）
/// - 静置时零开销（无动画在跑）；形变是纯 `Transform`，不影响布局与命中
class ShakeWidget extends StatefulWidget {
  const ShakeWidget({
    super.key,
    required this.controller,
    required this.child,
    this.amplitude = 6,
    this.duration = const Duration(milliseconds: 380),
    this.cycles = 2,
  });

  /// 抖动触发源。
  final ShakeController controller;

  final Widget child;

  /// 最大横向位移（px，衰减包络的峰值）。
  final double amplitude;

  /// 单次抖动总时长。
  final Duration duration;

  /// 抖动来回次数。
  final int cycles;

  /// 抖动 Transform 的测试定位键（[Matrix4] 平移量 = 当前位移）。
  static const Key transformKey = ValueKey<String>('shake_transform');

  @override
  State<ShakeWidget> createState() => ShakeWidgetState();
}

class ShakeWidgetState extends State<ShakeWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  /// 复用矩阵，避免每帧新建重对象。
  final Matrix4 _matrix = Matrix4.identity();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTrigger);
  }

  @override
  void didUpdateWidget(covariant ShakeWidget old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onTrigger);
      widget.controller.addListener(_onTrigger);
    }
    if (old.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
  }

  void _onTrigger() => shake();

  /// 触发一次抖动（GlobalKey 方式）。
  void shake() {
    if (Motion.reduced(context)) return; // 减少动画：不抖
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTrigger);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        if (t <= 0 || t >= 1) {
          return child!;
        }
        // 衰减振荡：sin 包络 × (1 - t)，先右后左…
        final dx = math.sin(t * 2 * math.pi * widget.cycles) *
            (1 - t) *
            widget.amplitude;
        _matrix.setTranslationRaw(dx, 0, 0);
        return Transform(
          key: ShakeWidget.transformKey,
          transform: _matrix,
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

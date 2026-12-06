import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

/// 703e S2：滚动速度 → 玻璃光角流（酷安「沉浸光感」）。
///
/// 玻璃高光方向随滚动速度偏转（研究参数：速度平滑 0.7/0.3、最大偏转约
/// ±0.55rad），停止后 ~500ms 指数衰减余晃归位——「动时光影流动、停下
/// 光呼吸回落」。经 [lg.GlassMotionScope] 广播到全树玻璃面。
class MotionLightDriver extends StatefulWidget {
  const MotionLightDriver({super.key, required this.child});

  final Widget child;

  @override
  State<MotionLightDriver> createState() => _MotionLightDriverState();
}

class _MotionLightDriverState extends State<MotionLightDriver> {
  final StreamController<double> _angles =
      StreamController<double>.broadcast();

  /// 平滑速度（px/s，指数平滑 0.7/0.3）。
  double _v = 0;
  DateTime _last = DateTime.now();
  Timer? _settleTimer;

  /// 静止角：自上打光（iOS 27 暗版 lightAngle = -π/2 系；取 π/2 同族）。
  static const double _rest = math.pi / 2;

  /// 最大偏转（弧度）。
  static const double _maxTilt = 0.55;

  /// 达到最大偏转的参考速度（px/s）。
  static const double _vRef = 1200;

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final now = DateTime.now();
    final dt = math.max(1, now.difference(_last).inMilliseconds) / 1000.0;
    _last = now;
    if (n is ScrollUpdateNotification || n is OverscrollNotification) {
      final delta = n is ScrollUpdateNotification ? (n.scrollDelta ?? 0) : 0.0;
      final inst = delta / dt;
      _v = _v * 0.7 + inst * 0.3;
      _emit();
      // 滚动中持续重置余晃计时；停止后进入衰减。
      _settleTimer?.cancel();
      _settleTimer = Timer.periodic(
        const Duration(milliseconds: 16),
        _settleTick,
      );
    }
    return false;
  }

  void _settleTick(Timer t) {
    _v *= 0.85; // ≈500ms 衰减殆尽（0.85^30 ≈ 0.007）
    if (_v.abs() < 1) {
      _v = 0;
      _angles.add(_rest);
      t.cancel();
      return;
    }
    _emit();
  }

  void _emit() {
    final tilt = (_v / _vRef).clamp(-1.0, 1.0) * _maxTilt;
    _angles.add(_rest + tilt);
  }

  @override
  void dispose() {
    _settleTimer?.cancel();
    _angles.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: lg.GlassMotionScope(
        lightAngle: _angles.stream,
        child: widget.child,
      ),
    );
  }
}

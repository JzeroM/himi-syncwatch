import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import 'package:himi_syncwatch/services/log_service.dart';

/// 703e S2：滚动速度 → 玻璃光角流（酷安「沉浸光感」）。
///
/// 玻璃高光方向随滚动速度偏转（研究参数：速度平滑 0.7/0.3、最大偏转约
/// ±0.55rad），停止后 ~500ms 指数衰减余晃归位——「动时光影流动、停下
/// 光呼吸回落」。经 [lg.GlassMotionScope] 广播到全树玻璃面。
class MotionLightDriver extends StatefulWidget {
  const MotionLightDriver({super.key, required this.child});

  final Widget child;

  /// W3（723）：桌面端**关闭**滚动光角流——真机复现「Windows 首滚黑闪」，
  /// 预热无法覆盖「首滚才广播非静止角 → 全树玻璃同帧换角度重绘」路径；
  /// 桌面端直接不广播（手机/TV 保留沉浸光感）。测试可注入覆盖。
  @visibleForTesting
  static bool Function()? motionEnabledOverride;

  static bool get motionEnabled {
    final o = motionEnabledOverride;
    if (o != null) return o();
    return !(defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);
  }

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

  /// W3：桌面端首次滚动是否已落取证（只抓一次）。
  bool _firstScrollLogged = false;

  /// W3：桌面端首次滚动时抓接下来 20 帧 build/raster 耗时（黑闪取证）。
  void _logFirstScrollFrames() {
    LogService().log('Scroll', '桌面端首次滚动——开始抓帧耗时（W3 取证）');
    var n = 0;
    SchedulerBinding.instance.addTimingsCallback((timings) {
      for (final t in timings) {
        if (n >= 20) return;
        n++;
        LogService().log(
            'Scroll',
            '滚动帧#$n build=${t.buildDuration.inMilliseconds}ms '
            'raster=${t.rasterDuration.inMilliseconds}ms');
      }
    });
  }

  /// 静止角：自上打光（iOS 27 暗版 lightAngle = -π/2 系；取 π/2 同族）。
  static const double _rest = math.pi / 2;

  /// 最大偏转（弧度）。
  static const double _maxTilt = 0.55;

  /// 达到最大偏转的参考速度（px/s）。
  static const double _vRef = 1200;

  bool _onScroll(ScrollNotification n) {
    // W3：桌面端不广播光角（消除首滚全树玻璃换角度重绘的副作用）；
    // 首次滚动顺带抓一段帧耗时，供真机黑闪取证。
    if (!MotionLightDriver.motionEnabled) {
      if (!_firstScrollLogged) {
        _firstScrollLogged = true;
        _logFirstScrollFrames();
      }
      return false;
    }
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

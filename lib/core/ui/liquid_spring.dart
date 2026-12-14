import 'dart:math' as math;

import 'package:flutter/animation.dart';

/// 773（C）：全站统一**弹簧曲线**工具（`LiquidSpring`）。
///
/// 【为什么自研而不是包】转场/抽屉/卡片展开共用一条「液态回弹」手感
/// 语义：端点恒 0→1、可控过冲、单段解析式（不用物理仿真积分——转场
/// 曲线要能被 `CurvedAnimation` 直接消费且逐帧确定）。实现 = 阻尼
/// 弹簧阶跃响应闭式解（欠阻尼/临界阻尼统一）。
///
/// 三档（过冲 = exp(-πζ/√(1-ζ²))，界由单测钉死，勿随手改数）：
/// - [gentle]：过冲 ≈4%（转场/卡片展开——稳而有弹性）
/// - [bouncy]：过冲 ≈10%（强调动效）
/// - [snappy]：无过冲快收（tab 切换等轻过渡）
class LiquidSpring extends Curve {
  const LiquidSpring._(this.name, this.omega, this.zeta, this.duration);

  /// 档名（诊断/日志用）。
  final String name;

  /// 无阻尼角频率（归一化时间轴上）。
  final double omega;

  /// 阻尼比（<1 欠阻尼有回弹，=1 临界无过冲）。
  final double zeta;

  /// 归一化名义时长（t∈[0,1] 映射到弹簧时间轴的主行程倍率）。
  final double duration;

  /// 稳重弹簧：过冲 ≈4%（ζ=0.72）。
  static const LiquidSpring gentle =
      LiquidSpring._('gentle', 11.0, 0.72, 1.0);

  /// 弹跳弹簧：过冲 ≈10%（ζ=0.59）。
  static const LiquidSpring bouncy =
      LiquidSpring._('bouncy', 10.0, 0.59, 1.0);

  /// 快收弹簧：无过冲（临界阻尼）。
  static const LiquidSpring snappy =
      LiquidSpring._('snappy', 14.0, 1.0, 0.85);

  @override
  double transformInternal(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    // 归一化：名义时长映射到弹簧时间轴主行程（2.2 = 充分衰减的尾巴）。
    final x = (t / duration).clamp(0.0, 1.0) * 2.2;
    if (zeta < 1) {
      // 欠阻尼闭式解（0 释放到 1 的阶跃响应）。
      final wd = omega * math.sqrt(1 - zeta * zeta);
      return 1 -
          math.exp(-zeta * omega * x) *
              (math.cos(wd * x) + (zeta * omega / wd) * math.sin(wd * x));
    }
    // 临界阻尼。
    return 1 - math.exp(-omega * x) * (1 + omega * x);
  }

  @override
  String toString() => 'LiquidSpring($name)';
}

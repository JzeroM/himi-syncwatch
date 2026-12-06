import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/himi_platform.dart';

/// 703e E1/F1：对标 SenPlayer/UIScrollView 的甩动手感 + 速度舒适曲线。
///
/// 减速曲线无需改——[BouncingScrollSimulation] 内建就是
/// `UIScrollView.decelerationRate normal`（0.998/帧）的精确模拟；
/// 差距只在**甩动顶格**：Flutter 手势层把速度钳在 8000px/s
/// （`kMaxFlingVelocity`），原生 UIScrollView 无此矮钳。
///
/// F1 速度舒适化（拍板「不要太快」）：小幅/中幅甩动轻快（增益放大），
/// 大力甩动**软顶格**（超出舒适顶格的速度只给 25%）——轻快但不狂飙。
class HimiScrollPhysics extends BouncingScrollPhysics {
  const HimiScrollPhysics({super.parent});

  /// 甩动初速增益（轻快档；真机对照微调）。
  static const double kVelocityGain = 1.08;

  /// 舒适顶格（px/s）：增益后速度超过此值的部分只保留 25%。
  static const double kComfortCap = 8200;

  /// 超出舒适顶格部分的保留比例（0.25 = 大力甩动大幅收敛）。
  static const double kOverflowFactor = 0.25;

  /// 速度整形：增益 + 软顶格。
  static double shapeVelocity(double v) {
    final gained = v.abs() * kVelocityGain;
    final capped = gained <= kComfortCap
        ? gained
        : kComfortCap + (gained - kComfortCap) * kOverflowFactor;
    return v.sign * capped;
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    return super.createBallisticSimulation(
      position,
      velocity == 0 ? 0 : shapeVelocity(velocity),
    );
  }
}

/// 687：全局滚动行为（统一各平台手感）。
///
/// ## 为什么需要
///
/// 旧实现 `MaterialApp.router` 没设 `scrollBehavior`，全平台走 Flutter
/// 默认值：
///   - **Android** 用 `ClampingScrollPhysics`——滑到边界「硬撞墙」，
///     没有回弹，观感生硬（用户反馈「滑动不自然」）
///   - **桌面**默认 `dragDevices` **不含 mouse**——鼠标按住拖动列表
///     完全不动，只有滚轮能用（长列表很难受）
///   - 长列表没有任何滚动条，缺少位置反馈
///
/// ## 现在
///
/// | 平台 | 物理 | 滚动条 |
/// |---|---|---|
/// | Android / iOS / **鸿蒙** | `BouncingScrollPhysics`（iOS 式回弹） | 不显示（触屏无意义） |
/// | Windows / macOS / Linux | `ClampingScrollPhysics`（滚轮精确，不甩） | 细滚动条，可拖动 |
///
/// 所有平台都放开鼠标拖动。
///
/// 【697 修复】此前判定写的是 `platform == android || platform == iOS`，
/// **鸿蒙（`TargetPlatform.ohos`）落在桌面分支**，滑到边界硬撞墙、没有
/// 回弹。现改为按 `name` 判定鸿蒙（stock SDK 没有该枚举值，不能直接比）。
class HimiScrollBehavior extends MaterialScrollBehavior {
  const HimiScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    // 手机端（含鸿蒙）：iOS 式回弹（用户明确要求）+ 703e SenPlayer 甩动手感
    if (_isTouchFirst(getPlatform(context))) {
      return const HimiScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      );
    }
    // 桌面：Clamping 更精确（滚轮不会「甩」过头）
    return const ClampingScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    );
  }

  /// 是否触屏手机形态（Android / iOS / 鸿蒙）。
  ///
  /// 不能只比枚举：stock Flutter 没有 `TargetPlatform.ohos`，故鸿蒙按
  /// `name` 判定（见 [HimiPlatform.isOhos]）。
  static bool _isTouchFirst(TargetPlatform platform) =>
      HimiPlatform.isOhos ||
      platform == TargetPlatform.android ||
      platform == TargetPlatform.iOS;

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
        PointerDeviceKind.trackpad,
        // 桌面鼠标按住可拖动列表（默认不含，长列表很难操作）
        PointerDeviceKind.mouse,
      };

  // 688：**不覆写 buildScrollbar**——桌面细滚动条观感差（用户明确否掉），
  // 回归 Flutter 默认（桌面自带系统滚动条，触屏不显示）。
}

import 'package:flutter/material.dart';

/// 706：**景深推移**页面转场（全平台统一）。
///
/// ## 为什么换掉 Cupertino 横滑
///
/// `CupertinoPageTransitionsBuilder` 是「**双层同平面反向位移**」——新页从
/// 右滑入的同时旧页被左推 1/3 并变暗。两层在同一平面并行移动，视觉上互相
/// 重叠、显得乱（用户真机反馈「新页过渡感觉重叠」）。
///
/// ## 景深方案
///
/// 保留「前进/后退」的层级隐喻，但两层只在 **Z 轴**上分层：
///
/// | 层 | 动效 |
/// |---|---|
/// | 新页 | `scale 0.94→1.0` + `opacity 0→1` + 自下 2% 上浮 |
/// | 旧页 | `scale 1.0→1.06`（推远）+ `opacity 1→0.72`（压暗），**不位移** |
///
/// 新页从「略远的位置」浮到前景、旧页向后沉一层——没有平面位移重叠，
/// 又保留了层次感（Apple TV / Netflix 详情页同族语言）。
///
/// - 进入 320ms / 返回 260ms（返回略快，手感自然）；
/// - 系统「减少动画」→ 纯淡入 120ms（无障碍恒优先）。
class DepthPushPageTransitionsBuilder extends PageTransitionsBuilder {
  const DepthPushPageTransitionsBuilder();

  /// 进入时长。
  static const Duration enterDuration = Duration(milliseconds: 320);

  /// 返回时长。
  static const Duration exitDuration = Duration(milliseconds: 260);

  /// 减少动画时的淡入时长。
  static const Duration reducedDuration = Duration(milliseconds: 120);

  /// 新页起始缩放。
  static const double enterBeginScale = 0.94;

  /// 旧页被推远到的缩放。
  static const double previousEndScale = 1.06;

  /// 旧页压暗后的不透明度。
  static const double previousEndOpacity = 0.72;

  /// 新页起始纵向偏移（比例）。
  static const double enterBeginOffset = 0.02;

  @override
  Duration get transitionDuration => enterDuration;

  @override
  Duration get reverseTransitionDuration => exitDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // 无障碍：系统关闭动画 → 纯淡入（不缩放，避免前庭不适）。
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: Curves.easeOut,
        ),
        child: child,
      );
    }

    final forwarded = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    // secondaryAnimation：本页下方是否有页压上来（= 本页作为「旧页」时）。
    final covered = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    return AnimatedBuilder(
      animation: Listenable.merge([forwarded, covered]),
      builder: (context, child) {
        final t = forwarded.value;
        final c = covered.value;
        // 新页：浮到前景。
        final scale = enterBeginScale + (1 - enterBeginScale) * t;
        final opacity = t;
        final dy = enterBeginOffset * (1 - t);
        // 旧页：被推远 + 压暗。
        final prevScale = 1 + (previousEndScale - 1) * c;
        final prevOpacity = 1 - (1 - previousEndOpacity) * c;

        return Opacity(
          opacity: opacity * prevOpacity,
          child: Transform.translate(
            offset: Offset(0, dy * 100),
            child: Transform.scale(
              scale: scale * prevScale,
              child: child,
            ),
          ),
        );
      },
      child: child,
    );
  }
}

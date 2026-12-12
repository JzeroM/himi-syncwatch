import 'package:flutter/material.dart';

/// 762：**右向帘幕展开**页面转场（无卡入口的全站基座）。
///
/// 新页从**右边缘向左拉开显形**（ClipRect 遮罩 tween，页面零位移只显形），
/// 画卷/幕布的仪式感——纯遮罩动画没有位移重叠（687 横滑「双层反向位移」
/// 的坑天然规避），顺滑度极高；与 M5 高光扫过（斜扫）同族动效语言。
///
/// | 层 | 动效 |
/// |---|---|
/// | 新页 | 右→左遮罩显形（280ms）+ 轻淡入 |
/// | 旧页 | 原地不动（帘幕从其上拉开） |
///
/// 返回 = 帘幕向右收拢（220ms）。系统「减少动画」→ 纯淡入 120ms。
class CurtainRevealPageTransitionsBuilder extends PageTransitionsBuilder {
  const CurtainRevealPageTransitionsBuilder();

  /// 进入时长。
  static const Duration enterDuration = Duration(milliseconds: 280);

  /// 返回时长。
  static const Duration exitDuration = Duration(milliseconds: 220);

  /// 减少动画时的淡入时长。
  static const Duration reducedDuration = Duration(milliseconds: 120);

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
    // 无障碍：系统关闭动画 → 纯淡入（无遮罩位移）。
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      );
    }

    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return AnimatedBuilder(
      animation: curved,
      builder: (context, child) {
        final t = curved.value;
        // 帘幕：右边缘锚定、宽度比例 t（0 = 只见右缘一线，1 = 全开）。
        // 页面零位移——Align(widthFactor) 让子项右对齐裁切 = 纯显形。
        return Opacity(
          opacity: (0.4 + 0.6 * t).clamp(0.0, 1.0),
          child: ClipRect(
            child: Align(
              alignment: Alignment.centerRight,
              widthFactor: t <= 0 ? 0.001 : t,
              child: child,
            ),
          ),
        );
      },
      child: child,
    );
  }
}

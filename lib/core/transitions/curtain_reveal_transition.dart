import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/ui/liquid_spring.dart';

/// 762/763/773：**右向帘幕展开**页面转场（全站统一基座）。
///
/// | 方向 | 动效 | 参数 |
/// |---|---|---|
/// | 前进 | 新页从右缘向左**拉开显形**（ClipRect 遮罩 tween，页面零位移）+ 淡入浮现 | 280ms，[LiquidSpring.gentle] |
/// | 后退 | **逆播收拢**：显形遮罩向右收拢 + 淡出（下层原地不动、零位移） | 240ms，[LiquidSpring.gentle] |
///
/// 与 M5 高光扫过（斜扫）同族动效语言；687 横滑的「双层反向位移重叠」坑
/// 天然规避（前进零位移、后退单层）。
///
/// ## 763 帘幕显形修复
///
/// 曾用 `Align(widthFactor: t)` 收窄实现遮罩——**路由紧约束下 widthFactor
/// 被忽略**（Align 被撑满 → 无裁切 → 帘幕视觉死只剩淡入）。现用
/// [RightRevealClipper]：裁剪矩形右缘锚定、宽 = t×W，紧约束下必然生效。
///
/// ## 773 转场统一（Option A 液态揭开）
///
/// 前进曲线换 [LiquidSpring.gentle]（轻微回弹的「液态揭开」）；返回从
/// 「轻退淡出」改为**前进的逆播**（帘幕收拢 + 淡出，方向语义对称）；
/// 设置子页并入本基座（`_fadePage` 退役）；tab 同级切换用淡化（无方向，
/// 见 `ShellDesktopLayout`）。
///
/// 系统「减少动画」→ 纯淡入 120ms（无障碍恒优先）。
class CurtainRevealPageTransitionsBuilder extends PageTransitionsBuilder {
  const CurtainRevealPageTransitionsBuilder();

  /// 进入时长。
  static const Duration enterDuration = Duration(milliseconds: 280);

  /// 返回时长。
  static const Duration exitDuration = Duration(milliseconds: 240);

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
    // 无障碍：系统关闭动画 → 纯淡入（无遮罩/位移）。
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      );
    }

    final isPop = animation.status == AnimationStatus.reverse;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final raw = animation.value.clamp(0.0, 1.0);
        // 773：揭示进度走液态弹簧（轻回弹）；遮罩宽 clamp 在 clipper 内
        //（过冲段 = 略超全宽，观感是「揭开到底轻轻一弹」）。
        final t = LiquidSpring.gentle.transform(raw);
        if (isPop) {
          // 773：返回 = 前进逆播——显形遮罩向右收拢 + 淡出（零位移）。
          return Opacity(
            opacity: (1 - raw).clamp(0.0, 1.0),
            child: ClipRect(
              clipper: RightRevealClipper(t),
              child: child,
            ),
          );
        }
        // 前进：右向帘幕拉开（右缘锚定遮罩，页面零位移）+ 淡入浮现。
        return Opacity(
          opacity: (0.35 + 0.65 * t).clamp(0.0, 1.0),
          child: ClipRect(
            clipper: RightRevealClipper(t),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// 帘幕遮罩（763）：裁剪矩形**右缘锚定**、宽 = t×W——页面零位移纯显形。
/// t=0 不可见（宽 0），t=1 全开。紧约束下必然生效（Align 方案的坑）。
class RightRevealClipper extends CustomClipper<Rect> {
  const RightRevealClipper(this.t);

  /// 显形比例（0~1）。
  final double t;

  @override
  Rect getClip(Size size) {
    final w = size.width * t.clamp(0.0, 1.0);
    return Rect.fromLTWH(size.width - w, 0, w, size.height);
  }

  @override
  bool shouldReclip(RightRevealClipper oldClipper) => oldClipper.t != t;
}

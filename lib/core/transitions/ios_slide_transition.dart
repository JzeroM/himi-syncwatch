import 'package:flutter/material.dart';

/// 803：常规页面转场——**iOS 式滑动推入**（替换 762 右向帘幕）。
///
/// | 方向 | 动效 | 参数 |
/// |---|---|---|
/// | 前进 | 新页从右缘滑入（零淡入），旧页左移 1/3 幅做视差，新页左缘带投影 | 340ms easeOutCubic |
/// | 后退 | **逆播**（新页右滑出、旧页视差回正） | 300ms easeInOutCubic |
/// | 减少动画 | 纯淡入（无位移） | 120ms |
///
/// 为什么退役帘幕：762 的 ClipRect 右缘遮蔽本质是「擦除」，无方向纵深，
/// 用户反馈「转场不好看」。iOS 推入手感更自然：新页有实体滑动 + 底边
/// 投影，旧页轻微后撤形成纵深。
class IosSlidePageTransitionsBuilder extends PageTransitionsBuilder {
  const IosSlidePageTransitionsBuilder();

  /// 进入时长。
  static const Duration enterDuration = Duration(milliseconds: 340);

  /// 返回时长。
  static const Duration exitDuration = Duration(milliseconds: 300);

  /// 减少动画时的淡入时长。
  static const Duration reducedDuration = Duration(milliseconds: 120);

  /// 旧页视差后撤幅度（占自身宽度的比例）。
  static const double parallaxFraction = 1 / 3;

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
  ) =>
      build(context, animation, secondaryAnimation, child);

  /// 静态实现（不依赖 route 实例）——供自定义路由（如卡片展开的
  /// `CustomTransitionPage` 回退分支）复用同一套滑动推入。
  static Widget build(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // 无障碍：系统关闭动画 → 纯淡入（无位移）。
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      );
    }

    final enter = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
    // 被覆盖（旧页）时后撤：secondaryAnimation 0→1。
    final cover = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );

    // 本页自身：前进时从右滑入；返回时原路滑出（animation 反向）。
    final incoming = SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(enter),
      child: _SlideShadow(animation: animation, child: child),
    );

    // 本页被新页覆盖时：左移 1/3 幅（视差纵深）。
    return SlideTransition(
      position: Tween<Offset>(
        begin: Offset.zero,
        end: const Offset(-parallaxFraction, 0),
      ).animate(cover),
      child: incoming,
    );
  }
}

/// 新页左缘投影（滑动中才可见；落位后 alpha 归零，不留静态描边）。
class _SlideShadow extends StatelessWidget {
  const _SlideShadow({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final t = animation.value.clamp(0.0, 1.0);
        // 滑入途中 0.28 → 落位 0；反向滑出时同理（t 从 1 递减）。
        final alpha = (1 - t) * 0.28;
        return DecoratedBox(
          decoration: BoxDecoration(
            boxShadow: [
              if (alpha > 0.001)
                BoxShadow(
                  color: Color.fromRGBO(0, 0, 0, alpha),
                  blurRadius: 18,
                  spreadRadius: 2,
                  offset: const Offset(-6, 0),
                ),
            ],
          ),
          child: child,
        );
      },
      child: child,
    );
  }
}

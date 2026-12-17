import 'package:flutter/material.dart';

/// 807：常规页面转场——**纯覆盖滑入**（替换 803 的 iOS 推入）。
///
/// | 方向 | 动效 | 参数 |
/// |---|---|---|
/// | 前进 | 新页从右缘滑入**盖住**旧页；旧页完全不动、不淡、不投影 | 340ms easeOutCubic |
/// | 后退 | **逆播**（新页原路滑出，旧页仍不动） | 300ms easeInOutCubic |
/// | 减少动画 | 纯淡入 | 120ms |
///
/// ## 为什么去掉旧页视差/淡化
///
/// 803 的 iOS 推入让旧页左移 1/3 幅 + 新页淡入，用户反馈「能看到两个页面
/// 内容叠在一起 / 不好看」。纯覆盖滑入的关键约束：
///
/// - 新页**全程不透明**、无淡入 → 任一像素在任一时刻只属于一页，不会叠加；
/// - 旧页**零位移零淡出** → 不会被「拽走」露出下一层，也不会和壳层背景错位；
/// - 唯一的装饰是滑入中的新页左缘轻投影（落位归零），只加纵深、不改内容。
///
/// 透明零尺寸路由（单人 Qt 播放页）仍由 `_NoBarrierPageRoute.canTransitionFrom
/// => false` 兜住——它不参与任何转场联动，下面详情页纹丝不动。
class CoverSlidePageTransitionsBuilder extends PageTransitionsBuilder {
  const CoverSlidePageTransitionsBuilder();

  /// 进入时长。
  static const Duration enterDuration = Duration(milliseconds: 340);

  /// 返回时长。
  static const Duration exitDuration = Duration(milliseconds: 300);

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
  ) =>
      build(context, animation, secondaryAnimation, child);

  /// 静态实现（不依赖 route 实例）——供自定义路由（如 `/detail` 无卡片
  /// 起点时回退）复用同一套滑入。
  ///
  /// [secondaryAnimation] 刻意**不使用**：被覆盖页零位移（纯覆盖语义）。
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

    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(enter),
      child: _CoverEdgeShadow(animation: animation, child: child),
    );
  }
}

/// 新页左缘投影（只在滑入途中可见；落位后 alpha 归零，不留静态描边）。
class _CoverEdgeShadow extends StatelessWidget {
  const _CoverEdgeShadow({required this.animation, required this.child});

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

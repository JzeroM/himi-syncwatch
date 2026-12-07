import 'package:flutter/material.dart';

/// 707：**液态擦除**（前进）+ **玻璃融化**（返回）页面转场。
///
/// ## 前进：液态玻璃擦除
///
/// 新页从左向右**擦入覆盖**旧页，擦除边缘带一条液态玻璃高光带（宽 12、
/// 白 70%→透明渐变 + 外侧 8 模糊光晕）；旧页完全静止（无缩放/位移/变暗）。
/// 相比旧「景深推移」的双层同时动（晃感/重叠感），这里只有一层在动。
///
/// ## 返回：玻璃融化
///
/// 当前页从**底部向上逐段消融**（像玻璃融化流走），下层静止露出。
/// `ClipRect` 从下往上裁掉当前页（可见高度 1→0），裁切边缘同样带一条
/// 柔和的玻璃高光——与擦除共用高光语言，进/退观感成套。
///
/// ## 方向判定
///
/// Flutter 的 `PageTransitionsBuilder` 只给一个 [animation]：
/// - 进入时 `animation.status == forward/completed` → 擦除；
/// - 返回时 `status == reverse/dismissed` → 融化。
/// 同一 builder 内分流，无需 route 改接口。
///
/// - 进 340ms / 返 280ms，`easeOutCubic`；
/// - 系统「减少动画」→ 纯淡入 120ms（无障碍恒优先）。
class LiquidWipePageTransitionsBuilder extends PageTransitionsBuilder {
  const LiquidWipePageTransitionsBuilder();

  static const Duration enterDuration = Duration(milliseconds: 340);
  static const Duration exitDuration = Duration(milliseconds: 280);
  static const Duration reducedDuration = Duration(milliseconds: 120);

  /// 擦除/融化边缘高光带宽度。
  static const double glowWidth = 12.0;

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
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      );
    }

    final reversing = animation.status == AnimationStatus.reverse ||
        animation.status == AnimationStatus.dismissed;
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    // 用 LayoutBuilder 拿真实转场区域尺寸（比 MediaQuery 更准，转场未必全屏）。
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return AnimatedBuilder(
          animation: curved,
          builder: (context, child) {
            final v = curved.value.clamp(0.0, 1.0);
            return reversing
                ? _melt(v, size, child!)
                : _wipe(v, size, child!);
          },
          child: child,
        );
      },
    );
  }

  /// 前进：擦除进度 v（0→1），新页从左向右铺开。
  Widget _wipe(double v, Size size, Widget child) {
    final edgeX = size.width * v;
    return Stack(
      fit: StackFit.expand,
      children: [
        // 已擦入区域：ClipRect 裁到 0→edgeX 宽（child 保持原尺寸，不被压缩）。
        ClipRect(
          clipper: _RectClip(Rect.fromLTWH(0, 0, edgeX, size.height)),
          child: child,
        ),
        // 擦除边缘高光（竖直光带）。
        if (v > 0.001 && v < 0.999)
          Positioned(
            left: edgeX - glowWidth / 2,
            top: 0,
            bottom: 0,
            child: IgnorePointer(child: _verticalGlow()),
          ),
      ],
    );
  }

  /// 返回：融化进度 v（1→0），当前页从底向上消融。
  Widget _melt(double v, Size size, Widget child) {
    final visibleH = size.height * v;
    return Stack(
      fit: StackFit.expand,
      children: [
        // 可见区：ClipRect 从顶向下保留 visibleH。
        ClipRect(
          clipper: _RectClip(Rect.fromLTWH(0, 0, size.width, visibleH)),
          child: child,
        ),
        // 融化边缘高光（水平光带，贴在可见区下沿）。
        if (v > 0.001 && v < 0.999)
          Positioned(
            left: 0,
            right: 0,
            top: visibleH - glowWidth / 2,
            child: IgnorePointer(child: _horizontalGlow()),
          ),
      ],
    );
  }

  Widget _verticalGlow() => Container(
        key: const ValueKey('liquidWipeGlow'),
        width: glowWidth,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color(0x00FFFFFF),
              Color(0xB3FFFFFF),
              Color(0x00FFFFFF),
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: Color(0x66FFFFFF),
              blurRadius: 8,
              spreadRadius: 2,
            ),
          ],
        ),
      );

  Widget _horizontalGlow() => Container(
        key: const ValueKey('liquidWipeGlow'),
        height: glowWidth,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0x00FFFFFF),
              Color(0xB3FFFFFF),
              Color(0x00FFFFFF),
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: Color(0x66FFFFFF),
              blurRadius: 8,
              spreadRadius: 2,
            ),
          ],
        ),
      );
}

/// 裁切到指定矩形的 clipper（每次重建都更新矩形）。
class _RectClip extends CustomClipper<Rect> {
  const _RectClip(this.rect);

  final Rect rect;

  @override
  Rect getClip(Size size) => rect;

  @override
  bool shouldReclip(_RectClip old) => old.rect != rect;
}

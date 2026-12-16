import 'package:flutter/material.dart';

/// 无 [ModalBarrier] 的透明页路由（698 返回失效根因修复）。
///
/// 背景：[ModalRoute.buildModalBarrier] 无条件返回全屏 [ModalBarrier]
/// （即使 `barrierColor` 为 null），其内部 `_ModalBarrierGestureDetector`
/// 用 `HitTestBehavior.opaque` 吞掉全部点击；`dismissible=false` 时被点击
/// 还会触发系统 beep（`SystemSound.play(alert)`）。
///
/// 这正是「单人 Qt 播放页 `opaque:false` + `SizedBox.shrink`，详情页在
/// 下方透出**可见却点不到**」的根因——点击全被上层的透明 barrier 吸收，
/// 详情页「返回」按钮的 `onPressed` 根本不触发，ESC（键盘事件）不受
/// barrier 影响所以能返回。
///
/// 本页覆写 [buildModalBarrier] 返回零尺寸 `SizedBox.shrink`，使下层
/// 路由可见**且可交互**。仅用于「上层零尺寸、须把交互让给下层」的
/// 播放页场景；普通全屏路由（内容不透明）自身的 hit-test 已挡住下层，
/// 不受 barrier 移除影响。
class NoBarrierPage<T> extends Page<T> {
  const NoBarrierPage({
    required this.child,
    this.transitionsBuilder = _defaultTransitionsBuilder,
    this.transitionDuration = Duration.zero,
    this.reverseTransitionDuration = Duration.zero,
    this.maintainState = true,
    this.fullscreenDialog = false,
    this.opaque = false,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  });

  /// 页面内容。
  final Widget child;

  /// 转场构建（默认无动画直传）。
  final Widget Function(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) transitionsBuilder;

  final Duration transitionDuration;
  final Duration reverseTransitionDuration;
  final bool maintainState;
  final bool fullscreenDialog;
  final bool opaque;

  static Widget _defaultTransitionsBuilder(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      child;

  @override
  Route<T> createRoute(BuildContext context) => _NoBarrierPageRoute<T>(this);
}

class _NoBarrierPageRoute<T> extends PageRoute<T> {
  _NoBarrierPageRoute(NoBarrierPage<T> page) : super(settings: page);

  NoBarrierPage<T> get _page => settings as NoBarrierPage<T>;

  @override
  Duration get transitionDuration => _page.transitionDuration;

  @override
  Duration get reverseTransitionDuration => _page.reverseTransitionDuration;

  @override
  bool get maintainState => _page.maintainState;

  @override
  bool get fullscreenDialog => _page.fullscreenDialog;

  @override
  bool get opaque => _page.opaque;

  /// 806：透明零尺寸页（单人 Qt 播放页）压栈时**不驱动**下层路由的
  /// `secondaryAnimation`。
  ///
  /// 803 的 iOS 滑动推入给「被覆盖页」加了 1/3 视差：播放页一 push，下方
  /// 详情页就被左移 1/3 幅——而播放页是透明的，用户看到的就是「详情页
  /// 整体左移、右边空一块」（真机截图）。`PageRoute` 默认对 PageRoute
  /// 互相返回 true，所以必须在这里显式关掉。
  ///
  /// 弹窗/抽屉是 `PopupRoute`（非 PageRoute），框架本来就不驱动下层视差，
  /// 不受影响；普通不透明页面之间仍走既有视差（803 手感不回退）。
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) =>
      Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        child: _page.child,
      );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      _page.transitionsBuilder(context, animation, secondaryAnimation, child);

  /// 根因修复核心：barrier 返回零尺寸，不再吞点击/触发 beep。
  @override
  Widget buildModalBarrier() => const SizedBox.shrink();
}

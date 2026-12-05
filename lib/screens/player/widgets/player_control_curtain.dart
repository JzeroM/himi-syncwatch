import 'package:flutter/material.dart';

import 'package:himi_syncwatch/screens/player/widgets/player_glass_tiers.dart';

/// 幕布滑入方向：顶栏自上、底栏自下、右侧浮层自右。
enum PlayerCurtainEdge { top, bottom, right }

/// 控制层玻璃幕布进出（11）：显隐从硬切升级为「磨砂层自边缘滑入 +
/// 透明度呼吸」——显示时 slide + fade（easeOut，~200-250ms），隐藏反向。
///
/// 要点：
/// - **显隐时机/逻辑不变**：可见性仍完全由调用方的 `visible` 条件决定，
///   本组件只改过渡观感；隐藏反向播完后子树整棵卸载（与旧硬切一致，
///   不残留焦点/命中节点）。
/// - **不阻塞手势**：退场期间整层 [IgnorePointer]（命中测试穿到视频区），
///   滑入期间照常可点。
/// - **TV 幅度减弱**：滑移距离与时长见 [PlayerGlassTiers]。
/// - 只用 [FadeTransition]/[SlideTransition]（child 参数传入）驱动，
///   动画帧只重绘不重建子树——mpv 播放中零额外 rebuild。
class PlayerControlCurtain extends StatefulWidget {
  const PlayerControlCurtain({
    super.key,
    required this.visible,
    required this.edge,
    required this.child,
    this.tvMode = false,
  });

  /// 是否可见（决定显隐时机；本组件只做过渡）。
  final bool visible;

  /// 滑入方向（顶栏自上 / 底栏自下 / 浮层自右）。
  final PlayerCurtainEdge edge;

  /// TV 模式动效幅度减弱。
  final bool tvMode;

  final Widget child;

  @override
  State<PlayerControlCurtain> createState() => _PlayerControlCurtainState();
}

class _PlayerControlCurtainState extends State<PlayerControlCurtain>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: PlayerGlassTiers.curtainDuration(tvMode: widget.tvMode),
    );
    // 过渡起止时重建一次：退场播完才能把子树整棵卸载（动画帧中间不
    // 重建，子树由 Fade/SlideTransition 的 child 缓存）。
    _controller.addStatusListener(_onStatus);
    // 首次显示同样走幕布滑入（进播放器时控制层自边缘浮出）
    if (widget.visible) {
      _controller.forward();
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed ||
        status == AnimationStatus.completed) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(PlayerControlCurtain oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) {
      if (widget.visible) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    // 先停/销毁 ticker，再走 mixin dispose（避免 active Ticker 断言）
    _controller.dispose();
    super.dispose();
  }

  /// 就位反方向的滑移偏移（`t`=1 在边缘外，`t`=0 就位）。
  Offset _slideOffset(double t) {
    final e = PlayerGlassTiers.slideExtent(tvMode: widget.tvMode);
    return switch (widget.edge) {
      PlayerCurtainEdge.top => Offset(0, -e * t),
      PlayerCurtainEdge.bottom => Offset(0, e * t),
      PlayerCurtainEdge.right => Offset(e * t, 0),
    };
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible && _controller.isDismissed) {
      // 退场完成（或从未显示）：整棵卸载，与旧硬切行为一致。
      return const SizedBox.shrink();
    }
    // 透明度呼吸：淡入在位移收尾前完成（0~85% 区间），形成「先透出、
    // 后就位」的分层节奏；隐藏反向。
    final Animation<double> fade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.85, curve: Curves.easeOut),
    );
    final Animation<Offset> slide = Tween<Offset>(
      begin: _slideOffset(1),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    return FadeTransition(
      key: const ValueKey('playerCurtainFade'),
      opacity: fade,
      child: SlideTransition(
        key: const ValueKey('playerCurtainSlide'),
        position: slide,
        // 退场期间屏蔽命中/语义，避免「看不见还能点」
        child: IgnorePointer(
          ignoring: !widget.visible,
          child: ExcludeSemantics(excluding: !widget.visible, child: widget.child),
        ),
      ),
    );
  }
}

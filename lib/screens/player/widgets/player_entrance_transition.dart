import 'package:flutter/material.dart';

/// 9-动效 / 706：播放器入场——**纯淡入**（0→1，220ms easeOutCubic）。
///
/// ## 为什么去掉缩放（706 拍板）
///
/// 旧实现是 0.92→1.0 缩放淡入，与路由层转场叠加：路由在位移的同时画面又
/// 在局部缩放，两层动画互相干扰（用户真机反馈「入场不好看」）。且播放器
/// 初始化时视频区尺寸在变，缩放会让画面二次变形。
///
/// 706 起播放器路由本身走 CRT 老电视特效（`CrtTransition.open`），本组件
/// 只负责**画面内容的柔和淡入**（避免视频首帧生硬跳出），不再缩放。
///
/// - 只播一次（initState 起跑），中途 rebuild 不重播；
/// - 系统「减少动画」→ 直出（零动画）。
class PlayerEntranceTransition extends StatefulWidget {
  const PlayerEntranceTransition({
    super.key,
    required this.child,
    this.tvMode = false,
  });

  final Widget child;

  /// TV 模式（保留参数以兼容调用点；淡入时长一致）。
  final bool tvMode;

  /// 淡入时长。
  static const Duration fadeDuration = Duration(milliseconds: 220);

  @override
  State<PlayerEntranceTransition> createState() =>
      _PlayerEntranceTransitionState();
}

class _PlayerEntranceTransitionState extends State<PlayerEntranceTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: PlayerEntranceTransition.fadeDuration,
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    return FadeTransition(
      key: const ValueKey('playerEntranceFade'),
      // 无障碍：减少动画时直接 1（不闪）。
      opacity: reduce
          ? const AlwaysStoppedAnimation<double>(1)
          : curved,
      child: widget.child,
    );
  }
}

import 'package:flutter/material.dart';

import 'package:himi_syncwatch/screens/player/widgets/player_glass_tiers.dart';

/// 9-动效：播放器入场转场——从详情页进入播放器「缩放淡入」
/// （0.92→1.0 scale + 淡入，~250ms easeOutCubic）。
///
/// - **纯播放器侧实现**：只包本页根节点（Scaffold），不改详情页、不用 Hero；
/// - 只播一次（initState 起跑），中途 rebuild 不重播；
/// - TV 模式动效幅度自动减弱（[PlayerGlassTiers.entranceBeginScale]）；
/// - 只用 [FadeTransition]/[ScaleTransition] 驱动，动画帧不重建子树。
class PlayerEntranceTransition extends StatefulWidget {
  const PlayerEntranceTransition({
    super.key,
    required this.child,
    this.tvMode = false,
  });

  final Widget child;

  /// TV 模式动效幅度减弱。
  final bool tvMode;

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
      duration: PlayerGlassTiers.entranceDuration,
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Animation<double> curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    return FadeTransition(
      key: const ValueKey('playerEntranceFade'),
      opacity: curved,
      child: ScaleTransition(
        key: const ValueKey('playerEntranceScale'),
        scale: Tween<double>(
          begin: PlayerGlassTiers.entranceBeginScale(tvMode: widget.tvMode),
          end: 1,
        ).animate(curved),
        child: widget.child,
      ),
    );
  }
}

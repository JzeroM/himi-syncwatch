import 'package:flutter/material.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/utils/motion.dart';

/// 703e A3：统一滑入滑出显隐——隐藏干脆滑出（[UiMotion.slideOut] 180ms
/// `easeInCubic`）、出现 Q 弹滑入（[UiMotion.slideIn] 220ms `easeOutBack`）。
///
/// 【为什么不是瞬时】703d 瞬时显隐「突然跳出来」太生硬；【为什么不是
/// 淡化】旧 AnimatedOpacity 淡化观感已被拍板否掉——本组件**纯 transform
/// 位移、零淡化**，且维持占位（不跳布局）；系统「减少动画」瞬时。
class SlideHide extends StatelessWidget {
  const SlideHide({
    super.key,
    required this.visible,
    required this.child,
    this.hideOffset = const Offset(0, 1.2),
  });

  /// 是否可见（隐藏期不参与命中测试）。
  final bool visible;

  final Widget child;

  /// 隐藏位移（导航向下滑出 (0, 1.2)；顶栏胶囊向上滑出 (0, -1.2)）。
  final Offset hideOffset;

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : hideOffset,
        duration: reduced
            ? Duration.zero
            : (visible ? UiMotion.slideIn : UiMotion.slideOut),
        curve: visible ? UiMotion.springy : Curves.easeInCubic,
        child: child,
      ),
    );
  }
}

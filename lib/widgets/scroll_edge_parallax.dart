import 'package:flutter/material.dart';

import 'package:himi_syncwatch/utils/motion.dart';

/// 820：滚动边缘视差——海报卡越靠近视口上下边缘越轻微「退后」。
///
/// ## 效果
///
/// 卡片完整处于视口内时 scale = 1.0；接近上/下边缘时线性缩到
/// [edgeScale]（默认 0.92——0.97 在真机上几乎看不出来，用户反馈
/// 「不够明显」，这里加大到 8% 退缩，配 140px 影响带），形成
/// 「画面中央浮起、边缘沉入」的纵深，
/// 与 Apple TV / tvOS 的滚动观感一致。
///
/// ## 为什么不用 Transform.scale 包整卡
///
/// 缩放**不改变布局尺寸**（只影响绘制），因此不会引起重排与滚动范围
/// 抖动。代价是每帧需要算一次位置——用 [_throttle] 把计算限制在滚动帧。
///
/// ## 关闭条件
///
/// - 系统「减少动画」→ 直接返回 child（零开销）；
/// - 无障碍/测试环境通过 [enabled] 关闭。
class ScrollEdgeParallax extends StatefulWidget {
  const ScrollEdgeParallax({
    super.key,
    required this.child,
    this.edgeScale = 0.92,
    this.enabled = true,
    this.fadeZone = 140,
  });

  final Widget child;

  /// 贴近边缘时的最小缩放。
  final double edgeScale;

  final bool enabled;

  /// 边缘影响带宽度（逻辑像素）：距视口边缘该距离内开始缩放。
  final double fadeZone;

  @override
  State<ScrollEdgeParallax> createState() => _ScrollEdgeParallaxState();
}

class _ScrollEdgeParallaxState extends State<ScrollEdgeParallax> {
  ScrollPosition? _position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _position = Scrollable.maybeOf(context)?.position;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || Motion.reduced(context)) return widget.child;
    final pos = _position;
    if (pos == null) return widget.child;
    // 只重建本卡片（不 setState 整页），滚动长列表时不拖累帧率。
    return ListenableBuilder(
      listenable: pos,
      builder: (context, _) => _scaled(context),
      child: widget.child,
    );
  }

  Widget _scaled(BuildContext context) {
    final pos = _position;
    final box = context.findRenderObject();
    if (pos == null || box is! RenderBox || !box.hasSize) {
      return widget.child;
    }
    // 卡片顶部在**屏幕坐标系**中的位置（getTransformTo 已含滚动位移）。
    final matrix = box.getTransformTo(null);
    final origin = MatrixUtils.transformPoint(matrix, Offset.zero);
    final screenHeight = MediaQuery.sizeOf(context).height;
    final h = box.size.height * (matrix.getMaxScaleOnAxis());

    // 距屏幕上/下边缘的最近距离（用屏幕坐标，避开视口/安全区换算）。
    final nearTop = origin.dy.clamp(0.0, double.infinity);
    final nearBottom =
        (screenHeight - (origin.dy + h)).clamp(0.0, double.infinity);
    final nearest = nearTop < nearBottom ? nearTop : nearBottom;

    // 在 fadeZone 内线性从 1.0 降到 edgeScale；超出则恒 1.0。
    final t = (nearest / widget.fadeZone).clamp(0.0, 1.0);
    final scale = widget.edgeScale + (1.0 - widget.edgeScale) * t;
    if ((scale - 1.0).abs() < 0.001) return widget.child;

    // 缩放 + 边缘轻微淡出：只缩不放暗，肉眼几乎察觉不到；叠加透明度
    // 消退后「贴边的卡退到后面」才有明确层次（真机反馈 0.97 太轻）。
    final opacity = 0.55 + 0.45 * t;
    return Transform.scale(
      scale: scale,
      child: opacity >= 0.999
          ? widget.child
          : Opacity(opacity: opacity, child: widget.child),
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:himi_syncwatch/screens/player/widgets/seek_time_labels.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import '../../../core/ui_tokens.dart';

/// 进度条轨道几何：与 Flutter `BaseSliderTrackShape.getPreferredRect` 同式
/// （按 thumb/overlay 直径内缩），保证流光带与拖动气泡的尖与 thumb 严格同轴。
///
/// 值 → x 的映射同 `_RenderSlider`：`x = trackRect.left + t * trackRect.width`
/// （连续滑杆；见 slider.dart `_calcThumbCenter`）。玻璃/降级两档主题的
/// thumb(16)/overlay(28) 尺寸固定，见 `glassSliderTheme`。
Rect seekTrackRect(
  Size size, {
  double trackHeight = 6,
  double thumbDiameter = 16,
  double overlayDiameter = 28,
}) {
  final inset = math.max(overlayDiameter / 2, thumbDiameter / 2);
  final top = (size.height - trackHeight) / 2;
  final width = math.max(0.0, size.width - inset * 2);
  return Rect.fromLTWH(inset, top, width, trackHeight);
}

/// 进度比例（0~1）→ 轨道坐标 x。
double seekFractionToDx(Rect trackRect, double fraction) =>
    trackRect.left + fraction.clamp(0.0, 1.0) * trackRect.width;

/// 气泡水平定位：中心严格落在 x（与 thumb 同轴），垂直居中于气泡带。
///
/// 不用 `Align` + fractional alignment——那会按 child 宽度偏移，气泡宽度
/// 变化时跟随手指会歪。
class _CenterAtXDelegate extends SingleChildLayoutDelegate {
  const _CenterAtXDelegate({required this.x, required this.bandHeight});

  /// 气泡中心目标 x（父坐标系）。
  final double x;

  /// 气泡带高度（垂直居中用）。
  final double bandHeight;

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset(x - childSize.width / 2, (bandHeight - childSize.height) / 2);

  @override
  bool shouldRelayout(_CenterAtXDelegate oldDelegate) =>
      oldDelegate.x != x || oldDelegate.bandHeight != bandHeight;
}

/// 13a 缓冲段流光：在「当前进度 → 缓冲尽头」的窄带上画一层缓慢流动的
/// 微光，提示「在加载」。
///
/// 低开销（mpv 播放中不得掉帧）：
/// - 独立 [RepaintBoundary] + [CustomPainter]，动画 tick 只触发**该 painter**
///   重绘（`repaint` 监听动画），不重建任何 widget/子树；
/// - 没有缓冲领先量时动画器直接停走（`repeat` 关闭），零帧开销；
/// - 微光只是一条渐变色带做位移，无模糊/无 BackdropFilter。
class BufferedShimmerOverlay extends StatefulWidget {
  const BufferedShimmerOverlay({
    super.key,
    required this.positionFraction,
    required this.bufferedFraction,
    this.accent = const Color(0xFF6366F1),
    this.trackHeight = 6,
  });

  /// 当前进度 0~1（流光起点 = thumb 右缘，绝不遮 thumb）。
  final double positionFraction;

  /// 缓冲尽头 0~1（流光终点）。
  final double bufferedFraction;

  /// 流光基色（accent）。
  final Color accent;

  /// 轨高（与 `glassSliderTheme` 一致：玻璃 6 / 降级 3）。
  final double trackHeight;

  @override
  State<BufferedShimmerOverlay> createState() => _BufferedShimmerOverlayState();
}

class _BufferedShimmerOverlayState extends State<BufferedShimmerOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  bool get _hasBand =>
      widget.bufferedFraction - widget.positionFraction > 0.01;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    _syncRunning();
  }

  @override
  void didUpdateWidget(BufferedShimmerOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncRunning();
  }

  void _syncRunning() {
    // 有缓冲领先量才流动；否则停走（省电/省帧）
    if (_hasBand) {
      _controller.repeat();
    } else {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasBand) return const SizedBox.shrink();
    return RepaintBoundary(
      child: CustomPaint(
        painter: _BufferedShimmerPainter(
          progress: _controller,
          positionFraction: widget.positionFraction,
          bufferedFraction: widget.bufferedFraction,
          accent: widget.accent,
          trackHeight: widget.trackHeight,
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _BufferedShimmerPainter extends CustomPainter {
  _BufferedShimmerPainter({
    required this.progress,
    required this.positionFraction,
    required this.bufferedFraction,
    required this.accent,
    required this.trackHeight,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final double positionFraction;
  final double bufferedFraction;
  final Color accent;
  final double trackHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final track = seekTrackRect(size, trackHeight: trackHeight);
    if (track.width <= 0) return;
    // 流光带从 thumb 右缘起（thumb 半径留空），到缓冲尽头止
    final x0 = seekFractionToDx(track, positionFraction) + trackHeight;
    final x1 = seekFractionToDx(track, bufferedFraction);
    if (x1 - x0 <= 1) return;
    final band = Rect.fromLTRB(x0, track.top, x1, track.bottom);
    final radius = Radius.circular(track.height / 2);
    final rrect = RRect.fromRectAndRadius(band, radius);

    // 1) 缓冲段底：淡 accent，低调提示「这段已就绪/在加载」
    canvas.drawRRect(
      rrect,
      Paint()..color = accent.withValues(alpha: 0.14),
    );

    // 2) 流动微光：一条高光带沿缓冲段循环左→右（clip 保证不外溢）
    final shimmerWidth = math.max(24.0, band.width * 0.35);
    final travel = band.width + shimmerWidth;
    final dx = band.left - shimmerWidth + progress.value * travel;
    final glow = Rect.fromLTWH(dx, band.top, shimmerWidth, band.height);
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(
      glow,
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.08),
            Colors.white.withValues(alpha: 0.22),
            Colors.white.withValues(alpha: 0.08),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(glow),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BufferedShimmerPainter oldDelegate) =>
      oldDelegate.positionFraction != positionFraction ||
      oldDelegate.bufferedFraction != bufferedFraction ||
      oldDelegate.accent != accent ||
      oldDelegate.trackHeight != trackHeight;
}

/// 13b 拖动时间气泡：拖动进度条时时间数值气泡**放大**跟随手指/鼠标位置，
/// 松开淡出。
///
/// - 位置由值 → x 映射（[seekFractionToDx]，与 thumb 同轴）；
/// - 放大 = 出现时 `easeOutBack` 0.86→1.0（「弹出放大」观感），淡出 =
///   松开后 ~200ms 透明度回落；退场完成后整棵卸载；
/// - 只重排 Align 的位置参数，气泡本体不重建（跟随不掉帧）。
class SeekDragBubble extends StatefulWidget {
  const SeekDragBubble({
    super.key,
    required this.dragging,
    required this.valueMs,
    required this.durationMs,
    this.trackHeight = 6,
  });

  /// 是否正在拖动（true=放大浮现 / false=淡出）。
  final bool dragging;

  /// 当前拖动值（毫秒）。
  final double valueMs;

  /// 总时长（毫秒；决定气泡横向位置比例）。
  final int durationMs;

  /// 轨高（与 `glassSliderTheme` 一致：玻璃 6 / 降级 3）。
  final double trackHeight;

  @override
  State<SeekDragBubble> createState() => _SeekDragBubbleState();
}

class _SeekDragBubbleState extends State<SeekDragBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      reverseDuration: const Duration(milliseconds: 200),
    );
    // 淡出播完重建一次以卸载气泡（动画帧中间不重建）
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.dismissed ||
          status == AnimationStatus.completed) {
        setState(() {});
      }
    });
    if (widget.dragging) _controller.forward();
  }

  @override
  void didUpdateWidget(SeekDragBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dragging != widget.dragging) {
      if (widget.dragging) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.dragging && _controller.isDismissed) {
      return const SizedBox.shrink();
    }
    final fraction = widget.durationMs > 0
        ? (widget.valueMs / widget.durationMs).clamp(0.0, 1.0)
        : 0.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final track = seekTrackRect(size, trackHeight: widget.trackHeight);
        final x = seekFractionToDx(track, fraction);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              top: -_bubbleHeight - 12,
              width: size.width,
              height: _bubbleHeight,
              // 气泡中心严格落在 x（与 thumb 同轴）：CenterAt 布局
              // 不受气泡自身宽度影响（Align 的 fractional 对齐会按
              // child 宽度偏移，跟随手指会歪）。
              child: CustomSingleChildLayout(
                delegate: _CenterAtXDelegate(x: x, bandHeight: _bubbleHeight),
                child: FadeTransition(
                  opacity: CurvedAnimation(
                    parent: _controller,
                    curve: Curves.easeOut,
                  ),
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.86, end: 1).animate(
                      CurvedAnimation(
                        parent: _controller,
                        curve: Curves.easeOutBack,
                      ),
                    ),
                    child: _buildCapsule(context),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCapsule(BuildContext context) {
    final ms = widget.valueMs.clamp(0, math.max(0, widget.durationMs));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        // 深色磨砂胶囊（弹层 token，勿刺眼白）
        color: GlassConfig.playerPanelBase,
        borderRadius: BorderRadius.circular(UiTokens.radiusSm),
        border: Border.all(color: GlassConfig.playerPanelRim),
        boxShadow: GlassConfig.playerPanelShadow,
      ),
      child: Text(
        formatPlayerDuration(Duration(milliseconds: ms.toInt())),
        style: TextStyle(
          color: GlassConfig.playerPanelTextPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  static const double _bubbleHeight = 30;
}

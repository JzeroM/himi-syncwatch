import 'package:flutter/material.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';

/// 721：步骤进度点条（声网页顶栏）——N 个点 + 点间连接线，当前点放大
/// 填充主题色并带浅色外环，位置随 [position] **连续**滑动（翻页动画/拖拽
/// 进行中逐帧跟随，不是翻完才跳）。
///
/// - [count]：步数（≥1）
/// - [position]：当前页位（0..count-1 连续值，可带小数）
/// - [color]：当前点颜色（主题色，[UiTokens.navAccent]）
class StepProgressDots extends StatelessWidget {
  const StepProgressDots({
    super.key,
    required this.count,
    required this.position,
    required this.color,
    this.height = 20,
  });

  final int count;
  final double position;
  final Color color;
  final double height;

  /// 纯几何：第 [index] 个点的圆心 x（供测试锁定分布均匀性）。
  ///
  /// 两端各留 [edge] 余量，点间等距；单点时居中。
  static double dotCenterX(int index, double width, int count,
      {double edge = 12}) {
    if (count <= 1) return width / 2;
    final span = width - edge * 2;
    return edge + span * index / (count - 1);
  }

  @override
  Widget build(BuildContext context) {
    final hc = HimiColors.of(context);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _StepDotsPainter(
          count: count,
          position: position.clamp(0.0, (count - 1).toDouble()),
          color: color,
          // 795b：亮色系下连接线/未激活点用深色（暗色保持原白系）。
          lineColor: hc.isDark
              ? Colors.white.withValues(alpha: 0.18)
              : hc.divider,
          idleColor: hc.isDark
              ? Colors.white.withValues(alpha: 0.28)
              : hc.text38,
        ),
      ),
    );
  }
}

class _StepDotsPainter extends CustomPainter {
  _StepDotsPainter({
    required this.count,
    required this.position,
    required this.color,
    required this.lineColor,
    required this.idleColor,
  });

  final int count;
  final double position;
  final Color color;
  final Color lineColor;
  final Color idleColor;

  static const double _inactiveRadius = 3.2;
  static const double _activeRadius = 5.8;
  static const double _ringRadius = 9.2;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    double cx(int i) => StepProgressDots.dotCenterX(i, size.width, count);

    // 连接线（灰、细）——先画，被点盖住中段。
    final line = Paint()
      ..color = lineColor
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < count - 1; i++) {
      canvas.drawLine(Offset(cx(i), cy), Offset(cx(i + 1), cy), line);
    }

    // 未激活点（全部先画，激活点随后盖上层）。
    final idle = Paint()..color = idleColor;
    final base = position.floor().clamp(0, count - 1);
    final next = (base + 1).clamp(0, count - 1);
    final frac = position - base;
    for (var i = 0; i < count; i++) {
      canvas.drawCircle(Offset(cx(i), cy), _inactiveRadius, idle);
    }

    // 激活点：位置线性插值连续滑动 + 浅色外环 + 主题色实心。
    final ax = cx(base) + (cx(next) - cx(base)) * frac;
    canvas.drawCircle(
      Offset(ax, cy),
      _ringRadius,
      Paint()..color = color.withValues(alpha: 0.22),
    );
    canvas.drawCircle(Offset(ax, cy), _activeRadius, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_StepDotsPainter old) =>
      old.count != count ||
      old.position != position ||
      old.color != color ||
      old.lineColor != lineColor ||
      old.idleColor != idleColor;
}

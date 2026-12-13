import 'package:flutter/material.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';

/// 767：⌐ 形连体玻璃——侧边栏玻璃柱（全高）与自绘标题条横臂合为
/// **一块玻璃**（用户诉求「自绘玻璃标题条要和侧边栏连接」）。
///
/// 结构：单 [GlassContainer] 实例（桌面端 = 一次 [BackdropFilter] 原生
/// 磨砂，零 shader）+ [LShapeClipper] L 形裁剪——柱与臂是同一个模糊
/// 面，左上角**结构上无接缝**（两块玻璃拼接会在交界产生双模糊带/双
/// 描边线，单实例裁剪没有这个问题）。
///
/// 描边：外缘（窗口四周）由 GlassContainer 自带 `Border.all(rimColor)`
/// 承担——被 L 形裁剪后恰好只剩 L 形外轮廓；内凹两段（横臂下缘、柱右
/// 内缘）由 [LShapeRimPainter] 补画 1px 白线 + 内圈暗线，与
/// [GlassRimPainter] 同语言。
///
/// 圆角：交由 DWM 窗口圆角裁剪（Win11 `DWMWCP_ROUND`）——还原态窗口
/// 圆角自然裁出玻璃圆角，最大化时窗口直角、玻璃同直角，无需状态同步。
class LShapedGlass extends StatelessWidget {
  const LShapedGlass({
    super.key,
    required this.railWidth,
    required this.armHeight,
    this.tint = const Color(0x12FFFFFF),
  });

  /// 玻璃柱宽度（= 侧边栏轨道宽，随抽屉展开动画变化）。
  final double railWidth;

  /// 标题条横臂高度（与 [WindowTitleBar] 同高）。
  final double armHeight;

  /// 玻璃叠色（默认同侧边栏玻璃）。
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return ClipPath(
      clipper: LShapeClipper(railWidth: railWidth, armHeight: armHeight),
      child: CustomPaint(
        foregroundPainter: LShapeRimPainter(
          railWidth: railWidth,
          armHeight: armHeight,
        ),
        child: GlassContainer(
          borderRadius: BorderRadius.zero,
          tint: tint,
          // 连体玻璃贴窗口边缘，不需要悬浮投影（阴影会被裁剪外溢到内容区）。
          showShadow: false,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// ⌐ 形裁剪：玻璃柱（0..railWidth × 全高）∪ 横臂（全宽 × 0..armHeight）。
class LShapeClipper extends CustomClipper<Path> {
  const LShapeClipper({required this.railWidth, required this.armHeight});

  final double railWidth;
  final double armHeight;

  @override
  Path getClip(Size size) {
    final path = Path();
    // 柱
    path.addRect(Rect.fromLTWH(0, 0, railWidth, size.height));
    // 臂（与柱在左上角重叠，nonzero 填充 = 并集，无缝）
    path.addRect(Rect.fromLTWH(0, 0, size.width, armHeight));
    return path;
  }

  @override
  bool shouldReclip(covariant LShapeClipper oldClipper) =>
      oldClipper.railWidth != railWidth || oldClipper.armHeight != armHeight;
}

/// 连体玻璃内凹两段的补描边（横臂下缘 x∈[railWidth,W] y=armHeight、
/// 柱右内缘 x=railWidth y∈[armHeight,H]）：外圈亮线 + 内圈暗线，
/// [GlassRimPainter] 同语言。
class LShapeRimPainter extends CustomPainter {
  const LShapeRimPainter({required this.railWidth, required this.armHeight});

  final double railWidth;
  final double armHeight;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final highlight = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = GlassConfig.rimColor;
    final inner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = GlassConfig.innerRimColor;

    // 横臂下缘（玻璃在上侧）。
    final y = armHeight - 0.5;
    canvas.drawLine(Offset(railWidth, y), Offset(size.width, y), highlight);
    canvas.drawLine(Offset(railWidth, y + 1), Offset(size.width, y + 1), inner);
    // 柱右内缘（玻璃在左侧）。
    final x = railWidth - 0.5;
    canvas.drawLine(Offset(x, armHeight), Offset(x, size.height), highlight);
    canvas.drawLine(Offset(x + 1, armHeight), Offset(x + 1, size.height), inner);
  }

  @override
  bool shouldRepaint(covariant LShapeRimPainter oldDelegate) =>
      oldDelegate.railWidth != railWidth || oldDelegate.armHeight != armHeight;
}

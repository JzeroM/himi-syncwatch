import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import '../../core/ui_tokens.dart';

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
/// 圆角：外轮廓交由 DWM 窗口圆角裁剪（Win11 `DWMWCP_ROUND`）——还原态
/// 窗口圆角自然裁出玻璃圆角，最大化时窗口直角、玻璃同直角。
///
/// 768 美化（用户「两之间夹角不要直角，侧边栏两状态都不要直角」）：
/// - **内凹拐角圆角**：臂与柱的内凹直角改 1/4 圆弧过渡（[radius]，
///   与侧边栏 `BorderRadius.circular(UiTokens.radiusLg)` 同语言）——收起/展开/动画
///   中间态都无直角（clipper/painter 随 [railWidth] 重算）；
/// - **A1 顶光渐变**：横臂自上而下 + 柱左缘向内的极淡提亮（光源方向
///   全站统一），被 L 形裁剪天然贴形；
/// - **A2 弯角弧光**：凹角弧段加一层模糊亮弧（玻璃弯折处的折光）；
/// - **A3 描边渐变**：外轮廓亮线左上亮 → 右下渐弱（真实玻璃边缘反光）；
/// - **C6 失焦淡化**：[focused] 为 false 时整体减淡（macOS 失焦窗口语义）。
class LShapedGlass extends StatelessWidget {
  const LShapedGlass({
    super.key,
    required this.railWidth,
    required this.armHeight,
    this.tint = const Color(0x12FFFFFF),
    this.radius = kLShapeCornerRadius,
    this.focused = true,
  });

  /// 玻璃柱宽度（= 侧边栏轨道宽，随抽屉展开动画变化）。
  final double railWidth;

  /// 标题条横臂高度（与 [WindowTitleBar] 同高）。
  final double armHeight;

  /// 玻璃叠色（默认同侧边栏玻璃）。
  final Color tint;

  /// 内凹拐角圆角（768：柱与臂夹角不做直角）。
  final double radius;

  /// 768（C6）：窗口激活态——失焦时整体减淡。
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final glass = ClipPath(
      clipper: LShapeClipper(
        railWidth: railWidth,
        armHeight: armHeight,
        radius: radius,
      ),
      child: CustomPaint(
        foregroundPainter: LShapeRimPainter(
          railWidth: railWidth,
          armHeight: armHeight,
          radius: radius,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            GlassContainer(
              borderRadius: BorderRadius.zero,
              tint: tint,
              // 连体玻璃贴窗口边缘，不需要悬浮投影（阴影会被裁剪外溢到内容区）。
              showShadow: false,
              child: const SizedBox.expand(),
            ),
            // 768 A1：顶光渐变（横臂 + 柱左缘，光源方向全站统一）。
            _TopLightGradient(armHeight: armHeight, railWidth: railWidth),
          ],
        ),
      ),
    );
    // 768（C6）：失焦整体减淡（玻璃叠色/描边/弧光一起退，激活恢复）。
    // 780：RepaintBoundary 隔离玻璃重绘——与三钮 hover 重绘分层，
    // 防同层重合成出白条/残影。
    return RepaintBoundary(
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        opacity: focused ? 1.0 : 0.6,
        child: glass,
      ),
    );
  }
}

/// 内凹拐角默认半径（与侧边栏玻璃 `BorderRadius.circular(UiTokens.radiusLg)` 同语言）。
///
/// 769：维持 20（用户拍板「拐角不用加大」）——「圆角看不出来」的真因
/// 不是半径小，而是**内容层把拐角玻璃盖掉了**（内容盒从 x=railWidth
/// 起、z 序在玻璃之上，把弧形薄片盖成透明；见 [LShapeNotchClipper]）。
const double kLShapeCornerRadius = 20;

/// 768 A1：顶光渐变叠色——横臂自上而下提亮 + 柱左缘向内微亮。
class _TopLightGradient extends StatelessWidget {
  const _TopLightGradient({required this.armHeight, required this.railWidth});

  final double armHeight;
  final double railWidth;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // 横臂顶光：y=0 处 4% 白 → 臂底归零。
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: armHeight,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x0AFFFFFF), Color(0x00FFFFFF)],
              ),
            ),
          ),
        ),
        // 柱左光：左缘 3% 白 → railWidth 12% 处归零（约 24px）。
        Positioned(
          top: 0,
          left: 0,
          bottom: 0,
          width: railWidth,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [Color(0x08FFFFFF), Color(0x00FFFFFF)],
                stops: [0.0, 0.12],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// ⌐ 形裁剪：玻璃柱（0..railWidth × 全高）∪ 横臂（全宽 × 0..armHeight），
/// 内凹拐角 [radius] 1/4 圆弧过渡（768：夹角不做直角）。
///
/// 【几何】轮廓一笔走完：臂上缘 → 臂右端 → 臂下缘到弧起点 → 凹弧
/// （圆心在缺口侧 (railWidth + r, armHeight + r)，弧向拐点弯、把拐角
/// 圆滑填过）→ 柱右缘 → 柱底。收起/展开两状态与动画中间态同一份
/// 几何（以 [railWidth] 为参数重算）。
class LShapeClipper extends CustomClipper<Path> {
  const LShapeClipper({
    required this.railWidth,
    required this.armHeight,
    this.radius = kLShapeCornerRadius,
  });

  final double railWidth;
  final double armHeight;
  final double radius;

  /// 有效圆角（不超半宽/半高，防极端尺寸自交）。
  double get _r => radius
      .clamp(0, math.min(railWidth / 2, armHeight / 2))
      .toDouble();

  @override
  Path getClip(Size size) {
    final r = _r;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, armHeight)
      ..lineTo(railWidth + r, armHeight)
      // 凹弧：臂下缘切点 → 柱右缘切点，圆心在缺口侧、弧向拐点弯
      //（counterclockwise + 小弧 = 拐角圆滑填过）。
      ..arcToPoint(
        Offset(railWidth, armHeight + r),
        radius: Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(railWidth, size.height)
      ..lineTo(0, size.height)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(covariant LShapeClipper oldClipper) =>
      oldClipper.railWidth != railWidth ||
      oldClipper.armHeight != armHeight ||
      oldClipper.radius != radius;
}

/// ⌐ 形玻璃的**缺口侧**互补裁剪——shell 内容区专用（769）。
///
/// 【为什么内容要裁】内容盒从 x=railWidth 起、z 序在 ⌐ 玻璃**之上**，
/// 会把凹弧拐角那片弧形玻璃（弧最深伸入内容盒 ~0.3r）整个盖掉——
/// 实测（769 真机取证）「拐角那小部分区域透明、和侧边栏标题栏不一致」
/// 的真因就是它，不是圆角大小/高光问题。内容按缺口裁剪后：
/// - 拐角玻璃永远露出（与侧边栏、标题条同一块玻璃、同背景）；
/// - 内容左上角沿**同一条弧**内嵌（参考图「铬条包内容圆角」构图）。
///
/// 【坐标系】本裁剪作用在内容盒（Expanded 子级）的**本地坐标**：
/// 本地 (0,0) = 窗口 (railWidth, 0)，故缺口弧的柱边即本地 x=0——
/// 零宽度参数，抽屉展开动画无需重裁（[shouldReclip] 恒几何不变）。
class LShapeNotchClipper extends CustomClipper<Path> {
  const LShapeNotchClipper({
    required this.armHeight,
    this.radius = kLShapeCornerRadius,
  });

  /// 标题横臂高度（内容从其下缘开始被裁出缺口弧）。
  final double armHeight;

  /// 内凹拐角圆角（与 [LShapeClipper] 同源）。
  final double radius;

  double get _r => radius.clamp(0, armHeight).toDouble();

  @override
  Path getClip(Size size) {
    final r = _r;
    return Path()
      ..moveTo(r, armHeight)
      ..lineTo(size.width, armHeight)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..lineTo(0, armHeight + r)
      // 缺口弧：柱缘切点 → 臂缘切点（与 L 形玻璃的凹弧同圆反向）。
      ..arcToPoint(
        Offset(r, armHeight),
        radius: Radius.circular(r),
        clockwise: true,
      )
      ..close();
  }

  @override
  bool shouldReclip(covariant LShapeNotchClipper oldClipper) =>
      oldClipper.armHeight != armHeight || oldClipper.radius != radius;
}

/// 连体玻璃内凹轮廓的补描边（臂下缘 + 凹弧 + 柱右内缘）：外圈亮线
/// + 内圈暗线，[GlassRimPainter] 同语言；768 起拐点走弧线、不再两根
/// 直线硬碰。
///
/// 768 A2：凹弧段加一层模糊亮弧（玻璃弯折处折光）；A3：外轮廓补
/// 渐变描边（左上亮 → 右下渐弱）。
class LShapeRimPainter extends CustomPainter {
  const LShapeRimPainter({
    required this.railWidth,
    required this.armHeight,
    this.radius = kLShapeCornerRadius,
  });

  final double railWidth;
  final double armHeight;
  final double radius;

  double get _r => radius
      .clamp(0, math.min(railWidth / 2, armHeight / 2))
      .toDouble();

  /// 内凹轮廓一条连续 Path：臂下缘 → 凹弧 → 柱右内缘。
  /// [inset] = 距边界的向玻璃内缩距离（0.5 亮线 / 1.5 暗线）。
  Path _notchRimPath(Size size, double inset) {
    final rBase = _r;
    final r = rBase + inset;
    final c = Offset(railWidth + rBase, armHeight + rBase);
    return Path()
      ..moveTo(size.width, armHeight - inset)
      ..lineTo(c.dx, armHeight - inset)
      ..arcTo(
        Rect.fromCircle(center: c, radius: r),
        -math.pi / 2,
        -math.pi / 2,
        false,
      )
      ..lineTo(railWidth - inset, size.height);
  }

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

    // 内凹轮廓：亮线 + 内缩 1px 暗线（各自一条连续 Path）。
    canvas.drawPath(_notchRimPath(size, 0.5), highlight);
    canvas.drawPath(_notchRimPath(size, 1.5), inner);

    // 768 A2：凹弧折光——弧段加一层模糊亮弧。
    final glowR = _r + 0.5;
    canvas.drawArc(
      Rect.fromCircle(
        center: Offset(railWidth + _r, armHeight + _r),
        radius: glowR,
      ),
      -math.pi / 2,
      -math.pi / 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: 0.12)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );

    // 768 A3：外轮廓渐变描边——左上亮 → 右下渐弱（叠在 GlassContainer
    // 等亮描边上，覆盖为方向性反光）。两段子路径：左/上/臂右缘 +
    // 柱底缘（内凹两段另走两色描边，不叠加）。
    final outer = Path()
      ..moveTo(0.5, size.height)
      ..lineTo(0.5, 0.5)
      ..lineTo(size.width - 0.5, 0.5)
      ..lineTo(size.width - 0.5, armHeight - 0.5)
      ..moveTo(railWidth - 0.5, size.height - 0.5)
      ..lineTo(0.5, size.height - 0.5);
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.42),
            Colors.white.withValues(alpha: 0.08),
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant LShapeRimPainter oldDelegate) =>
      oldDelegate.railWidth != railWidth ||
      oldDelegate.armHeight != armHeight ||
      oldDelegate.radius != radius;
}

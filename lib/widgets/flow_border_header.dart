import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';

/// 707：**流光边框玻璃卡头**——替代各页 `AppBar + GlassBackdrop` 通栏条。
///
/// 形态：圆角 24 极淡玻璃卡（左右留 16），内左 48 圆形徽章 + 24/w700 标题 +
/// 可选 12px 副标题，右 44 圆形操作钮（可多个）。卡边一道**克制流光**：
/// 1.5px 描边 + 8px 淡光晕，蓝(#6366F1)→紫(#A855F7)→青(#86E3D6)→蓝，
/// 6s 循环（[FlowBorderPainter]）。
///
/// - 系统「减少动画」→ 渐变定格静态（不循环），保留观感零动画；
/// - 无副标题时（TMDB 网格 / 设置）传 `subtitle: null`。
class FlowBorderHeaderCard extends ConsumerStatefulWidget {
  const FlowBorderHeaderCard({
    super.key,
    this.title,
    this.titleWidget,
    this.subtitle,
    this.icon,
    this.iconAsset,
    this.onBack,
    this.actions = const [],
  }) : assert(title != null || titleWidget != null,
            'title 或 titleWidget 必须有一个');

  /// 纯文字标题（与 [titleWidget] 二选一）。
  final String? title;

  /// 自定义标题组件（如 TMDB 平台 logo）。
  final Widget? titleWidget;
  final String? subtitle;
  final IconData? icon;

  /// 705 自绘 PNG 徽章（优先于 [icon]）。
  final String? iconAsset;

  /// 非空 = 显示徽章左侧圆形返回钮（子页用；tab 页不传）。
  final VoidCallback? onBack;

  /// 右侧圆形操作钮。
  final List<Widget> actions;

  /// 卡片圆角。
  static const double radius = 24;

  /// 流光周期。
  static const Duration glowPeriod = Duration(milliseconds: 6000);

  @override
  ConsumerState<FlowBorderHeaderCard> createState() =>
      _FlowBorderHeaderCardState();
}

class _FlowBorderHeaderCardState extends ConsumerState<FlowBorderHeaderCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: FlowBorderHeaderCard.glowPeriod,
    );
    // 707：不无限循环——`repeat()` 会让所有含卡头的页面 `pumpAndSettle`
    // 永不收敛（173 项测试超时），真机上也白耗 GPU。改为**入场跑一轮**
    // 流光后定格（静态渐变仍保留观感）。
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      // 无障碍：直接定格在终态。
      if (_controller.isAnimating) _controller.stop();
      _controller.value = 1.0;
    }
    final radius = BorderRadius.circular(FlowBorderHeaderCard.radius);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            painter: FlowBorderPainter(
              progress: reduce ? 0.0 : _controller.value,
              radius: FlowBorderHeaderCard.radius,
            ),
            child: GlassContainer(
              borderRadius: radius,
              showShadow: false,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  // 返回钮（子页）：40 圆形玻璃钮，自绘 back PNG。
                  if (widget.onBack != null) ...[
                    FlowBorderAction(
                      icon: Icons.arrow_back,
                      iconAsset: ComponentIcons.back,
                      tooltip: '返回',
                      onPressed: widget.onBack,
                    ),
                    const SizedBox(width: 4),
                  ],
                  // 徽章：48 圆形，主题色 20% 底 + 白图标。
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.20),
                    ),
                    child: Center(
                      child: widget.iconAsset != null
                          ? TintableIcon(
                              widget.iconAsset!,
                              size: 24,
                              color: Colors.white,
                              fallback: widget.icon ?? Icons.star,
                            )
                          : Icon(widget.icon ?? Icons.star,
                              size: 24, color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 14),
                  // 标题 + 可选副标题（AppBar 槽定高，FittedBox 防溢出）。
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.titleWidget != null)
                            widget.titleWidget!
                          else
                            Text(
                              widget.title ?? '',
                              maxLines: 1,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          if (widget.subtitle != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              widget.subtitle!,
                              maxLines: 1,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.62),
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  // 右侧操作钮（44 圆形玻璃）。
                  ...widget.actions,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// AppBar 槽位包装（[PreferredSizeWidget]）——各页 `appBar:` 直接用此。
class FlowBorderAppBar extends StatelessWidget implements PreferredSizeWidget {
  const FlowBorderAppBar({
    super.key,
    this.title,
    this.titleWidget,
    this.subtitle,
    this.icon,
    this.iconAsset,
    this.onBack,
    this.actions = const [],
  }) : assert(title != null || titleWidget != null,
            'title 或 titleWidget 必须有一个');

  final String? title;
  final Widget? titleWidget;
  final String? subtitle;
  final IconData? icon;
  final String? iconAsset;
  final VoidCallback? onBack;
  final List<Widget> actions;

  /// 卡头高度：内容 48 徽章 + 上下 12 内距 + 外距 8+12 = 92（含副标题余量）。
  @override
  Size get preferredSize => const Size.fromHeight(92);

  @override
  Widget build(BuildContext context) => FlowBorderHeaderCard(
        title: title,
        titleWidget: titleWidget,
        subtitle: subtitle,
        icon: icon,
        iconAsset: iconAsset,
        onBack: onBack,
        actions: actions,
      );
}

/// 右侧圆形玻璃操作钮（与卡头配套）。
class FlowBorderAction extends StatelessWidget {
  const FlowBorderAction({
    super.key,
    required this.icon,
    this.onPressed,
    this.tooltip,
    this.iconAsset,
    this.highlighted = false,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;

  /// 705 自绘 PNG 图标（优先于 [icon]）。
  final String? iconAsset;

  /// 选中/激活态（用主题色图标）。
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Tooltip(
        message: tooltip ?? '',
        child: SizedBox(
          width: 44,
          height: 44,
          child: Material(
            color: Colors.white.withValues(alpha: 0.10),
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: Center(
                child: iconAsset != null
                    ? TintableIcon(
                        iconAsset!,
                        size: 20,
                        fallback: icon,
                        color: highlighted
                            ? Theme.of(context).colorScheme.primary
                            : Colors.white,
                      )
                    : Icon(
                        icon,
                        size: 20,
                        color: highlighted
                            ? Theme.of(context).colorScheme.primary
                            : Colors.white,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 流光描边：1.5px sweep 渐变 + 8px 淡光晕，沿圆角矩形周长流动。
class FlowBorderPainter extends CustomPainter {
  const FlowBorderPainter({
    required this.progress,
    required this.radius,
  });

  /// 0→1 循环相位（reduce 时固定 0）。
  final double progress;

  final double radius;

  static const List<Color> _spectrum = [
    Color(0xFF6366F1), // 蓝
    Color(0xFFA855F7), // 紫
    Color(0xFF86E3D6), // 青
    Color(0xFF6366F1), // 回到蓝（闭环）
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    // 相位推进：旋转 sweep 渐变起点角 → 颜色沿边框周长流动。
    final phase = progress * 2 * math.pi;
    final sweep = SweepGradient(
      center: Alignment.center,
      startAngle: phase,
      endAngle: phase + 2 * math.pi,
      colors: _spectrum,
    );

    // 外光晕：宽描边低透明。
    canvas.drawRRect(
      rrect.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..color = Colors.white.withValues(alpha: 0.06)
        ..shader = sweep.createShader(rect),
    );
    // 主描边：1.5px 清晰流光。
    canvas.drawRRect(
      rrect.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = sweep.createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant FlowBorderPainter old) =>
      old.progress != progress || old.radius != radius;
}

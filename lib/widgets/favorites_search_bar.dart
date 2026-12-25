import 'dart:math' show min;

import 'package:flutter/material.dart';

import 'package:himi_syncwatch/widgets/tintable_icon.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import 'package:himi_syncwatch/core/himi_text.dart';

/// 721：收藏页顶栏**票券形**搜索条（设计稿 v17 实测 2.73px/dp 1:1）。
///
/// 形状 = 大圆角矩形 + 左右边缘垂直居中各挖一个**完整半圆缺口**（电影
/// 票撕口样式，[TicketClipper]）；填充白 10% 无描边。
/// 内容：放大镜（主题色）→ 输入框 → 竖虚线（主题色低透明）→「搜索」
/// 文字按钮（主题色）。
///
/// 行为（拍板）：点「搜索」或回车才触发 [onSearch]，空词不触发。
class FavoritesSearchBar extends StatefulWidget {
  const FavoritesSearchBar({
    super.key,
    required this.accent,
    required this.onSearch,
  });

  /// 强调色（放大镜/竖虚线/「搜索」文字，拍板全跟主题色）。
  final Color accent;

  /// 点「搜索」/回车且关键词非空时回调。
  final ValueChanged<String> onSearch;

  @override
  State<FavoritesSearchBar> createState() => _FavoritesSearchBarState();
}

class _FavoritesSearchBarState extends State<FavoritesSearchBar> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final q = _controller.text.trim();
    if (q.isEmpty) return; // 空词不跳（拍板）
    widget.onSearch(q);
  }

  @override
  Widget build(BuildContext context) {
    final hc = HimiColors.of(context);
    final light = !hc.isDark;
    return ClipPath(
      clipper: const TicketClipper(),
      child: Container(
        height: TicketClipper.height,
        padding: const EdgeInsets.only(left: 14, right: 6),
        // 799：亮色氛围底上白 10% 填充几乎看不见 → 高不透明浅白底 + 清晰
        // 描边（对齐全局搜索）；暗色保持原白 10% 无描边零回归。
        decoration: BoxDecoration(
          color: light ? const Color(0xE6FFFFFF) : hc.inputFill,
          border: light ? Border.all(color: hc.border) : null,
        ),
        child: Row(
          children: [
            TintableIcon(
              ComponentIcons.search,
              size: 22,
              color: widget.accent,
              fallback: Icons.search,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('favoritesSearchField'),
                controller: _controller,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _submit(),
                style: TextStyle(color: HimiText.primary(context), fontSize: 15),
                decoration: InputDecoration(
                  hintText: '搜索收藏的影片',
                  hintStyle: TextStyle(color: HimiText.t54(context), fontSize: 15),
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 8),
                ),
              ),
            ),
            SizedBox(
              width: 9,
              height: 22,
              child: CustomPaint(
                painter: _VerticalDashPainter(
                  color: widget.accent.withValues(alpha: 0.45),
                ),
              ),
            ),
            InkWell(
              key: const ValueKey('favoritesSearchButton'),
              customBorder: const StadiumBorder(),
              onTap: _submit,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Text(
                  '搜索',
                  style: TextStyle(
                    color: widget.accent,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 票券形裁剪（设计稿 v17 实测几何 ÷2.73）：
/// 框高 38.5（取 40）、圆角 11（取 12）、侧缺口半径 7.2（取 7.5）。
///
/// 缺口 = 左右边缘垂直居中各挖一个**完整半圆**（圆心在边缘上）。
/// 几何是纯函数，测试用 [Path.contains] 锁形（缺口处不含、中心含）。
class TicketClipper extends CustomClipper<Path> {
  const TicketClipper({
    this.cornerRadius = 12,
    this.notchRadius = 7.5,
  });

  final double cornerRadius;
  final double notchRadius;

  /// 框高（设计稿 105px ÷ 2.73 ≈ 38.5 → 40）。
  static const double height = 40;

  @override
  Path getClip(Size size) {
    final rect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(cornerRadius),
    );
    final base = Path()..addRRect(rect);
    final notches = Path()
      ..addOval(Rect.fromCircle(
        center: Offset(0, size.height / 2),
        radius: notchRadius,
      ))
      ..addOval(Rect.fromCircle(
        center: Offset(size.width, size.height / 2),
        radius: notchRadius,
      ));
    return Path.combine(PathOperation.difference, base, notches);
  }

  @override
  bool shouldReclip(TicketClipper old) =>
      old.cornerRadius != cornerRadius || old.notchRadius != notchRadius;
}

/// 竖短虚线（分隔线，主题色低透明）。
class _VerticalDashPainter extends CustomPainter {
  const _VerticalDashPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    const dash = 3.0, gap = 3.0;
    double y = 0;
    while (y < size.height) {
      canvas.drawLine(
        Offset(size.width / 2, y),
        Offset(size.width / 2, min(y + dash, size.height)),
        paint,
      );
      y += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_VerticalDashPainter old) => old.color != color;
}

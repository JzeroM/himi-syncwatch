import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// 三点省略号多行文本（698 N13）：截断时**末行行尾画三点「...」**（Flutter
/// 原生 [TextOverflow.ellipsis] 只能画「…」，自绘换三点）；**首行行尾永不
/// 出现省略号**（TextPainter 标准行为：省略号只画在最后一行）。
///
/// **末行右截断位（698 N16）**：[lastLineInset] > 0 时双 painter 分行排版——
/// 首行满宽居中；末行按「满宽 − lastLineInset」量算截断（省略号画在截断位
/// 之前），居中钳位到不进右侧避让区。
/// **首行左截断位（698 N24）**：[firstLineInset] > 0 时首行按「满宽 −
/// firstLineInset」量算、居中钳位到不进左侧避让区（如详情简介「全部」
/// 胶囊在第一行行首）。单行文本同时避让左右（胶囊同高并排时）。
///
/// 居中/行距/字重随 [style] 与 [textAlign]；语义标签取原文本（截断可见性
/// 由 maxLines 控制，读屏仍可全文朗读）。
class DotsEllipsisText extends StatelessWidget {
  const DotsEllipsisText(
    this.text, {
    super.key,
    this.style,
    this.maxLines = 2,
    this.textAlign = TextAlign.center,
    this.lastLineInset = 0,
    this.firstLineInset = 0,
    this.trailing,
    this.trailingGap = 6,
  });

  final String text;
  final TextStyle? style;
  final int maxLines;
  final TextAlign textAlign;

  /// 末行右截断位（逻辑 px）：末行可用宽 = 满宽 − lastLineInset。
  /// 0 = 不避让（旧行为，单 painter 整段排版）。
  final double lastLineInset;

  /// 首行左截断位（逻辑 px，698 N24）：首行可用宽 = 满宽 − firstLineInset，
  /// 居中钳位到不进左侧避让区。
  final double firstLineInset;

  /// 末行行尾跟随件（698 N31）：如详情简介图标胶囊——紧跟末行实际行尾
  /// + [trailingGap]（垂直居中于末行行盒），不再固定块角。调用方须传
  /// [lastLineInset] ≥ 跟随件宽 + gap（防长文溢出右缘）。
  final Widget? trailing;

  /// 跟随件与末行行尾的间距（逻辑 px，默认 6）。
  final double trailingGap;

  /// 三点省略号（守卫断言用；绘制即此字面量）。
  @visibleForTesting
  static const String dots = '...';

  /// 构造排版 painter（@visibleForTesting：省略号语义单测直查）。
  @visibleForTesting
  static TextPainter buildPainter({
    required String text,
    required double maxWidth,
    required TextStyle style,
    required int maxLines,
    required TextAlign textAlign,
    required TextDirection textDirection,
  }) {
    return TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: maxLines,
      ellipsis: dots,
      textAlign: textAlign,
      textDirection: textDirection,
    )..layout(maxWidth: maxWidth);
  }

  /// 整块绘制 x（761 修轮播简介贴左）：无避让分支的段落**行对齐基准是段落
  /// 自身块宽**（最长行宽），块宽 < 盒宽时按 (0,0) 贴左绘制 = 整块贴左——
  /// 首页轮播简介（单行短简介）就是这个形态。按 [textAlign] 在满宽内给
  /// 整块补偏移：center → (满宽−块宽)/2（块内各行以块中心对齐，平移后逐
  /// 行居中）；right → 贴右；left/块已满宽 → 0。
  @visibleForTesting
  static double blockOffsetX({
    required double maxWidth,
    required double blockWidth,
    required TextAlign textAlign,
  }) {
    if (blockWidth >= maxWidth) return 0;
    return switch (textAlign) {
      TextAlign.center || TextAlign.justify => (maxWidth - blockWidth) / 2,
      TextAlign.right || TextAlign.end => maxWidth - blockWidth,
      _ => 0.0,
    };
  }

  /// 首行断点切分（698 N16，@visibleForTesting）：返回 (首行文本, 余下文本)。
  ///
  /// 断点取满宽排版下第一行行尾；余下文本去前导空白（换行处的空格）。
  @visibleForTesting
  static (String, String) splitAfterFirstLine({
    required String text,
    required double maxWidth,
    required TextStyle style,
    required TextDirection textDirection,
  }) {
    final painter = buildPainter(
      text: text,
      maxWidth: maxWidth,
      style: style,
      maxLines: 1,
      textAlign: TextAlign.left,
      textDirection: textDirection,
    );
    final pos = painter.getPositionForOffset(
      Offset(maxWidth, painter.height / 2),
    );
    final cut = pos.offset.clamp(0, text.length);
    final rest = text.substring(cut).replaceFirst(RegExp(r'^\s+'), '');
    return (text.substring(0, cut), rest);
  }

  /// 末行绘制 x（698 N16 / 712 修对齐）：按 [textAlign] 在满宽内定位，
  /// 并钳位不进右侧避让区（宽 − lastLineInset 以右）。
  ///
  /// 712：此前恒居中（`((maxWidth - lineWidth) / 2)`），不看 textAlign——
  /// 桌面详情页简介传 TextAlign.start 时首行左对齐、末行却居中（真机
  /// 截图 221：第二行左边界 x=320 vs 首行 x=41）。现与 [firstLineX] 同款
  /// 按对齐语义取 x，超宽行从 0 起画。
  @visibleForTesting
  static double lastLineX({
    required double maxWidth,
    required double lineWidth,
    required double lastLineInset,
    TextAlign textAlign = TextAlign.center,
  }) {
    final maxX =
        (maxWidth - lastLineInset - lineWidth).clamp(0.0, double.infinity);
    final x = switch (textAlign) {
      TextAlign.center || TextAlign.justify => (maxWidth - lineWidth) / 2,
      TextAlign.right || TextAlign.end => maxWidth - lineWidth,
      _ => 0.0,
    };
    return x.clamp(0.0, maxX);
  }

  /// 首行绘制 x（按 [textAlign] 在满宽内定位；698 N24 钳位不进左侧
  /// 避让区 firstLineInset）。
  @visibleForTesting
  static double firstLineX({
    required double maxWidth,
    required double lineWidth,
    required TextAlign textAlign,
    double firstLineInset = 0,
  }) {
    final x = switch (textAlign) {
      TextAlign.center || TextAlign.justify => (maxWidth - lineWidth) / 2,
      TextAlign.right || TextAlign.end => maxWidth - lineWidth,
      _ => 0.0,
    };
    final minX = firstLineInset.clamp(0.0, double.infinity);
    return x.clamp(
      minX,
      (maxWidth - lineWidth).clamp(minX, double.infinity),
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolvedStyle =
        DefaultTextStyle.of(context).style.merge(style ?? const TextStyle());
    final direction = Directionality.of(context);
    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;

      // 旧行为（无避让）：单 painter 整段排版 + 整块对齐偏移（761）。
      if (lastLineInset <= 0 && firstLineInset <= 0) {
        final painter = buildPainter(
          text: text,
          maxWidth: w,
          style: resolvedStyle,
          maxLines: maxLines,
          textAlign: textAlign,
          textDirection: direction,
        );
        return _wrap(
          painter: painter,
          size: Size(w, painter.height),
          offsetX: blockOffsetX(
            maxWidth: w,
            blockWidth: painter.width,
            textAlign: textAlign,
          ),
        );
      }

      // 单行文本：同时避让左右（胶囊同高并排）。
      final (first, rest) = splitAfterFirstLine(
        text: text,
        maxWidth: w - firstLineInset,
        style: resolvedStyle,
        textDirection: direction,
      );
      if (rest.isEmpty || maxLines <= 1) {
        final painter = buildPainter(
          text: text,
          maxWidth: w - lastLineInset - firstLineInset,
          style: resolvedStyle,
          maxLines: 1,
          textAlign: TextAlign.left,
          textDirection: direction,
        );
        return _wrap(
          painter: painter,
          size: Size(w, painter.height),
          offsetX: firstLineX(
            maxWidth: w,
            lineWidth: painter.width,
            // 712：跟随调用方对齐（原硬编码 center——桌面短简介单行会居中）。
            textAlign: textAlign,
            firstLineInset: firstLineInset,
          ).clamp(
            firstLineInset.clamp(0.0, double.infinity),
            (w - lastLineInset - painter.width)
                .clamp(firstLineInset.clamp(0.0, double.infinity),
                    double.infinity),
          ),
        );
      }

      // 双 painter 分行：首行左避让（N24）；末行截断位避让 + 居中钳位。
      final painterA = buildPainter(
        text: first,
        maxWidth: w - firstLineInset,
        style: resolvedStyle,
        maxLines: 1,
        textAlign: TextAlign.left,
        textDirection: direction,
      );
      final painterB = buildPainter(
        text: rest,
        maxWidth: w - lastLineInset,
        style: resolvedStyle,
        maxLines: maxLines - 1,
        textAlign: TextAlign.left,
        textDirection: direction,
      );
      return _wrap(
        painter: painterA,
        painterB: painterB,
        size: Size(w, painterA.height + painterB.height),
        offsetX: firstLineX(
          maxWidth: w,
          lineWidth: painterA.width,
          textAlign: textAlign,
          firstLineInset: firstLineInset,
        ),
        offsetX2: lastLineX(
          maxWidth: w,
          lineWidth: painterB.width,
          lastLineInset: lastLineInset,
          textAlign: textAlign,
        ),
        offsetY2: painterA.height,
      );
    });
  }

  Widget _wrap({
    required TextPainter painter,
    TextPainter? painterB,
    required Size size,
    double offsetX = 0,
    double offsetX2 = 0,
    double offsetY2 = 0,
  }) {
    final textPaint = Semantics(
      label: text,
      child: CustomPaint(
        size: size,
        painter: _DotsTextPainter(painter, painterB, offsetX, offsetX2, offsetY2),
      ),
    );
    final trail = trailing;
    if (trail == null) return textPaint;
    // 698 N31：跟随件贴末行实际行尾 + trailingGap，垂直居中于末行行盒
    //（文字到哪跟到哪；右缘由 lastLineInset 避让区兜底不溢出）。
    final lastPainter = painterB ?? painter;
    final lineEndX = (painterB != null ? offsetX2 : offsetX) + lastPainter.width;
    final lineTop = painterB != null ? offsetY2 : 0.0;
    return SizedBox(
      width: size.width,
      height: size.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: 0, top: 0, child: textPaint),
          Positioned(
            left: lineEndX + trailingGap,
            top: lineTop,
            height: lastPainter.height,
            child: Align(
              alignment: Alignment.centerLeft,
              child: trail,
            ),
          ),
        ],
      ),
    );
  }
}

class _DotsTextPainter extends CustomPainter {
  const _DotsTextPainter(
    this._painter,
    this._painterB,
    this._offsetX,
    this._offsetX2,
    this._offsetY2,
  );

  final TextPainter _painter;
  final TextPainter? _painterB;
  final double _offsetX;
  final double _offsetX2;
  final double _offsetY2;

  @override
  void paint(Canvas canvas, Size size) {
    _painter.paint(canvas, Offset(_offsetX, 0));
    _painterB?.paint(canvas, Offset(_offsetX2, _offsetY2));
  }

  @override
  bool shouldRepaint(_DotsTextPainter oldDelegate) =>
      oldDelegate._painter != _painter ||
      oldDelegate._painterB != _painterB ||
      oldDelegate._offsetX != _offsetX ||
      oldDelegate._offsetX2 != _offsetX2 ||
      oldDelegate._offsetY2 != _offsetY2;
}

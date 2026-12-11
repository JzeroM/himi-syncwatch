/// 媒体库封面工作室 · Canvas 渲染器。
///
/// 同一 [buildPicture] 既出实时预览（缩放绘制）也出成品图（1920×1080
/// PNG 导出），保证所见即所得。纯 `dart:ui` + `package:flutter/painting`，
/// 不依赖任何新增包。
library;

import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'cover_template.dart';
import 'fabric_template.dart';

/// 画布固定尺寸（16:9）。
const double kCoverCanvasWidth = 1920;
const double kCoverCanvasHeight = 1080;

class CoverRenderer {
  const CoverRenderer._();

  /// 构建封面画面（1920×1080 画布坐标）。
  ///
  /// [images] 按 [CoverSlot.imageIndex] 绑定（越界循环回绕）；
  /// [followTheme] 时背景 mesh 色改用 [accentColor] 派生；
  /// [backgroundSeed] 选择随机配色（「换一批」联动）。
  static ui.Picture buildPicture({
    required CoverTemplate template,
    required List<ui.Image?> images,
    required String primaryTitle,
    required String secondaryTitle,
    int backgroundSeed = 0,
    Color? accentColor,
  }) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      const Rect.fromLTWH(0, 0, kCoverCanvasWidth, kCoverCanvasHeight),
    );

    final palette = accentColor != null
        ? CoverTemplate.paletteFromAccent(accentColor)
        : template.paletteFor(backgroundSeed);
    _drawBackground(canvas, palette);

    for (final slot in template.slots) {
      if (images.isEmpty) continue;
      final image = images[slot.imageIndex % images.length];
      if (image == null) continue; // 渐进加载：未就绪图位留背景
      _drawSlot(canvas, slot, image);
    }

    if (template.scrimColor != null) {
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, kCoverCanvasWidth, kCoverCanvasHeight),
        Paint()..color = template.scrimColor!,
      );
    }

    _drawTitle(canvas, template.title, primaryTitle, secondaryTitle);
    return recorder.endRecording();
  }

  /// 导出成品 PNG bytes（1920×1080）。
  static Future<Uint8List> exportPng({
    required CoverTemplate template,
    required List<ui.Image?> images,
    required String primaryTitle,
    required String secondaryTitle,
    int backgroundSeed = 0,
    Color? accentColor,
  }) async {
    final picture = buildPicture(
      template: template,
      images: images,
      primaryTitle: primaryTitle,
      secondaryTitle: secondaryTitle,
      backgroundSeed: backgroundSeed,
      accentColor: accentColor,
    );
    final image = await picture.toImage(
      kCoverCanvasWidth.toInt(),
      kCoverCanvasHeight.toInt(),
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    return data!.buffer.asUint8List();
  }

  /// 社区模板（Fabric 通用指令）渲染入口：1920×1080 画布。
  ///
  /// [sourceWidth]/[sourceHeight] 非 1920×1080 时等比缩放到画布。
  static ui.Picture buildPictureFromDrawables({
    required List<CoverDrawable> drawables,
    required List<ui.Image?> images,
    CoverPalette? background,
    double sourceWidth = kCoverCanvasWidth,
    double sourceHeight = kCoverCanvasHeight,
  }) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      const Rect.fromLTWH(0, 0, kCoverCanvasWidth, kCoverCanvasHeight),
    );
    if (sourceWidth != kCoverCanvasWidth ||
        sourceHeight != kCoverCanvasHeight) {
      canvas.scale(
        kCoverCanvasWidth / sourceWidth,
        kCoverCanvasHeight / sourceHeight,
      );
    }
    if (background != null) _drawBackground(canvas, background);
    for (final d in drawables) {
      drawCoverDrawable(canvas, d, images);
    }
    return recorder.endRecording();
  }

  /// 社区模板成品导出（1920×1080 PNG）。
  static Future<Uint8List> exportPngFromDrawables({
    required List<CoverDrawable> drawables,
    required List<ui.Image?> images,
    CoverPalette? background,
    double sourceWidth = kCoverCanvasWidth,
    double sourceHeight = kCoverCanvasHeight,
  }) async {
    final picture = buildPictureFromDrawables(
      drawables: drawables,
      images: images,
      background: background,
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight,
    );
    final image = await picture.toImage(
      kCoverCanvasWidth.toInt(),
      kCoverCanvasHeight.toInt(),
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    return data!.buffer.asUint8List();
  }

  /// 柔雾渐变背景：底色 + 多枚椭圆径向渐变（cinema-mesh 语义）。
  static void _drawBackground(Canvas canvas, CoverPalette palette) {
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, kCoverCanvasWidth, kCoverCanvasHeight),
      Paint()..color = palette.base,
    );
    // 两枚大椭圆 + 一枚小椭圆，径向渐变软边（无需高斯模糊）。
    final ellipses = <({Rect rect, Color color})>[
      (
        rect: const Rect.fromLTWH(-260, -320, 1250, 900),
        color: palette.mesh.isNotEmpty
            ? palette.mesh.first
            : const Color(0x5569336D),
      ),
      (
        rect: const Rect.fromLTWH(980, 520, 1450, 900),
        color: palette.mesh.length > 1
            ? palette.mesh[1]
            : (palette.mesh.isNotEmpty
                ? palette.mesh.first
                : const Color(0x443E7CB8)),
      ),
      (
        rect: const Rect.fromLTWH(620, -180, 760, 560),
        color: palette.mesh.isNotEmpty
            ? palette.mesh.first.withValues(alpha: 0.4)
            : const Color(0x3369336D),
      ),
    ];
    for (final e in ellipses) {
      final rect = e.rect;
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          rect.center,
          rect.width / 2,
          [e.color, e.color.withValues(alpha: 0)],
          const [0.0, 1.0],
        );
      canvas.save();
      canvas.translate(rect.center.dx, rect.center.dy);
      canvas.scale(1, rect.height / rect.width);
      canvas.translate(-rect.center.dx, -rect.center.dy);
      canvas.drawRect(
        Rect.fromCircle(center: rect.center, radius: rect.width / 2),
        paint,
      );
      canvas.restore();
    }
  }

  /// 单图位：旋转 + 投影 + 裁切（圆角矩形或斜切多边形）+ cover 裁切绘图。
  static void _drawSlot(Canvas canvas, CoverSlot slot, ui.Image image) {
    final w = slot.width;
    final h = slot.height;
    canvas.save();
    // 绕图位中心旋转。
    canvas.translate(slot.x + w / 2, slot.y + h / 2);
    canvas.rotate(slot.rotationDeg * pi / 180);
    canvas.translate(-w / 2, -h / 2);

    final rect = Rect.fromLTWH(0, 0, w, h);
    final path = _slotPath(slot, rect);

    // 投影（偏移 + 模糊的同形填充）。
    final shadow = slot.shadow;
    if (shadow != null) {
      final shadowPaint = Paint()
        ..color = shadow.color
        ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, shadow.blur);
      canvas.save();
      canvas.translate(0, shadow.dy);
      canvas.drawPath(path, shadowPaint);
      canvas.restore();
    }

    canvas.save();
    canvas.clipPath(path);

    // 柔化图层（柔雾背景拼贴）：saveLayer 带模糊再画。
    if (slot.blurSigma > 0) {
      canvas.saveLayer(
        rect.inflate(slot.blurSigma * 2),
        Paint()
          ..maskFilter = ui.MaskFilter.blur(
            ui.BlurStyle.normal,
            slot.blurSigma,
          ),
      );
    }

    paintImage(
      canvas: canvas,
      rect: rect,
      image: image,
      fit: BoxFit.cover,
      opacity: slot.opacity,
      filterQuality: FilterQuality.medium,
    );

    if (slot.blurSigma > 0) {
      canvas.restore(); // 关闭模糊图层
    }
    canvas.restore(); // 关闭裁切
    canvas.restore(); // 关闭旋转
  }

  static Path _slotPath(CoverSlot slot, Rect rect) {
    final poly = slot.clipPolygon;
    if (poly != null && poly.length >= 3) {
      final path = Path()..moveTo(poly.first.dx - slot.x, poly.first.dy - slot.y);
      for (final p in poly.skip(1)) {
        path.lineTo(p.dx - slot.x, p.dy - slot.y);
      }
      path.close();
      return path;
    }
    return Path()
      ..addRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(slot.radius)),
      );
  }

  /// 主/副标题（MiSans；带投影；[CoverTitleSpec.centered] 时居中对齐）。
  static void _drawTitle(
    Canvas canvas,
    CoverTitleSpec spec,
    String primaryTitle,
    String secondaryTitle,
  ) {
    void paintText(
      String text,
      double x,
      double y,
      double size,
      Color color,
    ) {
      if (text.isEmpty) return;
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'MiSans',
            fontSize: size,
            fontWeight: FontWeight.w800,
            color: color,
            letterSpacing: 1.2,
            shadows: const [
              Shadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 4)),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: spec.centered ? TextAlign.center : TextAlign.left,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: spec.centered ? 1600 : 860);
      final dx = spec.centered ? x - painter.width / 2 : x;
      painter.paint(canvas, Offset(dx, y));
    }

    paintText(primaryTitle, spec.primaryX, spec.primaryY, spec.primarySize,
        spec.primaryColor);
    paintText(secondaryTitle, spec.secondaryX, spec.secondaryY,
        spec.secondarySize, spec.secondaryColor);
  }
}

/// 预览画布：把 1920×1080 的 [ui.Picture] 等比缩放绘制到盒内。
class CoverPreviewCanvas extends StatelessWidget {
  const CoverPreviewCanvas({super.key, required this.picture});

  final ui.Picture picture;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: CustomPaint(painter: _CoverPicturePainter(picture)),
    );
  }
}

class _CoverPicturePainter extends CustomPainter {
  _CoverPicturePainter(this.picture);

  final ui.Picture picture;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / kCoverCanvasWidth;
    canvas.save();
    canvas.scale(scale);
    canvas.drawPicture(picture);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CoverPicturePainter oldDelegate) =>
      oldDelegate.picture != picture;
}

/// 758 P9：单行标题自适应缩字——**不换行**（铁律）。
///
/// 按 [baseStyle] 单行测量真实宽度：≤ [maxWidth] 原字号返回；超宽则按
/// 比例缩字号（下限 [baseStyle.fontSize]×50%，再超以渲染层 ellipsis
/// 兜底）。纯函数可单测。
double fitFontSize({
  required String text,
  required TextStyle baseStyle,
  required double maxWidth,
}) {
  final base = baseStyle.fontSize ?? 40;
  if (text.isEmpty || maxWidth.isInfinite) return base;
  TextPainter measure(double fs) => TextPainter(
        text: TextSpan(text: text, style: baseStyle.copyWith(fontSize: fs)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: double.infinity);
  final w = measure(base).width;
  if (w <= maxWidth) return base;
  return (base * maxWidth / w).clamp(base * 0.5, base);
}

/// 单指令绘制（绕中心旋转；投影 / 裁切 / 透明度 / 翻转）。社区模板与
/// 通用指令共用的图元执行器。
void drawCoverDrawable(
  Canvas canvas,
  CoverDrawable d,
  List<ui.Image?> images,
) {
  if (d.opacity <= 0) return;
  canvas.save();
  canvas.translate(d.left + d.width / 2, d.top + d.height / 2);
  if (d.rotationDeg != 0) canvas.rotate(d.rotationDeg * pi / 180);
  if (d is CoverImageDrawable && d.flipX) canvas.scale(-1, 1);
  canvas.translate(-d.width / 2, -d.height / 2);

  final rect = Rect.fromLTWH(0, 0, d.width, d.height);
  final path = drawablePath(d, rect);

  final shadow = d.shadow;
  if (shadow != null && d is! CoverTextDrawable) {
    final sp = Paint()
      ..color = shadow.color
      ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, shadow.blur);
    canvas.save();
    canvas.translate(shadow.dx, shadow.dy);
    canvas.drawPath(path, sp);
    canvas.restore();
  }

  if (d is CoverImageDrawable) {
    final img = images.isEmpty ? null : images[d.imageIndex % images.length];
    if (img == null) {
      canvas.restore();
      return;
    }
    canvas.save();
    canvas.clipPath(path);
    if (d.blurSigma > 0) {
      canvas.saveLayer(
        rect.inflate(d.blurSigma * 2),
        Paint()
          ..maskFilter =
              ui.MaskFilter.blur(ui.BlurStyle.normal, d.blurSigma),
      );
    }
    paintImage(
      canvas: canvas,
      rect: rect,
      image: img,
      fit: BoxFit.cover,
      opacity: d.opacity,
      filterQuality: FilterQuality.medium,
    );
    if (d.blurSigma > 0) canvas.restore();
    canvas.restore();
  } else if (d is CoverTextDrawable) {
    if (d.text.isEmpty) {
      canvas.restore();
      return;
    }
    final align = switch (d.align) {
      'center' => TextAlign.center,
      'right' => TextAlign.right,
      _ => TextAlign.left,
    };
    // 758 P9：标题**不得换行**（铁律）——单行 maxLines:1 + 超宽等比缩字
    // （[fitFontSize]，下限原字号 50%）+ 图元 rect clip 兜底：
    // 无论多长的标题都不换行下坠、不压到副标题。
    final baseStyle = TextStyle(
      fontFamily: 'MiSans',
      fontSize: d.fontSize,
      fontWeight: d.bold ? FontWeight.w800 : FontWeight.w400,
      letterSpacing: d.charSpacing / 1000 * d.fontSize,
    );
    final fitted = fitFontSize(
      text: d.text,
      baseStyle: baseStyle,
      maxWidth: d.width <= 0 ? double.infinity : d.width,
    );
    final painter = TextPainter(
      text: TextSpan(
        text: d.text,
        style: baseStyle.copyWith(
          fontSize: fitted,
          letterSpacing: d.charSpacing / 1000 * fitted,
          color: d.color.withValues(alpha: d.color.a * d.opacity),
          shadows: shadow == null
              ? null
              : [
                  Shadow(
                    color: shadow.color,
                    blurRadius: shadow.blur,
                    offset: Offset(shadow.dx, shadow.dy),
                  ),
                ],
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: d.width <= 0 ? double.infinity : d.width);
    canvas.save();
    if (d.width > 0) canvas.clipRect(rect); // 文字永不画出图元区（防压行）
    painter.paint(canvas, Offset.zero);
    canvas.restore();
  } else if (d is CoverShapeDrawable) {
    final paint = Paint()
      ..color = d.color.withValues(alpha: d.color.a * d.opacity);
    canvas.drawPath(path, paint);
    final stroke = d.stroke;
    if (stroke != null && d.strokeWidth > 0) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = d.strokeWidth
          ..color = stroke.withValues(alpha: stroke.a * d.opacity),
      );
    }
  }
  canvas.restore();
}

/// 指令裁切/外形路径（对象本地坐标）。
Path drawablePath(CoverDrawable d, Rect rect) {
  if (d is CoverImageDrawable) {
    final poly = d.clipPolygon;
    if (poly != null && poly.length >= 3) {
      final p = Path()..moveTo(poly.first.dx, poly.first.dy);
      for (final o in poly.skip(1)) {
        p.lineTo(o.dx, o.dy);
      }
      p.close();
      return p;
    }
    if (d.clipEllipse) return Path()..addOval(rect);
    return Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(d.radius)));
  }
  if (d is CoverShapeDrawable) {
    switch (d.kind) {
      case 'ellipse':
        return Path()..addOval(rect);
      case 'polygon':
        final pts = d.points;
        if (pts != null && pts.length >= 3) {
          final p = Path()..moveTo(pts.first.dx, pts.first.dy);
          for (final o in pts.skip(1)) {
            p.lineTo(o.dx, o.dy);
          }
          p.close();
          return p;
        }
        return Path()..addRect(rect);
      default:
        return Path()
          ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(d.radius)));
    }
  }
  return Path()..addRect(rect);
}

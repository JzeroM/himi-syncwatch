/// 媒体库封面工作室 · Canvas 渲染器。
///
/// 同一 [buildPicture] 既出实时预览（缩放绘制）也出成品图（1920×1080
/// PNG 导出），保证所见即所得。纯 `dart:ui` + `package:flutter/painting`，
/// 不依赖任何新增包。
///
/// 759 P11 渲染保真（语义对照官方 renderer.service.ts / shapeRenderer /
/// templateBackground / posterBackground 钉死）：
/// - 背景三优先级：posterBackground（铺底+模糊+压暗）> random mesh（三算法
///   照官方参数）> saved background（纯色/渐变）；
/// - 图元填充支持线性/径向渐变（折页折痕的真身）；
/// - clipPath 相对语义（对象中心 + clip.left/top）与 absolutePositioned
///   世界裁切（clipLayerToCanvas 同）；
/// - 文字 `\n` 分行（不自动换行）、fitText 超宽缩字、wrapText 空格折行、
///   lineHeight 行距、charSpacing 字距。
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
  /// [background] 背景层（759 P11）；[backdropImages] backdrop 素材池
  /// （posterBackground / artworkSource=backdrop 用；缺省回退 [images]）。
  static ui.Picture buildPictureFromDrawables({
    required List<CoverDrawable> drawables,
    required List<ui.Image?> images,
    List<CoverBackgroundLayer>? background,
    List<ui.Image?>? backdropImages,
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
    if (background != null) {
      for (final layer in background) {
        drawBackgroundLayer(
          canvas,
          layer,
          sourceWidth,
          sourceHeight,
          images: images,
          backdropImages: backdropImages,
        );
      }
    }
    for (final d in drawables) {
      drawCoverDrawable(canvas, d, images, backdropImages: backdropImages);
    }
    return recorder.endRecording();
  }

  /// 社区模板成品导出（1920×1080 PNG）。
  static Future<Uint8List> exportPngFromDrawables({
    required List<CoverDrawable> drawables,
    required List<ui.Image?> images,
    List<CoverBackgroundLayer>? background,
    List<ui.Image?>? backdropImages,
    double sourceWidth = kCoverCanvasWidth,
    double sourceHeight = kCoverCanvasHeight,
  }) async {
    final picture = buildPictureFromDrawables(
      drawables: drawables,
      images: images,
      background: background,
      backdropImages: backdropImages,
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
  /// （旧内置模板路径；Fabric 路径走 [drawBackgroundLayer]。）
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

/// 单行/多行标题自适应缩字——**不换行**（铁律；显式 `\n` 允许多行）。
///
/// 按 [baseStyle] 逐行测量最宽行：≤ [maxWidth] 原字号返回；超宽则按比例
/// 缩字号（下限 [baseStyle.fontSize]×[floorRatio]，默认 50%，再超以渲染
/// 层 ellipsis 兜底）。纯函数可单测。
double fitFontSize({
  required String text,
  required TextStyle baseStyle,
  required double maxWidth,
  double floorRatio = 0.5,
}) {
  final base = baseStyle.fontSize ?? 40;
  if (text.isEmpty || maxWidth.isInfinite) return base;
  TextPainter measure(String line, double fs) => TextPainter(
        text: TextSpan(text: line, style: baseStyle.copyWith(fontSize: fs)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: double.infinity);
  var w = 0.0;
  for (final line in text.split('\n')) {
    w = max(w, measure(line, base).width);
  }
  if (w <= maxWidth) return base;
  final floor = floorRatio <= 0 ? 1.0 : base * floorRatio;
  return (base * maxWidth / w).clamp(floor, base);
}

/// wrapText：按空格逐词折行（官方 renderText 语义；中文无空格 ≈ 不折）。
List<String> wrapTextLines(String text, double boxWidth, double fontSize,
    {double letterSpacing = 0}) {
  TextPainter measure(String s) => TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(fontSize: fontSize, letterSpacing: letterSpacing),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: double.infinity);
  final out = <String>[];
  for (final line in text.split('\n')) {
    final words = line.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) {
      out.add('');
      continue;
    }
    var current = words.first;
    for (final word in words.skip(1)) {
      final candidate = '$current $word';
      if (measure(candidate).width > boxWidth) {
        out.add(current);
        current = word;
      } else {
        current = candidate;
      }
    }
    out.add(current);
  }
  return out;
}

/// 背景层执行（画布最底层；w/h = 源画布尺寸）。
void drawBackgroundLayer(
  Canvas canvas,
  CoverBackgroundLayer layer,
  double w,
  double h, {
  List<ui.Image?> images = const [],
  List<ui.Image?>? backdropImages,
}) {
  switch (layer) {
    case CoverBackgroundPaint(:final fill):
      paintFill(
          canvas,
          fill,
          Path()..addRect(Rect.fromLTWH(0, 0, w, h)),
          Rect.fromLTWH(0, 0, w, h));
    case CoverBackgroundMesh(:final style, :final seed, :final accent):
      for (final l in buildMeshBackground(
        style: style,
        seed: seed,
        width: w,
        height: h,
        accent: accent,
      )) {
        drawBackgroundLayer(canvas, l, w, h,
            images: images, backdropImages: backdropImages);
      }
    case CoverBackgroundMeshPaint(:final base, :final glow):
      // 官方 cinema-mesh SVG：底色 + 两枚高斯光晕椭圆（opacity .32，
      // stdDeviation = w/12）。
      canvas.drawRect(
        Rect.fromLTWH(0, 0, w, h),
        Paint()..color = base,
      );
      final sigma = w / 12;
      final glowPaint = Paint()
        ..color = glow.withValues(alpha: 0.32)
        ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, sigma);
      canvas.drawOval(
        Rect.fromLTWH(
            0.13 * w - 0.22 * w, 0.07 * h - 0.35 * h, 0.44 * w, 0.70 * h),
        glowPaint,
      );
      canvas.drawOval(
        Rect.fromLTWH(
            0.73 * w - 0.36 * w, 0.76 * h - 0.34 * h, 0.72 * w, 0.68 * h),
        glowPaint,
      );
    case CoverBackgroundPoster(
        :final blur,
        :final dim,
        :final backdrop,
        :final imageIndex
      ):
      final pool = backdrop ? (backdropImages ?? images) : images;
      final img =
          pool.isEmpty ? null : pool[imageIndex % pool.length] ?? (pool.isNotEmpty ? pool.first : null);
      if (img == null) return;
      // 官方 posterBackground：放大 3×blur 边距后再模糊（防边缘发黑），
      // 截中 + 压暗。
      final sigma = blur.clamp(0, 150) * w / 1920;
      final pad = (sigma * 3).ceilToDouble();
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, w, h));
      canvas.saveLayer(
        Rect.fromLTWH(-pad, -pad, w + pad * 2, h + pad * 2),
        Paint()
          ..maskFilter = ui.MaskFilter.blur(
            ui.BlurStyle.normal,
            max(0.3, sigma),
          ),
      );
      paintImage(
        canvas: canvas,
        rect: Rect.fromLTWH(-pad, -pad, w + pad * 2, h + pad * 2),
        image: img,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
      canvas.restore();
      if (dim > 0) {
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w, h),
          Paint()..color = Color.fromARGB((dim.clamp(0, 0.8) * 255).round(), 0, 0, 0),
        );
      }
      canvas.restore();
  }
}

/// 填充绘制（纯色/线性/径向渐变；[path] = 形状路径、[rect] = 对象本地
/// 0..w / 0..h bbox——渐变坐标基准）。
///
/// 762 形状回归修复：填充必须**沿形状路径**画（此前 drawRect 把多边形/
/// 椭圆的填充画成整个矩形 =「图形形状不对」真凶）。渐变坐标语义见
/// [CoverFill.mapX]（官方 paint() 的对象本地居中坐标）。
void paintFill(Canvas canvas, CoverFill fill, Path path, Rect rect,
    {double opacity = 1}) {
  // 763：填充叠对象 opacity（此前只有描边叠——透明形状填充过深）。
  Color mul(Color c) => c.withValues(alpha: c.a * opacity.clamp(0.0, 1.0));
  if (fill.isSolid) {
    canvas.drawPath(path, Paint()..color = mul(fill.color));
    return;
  }
  final w = rect.width;
  final h = rect.height;
  final List<Color> colors = [for (final s in fill.stops) mul(s.color)];
  final List<double> stops = [for (final s in fill.stops) s.offset];
  final ui.Shader shader;
  if (!fill.isRadial) {
    shader = ui.Gradient.linear(
      Offset(rect.left + fill.mapX(fill.x1, w), rect.top + fill.mapY(fill.y1, h)),
      Offset(rect.left + fill.mapX(fill.x2, w), rect.top + fill.mapY(fill.y2, h)),
      colors,
      stops,
    );
  } else {
    // 径向：percentage → 椭圆（rx = r2*w，ry = r2*h，官方 SVG
    // objectBoundingBox 语义）；pixels → 圆（r2 缺省 w/2，官方
    // shapeRenderer createRadialGradient 同）。
    final cx = rect.left + fill.mapX(fill.x2, w);
    final cy = rect.top + fill.mapY(fill.y2, h);
    final r = fill.percentage
        ? max(fill.r2, 0.0001) * w
        : (fill.r2 > 0 ? fill.r2 : w / 2);
    final ry = fill.percentage ? max(fill.r2, 0.0001) * h : r;
    canvas.save();
    if (fill.percentage && (ry - r).abs() > 0.01) {
      canvas.translate(cx, cy);
      canvas.scale(1, ry / r);
      canvas.translate(-cx, -cy);
    }
    shader = ui.Gradient.radial(Offset(cx, cy), r, colors, stops);
    canvas.drawPath(path, Paint()..shader = shader);
    canvas.restore();
    return;
  }
  canvas.drawPath(path, Paint()..shader = shader);
}

/// 虚线路径绘制（762）：Fabric strokeDashArray [dash,gap,dash,gap…] 交替，
/// PathMetrics 沿路径切段。闭合路径 dash 相位从起点起算（Fabric 同）。
void _drawDashedPath(
  Canvas canvas,
  Path path,
  List<double> dashes,
  Paint paint,
) {
  for (final m in path.computeMetrics()) {
    var draw = true;
    var start = 0.0;
    var i = 0;
    while (start < m.length) {
      final len = dashes[i % dashes.length];
      final end = min(start + len, m.length);
      if (draw) canvas.drawPath(m.extractPath(start, end), paint);
      draw = !draw;
      start = end;
      i++;
    }
  }
}

/// 单指令绘制（绕 bbox 中心旋转；投影 / 裁切 / 透明度 / 翻转）。社区模板与
/// 通用指令共用的图元执行器。[backdropImages]：artworkSource=backdrop 池。
void drawCoverDrawable(
  Canvas canvas,
  CoverDrawable d,
  List<ui.Image?> images, {
  List<ui.Image?>? backdropImages,
}) {
  if (d.opacity <= 0) return;
  canvas.save();
  // absolutePositioned clipPath：世界坐标裁切（整个图层含投影，clipLayerTo
  // Canvas 同语义）。
  final absRect = switch (d) {
    CoverImageDrawable(:final absoluteClipRect) => absoluteClipRect,
    CoverShapeDrawable(:final absoluteClipRect) => absoluteClipRect,
    _ => null,
  };
  final absPoly = switch (d) {
    CoverImageDrawable(:final absoluteClipPolygon) => absoluteClipPolygon,
    CoverShapeDrawable(:final absoluteClipPolygon) => absoluteClipPolygon,
    _ => null,
  };
  if (absRect != null) {
    canvas.clipRect(absRect.intersect(
        const Rect.fromLTWH(0, 0, kCoverCanvasWidth, kCoverCanvasHeight)));
  }
  if (absPoly != null && absPoly.length >= 3) {
    final p = Path()..moveTo(absPoly.first.dx, absPoly.first.dy);
    for (final o in absPoly.skip(1)) {
      p.lineTo(o.dx, o.dy);
    }
    p.close();
    canvas.clipPath(p);
  }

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
    final pool = d.source == 'backdrop' ? (backdropImages ?? images) : images;
    final img = pool.isEmpty ? null : pool[d.imageIndex % pool.length];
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
    // 759 P11 文字语义（官方 renderText + 758 P9 铁律）：
    // - 显式 `\n` 分行（不自动换行）；wrapText 按空格折行；
    // - fitText / 标题位：超宽等比缩字（标题下限 50%）；
    // - lineHeight 行距（官方默认 1.16）；charSpacing 字距（1/1000 em）。
    final letterSpacing = d.charSpacing / 1000 * d.fontSize;
    var lines = d.text.split('\n');
    if (d.wrapText && d.width > 0) {
      lines = wrapTextLines(d.text, d.width, d.fontSize,
          letterSpacing: letterSpacing);
    }
    final text = lines.join('\n');
    final baseStyle = TextStyle(
      fontFamily: 'MiSans',
      fontSize: d.fontSize,
      fontWeight: _weightOf(d),
      // 762：斜体透传（官方 ctx font 带 italic；MiSans 无真斜体 → 引擎
      // 合成斜置）。
      fontStyle: d.italic ? FontStyle.italic : FontStyle.normal,
      letterSpacing: letterSpacing,
      height: d.lineHeight,
    );
    final isTitle = d.textVar != null;
    double fitted = d.fontSize;
    if ((d.fitText || isTitle) && d.width > 0) {
      fitted = fitFontSize(
        text: text,
        baseStyle: baseStyle,
        maxWidth: d.width - 2,
        floorRatio: isTitle ? 0.5 : 0,
      );
    }
    final painter = TextPainter(
      text: TextSpan(
        text: text,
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
    )..layout(maxWidth: d.width <= 0 ? double.infinity : d.width);
    // 759-2：官方 renderText 是「画完 trim 透明边、墨迹顶贴对象顶」——把
    // 行盒顶再上移「行盒顶→墨迹顶」间距（MiSans 字面顶 ≈ typoAsc 0.89em，
    // 度量实测；官方 preview 数值检测确认墨迹顶 = 对象顶）。
    var inkGap = 0.0;
    try {
      final lm = painter.computeLineMetrics().first;
      inkGap = lm.baseline - 0.89 * fitted;
    } catch (_) {}
    canvas.save();
    if (isTitle && d.width > 0) {
      canvas.clipRect(rect); // 标题永不画出图元区（防压行铁律）
    }
    painter.paint(canvas, Offset(0, -inkGap));
    canvas.restore();
  } else if (d is CoverShapeDrawable) {
    // 763：fill null = 空心（只画描边）。
    final fill = d.fill;
    if (fill != null) {
      paintFill(canvas, fill, path, rect, opacity: d.opacity);
    }
    final stroke = d.stroke;
    if (stroke != null && d.strokeWidth > 0) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = d.strokeWidth
        ..color = stroke.withValues(alpha: stroke.a * d.opacity);
      final dashes = d.strokeDashes;
      if (dashes != null && dashes.isNotEmpty) {
        // 762：虚线描边（Fabric strokeDashArray [dash,gap,…] 交替）——
        // PathMetrics 切段（SDK 无 PathEffect，零依赖全平台）。
        _drawDashedPath(canvas, path, dashes, paint);
      } else {
        canvas.drawPath(path, paint);
      }
    }
  }
  canvas.restore();
}

FontWeight _weightOf(CoverTextDrawable d) {
  // 759-2：四档映射（MiSans Regular/Medium/Demibold/Bold）。
  return switch (d.fontWeight) {
    <= 300 => FontWeight.w300,
    <= 400 => FontWeight.w400,
    <= 500 => FontWeight.w500,
    <= 600 => FontWeight.w600,
    <= 700 => FontWeight.w700,
    _ => FontWeight.w800,
  };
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
    // 759-2：Ellipse/Circle 精确几何（不再整框近似）。
    final ellipseRect = d.clipEllipseRect;
    if (ellipseRect != null) return Path()..addOval(ellipseRect);
    // 759-2：Rect 小窗（null = 整框）+ 圆角。
    final window = d.clipRectWindow ?? rect;
    final r = d.radius.clamp(0.0, min(window.width, window.height) / 2);
    return Path()..addRRect(RRect.fromRectAndRadius(window, Radius.circular(r)));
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

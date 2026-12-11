/// 社区模板（library-cover-store 的 `template.json`）解析与通用绘制指令。
///
/// 格式（69 套真模板实测）：信封 `{name, author:{name,url}, description,
/// width, height, canvasJson}`，`canvasJson` 为 Fabric.js v6 画布（字符串
/// 或对象）。图元子集：Rect / Textbox / Image（posterVar post1~post24）/
/// Ellipse / Circle / Polygon + clipPath{Rect,Circle,Ellipse,Polygon} +
/// shadow + 旋转/透明度/缩放/原点 + `{{primary_title}}`/`{{secondary_title}}`
/// 变量 + 3 种随机背景（cinema-mesh / muted-wall / soft-mesh）。
/// 未知字段跳过容错；自定义字体无（69/69 不带 fonts/），fontFamily 一律
/// 映射 MiSans。
///
/// 来源：HappyQuQu/library-cover-store（MIT，EvanQu 2026），见
/// `third_party/library-cover-studio/NOTICE.md`。仅解析渲染，不含上游源码。
library;

import 'dart:convert';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/painting.dart' show HSLColor;

import 'cover_template.dart' show CoverPalette, CoverShadow;

/// 画布尺寸（内置模板与社区模板统一）。
const double kFabricCanvasWidth = 1920;
const double kFabricCanvasHeight = 1080;

/// 通用绘制指令基类（画布绝对坐标；绕中心旋转）。
abstract class CoverDrawable {
  const CoverDrawable({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    this.rotationDeg = 0,
    this.opacity = 1,
    this.shadow,
  });

  final double left;
  final double top;
  final double width;
  final double height;
  final double rotationDeg;
  final double opacity;
  final CoverShadow? shadow;
}

/// 图片指令（海报占位图）。
class CoverImageDrawable extends CoverDrawable {
  const CoverImageDrawable({
    required super.left,
    required super.top,
    required super.width,
    required super.height,
    required this.imageIndex,
    super.rotationDeg,
    super.opacity,
    super.shadow,
    this.radius = 0,
    this.clipPolygon,
    this.clipEllipse = false,
    this.flipX = false,
    this.blurSigma = 0,
  });

  /// 绑定素材下标（post1 → 0；越界循环回绕）。
  final int imageIndex;

  /// 圆角矩形半径（0 = 直角；与 clipPolygon/clipEllipse 互斥）。
  final double radius;
  final List<Offset>? clipPolygon;
  final bool clipEllipse;
  final bool flipX;
  final double blurSigma;
}

/// 758 P10：用户对某条标题（主/副）的微调——字号倍率 / 画布偏移 / 颜色
/// 覆盖（null = 模板原样）。
class CoverTitleStyle {
  const CoverTitleStyle({
    this.fontScale = 1.0,
    this.offset = Offset.zero,
    this.color,
  });

  final double fontScale;
  final Offset offset;
  final Color? color;
}

/// 文字指令。
class CoverTextDrawable extends CoverDrawable {
  const CoverTextDrawable({
    required super.left,
    required super.top,
    required super.width,
    required super.height,
    required this.text,
    required this.fontSize,
    required this.color,
    super.rotationDeg,
    super.opacity,
    super.shadow,
    this.align = 'left',
    this.charSpacing = 0,
    this.bold = true,
    this.textVar,
  });

  final String text;

  /// 756：官方标题位标记（`{{primary_title}}`/`{{secondary_title}}`）。
  /// 带此标记的图元整段替换为用户标题（留空回退模板原文）。
  final String? textVar;
  final double fontSize;
  final Color color;

  /// left / center / right。
  final String align;

  /// Fabric charSpacing（1/1000 em）。
  final double charSpacing;
  final bool bold;
}

/// 形状指令（rect / ellipse / polygon）。
class CoverShapeDrawable extends CoverDrawable {
  const CoverShapeDrawable({
    required super.left,
    required super.top,
    required super.width,
    required super.height,
    required this.kind,
    required this.color,
    super.rotationDeg,
    super.opacity,
    super.shadow,
    this.radius = 0,
    this.points,
    this.stroke,
    this.strokeWidth = 0,
  });

  /// rect / ellipse / polygon。
  final String kind;
  final Color color;
  final double radius;
  final List<Offset>? points;
  final Color? stroke;
  final double strokeWidth;
}

/// 一份社区模板（解析结果）。
class FabricCoverTemplate {
  const FabricCoverTemplate({
    required this.name,
    required this.authorName,
    required this.authorUrl,
    required this.description,
    required this.canvasWidth,
    required this.canvasHeight,
    required this.baseColor,
    required this.meshStyle,
    required this.objects,
    this.defaultPrimaryTitle = '',
    this.defaultSecondaryTitle = '',
  });

  /// 官方信封自带的默认标题（756：用户留空时的 fallback 文案源）。
  final String defaultPrimaryTitle;
  final String defaultSecondaryTitle;

  final String name;
  final String? authorName;
  final String? authorUrl;
  final String? description;
  final double canvasWidth;
  final double canvasHeight;
  final Color baseColor;

  /// cinema-mesh / muted-wall / soft-mesh（null = 纯底色）。
  final String? meshStyle;
  final List<Map<String, dynamic>> objects;

  /// 解析 `template.json` 信封（[json] 已 decode 的 Map；canvasJson 兼容
  /// 字符串/对象两种形态）。解析失败抛 [FormatException]。
  factory FabricCoverTemplate.fromJson(Map<String, dynamic> json) {
    // 756：官方应用内置模板信封用 `canvas`，社区 store 用 `canvasJson`——
    // 两键都认（string/object 双形态）。
    var canvas = json['canvasJson'] ?? json['canvas'];
    if (canvas is String) {
      canvas = _tryDecode(canvas);
    }
    if (canvas is! Map) {
      throw const FormatException('template.json 缺少 canvas/canvasJson');
    }
    final c = Map<String, dynamic>.from(canvas);
    final width = _num(c['width'], kFabricCanvasWidth);
    final height = _num(c['height'], kFabricCanvasHeight);
    final author = json['author'];
    return FabricCoverTemplate(
      defaultPrimaryTitle: (json['primaryTitle'] ?? '').toString(),
      defaultSecondaryTitle: (json['secondaryTitle'] ?? '').toString(),
      name: (json['name'] ?? '未命名模板').toString(),
      authorName: author is Map ? author['name']?.toString() : author?.toString(),
      authorUrl: author is Map ? author['url']?.toString() : null,
      description: json['description']?.toString(),
      canvasWidth: width,
      canvasHeight: height,
      baseColor: parseColor(c['background']) ?? const Color(0xFF1A1A22),
      meshStyle: c['randomBackgroundStyle']?.toString(),
      objects: [
        for (final o in c['objects'] ?? const [])
          if (o is Map) Map<String, dynamic>.from(o),
      ],
    );
  }

  /// 转为绘制指令：[images] 按 postN 循环绑定；标题变量替换。
  /// [primaryStyle]/[secondaryStyle]：758 P10 标题微调（字号/偏移/颜色）。
  List<CoverDrawable> toDrawables({
    required String primaryTitle,
    required String secondaryTitle,
    CoverTitleStyle primaryStyle = const CoverTitleStyle(),
    CoverTitleStyle secondaryStyle = const CoverTitleStyle(),
  }) {
    final out = <CoverDrawable>[];
    for (final o in objects) {
      final d = _convert(o, primaryTitle, secondaryTitle, primaryStyle, secondaryStyle);
      if (d != null) out.add(d);
    }
    return out;
  }

  /// 754 P4：模板实际引用的最大 postN（按需加载依据）。
  int get imageSlotCount {
    var maxIndex = 0;
    for (final o in objects) {
      final m =
          RegExp(r'^post(\d+)$').firstMatch((o['posterVar'] ?? '').toString());
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n > maxIndex) maxIndex = n;
      }
    }
    return maxIndex == 0 ? 1 : maxIndex;
  }

  /// 派生背景配色（mesh 风格 × seed 变化；跟随主题时用 accent 派生）。
  CoverPalette paletteFor(int seed, {Color? accent}) {
    final base = accent != null
        ? Color.fromARGB(
            255,
            (accent.r * 255 * 0.20).round(),
            (accent.g * 255 * 0.20).round(),
            (accent.b * 255 * 0.24).round(),
          )
        : baseColor;
    final hsl = HSLColor.fromColor(base);
    final vary = (seed % 5) * 6.0;
    final c1 = hsl
        .withLightness((hsl.lightness + 0.14).clamp(0, 1))
        .withHue((hsl.hue + vary) % 360)
        .toColor();
    final c2 = hsl
        .withLightness((hsl.lightness + 0.24).clamp(0, 1))
        .withHue((hsl.hue - vary + 360) % 360)
        .toColor();
    switch (meshStyle) {
      case 'muted-wall':
        return CoverPalette(
            base: base,
            mesh: [c1.withValues(alpha: 0.28), c2.withValues(alpha: 0.18)]);
      case 'soft-mesh':
        return CoverPalette(
            base: base,
            mesh: [c1.withValues(alpha: 0.4), c2.withValues(alpha: 0.3)]);
      default: // cinema-mesh
        return CoverPalette(
            base: base,
            mesh: [c1.withValues(alpha: 0.55), c2.withValues(alpha: 0.38)]);
    }
  }

  // ── Fabric 对象 → 指令 ────────────────────────────────────

  CoverDrawable? _convert(
    Map<String, dynamic> o,
    String primaryTitle,
    String secondaryTitle,
    CoverTitleStyle primaryStyle,
    CoverTitleStyle secondaryStyle,
  ) {
    final type = (o['type'] ?? '').toString();
    final left = _num(o['left']);
    final top = _num(o['top']);
    final rawW = _num(o['width']);
    final rawH = _num(o['height']);
    final sx = _num(o['scaleX'], 1);
    final sy = _num(o['scaleY'], 1);
    final w = rawW * sx.abs();
    final h = rawH * sy.abs();
    final angle = _num(o['angle']);
    final opacity = _num(o['opacity'], 1).clamp(0.0, 1.0);
    final shadow = _convertShadow(o['shadow']);

    // originX/originY：center → left/top 是中心；left/top → 左上角。
    final originX = (o['originX'] ?? 'left').toString();
    final originY = (o['originY'] ?? 'top').toString();
    final x = originX == 'center' ? left - w / 2 : left;
    final y = originY == 'center' ? top - h / 2 : top;

    switch (type) {
      case 'Image':
        final posterVar = (o['posterVar'] ?? '').toString();
        final m = RegExp(r'^post(\d+)$').firstMatch(posterVar);
        final idx = m == null ? 0 : int.parse(m.group(1)!) - 1;
        final clip = o['clipPath'];
        List<Offset>? polygon;
        var ellipse = false;
        var radius = 0.0;
        if (clip is Map) {
          final ct = (clip['type'] ?? '').toString();
          if (ct == 'Rect') {
            radius = _num(clip['rx'], _num(clip['ry'])) * sx;
          } else if (ct == 'Circle') {
            ellipse = true;
          } else if (ct == 'Ellipse') {
            ellipse = true;
          } else if (ct == 'Polygon') {
            polygon =
                _clipPolygon(Map<String, dynamic>.from(clip), w, h, sx, sy);
          }
        }
        return CoverImageDrawable(
          left: x,
          top: y,
          width: w,
          height: h,
          rotationDeg: angle,
          opacity: opacity,
          shadow: shadow,
          imageIndex: idx < 0 ? 0 : idx,
          radius: radius,
          clipPolygon: polygon,
          clipEllipse: ellipse,
          flipX: o['flipX'] == true,
        );
      case 'Textbox':
      case 'IText':
        var text = (o['text'] ?? '').toString();
        // 756：官方机制——`textVar` 标记标题位，用户标题整段替换该图元
        // 文本；留空回退模板原文（官方 title() fallback 同语义）。
        // 旧语义兼容：text 内直接含 {{}} 的仍按字面替换。
        final textVar = (o['textVar'] ?? '').toString();
        final isPrimary = textVar == '{{primary_title}}';
        final isSecondary = textVar == '{{secondary_title}}';
        // 758 P10：标题微调（字号倍率 / 画布偏移 / 颜色覆盖）。
        final style = isPrimary
            ? primaryStyle
            : (isSecondary ? secondaryStyle : const CoverTitleStyle());
        if (isPrimary && primaryTitle.isNotEmpty) {
          text = primaryTitle;
        } else if (isSecondary && secondaryTitle.isNotEmpty) {
          text = secondaryTitle;
        } else {
          text = text
              .replaceAll('{{primary_title}}', primaryTitle)
              .replaceAll('{{secondary_title}}', secondaryTitle);
        }
        return CoverTextDrawable(
          left: x + style.offset.dx,
          top: y + style.offset.dy,
          width: w,
          height: h,
          rotationDeg: angle,
          opacity: opacity,
          shadow: shadow,
          text: text,
          fontSize:
              _num(o['fontSize'], 40) * min(sx, sy) * style.fontScale,
          color: style.color ?? parseColor(o['fill']) ?? const Color(0xFFFFFFFF),
          align: (o['textAlign'] ?? 'left').toString(),
          charSpacing: _num(o['charSpacing']),
          textVar: textVar.isEmpty ? null : textVar,
          bold: (o['fontWeight'] ?? 'bold').toString().contains('bold') ||
              _num(o['fontWeight']) >= 600,
        );
      case 'Rect':
        return CoverShapeDrawable(
          left: x,
          top: y,
          width: w,
          height: h,
          rotationDeg: angle,
          opacity: opacity,
          shadow: shadow,
          kind: 'rect',
          color: parseColor(o['fill']) ?? const Color(0xFF333333),
          radius: _num(o['rx'], _num(o['ry'])) * sx,
          stroke: parseColor(o['stroke']),
          strokeWidth: _num(o['strokeWidth']),
        );
      case 'Ellipse':
      case 'Circle':
        return CoverShapeDrawable(
          left: x,
          top: y,
          width: w,
          height: h,
          rotationDeg: angle,
          opacity: opacity,
          shadow: shadow,
          kind: 'ellipse',
          color: parseColor(o['fill']) ?? const Color(0xFF333333),
          stroke: parseColor(o['stroke']),
          strokeWidth: _num(o['strokeWidth']),
        );
      case 'Polygon':
      case 'Polyline':
        return CoverShapeDrawable(
          left: x,
          top: y,
          width: w,
          height: h,
          rotationDeg: angle,
          opacity: opacity,
          shadow: shadow,
          kind: 'polygon',
          color: parseColor(o['fill']) ?? const Color(0xFF333333),
          points: _polyPoints(o, w, h, sx, sy),
          stroke: parseColor(o['stroke']),
          strokeWidth: _num(o['strokeWidth']),
        );
      default:
        return null; // 未知图元跳过（容错）。
    }
  }

  static CoverShadow? _convertShadow(Object? raw) {
    if (raw is! Map) return null;
    final color = parseColor(raw['color']) ?? const Color(0x33000000);
    return CoverShadow(
      color: color,
      blur: _num(raw['blur'], 16),
      dx: _num(raw['offsetX']),
      dy: _num(raw['offsetY'], 12),
    );
  }

  /// clipPath Polygon：Fabric 点列在对象本地空间（未缩放），居中映射。
  static List<Offset>? _clipPolygon(
    Map<String, dynamic> clip,
    double w,
    double h,
    double sx,
    double sy,
  ) {
    final pts = _polyPoints(clip, w, h, sx, sy);
    return pts.isEmpty ? null : pts;
  }

  static List<Offset> _polyPoints(
    Map<String, dynamic> o,
    double w,
    double h,
    double sx,
    double sy,
  ) {
    final raw = o['points'];
    if (raw is! List) return const [];
    final pts = <Offset>[];
    for (final p in raw) {
      if (p is Map) {
        pts.add(Offset(_num(p['x']) * sx, _num(p['y']) * sy));
      }
    }
    if (pts.isEmpty) return const [];
    // Fabric 点列以对象本地空间为准（bbox 原点在对象左上）；clipPath 的点列
    // 以中心为原点——两种约定按 bbox 位置自适应：整体平移使 bbox 居中于
    // 对象中心（clipPath）或落在对象框内（Polygon）。
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    for (final p in pts) {
      minX = min(minX, p.dx);
      minY = min(minY, p.dy);
      maxX = max(maxX, p.dx);
      maxY = max(maxY, p.dy);
    }
    final cx = (minX + maxX) / 2;
    final cy = (minY + maxY) / 2;
    return [
      for (final p in pts) Offset(p.dx - cx + w / 2, p.dy - cy + h / 2),
    ];
  }

  static Map<String, dynamic>? _tryDecode(String s) {
    try {
      final v = jsonDecode(s);
      return v is Map ? Map<String, dynamic>.from(v) : null;
    } catch (_) {
      return null;
    }
  }
}

// ── 工具 ───────────────────────────────────────────────────

double _num(Object? v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? fallback;
  return fallback;
}

/// CSS 颜色解析（#rgb / #rrggbb / rgb() / rgba()）。
Color? parseColor(Object? v) {
  if (v is! String || v.isEmpty) return null;
  final s = v.trim();
  if (s.startsWith('#')) {
    var hex = s.substring(1);
    if (hex.length == 3) {
      hex = '${hex[0]}${hex[0]}${hex[1]}${hex[1]}${hex[2]}${hex[2]}';
    }
    if (hex.length == 6) hex = 'FF$hex';
    final n = int.tryParse(hex, radix: 16);
    return n == null ? null : Color(n);
  }
  final m = RegExp(r'rgba?\(([^)]+)\)').firstMatch(s);
  if (m != null) {
    final parts = m.group(1)!.split(',').map((e) => double.tryParse(e.trim()) ?? 0).toList();
    if (parts.length >= 3) {
      final a = parts.length > 3 ? parts[3] : 1.0;
      return Color.fromARGB(
        (a * 255).round().clamp(0, 255),
        parts[0].round().clamp(0, 255),
        parts[1].round().clamp(0, 255),
        parts[2].round().clamp(0, 255),
      );
    }
  }
  return null;
}

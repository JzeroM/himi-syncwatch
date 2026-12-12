/// 社区模板（library-cover-store 的 `template.json`）解析与通用绘制指令。
///
/// 格式（69 套真模板实测）：信封 `{name, author:{name,url}, description,
/// width, height, canvasJson}`，`canvasJson` 为 Fabric.js v6 画布（字符串
/// 或对象）。图元子集：Rect / Textbox / Image（posterVar post1~post24）/
/// Ellipse / Circle / Polygon + clipPath{Rect,Circle,Ellipse,Polygon} +
/// shadow + 旋转/透明度/缩放/原点 + `{{primary_title}}`/`{{secondary_title}}`
/// 变量 + 3 种随机背景（cinema-mesh / muted-wall / soft-mesh）+ 渐变填充 +
/// posterBackground + backdrop 素材源。
/// 未知字段跳过容错；自定义字体无（69/69 不带 fonts/），fontFamily 一律
/// 映射 MiSans。
///
/// 语义对齐官方渲染器（renderer.service.ts / shapeRenderer.service.ts /
/// templateBackground.service.ts / posterBackground.service.ts，2026-12
/// 读源码钉死）：
/// - **cropX/cropY**：全部模板均为设计源图的居中裁切（数值实证），等价
///   cover 居中——与官方 renderer（`sharp resize fit:'cover'` 忽略 crop）
///   一致，不做特殊处理；
/// - **clipPath 相对形态**：中心 = 对象中心 + (clip.left/top)×对象缩放，
///   多边形点列相对 pathOffset（缺省取点 bbox 中心）；**absolutePositioned**
///   形态 = 世界坐标裁切（clipLayerToCanvas 语义）；
/// - **旋转**：绕未旋转 bbox 中心（官方 renderShape/sharp rotate 同语义）；
/// - **渐变填充**：`gradientUnits: 'pixels'` 的 coords 是**对象本地居中
///   坐标**（官方 paint() 的 `-w/2` 修正）；'percentage' 为 0~1 归一化；
/// - **文字**：`\n` 分行（不自动换行）、fitText 超宽缩字、wrapText 按空格
///   折行、lineHeight 行距、charSpacing 字距（1/1000 em）、fontWeight 数值
///   字重；textVar 标题位整段替换（副标题留空 = 不显示，759 新语义）。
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

/// 渐变色标。
class CoverGradientStop {
  const CoverGradientStop({required this.offset, required this.color});

  final double offset;
  final Color color;
}

/// Fabric fill：纯色或线性/径向渐变（759 P11 渐变填充——折页折痕的真身）。
class CoverFill {
  /// 纯色。
  const CoverFill.solid(Color color)
      : this._(
          kind: _FillKind.solid,
          color: color,
          stops: const [],
          x1: 0,
          y1: 0,
          x2: 0,
          y2: 0,
          r1: 0,
          r2: 0,
          percentage: false,
          offsetX: 0,
          offsetY: 0,
        );

  const CoverFill._({
    required this.kind,
    required this.color,
    required this.stops,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    required this.r1,
    required this.r2,
    required this.percentage,
    required this.offsetX,
    required this.offsetY,
  });

  final _FillKind kind;

  /// 兜底色（渐变 = 首色标）。
  final Color color;
  final List<CoverGradientStop> stops;

  /// 渐变坐标（'pixels' = 对象本地居中坐标；'percentage' = 0~1 归一化）。
  final double x1, y1, x2, y2, r1, r2;
  final bool percentage;
  final double offsetX, offsetY;

  bool get isSolid => kind == _FillKind.solid;

  bool get isRadial => kind == _FillKind.radial;

  /// 渐变起点/终点换算到对象本地 **左上原点** 坐标（0..w / 0..h）。
  /// 官方 paint()：`x(v) = (percentage ? v*w : v) - w/2 + offsetX`
  /// （中心原点）→ 左上原点空间再 +w/2。
  double mapX(double v, double w) => (percentage ? v * w : v) + offsetX;

  double mapY(double v, double h) => (percentage ? v * h : v) + offsetY;

  /// 线性渐变（公开构造——渲染增强用，如 763 细竖条羽化）。坐标 = 对象
  /// 本地像素（0..w）。
  factory CoverFill.gradient({
    required List<CoverGradientStop> stops,
    double x1 = 0,
    double y1 = 0,
    double x2 = 0,
    double y2 = 0,
  }) {
    return CoverFill._(
      kind: _FillKind.linear,
      color: stops.isEmpty ? const Color(0xFF000000) : stops.first.color,
      stops: stops,
      x1: x1,
      y1: y1,
      x2: x2,
      y2: y2,
      r1: 0,
      r2: 0,
      percentage: false,
      offsetX: 0,
      offsetY: 0,
    );
  }

  /// 解析 Fabric fill（字符串色 / gradient 对象）。
  static CoverFill? parse(Object? raw) {
    if (raw == null) return null;
    if (raw is String) {
      final c = parseColor(raw);
      return c == null ? null : CoverFill.solid(c);
    }
    if (raw is Map) {
      final m = Map<String, dynamic>.from(raw);
      final stops = <CoverGradientStop>[];
      final rawStops = m['colorStops'];
      if (rawStops is List) {
        for (final s in rawStops) {
          if (s is! Map) continue;
          final c = parseColor(s['color']);
          if (c == null) continue;
          stops.add(CoverGradientStop(
            offset: _num(s['offset']).clamp(0, 1).toDouble(),
            color: c,
          ));
        }
      }
      if (stops.isEmpty) {
        final c = parseColor(m['color']);
        return c == null ? null : CoverFill.solid(c);
      }
      final coords = m['coords'];
      final cx = coords is Map ? Map<String, dynamic>.from(coords) : const {};
      final radial = m['type'] == 'radial';
      return CoverFill._(
        kind: radial ? _FillKind.radial : _FillKind.linear,
        color: stops.first.color,
        stops: stops,
        x1: _num(cx['x1']),
        y1: _num(cx['y1']),
        x2: _num(cx['x2']),
        y2: _num(cx['y2']),
        r1: _num(cx['r1']),
        r2: _num(cx['r2']),
        percentage: m['gradientUnits'] == 'percentage',
        offsetX: _num(m['offsetX']),
        offsetY: _num(m['offsetY']),
      );
    }
    return null;
  }
}

enum _FillKind { solid, linear, radial }

/// 通用绘制指令基类（画布绝对坐标；绕未旋转 bbox 中心旋转）。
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
    this.clipEllipseRect,
    this.clipRectWindow,
    this.flipX = false,
    this.blurSigma = 0,
    this.source = 'poster',
    this.absoluteClipRect,
    this.absoluteClipPolygon,
  });

  /// 绑定素材下标（post1 → 0；越界循环回绕）。
  final int imageIndex;

  /// 圆角矩形半径（0 = 直角；与 clipPolygon/clipEllipseRect 互斥）。
  final double radius;
  final List<Offset>? clipPolygon;

  /// 759-2：Ellipse/Circle 裁切的精确几何（对象本地坐标；null = 无）。
  final Rect? clipEllipseRect;

  /// 759-2：Rect 裁切的小窗几何（null = 整框 + [radius]）。
  final Rect? clipRectWindow;
  final bool flipX;
  final double blurSigma;

  /// 素材源（artworkSource：poster / backdrop，759 P11）。
  final String source;

  /// absolutePositioned clipPath（世界坐标裁切，clipLayerToCanvas 语义）。
  final Rect? absoluteClipRect;
  final List<Offset>? absoluteClipPolygon;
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
    this.fontWeight = 700,
    this.italic = false,
    this.textVar,
    this.lineHeight = 1.16,
    this.fitText = false,
    this.wrapText = false,
  });

  final String text;

  /// 756：官方标题位标记（`{{primary_title}}`/`{{secondary_title}}`）。
  /// 带此标记的图元整段替换为用户标题（主标题留空回退模板原文；
  /// 759 新语义：副标题留空 = 该图元不显示）。
  final String? textVar;
  final double fontSize;
  final Color color;

  /// left / center / right。
  final String align;

  /// Fabric charSpacing（1/1000 em）。
  final double charSpacing;

  /// 759-2：数值字重（100~900；四档映射 MiSans Regular/Medium/Demibold/
  /// Bold）。
  final int fontWeight;
  bool get bold => fontWeight >= 600;

  /// 762：斜体（Fabric fontStyle: italic；官方 ctx font 带 italic）。
  final bool italic;

  /// Fabric lineHeight 行距倍率（官方默认 1.16）。
  final double lineHeight;

  /// 超宽缩字（官方 fitText）。
  final bool fitText;

  /// 按空格折行（官方 wrapText；中文无空格 ≈ 不折）。
  final bool wrapText;
}

/// 形状指令（rect / ellipse / polygon）。
class CoverShapeDrawable extends CoverDrawable {
  const CoverShapeDrawable({
    required super.left,
    required super.top,
    required super.width,
    required super.height,
    required this.kind,
    required this.fill,
    super.rotationDeg,
    super.opacity,
    super.shadow,
    this.radius = 0,
    this.points,
    this.stroke,
    this.strokeWidth = 0,
    this.strokeDashes,
    this.absoluteClipRect,
    this.absoluteClipPolygon,
  });

  /// rect / ellipse / polygon。
  final String kind;

  /// 填充（纯色或渐变——折页折痕阴影的真身）。
  /// 763：**null = 空心**（Fabric fill 缺失即不填充——轨道环/涟漪环类纯
  /// 描边形状；此前兜底灰实心块 =「图形不对」真凶之一）。
  final CoverFill? fill;
  final double radius;
  final List<Offset>? points;
  final Color? stroke;
  final double strokeWidth;

  /// 762：虚线描边（Fabric strokeDashArray；null = 实线）。
  final List<double>? strokeDashes;

  /// absolutePositioned clipPath（世界坐标裁切）。
  final Rect? absoluteClipRect;
  final List<Offset>? absoluteClipPolygon;

  /// 兜底便捷色（渐变 = 首色标；空心 = 黑）。
  Color get color => fill?.color ?? const Color(0xFF000000);
}

/// 背景层指令（画布最底层）。
sealed class CoverBackgroundLayer {
  const CoverBackgroundLayer();
}

/// 纯色/渐变底（官方 `background`）。
class CoverBackgroundPaint extends CoverBackgroundLayer {
  const CoverBackgroundPaint(this.fill);
  final CoverFill fill;
}

/// 随机 mesh 背景（官方 templateBackground.service.ts 三算法，seeded）。
class CoverBackgroundMesh extends CoverBackgroundLayer {
  const CoverBackgroundMesh({required this.style, required this.seed, this.accent});

  /// cinema-mesh / soft-mesh / muted-wall。
  final String style;
  final int seed;

  /// 759：跟随主题时以主题色 hue 驱动（官方式扩展）。
  final Color? accent;
}

/// 海报/横图铺底 + 模糊 + 压暗（官方 posterBackground.service.ts）。
class CoverBackgroundPoster extends CoverBackgroundLayer {
  const CoverBackgroundPoster({
    this.blur = 60,
    this.dim = 0.35,
    this.backdrop = false,
    this.imageIndex = 0,
  });

  final double blur;
  final double dim;

  /// source == 'backdrop'（否则首张海报）。
  final bool backdrop;
  final int imageIndex;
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
    this.randomOnGeneration = false,
    this.posterSource = 'poster',
    this.backgroundFill,
    this.savedMesh,
    this.posterBackground,
    this.previewAsset,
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

  /// randomOnGeneration（官方：每次生成重掷 mesh 配色）。
  final bool randomOnGeneration;

  /// 模板级素材源（poster / backdrop）。
  final String posterSource;

  /// 画布底填充（`background` 字符串/渐变对象）。
  final CoverFill? backgroundFill;

  /// 759-2 模板原配色（`backgroundImage` SVG 里保存的作者设计配色 = 官方
  /// 示例图的样子；null = 模板未存 mesh）。
  final List<CoverBackgroundLayer>? savedMesh;

  /// posterBackground 设置（null = 无）。
  final CoverBackgroundPoster? posterBackground;

  /// 官方 preview 示例图（assets 路径；759 P11 示例图诚实化）。
  final String? previewAsset;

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
      baseColor: parseColor(c['background'] is String ? c['background'] : null) ??
          const Color(0xFF1A1A22),
      meshStyle: c['randomBackgroundStyle']?.toString(),
      randomOnGeneration: c['randomOnGeneration'] == true,
      posterSource: c['posterSource'] == 'backdrop' ? 'backdrop' : 'poster',
      backgroundFill: CoverFill.parse(c['background']) ??
          CoverFill.parse(c['backgroundColor']),
      savedMesh: _meshLayersFromCanvas(c),
      posterBackground: _parsePosterBackground(c['posterBackground']),
      previewAsset: json['previewFile'] is String && json['previewFile'].isNotEmpty
          ? 'assets/cover_templates/${json['previewFile']}'
          : null,
      objects: [
        for (final o in c['objects'] ?? const [])
          if (o is Map) Map<String, dynamic>.from(o),
      ],
    );
  }

  static CoverBackgroundPoster? _parsePosterBackground(Object? raw) {
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    return CoverBackgroundPoster(
      blur: _num(m['blur'], 60),
      dim: _num(m['dim'], 0.35),
      backdrop: m['source'] == 'backdrop',
    );
  }

  /// 759-2：解析 `backgroundImage.src`（官方 mesh 生成器的 SVG，base64
  /// data-uri）→ 模板原配色背景层（= 官方示例图的配色）。
  /// 识别两种官方图案：cinema-mesh（底色+高斯光晕椭圆）/ soft-mesh（底色+
  /// 角部径向渐变）。
  static List<CoverBackgroundLayer>? _meshLayersFromCanvas(
      Map<String, dynamic> canvas) {
    final bg = canvas['backgroundImage'];
    if (bg is! Map || bg['src'] is! String) return null;
    final src = bg['src'] as String;
    if (!src.startsWith('data:image/svg+xml;base64,')) return null;
    String? svg;
    try {
      svg = utf8.decode(base64.decode(src.split(',').last));
    } catch (_) {
      return null;
    }
    final fills = [
      for (final m in RegExp(r'fill="([^"]+)"').allMatches(svg))
        if (!m.group(1)!.startsWith('url(')) m.group(1)!,
    ];
    final stops = [
      for (final m in RegExp(r'stop-color="([^"]+)"').allMatches(svg))
        m.group(1)!,
    ];
    if (svg.contains('feGaussianBlur') && fills.length >= 2) {
      // cinema-mesh：`<rect fill=BASE/><g fill=GLOW ...>`。
      final base = parseColor(fills[0]);
      final glow = parseColor(fills[1]);
      if (base == null || glow == null) return null;
      return [CoverBackgroundMeshPaint(base: base, glow: glow)];
    }
    if (svg.contains('radialGradient') && fills.isNotEmpty && stops.length >= 3) {
      // soft-mesh：`<rect fill=BASE/>` + radial stop(color→pale→base)。
      final base = parseColor(fills[0]);
      final color = parseColor(stops[0]);
      final pale = parseColor(stops[1]);
      final base2 = parseColor(stops[2]);
      if (base == null || color == null || pale == null || base2 == null) {
        return null;
      }
      return [
        CoverBackgroundPaint(CoverFill.solid(base)),
        CoverBackgroundPaint(_meshSoftRadial(color, pale, base2)),
      ];
    }
    return null;
  }

  /// 转为绘制指令：[images] 按 postN 循环绑定；标题变量替换。
  ///
  /// 语义（官方 replaceVariables + 759 拍板）：
  /// - `textVar` 标题位整段替换；**主标题留空 = 保留模板原文**（官方
  ///   fallback）；**副标题留空 = 该图元不显示**（新拍板）；
  /// - 文本内 `{{}}` 旧式占位符按字面替换（余量清空）；
  /// - `visible:false` / `opacity:0` 图元跳过（官方 renderObject 同）；
  /// - muted-wall 随机背景把 id='accent' 图元重着色（官方
  ///   applyRandomBackground 同）。
  List<CoverDrawable> toDrawables({
    required String primaryTitle,
    required String secondaryTitle,
    int backgroundSeed = 0,
    bool randomPalette = false,
  }) {
    final out = <CoverDrawable>[];
    final accentColor =
        randomPalette ? _accentRecolor(backgroundSeed) : null;
    // 763 折缝渲染增强（拍板「拼接处又黑又宽」）：先找窄实心竖条（折痕核），
    // 相邻的等高压暗渐变肩（obj7/8 类）收敛——外 35% 透明、暗端 α≤0.5，
    // 拼接区整体收窄变浅；核心条本体羽化见 [_convert] 的 _featheredBar。
    final creases = <CoverShapeDrawable>[
      for (final o in objects)
        if (o['type'] == 'Rect' &&
            o['visible'] != false &&
            _num(o['opacity'], 1) > 0.5 &&
            _num(o['width']) * _num(o['scaleX'], 1).abs() <= 60 &&
            _num(o['height']) * _num(o['scaleY'], 1).abs() >=
                3 * _num(o['width']) * _num(o['scaleX'], 1).abs())
          _convert(o, primaryTitle, secondaryTitle) as CoverShapeDrawable,
    ];
    for (final o in objects) {
      if (o['visible'] == false || _num(o['opacity'], 1) == 0) continue;
      // muted-wall：id='accent' 图元重着色（官方 applyRandomBackground 同）。
      var source = (accentColor != null && o['id'] == 'accent')
          ? {...o, 'fill': _colorToCss(accentColor)}
          : o;
      // 相邻压暗肩收敛（贴着折痕核、等高 ±4%、渐变填充、暗端 α≥0.5）。
      if (o['type'] == 'Rect' && creases.isNotEmpty) {
        final w = _num(o['width']) * _num(o['scaleX'], 1).abs();
        final h = _num(o['height']) * _num(o['scaleY'], 1).abs();
        final top = _num(o['top']);
        final left = _num(o['left']);
        for (final c in creases) {
          final adj = (left + w - c.left).abs() < 24 ||
              (c.left + c.width - left).abs() < 24;
          final sameBand =
              (top - c.top).abs() < 20 && (h - c.height).abs() / max(h, 1) < 0.08;
          if (adj &&
              sameBand &&
              w <= 300 &&
              w > 60 &&
              o['fill'] is Map &&
              (o['fill'] as Map)['colorStops'] is List) {
            source = {
              ...o,
              'fill': _softenEdgeShade(o['fill']),
            };
            break;
          }
        }
      }
      final d = _convert(source, primaryTitle, secondaryTitle);
      if (d != null) out.add(d);
    }
    return out;
  }

  /// 763：折缝压暗肩收敛——暗端 α 封顶 0.5、外 35% 段保持透明（渐坡向缝
  /// 压缩），拼接区观感收窄变浅。方向保持（哪端暗压哪端）。
  static Map<String, dynamic> _softenEdgeShade(Map<String, dynamic> fill) {
    final stops = <Map<String, dynamic>>[
      for (final s in (fill['colorStops'] as List))
        {
          'offset': _num((s as Map)['offset']).clamp(0.0, 1.0),
          'color': (s)['color'],
        },
    ];
    if (stops.length < 2) return fill;
    Color? cap(Color? c) => c == null
        ? null
        : c.a > 0.5
            ? c.withValues(alpha: 0.5)
            : c;
    final first = parseColor(stops.first['color']);
    final last = parseColor(stops.last['color']);
    final firstDarker = (first?.a ?? 0) > (last?.a ?? 0);
    final lightEnd = parseColor(
        (firstDarker ? stops.last : stops.first)['color'].toString());
    final darkEnd = cap(parseColor(
        (firstDarker ? stops.first : stops.last)['color'].toString()));
    if (lightEnd == null || darkEnd == null) return fill;
    final rebuilt = firstDarker
        ? [
            {'offset': 0.0, 'color': _colorToCss(darkEnd)},
            {'offset': 0.22, 'color': _colorToCss(darkEnd)},
            {'offset': 0.65, 'color': _colorToCss(lightEnd)},
            {'offset': 1.0, 'color': _colorToCss(lightEnd)},
          ]
        : [
            {'offset': 0.0, 'color': _colorToCss(lightEnd)},
            {'offset': 0.35, 'color': _colorToCss(lightEnd)},
            {'offset': 0.78, 'color': _colorToCss(darkEnd)},
            {'offset': 1.0, 'color': _colorToCss(darkEnd)},
          ];
    return {...fill, 'colorStops': rebuilt};
  }

  /// muted-wall：id='accent' 图元的随机重着色（官方语义；仅 randomOnGeneration）。
  Color? _accentRecolor(int seed) {
    if (!randomOnGeneration || meshStyle != 'muted-wall') return null;
    return mutedWallAccentColor(seed);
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

  /// 759 P11：模板是否需要 backdrop 素材（artworkSource=backdrop 或
  /// posterBackground.source=backdrop）。
  bool get needsBackdrop {
    if (posterBackground?.backdrop == true) return true;
    for (final o in objects) {
      if ((o['artworkSource'] ?? '') == 'backdrop') return true;
      if ((o['artworkSource'] ?? '') == 'poster') continue;
      if (posterSource == 'backdrop' &&
          RegExp(r'^post(\d+)$').hasMatch((o['posterVar'] ?? '').toString())) {
        return true;
      }
    }
    return false;
  }

  /// 759 P11：背景层组装（官方三优先级：posterBackground > random mesh >
  /// saved background）。
  ///
  /// 759-2 拍板：默认**模板原配色**（[savedMesh] = 作者设计配色 = 官方示例
  /// 图的样子）；[randomPalette] 才按 seed 随机掷色（官方生成行为）。
  List<CoverBackgroundLayer> backgroundFor(
    int seed, {
    Color? accent,
    bool randomPalette = false,
  }) {
    final pb = posterBackground;
    if (pb != null) {
      return [
        CoverBackgroundPaint(backgroundFill ?? CoverFill.solid(baseColor)),
        pb,
      ];
    }
    if (randomOnGeneration) {
      if (!randomPalette && savedMesh != null) return savedMesh!;
      if (meshStyle != null) {
        return [
          CoverBackgroundMesh(style: meshStyle!, seed: seed, accent: accent)
        ];
      }
    }
    return [
      CoverBackgroundPaint(backgroundFill ?? CoverFill.solid(baseColor)),
    ];
  }

  /// 派生背景配色（mesh 风格 × seed 变化；跟随主题时用 accent 派生）。
  /// （759 起渲染走 [backgroundFor]；本方法供旧路径/测试保留。）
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
    final x = originX == 'center' ? left - w / 2 : (originX == 'right' ? left - w : left);
    final y = originY == 'center' ? top - h / 2 : (originY == 'bottom' ? top - h : top);

    // absolutePositioned clipPath：世界坐标裁切（clipLayerToCanvas 语义）。
    final clip = o['clipPath'];
    Rect? absRect;
    List<Offset>? absPoly;
    if (clip is Map && clip['absolutePositioned'] == true) {
      final ct = (clip['type'] ?? '').toString().toLowerCase();
      if (ct == 'rect' && _num(clip['angle']) == 0) {
        final cw = _num(clip['width']) * _num(clip['scaleX'], 1);
        final ch = _num(clip['height']) * _num(clip['scaleY'], 1);
        final cox = (clip['originX'] ?? 'left').toString();
        final coy = (clip['originY'] ?? 'top').toString();
        final cl = _num(clip['left']) - (cox == 'center' ? cw / 2 : (cox == 'right' ? cw : 0));
        final ct2 = _num(clip['top']) - (coy == 'center' ? ch / 2 : (coy == 'bottom' ? ch : 0));
        absRect = Rect.fromLTWH(cl, ct2, cw, ch);
      } else if (ct == 'polygon' && _num(clip['angle']) == 0) {
        final pts = _pointsOf(Map<String, dynamic>.from(clip));
        if (pts.isNotEmpty) {
          final cs = _num(clip['scaleX'], 1);
          final minXY = _bboxMin(pts);
          final cl = _num(clip['left']);
          final ct2 = _num(clip['top']);
          absPoly = [
            for (final p in pts)
              Offset(cl + (p.dx - minXY.dx) * cs, ct2 + (p.dy - minXY.dy) * cs),
          ];
        }
      }
    }

    switch (type) {
      case 'Image':
        final posterVar = (o['posterVar'] ?? '').toString();
        final m = RegExp(r'^post(\d+)$').firstMatch(posterVar);
        final idx = m == null ? 0 : int.parse(m.group(1)!) - 1;
        List<Offset>? polygon;
        Rect? ellipseRect;
        Rect? clipWindow;
        var radius = 0.0;
        if (clip is Map && clip['absolutePositioned'] != true) {
          final cm = Map<String, dynamic>.from(clip);
          final ct = (clip['type'] ?? '').toString();
          if (ct == 'Rect') {
            radius = _num(clip['rx'], _num(clip['ry'])) * sx;
            clipWindow = _relativeClipRect(cm, w, h, sx, sy);
          } else if (ct == 'Circle' || ct == 'Ellipse') {
            ellipseRect = _relativeClipEllipse(cm, w, h, sx, sy);
          } else if (ct == 'Polygon') {
            polygon = _relativeClipPolygon(cm, w, h, sx, sy, x, y);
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
          clipEllipseRect: ellipseRect,
          clipRectWindow: clipWindow,
          flipX: o['flipX'] == true,
          source: (o['artworkSource'] == 'backdrop' ||
                  (o['artworkSource'] != 'poster' && posterSource == 'backdrop'))
              ? 'backdrop'
              : 'poster',
          absoluteClipRect: absRect,
          absoluteClipPolygon: absPoly,
        );
      case 'Textbox':
      case 'IText':
        var text = (o['text'] ?? '').toString();
        // 756：官方机制——`textVar` 标记标题位，用户标题整段替换该图元
        // 文本；主标题留空回退模板原文（官方 title() fallback 同语义）；
        // 759 新语义：副标题留空 = 该图元不显示。
        final textVar = (o['textVar'] ?? '').toString();
        final isPrimary = textVar == '{{primary_title}}';
        final isSecondary = textVar == '{{secondary_title}}';
        if (isSecondary && secondaryTitle.trim().isEmpty) return null;
        if (isPrimary && primaryTitle.trim().isNotEmpty) {
          text = primaryTitle.trim();
        } else if (isSecondary && secondaryTitle.trim().isNotEmpty) {
          text = secondaryTitle.trim();
        } else {
          text = text
              .replaceAll('{{primary_title}}', primaryTitle)
              .replaceAll('{{secondary_title}}', secondaryTitle);
        }
        return CoverTextDrawable(
          left: x,
          top: y,
          width: w,
          height: h,
          rotationDeg: angle,
          opacity: opacity,
          shadow: shadow,
          text: text,
          fontSize: _num(o['fontSize'], 40) * min(sx, sy),
          color: parseColor(o['fill'] is String ? o['fill'] : null) ??
              const Color(0xFFFFFFFF),
          align: (o['textAlign'] ?? 'left').toString(),
          charSpacing: _num(o['charSpacing']),
          textVar: textVar.isEmpty ? null : textVar,
          fontWeight: _fontWeight(o['fontWeight']),
          italic: (o['fontStyle'] ?? '').toString().contains('italic'),
          lineHeight: _num(o['lineHeight'], 1.16) <= 0
              ? 1.16
              : _num(o['lineHeight'], 1.16),
          fitText: o['fitText'] == true,
          wrapText: o['wrapText'] == true,
        );
      case 'Rect':
        var fill = CoverFill.parse(o['fill']);
        // 763：窄实心竖条（折痕/分隔条）→ 羽化边（拍板「拼接处不应该是黑
        // 条」）——核心色不变、左右缘 22% 渐隐，观感为「窄折痕」而非实心
        // 条（几何不动，只软化边缘；银幕折页中缝类直接受益）。
        if (fill != null &&
            fill.isSolid &&
            w <= 60 &&
            h >= 3 * w &&
            opacity > 0.5) {
          fill = _featheredBar(fill.color, w);
        }
        return CoverShapeDrawable(
          left: x,
          top: y,
          width: w,
          height: h,
          rotationDeg: angle,
          opacity: opacity,
          shadow: shadow,
          kind: 'rect',
          fill: fill,
          radius: _num(o['rx'], _num(o['ry'])) * sx,
          stroke: parseColor(o['stroke'] is String ? o['stroke'] : null),
          strokeWidth: _num(o['strokeWidth']) * max(sx, sy),
          strokeDashes: _dashes(o),
          absoluteClipRect: absRect,
          absoluteClipPolygon: absPoly,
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
          fill: CoverFill.parse(o['fill']),
          stroke: parseColor(o['stroke'] is String ? o['stroke'] : null),
          strokeWidth: _num(o['strokeWidth']) * max(sx, sy),
          strokeDashes: _dashes(o),
          absoluteClipRect: absRect,
          absoluteClipPolygon: absPoly,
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
          fill: CoverFill.parse(o['fill']),
          points: _polyPoints(o, w, h, sx, sy),
          stroke: parseColor(o['stroke'] is String ? o['stroke'] : null),
          strokeWidth: _num(o['strokeWidth']) * max(sx, sy),
          strokeDashes: _dashes(o),
          absoluteClipRect: absRect,
          absoluteClipPolygon: absPoly,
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

  /// 763：细竖条羽化填充——左右缘各 22% alpha 渐隐、核心 56% 保持原色
  /// （窄折痕观感；实心硬边 =「黑条」的观感根因）。
  static CoverFill _featheredBar(Color color, double w) {
    Color at(double a) => color.withValues(alpha: color.a * a);
    return CoverFill.gradient(
      stops: [
        CoverGradientStop(offset: 0, color: at(0)),
        CoverGradientStop(offset: 0.22, color: at(1)),
        CoverGradientStop(offset: 0.78, color: at(1)),
        CoverGradientStop(offset: 1, color: at(0)),
      ],
      x2: w,
    );
  }

  /// 762：虚线描边解析（Fabric strokeDashArray；随对象缩放，同描边宽）。
  static List<double>? _dashes(Map<String, dynamic> o) {
    final raw = o['strokeDashArray'];
    if (raw is! List || raw.isEmpty) return null;
    final sx = max(_num(o['scaleX'], 1).abs(), _num(o['scaleY'], 1).abs());
    final ds = [for (final v in raw) _num(v) * sx].where((v) => v > 0).toList();
    return ds.isEmpty ? null : ds;
  }

  /// 字重（Fabric：'bold'/'normal'/数值）→ 数值（100~900）。
  static int _fontWeight(Object? raw) {
    if (raw is num) return raw.toInt().clamp(100, 900);
    final s = (raw ?? '').toString().toLowerCase();
    if (s.contains('bold') && !s.contains('semi') && !s.contains('demi')) return 700;
    if (s.contains('black') || s.contains('heavy')) return 800;
    if (s.contains('semi') || s.contains('demi')) return 600;
    if (s.contains('medium')) return 500;
    if (s.contains('light') || s.contains('thin')) return 300;
    return 400;
  }

  /// clipPath 中心（官方 renderPoster mask 公式；759-2 修正 offset 双重
  /// 缩放 bug——offsetX 基于**未缩放** clip 宽，整体再 ×csx）：
  /// `cx = objW/2 + clip.left×objSx + offsetX×objSx×clipSx`
  /// （offsetX：originX center→0 / right→-clipW/2 / left→+clipW/2）。
  static Offset _clipCenter(
    Map<String, dynamic> clip,
    double w,
    double h,
    double sx,
    double sy,
  ) {
    final csx = sx * _num(clip['scaleX'], 1);
    final csy = sy * _num(clip['scaleY'], 1);
    final ct = (clip['type'] ?? '').toString().toLowerCase();
    // 官方：clipWidth = clip.width ?? (circle ? radius*2 : rx*2)——未缩放。
    final double rawW;
    final double rawH;
    if (ct == 'polygon') {
      final bb = _bboxOf(_pointsOf(clip));
      rawW = _num(clip['width'], bb.width);
      rawH = _num(clip['height'], bb.height);
    } else if (ct == 'circle') {
      rawW = _num(clip['width'], _num(clip['radius']) * 2);
      rawH = _num(clip['height'], _num(clip['radius']) * 2);
    } else {
      rawW = _num(clip['width'], _num(clip['rx']) * 2);
      rawH = _num(clip['height'], _num(clip['ry']) * 2);
    }
    final cox = (clip['originX'] ?? 'left').toString();
    final coy = (clip['originY'] ?? 'top').toString();
    final offsetX = cox == 'center'
        ? 0.0
        : (cox == 'right' ? -rawW / 2 : rawW / 2);
    final offsetY = coy == 'center'
        ? 0.0
        : (coy == 'bottom' ? -rawH / 2 : rawH / 2);
    return Offset(
      w / 2 + _num(clip['left']) * sx + offsetX * csx,
      h / 2 + _num(clip['top']) * sy + offsetY * csy,
    );
  }

  /// 相对 clipPath Polygon：官方 renderPoster 语义——clip 中心见
  /// [_clipCenter]；点列相对 pathOffset（缺省取点 bbox 中心）× (对象缩放
  /// ×clip 缩放)。（Fabric relative clip = 对象本地空间；世界坐标裁切走
  /// absolutePositioned 分支，如 diagonal-hero 的斜切。）
  static List<Offset>? _relativeClipPolygon(
    Map<String, dynamic> clip,
    double w,
    double h,
    double sx,
    double sy,
    double objLeft,
    double objTop,
  ) {
    final pts = _pointsOf(clip);
    if (pts.isEmpty) return null;
    final csx = sx * _num(clip['scaleX'], 1);
    final csy = sy * _num(clip['scaleY'], 1);
    final c = _clipCenter(clip, w, h, sx, sy);
    // pathOffset（缺省 = 点 bbox 中心）。
    final rawOffset = clip['pathOffset'];
    final Offset off;
    if (rawOffset is Map) {
      off = Offset(_num(rawOffset['x']), _num(rawOffset['y']));
    } else {
      off = _bboxCenter(pts);
    }
    return [
      for (final p in pts)
        Offset(c.dx + (p.dx - off.dx) * csx, c.dy + (p.dy - off.dy) * csy),
    ];
  }

  /// 相对 clipPath Circle/Ellipse：精确几何（官方 mask rx/ry/radius ×
  /// 双缩放；759-2 修正「整框近似」）。
  static Rect? _relativeClipEllipse(
    Map<String, dynamic> clip,
    double w,
    double h,
    double sx,
    double sy,
  ) {
    final csx = sx * _num(clip['scaleX'], 1);
    final csy = sy * _num(clip['scaleY'], 1);
    final isCircle = (clip['type'] ?? '').toString().toLowerCase() == 'circle';
    final rx = (isCircle ? _num(clip['radius']) : _num(clip['rx'])) * csx;
    final ry = (isCircle ? _num(clip['radius']) : _num(clip['ry'])) * csy;
    if (rx <= 0 || ry <= 0) return null;
    final c = _clipCenter(clip, w, h, sx, sy);
    return Rect.fromLTWH(c.dx - rx, c.dy - ry, rx * 2, ry * 2);
  }

  /// 相对 clipPath Rect：小窗几何（Fabric 精确语义；759-2）。窗 = 整框时
  /// 返回 null（走「整框 + 圆角」快路径，官方 renderer 同形）。
  static Rect? _relativeClipRect(
    Map<String, dynamic> clip,
    double w,
    double h,
    double sx,
    double sy,
  ) {
    final csx = sx * _num(clip['scaleX'], 1);
    final csy = sy * _num(clip['scaleY'], 1);
    final cw = _num(clip['width'], w) * csx;
    final ch = _num(clip['height'], h) * csy;
    if (cw <= 0 || ch <= 0) return null;
    final c = _clipCenter(clip, w, h, sx, sy);
    final win = Rect.fromLTWH(c.dx - cw / 2, c.dy - ch / 2, cw, ch);
    final full = Rect.fromLTWH(0, 0, w, h);
    const eps = 0.5;
    if ((win.left - full.left).abs() < eps &&
        (win.top - full.top).abs() < eps &&
        (win.width - full.width).abs() < eps &&
        (win.height - full.height).abs() < eps) {
      return null;
    }
    return win;
  }

  /// Polygon 形状点列：对象本地空间（bbox 中心对齐对象中心）。
  static List<Offset> _polyPoints(
    Map<String, dynamic> o,
    double w,
    double h,
    double sx,
    double sy,
  ) {
    final pts = _pointsOf(o);
    if (pts.isEmpty) return const [];
    final scaled = [for (final p in pts) Offset(p.dx * sx, p.dy * sy)];
    final rawOffset = o['pathOffset'];
    final Offset off;
    if (rawOffset is Map) {
      off = Offset(_num(rawOffset['x']) * sx, _num(rawOffset['y']) * sy);
    } else {
      off = _bboxCenter(scaled);
    }
    return [
      for (final p in scaled) Offset(p.dx - off.dx + w / 2, p.dy - off.dy + h / 2),
    ];
  }

  static List<Offset> _pointsOf(Map<String, dynamic> o) {
    final raw = o['points'];
    if (raw is! List) return const [];
    final pts = <Offset>[];
    for (final p in raw) {
      if (p is Map) pts.add(Offset(_num(p['x']), _num(p['y'])));
    }
    return pts;
  }

  static Offset _bboxCenter(List<Offset> pts) {
    final r = _bboxOf(pts);
    return Offset(r.left + r.width / 2, r.top + r.height / 2);
  }

  static Rect _bboxOf(List<Offset> pts) {
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    for (final p in pts) {
      minX = min(minX, p.dx);
      minY = min(minY, p.dy);
      maxX = max(maxX, p.dx);
      maxY = max(maxY, p.dy);
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  static Offset _bboxMin(List<Offset> pts) {
    var minX = double.infinity, minY = double.infinity;
    for (final p in pts) {
      minX = min(minX, p.dx);
      minY = min(minY, p.dy);
    }
    return Offset(minX, minY);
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

/// seed 驱动的确定性随机（官方 Math.random 的可复现版）。
Random _seededRandom(int seed) => Random(seed ^ 0x5deece66d);

/// Color → CSS rgba()（accent 重着色回填 Fabric fill 用）。
String _colorToCss(Color c) =>
    'rgba(${(c.r * 255).round()},${(c.g * 255).round()},${(c.b * 255).round()},${c.a})';

/// 官方 templateBackground hsl()：H∈[0,360) S/L∈[0,100]。
Color _hsl(double hue, double saturation, double lightness) =>
    HSLColor.fromAHSL(
      1,
      hue % 360,
      (saturation / 100).clamp(0, 1),
      (lightness / 100).clamp(0, 1),
    ).toColor();

/// 随机背景三算法（官方 templateBackground.service.ts 同参数范围；[seed]
/// 可复现）。返回画布底图指令供渲染器执行。
List<CoverBackgroundLayer> buildMeshBackground({
  required String style,
  required int seed,
  required double width,
  required double height,
  Color? accent,
}) {
  final rnd = _seededRandom(seed);
  double range(double min, double max) => min + rnd.nextDouble() * (max - min);
  final double hue;
  if (accent != null) {
    hue = HSLColor.fromColor(accent).hue;
  } else {
    hue = range(0, 360);
  }
  switch (style) {
    case 'soft-mesh':
      final base = _hsl(hue, range(40, 65), range(65, 78));
      final secondHue = hue + range(130, 230);
      final color = _hsl(secondHue, range(22, 45), range(48, 64));
      final pale = _hsl(secondHue, range(24, 38), range(91, 96));
      return [
        CoverBackgroundPaint(CoverFill.solid(base)),
        CoverBackgroundPaint(_meshSoftRadial(color, pale, base)),
      ];
    case 'cinema-mesh':
      final base = _hsl(hue, range(35, 55), range(25, 36));
      final glow = _hsl(hue + range(-15, 15), range(45, 65), range(53, 65));
      return [CoverBackgroundMeshPaint(base: base, glow: glow)];
    case 'muted-wall':
      final saturation = range(20, 40);
      final lightness = range(36, 50);
      final fill = CoverFill._(
        kind: _FillKind.linear,
        color: _hsl(hue, saturation, lightness),
        stops: [
          CoverGradientStop(
              offset: 0, color: _hsl(hue, saturation, lightness)),
          CoverGradientStop(
              offset: 1,
              color: _hsl(hue, saturation, lightness + range(8, 14))),
        ],
        x1: 0,
        y1: 0,
        x2: 1,
        y2: 0,
        r1: 0,
        r2: 0,
        percentage: true,
        offsetX: 0,
        offsetY: 0,
      );
      return [CoverBackgroundPaint(fill)];
    default:
      // 官方 generateRandomGradient：两个随机 hsl 色 + 随机方向线性渐变。
      return [CoverBackgroundPaint(_randomGradient(rnd))];
  }
}

/// 官方 generateRandomGradient：随机双色线性渐变（4 向随机）。
CoverFill _randomGradient(Random rnd) {
  Color color() => _hsl(rnd.nextDouble() * 360,
      rnd.nextDouble() * 40 + 40, rnd.nextDouble() * 40 + 30);
  const dirs = [
    (0.0, 0.0, 1.0, 1.0),
    (0.0, 0.0, 0.0, 1.0),
    (0.0, 0.0, 1.0, 0.0),
    (1.0, 0.0, 0.0, 1.0),
  ];
  final c1 = color();
  final c2 = color();
  final d = dirs[rnd.nextInt(dirs.length)];
  return CoverFill._(
    kind: _FillKind.linear,
    color: c1,
    stops: [
      CoverGradientStop(offset: 0, color: c1),
      CoverGradientStop(offset: 1, color: c2),
    ],
    x1: d.$1,
    y1: d.$2,
    x2: d.$3,
    y2: d.$4,
    r1: 0,
    r2: 0,
    percentage: true,
    offsetX: 0,
    offsetY: 0,
  );
}

/// muted-wall 的 accent 重着色（官方 applyRandomBackground 末段同随机序列：
/// 背景 hue/sat/light 三次 draw 后，hue+range(120,210)/sat/light 再三次）。
Color mutedWallAccentColor(int seed) {
  final rnd = _seededRandom(seed);
  double range(double min, double max) => min + rnd.nextDouble() * (max - min);
  final hue = range(0, 360); // 与背景同源序列
  range(20, 40); // 背景 saturation（消费保持序列）
  range(36, 50); // 背景 lightness
  range(8, 14); // 渐变第二色明度增量
  return _hsl(
    hue + range(120, 210),
    range(45, 70),
    range(68, 78),
  );
}

/// soft-mesh 径向渐变（官方 SVG：objectBoundingBox cx=0,cy=0,r=1 → 左上角
/// 起的椭圆渐变，色标 color → pale(.46,.92) → base(.95,透明)）。
CoverFill _meshSoftRadial(Color color, Color pale, Color base) => CoverFill._(
      kind: _FillKind.radial,
      color: color,
      stops: [
        CoverGradientStop(offset: 0, color: color),
        CoverGradientStop(offset: 0.46, color: pale.withValues(alpha: 0.92)),
        CoverGradientStop(offset: 0.95, color: base.withValues(alpha: 0)),
      ],
      x1: 0,
      y1: 0,
      x2: 0,
      y2: 0,
      r1: 0,
      r2: 1,
      percentage: true,
      offsetX: 0,
      offsetY: 0,
    );

/// cinema-mesh 专用层：底色 + 两枚高斯光晕椭圆（官方 SVG 参数）。
class CoverBackgroundMeshPaint extends CoverBackgroundLayer {
  const CoverBackgroundMeshPaint({required this.base, required this.glow});

  final Color base;
  final Color glow;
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

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/painting.dart' show TextStyle;
import 'package:himi_syncwatch/services/cover_studio/builtin_cover_templates.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_renderer.dart';
import 'package:himi_syncwatch/services/cover_studio/fabric_template.dart';

/// 造一张纯色 [ui.Image]（测试素材图）。
Future<ui.Image> _makeImage(int r, int g, int b, {int size = 8}) async {
  final pixels = Uint8List(size * size * 4);
  for (var i = 0; i < size * size; i++) {
    pixels[i * 4] = r;
    pixels[i * 4 + 1] = g;
    pixels[i * 4 + 2] = b;
    pixels[i * 4 + 3] = 255;
  }
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    size,
    size,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

FabricCoverTemplate _loadFixture(String name) {
  final text = File('test/fixtures/cover_store/$name').readAsStringSync();
  return FabricCoverTemplate.fromJson(
    Map<String, dynamic>.from(jsonDecode(text) as Map),
  );
}

/// mesh 背景层的首色（确定性比对用）。
ui.Color _firstColor(List<CoverBackgroundLayer> layers) => switch (layers.first) {
      CoverBackgroundPaint(:final fill) => fill.color,
      CoverBackgroundMeshPaint(:final base) => base,
      CoverBackgroundMesh() => const ui.Color(0xFF000000),
      CoverBackgroundPoster() => const ui.Color(0xFF000000),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('753 Fabric 模板解析（真实社区模板 fixture）', () {
    test('圆角叠卡：信封 + 图元 + 变量替换 + postN 绑定', () {
      final tpl = _loadFixture('stacked-cards.json');
      expect(tpl.name, '圆角叠卡');
      expect(tpl.authorName, isNotEmpty);
      expect(tpl.objects, isNotEmpty);

      final drawables = tpl.toDrawables(
        primaryTitle: '动画电影',
        secondaryTitle: '385 部作品',
      );
      expect(drawables, isNotEmpty);

      final images =
          drawables.whereType<CoverImageDrawable>().toList();
      expect(images, isNotEmpty, reason: '模板含海报占位');
      expect(images.every((e) => e.imageIndex >= 0), isTrue);

      final texts = drawables.whereType<CoverTextDrawable>().toList();
      expect(texts, isNotEmpty, reason: '模板含标题文字');
      final joined = texts.map((e) => e.text).join('|');
      expect(joined.contains('{{'), isFalse, reason: '变量不能残留');
    });

    test('柔彩扇形：5 图弧形排布 + 文字可解析（容错不崩）', () {
      final tpl = _loadFixture('fan.json');
      final drawables = tpl.toDrawables(primaryTitle: 'T', secondaryTitle: 'S');
      expect(drawables, isNotEmpty);
      expect(drawables.whereType<CoverImageDrawable>().length, 5,
          reason: '扇形模板 5 张海报占位');
      expect(drawables.whereType<CoverTextDrawable>(), isNotEmpty);
    });

    test('未知图元/未知字段跳过容错', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': '合成模板',
        'canvasJson': {
          'width': 1920,
          'height': 1080,
          'background': '#101020',
          'objects': [
            {
              'type': 'Rect',
              'left': 10,
              'top': 10,
              'width': 100,
              'height': 50,
              'fill': '#ff0000',
            },
            {'type': 'UnknownThing', 'whatever': 1},
            {
              'type': 'Textbox',
              'left': 0,
              'top': 0,
              'width': 500,
              'height': 80,
              'text': '{{primary_title}}',
              'fontSize': 48,
            },
          ],
        },
      });
      final drawables = tpl.toDrawables(primaryTitle: 'X', secondaryTitle: '');
      expect(drawables, hasLength(2), reason: '未知图元跳过');
      expect(
        drawables.whereType<CoverTextDrawable>().single.text,
        'X',
      );
    });

    test('canvasJson 字符串形态也可解析', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': '字符串画布',
        'canvasJson':
            '{"width":1920,"height":1080,"background":"#000000","objects":[]}',
      });
      expect(tpl.name, '字符串画布');
      expect(tpl.objects, isEmpty);
    });

    test('parseColor：hex/rgb/rgba', () {
      expect(parseColor('#FF0000'), const ui.Color(0xFFFF0000));
      expect(parseColor('#f00'), const ui.Color(0xFFFF0000));
      expect(parseColor('rgb(0, 255, 0)'), const ui.Color(0xFF00FF00));
      expect(parseColor('rgba(0,0,255,0.5)'), isNotNull);
      expect(parseColor('not-a-color'), isNull);
    });

    test('渲染：真实模板 drawables → 合法 1920×1080 PNG', () async {
      final tpl = _loadFixture('stacked-cards.json');
      final images = [await _makeImage(200, 40, 40), await _makeImage(40, 200, 80)];
      final bytes = await CoverRenderer.exportPngFromDrawables(
        drawables: tpl.toDrawables(primaryTitle: 'T', secondaryTitle: 'S'),
        images: images,
        background: tpl.backgroundFor(3),
      );
      expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      expect(bytes.length, greaterThan(1024));
    });

    test('756 textVar：整段替换主/副标题；留空回退模板原文', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Textbox',
              'textVar': '{{primary_title}}',
              'text': '剧集',
              'left': 0,
              'top': 0,
              'width': 500,
              'height': 80,
              'fontSize': 60,
            },
            {
              'type': 'Textbox',
              'textVar': '{{secondary_title}}',
              'text': 'TV',
              'left': 0,
              'top': 100,
              'width': 500,
              'height': 40,
              'fontSize': 20,
            },
            {
              'type': 'Textbox',
              'text': '固定词',
              'left': 0,
              'top': 200,
              'width': 300,
              'height': 30,
              'fontSize': 12,
            },
          ],
        },
      });

      // 填标题 → 整段替换（官方语义：替换整个 text 图元）。
      var ds = tpl.toDrawables(primaryTitle: '动画电影', secondaryTitle: '385 部');
      final texts = [for (final d in ds.whereType<CoverTextDrawable>()) d.text];
      expect(texts, contains('动画电影'), reason: 'textVar 主标题整段替换');
      expect(texts, contains('385 部'), reason: 'textVar 副标题整段替换');
      expect(texts, contains('固定词'), reason: '无标记文字不动');
      expect(texts, isNot(contains('剧集')));

      // 留空 → 主标题回退模板原文（官方 fallback）；
      // 759 新语义：副标题留空 = 不显示（文字图元整个跳过）。
      ds = tpl.toDrawables(primaryTitle: '', secondaryTitle: '');
      final texts2 = [for (final d in ds.whereType<CoverTextDrawable>()) d.text];
      expect(texts2, contains('剧集'), reason: '主标题留空保留原文');
      expect(texts2, isNot(contains('TV')), reason: '副标题留空不显示');
    });

    test('756 官方信封默认标题字段解析', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'primaryTitle': '动漫',
        'secondaryTitle': 'ANIME',
        'canvasJson': {'objects': []},
      });
      expect(tpl.defaultPrimaryTitle, '动漫');
      expect(tpl.defaultSecondaryTitle, 'ANIME');
    });

    test('756 canvas 键兼容（官方应用内置信封形态）', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'y',
        'canvas': {
          'width': 1920,
          'height': 1080,
          'objects': [
            {
              'type': 'Textbox',
              'textVar': '{{primary_title}}',
              'text': '电影',
              'left': 0,
              'top': 0,
              'width': 100,
              'height': 30,
              'fontSize': 20,
            },
          ],
        },
      });
      expect(tpl.name, 'y');
      expect(tpl.imageSlotCount, 1);
    });

    test('758 P9 fitFontSize：短字原字号 / 长字等比缩 / 50% 下限', () {
      const style = TextStyle(fontSize: 100);
      expect(fitFontSize(text: '短', baseStyle: style, maxWidth: 500), 100,
          reason: '不超宽原字号');
      final shrunk =
          fitFontSize(text: '这是一个非常长的主标题占位文本', baseStyle: style, maxWidth: 200);
      expect(shrunk, lessThan(100), reason: '超宽缩字');
      expect(shrunk, greaterThanOrEqualTo(50), reason: '下限 50%');
      final tiny =
          fitFontSize(text: '极' * 100, baseStyle: style, maxWidth: 20);
      expect(tiny, 50, reason: '再长也不低于 50%');
    });

    test('759 文本换行符画多行（\\n 分行；标题不自动换行）', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Textbox',
              'textVar': '{{primary_title}}',
              'text': '剧集',
              'left': 0,
              'top': 0,
              'width': 500,
              'height': 200,
              'fontSize': 60,
            },
          ],
        },
      });
      final ds = tpl.toDrawables(primaryTitle: '第一行\n第二行', secondaryTitle: '');
      final t = ds.whereType<CoverTextDrawable>().single;
      expect(t.text, '第一行\n第二行', reason: '\\n 原样带入多行');
      expect(t.lineHeight, closeTo(1.16, 0.001), reason: '官方默认行距');
    });

    test('759 fitText/wrapText/lineHeight/charSpacing 透传', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Textbox',
              'text': 'HELLO WORLD',
              'left': 0,
              'top': 0,
              'width': 200,
              'height': 50,
              'fontSize': 40,
              'fitText': true,
              'wrapText': true,
              'lineHeight': 1.5,
              'charSpacing': 200,
            },
          ],
        },
      });
      final t = tpl.toDrawables(primaryTitle: '', secondaryTitle: '')
          .whereType<CoverTextDrawable>()
          .single;
      expect(t.fitText, isTrue);
      expect(t.wrapText, isTrue);
      expect(t.lineHeight, closeTo(1.5, 0.001));
      expect(t.charSpacing, 200);
    });

    test('759 wrapTextLines：按空格折行（中文无空格不折）', () {
      final lines = wrapTextLines('aaa bbb ccc ddd', 120, 20);
      expect(lines.length, greaterThan(1), reason: '英文按词折行');
      expect(wrapTextLines('中文没有空格不会折', 10, 20), ['中文没有空格不会折']);
      expect(wrapTextLines('a\nb', 1000, 20), ['a', 'b'], reason: '\\n 先分行');
    });

    test('759 clipPath 相对语义：clip.left 偏移进裁切多边形', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Image',
              'posterVar': 'post1',
              'left': 100,
              'top': 100,
              'width': 200,
              'height': 200,
              'clipPath': {
                'type': 'Polygon',
                'left': 50,
                'top': 0,
                'width': 200,
                'height': 200,
                'originX': 'center',
                'originY': 'center',
                'points': [
                  {'x': 0, 'y': 0},
                  {'x': 100, 'y': 0},
                  {'x': 100, 'y': 100},
                  {'x': 0, 'y': 100},
                ],
                'pathOffset': {'x': 50, 'y': 50},
              },
            },
          ],
        },
      });
      final img = tpl.toDrawables(primaryTitle: '', secondaryTitle: '')
          .whereType<CoverImageDrawable>()
          .single;
      final poly = img.clipPolygon!;
      // clip 中心 = 对象中心 (100,100) + clip.left(50) = (150,100)；
      // 点列相对 pathOffset(50,50)。
      expect(poly.first.dx, closeTo(150 - 50, 0.01));
      expect(poly.first.dy, closeTo(100 - 50, 0.01));
    });

    test('759 absolutePositioned clipPath：世界坐标裁切矩形', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Image',
              'posterVar': 'post1',
              'left': 0,
              'top': 0,
              'width': 400,
              'height': 300,
              'clipPath': {
                'type': 'Rect',
                'absolutePositioned': true,
                'left': 960,
                'top': 0,
                'width': 960,
                'height': 1080,
                'originX': 'left',
                'originY': 'top',
              },
            },
          ],
        },
      });
      final img = tpl.toDrawables(primaryTitle: '', secondaryTitle: '')
          .whereType<CoverImageDrawable>()
          .single;
      expect(img.absoluteClipRect, const ui.Rect.fromLTWH(960, 0, 960, 1080));
    });

    test('759 渐变填充解析（折页折痕的真身）', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Rect',
              'left': 0,
              'top': 0,
              'width': 240,
              'height': 454,
              'fill': {
                'type': 'linear',
                'gradientUnits': 'pixels',
                'coords': {'x1': 0, 'y1': 0, 'x2': 240, 'y2': 0},
                'colorStops': [
                  {'offset': 0, 'color': 'rgba(9,12,16,0)'},
                  {'offset': 1, 'color': 'rgba(9,12,16,0.72)'},
                ],
              },
            },
          ],
        },
      });
      final s = tpl.toDrawables(primaryTitle: '', secondaryTitle: '')
          .whereType<CoverShapeDrawable>()
          .single;
      expect(s.fill!.isSolid, isFalse, reason: '渐变而非纯色');
      expect(s.fill!.stops, hasLength(2));
      // 'pixels' 坐标 = 对象本地居中坐标 → 左上原点空间 0..240。
      expect(s.fill!.mapX(s.fill!.x1, 240), closeTo(0, 0.01));
      expect(s.fill!.mapX(s.fill!.x2, 240), closeTo(240, 0.01));
    });

    test('759 visible:false / opacity:0 图元跳过（官方语义）', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Rect',
              'visible': false,
              'left': 0,
              'top': 0,
              'width': 10,
              'height': 10,
              'fill': '#ff0000',
            },
            {
              'type': 'Rect',
              'opacity': 0,
              'left': 0,
              'top': 0,
              'width': 10,
              'height': 10,
              'fill': '#00ff00',
            },
            {
              'type': 'Rect',
              'left': 0,
              'top': 0,
              'width': 10,
              'height': 10,
              'fill': '#0000ff',
            },
          ],
        },
      });
      expect(tpl.toDrawables(primaryTitle: '', secondaryTitle: ''), hasLength(1));
    });

    test('759 背景三优先级：posterBackground > random mesh > saved', () {
      final pb = FabricCoverTemplate.fromJson({
        'name': 'a',
        'canvasJson': {
          'background': '#202020',
          'posterBackground': {'blur': 60, 'dim': 0.35},
          'randomOnGeneration': true,
          'randomBackgroundStyle': 'cinema-mesh',
          'objects': [],
        },
      });
      expect(pb.backgroundFor(0), hasLength(2));
      expect(pb.backgroundFor(0).last, isA<CoverBackgroundPoster>());

      final mesh = FabricCoverTemplate.fromJson({
        'name': 'b',
        'canvasJson': {
          'background': '#116d72',
          'randomOnGeneration': true,
          'randomBackgroundStyle': 'cinema-mesh',
          'objects': [],
        },
      });
      expect(mesh.backgroundFor(0).single, isA<CoverBackgroundMesh>());

      final saved = FabricCoverTemplate.fromJson({
        'name': 'c',
        'canvasJson': {
          'background': '#101215',
          'randomOnGeneration': false,
          'objects': [],
        },
      });
      final layers = saved.backgroundFor(0);
      expect(layers.single, isA<CoverBackgroundPaint>());
    });

    test('759 mesh 三算法：seed 确定性 + 不同 seed 不同色', () {
      for (final style in ['cinema-mesh', 'soft-mesh', 'muted-wall']) {
        final a = buildMeshBackground(
            style: style, seed: 42, width: 1920, height: 1080);
        final b = buildMeshBackground(
            style: style, seed: 42, width: 1920, height: 1080);
        final c = buildMeshBackground(
            style: style, seed: 7, width: 1920, height: 1080);
        expect(a.length, b.length);
        // 同 seed 派生同色。
        expect(_firstColor(a), _firstColor(b), reason: '$style 同 seed 同色');
        expect(_firstColor(a), isNot(_firstColor(c)),
            reason: '$style 不同 seed 不同色');
      }
    });

    test('759 backdrop 素材源判定（needsBackdrop）', () {
      FabricCoverTemplate tpl(Map<String, dynamic> canvas) =>
          FabricCoverTemplate.fromJson(
              {'name': 'x', 'canvasJson': canvas});
      expect(tpl({'objects': []}).needsBackdrop, isFalse);
      expect(
        tpl({
          'posterSource': 'backdrop',
          'objects': [
            {'type': 'Image', 'posterVar': 'post1'}
          ],
        }).needsBackdrop,
        isTrue,
        reason: '模板级 posterSource=backdrop',
      );
      expect(
        tpl({
          'objects': [
            {'type': 'Image', 'posterVar': 'post1', 'artworkSource': 'backdrop'}
          ],
        }).needsBackdrop,
        isTrue,
        reason: '对象级 artworkSource=backdrop',
      );
    });

    test('759 内置 7 套：previewAsset 指向存在的官方示例图', () async {
      final list = await BuiltinCoverTemplates.load();
      for (final t in list) {
        expect(t.previewAsset, isNotNull, reason: '${t.name} 带 previewFile');
        expect(File(t.previewAsset!).existsSync(), isTrue,
            reason: '${t.previewAsset} 文件存在（${t.name}）');
      }
    });

    test('758 P9 超长标题渲染单行不换行（PNG 产出不崩）', () async {
      final images = [await _makeImage(50, 50, 50)];
      final bytes = await CoverRenderer.exportPngFromDrawables(
        drawables: const [
          CoverTextDrawable(
            left: 0,
            top: 0,
            width: 300,
            height: 80,
            text: '这是一个非常非常非常非常非常非常长的主标题文本测试占位',
            fontSize: 60,
            color: ui.Color(0xFFFFFFFF),
            textVar: '{{primary_title}}',
          ),
        ],
        images: images,
      );
      expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    });

    test('756 内置模板：官方 7 套 assets 全解析且全带 textVar 标题位', () async {
      final list = await BuiltinCoverTemplates.load();
      expect(list, hasLength(7));
      final names = [for (final t in list) t.name];
      expect(names, containsAll([
        '圆角叠卡',
        '直列海报墙',
        '斜切大图',
        '柔雾居中标题',
        '倾斜圆角海报墙',
        '柔彩扇形',
        '横幅背景海报列',
      ]));
      for (final t in list) {
        final ds = t.toDrawables(primaryTitle: 'A', secondaryTitle: 'B');
        final texts = [for (final d in ds.whereType<CoverTextDrawable>()) d.text];
        expect(texts.contains('A'), isTrue, reason: '${t.name} 主标题 textVar 位');
        expect(texts.contains('B'), isTrue, reason: '${t.name} 副标题 textVar 位');
      }
    });

    test('759-2 clip 裁切语义：diagonal-hero 世界裁切（absolutePositioned）+ 折页本地缩放', () {
      // diagonal-hero：clipPath 带 absolutePositioned → **世界坐标裁切**
      // （Fabric 语义；斜切点即画布坐标）。此前因漏看标志 + offset 双重缩放
      // bug 斜切错位 ~140px。
      final hero = FabricCoverTemplate.fromJson(Map<String, dynamic>.from(
          jsonDecode(File('assets/cover_templates/diagonal-hero.json')
              .readAsStringSync()) as Map));
      final img = hero.toDrawables(primaryTitle: 'A', secondaryTitle: 'B')
          .whereType<CoverImageDrawable>()
          .first;
      final poly = img.absoluteClipPolygon!;
      expect(img.clipPolygon, isNull, reason: '世界裁切不走相对分支');
      // 世界点 (1050,0),(1920,0),(1920,1080),(770,1080)（= 斜切大图区域）。
      expect(poly[0].dx, closeTo(1050, 1), reason: '斜切顶点世界 x');
      expect(poly[0].dy, closeTo(0, 1), reason: '斜切顶点世界 y');
      expect(poly[3].dx, closeTo(770, 1), reason: '斜切底点世界 x');
      expect(poly[3].dy, closeTo(1080, 1), reason: '斜切底点世界 y');

      // 银幕折页 obj4：relative clip → 对象本地空间 + 随对象缩放（×0.782）。
      final fold = _loadFixture('fold-screen.json');
      final fimg = fold.toDrawables(primaryTitle: 'A', secondaryTitle: 'B')
          .whereType<CoverImageDrawable>()
          .first;
      final fpoly = fimg.clipPolygon!;
      expect(fpoly[0].dx, closeTo(0, 1), reason: '本地空间顶点');
      expect(fpoly[0].dy, closeTo(0, 1));
      expect(fpoly[1].dx, closeTo(782, 1), reason: '1000×0.782 显示宽');
      expect(fpoly[1].dy, closeTo(79.3, 0.5), reason: '101.4×0.782 斜边');
    });

    test('759-2 Ellipse/Circle 裁切精确几何（rx/ry 不再整框近似）', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Image',
              'posterVar': 'post1',
              'left': 100,
              'top': 100,
              'width': 400,
              'height': 400,
              'clipPath': {
                'type': 'Ellipse',
                'rx': 100,
                'ry': 50,
                'left': 20,
                'top': 10,
                'width': 200,
                'height': 100,
                'originX': 'center',
                'originY': 'center',
              },
            },
          ],
        },
      });
      final img = tpl.toDrawables(primaryTitle: '', secondaryTitle: '')
          .whereType<CoverImageDrawable>()
          .single;
      // clip 中心 = 对象中心 (200,200) + (20,10) = (220,210)；rx=100 ry=50。
      expect(img.clipEllipseRect,
          const ui.Rect.fromLTRB(120, 160, 320, 260));
    });

    test('759-2 Rect 裁切小窗几何（left/top/宽高生效）', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Image',
              'posterVar': 'post1',
              'left': 100,
              'top': 100,
              'width': 400,
              'height': 400,
              'clipPath': {
                'type': 'Rect',
                'left': 50,
                'top': 0,
                'width': 200,
                'height': 200,
                'rx': 16,
                'originX': 'center',
                'originY': 'center',
              },
            },
          ],
        },
      });
      final img = tpl.toDrawables(primaryTitle: '', secondaryTitle: '')
          .whereType<CoverImageDrawable>()
          .single;
      expect(img.clipRectWindow,
          const ui.Rect.fromLTWH(150, 100, 200, 200));
      // 窗 = 整框时走快路径（null）。
      final tpl2 = FabricCoverTemplate.fromJson({
        'name': 'y',
        'canvasJson': {
          'objects': [
            {
              'type': 'Image',
              'posterVar': 'post1',
              'left': 0,
              'top': 0,
              'width': 400,
              'height': 400,
              'clipPath': {
                'type': 'Rect',
                'width': 400,
                'height': 400,
                'rx': 20,
                'originX': 'center',
                'originY': 'center',
              },
            },
          ],
        },
      });
      expect(
          tpl2.toDrawables(primaryTitle: '', secondaryTitle: '')
              .whereType<CoverImageDrawable>()
              .single
              .clipRectWindow,
          isNull,
          reason: '整框 clip 走圆角快路径');
    });

    test('759-2 字重四档透传（500/600 不再压成两档）', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            for (final (i, w) in [('normal', 400), ('500', 500), ('600', 600), ('bold', 700)])
              {
                'type': 'Textbox',
                'text': 'T$i',
                'left': 0,
                'top': i.length.toDouble(),
                'width': 100,
                'height': 30,
                'fontSize': 20,
                'fontWeight': w,
              },
          ],
        },
      });
      final weights = [
        for (final t in tpl.toDrawables(primaryTitle: '', secondaryTitle: '')
            .whereType<CoverTextDrawable>())
          t.fontWeight
      ];
      expect(weights, [400, 500, 600, 700]);
    });

    test('759-2 模板原配色（拍板 A）：savedMesh 重放 + 随机开关', () async {
      final list = await BuiltinCoverTemplates.load();
      final fan = list.firstWhere((t) => t.name == '柔彩扇形');
      expect(fan.savedMesh, isNotNull, reason: 'soft-mesh 示例图配色已提取');
      final base = _firstColor(fan.backgroundFor(0));
      expect(_firstColor(fan.backgroundFor(7)), base,
          reason: '默认模板原配色（不随 seed 变）');
      expect(
          _firstColor(fan.backgroundFor(7, randomPalette: true)), isNot(base),
          reason: '随机开关 = seed 掷色');

      final cards = list.firstWhere((t) => t.name == '圆角叠卡');
      expect(cards.savedMesh, isNotNull, reason: 'cinema-mesh 示例图配色已提取');

      // muted-wall（直列海报墙）：accent 图元默认保留模板原色，随机重着色。
      final wall = list.firstWhere((t) => t.name == '直列海报墙');
      List<ui.Color> shapeFills(List<CoverDrawable> ds) =>
          [for (final s in ds.whereType<CoverShapeDrawable>())
            s.fill?.color ?? const ui.Color(0xFF000000)];
      final dsDefault =
          wall.toDrawables(primaryTitle: 'A', secondaryTitle: 'B');
      final dsRandom = wall.toDrawables(
          primaryTitle: 'A',
          secondaryTitle: 'B',
          backgroundSeed: 3,
          randomPalette: true);
      expect(shapeFills(dsDefault), isNotEmpty);
      expect(shapeFills(dsRandom), isNot(equals(shapeFills(dsDefault))),
          reason: '随机模式 accent 重着色');
    });

    test('762 形状填充像素级：多边形/椭圆沿形状画（角透明、心填充）', () async {
      // 菱形（对角线 100×100，bbox 角在形外）+ 椭圆——drawRect 回归时
      // 角点会被填充，此断言直接抓。
      final bytes = await CoverRenderer.exportPngFromDrawables(
        drawables: const [
          CoverShapeDrawable(
            left: 0,
            top: 0,
            width: 100,
            height: 100,
            kind: 'polygon',
            fill: CoverFill.solid(ui.Color(0xFFFF0000)),
            points: [
              ui.Offset(50, 0),
              ui.Offset(100, 50),
              ui.Offset(50, 100),
              ui.Offset(0, 50),
            ],
          ),
          CoverShapeDrawable(
            left: 200,
            top: 0,
            width: 100,
            height: 100,
            kind: 'ellipse',
            fill: CoverFill.solid(ui.Color(0xFF00FF00)),
          ),
        ],
        images: const [],
      );
      // 解码采样。
      Future<List<int>> px(int x, int y) async {
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        final data =
            (await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        final i = (y * frame.image.width + x) * 4;
        return [
          data.getUint8(i),
          data.getUint8(i + 1),
          data.getUint8(i + 2),
          data.getUint8(i + 3),
        ];
      }

      // 菱形：角 (2,2) 必透明、心 (50,50) 必红。
      expect((await px(2, 2))[3], 0, reason: '多边形角在形外（drawRect 回归会填上）');
      expect((await px(50, 50)).sublist(0, 3), [255, 0, 0]);
      // 椭圆：角 (202,2) 必透明、心 (250,50) 必绿。
      expect((await px(202, 2))[3], 0, reason: '椭圆角在形外');
      expect((await px(250, 50)).sublist(0, 3), [0, 255, 0]);
    });

    test('763 折缝渲染增强：核心羽化 + 压暗肩收敛（拍板「又黑又宽」）', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Rect',
              'left': 0,
              'top': 0,
              'width': 40,
              'height': 454,
              'fill': '#101215',
            },
            {
              'type': 'Rect',
              'left': 40,
              'top': 0,
              'width': 240,
              'height': 454,
              'fill': {
                'type': 'linear',
                'gradientUnits': 'pixels',
                'coords': {'x1': 0, 'y1': 0, 'x2': 240, 'y2': 0},
                'colorStops': [
                  {'offset': 0, 'color': 'rgba(9,12,16,0)'},
                  {'offset': 1, 'color': 'rgba(9,12,16,0.72)'},
                ],
              },
            },
          ],
        },
      });
      final shapes = tpl.toDrawables(primaryTitle: '', secondaryTitle: '')
          .whereType<CoverShapeDrawable>()
          .toList();
      // 核心条：羽化 alpha（0 → 1 → 1 → 0）。
      final bar = shapes[0];
      expect(bar.fill!.isSolid, isFalse, reason: '窄条已羽化');
      final alphas = [for (final st in bar.fill!.stops) st.color.a];
      expect(alphas.first, closeTo(0, 0.01), reason: '左缘渐隐');
      expect(alphas.last, closeTo(0, 0.01), reason: '右缘渐隐');
      expect(alphas[1], greaterThan(0.99));
      // 压暗肩：暗端 α 封顶 0.5、外段保持透明（渐坡向缝压缩）。
      final shoulder = shapes[1];
      final sAlphas = [for (final st in shoulder.fill!.stops) st.color.a];
      expect(sAlphas.reduce((a, b) => a > b ? a : b), closeTo(0.5, 0.01),
          reason: '暗端 α≤0.5');
      expect(sAlphas.first, closeTo(0, 0.01), reason: '外段透明');
    });

    test('763 无 fill = 空心（轨道环/涟漪环语义）+ 填充叠对象 opacity', () async {
      // 椭圆仅描边（无 fill）→ 环内透明；另一椭圆实心 50% 透明度 → alpha 半。
      final bytes = await CoverRenderer.exportPngFromDrawables(
        drawables: const [
          CoverShapeDrawable(
            left: 0,
            top: 0,
            width: 100,
            height: 100,
            kind: 'ellipse',
            fill: null,
            stroke: ui.Color(0xFF00FF00),
            strokeWidth: 4,
          ),
          CoverShapeDrawable(
            left: 200,
            top: 0,
            width: 100,
            height: 100,
            kind: 'ellipse',
            fill: CoverFill.solid(ui.Color(0xFFFF0000)),
            opacity: 0.5,
          ),
        ],
        images: const [],
      );
      Future<List<int>> px(int x, int y) async {
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        final data =
            (await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        final i = (y * frame.image.width + x) * 4;
        return [
          data.getUint8(i),
          data.getUint8(i + 1),
          data.getUint8(i + 2),
          data.getUint8(i + 3),
        ];
      }

      expect((await px(50, 50))[3], 0, reason: '无 fill = 空心（环内透明）');
      expect((await px(50, 0))[1], 255, reason: '描边绿色（上缘线）');
      final half = await px(250, 50);
      expect(half[3], inInclusiveRange(118, 138), reason: '填充叠 50% opacity');
      expect(half[0], inInclusiveRange(120, 136),
          reason: '预乘红 ≈ 255×0.5（rawRgba 为预乘）');
    });

    test('762 描边：虚线解析 + 宽度随对象缩放', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Rect',
              'left': 0,
              'top': 0,
              'width': 100,
              'height': 100,
              'scaleX': 0.5,
              'scaleY': 0.5,
              'fill': '#ffffff',
              'stroke': '#123456',
              'strokeWidth': 4,
              'strokeDashArray': [9, 17],
            },
          ],
        },
      });
      final s = tpl.toDrawables(primaryTitle: '', secondaryTitle: '')
          .whereType<CoverShapeDrawable>()
          .single;
      expect(s.strokeDashes, [4.5, 8.5], reason: 'dash 随对象缩放（×0.5）');
      expect(s.strokeWidth, closeTo(2, 0.01), reason: '描边宽随对象缩放');
    });

    test('762 斜体透传（柔雾居中标题类模板）', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Textbox',
              'text': '斜体标题',
              'left': 0,
              'top': 0,
              'width': 300,
              'height': 60,
              'fontSize': 40,
              'fontStyle': 'italic',
            },
          ],
        },
      });
      final t = tpl.toDrawables(primaryTitle: '', secondaryTitle: '')
          .whereType<CoverTextDrawable>()
          .single;
      expect(t.italic, isTrue);
    });

    test('759 折页保真（银幕折页参数级对照）：折痕渐变/面板裁切/图层顺序', () {
      final tpl = _loadFixture('fold-screen.json');
      final ds = tpl.toDrawables(primaryTitle: '电影', secondaryTitle: 'MOVIES');

      // 图层顺序 = objects 数组顺序（折页叠压语义的命脉）。
      expect(ds, hasLength(10), reason: '10 图元全保留（含装饰折痕）');

      // obj0：全画布渐变底（#101215 → #272d33 → #101215 水平渐变）。
      final bg = ds[0] as CoverShapeDrawable;
      expect(bg.fill!.isSolid, isFalse, reason: '底 Rect 是渐变');
      expect(bg.fill!.stops, hasLength(3));
      expect(bg.fill!.mapX(bg.fill!.x1, 1920), closeTo(0, 0.01));
      expect(bg.fill!.mapX(bg.fill!.x2, 1920), closeTo(1920, 0.01));

      // obj2/3：两片折页面板（Polygon，4 点，斜边 82.94）。
      for (final i in [2, 3]) {
        final panel = ds[i] as CoverShapeDrawable;
        expect(panel.kind, 'polygon');
        expect(panel.points, hasLength(4));
        expect(panel.fill!.isSolid, isTrue);
      }

      // obj4/5：海报（Polygon clipPath 相对语义已解析进本地坐标）。
      for (final i in [4, 5]) {
        final img = ds[i] as CoverImageDrawable;
        expect(img.clipPolygon, isNotNull);
        expect(img.clipPolygon, hasLength(4));
      }

      // obj6：中缝（纯色）；obj7/8：折痕渐变（0→.72 / .72→0）——
      // **这三块就是曾经「遮挡画面」的真凶**，必须是渐变而非纯色块。
      // obj6：中缝 = 763 羽化折痕（核心色不变、两缘渐隐——拍板「不应该是
      // 黑条」）；obj7/8：折痕渐变（0→0.5 收敛，坡向缝压缩）。
      final seam = ds[6] as CoverShapeDrawable;
      expect(seam.fill!.isSolid, isFalse, reason: '中缝已羽化（窄折痕）');
      final seamAlphas = [for (final st in seam.fill!.stops) st.color.a];
      expect(seamAlphas.first, closeTo(0, 0.01));
      expect(seamAlphas.last, closeTo(0, 0.01));
      final leftShade = ds[7] as CoverShapeDrawable;
      final rightShade = ds[8] as CoverShapeDrawable;
      expect(leftShade.fill!.isSolid, isFalse, reason: '左折痕渐变');
      expect(rightShade.fill!.isSolid, isFalse, reason: '右折痕渐变');
      // 763 折缝增强：压暗肩收敛（暗端 α 封顶 0.5、坡向缝压缩）。
      expect(leftShade.fill!.stops.last.color.a, closeTo(0.5, 0.01),
          reason: '暗端 α≤0.5（拍板「又黑」）');
      expect(rightShade.fill!.stops.first.color.a, closeTo(0.5, 0.01));
      final lOuter = leftShade.fill!.stops.first.color.a;
      final rOuter = rightShade.fill!.stops.last.color.a;
      expect(lOuter, closeTo(0, 0.01), reason: '外段透明（「不宽」）');
      expect(rOuter, closeTo(0, 0.01));

      // 折痕 Rect 在海报**之后**绘制（叠在折页上）但渐变透明端不挡画面。
      expect(ds[7].left, lessThan(ds[4].left + ds[4].width));
    });

    test('759 折页保真（横版合集折页连章）：backdrop 源 + 渐变页影', () {
      final tpl = _loadFixture('fold-strip.json');
      expect(tpl.needsBackdrop, isTrue, reason: 'posterSource=backdrop');
      final ds = tpl.toDrawables(primaryTitle: '合集', secondaryTitle: '');
      final imgs = ds.whereType<CoverImageDrawable>().toList();
      expect(imgs.length, 4, reason: '4 片连章');
      expect(imgs.every((e) => e.source == 'backdrop'), isTrue,
          reason: '素材走 backdrop 池');
      // 页影 Polygon 是渐变（不是纯色块压图）。
      final polys = ds.whereType<CoverShapeDrawable>().toList();
      expect(polys.any((s) => s.kind == 'polygon' && !(s.fill?.isSolid ?? true)),
          isTrue);
    });

    test('759 折页渲染冒烟：渐变折痕 + 多边形裁切产出合法 PNG', () async {
      final tpl = _loadFixture('fold-screen.json');
      final images = [await _makeImage(120, 90, 60), await _makeImage(60, 90, 120)];
      final bytes = await CoverRenderer.exportPngFromDrawables(
        drawables: tpl.toDrawables(primaryTitle: '电影', secondaryTitle: 'MOVIES'),
        images: images,
        background: tpl.backgroundFor(0),
      );
      expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);

      final strip = _loadFixture('fold-strip.json');
      final bytes2 = await CoverRenderer.exportPngFromDrawables(
        drawables: strip.toDrawables(primaryTitle: '合集', secondaryTitle: ''),
        images: images,
        backdropImages: images,
        background: strip.backgroundFor(0),
      );
      expect(bytes2.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    });

    test('759 内置 7 套全渲染冒烟（背景层含 mesh/渐变/posterBg）', () async {
      final list = await BuiltinCoverTemplates.load();
      final images = [await _makeImage(200, 40, 40), await _makeImage(40, 200, 80)];
      for (final t in list) {
        final bytes = await CoverRenderer.exportPngFromDrawables(
          drawables: t.toDrawables(primaryTitle: 'A', secondaryTitle: 'B'),
          images: images,
          background: t.backgroundFor(1),
        );
        expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47],
            reason: '${t.name} 渲染产出 PNG');
      }
    });

    test('paletteFor：seed 变化派生不同 mesh 色（不崩）', () {
      final tpl = _loadFixture('stacked-cards.json');
      final a = tpl.paletteFor(0);
      final b = tpl.paletteFor(7);
      expect(a.base, tpl.baseColor);
      expect(b.base, tpl.baseColor);
      expect(tpl.paletteFor(1, accent: const ui.Color(0xFF3366FF)).base, isNot(tpl.baseColor));
    });
  });
}

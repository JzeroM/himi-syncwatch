import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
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
        background: tpl.paletteFor(3),
      );
      expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      expect(bytes.length, greaterThan(1024));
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

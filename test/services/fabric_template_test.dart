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

      // 留空 → 回退模板原文（官方 fallback 同语义）。
      ds = tpl.toDrawables(primaryTitle: '', secondaryTitle: '');
      final texts2 = [for (final d in ds.whereType<CoverTextDrawable>()) d.text];
      expect(texts2, contains('剧集'), reason: '主标题留空保留原文');
      expect(texts2, contains('TV'), reason: '副标题留空保留原文');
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

    test('758 P10 微调：字号倍率 / 偏移 / 颜色覆盖生效', () {
      final tpl = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Textbox',
              'textVar': '{{primary_title}}',
              'text': '剧集',
              'left': 100,
              'top': 200,
              'width': 500,
              'height': 80,
              'fontSize': 60,
              'fill': '#ffffff',
            },
          ],
        },
      });
      final ds = tpl.toDrawables(
        primaryTitle: 'T',
        secondaryTitle: '',
        primaryStyle: const CoverTitleStyle(
          fontScale: 1.5,
          offset: ui.Offset(10, -20),
          color: ui.Color(0xFFFF0000),
        ),
      );
      final t = ds.whereType<CoverTextDrawable>().single;
      expect(t.fontSize, closeTo(90, 0.01), reason: '60 × 1.5');
      expect(t.left, closeTo(110, 0.01), reason: '左偏移 +10');
      expect(t.top, closeTo(180, 0.01), reason: '上偏移 -20');
      expect(t.color, const ui.Color(0xFFFF0000), reason: '颜色覆盖');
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

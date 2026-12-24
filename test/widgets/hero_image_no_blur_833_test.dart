import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';
import 'package:himi_syncwatch/widgets/home_hero_carousel.dart';

/// 833：轮播图去除两层「先模糊」——701 blur-up（先模糊后渐清晰）与
/// 820 渐进（先小图后大图），**仅限轮播**（用户拍板）。
///
/// 锁死语义：
/// 1. `embyHeroImageBuilder`（Emby 模式轮播）：progressive=false +
///    fadeInDuration=Duration.zero；
/// 2. `EmbyImageBlurUp` 收到 `Duration.zero`：网络帧到达直接清晰，
///    不闪一帧模糊（ImageFiltered 不出现、占位不残留）；
/// 3. 全站其它 `EmbyImage` 两层机制**原样保留**（默认 progressive=true、
///    fadeInDuration=250ms）——拍板只动轮播；
/// 4. 源码守卫：TMDB/TV 轮播 `_heroImage` 同款关闭。

/// 同步造一张真实 `ui.Image`（不依赖异步解码管线）。
ui.Image _makeImage() {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 2, 2), Paint()..color = Colors.red);
  return recorder.endRecording().toImageSync(2, 2);
}

/// 可控图片源：测试手动 `emit` 发射首帧（异步到达）。
class _FakeImage extends ImageProvider<_FakeImage> {
  final Completer<ImageInfo> completer = Completer<ImageInfo>();

  void emit(ui.Image image) {
    if (!completer.isCompleted) {
      completer.complete(ImageInfo(image: image));
    }
  }

  @override
  Future<_FakeImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_FakeImage>(this);

  @override
  ImageStreamCompleter loadImage(_FakeImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(completer.future);
}

Widget _host(Widget child) {
  return ProviderScope(
    child: MaterialApp(
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  group('833 轮播 builder 关闭两层先模糊', () {
    test('embyHeroImageBuilder：progressive=false + 零时长（直接清晰）', () {
      final w = embyHeroImageBuilder('https://emby/x?maxWidth=280&quality=85');
      final img = w as EmbyImage;
      expect(img.progressive, isFalse,
          reason: '832/833 拍板：轮播不走先小图后大图（关 820）');
      expect(img.fadeInDuration, Duration.zero,
          reason: '轮播不走 blur-up 先模糊后渐清晰（关 701）');
    });

    test('全站 EmbyImage 默认两层机制原样保留（拍板只动轮播）', () {
      const img = EmbyImage(url: 'https://emby/x?maxWidth=280');
      expect(img.progressive, isTrue, reason: '820 渐进默认开（列表/海报照旧）');
      expect(img.fadeInDuration, const Duration(milliseconds: 250),
          reason: '701 blur-up 默认开（列表/海报照旧）');
    });

    testWidgets('EmbyImageBlurUp Duration.zero：网络帧到达直接清晰（不闪模糊）',
        (tester) async {
      final fake = _FakeImage();
      await tester.pumpWidget(_host(
        EmbyImageBlurUp(
          image: fake,
          width: 100,
          height: 150,
          duration: Duration.zero, // 轮播关 blur-up 的显式开关
          placeholder: const Text('占位'),
          errorWidget: const Text('失败'),
        ),
      ));
      // 加载中：静态占位。
      expect(find.text('占位'), findsOneWidget);

      fake.emit(_makeImage());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(ImageFiltered), findsNothing,
          reason: '零时长不起模糊过渡（原实现会闪一帧 σ6 模糊）');
      expect(find.text('占位'), findsNothing, reason: '占位已被清晰图替换');
      expect(find.byType(Image), findsOneWidget, reason: '直接显示清晰图');
    });

    testWidgets('对照组：非零时长仍走 blur-up（全站行为不受影响）',
        (tester) async {
      final fake = _FakeImage();
      await tester.pumpWidget(_host(
        EmbyImageBlurUp(
          image: fake,
          width: 100,
          height: 150,
          duration: const Duration(milliseconds: 300),
          placeholder: const Text('占位'),
          errorWidget: const Text('失败'),
        ),
      ));

      fake.emit(_makeImage());
      await tester.pump();
      // 过渡中：模糊层存在。
      expect(find.byType(ImageFiltered), findsOneWidget,
          reason: '701 blur-up 对非零时长照旧生效');
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(ImageFiltered), findsNothing, reason: '落定零开销');
    });
  });

  group('源码守卫（TMDB/TV 轮播同款）', () {
    String read(String path) => _io(path);

    test('tmdb_home_view._heroImage 关闭两层先模糊', () {
      final code = read('lib/screens/home/tmdb_home_view.dart');
      expect(code, contains('progressive: false'),
          reason: 'TMDB/TV 轮播也按拍板去掉 820 渐进');
      expect(code, contains('fadeInDuration: Duration.zero'),
          reason: 'TMDB/TV 轮播也去掉 701 blur-up');
    });

    test('embyHeroImageBuilder 关闭两层先模糊', () {
      final code = read('lib/widgets/home_hero_carousel.dart');
      expect(code, contains('progressive: false'));
      expect(code, contains('fadeInDuration: Duration.zero'));
    });
  });
}

String _io(String path) => File(path).readAsStringSync();

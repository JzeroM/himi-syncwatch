import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';

/// 同步造一张真实 `ui.Image`（测试不依赖异步解码管线）。
ui.Image _makeImage() {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 2, 2), Paint()..color = Colors.red);
  return recorder.endRecording().toImageSync(2, 2);
}

/// 可控图片源：由测试手动 `emit` 发射帧（首帧异步 → 走 blur-up 过渡）。
class _FakeImage extends ImageProvider<_FakeImage> {
  _FakeImage({this.never = false});

  /// true = 永不完成（验证加载中占位）。
  final bool never;
  final Completer<ImageInfo> completer = Completer<ImageInfo>();

  /// 发射首帧（模拟异步加载完成）。
  void emit(ui.Image image) {
    if (!never && !completer.isCompleted) {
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

/// 同步直出图片源（模拟 ImageCache 命中）。
class _SyncImage extends ImageProvider<_SyncImage> {
  _SyncImage(this.image);

  final ui.Image image;

  @override
  Future<_SyncImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_SyncImage>(this);

  @override
  ImageStreamCompleter loadImage(_SyncImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(
        SynchronousFuture<ImageInfo>(ImageInfo(image: image)),
      );
}

Widget _host(Widget child, {bool disableAnimations = false}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

EmbyImageBlurUp _blurUp(ImageProvider image) {
  return EmbyImageBlurUp(
    image: image,
    width: 100,
    height: 150,
    placeholder: const Text('占位'),
    errorWidget: const Text('失败'),
    duration: const Duration(milliseconds: 300),
    blurSigma: 6,
  );
}

void main() {
  group('EmbyImageBlurUp blur-up 渐清晰（701）', () {
    testWidgets('加载中显示静态占位（不阻塞首帧、无动画）', (tester) async {
      await tester.pumpWidget(_host(_blurUp(_FakeImage(never: true))));
      await tester.pump();
      expect(find.text('占位'), findsOneWidget, reason: '加载中占位');
      expect(find.byType(Opacity), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.text('失败'), findsNothing);
    });

    testWidgets('加载完成 blur-up：模糊+淡入渐清晰，落定零开销', (tester) async {
      final image = _makeImage();
      addTearDown(image.dispose);
      final provider = _FakeImage();

      await tester.pumpWidget(_host(_blurUp(provider)));
      await tester.pump();
      expect(find.text('占位'), findsOneWidget);

      provider.emit(image);
      await tester.pump(); // 帧到达（微任务落定）
      await tester.pump(const Duration(milliseconds: 16)); // 过渡启动
      // 过渡中：模糊滤镜 + 淡入未满。
      expect(find.byType(ImageFiltered), findsOneWidget,
          reason: '首帧就绪后进入 blur-up 过渡');
      final opacity = tester.widget<Opacity>(find.byType(Opacity));
      expect(opacity.opacity, lessThan(1.0), reason: '淡入未满');

      await tester.pumpAndSettle();
      // 落定：无滤镜、无 Opacity 包裹（清晰直出，零开销）。
      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.byType(Opacity), findsNothing);
      expect(find.text('占位'), findsNothing);
    });

    testWidgets('同步直出（缓存命中）：零过渡零开销', (tester) async {
      final image = _makeImage();
      addTearDown(image.dispose);

      await tester.pumpWidget(_host(_blurUp(_SyncImage(image))));
      await tester.pump();
      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.byType(Opacity), findsNothing);
      expect(find.text('占位'), findsNothing, reason: '缓存命中不闪占位');
    });

    testWidgets('减少动画：直接清晰（无 blur-up 过渡）', (tester) async {
      final image = _makeImage();
      addTearDown(image.dispose);
      final provider = _FakeImage();

      await tester.pumpWidget(_host(
        _blurUp(provider),
        disableAnimations: true,
      ));
      provider.emit(image);
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        expect(find.byType(ImageFiltered), findsNothing,
            reason: '减少动画不做 blur-up');
      }
      expect(find.byType(Opacity), findsNothing);
      expect(find.text('占位'), findsNothing);
    });

    testWidgets('加载失败保持兜底', (tester) async {
      await tester.pumpWidget(_host(
        _blurUp(MemoryImage(Uint8List.fromList(const [1, 2, 3, 4]))),
      ));
      await tester.pumpAndSettle();
      expect(find.text('失败'), findsOneWidget, reason: '解码失败走兜底');
    });
  });

  group('EmbyImage 接入 blur-up（701）', () {
    Widget embyHost(EmbyImage image) => ProviderScope(
          child: MaterialApp(home: Scaffold(body: Center(child: image))),
        );

    testWidgets('url 为空：立即兜底（既有行为）', (tester) async {
      await tester.pumpWidget(embyHost(const EmbyImage(url: null)));
      expect(find.byIcon(Icons.movie), findsOneWidget);

      await tester.pumpWidget(embyHost(const EmbyImage(url: '')));
      expect(find.byIcon(Icons.movie), findsOneWidget);
    });

    testWidgets('自定义占位/兜底透传（既有行为）', (tester) async {
      await tester.pumpWidget(embyHost(const EmbyImage(
        url: null,
        errorWidget: Text('自定义兜底'),
      )));
      expect(find.text('自定义兜底'), findsOneWidget);
    });

    testWidgets('URL 非空：走 blur-up 管线 + cacheWidth 解码目标宽',
        (tester) async {
      await tester.pumpWidget(embyHost(const EmbyImage(
        url: 'https://example.invalid/poster.jpg',
        cacheWidth: 100,
        placeholder: Text('占位'),
        errorWidget: Text('失败'),
      )));
      await tester.pump();

      expect(find.byType(EmbyImageBlurUp), findsOneWidget, reason: '接 blur-up');
      expect(find.text('占位'), findsOneWidget, reason: '加载中占位保持');
      final blurUp = tester.widget<EmbyImageBlurUp>(find.byType(EmbyImageBlurUp));
      expect(blurUp.errorWidget, isA<Text>(), reason: '失败兜底透传');
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<ResizeImage>(), reason: '按 cacheWidth 解码');
    });
  });
}

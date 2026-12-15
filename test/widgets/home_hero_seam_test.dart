import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/home_hero_carousel.dart';

/// 793：首页轮播与内容交界处「白色漏光一条线 + 分层感」回归测试。
///
/// 真因：`_HeroSlide` 的 `ShaderMask(BlendMode.dstIn)` 底部渐隐遮罩只在自身
/// `maskRect`（hero 盒子）内生效，而 786 加的 Ken Burns `Transform.scale`
/// （1.0→1.04）会把原图画到盒子之外——溢出条带不受遮罩，交界处露出未渐隐
/// 原图亮边；分数像素高度/滚动偏移下遮罩底边还会漏 1 行。
///
/// 修复：`HeroFadeMask` 采用**外层 ClipRect（ShaderMask 层之外）+ 内层
/// ClipRect（ShaderMask 之内、包住缩放子层）**双裁剪。
void main() {
  const bright = Color(0xFFEEEEEE);
  const dark = Color(0xFF14171C);

  Widget wrapCarousel({
    required PageController controller,
    required double height,
  }) {
    return MaterialApp(
      home: ColoredBox(
        color: dark,
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 390,
            child: HomeHeroCarousel(
              items: [
                HomeHeroItem(title: '影片', imageUrl: 'https://a/x.jpg'),
              ],
              controller: controller,
              height: height,
              onPageChanged: (_) {},
              imageBuilder: (url,
                      {BoxFit fit = BoxFit.cover,
                      int? cacheWidth,
                      bool transparent = false,
                      Widget? errorWidget,
                      FilterQuality filterQuality = FilterQuality.low}) =>
                  const ColoredBox(color: bright),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('结构守卫：HeroFadeMask 外层+内层都有 ClipRect 包住 ShaderMask',
      (tester) async {
    final controller = PageController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      wrapCarousel(controller: controller, height: 300),
    );
    await tester.pump();

    expect(find.byType(HeroFadeMask), findsOneWidget,
        reason: '_HeroSlide 必须经 HeroFadeMask 挂载渐隐层');
    final shaderMask = find.byType(ShaderMask);
    expect(shaderMask, findsOneWidget);

    // 外层：ShaderMask 的祖先里有 HeroFadeMask 的 ClipRect。
    final heroFade = find.byType(HeroFadeMask);
    expect(
      find.descendant(of: heroFade, matching: find.byType(ClipRect)),
      findsNWidgets(2),
      reason: '外层 ClipRect（包 ShaderMask 层）+ 内层 ClipRect（包缩放子层）',
    );
    final outerClip = find
        .descendant(of: heroFade, matching: find.byType(ClipRect))
        .first;
    expect(
      find.descendant(of: outerClip, matching: shaderMask),
      findsOneWidget,
      reason: '外层 ClipRect 必须在 ShaderMask 之外',
    );

    // 内层：ShaderMask 里面也有一层 ClipRect 包住子层。
    expect(
      find.descendant(of: shaderMask, matching: find.byType(ClipRect)),
      findsOneWidget,
      reason: '内层 ClipRect 必须在 ShaderMask 之内包住缩放子层',
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('底边守卫（794）：内容只画到 hero 高度 - bottomGuard，遮罩底行无内容',
      (tester) async {
    expect(HeroFadeMask.bottomGuard, greaterThanOrEqualTo(2),
        reason: '底边守卫至少 2 逻辑像素（≥1 物理像素取整偏差）');

    const h = 300.0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 390,
            height: h,
            child: Stack(
              fit: StackFit.expand,
              children: [
                HeroFadeMask(
                  child: Transform.scale(
                    scale: 1.04,
                    child: const ColoredBox(color: bright),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final shaderMask = find.byType(ShaderMask);
    expect(tester.getSize(shaderMask).height, h,
        reason: 'ShaderMask 盒子仍是完整 hero 高度（渐隐梯度按全高算）');

    final guard = find.byKey(const ValueKey('heroFadeBottomGuard'));
    expect(guard, findsOneWidget);
    final padding = tester.widget<Padding>(guard);
    expect(padding.padding, const EdgeInsets.only(bottom: HeroFadeMask.bottomGuard));
    expect(tester.getSize(guard).height, h);

    final clipped = find.byKey(const ValueKey('heroFadeClippedContent'));
    expect(clipped, findsOneWidget);
    expect(find.ancestor(of: clipped, matching: shaderMask), findsOneWidget,
        reason: '内层 ClipRect 在 ShaderMask 之内');
    expect(tester.getSize(clipped).height, h - HeroFadeMask.bottomGuard,
        reason: '缩放/平移内容只画到 hero 高度 - bottomGuard，遮罩底行留空');

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('像素守卫：缩放的渐隐图不向 hero 底边外漏亮线（dpr 2.75 / 分数偏移）',
      (tester) async {
    const dpr = 2.75;
    await tester.binding.setSurfaceSize(const Size(390, 844));
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = const Size(390 * dpr, 844 * dpr);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
      tester.binding.setSurfaceSize(null);
    });

    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final renderKey = GlobalKey();
    const heroH = 526.5;

    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: renderKey,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: dark),
              ListView.builder(
                controller: scroll,
                itemCount: 6,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return RepaintBoundary(
                      child: SizedBox(
                        height: heroH,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // 模拟 Ken Burns 拉满 1.04 的缩放子层。
                            HeroFadeMask(
                              child: Transform.scale(
                                scale: 1.04,
                                child: const ColoredBox(color: bright),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  return RepaintBoundary(
                    child: SizedBox(
                      height: 120,
                      child: Center(child: Text('row $index')),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final boundary = renderKey.currentContext!.findRenderObject()
        as RenderRepaintBoundary;

    for (final offset in [0.0, 1.0, 10.3, 50.7, 100.0]) {
      scroll.jumpTo(offset);
      await tester.pump();
      final image =
          (await tester.runAsync(() => boundary.toImage(pixelRatio: dpr)))!;
      final data = (await tester.runAsync(() async {
        final b = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        return b!.buffer.asUint8List();
      }))!;
      final width = image.width;
      final height = image.height;
      final heroBottom = (heroH - offset) * dpr;

      // 扫 hero 底边上下各 4 物理像素行：不允许出现「未渐隐原图」亮行。
      // 背景 ≈ 20；漏光行会是接近 238 的原图亮度。
      var maxRowBrightness = 0;
      var maxRowY = -1;
      for (var y = heroBottom.floor() - 4;
          y <= heroBottom.floor() + 4;
          y++) {
        if (y < 0 || y >= height) continue;
        for (var x = 0; x < width; x += 7) {
          final v = data[(y * width + x) * 4];
          if (v > maxRowBrightness) {
            maxRowBrightness = v;
            maxRowY = y;
          }
        }
      }
      expect(
        maxRowBrightness,
        lessThan(60),
        reason: 'offset=$offset 时 hero 底边 y=$maxRowY 出现漏光行 '
            '(亮度=$maxRowBrightness，背景≈20，未渐隐原图≈238)',
      );
      image.dispose();
    }

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('真实 HomeHeroCarousel：Ken Burns 满 1.04 后底边无亮线（dpr 2.75）',
      (tester) async {
    const dpr = 2.75;
    await tester.binding.setSurfaceSize(const Size(390, 844));
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = const Size(390 * dpr, 844 * dpr);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
      tester.binding.setSurfaceSize(null);
    });

    final pageController = PageController();
    final scroll = ScrollController();
    addTearDown(pageController.dispose);
    addTearDown(scroll.dispose);
    final renderKey = GlobalKey();
    const heroH = 526.5;

    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: renderKey,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: dark),
              ListView.builder(
                controller: scroll,
                itemCount: 6,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return RepaintBoundary(
                      child: HomeHeroCarousel(
                        items: [
                          HomeHeroItem(
                              title: '影片', imageUrl: 'https://a/x.jpg'),
                        ],
                        controller: pageController,
                        height: heroH,
                        onPageChanged: (_) {},
                        imageBuilder: (url,
                                {BoxFit fit = BoxFit.cover,
                                int? cacheWidth,
                                bool transparent = false,
                                Widget? errorWidget,
                                FilterQuality filterQuality =
                                    FilterQuality.low}) =>
                            const ColoredBox(color: bright),
                      ),
                    );
                  }
                  return RepaintBoundary(
                    child: SizedBox(
                      height: 120,
                      child: Center(child: Text('row $index')),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    // 推进到 Ken Burns 缩放 1.04 满档（间隔 8s + 缓冲）。
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    final boundary = renderKey.currentContext!.findRenderObject()
        as RenderRepaintBoundary;
    for (final offset in [1.0, 10.3, 50.7, 100.0]) {
      scroll.jumpTo(offset);
      await tester.pump();
      final image =
          (await tester.runAsync(() => boundary.toImage(pixelRatio: dpr)))!;
      final data = (await tester.runAsync(() async {
        final b = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        return b!.buffer.asUint8List();
      }))!;
      final width = image.width;
      final height = image.height;
      final heroBottom = (heroH - offset) * dpr;

      var maxRowBrightness = 0;
      for (var y = heroBottom.floor() - 4;
          y <= heroBottom.floor() + 4;
          y++) {
        if (y < 0 || y >= height) continue;
        for (var x = 0; x < width; x += 7) {
          final v = data[(y * width + x) * 4];
          if (v > maxRowBrightness) maxRowBrightness = v;
        }
      }
      expect(maxRowBrightness, lessThan(90),
          reason: 'offset=$offset 轮播底边出现漏光行（亮度=$maxRowBrightness）');
      image.dispose();
    }

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}

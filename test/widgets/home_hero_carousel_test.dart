import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/home_hero_carousel.dart';

HomeHeroItem _item(String id) => HomeHeroItem(title: '影片$id', payload: id);

Future<void> _pump(
  WidgetTester tester,
  PageController controller, {
  required List<HomeHeroItem> items,
  void Function(HomeHeroItem)? onTap,
  ValueChanged<int>? onPageChanged,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: HomeHeroCarousel(
            items: items,
            controller: controller,
            height: 300,
            onTap: onTap,
            onPageChanged: onPageChanged ?? (_) {},
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('渲染多页 + 页码点，满 8 秒自动切页（792 全平台 8s）', (tester) async {
    final controller = PageController();
    addTearDown(controller.dispose);
    await _pump(tester, controller,
        items: [_item('1'), _item('2'), _item('3')]);

    expect(controller.page, 0);
    await tester.pump(const Duration(seconds: 8));
    // 836（方案 D）：自动切换走 800ms 叠化，结束才 jump 到下一页。
    await tester.pump(const Duration(milliseconds: 400));
    expect(controller.page, 0, reason: '叠化中尚未跳到下一页');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(controller.page, 1);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('末页满 8 秒回卷到首页（792 全平台 8s）', (tester) async {
    final controller = PageController();
    addTearDown(controller.dispose);
    await _pump(tester, controller, items: [_item('1'), _item('2')]);

    controller.jumpToPage(1);
    await tester.pump();
    expect(controller.page, 1);

    await tester.pump(const Duration(seconds: 8));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();
    expect(controller.page, 0, reason: '末页应回卷首页');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('点击当前页回调对应条目', (tester) async {
    final controller = PageController();
    addTearDown(controller.dispose);
    HomeHeroItem? tapped;
    await _pump(
      tester,
      controller,
      items: [_item('1'), _item('2')],
      onTap: (item) => tapped = item,
    );

    await tester.tap(find.byType(PageView));
    await tester.pump();
    expect(tapped?.payload, '1');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('销毁后无悬挂定时器', (tester) async {
    final controller = PageController();
    await _pump(tester, controller, items: [_item('1'), _item('2')]);
    // 卸载组件 → dispose 取消 timer；若未取消，测试结束会报 pending timer
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    controller.dispose();
  });

  group('接缝无缝（v1.2.15 去首页分隔线）', () {
    test('清晰图底部渐隐：终点透明（溶解进同源虚化层）', () {
      const g = HomeHeroCarousel.imageFadeGradient;
      expect(g.colors.first, Colors.white, reason: '顶部保持清晰');
      expect(g.colors.last, Colors.transparent, reason: '底边须完全渐隐');
      expect(g.stops, isNotNull);
      expect(g.stops!.last, 1.0);
      expect(g.stops![0], 0.0);
      // 803：亮暗统一四停靠曲线——62% 前全清晰，80% 后加速淡完。
      expect(g.stops, orderedEquals(<double>[0.0, 0.62, 0.80, 1.0]),
          reason: '803 hero 渐隐统一：62% 起、80% 后加速淡出（两页单源）');
    });

    test('过渡 = 渐隐带 803 统一曲线（0.62）/接缝/压暗罩锁', () {
      expect(HomeHeroCarousel.imageFadeGradient.stops,
          orderedEquals(<double>[0.0, 0.62, 0.80, 1.0]));
      expect(HomeHeroBackground.seamFadeGradient.stops,
          orderedEquals(<double>[0.0, 0.5, 0.73, 1.0]),
          reason: '接缝镜像层渐隐（v1.2.16）保持原样');
      expect(HomeHeroCarousel.scrimGradient.stops,
          orderedEquals(<double>[0.0, 0.45, 0.70, 0.84, 1.0]),
          reason: '761 hero 观感统一：压暗罩 ~45% 折中档（两页同源）');
    });

    test('压暗罩底边归零：接缝暗度完全由背景蒙罩提供，无叠加台阶', () {
      const g = HomeHeroCarousel.scrimGradient;
      expect(g.colors.last, Colors.transparent,
          reason: '底边若保留暗度会与背景蒙罩叠成台阶（分割线根因）');
      expect(g.colors.last.a, 0.0);
      expect(g.stops!.last, 1.0);
      expect(g.colors[2], const Color(0x99000000), reason: '762：文字区 60% 压暗（回调）');
      expect(g.colors[3], const Color(0x99000000));
      expect(g.stops![3], 0.84, reason: '0.84 前保持台面，仅末段渐隐');
    });

    test('轻微投影补偿：文字与圆点可从压暗罩常量取用', () {
      expect(HomeHeroCarousel.lightTextShadows, isNotEmpty);
      expect(HomeHeroCarousel.lightTextShadows.first.blurRadius,
          lessThanOrEqualTo(6));
    });

    test('先增后收敛：峰值后无反向回升（不产生暗带）', () {
      const g = HomeHeroCarousel.scrimGradient;
      final alphas = g.colors.map((c) => c.a).toList();
      var peak = 0;
      for (var i = 1; i < alphas.length; i++) {
        if (alphas[i] > alphas[peak]) peak = i;
      }
      for (var i = 1; i <= peak; i++) {
        expect(alphas[i], greaterThanOrEqualTo(alphas[i - 1] - 1e-9),
            reason: '峰值前只能逐渐变深');
      }
      for (var i = peak + 1; i < alphas.length; i++) {
        expect(alphas[i], lessThanOrEqualTo(alphas[i - 1] + 1e-9),
            reason: '峰值后只能逐渐收敛（变亮），不能回弹');
      }
    });

    testWidgets('清晰图包有 ShaderMask（dstIn 底部渐隐）', (tester) async {
      final controller = PageController();
      // 698 N5-B：有图才有铺底/渐隐层——带图 fixture 验证真实意图。
      await _pump(tester, controller, items: [
        HomeHeroItem(
            title: '影片1',
            imageUrl: 'https://e/Items/1/Images/Primary?maxHeight=400&tag=a',
            payload: '1'),
        HomeHeroItem(
            title: '影片2',
            imageUrl: 'https://e/Items/2/Images/Primary?maxHeight=400&tag=b',
            payload: '2'),
      ]);
      final masks = tester
          .widgetList<ShaderMask>(find.byType(ShaderMask))
          .where((m) => m.blendMode == BlendMode.dstIn);
      expect(masks, isNotEmpty, reason: '清晰图须底部渐隐到透明');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      controller.dispose();
    });
  });
}

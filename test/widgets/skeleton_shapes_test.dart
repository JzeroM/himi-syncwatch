import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/continue_watching_card.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';
import 'package:himi_syncwatch/widgets/skeleton.dart';

Widget _host(Widget child, {bool disableAnimations = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

void main() {
  group('70X #3 骨架与真实卡片同形', () {
    testWidgets('海报卡骨架：图区 2:3（与 PosterCard 同比例）', (tester) async {
      await tester.pumpWidget(_host(const SkeletonPosterCard(width: 120)));
      await tester.pump();

      final box = tester.widget<SkeletonBox>(
        find.descendant(
          of: find.byType(SkeletonPosterCard),
          matching: find.byType(SkeletonBox),
        ).first,
      );
      final rect = tester.getRect(
        find.descendant(
          of: find.byType(SkeletonPosterCard),
          matching: find.byType(SkeletonBox),
        ).first,
      );
      expect(box.width, 120);
      expect(box.height, 120 * 1.5, reason: '海报图区 2:3');
      expect(rect.height / rect.width, closeTo(1.5, 0.01));
    });

    testWidgets('横卡骨架：图区 16:9（与继续观看横卡同比例）', (tester) async {
      await tester.pumpWidget(_host(const SkeletonWideCard(width: 200)));
      await tester.pump();

      final box = tester.widget<SkeletonBox>(
        find
            .descendant(
              of: find.byType(SkeletonWideCard),
              matching: find.byType(SkeletonBox),
            )
            .first,
      );
      expect(box.height, closeTo(200 * 9 / 16, 0.01), reason: '横卡图区 16:9');
      expect(
        SkeletonWideCard.heightFor(200),
        greaterThan(200 * 9 / 16),
        reason: '含文字区预留',
      );
    });

    testWidgets('圆形头像骨架：正方形 + 圆角=半径', (tester) async {
      await tester.pumpWidget(_host(const SkeletonAvatar(size: 48)));
      await tester.pump();

      final box = tester.widget<SkeletonBox>(find.byType(SkeletonBox));
      expect(box.width, 48);
      expect(box.height, 48, reason: '正方形');
      expect(box.borderRadius, 24, reason: '圆角=半径 → 圆形');
    });
  });

  group('802 骨架双主题 + 共享 ticker', () {
    test('双主题色板：暗=白系微光、亮=深灰蓝底（非纯白/非纯黑）', () {
      const dark = SkeletonPalette.dark;
      const light = SkeletonPalette.light;
      // 暗色沿用现状：8% 白底 / 15% 白微光。
      expect(dark.base, const Color(0x14FFFFFF));
      expect(dark.shimmer, const Color(0x26FFFFFF));
      // 亮色：10% 深灰蓝底（浅底可辨，不是纯白块）/ 20% 白微光。
      expect(light.base, const Color(0x1A26303C));
      expect(light.shimmer, const Color(0x33FFFFFF));
      expect(light.base.a, lessThan(0.2), reason: '仍半透，透出氛围底');
      expect(light.base.computeLuminance(),
          lessThan(dark.base.computeLuminance()),
          reason: '亮色骨架块比暗色更深（浅色谱上可辨）');
    });

    testWidgets('SkeletonPalette.of 随主题亮度切换', (tester) async {
      late SkeletonPalette seen;
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: Brightness.light),
        home: Builder(builder: (context) {
          seen = SkeletonPalette.of(context);
          return const SizedBox();
        }),
      ));
      await tester.pumpAndSettle();
      expect(seen.base, SkeletonPalette.light.base);

      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Builder(builder: (context) {
          seen = SkeletonPalette.of(context);
          return const SizedBox();
        }),
      ));
      // MaterialApp 的 AnimatedTheme 是补间——换主题要 settle 后才生效。
      await tester.pumpAndSettle();
      expect(seen.base, SkeletonPalette.dark.base);
    });

    testWidgets('亮/暗两套 token 各渲染一遍（底色随主题）', (tester) async {
      Future<Color> baseColor(Brightness brightness) async {
        await tester.pumpWidget(MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const Scaffold(body: SkeletonBox(width: 100, height: 20)),
        ));
        // 不用 pumpAndSettle：微光循环会让它永不 settle——定长推进走完
        // 主题补间（kThemeAnimationDuration 200ms）即可。
        await tester.pump(const Duration(milliseconds: 300));
        final deco = tester.widget<DecoratedBox>(find
            .descendant(
              of: find.byType(SkeletonBox),
              matching: find.byType(DecoratedBox),
            )
            .first);
        return (deco.decoration as BoxDecoration).color!;
      }

      final dark = await baseColor(Brightness.dark);
      expect(dark, SkeletonPalette.dark.base);
      final light = await baseColor(Brightness.light);
      expect(light, SkeletonPalette.light.base);
    });

    testWidgets('SkeletonScope：多块骨架共用单 ticker（引用计数）', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: SkeletonScope(
          child: Scaffold(
            body: Column(children: const [
              SkeletonBox(width: 50, height: 10),
              SkeletonBox(width: 50, height: 10),
              SkeletonBox(width: 50, height: 10),
            ]),
          ),
        ),
      ));
      await tester.pump();

      final scope =
          tester.state<SkeletonScopeState>(find.byType(SkeletonScope));
      expect(scope.debugClientCount, 3, reason: '3 块骨架都挂在共享 ticker 上');
      for (final state in tester
          .widgetList<SkeletonBox>(find.byType(SkeletonBox))
          .map((w) => tester.state<SkeletonBoxState>(find.byWidget(w)))) {
        expect(state.usesSharedTicker, isTrue, reason: '不各建 ticker');
      }
      // ticker 在跑（骨架可见）。
      expect(scope.shimmer.isAnimating, isTrue);

      // 卸载全部骨架 → ticker 停（不空转）。
      await tester.pumpWidget(MaterialApp(
        home: SkeletonScope(child: Scaffold(body: SizedBox())),
      ));
      await tester.pump();
      expect(scope.debugClientCount, 0);
      expect(scope.shimmer.isAnimating, isFalse,
          reason: '无骨架可见时动画停止');
    });

    testWidgets('无 SkeletonScope 时自建 ticker 兜底（组件独立可用）', (tester) async {
      await tester.pumpWidget(_host(const SkeletonBox(width: 100, height: 20)));
      await tester.pump();
      final state = tester.state<SkeletonBoxState>(find.byType(SkeletonBox));
      expect(state.usesSharedTicker, isFalse);
      expect(
        find.descendant(
          of: find.byType(SkeletonBox),
          matching: find.byType(AnimatedBuilder),
        ),
        findsOneWidget,
        reason: '兜底 ticker 照常微光（修复：首次依赖时 scope 同为 null 也必须建）',
      );
    });

    test('骨架尺寸与真实卡片同源公式', () {
      // 海报卡总高 = PosterCard.heightFor（2:3 图 + 54 文字区）。
      expect(PosterCard.heightFor(120), 120 * 1.5 + PosterCard.textReservedHeight);
      // 横卡总高 = 16:9 图 + 继续观看文字区。
      expect(SkeletonWideCard.heightFor(200),
          200 * 9 / 16 + ContinueWatchingCard.textReservedHeight);
    });

    test('页面加载态骨架接入守卫（不再整屏转圈）', () {
      final home = File('lib/screens/home/home_screen.dart').readAsStringSync();
      expect(home, contains('_HomeSkeleton'), reason: '首页加载态走骨架');
      expect(home, isNot(contains('Center(child: CircularProgressIndicator())')),
          reason: '首页不再整屏转圈');
      final detail =
          File('lib/screens/detail/detail_screen.dart').readAsStringSync();
      expect(detail, contains('SkeletonDetail()'), reason: '详情加载态走骨架');
      final grid =
          File('lib/screens/tmdb/tmdb_grid_screen.dart').readAsStringSync();
      expect(grid, contains('SkeletonPosterGrid('), reason: 'TMDB 网格走骨架');
      final tmdbHome =
          File('lib/screens/home/tmdb_home_view.dart').readAsStringSync();
      expect(tmdbHome, contains('SkeletonHero'), reason: 'TMDB hero 占位走骨架');
      expect(tmdbHome, contains('_TmdbHomeSkeleton'), reason: 'TMDB 首页整页骨架');
    });
  });

  group('闪烁节奏统一', () {
    test('所有骨架共用同一微光周期', () {
      expect(
        SkeletonBox.shimmerDuration,
        const Duration(milliseconds: 1400),
        reason: '统一节奏 token',
      );
    });

    testWidgets('减少动画时微光停止（静态灰块）', (tester) async {
      await tester.pumpWidget(_host(
        const SkeletonBox(width: 100, height: 20),
        disableAnimations: true,
      ));
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(SkeletonBox),
          matching: find.byType(AnimatedBuilder),
        ),
        findsNothing,
        reason: '减少动画 → 无微光动画',
      );
      await tester.pumpAndSettle();
      expect(find.byType(SkeletonBox), findsOneWidget);
    });
  });
}

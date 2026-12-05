import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

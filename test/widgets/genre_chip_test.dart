import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/detail/detail_screen.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';

import '../helpers/test_fakes.dart';

Widget _host({required VoidCallback onTap}) {
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith((ref) => FakeSettingsNotifier()),
    ],
  );
  addTearDown(container.dispose);
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      home: Scaffold(
        body: Center(
          child: GenreChip(label: '动画', onTap: onTap),
        ),
      ),
    ),
  );
}

void main() {
  group('70X #5 详情页类型 Chip', () {
    testWidgets('玻璃小 Chip：类型文字 + 玻璃壳', (tester) async {
      await tester.pumpWidget(_host(onTap: () {}));
      await tester.pumpAndSettle();

      expect(find.text('动画'), findsOneWidget);
      expect(
        find.ancestor(of: find.text('动画'), matching: find.byType(GlassContainer)),
        findsOneWidget,
        reason: 'Chip 复用玻璃胶囊壳',
      );
    });

    testWidgets('点击触发跳分类筛选回调', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(_host(onTap: () => tapped++));
      await tester.pumpAndSettle();

      await tester.tap(find.text('动画'));
      await tester.pump();
      expect(tapped, 1);
    });

    testWidgets('无回调时仍可渲染（不可点但不崩）', (tester) async {
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => FakeSettingsNotifier()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: Center(child: GenreChip(label: '剧情'))),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('剧情'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';

import '../../helpers/test_fakes.dart';

/// 701 D：分组精修（组标题图标 + 微层次）。
void main() {
  group('D：分组精修', () {
    testWidgets('SettingsGroupCard 组标题带图标（图标 + 标题同排）', (tester) async {
      // GlassContainer 是 ConsumerWidget，需要 settingsProvider。
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => FakeSettingsNotifier()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: ListView(
                children: const [
                  SettingsGroupCard(
                    icon: Icons.tune_outlined,
                    title: '示例分组',
                    children: [SettingsRow(title: '行', subtitle: '说明')],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('示例分组'), findsOneWidget);
      expect(find.byIcon(Icons.tune_outlined), findsOneWidget,
          reason: '组标题图标');
      // 组标题微层次：12px / w700（比正文副色亮一档）。
      final title = tester.widget<Text>(find.text('示例分组'));
      expect(title.style?.fontSize, 12);
      expect(title.style?.fontWeight, FontWeight.w700);
    });
  });
}

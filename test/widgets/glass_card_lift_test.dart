import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/test_fakes.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/services/ambient_palette.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';

void main() {
  Future<void> pumpGlass(WidgetTester tester,
      {required bool popup, bool glassUi = true}) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsProvider
            .overrideWith((ref) => FakeSettingsNotifier(AppSettings(glassUi: glassUi))),
      ],
      child: MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Scaffold(
          body: GlassContainer(
            popup: popup,
            padding: const EdgeInsets.all(8),
            child: const SizedBox(width: 40, height: 40),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  bool hasVeil(WidgetTester tester) => tester
      .widgetList<DecoratedBox>(find.byType(DecoratedBox))
      .any((box) =>
          box.decoration is BoxDecoration &&
          (box.decoration as BoxDecoration).color == kCardLiftVeil);

  for (final glassUi in [true, false]) {
    testWidgets('规格 3：非弹层玻璃面叠 kCardLiftVeil 白纱（glassUi=$glassUi）',
        (tester) async {
      await pumpGlass(tester, popup: false, glassUi: glassUi);
      expect(hasVeil(tester), isTrue,
          reason: '卡片浮起——白纱净提亮明度 +4~6%（玻璃/降级态一致）');
      expect((kCardLiftVeil.a * 255.0).round(), 0x0F,
          reason: '6% 白纱（净提亮约 +4~6% 明度）');
    });
  }

  testWidgets('弹层深底不加白纱（587 深色磨砂保持）', (tester) async {
    await pumpGlass(tester, popup: true);
    expect(hasVeil(tester), isFalse);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/settings_screen.dart';

import '../helpers/test_fakes.dart';

/// 721：设置页顶栏三段式守卫——HIMI（主题色）/ 设置（白）/ — SETTINGS —
/// （主题色 + 两侧细线）；TV 版不改（拍板）。
Widget _wrap(AppSettings settings) => ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => FakeSettingsNotifier(settings)),
      ],
      child: MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: const SettingsScreen(),
      ),
    );

void main() {
  group('721 设置页顶栏（非 TV）', () {
    testWidgets('两段式：设置（白）/ SETTINGS（主题色）+ 两条侧细线，无 HIMI',
        (tester) async {
      await tester.pumpWidget(_wrap(const AppSettings()));
      await tester.pumpAndSettle();

      expect(find.text('HIMI'), findsNothing, reason: '722 拍板去掉 HIMI');
      expect(find.text('设置'), findsOneWidget);
      expect(find.text('SETTINGS'), findsOneWidget);
      // 两条侧细线（白 30% ColoredBox；页面其他 ColoredBox 不计）。
      final lines = tester
          .widgetList<ColoredBox>(find.byType(ColoredBox))
          .where((w) => w.color == Colors.white30);
      expect(lines.length, 2, reason: '副题两侧应各有一条细线');
    });

    testWidgets('SETTINGS 字色跟随主题色（拍板），设置为白',
        (tester) async {
      const themeValue = 0xFFAA55FF;
      await tester.pumpWidget(_wrap(const AppSettings(themeColor: themeValue)));
      await tester.pumpAndSettle();

      Color? colorOf(String t) => tester
          .widget<Text>(find.text(t))
          .style
          ?.color;

      expect(colorOf('SETTINGS'), const Color(themeValue),
          reason: '副题必须跟主题色');
      expect(colorOf('设置'), Colors.white);
    });

    testWidgets('未设主题色时 SETTINGS 回退薄荷绿', (tester) async {
      await tester.pumpWidget(_wrap(const AppSettings()));
      await tester.pumpAndSettle();

      final settings = tester.widget<Text>(find.text('SETTINGS')).style?.color;
      expect(settings, UiTokens.navFallbackAccent);
    });
  });

  group('721 TV 版不改', () {
    testWidgets('TV 模式仍是旧顶栏（单标题、无三段式）', (tester) async {
      await tester.pumpWidget(_wrap(const AppSettings(tvMode: true)));
      await tester.pumpAndSettle();

      expect(find.text('设置'), findsOneWidget);
      expect(find.text('HIMI'), findsNothing);
      expect(find.text('SETTINGS'), findsNothing);
    });
  });
}

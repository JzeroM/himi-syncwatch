import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/appearance_settings_screen.dart';

import '../helpers/test_fakes.dart';

void main() {
  test('755 默认主题色 = 紫色（单一来源）', () {
    expect(UiTokens.defaultThemeColor, const Color(0xFF8B5CF6));
    expect(UiTokens.navFallbackAccent, UiTokens.defaultThemeColor,
        reason: '导航回退色与默认主题色同源');
    expect(UiTokens.navAccent(null), const Color(0xFF8B5CF6));
    expect(UiTokens.navAccent(0xFF123456), const Color(0xFF123456),
        reason: '显式主题色优先');
  });

  testWidgets('755 主题色副标题改写 + 默认紫色预览', (tester) async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
            (ref) => FakeSettingsNotifier(const AppSettings())),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: AppearanceSettingsScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('自定义首页与底部导航的背景渐变，默认紫色，可自选颜色'),
        findsOneWidget);
    expect(find.text('默认紫色'), findsOneWidget, reason: '预览标签');
    expect(find.byKey(const ValueKey('themeColorDefault')), findsOneWidget);
  });
}

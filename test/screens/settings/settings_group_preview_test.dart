import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';
import 'package:himi_syncwatch/screens/settings/settings_screen.dart';

import '../../helpers/test_fakes.dart';

/// 701 D/E：分组精修（组标题图标 + 微层次）与主页入口预览（当前值胶囊）。
void main() {
  Future<ProviderContainer> pumpHome(
    WidgetTester tester, {
    AppSettings initial = const AppSettings(),
  }) async {
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => FakeSettingsNotifier(initial)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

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

  group('E：主页入口预览（能取到什么取什么）', () {
    testWidgets('外观/播放器/通用/实验性显示当前值预览胶囊', (tester) async {
      await pumpHome(
        tester,
        initial: const AppSettings(
          themeColor: 0xFF22D3EE,
          showSyncDebug: true,
        ),
      );

      expect(find.text('自定义主题色'), findsOneWidget, reason: '主题色小色块行');
      expect(find.text('默认主题色'), findsNothing);
      expect(find.textContaining('默认引擎'), findsOneWidget,
          reason: '当前默认引擎名');
      expect(find.textContaining('缓冲上限'), findsOneWidget,
          reason: '当前缓存（缓冲）上限');
      expect(find.text('TV 模式已关'), findsOneWidget);
      expect(find.text('调试面板已开'), findsOneWidget);

      // 四个分类有预览。
      for (final key in const [
        'settingsCategoryAppearance',
        'settingsCategoryPlayer',
        'settingsCategoryGeneral',
        'settingsCategoryExperimental',
      ]) {
        expect(find.byKey(ValueKey('categoryPreview_$key')), findsOneWidget,
            reason: '$key 应有预览');
      }
    });

    testWidgets('主题色未设时显示「默认主题色」小色块', (tester) async {
      await pumpHome(tester);
      expect(find.text('默认主题色'), findsOneWidget);
      expect(find.text('自定义主题色'), findsNothing);
    });

    testWidgets('数据/关于取不到当前值 → 不显示预览项', (tester) async {
      await pumpHome(tester);

      expect(
          find.byKey(const ValueKey(
              'categoryPreview_settingsCategoryData')),
          findsNothing,
          reason: '数据：缓存扫描为异步，取不到不显示');
      expect(
          find.byKey(const ValueKey(
              'categoryPreview_settingsCategoryAbout')),
          findsNothing,
          reason: '关于：版本号为异步，取不到不显示');
    });

    testWidgets('预览随设置变更刷新（TV 模式切开）', (tester) async {
      final container = await pumpHome(
        tester,
        initial: const AppSettings(tvMode: true),
      );
      expect(find.text('TV 模式已开'), findsOneWidget);

      await container.read(settingsProvider.notifier).update(tvMode: false);
      await tester.pumpAndSettle();
      expect(find.text('TV 模式已关'), findsOneWidget);
    });
  });
}

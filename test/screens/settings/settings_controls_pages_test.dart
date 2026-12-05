import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/experimental_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';
import 'package:himi_syncwatch/screens/settings/tmdb_settings_screen.dart';
import 'package:himi_syncwatch/widgets/glass/glass_controls.dart';

import '../../helpers/test_fakes.dart';

/// 701 C：设置页控件玻璃化（GlassSwitch / GlassSelect / GlassSlider）的
/// 页面级接线 + TV 遥控可达性回归。
void main() {
  Future<ProviderContainer> pumpWith(
    WidgetTester tester, {
    required Widget page,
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
        child: MaterialApp(home: page),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('设置页开关行 = SettingsRow + GlassSwitch（SwitchListTile 退场）',
      (tester) async {
    final container =
        await pumpWith(tester, page: const ExperimentalSettingsScreen());

    expect(find.byType(SwitchListTile), findsNothing,
        reason: '开关行已统一为 SettingsRow + GlassSwitch');
    expect(find.byType(GlassSwitch), findsNWidgets(2),
        reason: '播放调试面板 / 深度诊断两行');
    // 语义控件本体保留：无障碍与焦点零退化。
    expect(find.byType(Switch), findsNWidgets(2));

    // 整行可点切换（原 SwitchListTile 行为）。
    final deepRow = find.ancestor(
      of: find.text('深度诊断'),
      matching: find.byType(SettingsRow),
    );
    await tester.ensureVisible(deepRow);
    await tester.pumpAndSettle();
    await tester.tap(deepRow);
    await tester.pump();
    expect(container.read(settingsProvider).deepDiagnostics, isTrue);
  });

  testWidgets('非 TV：GlassSelect 玻璃菜单选中写入设置', (tester) async {
    final container =
        await pumpWith(tester, page: const TmdbSettingsScreen());

    final select = find.byType(GlassSelect<String>);
    expect(select, findsOneWidget, reason: '观看区域行的玻璃胶囊');
    expect(find.byType(DropdownButton<String>), findsNothing);

    await tester.ensureVisible(select);
    await tester.pumpAndSettle();
    await tester.tap(select);
    await tester.pumpAndSettle();

    await tester.tap(find.text('日本 (JP)'));
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).tmdbWatchRegion, 'JP');
    expect(find.text('日本 (JP)'), findsOneWidget, reason: '胶囊回显新值');
  });

  testWidgets('TV：settingsTvSliderRow 整行聚焦 + ←→ 调值、↓ 放行（遥控不退化）',
      (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    double value = 5;
    var changes = 0;
    await pumpWith(
      tester,
      initial: const AppSettings(tvMode: true),
      page: StatefulBuilder(
        builder: (context, setState) => Scaffold(
          body: settingsTvSliderRow(
            context: context,
            tvMode: true,
            icon: Icons.timer_outlined,
            title: '测试滑杆',
            subtitle: '遥控左右键调值',
            sliderKey: 'tvSlider',
            value: value,
            min: 0,
            max: 10,
            divisions: 10,
            label: value.toStringAsFixed(0),
            step: 1,
            onChanged: (v) => setState(() {
              value = v;
              changes++;
            }),
          ),
        ),
      ),
    );

    // 滑杆本体已玻璃化，但语义 Slider 保留（←→ 调值语义不变）。
    expect(find.byType(GlassSlider), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);

    final rowFocus = find.byWidgetPredicate(
      (w) => w is Focus && w.focusNode?.debugLabel == 'TvFocusable',
    );
    expect(rowFocus, findsOneWidget, reason: 'TV 整行可聚焦');
    tester.widget<Focus>(rowFocus).focusNode!.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(value, 6, reason: '右键 +step');
    expect(changes, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(value, 5, reason: '左键 -step');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(value, 5, reason: '上下键放行给焦点遍历，不改值');
    expect(changes, 2);
  });
}

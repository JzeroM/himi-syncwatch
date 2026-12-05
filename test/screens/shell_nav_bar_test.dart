import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/shell/shell_nav_bar.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../helpers/test_fakes.dart';

/// 701 换核：①款「玻璃水滴」渲染核心 = liquid_glass_widgets [lg.GlassTabBar]
/// 成品（真实折射透镜 + jelly 物理 + 拖动切换内建）。本文件测换核后的
/// **集成语义**：五格组装、点击/拖动切换、共享常量契约、glassUi 双形态。
Future<void> _pumpNav(
  WidgetTester tester, {
  int initial = 0,
  AppSettings settings = const AppSettings(),
  required ValueChanged<int> onSelect,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => FakeSettingsNotifier(settings)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 800,
              child: ShellNavBar(currentIndex: initial, onSelect: onSelect),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('渲染核心 = GlassTabBar 成品，五格 icon+label 齐备', (tester) async {
    await _pumpNav(tester, onSelect: (_) {});

    expect(find.byType(lg.GlassTabBar), findsOneWidget,
        reason: '701 换核：渲染核心 = liquid_glass_widgets 成品');
    for (final label in ShellNavBar.tabLabels) {
      // GlassTabBar 双层渲染（选中/未选各一层文本）→ 至少一层即齐备。
      expect(find.text(label), findsWidgets, reason: '五格 label 齐备');
    }
  });

  testWidgets('点击切换标签回调（落点才切、不重复回调当前格）', (tester) async {
    final selected = <int>[];
    await _pumpNav(tester, initial: 0, onSelect: selected.add);

    await tester.tap(find.text('声网').first);
    await tester.pumpAndSettle();
    expect(selected, [3], reason: '点声网 → onSelect(3)');

    // 回点当前格（首页 = initial 0）：不重复回调。
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    expect(selected, [3], reason: '点当前格不重复回调');
  });

  testWidgets('横向拖动切换：跟手后松手按落格回调', (tester) async {
    final selected = <int>[];
    await _pumpNav(tester, initial: 0, onSelect: selected.add);

    final bar = find.byType(lg.GlassTabBar);
    await tester.timedDrag(
      bar,
      const Offset(600, 0),
      const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();

    expect(selected, isNotEmpty,
        reason: '拖动切换是 GlassTabBar 内建语义（TabDragGestureMixin）');
    expect(selected.last, greaterThanOrEqualTo(2),
        reason: '大幅右拖 → 落在后段格');
  });

  test('共享常量契约（③款/注册表消费，换核不得破坏）', () {
    expect(ShellNavBar.tabCount, 5);
    expect(ShellNavBar.navHeight, 54);
    expect(ShellNavBar.tabLabels, ['首页', '收藏', '资源', '声网', '设置']);
    expect(ShellNavBar.tabIcons.length, ShellNavBar.tabCount);
    expect(ShellNavBar.tabSelectedIcons.length, ShellNavBar.tabCount);
  });

  testWidgets('glassUi 关闭：降级 GlassQuality.minimal（无 shader 磨砂双形态）',
      (tester) async {
    await _pumpNav(
      tester,
      settings: const AppSettings(glassUi: false),
      onSelect: (_) {},
    );
    final bar = tester.widget<lg.GlassTabBar>(find.byType(lg.GlassTabBar));
    expect(bar.quality, lg.GlassQuality.minimal,
        reason: 'glassUi 关 = 旧「纯装饰」双形态语义');
  });

  testWidgets('glassUi 开启：premium/默认质量 + 指示器调参在位', (tester) async {
    await _pumpNav(
      tester,
      settings: const AppSettings(glassUi: true),
      onSelect: (_) {},
    );
    final bar = tester.widget<lg.GlassTabBar>(find.byType(lg.GlassTabBar));
    expect(bar.quality, isNull, reason: '玻璃开 = 包默认（Impeller premium）');
    // N74 清透微放大 + N37 收敛 pinch。
    expect(bar.magnification, 1.06);
    expect(bar.indicatorPinchStrength, 0.32);
    // N74 凸透镜折射放大（酷安对照值 0.32，透传链 GlassEffect.lensZoom）。
    expect(bar.indicatorLensZoom, 0.32, reason: '酷安凸透镜：镜下图标物理放大');
  });

  testWidgets('选中格 = 薄荷青（kNavBlobColor），语义标签齐备', (tester) async {
    await _pumpNav(tester, initial: 2, onSelect: (_) {});

    // 选中态经 Text 层承载 kNavBlobColor（Icon 色由 IconTheme 继承）。
    final selectedTexts = tester
        .widgetList<Text>(find.descendant(
          of: find.byType(lg.GlassTabBar),
          matching: find.byType(Text),
        ))
        .where((t) => t.style?.color == kNavBlobColor);
    expect(selectedTexts, isNotEmpty, reason: '选中色 = kNavBlobColor');

    // GlassTab 内建语义（换核红利 #3）。
    final bar = tester.widget<lg.GlassTabBar>(find.byType(lg.GlassTabBar));
    for (final tab in bar.tabs) {
      expect(tab.semanticLabel, isNotEmpty);
    }
  });
}

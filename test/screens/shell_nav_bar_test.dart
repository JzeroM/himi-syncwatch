import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/shell/shell_nav_bar.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../helpers/test_fakes.dart';
import '../helpers/tintable_finder.dart';

/// 703c **回归官方 example 全默认**：①款渲染核心 = [lg.GlassTabBar.bottom]，
/// 形态/镜缘/彩边/放大/果冻全部取包默认配套值（example 的实测配方是
/// 一整套，单改必坏——703b 按酷安规格调参曾致标签镜缘折出重影）。
/// 本文件测：五格组装（双图标）/ 同步切页（example 语义）/ 共享常量契约 /
/// glassUi 双形态 / **全默认守卫**（防回退自研调参）。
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
  testWidgets('渲染核心 = GlassTabBar.bottom 成品，五格 icon+label 齐备',
      (tester) async {
    await _pumpNav(tester, onSelect: (_) {});

    expect(find.byType(lg.GlassTabBar), findsOneWidget,
        reason: '703c 回归 example：渲染核心 = liquid_glass_widgets 原厂成品');
    for (final label in ShellNavBar.tabLabels) {
      expect(find.text(label), findsWidgets, reason: '五格 label 齐备');
    }
  });

  test('全默认守卫：形态/镜缘/彩边/放大/果冻一律不传（源码级）', () {
    final src = File('lib/screens/shell/shell_nav_bar.dart').readAsStringSync();
    expect(src, contains('GlassTabBar.bottom('),
        reason: '703 去搜索钮：.bottom（酷安 5 tab 无搜索槽）');
    expect(src.contains('GlassSearchBarConfig('), isFalse,
        reason: '搜索槽整块移除');
    // example 的配套配方（indicatorExpansion 12,8 / 折叠带 11.2 / 放大 1.16
    // / 彩边 2.7 / spring 过冲）单改必坏（703b 重影教训）——一律禁传。
    for (final forbidden in [
      'barHeight:',
      'verticalPadding:',
      'horizontalPadding:',
      'barBorderRadius:',
      'maskingQuality:',
      'selectedIconColor:',
      'unselectedIconColor:',
      'unselectedLabelColor:',
      'labelFontSize:',
      'iconSize:',
      'pressScale:',
      'indicatorExpansion:',
      'indicatorLens:',
      'IndicatorLensOptics.disabled',
      'magnification:',
      'indicatorJelly:',
      'indicatorSettings:',
      'springDescription:',
      'indicatorPinchStrength:',
    ]) {
      expect(src.contains(forbidden), isFalse,
          reason: forbidden == 'unselectedLabelColor'
              ? '708 拍板：选中标签跟随主题色；unselectedLabelColor 仍禁传'
              : '出现自研实参 $forbidden —— example 配套配方禁改');
    }
  });

  testWidgets('双图标保留（拍板）：activeIcon 选中切换', (tester) async {
    await _pumpNav(tester, onSelect: (_) {});
    final bar = tester.widget<lg.GlassTabBar>(find.byType(lg.GlassTabBar));
    for (var i = 0; i < ShellNavBar.tabCount; i++) {
      expect(bar.tabs[i].activeIcon, isNotNull,
          reason: '拍板保留双图标：选中换实心图标');
    }
  });

  testWidgets('点按切页微延 150ms：水滴先滑行、页面后切（T1 动效修复）',
      (tester) async {
    final selected = <int>[];
    await _pumpNav(tester, initial: 0, onSelect: selected.add);

    await tester.tap(find.text('声网').first);
    await tester.pump();
    expect(selected, isEmpty, reason: '水滴滑行先行，切页微延');

    await tester.pump(const Duration(milliseconds: 149));
    expect(selected, isEmpty, reason: '150ms 内未切（水滴滑行先行）');

    await tester.pump(const Duration(milliseconds: 1));
    expect(selected, [3], reason: '到位后一次性切壳层分支');
  });

  testWidgets('连点以最后一次为准（取消前次待切）', (tester) async {
    final selected = <int>[];
    await _pumpNav(tester, initial: 0, onSelect: selected.add);

    await tester.tap(find.text('声网').first);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('收藏').first);
    await tester.pump(const Duration(milliseconds: 400));

    expect(selected, [1], reason: '连点 = 取消声网待切，只切收藏');
  });

  testWidgets('点当前格不重复回调', (tester) async {
    final selected = <int>[];
    await _pumpNav(tester, initial: 0, onSelect: selected.add);

    await tester.tap(findTintableIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    expect(selected, isEmpty, reason: '点当前格（首页）不重复回调');
  });

  testWidgets('横向拖动切换：松手按落格回调（拖动中不切）', (tester) async {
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
    expect(selected.last, greaterThanOrEqualTo(2), reason: '大幅右拖 → 落后段格');
  });

  test('共享常量契约（②③款/注册表消费，换装不得破坏）', () {
    expect(ShellNavBar.tabCount, 5);
    expect(ShellNavBar.navHeight, 54);
    expect(ShellNavBar.blobHeight, 45);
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
        reason: 'glassUi 关 = 无 shader 磨砂降级');
    expect(bar.backgroundQuality, lg.GlassQuality.minimal);
  });

  testWidgets('glassUi 开启：example 全默认配套值（零自研）', (tester) async {
    await _pumpNav(
      tester,
      settings: const AppSettings(glassUi: true),
      onSelect: (_) {},
    );
    final bar = tester.widget<lg.GlassTabBar>(find.byType(lg.GlassTabBar));
    expect(bar.quality, isNull, reason: '玻璃开 = 包默认（Impeller premium）');
    expect(bar.backgroundQuality, isNull);
    // example 配套配方全部走包默认（703b 调参教训：单改必坏）。
    expect(bar.indicatorLens, isNull,
        reason: 'indicatorLens 不传 = 包默认原生抬起透镜配套值');
    expect(bar.magnification, isNull, reason: '放大走包默认 1.16');
    expect(bar.indicatorExpansion,
        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        reason: 'example 配套膨胀 (12,8)——收窄会致标签镜缘折叠出重影');
  });
}

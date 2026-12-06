import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/shell/shell_nav_bar.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../helpers/test_fakes.dart';

/// 702/703 **照搬官方 example iOS 27**：①款渲染核心 = [lg.GlassTabBar.bottom]
/// 全默认参数（零自研几何/颜色/光学）。本文件测换装后的集成语义：
/// 五格组装（双图标）/ 切页延后节拍 / 共享常量契约 / glassUi 双形态 /
/// **酷安五件事守卫**（原生抬起透镜默认开，禁覆盖）/ **零自研参数守卫**。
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
        reason: '702 照搬 example：渲染核心 = liquid_glass_widgets 原厂成品');
    for (final label in ShellNavBar.tabLabels) {
      expect(find.text(label), findsWidgets, reason: '五格 label 齐备');
    }
  });

  test('零自研参数守卫：约定组之外不传任何几何/颜色/光学实参（源码级）', () {
    final src = File('lib/screens/shell/shell_nav_bar.dart').readAsStringSync();
    expect(src, contains('GlassTabBar.bottom('),
        reason: '703 去搜索钮：.bottom（酷安 5 tab 无搜索槽）');
    expect(src.contains('GlassSearchBarConfig('), isFalse,
        reason: '703：搜索槽整块移除');
    // 以下实参出现任意一个 = 回退自研（example 全默认，一律不传）。
    for (final forbidden in [
      'barHeight:',
      'verticalPadding:',
      'horizontalPadding:',
      'barBorderRadius:',
      'maskingQuality:',
      'selectedIconColor:',
      'unselectedIconColor:',
      'selectedLabelColor:',
      'unselectedLabelColor:',
      'labelFontSize:',
      'iconSize:',
      'pressScale:',
    ]) {
      expect(src.contains(forbidden), isFalse,
          reason: '出现自研实参 $forbidden —— example 全默认，应不传');
    }
  });

  test('酷安三件套守卫：形状/静止收敛/放大（源码级）', () {
    final src = File('lib/screens/shell/shell_nav_bar.dart').readAsStringSync();
    // 1. 形状：横向全圆胶囊（对位酷安 56dp×tabWidth 全圆规格）
    expect(
      src,
      contains(
          'indicatorExpansion: const EdgeInsets.symmetric(horizontal: 4, vertical: 2)'),
      reason: '默认 (12,8) 在 5 tab 下成竖椭圆，必须收窄成横向胶囊',
    );
    // 2. 静止收敛 + 彩边：抬起透镜以 native 为基底（禁 disabled），位移/彩边减半
    expect(src, contains('IndicatorLensOptics.native.copyWith('),
        reason: '彩边/双位移折射在抬起透镜里，必须显式保留（native 基底）');
    expect(src.contains('IndicatorLensOptics.disabled'), isFalse,
        reason: '严禁退回单趟折射（彩边/抬起会全无）');
    expect(src, contains('contentDisplacement: -8'), reason: '静止收敛（位移减半）');
    expect(src, contains('aberration: 1.2'), reason: '彩边收敛但保留');
    // 3. 放大对位酷安 1.2
    expect(src, contains('magnification: 1.2'));
    // 仍禁覆盖：回弹物理/镜片材质（过冲吸附与 shader 色散保持包默认）
    for (final forbidden in [
      'indicatorJelly:',
      'indicatorSettings:',
      'springDescription:',
      'indicatorPinchStrength:',
    ]) {
      expect(src.contains(forbidden), isFalse,
          reason: '覆盖 $forbidden 会破坏酷安过冲吸附/色散');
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

  testWidgets('点按切页延后 280ms：水滴滑行期间背景冻结', (tester) async {
    final selected = <int>[];
    await _pumpNav(tester, initial: 0, onSelect: selected.add);

    await tester.tap(find.text('声网').first);
    await tester.pump();
    expect(selected, isEmpty, reason: '点按立即只动水滴');

    await tester.pump(const Duration(milliseconds: 279));
    expect(selected, isEmpty, reason: '280ms 内背景冻结（example 观感）');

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

    await tester.tap(find.byIcon(Icons.home_outlined));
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

  testWidgets('外部切换（深链/返回）同步内部并撤销待切', (tester) async {
    final selected = <int>[];
    await _pumpNav(tester, initial: 0, onSelect: selected.add);

    // 点声网（待切），100ms 内外部切到设置
    await tester.tap(find.text('声网').first);
    await tester.pump(const Duration(milliseconds: 100));
    await _pumpNav(tester, initial: 4, onSelect: selected.add);
    await tester.pump(const Duration(milliseconds: 400));

    expect(selected, isEmpty, reason: '外部切换撤销声网待切');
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

  testWidgets('glassUi 开启：包默认质量（零自研，example 同源）', (tester) async {
    await _pumpNav(
      tester,
      settings: const AppSettings(glassUi: true),
      onSelect: (_) {},
    );
    final bar = tester.widget<lg.GlassTabBar>(find.byType(lg.GlassTabBar));
    expect(bar.quality, isNull, reason: '玻璃开 = 包默认（Impeller premium）');
    expect(bar.backgroundQuality, isNull);
    // 703 酷安三件套在位：抬起透镜（native 基底 + 静止收敛）、放大 1.2、
    // 横向胶囊形状。
    expect(bar.indicatorLens, isNotNull,
        reason: '抬起透镜显式传（native 基底 + 静止收敛，彩边/折射保留）');
    expect(bar.indicatorLens!.aberration, 1.2);
    expect(bar.indicatorLens!.contentDisplacement, -8);
    expect(bar.magnification, 1.2);
    expect(bar.indicatorExpansion,
        const EdgeInsets.symmetric(horizontal: 4, vertical: 2));
  });
}

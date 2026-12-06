import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/search/global_search_screen.dart';
import 'package:himi_syncwatch/screens/shell/shell_nav_bar.dart';
import 'package:himi_syncwatch/services/global_search_service.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../helpers/test_fakes.dart';

/// 702 **完全照搬官方 example iOS 27**：①款渲染核心 = [lg.GlassTabBar.searchable]
/// 全默认参数（零自研几何/颜色/光学）。本文件测换装后的集成语义：
/// 五格组装（双图标）/ 切页延后节拍 / 共享常量契约 / glassUi 双形态 /
/// 搜索启动器 / **零自研参数守卫**（防回退自研）。
Future<void> _pumpNav(
  WidgetTester tester, {
  int initial = 0,
  AppSettings settings = const AppSettings(),
  EmbyServerConfig? server,
  required ValueChanged<int> onSelect,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => FakeSettingsNotifier(settings)),
        if (server != null)
          embyConfigProvider.overrideWith(
            (ref) => EmbyConfigNotifier()..setConfig(server),
          ),
        embyServerListProvider.overrideWith(
          (ref) => EmbyServerListNotifier()
            ..setList(server != null ? [server] : const []),
        ),
        globalSearchProvider.overrideWithValue(
          GlobalSearchService(serviceFactory: (_) => FakeEmbyService()),
        ),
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

EmbyServerConfig _authedServer() => EmbyServerConfig(
      id: 'a',
      serverUrl: 'https://a.example.com',
      serverName: 'A',
      serverId: 'srv-a',
      username: 'user',
      accessToken: 'token',
      userId: 'uid',
    );

void main() {
  testWidgets('渲染核心 = GlassTabBar.searchable 成品，五格 icon+label 齐备',
      (tester) async {
    await _pumpNav(tester, onSelect: (_) {});

    expect(find.byType(lg.GlassTabBar), findsOneWidget,
        reason: '702 照搬 example：渲染核心 = liquid_glass_widgets 原厂成品');
    for (final label in ShellNavBar.tabLabels) {
      expect(find.text(label), findsWidgets, reason: '五格 label 齐备');
    }
  });

  test('零自研参数守卫：五组之外不传任何几何/颜色/光学实参（源码级）', () {
    final src = File('lib/screens/shell/shell_nav_bar.dart').readAsStringSync();
    expect(src, contains('GlassTabBar.searchable('),
        reason: '照搬 example 的 searchable 构造器');
    expect(src, contains('GlassSearchBarConfig('), reason: '搜索槽 = example 整套');
    expect(src, contains('expandWhenActive: false'), reason: '搜索钮只做启动器');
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
      'magnification:',
      'indicatorPinchStrength:',
      'indicatorExpansion:',
      'labelFontSize:',
      'iconSize:',
      'pressScale:',
      'indicatorSettings:',
      'springDescription:',
      'indicatorJelly:',
    ]) {
      expect(src.contains(forbidden), isFalse,
          reason: '出现自研实参 $forbidden —— example 全默认，应不传');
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
  });

  testWidgets('搜索钮：无已认证服务器不响应', (tester) async {
    await _pumpNav(tester, onSelect: (_) {});

    await tester.tap(find.byKey(const ValueKey('pill-collapsed')));
    await tester.pumpAndSettle();
    expect(find.byType(GlobalSearchScreen), findsNothing,
        reason: '未认证 → 不开搜索');
  });

  testWidgets('搜索钮：开现有聚合搜索（搜索界面留在现位）', (tester) async {
    await _pumpNav(tester, server: _authedServer(), onSelect: (_) {});

    await tester.tap(find.byKey(const ValueKey('pill-collapsed')));
    await tester.pumpAndSettle();
    expect(find.byType(GlobalSearchScreen), findsOneWidget,
        reason: '导航搜索钮 = 现有聚合搜索启动器');
  });
}

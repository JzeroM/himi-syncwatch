import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/agora_config_model.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/agora_provider.dart';
import 'package:himi_syncwatch/providers/favorites_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/agora/agora_config_screen.dart';
import 'package:himi_syncwatch/screens/favorites/favorites_screen.dart';
import 'package:himi_syncwatch/screens/settings/settings_screen.dart';
import 'package:himi_syncwatch/screens/servers/server_manager_screen.dart';

import '../helpers/test_fakes.dart';

/// 722：顶栏与下方内容**不重叠**守卫。
///
/// 真机回归：收藏「电影」/资源「Emby 2」/声网书封面钻进半透明顶栏底下，
/// 根因是 body 避让仍用 `GlassConfig.topInsetOf`（按旧单行 56 算）。
/// 修复：各页顶栏高 = 单一常量，AppBar 与 body padding 共用；本测试
/// 断言「首个内容元素的 top ≥ AppBar 底」，常量漂移/改回旧 inset 即红。
Widget _wrap(Widget child) => ProviderScope(
      overrides: [
        settingsProvider
            .overrideWith((ref) => FakeSettingsNotifier(const AppSettings())),
        favoriteItemsProvider.overrideWith((ref) async => FavoriteGroups.fromItems([
              MediaItem(id: 'm', name: '电影A', type: 'Movie'),
            ])),
        agoraConfigProvider.overrideWith((ref) => FakeAgoraConfigNotifier()),
      ],
      child: MaterialApp(home: child),
    );

/// 725：模拟真机安卓 edge-to-edge——`padding.top=24`（AppBar 内缩用）而
/// `viewPadding.top=0`（引擎独立值）。旧实现用 viewPadding 会让 body 少算
/// 状态栏高度 → 顶栏压住首内容（真机 settings 重叠真因）。此注入让守卫
/// 能抓到「度量源用错」这类 bug。
Widget _wrapRealInsets(Widget child) => ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
            (ref) => FakeSettingsNotifier(const AppSettings())),
        favoriteItemsProvider.overrideWith((ref) async => FavoriteGroups.fromItems([
              MediaItem(id: 'm', name: '电影A', type: 'Movie'),
            ])),
        agoraConfigProvider.overrideWith((ref) => FakeAgoraConfigNotifier()),
      ],
      child: MaterialApp(
        home: Builder(builder: (context) {
          final base = MediaQuery.of(context);
          return MediaQuery(
            data: base.copyWith(
              padding: const EdgeInsets.only(top: 24),
              viewPadding: EdgeInsets.zero,
            ),
            child: child,
          );
        }),
      ),
    );

/// 断言 finder 的首个内容位于 AppBar 底边之下（允许 1px 误差）。
void expectBelowAppBar(WidgetTester tester, Finder content, String label) {
  final contentTop = tester.getTopLeft(content.first).dy;
  final barBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
  // 723 D：不再容忍 -1px（旧容差放过了真机几 px 遮挡）。
  expect(contentTop, greaterThanOrEqualTo(barBottom),
      reason: '$label 钻进顶栏底下了（contentTop=$contentTop, barBottom=$barBottom）'
          '——body 避让必须与顶栏高常量对齐并留安全缓冲');
}

void main() {
  testWidgets('收藏页：「电影」分区标题在顶栏下方', (tester) async {
    await tester.pumpWidget(_wrap(const FavoritesScreen()));
    await tester.pumpAndSettle();
    expectBelowAppBar(tester, find.text('电影'), '收藏页电影分区');
  });

  testWidgets('设置页：首张分类卡在顶栏下方', (tester) async {
    await tester.pumpWidget(_wrap(const SettingsScreen()));
    await tester.pumpAndSettle();
    expectBelowAppBar(tester, find.text('外观'), '设置页外观卡');
  });

  testWidgets('声网页：书本在顶栏下方', (tester) async {
    await tester.pumpWidget(_wrap(const AgoraConfigScreen()));
    await tester.pumpAndSettle();
    expectBelowAppBar(
        tester, find.byKey(const ValueKey('agoraGuideBook')), '声网书本');
  });

  testWidgets('顶栏高度常量已瘦身（收藏 92 / 资源 56 / 声网 100 / 设置 70）',
      (tester) async {
    expect(FavoritesScreen.topBarHeight, 92);
    expect(ServerManagerScreen.topBarHeight, 56);
    expect(AgoraConfigScreen.topBarHeight, 100);
    expect(SettingsScreen.topBarHeight, 70);
  });

  // 725：真机安卓差异（padding.top=24 而 viewPadding.top=0）——旧实现
  // 用 viewPaddingOf 会少算状态栏 → 顶栏压住首内容（用户截图真因）。
  group('725 真实设备差异（padding.top=24 / viewPadding.top=0）', () {
    testWidgets('设置页首卡仍在顶栏下方', (tester) async {
      await tester.pumpWidget(_wrapRealInsets(const SettingsScreen()));
      await tester.pumpAndSettle();
      expectBelowAppBar(tester, find.text('外观'), '设置页外观卡(真机差异)');
    });

    testWidgets('收藏页电影分区在顶栏下方', (tester) async {
      await tester.pumpWidget(_wrapRealInsets(const FavoritesScreen()));
      await tester.pumpAndSettle();
      expectBelowAppBar(tester, find.text('电影'), '收藏页电影分区(真机差异)');
    });

    testWidgets('声网页书本在顶栏下方', (tester) async {
      await tester.pumpWidget(_wrapRealInsets(const AgoraConfigScreen()));
      await tester.pumpAndSettle();
      expectBelowAppBar(tester,
          find.byKey(const ValueKey('agoraGuideBook')), '声网书本(真机差异)');
    });
  });
}

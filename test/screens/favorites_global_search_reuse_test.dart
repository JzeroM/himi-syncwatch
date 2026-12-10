import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/favorites_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/search/global_search_screen.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';

import '../helpers/test_fakes.dart';

/// 723 A：收藏搜索模式——真正复用 GlobalSearchScreen（左栏/网格/详情全同款），
/// 只是数据源换成收藏。本测试锁：只显示收藏、服务器栏来自收藏、预填词即搜。
EmbyServerConfig _server(String id, String name) => EmbyServerConfig(
      id: id,
      serverUrl: 'https://$id',
      serverName: name,
      serverId: id,
      username: 'u',
      accessToken: 'tok-$id',
      userId: 'uid',
    );

MediaItem _item(String id, String name) =>
    MediaItem(id: id, name: name, type: 'Movie');

Future<void> _pump(
  WidgetTester tester, {
  required FavoriteGroups groups,
  required String query,
}) async {
  final router = GoRouter(
    initialLocation: '/entry',
    routes: [
      GoRoute(
        path: '/entry',
        builder: (_, __) => const Scaffold(body: Text('入口')),
      ),
      GoRoute(
        path: '/favorites',
        builder: (_, __) => GlobalSearchScreen(
          favoritesMode: true,
          initialQuery: query,
        ),
      ),
      GoRoute(
        path: '/detail/:id',
        builder: (_, state) => Scaffold(
          body: Text('详情 ${state.pathParameters['id']}'
              ' server=${state.uri.queryParameters['server'] ?? ''}'),
        ),
      ),
    ],
  );
  await tester.pumpWidget(ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
          (ref) => FakeSettingsNotifier(const AppSettings())),
      rawFavoriteAggregateProvider.overrideWith((ref) async => FavoriteAggregate(
            entries: [
              ...groups.movies,
              ...groups.series,
              ...groups.episodes,
            ],
          )),
      embyServerListProvider.overrideWith((ref) => EmbyServerListNotifier()),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  // 收藏搜索入口是 push 进来的（与生产一致，_openDetail 会先 pop）。
  router.push('/favorites');
  await tester.pumpAndSettle();
}

void main() {
  final groups = FavoriteGroups.fromEntries([
    FavoriteEntry(item: _item('m1', '功夫足球'), server: _server('a', '甲服')),
    FavoriteEntry(item: _item('m2', '海上钢琴师'), server: _server('b', '乙服')),
  ]);

  group('723 A 收藏搜索 = 全局搜索同款（只换数据源）', () {
    testWidgets('预填关键词即搜：只显示收藏中命中的条目', (tester) async {
      await _pump(tester, groups: groups, query: '功夫');
      expect(find.text('功夫足球'), findsOneWidget);
      expect(find.text('海上钢琴师'), findsNothing);
    });

    testWidgets('729：搜索不去重——同一片在多服务器各显示一张', (tester) async {
      final dup = FavoriteGroups.fromEntries([
        FavoriteEntry(item: _item('m1', '功夫足球'), server: _server('a', '甲服')),
        FavoriteEntry(item: _item('m1b', '功夫足球'), server: _server('b', '乙服')),
      ]);
      await _pump(tester, groups: dup, query: '功夫');
      expect(find.text('功夫足球'), findsNWidgets(2),
          reason: '729：收藏搜索不去重，跨服务器重复各显示一条');
    });

    testWidgets('左栏服务器筛选来自收藏（全部 + 来源服务器）', (tester) async {
      await _pump(tester, groups: groups, query: '功夫');
      // 全局搜索同款的服务器栏 key（serverChip_all / serverChip_{id}）。
      expect(find.byKey(const ValueKey('serverChip_all')), findsOneWidget);
    });

    testWidgets('改词即时过滤（与全局搜索同款防抖后的行为）', (tester) async {
      await _pump(tester, groups: groups, query: '功夫');
      final field = find.byKey(const ValueKey('globalSearchField'));
      await tester.enterText(field, '钢琴');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('海上钢琴师'), findsOneWidget);
      expect(find.text('功夫足球'), findsNothing);
    });

    testWidgets('卡片透传来源服务器鉴权（飞牛海报 721 修复不回潮）',
        (tester) async {
      await _pump(tester, groups: groups, query: '功夫');
      final card = tester.widget<PosterCard>(find.byType(PosterCard));
      expect(card.accessToken, 'tok-a', reason: '收藏条目用来源服务器 token');
    });

    testWidgets('点击卡片跳详情带来源 server（复用全局搜索 _openDetail）',
        (tester) async {
      await _pump(tester, groups: groups, query: '功夫');
      await tester.tap(find.text('功夫足球'));
      await tester.pumpAndSettle();
      expect(find.textContaining('详情 m1'), findsOneWidget);
      expect(find.textContaining('server=a'), findsOneWidget);
    });
  });
}

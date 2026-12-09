import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/favorites_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/favorites/favorites_search_screen.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';

import '../helpers/test_fakes.dart';

/// 721：收藏内搜索结果页守卫——只搜收藏（本地过滤）+ 聚合服务器筛选 +
/// 跨服务器图片用**来源服务器**鉴权（飞牛海报 401 真因，回归锁）。

EmbyServerConfig _server(String id, String name) => EmbyServerConfig(
      id: id,
      serverUrl: 'https://$id',
      serverName: name,
      serverId: id,
      username: 'u',
      accessToken: 'tok-$id',
      userId: 'uid',
    );

MediaItem _movie(String id, String name) =>
    MediaItem(id: id, name: name, type: 'Movie');

MediaItem _episode(String id, String name, String series) => MediaItem(
      id: id,
      name: name,
      type: 'Episode',
      seriesName: series,
      seriesId: 's-$id',
    );

Widget _wrap(
  Widget child, {
  FavoriteGroups groups = const FavoriteGroups(),
  bool aggregate = false,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
          (ref) => FakeSettingsNotifier(const AppSettings())),
      favoriteItemsProvider.overrideWith((ref) async => groups),
      aggregateFavoriteItemsProvider.overrideWith((ref) async => groups),
    ],
    child: MaterialApp(home: child),
  );
}

void main() {
  final twoServers = FavoriteGroups.fromEntries([
    FavoriteEntry(item: _movie('m1', '功夫足球'), server: _server('a', '甲服')),
    FavoriteEntry(item: _movie('m2', '海上钢琴师'), server: _server('b', '乙服')),
    FavoriteEntry(
        item: _episode('e1', '第 1 集', '怪奇物语'),
        server: _server('b', '乙服')),
  ]);

  group('721 只搜收藏：本地过滤（标题/剧名，忽略大小写）', () {
    testWidgets('关键词命中标题，其余不显示', (tester) async {
      await tester.pumpWidget(_wrap(
        const FavoritesSearchScreen(initialQuery: '功夫'),
        groups: twoServers,
      ));
      await tester.pumpAndSettle();

      expect(find.text('功夫足球'), findsOneWidget);
      expect(find.text('海上钢琴师'), findsNothing);
    });

    testWidgets('剧名命中（集条目按 seriesName 匹配）', (tester) async {
      await tester.pumpWidget(_wrap(
        const FavoritesSearchScreen(initialQuery: '怪奇'),
        groups: twoServers,
      ));
      await tester.pumpAndSettle();

      expect(find.text('第 1 集'), findsOneWidget);
      expect(find.text('功夫足球'), findsNothing);
    });

    testWidgets('大小写不敏感', (tester) async {
      await tester.pumpWidget(_wrap(
        const FavoritesSearchScreen(initialQuery: 'GONGFU'),
        groups: FavoriteGroups.fromEntries([
          FavoriteEntry(
              item: _movie('m9', 'GongFu Show'), server: _server('a', '甲服')),
        ]),
      ));
      await tester.pumpAndSettle();
      expect(find.text('GongFu Show'), findsOneWidget);
    });

    testWidgets('空词 = 显示全部收藏', (tester) async {
      await tester.pumpWidget(_wrap(
        const FavoritesSearchScreen(),
        groups: twoServers,
      ));
      await tester.pumpAndSettle();

      expect(find.text('功夫足球'), findsOneWidget);
      expect(find.text('海上钢琴师'), findsOneWidget);
    });

    testWidgets('无命中显示「没有匹配的收藏」', (tester) async {
      await tester.pumpWidget(_wrap(
        const FavoritesSearchScreen(initialQuery: '不存在的片'),
        groups: twoServers,
      ));
      await tester.pumpAndSettle();

      expect(find.text('没有匹配的收藏'), findsOneWidget);
      expect(find.text('功夫足球'), findsNothing);
    });
  });

  group('721 聚合模式服务器筛选栏', () {
    testWidgets('筛选 chips 只在聚合模式出现，点击过滤来源', (tester) async {
      await tester.pumpWidget(_wrap(
        const FavoritesSearchScreen(aggregate: true),
        groups: twoServers,
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('favSearchChip_all')), findsOneWidget);
      expect(find.byKey(const ValueKey('favSearchChip_a')), findsOneWidget);
      expect(find.byKey(const ValueKey('favSearchChip_b')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('favSearchChip_a')));
      await tester.pumpAndSettle();

      expect(find.text('功夫足球'), findsOneWidget);
      expect(find.text('海上钢琴师'), findsNothing,
          reason: '选中甲服后乙服条目应被过滤');
    });

    testWidgets('非聚合模式无筛选栏', (tester) async {
      await tester.pumpWidget(_wrap(
        const FavoritesSearchScreen(),
        groups: twoServers,
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('favSearchChip_all')), findsNothing);
    });
  });

  group('721 跨服务器图片鉴权（飞牛没海报真因）', () {
    testWidgets('每张卡透传**来源服务器** token/UA', (tester) async {
      await tester.pumpWidget(_wrap(
        const FavoritesSearchScreen(aggregate: true),
        groups: twoServers,
      ));
      await tester.pumpAndSettle();

      final cards = tester.widgetList<PosterCard>(find.byType(PosterCard));
      expect(cards.length, 3);
      final tokens = {for (final c in cards) c.accessToken};
      expect(tokens, containsAll(['tok-a', 'tok-b']),
          reason: '非活跃服务器条目必须用各自来源 token——'
              '回退活跃服务器就是飞牛海报 401 根因');
    });
  });

  group('721 点击条目跳详情（集定位到剧集）', () {
    testWidgets('电影 → /detail/{id}；集 → /detail/{seriesId}?episode=',
        (tester) async {
      final router = GoRouter(
        initialLocation: '/favorites/search',
        routes: [
          GoRoute(
            path: '/favorites/search',
            builder: (_, __) => const FavoritesSearchScreen(),
          ),
          GoRoute(
            path: '/detail/:id',
            builder: (_, state) => Scaffold(
              body: Text('详情 ${state.pathParameters['id']}'
                  ' ep=${state.uri.queryParameters['episode'] ?? ''}'),
            ),
          ),
        ],
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
              (ref) => FakeSettingsNotifier(const AppSettings())),
          favoriteItemsProvider.overrideWith((ref) async => twoServers),
          aggregateFavoriteItemsProvider
              .overrideWith((ref) async => twoServers),
        ],
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('功夫足球'));
      await tester.pumpAndSettle();
      expect(find.text('详情 m1 ep='), findsOneWidget);

      router.go('/favorites/search');
      await tester.pumpAndSettle();
      await tester.tap(find.text('第 1 集'));
      await tester.pumpAndSettle();
      expect(find.text('详情 s-e1 ep=e1'), findsOneWidget);
    });
  });
}

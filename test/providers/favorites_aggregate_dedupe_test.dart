import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/favorites_provider.dart';
import 'package:himi_syncwatch/services/fntv/fntv_media_server_service.dart';

import '../helpers/test_fakes.dart';

/// 729：收藏恒聚合（含飞牛）+ 多信号并查集去重（不依赖配置 TMDB）。
EmbyServerConfig _server(String id,
        {String type = ServerTypes.emby, String? name}) =>
    EmbyServerConfig(
      id: id,
      serverType: type,
      serverUrl: 'http://$id',
      serverName: name ?? id,
      serverId: 'sid-$id',
      username: 'u',
      accessToken: 'tok-$id',
      userId: 'uid-$id',
    );

MediaItem _movie(String id,
        {String name = '片',
        String? year,
        String? tmdb,
        String? imdb,
        String? poster}) =>
    MediaItem(
      id: id,
      name: name,
      type: 'Movie',
      year: year,
      posterUrl: poster,
      providerIds: {
        if (tmdb != null) 'Tmdb': tmdb,
        if (imdb != null) 'Imdb': imdb,
      },
    );

MediaItem _episode(String id, String series, int season, int ep) => MediaItem(
      id: id,
      name: '第$ep集',
      type: 'Episode',
      seriesName: series,
      parentIndexNumber: season,
      indexNumber: ep,
    );

Future<FavoriteGroups> _aggregate(
  List<EmbyServerConfig> servers,
  Map<String, List<MediaItem>> byServer, {
  String? activeId,
}) async {
  final active = servers.firstWhere((s) => s.id == (activeId ?? servers.first.id));
  final container = ProviderContainer(overrides: [
    embyServerListProvider
        .overrideWith((ref) => EmbyServerListNotifier()..setList(servers)),
    embyConfigProvider
        .overrideWith((ref) => EmbyConfigNotifier()..setConfig(active)),
    mediaServerFactoryProvider.overrideWith(
      (ref) => (server) =>
          FakeEmbyService(favoriteItems: byServer[server.id] ?? const []),
    ),
  ]);
  addTearDown(container.dispose);
  final sub = container.listen(aggregateFavoriteItemsProvider, (_, __) {});
  addTearDown(sub.close);
  return container.read(aggregateFavoriteItemsProvider.future);
}

void main() {
  test('聚合包含飞牛：mediaServerFactoryProvider 对 fnos 分发 FnTvMediaServerService',
      () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final factory = container.read(mediaServerFactoryProvider);
    final svc = factory(_server('fn', type: ServerTypes.fnos));
    expect(svc, isA<FnTvMediaServerService>(),
        reason: '飞牛服务器必须走 FnTvMediaServerService 才能拿到收藏');
  });

  test('Emby + 飞牛同片（tmdb 相同）→ 合并为一条', () async {
    final groups = await _aggregate(
      [_server('e'), _server('fn', type: ServerTypes.fnos)],
      {
        'e': [_movie('e1', name: '沙丘', year: '2021', tmdb: '438631', poster: '/e.jpg')],
        'fn': [_movie('f1', name: '沙丘', year: '2021', tmdb: '438631', poster: '/f.jpg')],
      },
    );
    expect(groups.movies, hasLength(1), reason: '同一 tmdb 应合并');
    expect(groups.movies.single.item.posterUrl, isNotNull);
  });

  test('一台仅 tmdb、另一台仅 imdb，同名同年 → 名称信号合并（不同命名空间不冲突）',
      () async {
    final groups = await _aggregate(
      [_server('e'), _server('fn', type: ServerTypes.fnos)],
      {
        'e': [_movie('e1', name: '沙丘', year: '2021', tmdb: '438631')],
        'fn': [_movie('f1', name: '沙丘', year: '2021', imdb: 'tt1160419')],
      },
    );
    expect(groups.movies, hasLength(1));
  });

  test('同名同年但 tmdb 不同 → 不误合并（保留 2 条）', () async {
    final groups = await _aggregate(
      [_server('e'), _server('fn', type: ServerTypes.fnos)],
      {
        'e': [_movie('e1', name: '同名', year: '2020', tmdb: '111')],
        'fn': [_movie('f1', name: '同名', year: '2020', tmdb: '222')],
      },
    );
    expect(groups.movies, hasLength(2), reason: '互斥 tmdb 不能仅凭同名合并');
  });

  test('同剧 S01E01 跨服务器合并；S01E02 不被误并', () async {
    final groups = await _aggregate(
      [_server('e'), _server('fn', type: ServerTypes.fnos)],
      {
        'e': [_episode('e1', '剧名', 1, 1), _episode('e2', '剧名', 1, 2)],
        'fn': [_episode('f1', '剧名', 1, 1)],
      },
    );
    expect(groups.episodes, hasLength(2));
  });

  test('729：raw 聚合不去重（同片跨服 2 条），展示聚合去重为 1', () async {
    final servers = [_server('e'), _server('fn', type: ServerTypes.fnos)];
    final byServer = {
      'e': [_movie('e1', name: '沙丘', year: '2021', tmdb: '438631', poster: '/e.jpg')],
      'fn': [_movie('f1', name: '沙丘', year: '2021', tmdb: '438631', poster: '/f.jpg')],
    };
    final active = servers.first;
    final container = ProviderContainer(overrides: [
      embyServerListProvider
          .overrideWith((ref) => EmbyServerListNotifier()..setList(servers)),
      embyConfigProvider
          .overrideWith((ref) => EmbyConfigNotifier()..setConfig(active)),
      mediaServerFactoryProvider.overrideWith(
        (ref) => (server) =>
            FakeEmbyService(favoriteItems: byServer[server.id] ?? const []),
      ),
    ]);
    addTearDown(container.dispose);
    final s1 = container.listen(rawFavoriteAggregateProvider, (_, __) {});
    final s2 = container.listen(aggregateFavoriteItemsProvider, (_, __) {});
    addTearDown(s1.close);
    addTearDown(s2.close);

    final raw = await container.read(rawFavoriteAggregateProvider.future);
    expect(raw.entries, hasLength(2), reason: '搜索用原始聚合不去重');
    final deduped = await container.read(aggregateFavoriteItemsProvider.future);
    expect(deduped.movies, hasLength(1), reason: '收藏页展示仍去重');
  });
}

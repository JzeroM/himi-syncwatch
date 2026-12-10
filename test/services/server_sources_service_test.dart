import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/services/media_server_service.dart';
import 'package:himi_syncwatch/services/server_sources_service.dart';

import '../helpers/test_fakes.dart';

/// Emby 侧 Fake：可数调用 + 可控 ProviderIds 反查命中。
class _EmbyFake extends FakeEmbyService {
  _EmbyFake({required super.searchResults, this.providerHits = const {}});

  /// tmdbId → 反查命中条目。
  final Map<String, MediaItem> providerHits;
  int searchCalls = 0;
  int reverseCalls = 0;

  @override
  Future<List<MediaItem>> searchItems(String query) async {
    searchCalls++;
    return searchResults;
  }

  @override
  Future<List<MediaItem>> getItemsByProviderIds({
    required List<String> tmdbIds,
    required String includeItemTypes,
  }) async {
    reverseCalls++;
    return [
      for (final id in tmdbIds)
        if (providerHits[id] != null) providerHits[id]!,
    ];
  }
}

/// 飞牛侧 Fake（非 EmbyService → 只走搜索匹配）。
class _FnFake implements MediaServerService {
  _FnFake({required this.results});

  final List<MediaItem> results;
  int searchCalls = 0;

  @override
  Future<List<MediaItem>> searchItems(String query) async {
    searchCalls++;
    return results;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

EmbyServerConfig _cfg(String id, {String type = ServerTypes.emby}) =>
    EmbyServerConfig(
      id: id,
      serverType: type,
      serverUrl: 'http://$id:8096',
      serverName: id,
      serverId: 'srv_$id',
      username: 'u',
      accessToken: 'tok',
      userId: 'uid',
    );

MediaItem _movie(
  String id, {
  String name = '测试影片',
  String? year = '2024',
  String? imdb,
  String? tmdb,
  String? douban,
  String? poster,
}) =>
    MediaItem(
      id: id,
      name: name,
      type: 'Movie',
      year: year,
      posterUrl: poster,
      providerIds: {
        if (imdb != null) 'imdb': imdb,
        if (tmdb != null) 'tmdb': tmdb,
        if (douban != null) 'douban': douban,
      },
    );

void main() {
  group('ServerSourcesService.findSources（多信号匹配，不依赖 TMDB 配置）', () {
    test('当前服务器(自身条目) + 飞牛(同 tmdb 强 ID) → 两条，当前在首', () async {
      final emby = _EmbyFake(
        searchResults: [_movie('e2', imdb: 'tt1')],
        providerHits: {'99': _movie('e2', imdb: 'tt1')},
      );
      final fn = _FnFake(results: [_movie('f1', tmdb: '99')]);
      final svc = ServerSourcesService(
        serviceFactory: (s) => s.serverType == ServerTypes.fnos ? fn : emby,
      );
      final target = _movie('e1', imdb: 'tt1', tmdb: '99');

      final entries = await svc.findSources(
        target,
        [_cfg('a'), _cfg('b', type: ServerTypes.fnos)],
        activeServerId: 'a',
      );

      expect(entries, hasLength(2));
      expect(entries.first.server.id, 'a');
      expect(entries.first.item.id, 'e1'); // 当前片自身
      expect(entries.last.server.id, 'b');
      expect(entries.last.item.id, 'f1');
    });

    test('强 ID 互斥（同命名空间不同值）→ 不合并', () async {
      final fn = _FnFake(results: [_movie('f1', imdb: 'tt2')]);
      final svc = ServerSourcesService(serviceFactory: (_) => fn);
      final target = _movie('e1', imdb: 'tt1');

      final entries = await svc.findSources(
        target,
        [_cfg('a'), _cfg('b', type: ServerTypes.fnos)],
        activeServerId: 'a',
      );

      expect(entries, hasLength(1)); // 仅当前服务器
      expect(fn.searchCalls, 1);
    });

    test('无强 ID：仅归一化名称+年份兜底可匹配', () async {
      final fn = _FnFake(results: [_movie('f1', name: '测试·影片！', year: '2024')]);
      final svc = ServerSourcesService(serviceFactory: (_) => fn);
      final target = _movie('e1', name: '测试影片', year: '2024');

      final entries = await svc.findSources(
        target,
        [_cfg('a'), _cfg('b', type: ServerTypes.fnos)],
        currentServerId: 'a',
      );

      expect(entries, hasLength(2));
      expect(entries.last.item.id, 'f1');
    });

    test('名称同但年份差 >1 → 不匹配', () async {
      final fn = _FnFake(results: [_movie('f1', year: '2019')]);
      final svc = ServerSourcesService(serviceFactory: (_) => fn);
      final target = _movie('e1', year: '2024');

      final entries = await svc.findSources(
        target,
        [_cfg('a'), _cfg('b', type: ServerTypes.fnos)],
        activeServerId: 'a',
      );
      expect(entries, hasLength(1));
    });

    test('Emby 且目标有 tmdbId → 精确反查优先，未命中退回搜索', () async {
      final emby = _EmbyFake(
        searchResults: [],
        providerHits: {'99': _movie('e2', tmdb: '99')},
      );
      final svc = ServerSourcesService(serviceFactory: (_) => emby);
      final target = _movie('e1', tmdb: '99');

      final hit = await svc.findSources(
        target,
        [_cfg('a'), _cfg('b')],
        activeServerId: 'a',
      );
      expect(hit, hasLength(2));
      expect(hit.last.item.id, 'e2');
      expect(emby.reverseCalls, 1);

      // 反查空 + 搜索空 → 无副本。
      final empty = _EmbyFake(searchResults: []);
      final svc2 = ServerSourcesService(serviceFactory: (_) => empty);
      final miss = await svc2.findSources(
        target,
        [_cfg('a'), _cfg('b')],
        activeServerId: 'a',
      );
      expect(miss, hasLength(1));
    });

    test('同分候选优先有海报', () async {
      final fn = _FnFake(results: [
        _movie('noPoster'),
        _movie('withPoster', poster: 'http://img/p.webp'),
      ]);
      final svc = ServerSourcesService(serviceFactory: (_) => fn);
      final entries = await svc.findSources(
        _movie('e1'),
        [_cfg('a'), _cfg('b', type: ServerTypes.fnos)],
        activeServerId: 'a',
      );
      expect(entries.last.item.id, 'withPoster');
    });

    test('结果缓存：同片同服务器只搜一次', () async {
      final fn = _FnFake(results: [_movie('f1')]);
      final svc = ServerSourcesService(serviceFactory: (_) => fn);
      final target = _movie('e1');
      final servers = [_cfg('a'), _cfg('b', type: ServerTypes.fnos)];

      await svc.findSources(target, servers, activeServerId: 'a');
      await svc.findSources(target, servers, activeServerId: 'a');
      expect(fn.searchCalls, 1);
    });

    test('未认证服务器不参与', () async {
      final fn = _FnFake(results: [_movie('f1')]);
      final svc = ServerSourcesService(serviceFactory: (_) => fn);
      final anon = EmbyServerConfig(
        id: 'anon',
        serverType: ServerTypes.fnos,
        serverUrl: 'http://anon:8096',
        serverName: 'anon',
        serverId: 'srv_anon',
        username: 'u',
      );
      final entries = await svc.findSources(
        _movie('e1'),
        [_cfg('a'), anon],
        activeServerId: 'a',
      );
      expect(entries, hasLength(1));
      expect(fn.searchCalls, 0);
    });
  });

  group('ServerSourcesService.matches（多信号语义）', () {
    test('类型不同不匹配', () {
      final target = _movie('e1');
      final series = MediaItem(id: 's1', name: '测试影片', type: 'Series');
      expect(ServerSourcesService.matches(target, series), isFalse);
    });

    test('豆瓣 ID 命中也算同片', () {
      final target = _movie('e1', douban: 'd1');
      final cand = _movie('f1', douban: 'd1');
      expect(ServerSourcesService.matches(target, cand), isTrue);
    });
  });
}

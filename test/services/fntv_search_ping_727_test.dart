import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:himi_syncwatch/services/fntv/fntv_client.dart';
import 'package:himi_syncwatch/services/fntv/fntv_media_server_service.dart';

/// 727：飞牛
/// ① 搜索结果缺海报 → 补详情海报（+缓存）
/// ② 延迟探活 `user/info` 必须带鉴权（旧实现不带 token → 401 → 延迟 null）
FnTvMediaServerService _svc(MockClient mock) => FnTvMediaServerService(
      baseUrl: 'http://nas:8005',
      username: 'u',
      token: 'tok-abc',
      client: FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        token: 'tok-abc',
        client: mock,
      ),
    );

http.Response _ok(Object data) =>
    http.Response(jsonEncode({'code': 0, 'msg': '', 'data': data}), 200,
        headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  group('727b 搜索结果缺海报 → 补详情海报（仅缺图触发 + 缓存）', () {
    test('search/list 行无 poster → 用 item/{guid} 详情海报补全', () async {
      var itemDetailCalls = 0;
      final mock = MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/search/list')) {
          // 搜索行：不带任何海报字段。
          return _ok([
            {'guid': 'g1', 'title': '飞牛电影', 'type': 'Movie'},
          ]);
        }
        if (p.contains('/tag/genres')) return _ok(const []);
        if (p.contains('/item/g1')) {
          itemDetailCalls++;
          return _ok({
            'guid': 'g1',
            'title': '飞牛电影',
            'type': 'Movie',
            'poster': '/h/ab/hash123.webp',
          });
        }
        return _ok(const {});
      });

      final items = await _svc(mock).searchItems('飞牛');
      expect(items, hasLength(1));
      expect(items.single.posterUrl, isNotNull,
          reason: '缺失海报必须补详情，否则搜索结果卡片没海报');
      expect(items.single.posterUrl, contains('hash123.webp'));
      expect(itemDetailCalls, 1);
    });

    test('有图行不触发补详情（零额外请求）', () async {
      var itemDetailCalls = 0;
      final mock = MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/search/list')) {
          return _ok([
            {
              'guid': 'g2',
              'title': '有图电影',
              'type': 'Movie',
              'poster': '/h/cd/withposter.webp',
            },
          ]);
        }
        if (p.contains('/tag/genres')) return _ok(const []);
        if (p.contains('/item/')) {
          itemDetailCalls++;
          return _ok(const {});
        }
        return _ok(const {});
      });

      final items = await _svc(mock).searchItems('q');
      expect(items.single.posterUrl, contains('withposter.webp'));
      expect(itemDetailCalls, 0, reason: '有海报的行不应再补详情（省请求）');
    });

    test('缓存生效：两次搜索同一缺图条目只补一次详情', () async {
      var itemDetailCalls = 0;
      final mock = MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/search/list')) {
          return _ok([
            {'guid': 'g3', 'title': 'X', 'type': 'Movie'},
          ]);
        }
        if (p.contains('/tag/genres')) return _ok(const []);
        if (p.contains('/item/g3')) {
          itemDetailCalls++;
          return _ok({'guid': 'g3', 'title': 'X', 'type': 'Movie',
              'poster': '/h/ef/cache.webp'});
        }
        return _ok(const {});
      });

      final svc = _svc(mock);
      await svc.searchItems('a');
      final items2 = await svc.searchItems('a');
      expect(items2.single.posterUrl, contains('cache.webp'));
      expect(itemDetailCalls, 1, reason: 'guid 海报缓存应避免重复补详情');
    });
  });

  group('727c 延迟探活带鉴权', () {
    test('pingServer 同源 → 复用 _client 且发 Authorization（不再 401）',
        () async {
      String? auth;
      final mock = MockClient((req) async {
        if (req.url.path.contains('/user/info')) {
          auth = req.headers['Authorization'] ?? req.headers['authorization'];
          return _ok(const {});
        }
        return _ok(const {});
      });

      await _svc(mock).pingServer('http://nas:8005');
      expect(auth, 'tok-abc',
          reason: '探活必须带 token，否则 user/info 401 → 延迟不显示');
    });
  });
}

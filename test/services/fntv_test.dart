import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/services/fntv/fntv_auth.dart';
import 'package:himi_syncwatch/services/fntv/fntv_client.dart';
import 'package:himi_syncwatch/services/fntv/fntv_media_server_service.dart';
import 'package:himi_syncwatch/services/media_auth_headers.dart';
import 'package:http/testing.dart';

void main() {
  group('① Authx 签名（Python hashlib 交叉向量，防循环定义）', () {
    test('GET 空 body 向量', () {
      final header = genFnAuthx('/v/api/v1/mediadb/list',
          nonce: '123456', timestampMs: '1700000000000');
      expect(header,
          'nonce=123456&timestamp=1700000000000&sign=e66026ea494b211557f15d2d1e2a3c46');
    });

    test('POST body 向量（nonce 追加 + 紧凑序列化）', () {
      const body = '{"item_guid":"abc","nonce":"654321"}';
      final header = genFnAuthx('/v/api/v1/play/info',
          bodyStr: body, nonce: '234567', timestampMs: '1700000000001');
      expect(header,
          'nonce=234567&timestamp=1700000000001&sign=7d32b04064c7cf68e094bc2cfa118022');
    });

    test('fnSignedBody：业务体末尾追加 nonce，紧凑无空格', () {
      final body = fnSignedBody({'item_guid': 'abc'}, nonce: '654321');
      expect(body, '{"item_guid":"abc","nonce":"654321"}');
    });

    test('fnStringToUuid 向量（sha1 前 16 字节 8-4-4-4-12）', () {
      expect(fnStringToUuid('admin'), 'd033e22a-e348-aeb5-660f-c2140aec3585');
      expect(fnStringToUuid(''),
          '00000000-0000-0000-0000-000000000000');
    });
  });

  group('② FnTvClient（mock HTTP：登录/端点/401 重登）', () {
    test('登录拿 token 并回传 onTokenRefresh', () async {
      String? saved;
      final client = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        password: 'p',
        onTokenRefresh: (t) => saved = t,
        client: MockClient((req) async {
          expect(req.url.path, '/v/api/v1/login');
          expect(req.headers['Authx'], contains('sign='));
          expect(req.headers['Cookie'], 'mode=relay');
          final body = jsonDecode(utf8.decode(req.bodyBytes)) as Map;
          expect(body['app_name'], 'trimemedia-web');
          expect(body['username'], 'u');
          expect(body['nonce'], isNotEmpty);
          return Response('{"token":"tok1"}', 200);
        }),
      );
      expect(await client.login(), 'tok1');
      expect(saved, 'tok1');
      client.dispose();
    });

    test('401 自动重登并重放请求', () async {
      var loginCalls = 0;
      var listCalls = 0;
      final client = FnTvClient(
        baseUrl: 'http://nas:8005/',
        username: 'u',
        password: 'p',
        token: 'expired',
        client: MockClient((req) async {
          if (req.url.path == '/v/api/v1/login') {
            loginCalls++;
            return Response('{"token":"fresh"}', 200);
          }
          listCalls++;
          // 首次 401（旧 token）、重放 200（新 token）。
          return req.headers['Authorization'] == 'fresh'
              ? Response('[]', 200)
              : Response('{}', 401);
        }),
      );
      final data = await client.call('get', '/v/api/v1/mediadb/list');
      expect(data, isA<List>());
      expect(loginCalls, 1);
      expect(listCalls, 2);
      client.dispose();
    });

    test('端点拼接与 URL 规则（海报/直链/字幕）', () async {
      final client = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        token: 't',
        client: MockClient((req) async {
          if (req.url.path == '/v/api/v1/episode/list/s1') {
            return Response('["e1"]', 200);
          }
          if (req.url.path == '/v/api/v1/subtitle/dl/sub1') {
            return Response.bytes('1\n00:00:01,000 --> 00:00:02,000\nhi\n'.codeUnits, 200);
          }
          return Response('{}', 404);
        }),
      );
      expect(await client.episodeList('s1'), ['e1']);
      expect(client.imageUrl('/p/a.jpg'),
          'http://nas:8005/v/api/v1/sys/img/p/a.jpg?w=400');
      expect(client.videoUrl('m1'), 'http://nas:8005/v/api/v1/media/range/m1');
      final hdr = client.videoUrlHeaders('m1');
      // media/range 鉴权口径 = Authorization + Cookie（无 Authx，长播放不过期）。
      expect(hdr['Authorization'], 't');
      expect(hdr['Cookie'], 'mode=relay');
      expect(hdr.containsKey('Authx'), isFalse);
      // 字幕 raw：字节原样。
      final bytes = await client.downloadSubtitle('sub1');
      expect(String.fromCharCodes(bytes), contains('-->'));
      client.dispose();
    });

    test('响应信封解包 {code,msg,data} 与 invalid sign 重签', () async {
      var calls = 0;
      final client = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        token: 't',
        client: MockClient((req) async {
          calls++;
          // 首次回信封 code=0 → 应解包出 data。
          return Response('{"code":0,"msg":"","data":{"total":1,"list":["a"]}}',
              200);
        }),
      );
      final data = await client.itemList(parentGuid: 'p1');
      expect(data.total, 1);
      expect(data.items, ['a']);
      expect(calls, 1);
      client.dispose();

      // invalid sign → 换 nonce 重签一次后成功。
      var attempts = 0;
      final client2 = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        token: 't',
        client: MockClient((req) async {
          attempts++;
          return attempts == 1
              ? Response('{"code":-1,"msg":"invalid sign"}', 200)
              : Response('{"code":0,"msg":"","data":"ok"}', 200);
        }),
      );
      expect(await client2.call('post', '/v/api/v1/play/info',
          data: {'item_guid': 'g'}), 'ok');
      expect(attempts, 2);
      client2.dispose();
    });

    test('业务错误码 → FnTvException（带 msg）', () async {
      final client = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        token: 't',
        client: MockClient((req) async => Response.bytes(
            utf8.encode('{"code":40001,"msg":"参数错误"}'), 200)),
      );
      await expectLater(
          client.itemDetail('g'),
          throwsA(isA<FnTvException>()
              .having((e) => e.message, 'message', contains('参数错误'))));
      client.dispose();
    });
  });

  group('③ EmbyServerConfig.serverType（序列化向后兼容）', () {
    test('旧 JSON 无字段 → emby；新类型往返；非法值回落 emby', () {
      final legacy = EmbyServerConfig.fromJson(const {
        'id': 'x',
        'serverUrl': 'http://e',
        'serverName': 'n',
        'serverId': 's',
        'username': 'u',
      });
      expect(legacy.serverType, ServerTypes.emby);
      expect(legacy.password, isNull);

      final fn = EmbyServerConfig(
        id: 'f1',
        serverType: ServerTypes.fnos,
        password: 'pw',
        serverUrl: 'http://nas:8005',
        serverName: '飞牛',
        serverId: '',
        username: 'admin',
      );
      final back = EmbyServerConfig.fromJson(fn.toJson());
      expect(back.serverType, ServerTypes.fnos);
      expect(back.password, 'pw');

      final bad = EmbyServerConfig.fromJson(
          const {'id': 'b', 'serverType': 'jellyfin'});
      expect(bad.serverType, ServerTypes.emby);
    });
  });

  group('④ mediaAuthHeaders（URL 形态鉴权头）', () {
    test('Emby URL → X-Emby-Token（历史口径不变）', () {
      final h = mediaAuthHeaders('http://e/Videos/x/stream?static=true', 'tok');
      expect(h, {'X-Emby-Token': 'tok'});
    });

    test('空 token → 空 Map（调用方跳过 setHttpHeaders）', () {
      expect(mediaAuthHeaders('http://e/Videos/x/stream', ''), isEmpty);
    });

    test('飞牛 media/range → Authorization+Cookie 无 Authx（防时间戳过期）', () {
      final h = mediaAuthHeaders(
          'http://nas:8005/v/api/v1/media/range/m1', 'tok');
      expect(h['Authorization'], 'tok');
      expect(h['Cookie'], 'mode=relay');
      expect(h.containsKey('Authx'), isFalse);
    });

    test('飞牛非媒体端点（字幕）→ 带 Authx 签名', () {
      final h = mediaAuthHeaders(
          'http://nas:8005/v/api/v1/subtitle/dl/s1', 'tok');
      expect(h['Authx'], contains('sign='));
      expect(h['Authorization'], 'tok');
    });
  });

  group('⑤ FnTvMediaServerService 映射（fnOS JSON → MediaItem）', () {
    final svc = FnTvMediaServerService(
      baseUrl: 'http://nas:8005',
      username: 'u',
      token: 't',
      client: FnTvClient(baseUrl: 'http://nas:8005', username: 'u', token: 't'),
    );

    test('条目字段映射（类型/时长秒→ticks/断点/已看）', () {
      final item = svc.mapItem({
        'guid': 'g1',
        'title': '测试集',
        'type': 'Episode',
        'overview': '简介',
        'duration': 1440,
        'ts': 600,
        'season_number': 2,
        'episode_number': 5,
        'air_date': '2025-03-01',
        'watched': 1,
        'vote_average': 8.2,
      });
      expect(item.id, 'g1');
      expect(item.name, '测试集');
      expect(item.type, 'Episode');
      expect(item.indexNumber, 5);
      expect(item.parentIndexNumber, 2);
      expect(item.isWatched, isTrue);
      expect(item.year, '2025');
      // duration 1440s → 1440×10^7 ticks（fnOS 语义为秒）。
      expect(item.runTimeTicks, 1440 * 10000000);
      expect(item.playbackPositionMs, 600 * 1000);
      expect(item.communityRating, 8.2);
    });

    test('TV→Series / Video→Movie / Directory→Folder 类型映射', () {
      expect(svc.mapItem({'type': 'TV'}).type, 'Series');
      expect(svc.mapItem({'type': 'Video'}).type, 'Movie');
      expect(svc.mapItem({'type': 'Directory'}).type, 'Folder');
    });

    test('duration 毫秒防御（>100000 视为 ms）', () {
      expect(FnTvMediaServerService.fnDurationMs(1440), 1440 * 1000);
      expect(FnTvMediaServerService.fnDurationMs(5400000), 5400000);
      expect(FnTvMediaServerService.fnDurationMs(0), 0);
    });
  });
}

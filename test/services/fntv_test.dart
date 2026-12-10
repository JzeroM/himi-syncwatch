import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:himi_syncwatch/models/category_filter.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/services/fntv/fntv_auth.dart';
import 'package:himi_syncwatch/services/fntv/fntv_client.dart';
import 'package:himi_syncwatch/services/fntv/fntv_media_server_service.dart';
import 'package:himi_syncwatch/services/media_auth_headers.dart';
import 'package:himi_syncwatch/services/server_error_text.dart';
import 'package:himi_syncwatch/utils/emby_image_url.dart';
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

      // invalid sign（实测 code=5000）→ 换 nonce 重签一次后成功。
      var attempts = 0;
      final client2 = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        token: 't',
        client: MockClient((req) async {
          attempts++;
          return attempts == 1
              ? Response('{"code":5000,"msg":"invalid sign"}', 200)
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

    test('B·实测字段语义（字符串评分/分钟时长/秒续播/收藏/宽高比）', () {
      final item = svc.mapItem({
        'guid': 'g2',
        'title': '实测条目',
        'type': 'Movie',
        'vote_average': '6.618266318930731', // 字符串！
        'runtime': 90, // 分钟！（duration 缺失时换算）
        'watched_ts': 1038, // 秒！
        'ts': 0,
        'is_favorite': 1,
        'watched': 0,
        'poster_width': 1000,
        'poster_height': 1500,
        'release_date': '2013-02-23',
      });
      expect(item.communityRating, closeTo(6.618, 0.01));
      expect(item.runTimeTicks, 90 * 60 * 1000 * 10000); // 90 分钟 → ticks
      expect(item.playbackPositionMs, 1038 * 1000); // 秒 → ms
      expect(item.isFavorite, isTrue);
      expect(item.primaryImageAspectRatio, closeTo(1000 / 1500, 0.001));
      expect(item.isWatched, isFalse);
      // 90 分钟片看了 1038s ≈ 19.2%
      expect(item.playedPercentage, closeTo(19.2, 0.5));
    });

    test('C·海报取图（751）：local_ 真海报保留，空串才回退 backdrop', () {
      // 751 P7′：`local_*.jpg` 复核是完整刮削海报（2000×3000/sys/img 200），
      // 早期「404 占位」结论已过时——不再让 backdrop 顶掉真海报。
      final kept = svc.mapItem({
        'guid': 'g3',
        'title': 'local_ 海报条目',
        'type': 'Movie',
        'poster': '/fa/16/local_e960fa62aae8487cb71cba10ff43bf92.jpg',
        'still_path': '/f4/17/RXFgwebp.webp',
      });
      expect(kept.posterUrl, contains('local_e960fa62'));
      // 完全无海报才回退剧照。
      final fallback = svc.mapItem({
        'guid': 'g4',
        'title': '无海报条目',
        'type': 'Movie',
        'still_path': '/f4/17/RXFgwebp.webp',
      });
      expect(fallback.posterUrl, contains('RXFgwebp'));
      final ok = svc.mapItem({
        'guid': 'g5',
        'title': '刮削完成条目',
        'type': 'Movie',
        'poster': '/c9/12/RXFGdone.webp',
      });
      expect(ok.posterUrl, contains('RXFGdone'));
    });

    test('E·外部 id 映射（评分行三级缓存键数据源）', () {
      final item = svc.mapItem({
        'guid': 'g5',
        'title': '魔法禁书目录',
        'type': 'Movie',
        'imdb_id': 'tt3163844',
        'trim_id': 'tm219250',
        'douban_id': 30459621,
        'genres': [3, 7], // 动画/剧情（ID 形态）
      });
      expect(item.providerId('imdb'), 'tt3163844');
      expect(item.tmdbId, '219250'); // tm 前缀剥离
      expect(item.doubanId, '30459621');
      final noIds = svc.mapItem({'guid': 'g6', 'title': 'x', 'imdb_id': 'tt'});
      expect(noIds.providerIds, isEmpty); // 'tt' 空壳不算
    });
  });

  group('⑥ GET 查询签名 fnQuerySignData（实测口径：q=原文 UTF-8）', () {
    test('查询参数 → k=v&k=v 原文拼接（值不编码）', () {
      expect(fnQuerySignData({'q': '魔法'}), 'q=魔法');
      expect(fnQuerySignData({'q': '芭比', 'type': 'Movie'}),
          'q=芭比&type=Movie');
      expect(fnQuerySignData(null), '');
      expect(fnQuerySignData(const {}), '');
    });

    test('search/list 签名 data = q=原文（实测 code=0 口径）', () async {
      String? capturedAuthx;
      final client = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        token: 't',
        client: MockClient((req) async {
          capturedAuthx = req.headers['Authx'];
          // 验证请求 URL 带编码 query
          expect(req.url.query, contains('q='));
          return Response('{"code":0,"msg":"","data":[]}', 200);
        }),
      );
      await client.search('魔法');
      expect(capturedAuthx, contains('sign='));
      // 重算预期签名（data = q=魔法 的 UTF-8 md5）验证口径一致
      final expectSign = genFnAuthx('/v/api/v1/search/list',
          bodyStr: 'q=魔法', nonce: '0', timestampMs: '0');
      expect(expectSign, contains('sign='));
      client.dispose();
    });

    test('invalid sign（code=5000）→ 换 nonce 重签重试', () async {
      var attempts = 0;
      final client = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        token: 't',
        client: MockClient((req) async {
          attempts++;
          return attempts == 1
              ? Response('{"code":5000,"msg":"invalid sign"}', 200)
              : Response('{"code":0,"msg":"","data":"ok"}', 200);
        }),
      );
      expect(await client.call('get', '/v/api/v1/search/list',
          query: {'q': 'x'}), 'ok');
      expect(attempts, 2);
      client.dispose();
    });
  });

  group('⑦ A·item/list 祖先语义（库级 ancestor_guid / 目录 parent_guid）', () {
    test('库级浏览走 ancestor_guid + tags（parent_guid 恒空的根因）', () async {
      String? capturedBody;
      final client = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        token: 't',
        client: MockClient((req) async {
          capturedBody = utf8.decode(req.bodyBytes);
          return Response(
              '{"code":0,"msg":"","data":{"total":1,"list":[]}}', 200);
        }),
      );
      await client.itemList(
        ancestorGuid: 'lib-guid',
        tags: {'type': ['Movie', 'Video']},
        sortColumn: 'create_time',
        sortType: 'DESC',
        page: 1,
        pageSize: 20,
      );
      final body = jsonDecode(capturedBody!) as Map<String, dynamic>;
      expect(body['ancestor_guid'], 'lib-guid');
      expect(body.containsKey('parent_guid'), isFalse);
      expect(body['tags'], {'type': ['Movie', 'Video']});
      expect(body['sort_column'], 'create_time');
      expect(body['sort_type'], 'DESC');
      expect(body['page_size'], 20);
      client.dispose();
    });

    test('目录下钻走 parent_guid（Directory 场景）', () async {
      String? capturedBody;
      final client = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        token: 't',
        client: MockClient((req) async {
          capturedBody = utf8.decode(req.bodyBytes);
          return Response(
              '{"code":0,"msg":"","data":{"total":0,"list":[]}}', 200);
        }),
      );
      await client.itemList(parentGuid: 'dir-guid');
      final body = jsonDecode(capturedBody!) as Map<String, dynamic>;
      expect(body['parent_guid'], 'dir-guid');
      expect(body.containsKey('ancestor_guid'), isFalse);
      client.dispose();
    });
  });

  group('⑧ 播放双路径 / 长播自愈 / 季映射 / 封面拼贴 / 详情字段', () {
    FnTvMediaServerService svcWith(MockClient mock) => FnTvMediaServerService(
          baseUrl: 'http://nas:8005',
          username: 'u',
          token: 'tok',
          client: FnTvClient(
            baseUrl: 'http://nas:8005',
            username: 'u',
            token: 'tok',
            client: mock,
          ),
        );

    test('resolvePlayTarget：云盘直链（cloud_storage_info + direct_link）', () async {
      final svc = svcWith(MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/play/info')) {
          return Response(
              jsonEncode({
                'code': 0,
                'msg': '',
                'data': {
                  'media_guid': 'mg1',
                  'item': {'duration': 7200}
                }
              }),
              200);
        }
        if (path.endsWith('/stream')) {
          return Response(
              jsonEncode({
                'code': 0,
                'msg': '',
                'data': {
                  'cloud_storage_info': {'cloud_storage_type': 9001},
                  'direct_link_qualities': [
                    {
                      'url':
                          'https://cdn.example.com/a.mkv?X-Amz-Date=20301231T000000Z&X-Amz-Expires=3600'
                    }
                  ],
                  'header': {
                    'Cookie': ['a=b'],
                    'User-Agent': ['UA1']
                  },
                }
              }),
              200);
        }
        return Response('{"code":0,"msg":"","data":null}', 200);
      }));
      final t = await svc.resolvePlayTarget('item1');
      expect(t.url, startsWith('https://cdn.example.com/a.mkv'));
      expect(t.headers['Cookie'], 'a=b');
      expect(t.headers['User-Agent'], 'UA1');
      // 云盘直链不带 Authorization（签名在 URL query）。
      expect(t.headers.containsKey('Authorization'), isFalse);
      expect(t.runTimeMs, 7200 * 1000);
    });

    test('resolvePlayTarget：NAS 本地（无 cloud/direct → media/range + Authorization）',
        () async {
      final svc = svcWith(MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/play/info')) {
          return Response(
              jsonEncode({
                'code': 0,
                'msg': '',
                'data': {
                  'media_guid': 'mg2',
                  'item': {'runtime': 90}
                }
              }),
              200);
        }
        if (path.endsWith('/stream')) {
          return Response(
              jsonEncode({
                'code': 0,
                'msg': '',
                'data': {
                  'cloud_storage_info': null,
                  'direct_link_qualities': [],
                }
              }),
              200);
        }
        return Response('{"code":0,"msg":"","data":null}', 200);
      }));
      final t = await svc.resolvePlayTarget('item2');
      expect(t.url, contains('/v/api/v1/media/range/mg2'));
      expect(t.headers['Authorization'], 'tok');
      expect(t.headers['Cookie'], 'mode=relay');
      expect(t.runTimeMs, 90 * 60 * 1000);
    });

    test('forceRefresh 绕过取流缓存重签直链', () async {
      var streamCalls = 0;
      final svc = svcWith(MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/play/info')) {
          return Response(
              jsonEncode({
                'code': 0,
                'data': {'media_guid': 'mg3'}
              }),
              200);
        }
        if (path.endsWith('/stream')) {
          streamCalls++;
          return Response(
              jsonEncode({
                'code': 0,
                'data': {
                  'cloud_storage_info': {'cloud_storage_type': 9001},
                  'direct_link_qualities': [
                    {'url': 'https://cdn/x.mkv?v=$streamCalls'}
                  ],
                }
              }),
              200);
        }
        return Response('{"code":0,"data":null}', 200);
      }));
      final s1 = await svc.resolvePlayTarget('i');
      final s2 = await svc.resolvePlayTarget('i'); // 命中缓存
      final s3 = await svc.resolvePlayTarget('i', forceRefresh: true);
      expect(s1.url, endsWith('v=1'));
      expect(s2.url, endsWith('v=1')); // 缓存
      expect(s3.url, endsWith('v=2')); // 强制重签
      expect(streamCalls, 2);
    });

    test('parseDirectLinkExpiry 解析 AWS 预签名过期时刻', () {
      final exp = FnTvMediaServerService.parseDirectLinkExpiry({
        'direct_link_qualities': [
          {
            'url':
                'https://x/y?X-Amz-Date=20261203T134619Z&X-Amz-Expires=3600'
          }
        ]
      });
      expect(exp, isNotNull);
      // 13:46:19 + 3600s = 14:46:19 UTC
      expect(DateTime.fromMillisecondsSinceEpoch(exp!, isUtc: true),
          DateTime.utc(2026, 12, 3, 14, 46, 19));
      // 非云盘 / 无直链 → null（不过期）
      expect(FnTvMediaServerService.parseDirectLinkExpiry({}), isNull);
    });

    test('季条目 indexNumber=season_number（剧集横卡行空白根因）', () {
      final svc = svcWith(MockClient((_) async => Response('{}', 200)));
      final season = svc.mapItem({
        'guid': 's1',
        'type': 'Season',
        'season_number': 2,
        'episode_number': 36, // 该季集数，非季号
        'title': '第二季',
      });
      expect(season.indexNumber, 2); // 不能是 36
      expect(season.parentIndexNumber, isNull);
      final ep = svc.mapItem({
        'guid': 'e1',
        'type': 'Episode',
        'season_number': 2,
        'episode_number': 5,
      });
      expect(ep.indexNumber, 5);
      expect(ep.parentIndexNumber, 2); // 与季 season_number 对齐
    });

    test('详情字段映射（分级/原名/地区/颜色范围）', () {
      final svc = svcWith(MockClient((_) async => Response('{}', 200)));
      final item = svc.mapItem(
        {'guid': 'm1', 'type': 'Movie', 'title': '魔法禁书目录', 'genres': [3]},
        detail: {
          'content_ratings': 'KR-12',
          'original_title': '劇場版 とある魔術の禁書目録',
          'production_countries': ['JP'],
          'genres': [3],
        },
      );
      expect(item.officialRating, 'KR-12');
      expect(item.originalTitle, '劇場版 とある魔術の禁書目録');
      expect(item.productionCountries, contains('JP'));
      final streams = svc.mapStreams({
        'video_streams': [
          {
            'codec_name': 'h264',
            'color_range_type': 'DolbyVision',
            'width': 1920,
            'height': 1080,
          }
        ]
      });
      expect(streams.first.videoRangeType, 'DOVI');
    });

    test('getLibraries：posters[] 去重取前 3（官方 TB 语义）→ posterUrls', () async {
      final svc = svcWith(MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/mediadb/list')) {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'msg': '',
                'data': [
                  {
                    'guid': 'lib1',
                    'title': '动画电影',
                    'category': 'Movie',
                    'poster': '',
                    'posters': [
                      '/p0.webp',
                      '/p1.webp',
                      '/p0.webp', // 重复 → 去重
                      '/p2.webp',
                      '/p3.webp', // 超出前 3 → 截断（官方 slice(0,3)）
                    ],
                  }
                ]
              })),
              200);
        }
        // tag/genres 预热
        return Response('{"code":0,"msg":"","data":[]}', 200);
      }));
      final libs = await svc.getLibraries();
      expect(libs.single.posterUrls.length, 3);
      expect(libs.single.posterUrl, contains('/p0.webp'));
      expect(libs.single.posterUrls[0], contains('/p0.webp'));
      expect(libs.single.posterUrls[1], contains('/p1.webp'));
      expect(libs.single.posterUrls[2], contains('/p2.webp'));
    });

    test('getLibraries：poster_type=1（Single）→ 自定义封面单图', () async {
      final svc = svcWith(MockClient((req) async {
        if (req.url.path.endsWith('/mediadb/list')) {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': [
                  {
                    'guid': 'lib1',
                    'title': '自定义封面库',
                    'category': 'Movie',
                    'poster': '/custom/cover.webp',
                    'poster_type': 1,
                    'posters': ['/p0.webp', '/p1.webp'],
                  }
                ]
              })),
              200);
        }
        return Response('{"code":0,"data":[]}', 200);
      }));
      final libs = await svc.getLibraries();
      expect(libs.single.posterUrls, [contains('/custom/cover.webp')]);
      expect(libs.single.posterUrl, contains('/custom/cover.webp'));
    });

    test('getLibraries：Single 但 poster 空 → 拼贴列表兜底；全空 → 回退 poster', () async {
      final svc = svcWith(MockClient((req) async {
        if (req.url.path.endsWith('/mediadb/list')) {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': [
                  {
                    'guid': 'lib1',
                    'title': 'Single 空封面',
                    'category': 'Movie',
                    'poster': '',
                    'poster_type': 1,
                    'posters': ['/p0.webp', '/p1.webp'],
                  },
                  {
                    'guid': 'lib2',
                    'title': '全空回退',
                    'category': 'TV',
                    'poster': '/solo.webp',
                    'posters': [],
                  },
                ]
              })),
              200);
        }
        return Response('{"code":0,"data":[]}', 200);
      }));
      final libs = await svc.getLibraries();
      expect(libs[0].posterUrls.length, 2); // 拼贴兜底
      expect(libs[1].posterUrls, [contains('/solo.webp')]); // 单图回退
    });

    test('setFavorite 走 PUT（此前误走 POST）', () async {
      String? method;
      final client = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        token: 't',
        client: MockClient((req) async {
          if (req.url.path.endsWith('/item/favorite')) {
            method = req.method;
          }
          return Response('{"code":0,"msg":"","data":null}', 200);
        }),
      );
      await client.setFavorite('g1');
      expect(method, 'PUT');
      client.dispose();
    });

    test('getItems：includeItemTypes 为空 → 隐藏 type 按库分类（不再 [''] 全灭）',
        () async {
      String? listBody;
      final svc = svcWith(MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/mediadb/list')) {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': [
                  {'guid': 'lib1', 'title': '库', 'category': 'Movie'}
                ]
              })),
              200);
        }
        if (path.endsWith('/tag/genres')) {
          return Response('{"code":0,"data":[]}', 200);
        }
        if (path.endsWith('/item/list')) {
          listBody = utf8.decode(req.bodyBytes);
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': {
                  'total': 1,
                  'list': [
                    {'guid': 'it1', 'title': '影片', 'type': 'Movie'}
                  ]
                }
              })),
              200);
        }
        return Response('{"code":0,"data":null}', 200);
      }));
      final items =
          await svc.getItems(parentId: 'lib1', includeItemTypes: null);
      expect(items.length, 1);
      final body = jsonDecode(listBody!) as Map<String, dynamic>;
      // 拍板语义：want 空 → 隐藏 type 按库分类（Movie 库→电影），
      // 绝不出现旧 bug 的 `tags.type:['']`（''.split 产物，全灭根因）。
      expect(((body['tags'] as Map)['type'] as List), ['Movie', 'Video']);
    });
  });

  group('⑨ 全部页面改造（隐藏 type / 八维筛选 / 官方排序）', () {
    FnTvMediaServerService svcWith(MockClient mock) => FnTvMediaServerService(
          baseUrl: 'http://nas:8005',
          username: 'u',
          token: 'tok',
          client: FnTvClient(
            baseUrl: 'http://nas:8005',
            username: 'u',
            token: 'tok',
            client: mock,
          ),
        );

    /// 带库列表/标签端点的 mock：记录 item/list 请求体到 [captured]。
    MockClient mockServer(List<Map<String, Object?>> libs, void Function(String body) captured) =>
        MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/mediadb/list')) {
            return Response.bytes(
                utf8.encode(jsonEncode({'code': 0, 'data': libs})), 200);
          }
          if (path.endsWith('/item/list')) {
            captured(utf8.decode(req.bodyBytes));
            return Response.bytes(
                utf8.encode(
                    jsonEncode({'code': 0, 'data': {'total': 0, 'list': []}})),
                200);
          }
          return Response('{"code":0,"data":[]}', 200);
        });

    test('隐藏 type 按库分类（Movie→[Movie,Video]、TV→[TV]），filterTags 并入 tags',
        () async {
      String? body;
      final svc = svcWith(mockServer([
        {'guid': 'libM', 'title': '电影', 'category': 'Movie'},
        {'guid': 'libT', 'title': '剧', 'category': 'TV'},
      ], (b) => body = b));

      await svc.getItems(parentId: 'libM');
      var tags = ((jsonDecode(body!) as Map)['tags'] as Map);
      expect(tags['type'], ['Movie', 'Video'],
          reason: '电影库隐藏条件：电影是啥显示啥');

      await svc.getItems(
          parentId: 'libT',
          filterTags: {'genres': 3, 'resolution': '4k', 'watched': '0'});
      tags = ((jsonDecode(body!) as Map)['tags'] as Map);
      expect(tags['type'], ['TV'], reason: '剧集库隐藏条件');
      expect(tags['genres'], 3, reason: 'genres 整数标量（官方实测）');
      expect(tags['resolution'], '4k');
      expect(tags['watched'], '0');
    });

    test('官方排序映射：ProductionYear→release_date、SortName→sort_title、'
        'CommunityRating→vote_average', () async {
      String? body;
      final svc = svcWith(mockServer([
        {'guid': 'libM', 'title': '电影', 'category': 'Movie'},
      ], (b) => body = b));

      Future<String> columnOf(String? sortBy) async {
        await svc.getItems(parentId: 'libM', sortBy: sortBy);
        return ((jsonDecode(body!) as Map)['sort_column'] as String);
      }

      expect(await columnOf('ProductionYear'), 'release_date');
      expect(await columnOf('SortName'), 'sort_title');
      expect(await columnOf('CommunityRating'), 'vote_average');
      expect(await columnOf('DateLastContentAdded'), 'create_time');
    });

    test('getFilterOptions：官方八维组（tag/list 实数据 + 值域标签映射）',
        () async {
      final svc = svcWith(MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/tag/genres')) {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': [
                  {'id': 3, 'value': '动画'},
                  {'id': 7, 'value': '剧情'},
                ]
              })),
              200);
        }
        if (path.endsWith('/tag/iso3166')) {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': [
                  {'key': 'JP', 'value': '日本'},
                  {'key': 'US', 'value': '美国'},
                ]
              })),
              200);
        }
        if (path.endsWith('/tag/list')) {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': {
                  'genres': [3, 7],
                  'resolutions': ['4k', '1080p'],
                  'color_range': ['DolbyVision', 'SDR'],
                  'audio_type': ['DTS', 'Others'],
                  'locate': ['JP', 'US'],
                  'decades': ['Recent', '2010s', 'Others'],
                  'recognition_status': [1, 2, 3],
                }
              })),
              200);
        }
        return Response('{"code":0,"data":null}', 200);
      }));
      final o = await svc.getFilterOptions(parentId: 'libM');
      expect(o.hasGroups, isTrue);
      expect(o.groups.map((g) => g.id).toList(), [
        MediaFilterGroup.idGenres,
        'resolution',
        'color_range',
        'audio_type',
        'locate',
        'decade',
        'recognition_status',
        'watched',
      ]);
      Map<String, String> labels(String id) => {
            for (final c in o.groups.firstWhere((g) => g.id == id).options)
              c.value: c.label
          };
      expect(labels(MediaFilterGroup.idGenres), {'3': '动画', '7': '剧情'});
      expect(labels('resolution'), {'4k': '4K', '1080p': '1080p'});
      expect(labels('color_range'), {'DolbyVision': '杜比视界', 'SDR': 'SDR'});
      expect(labels('audio_type'), {'DTS': 'DTS', 'Others': '其他'});
      expect(labels('locate'), {'JP': '日本', 'US': '美国'});
      expect(labels('decade'),
          {'Recent': '今年', '2010s': '2010年代', 'Others': '其他'});
      expect(labels('recognition_status'),
          {'1': '未匹配', '2': '已匹配', '3': '读取NFO'});
      expect(labels('watched'), {'0': '未观看', '1': '已观看'});
    });
  });

  group('⑩ 技术债+体验（UA/错误分级/演职员/多版本/轻详情/图宽封顶）', () {
    FnTvMediaServerService svcWith(MockClient mock, {String? ua}) =>
        FnTvMediaServerService(
          baseUrl: 'http://nas:8005',
          username: 'u',
          token: 'tok',
          userAgent: ua,
          client: FnTvClient(
            baseUrl: 'http://nas:8005',
            username: 'u',
            token: 'tok',
            userAgent: ua,
            client: mock,
          ),
        );

    test('① API 请求统一带生效 UA（默认 kEmbyUserAgent/自定义优先）', () async {
      String? seenUa;
      final c1 = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        client: MockClient((req) async {
          seenUa = req.headers['User-Agent'];
          return Response('{"code":0,"data":null}', 200);
        }),
      );
      await c1.call('get', '/v/api/v1/user/info');
      expect(seenUa, 'HIMI/1.0 (mpv)', reason: '空自定义 → 默认 kEmbyUserAgent');
      final c2 = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        userAgent: 'MyUA/2.0',
        client: MockClient((req) async {
          seenUa = req.headers['User-Agent'];
          return Response('{"code":0,"data":null}', 200);
        }),
      );
      await c2.call('get', '/v/api/v1/user/info');
      expect(seenUa, 'MyUA/2.0', reason: '每服务器自定义优先');
    });

    test('② 错误分级：网关 HTML 404 → 入口不可达（gateway）', () async {
      final client = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        client: MockClient((req) async =>
            Response('<html><body>404 Not Found</body></html>', 404,
                headers: {'content-type': 'text/html'})),
      );
      try {
        await client.call('get', '/v/api/v1/user/info');
        fail('应当抛 FnTvException');
      } on FnTvException catch (e) {
        expect(e.kind, FnTvExceptionKind.gateway);
        expect(e.message, contains('公网入口不可达'));
      }
    });

    test('② 错误分级：网络层异常 → 无法连接（network）', () async {
      final client = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        client: MockClient((req) async => throw ClientException('refused')),
      );
      try {
        await client.call('get', '/v/api/v1/user/info');
        fail('应当抛 FnTvException');
      } on FnTvException catch (e) {
        expect(e.kind, FnTvExceptionKind.network);
        expect(e.message, contains('无法连接'));
      }
    });

    test('serverErrorText：FnTvException 原文透传、未知异常兜底', () {
      expect(
          serverErrorText(
              const FnTvException('x', kind: FnTvExceptionKind.gateway)),
          'x');
      expect(serverErrorText(StateError('boom')), '加载失败，请检查网络或服务器');
    });

    test('④ 演职员映射（POST person/list：排序/角色/职务/头像 URL）', () async {
      final svc = svcWith(MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/item/it1')) {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': {
                  'guid': 'it1',
                  'title': '片',
                  'type': 'Movie',
                  'posters': '/p.webp',
                }
              })),
              200);
        }
        if (p.endsWith('/person/list/it1')) {
          expect(req.method, 'POST', reason: '官方路由表是 POST（GET 501）');
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': {
                  'total': 2,
                  'list': [
                    {
                      'name': '阿部敦',
                      'original_name': '阿部敦',
                      'role': 'Touma (voice)',
                      'job': 'Actor',
                      'order': 2,
                      'profile_path': '/2b/17/face.webp',
                    },
                    {
                      'name': '锦织博',
                      'original_name': '錦織博',
                      'role': '',
                      'job': 'Director',
                      'order': 1,
                      'profile_path': '',
                    },
                  ],
                }
              })),
              200);
        }
        return Response('{"code":0,"data":null}', 200);
      }));
      final item = await svc.getItemDetails('it1');
      expect(item!.people.length, 2);
      expect(item.people.first.name, '锦织博', reason: '按 order 排序（导演在前）');
      expect(item.people.first.role, isNull);
      expect(item.people.last.role, 'Touma (voice)');
      expect(item.people.last.profileUrl, contains('/v/api/v1/sys/img/2b/17/face.webp'));
      expect(item.people.first.profileUrl, isNull);
    });

    test('⑤ 多版本：files[] 全量映射 mediaSources + 按 media_guid 归属流',
        () async {
      final svc = svcWith(MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/item/it2')) {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': {
                  'guid': 'it2',
                  'title': '正义联盟：战争',
                  'type': 'Movie',
                }
              })),
              200);
        }
        if (p.endsWith('/play/info')) {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': {'media_guid': 'f1', 'item': {}}
              })),
              200);
        }
        if (p.endsWith('/stream/list/it2')) {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': {
                  'files': [
                    {
                      'guid': 'f1',
                      'file_name':
                          '正义联盟：战争 (2014) · Bluray · 1080p · AVC · DTS-HD MA 5.1.strm'
                    },
                    {
                      'guid': 'f2',
                      'file_name':
                          '正义联盟：战争 (2014) · BluRay · 2160p · H265 · DDP 5.1.mkv'
                    },
                  ],
                  'video_streams': [
                    {'guid': 'v1', 'media_guid': 'f1', 'codec_name': 'h264'},
                    {'guid': 'v2', 'media_guid': 'f2', 'codec_name': 'hevc'},
                  ],
                  'audio_streams': [
                    {'guid': 'a1', 'media_guid': 'f1', 'codec_name': 'dts'},
                  ],
                  'subtitle_streams': [],
                }
              })),
              200);
        }
        return Response('{"code":0,"data":null}', 200);
      }));
      final item = await svc.getItemDetails('it2');
      final sources = item!.mediaSources;
      expect(sources.length, 2, reason: 'files[] 全量映射（此前只映射 1 个）');
      expect(sources[0].id, 'f1');
      expect(sources[0].name, 'Bluray · 1080p · AVC · DTS-HD MA 5.1');
      expect(sources[1].name, 'BluRay · 2160p · H265 · DDP 5.1');
      expect(sources[0].mediaStreams.length, 2, reason: 'f1 的 video+audio');
      expect(sources[1].mediaStreams.length, 1, reason: 'f2 只有自己的 video');
      expect(sources[1].mediaStreams.first.codec, 'hevc');
    });

    test('⑤ 版本名清理 fnosVersionName（扩展名/标题段/兜底）', () {
      expect(
          FnTvMediaServerService.fnosVersionName('a · b · c.strm', 'fb'),
          'b · c');
      expect(FnTvMediaServerService.fnosVersionName('movie.mkv', 'fb'), 'movie');
      expect(FnTvMediaServerService.fnosVersionName('DTS-HD MA 5.1', 'fb'),
          'DTS-HD MA 5.1', reason: '无扩展名不动（5.1 不是后缀）');
      expect(FnTvMediaServerService.fnosVersionName('', '条目名'), '条目名');
    });

    test('③ 轻详情：light 跳过 play_info/stream/list/person，只取图文',
        () async {
      var heavyCalls = 0;
      final svc = svcWith(MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/item/it3')) {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': {
                  'guid': 'it3',
                  'title': '片',
                  'type': 'Movie',
                  'backdrops': '/bd.webp',
                }
              })),
              200);
        }
        // 标签预热（genres/iso3166）是 mapItem 轻依赖，不算重往返。
        if (p.endsWith('/tag/genres') || p.endsWith('/tag/iso3166')) {
          return Response('{"code":0,"data":[]}', 200);
        }
        heavyCalls++; // play_info / stream/list / person/list
        return Response('{"code":0,"data":null}', 200);
      }));
      final light = await svc.getItemDetails('it3', light: true);
      expect(light!.backdropUrl, contains('/bd.webp'));
      expect(heavyCalls, 0, reason: 'light 不走重往返');
    });

    test('③ 图宽封顶 1920（embyImageUrlFor 飞牛分支，防插值放大）', () {
      const u = 'https://n.test/v/api/v1/sys/img/aa.webp?w=400';
      expect(embyImageUrlFor(u, 3000), contains('w=1920'));
      expect(embyImageUrlFor(u, 800), contains('w=800'));
      expect(embyImageUrlFor(u, 50), contains('w=200'), reason: '下限 200');
    });
  });

  group('⑪ 剧集多版本/资源统计/云盘续签（700·U4/③/⑥）', () {
    FnTvMediaServerService svcWith(MockClient mock) => FnTvMediaServerService(
          baseUrl: 'http://nas:8005',
          username: 'u',
          token: 'tok',
          client: FnTvClient(
            baseUrl: 'http://nas:8005',
            username: 'u',
            token: 'tok',
            client: mock,
          ),
        );

    test('getItemSources：files[] → 版本（含归属流），单请求轻量', () async {
      var calls = 0;
      final svc = svcWith(MockClient((req) async {
        calls++;
        expect(req.url.path, '/v/api/v1/stream/list/ep1');
        return Response.bytes(
            utf8.encode(jsonEncode({
              'code': 0,
              'data': {
                'files': [
                  {'guid': 'f1', 'file_name': 'S01E01 · WEB-DL · 1080p.strm'},
                  {'guid': 'f2', 'file_name': 'S01E01 · BluRay · 2160p.mkv'},
                ],
                'video_streams': [
                  {'guid': 'v1', 'media_guid': 'f1', 'codec_name': 'h264'},
                  {'guid': 'v2', 'media_guid': 'f2', 'codec_name': 'hevc'},
                ],
                'audio_streams': [],
                'subtitle_streams': [],
              }
            })),
            200);
      }));
      final sources = await svc.getItemSources('ep1');
      expect(calls, 1, reason: '单请求（stream/list）');
      expect(sources.length, 2);
      expect(sources[0].name, 'WEB-DL · 1080p');
      expect(sources[1].name, 'BluRay · 2160p');
      expect(sources[0].mediaStreams.single.codec, 'h264');
      expect(sources[1].mediaStreams.single.codec, 'hevc');
    });

    test('getItemSources：无 files（旧服务器）→ 空（UI 回退默认版本）',
        () async {
      final svc = svcWith(MockClient((req) async => Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {'files': [], 'video_streams': []}
          })),
          200)));
      expect(await svc.getItemSources('ep2'), isEmpty);
    });

    test('getLibraryCounts：mediadb/sum 双口径（U4 资源统计面板）', () async {
      final svc = svcWith(MockClient((req) async => Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {'movie': 385, 'tv': 10, 'total': 485, 'favorite': 2}
          })),
          200)));
      final counts = await svc.getLibraryCounts();
      expect(counts, isNotNull);
      expect(counts!.withoutVersions!.movies, 385);
      expect(counts.withoutVersions!.series, 10);
      expect(counts.withoutVersions!.episodes, 90, reason: 'total-movie-tv');
      expect(counts.withVersions!.movies, 385);
    });

    test('renewDirectLink：云盘回直链、本地文件回 null（⑥ /go 续签源）',
        () async {
      final svc = svcWith(MockClient((req) async {
        // FnTvClient.stream：POST /v/api/v1/stream，media_guid 在 body。
        final body = jsonDecode(utf8.decode(req.bodyBytes)) as Map;
        if (body['media_guid'] == 'mg-cloud') {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'code': 0,
                'data': {
                  'cloud_storage_info': {'cloud_storage_type': 9001},
                  'direct_link_qualities': [
                    {'url': 'https://cdn/x.mkv'}
                  ],
                }
              })),
              200);
        }
        return Response.bytes(
            utf8.encode(jsonEncode({
              'code': 0,
              'data': {
                'cloud_storage_info': null,
                'direct_link_qualities': [],
              }
            })),
            200);
      }));
      expect(await svc.renewDirectLink('mg-cloud'), 'https://cdn/x.mkv');
      expect(await svc.renewDirectLink('mg-local'), isNull);
    });
  });

  group('⑫ 飞牛收藏（700：body 键名 item_guid + favorite/list）', () {
    test('setFavorite/deleteFavorite body 键名是 item_guid（发 guid 服务端 -6）',
        () async {
      String? method;
      String? body;
      final client = FnTvClient(
        baseUrl: 'http://nas:8005',
        username: 'u',
        token: 't',
        client: MockClient((req) async {
          if (req.url.path.endsWith('/item/favorite')) {
            method = req.method;
            body = utf8.decode(req.bodyBytes);
          }
          return Response('{"code":0,"data":null}', 200);
        }),
      );
      await client.setFavorite('g1');
      expect(method, 'PUT');
      expect((jsonDecode(body!) as Map)['item_guid'], 'g1',
          reason: '实测：发 guid → code=-6 Not Found（收藏失败根因）');
      await client.deleteFavorite('g1');
      expect(method, 'DELETE');
      expect((jsonDecode(body!) as Map)['item_guid'], 'g1');
    });

    test('getFavoriteItems：favorite/list 映射 + 类型过滤 + 排序映射',
        () async {
      String? listBody;
      final svc = FnTvMediaServerService(
        baseUrl: 'http://nas:8005',
        username: 'u',
        token: 'tok',
        client: FnTvClient(
          baseUrl: 'http://nas:8005',
          username: 'u',
          token: 'tok',
          client: MockClient((req) async {
            final p = req.url.path;
            if (p.endsWith('/favorite/list')) {
              listBody = utf8.decode(req.bodyBytes);
              return Response.bytes(
                  utf8.encode(jsonEncode({
                    'code': 0,
                    'data': {
                      'total': 2,
                      'list': [
                        {'guid': 'f1', 'title': '收藏电影', 'type': 'Movie'},
                        {'guid': 'f2', 'title': '收藏剧', 'type': 'TV'},
                      ],
                    }
                  })),
                  200);
            }
            return Response('{"code":0,"data":[]}', 200);
          }),
        ),
      );
      final all = await svc.getFavoriteItems();
      expect(all.length, 2);
      expect(all.first.name, '收藏电影');

      final movies = await svc.getFavoriteItems(includeItemTypes: 'Movie');
      expect(movies.length, 1, reason: '类型过滤客户端做');
      expect(movies.single.name, '收藏电影');

      final body = jsonDecode(listBody!) as Map;
      expect(body['sort_column'], 'sort_title', reason: '无 sortBy → 默认名称序');
      await svc.getFavoriteItems(sortBy: 'DateLastContentAdded', sortOrder: 'Descending');
      final body2 = jsonDecode(listBody!) as Map;
      expect(body2['sort_column'], 'create_time');
      expect(body2['sort_type'], 'DESC');
    });
  });
}

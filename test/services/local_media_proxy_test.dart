import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:himi_syncwatch/services/local_media_proxy.dart';

void main() {
  group('LocalMediaProxy（700 本机图片/字幕/云盘续签代理）', () {
    late LocalMediaProxy proxy;
    late MockClient mock;

    setUp(() {
      mock = MockClient((req) async => http.Response.bytes(utf8.encode('x'), 404));
      proxy = LocalMediaProxy(client: mock);
    });

    tearDown(() => proxy.stop());

    Future<HttpClientResponse> fetch(String url) async {
      final client = HttpClient();
      addTearDown(client.close);
      final req = await client.getUrl(Uri.parse(url));
      // 断言 302 本身：不跟随重定向（否则会真连 CDN 域名）。
      req.followRedirects = false;
      return (await req.close());
    }

    test('/img 注入鉴权头转发；token 三级解析（注册→房间→兜底）', () async {
      String? seenAuth;
      String? seenCookie;
      mock = MockClient((req) async {
        seenAuth = req.headers['Authorization'];
        seenCookie = req.headers['Cookie'];
        return http.Response.bytes([1, 2, 3], 200,
            headers: {'content-type': 'image/webp'});
      });
      proxy = LocalMediaProxy(client: mock);
      proxy.registerServer('nas.test', 'tok-nas', (_) async => null);
      await proxy.start();

      // 1) URL 主机命中注册服务器 → 该 token
      var resp = await fetch(
          proxy.image('https://nas.test/v/api/v1/sys/img/a.webp?w=400'));
      expect(resp.statusCode, 200);
      expect(seenAuth, 'tok-nas', reason: 'host 命中注册 token');
      expect(seenCookie, 'mode=relay');

      // 2) 未注册主机的 fnOS URL → 房间 token
      proxy.setRoomToken('tok-room');
      resp = await fetch(proxy.image('https://other.test/v/api/v1/sys/img/b'));
      expect(seenAuth, 'tok-room', reason: '未注册主机回退房间 token');

      // 3) 房间 token 缺省 → 最近激活兜底（registerServer 顺带置兜底）
      final p2 = LocalMediaProxy(client: mock);
      p2.registerServer('x.test', 'tok-act', (_) async => null);
      await p2.start();
      final r3 = await fetch(p2.image('https://nohost.test/v/api/v1/sys/img/i'));
      expect(r3.statusCode, 200);
      expect(seenAuth, 'tok-act', reason: '未命中主机 → 兜底 token');
      p2.stop();
    });

    test('/img 失败回 404（绝不回 JSON 200，防缓存毒化）', () async {
      mock = MockClient((req) async => http.Response.bytes(
          utf8.encode('{"code":-1}'), 200,
          headers: {'content-type': 'application/json'}));
      proxy = LocalMediaProxy(client: mock);
      await proxy.start();
      final resp =
          await fetch(proxy.image('https://nas.test/v/api/v1/sys/img/x'));
      expect(resp.statusCode, 404, reason: 'JSON 错误信封不得以 200 透传');
    });

    test('/go 云盘续签 302 + 单飞锁（并发只换链一次）', () async {
      var renewCalls = 0;
      // 续签挂闸：两个并发请求必须共享同一在飞 future（单飞锁）。
      final renewGate = Completer<void>();
      proxy.registerServer('nas.test', 'tok', (mediaGuid) async {
        renewCalls++;
        await renewGate.future;
        return 'https://cdn.test/new-direct-link';
      });
      await proxy.start();

      final url = proxy.renewUrl('nas.test', 'mg1')!;
      expect(url, contains('/go?'));
      final pending = [fetch(url), fetch(url)];
      await Future<void>.delayed(const Duration(milliseconds: 100));
      renewGate.complete();
      final results = await Future.wait(pending);
      for (final r in results) {
        expect(r.statusCode, 302);
        expect(r.headers.value(HttpHeaders.locationHeader),
            'https://cdn.test/new-direct-link');
      }
      expect(renewCalls, 1, reason: '单飞锁：并发重签只调一次');
    });

    test('/go 未知主机或本地文件（null 直链）→ 404', () async {
      proxy.registerServer('nas.test', 'tok', (_) async => null);
      await proxy.start();
      final r1 = await fetch(proxy.renewUrl('nas.test', 'mg')!);
      expect(r1.statusCode, 404);
      final r2 = await fetch(proxy.renewUrl('unknown.test', 'mg')!);
      expect(r2.statusCode, 404);
    });

    test('URL 改写幂等（已代理不重写；未启动回原 URL）', () async {
      final stopped = LocalMediaProxy(client: mock);
      expect(stopped.image('https://a/i'), 'https://a/i', reason: '未启动回原 URL');
      await proxy.start();
      final once = proxy.image('https://a/i');
      expect(once, startsWith('http://127.0.0.1:'));
      expect(proxy.image(once), once, reason: '已代理不重复包裹');
    });
  });
}

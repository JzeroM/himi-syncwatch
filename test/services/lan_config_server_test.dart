import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/lan_config/lan_config_server.dart';

void main() {
  late LanConfigServer server;
  late Map<String, dynamic> capturedEmby;
  String? embyError;

  setUp(() async {
    capturedEmby = {};
    embyError = null;
    server = LanConfigServer(
      basePort: 0,
      onEmby: (body) async {
        capturedEmby = body;
        return embyError;
      },
    );
    await server.start();
  });

  tearDown(() async {
    await server.stop();
  });

  String base() => 'http://127.0.0.1:${server.port}';

  Future<HttpClientResponse> request(
    String method,
    String path, {
    Map<String, String>? headers,
    Object? body,
    bool followRedirects = true,
  }) async {
    final client = HttpClient()..findProxy = ((_) => 'DIRECT');
    addTearDown(client.close);
    final uri = Uri.parse('${base()}$path');
    final req = await client.openUrl(method, uri);
    req.followRedirects = followRedirects;
    headers?.forEach(req.headers.add);
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    return req.close();
  }

  Future<String> bodyOf(HttpClientResponse res) =>
      utf8.decoder.bind(res).join();

  test('启动后 url 含随机 token 与端口', () {
    expect(server.isRunning, isTrue);
    expect(server.token, hasLength(32));
    expect(server.url, contains(':${server.port}/'));
    expect(server.url, contains('t=${server.token}'));
  });

  test('GET / 带正确 token → 200 且返回**导航页**（只列入口，无表单）', () async {
    final res = await request('GET', '/?t=${server.token}');
    expect(res.statusCode, HttpStatus.ok);
    expect(res.headers.contentType!.mimeType, 'text/html');
    final html = await bodyOf(res);
    // 805：一功能一页——首页只列可用入口
    expect(html, contains('href="/emby?t=${server.token}"'));
    expect(html, isNot(contains('<form')));
    expect(html, isNot(contains('id="emby_host"')));
    expect(html, isNot(contains('agora_id')));
    expect(res.headers.value(HttpHeaders.setCookieHeader),
        contains('himi_cfg=${server.token}'));
  });

  test('GET /emby 带 token → 独立 Emby 配置页（只含 Emby 表单）', () async {
    final res = await request('GET', '/emby?t=${server.token}');
    expect(res.statusCode, HttpStatus.ok);
    final html = await bodyOf(res);
    expect(html, contains('id="emby_host"'));
    expect(html, contains('连接并登录'));
    expect(html, isNot(contains('id="tmdb_key"')));
    expect(html, isNot(contains('id="danmaku_url"')));
    expect(res.headers.value(HttpHeaders.setCookieHeader),
        contains('himi_cfg=${server.token}'));
  });

  test('GET 未知功能页 → 404', () async {
    final res = await request('GET', '/nope?t=${server.token}');
    expect(res.statusCode, HttpStatus.notFound);
    await bodyOf(res);
  });

  test('老链接 /?mode=emby → 302 到 /emby（token 保留）', () async {
    final res = await request('GET', '/?mode=emby&t=${server.token}',
        followRedirects: false);
    expect(res.statusCode, HttpStatus.found);
    expect(res.headers.value(HttpHeaders.locationHeader),
        '/emby?t=${server.token}');
    await bodyOf(res);
  });

  test('未接入飞牛回调 → GET /fntv 404、POST /api/fntv 404', () async {
    final page = await request('GET', '/fntv?t=${server.token}');
    expect(page.statusCode, HttpStatus.notFound);
    await bodyOf(page);
    final post = await request(
      'POST',
      '/api/fntv?t=${server.token}',
      body: {'url': 'http://fn.lan', 'username': 'u'},
    );
    expect(post.statusCode, HttpStatus.notFound);
    await bodyOf(post);
  });

  test('GET / token 错误 → 403', () async {
    final res = await request('GET', '/?t=wrong');
    expect(res.statusCode, HttpStatus.forbidden);
  });

  test('带会话 Cookie 可直接访问首页', () async {
    final res = await request(
      'GET',
      '/',
      headers: {HttpHeaders.cookieHeader: 'himi_cfg=${server.token}'},
    );
    expect(res.statusCode, HttpStatus.ok);
  });

  test('POST /api/emby 携带 token → 触发回调并返回成功', () async {
    final res = await request(
      'POST',
      '/api/emby?t=${server.token}',
      body: {
        'url': 'http://emby.lan',
        'username': 'alice',
        'password': 'pw',
      },
    );
    expect(res.statusCode, HttpStatus.ok);
    final json = jsonDecode(await bodyOf(res)) as Map<String, dynamic>;
    expect(json['ok'], isTrue);
    expect(capturedEmby['url'], 'http://emby.lan');
    expect(capturedEmby['username'], 'alice');
  });

  test('回调返回业务错误 → 400 且携带 error 文案', () async {
    embyError = '登录失败：用户名或密码错误';
    final res = await request(
      'POST',
      '/api/emby?t=${server.token}',
      body: {'url': 'x', 'username': 'y'},
    );
    expect(res.statusCode, HttpStatus.badRequest);
    final json = jsonDecode(await bodyOf(res)) as Map<String, dynamic>;
    expect(json['ok'], isFalse);
    expect(json['error'], '登录失败：用户名或密码错误');
  });

  test('回调抛异常 → 400 且错误文本可见', () async {
    server = LanConfigServer(
      basePort: 0,
      onEmby: (body) async => throw Exception('连接超时'),
    );
    await server.start();
    final res = await request(
      'POST',
      '/api/emby?t=${server.token}',
      body: {'url': 'x'},
    );
    expect(res.statusCode, HttpStatus.badRequest);
    final json = jsonDecode(await bodyOf(res)) as Map<String, dynamic>;
    expect(json['ok'], isFalse);
    expect(json['error'], contains('连接超时'));
  });

  test('接入飞牛回调 → GET /fntv 200 且 POST /api/fntv 触发回调', () async {
    Map<String, dynamic> captured = {};
    final fn = LanConfigServer(
      basePort: 0,
      onEmby: (body) async => null,
      onFntv: (body) async {
        captured = body;
        return null;
      },
    );
    await fn.start();
    addTearDown(fn.stop);
    final fnBase = 'http://127.0.0.1:${fn.port}';

    final client = HttpClient()..findProxy = ((_) => 'DIRECT');
    addTearDown(client.close);

    final pageReq =
        await client.openUrl('GET', Uri.parse('$fnBase/fntv?t=${fn.token}'));
    final pageRes = await pageReq.close();
    expect(pageRes.statusCode, HttpStatus.ok);
    final pageHtml = utf8.decoder.bind(pageRes).join();
    final html = await pageHtml;
    expect(html, contains('id="fntv_host"'));
    expect(html, isNot(contains('id="emby_host"')));

    final postReq = await client.openUrl(
        'POST', Uri.parse('$fnBase/api/fntv?t=${fn.token}'));
    postReq.headers.contentType = ContentType.json;
    postReq.write(jsonEncode({
      'url': 'http://fn.lan:8005',
      'username': 'alice',
      'password': 'pw',
      'userAgent': 'UA/1.0',
    }));
    final postRes = await postReq.close();
    expect(postRes.statusCode, HttpStatus.ok);
    final json = jsonDecode(await utf8.decoder.bind(postRes).join())
        as Map<String, dynamic>;
    expect(json['ok'], isTrue);
    expect(captured['url'], 'http://fn.lan:8005');
    expect(captured['userAgent'], 'UA/1.0');
  });

  test('POST /api/agora → 404（声网扫码管道已移除）', () async {
    final res = await request(
      'POST',
      '/api/agora?t=${server.token}',
      body: {'appId': 'id123', 'appCertificate': 'cert456'},
    );
    expect(res.statusCode, HttpStatus.notFound);
    await bodyOf(res);
  });

  test('POST 无凭据 → 403，回调不触发', () async {
    final res = await request('POST', '/api/emby', body: {'url': 'x'});
    expect(res.statusCode, HttpStatus.forbidden);
    expect(capturedEmby, isEmpty);
  });

  test('POST /api/danmaku 未接入回调 → 404', () async {
    final res = await request(
      'POST',
      '/api/danmaku?t=${server.token}',
      body: {'url': 'http://danmaku.lan'},
    );
    expect(res.statusCode, HttpStatus.notFound);
    await bodyOf(res);
  });

  test('POST /api/tmdb 未接入回调 → 404', () async {
    final res = await request(
      'POST',
      '/api/tmdb?t=${server.token}',
      body: {'apiKey': 'key'},
    );
    expect(res.statusCode, HttpStatus.notFound);
    await bodyOf(res);
  });

  group('onTmdb 已接入', () {
    late LanConfigServer tmdbServer;
    late Map<String, dynamic> capturedTmdb;
    String? tmdbError;

    setUp(() async {
      capturedTmdb = {};
      tmdbError = null;
      tmdbServer = LanConfigServer(
        basePort: 0,
        onEmby: (body) async => null,
        onTmdb: (body) async {
          capturedTmdb = body;
          return tmdbError;
        },
      );
      await tmdbServer.start();
    });

    tearDown(() async {
      await tmdbServer.stop();
    });

    Future<HttpClientResponse> postTmdb(Object body) async {
      final client = HttpClient()..findProxy = ((_) => 'DIRECT');
      addTearDown(client.close);
      final req = await client.openUrl(
        'POST',
        Uri.parse(
            'http://127.0.0.1:${tmdbServer.port}/api/tmdb?t=${tmdbServer.token}'),
      );
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      return req.close();
    }

    test('携带 token → 触发回调并返回成功', () async {
      final res = await postTmdb({
        'apiKey': 'tmdb-key',
        'apiBase': 'https://proxy.example.com',
        'imageBase': 'https://img.example.com',
        'region': 'JP',
      });
      expect(res.statusCode, HttpStatus.ok);
      final json = jsonDecode(await utf8.decoder.bind(res).join())
          as Map<String, dynamic>;
      expect(json['ok'], isTrue);
      expect(json['message'], contains('TMDB'));
      expect(capturedTmdb['apiKey'], 'tmdb-key');
      expect(capturedTmdb['region'], 'JP');
    });

    test('回调返回业务错误 → 400 且携带 error 文案', () async {
      tmdbError = '请填写 TMDB API Key 或 Read Token';
      final res = await postTmdb({'apiKey': ''});
      expect(res.statusCode, HttpStatus.badRequest);
      final json = jsonDecode(await utf8.decoder.bind(res).join())
          as Map<String, dynamic>;
      expect(json['ok'], isFalse);
      expect(json['error'], contains('API Key'));
    });
  });

  group('onDanmaku 已接入', () {
    late LanConfigServer danmakuServer;
    late Map<String, dynamic> capturedDanmaku;
    String? danmakuError;

    setUp(() async {
      capturedDanmaku = {};
      danmakuError = null;
      danmakuServer = LanConfigServer(
        basePort: 0,
        onEmby: (body) async => null,
        onDanmaku: (body) async {
          capturedDanmaku = body;
          return danmakuError;
        },
      );
      await danmakuServer.start();
    });

    tearDown(() async {
      await danmakuServer.stop();
    });

    Future<HttpClientResponse> postDanmaku(Object body) async {
      final client = HttpClient()..findProxy = ((_) => 'DIRECT');
      addTearDown(client.close);
      final req = await client.openUrl(
        'POST',
        Uri.parse(
            'http://127.0.0.1:${danmakuServer.port}/api/danmaku?t=${danmakuServer.token}'),
      );
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      return req.close();
    }

    test('携带 token → 触发回调并返回成功', () async {
      final res = await postDanmaku({'url': 'http://192.168.1.10:9321/tok'});
      expect(res.statusCode, HttpStatus.ok);
      final json = jsonDecode(await utf8.decoder.bind(res).join())
          as Map<String, dynamic>;
      expect(json['ok'], isTrue);
      expect(json['message'], contains('弹幕'));
      expect(capturedDanmaku['url'], 'http://192.168.1.10:9321/tok');
    });

    test('回调返回业务错误 → 400 且携带 error 文案', () async {
      danmakuError = '地址格式非法';
      final res = await postDanmaku({'url': 'x'});
      expect(res.statusCode, HttpStatus.badRequest);
      final json = jsonDecode(await utf8.decoder.bind(res).join())
          as Map<String, dynamic>;
      expect(json['ok'], isFalse);
      expect(json['error'], '地址格式非法');
    });
  });

  test('非法 JSON body → 400', () async {
    final client = HttpClient()..findProxy = ((_) => 'DIRECT');
    addTearDown(client.close);
    final req = await client.openUrl(
      'POST',
      Uri.parse('${base()}/api/emby?t=${server.token}'),
    );
    req.write('not-json');
    final res = await req.close();
    expect(res.statusCode, HttpStatus.badRequest);
    await bodyOf(res);
  });

  test('未知路径带 token → 404', () async {
    final res = await request('GET', '/nope?t=${server.token}');
    expect(res.statusCode, HttpStatus.notFound);
  });

  test('stop 后端口释放，连接被拒绝', () async {
    final port = server.port;
    await server.stop();
    expect(server.isRunning, isFalse);
    expect(server.url, isNull);

    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = const Duration(seconds: 2);
    addTearDown(client.close);
    expect(
      () async {
        final req = await client.getUrl(Uri.parse('http://127.0.0.1:$port/'));
        await req.close();
      },
      throwsA(anyOf(isA<SocketException>(), isA<HttpException>())),
    );
  });
}

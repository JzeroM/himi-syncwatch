import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/services/tv_sync/tv_sync_client.dart';

class _CaptureAdapter implements HttpClientAdapter {
  String? lastBody;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    if (requestStream != null) {
      final chunks = await requestStream.toList();
      lastBody = utf8.decode(chunks.expand((e) => e).toList());
    }
    return ResponseBody.fromString(
      jsonEncode({'ok': true}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('pushServers 剥离 password（fnOS 密码不出本机）', () async {
    final adapter = _CaptureAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final client = TvSyncClient(dio: dio);

    await client.pushServers(
      'http://tv:8765',
      token: 'pair-token',
      servers: [
        EmbyServerConfig(
          id: 'f1',
          serverType: ServerTypes.fnos,
          password: 'secret-pw',
          serverUrl: 'http://nas:8005',
          serverName: '飞牛',
          serverId: 'sid',
          username: 'admin',
          accessToken: 'tok',
          userId: 'admin',
        ),
        EmbyServerConfig(
          id: 'e1',
          serverUrl: 'http://emby:8096',
          serverName: 'E',
          serverId: 'sid2',
          username: 'u',
          accessToken: 'tok2',
          userId: 'u2',
        ),
      ],
    );

    expect(adapter.lastBody, isNotNull);
    final body = jsonDecode(adapter.lastBody!) as Map<String, dynamic>;
    final servers = body['servers'] as List<dynamic>;
    expect(servers, hasLength(2));
    // password 字段整体剥离（Emby 本为 null 也一样）。
    for (final s in servers.cast<Map<String, dynamic>>()) {
      expect(s.containsKey('password'), isFalse);
    }
    // token / serverType 等其余字段照常推送（TV 播放需要）。
    expect(servers[0]['accessToken'], 'tok');
    expect(servers[0]['serverType'], ServerTypes.fnos);
    expect(servers[1]['accessToken'], 'tok2');
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/services/server_sources_service.dart';

/// 820：资源渠道「流式出现」——每个服务器命中即推送，不等最慢的那台。
///
/// 真机反馈：进详情页「资源渠道」要等一会儿才整块出现。根因是
/// `findSources` 用 `Future.wait` 聚合所有服务器，慢服拖住整个区块。
void main() {
  EmbyServerConfig server(String id) => EmbyServerConfig(
        id: id,
        serverUrl: 'https://$id.test',
        serverName: id,
        serverId: id,
        username: 'u',
        accessToken: 't',
        userId: 'u',
      );

  final item = MediaItem(id: 'm1', name: '测试影片', type: 'Movie');

  test('当前服务器那条同步推送（无需网络，不等任何请求）', () async {
    final pushed = <String>[];
    final svc = ServerSourcesService(
      // 其它服务器查询会抛错/挂起也无所谓——当前服务器必须秒到。
      serviceFactory: (_) => throw UnimplementedError(),
    );
    // 只有当前服务器（activeServerId == currentServerId），无网络查询。
    svc.findSources(
      item,
      [server('cur')],
      activeServerId: 'cur',
      currentServerId: 'cur',
      onFound: (e) => pushed.add(e.server.id),
    );
    // 同步回调：调用发起后立刻就有（不需要 await 主 Future）。
    expect(pushed, ['cur'],
        reason: '当前服务器不依赖网络，必须在同一事件循环内推送');
  });

  test('onFound 不传也保持旧行为（返回完整列表）', () async {
    final svc = ServerSourcesService(
      serviceFactory: (_) => throw UnimplementedError(),
    );
    final list = await svc.findSources(
      item,
      [server('cur')],
      activeServerId: 'cur',
      currentServerId: 'cur',
    );
    expect(list, hasLength(1));
    expect(list.first.server.id, 'cur');
  });

  test('无已认证服务器 → 空列表且不推送', () async {
    final pushed = <String>[];
    final svc = ServerSourcesService(
      serviceFactory: (_) => throw UnimplementedError(),
    );
    final list = await svc.findSources(
      item,
      const [],
      onFound: (e) => pushed.add(e.server.id),
    );
    expect(list, isEmpty);
    expect(pushed, isEmpty);
  });
}

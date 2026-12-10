import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/services/local_avatar_store.dart';
import 'package:himi_syncwatch/widgets/server_card.dart';

EmbyServerConfig _server({String type = ServerTypes.emby}) => EmbyServerConfig(
      id: 'srv1',
      serverType: type,
      serverUrl: 'http://nas:8096',
      serverName: 'NAS',
      serverId: 's1',
      username: 'u',
      accessToken: 'tok',
      userId: 'uid',
    );

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('himi_avatar_test');
    LocalAvatarStore.setDirForTest(tmp.path);
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('LocalAvatarStore（751 P5：飞牛头像本地存/本地显示）', () {
    test('save 写入文件 + latestFor 同步取回路径', () async {
      final path = await LocalAvatarStore.save('srv1', [1, 2, 3], ext: 'png');

      expect(File(path).existsSync(), isTrue);
      expect(path, contains('srv1_'));
      expect(path.endsWith('.png'), isTrue);
      expect(LocalAvatarStore.latestFor('srv1'), path);
    });

    test('重复保存删旧留新（一个服务器一张），不影响其他服务器', () async {
      final first = await LocalAvatarStore.save('srv1', [1], ext: 'jpg');
      final other = await LocalAvatarStore.save('srv2', [2], ext: 'jpg');
      final second = await LocalAvatarStore.save('srv1', [3], ext: 'jpg');

      expect(File(first).existsSync(), isFalse, reason: '旧头像应被删除');
      expect(File(second).existsSync(), isTrue);
      expect(File(other).existsSync(), isTrue);
      expect(LocalAvatarStore.latestFor('srv1'), second);
      expect(LocalAvatarStore.latestFor('srv2'), other);
    });

    test('无头像/未初始化 → latestFor 返回 null', () {
      expect(LocalAvatarStore.latestFor('nobody'), isNull);
      LocalAvatarStore.setDirForTest('${tmp.path}${Platform.pathSeparator}none');
      expect(LocalAvatarStore.latestFor('srv1'), isNull);
    });

    test('serverAvatarUrl：飞牛优先本地头像路径；Emby 走服务器地址', () async {
      final path = await LocalAvatarStore.save('srv1', [9], ext: 'jpg');

      final fnUrl = serverAvatarUrl(_server(type: ServerTypes.fnos));
      expect(fnUrl, path);

      final embyUrl = serverAvatarUrl(_server());
      expect(embyUrl, startsWith('http://nas:8096/Users/uid/Images/Primary'));
    });

    test('飞牛无本地头像 → serverAvatarUrl 回退渐变字标（null）', () {
      expect(serverAvatarUrl(_server(type: ServerTypes.fnos)), isNull);
    });
  });
}

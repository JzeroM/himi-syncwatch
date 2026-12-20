import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';

/// 824：多线程加速——配置层测试。
void main() {
  group('824 多线程加速配置', () {
    test('默认值：关闭 + 256MB 块', () {
      final c = EmbyServerConfig(
        id: 's1',
        serverUrl: 'https://x.test',
        serverName: 'x',
        serverId: 'x',
        username: 'u',
        accessToken: 't',
        userId: 'u',
      );
      expect(c.multiConnEnabled, isFalse);
      expect(c.multiConnBlockMb, 256);
    });

    test('toJson / fromJson 往返', () {
      final c = EmbyServerConfig(
        id: 's1',
        serverUrl: 'https://x.test',
        serverName: 'x',
        serverId: 'x',
        username: 'u',
        accessToken: 't',
        userId: 'u',
        multiConnEnabled: true,
        multiConnBlockMb: 128,
      );
      final json = c.toJson();
      final back = EmbyServerConfig.fromJson(json);
      expect(back.multiConnEnabled, isTrue);
      expect(back.multiConnBlockMb, 128);
    });

    test('旧存档无字段 → 回落默认（零影响）', () {
      final json = EmbyServerConfig(
        id: 's1',
        serverUrl: 'https://x.test',
        serverName: 'x',
        serverId: 'x',
        username: 'u',
        accessToken: 't',
        userId: 'u',
      ).toJson()
        ..remove('multiConnEnabled')
        ..remove('multiConnBlockMb');
      final back = EmbyServerConfig.fromJson(json);
      expect(back.multiConnEnabled, isFalse);
      expect(back.multiConnBlockMb, 256);
    });

    test('copyWith 未传时保持原值', () {
      final c = EmbyServerConfig(
        id: 's1',
        serverUrl: 'https://x.test',
        serverName: 'x',
        serverId: 'x',
        username: 'u',
        accessToken: 't',
        userId: 'u',
        multiConnEnabled: true,
        multiConnBlockMb: 128,
      );
      final c2 = c.copyWith(multiConnBlockMb: 256);
      expect(c2.multiConnEnabled, isTrue);
      expect(c2.multiConnBlockMb, 256);
    });
  });
}

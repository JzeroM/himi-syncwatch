import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';

/// 766 阶段 3：Erika 系统媒体集成（锁屏/控制中心 Now Playing + 后台播放）。
///
/// 引擎自带 Remote Command Center 的播放/暂停/进度；本项目补：
/// ① 元数据（片名/剧名/季集/封面）② 上/下集按钮可用性 ③ 后台播放开关。
void main() {
  final screen =
      File('lib/screens/player/player_screen.dart').readAsStringSync();
  final bridge = File('lib/player_core/player_core_bridge.dart').readAsStringSync();
  final erikaAdapter = File(
    'lib/player_core/adapters/nipa_erika_adapter.dart',
  ).readAsStringSync();
  final engine = File('lib/services/player/player_engine.dart').readAsStringSync();

  group('① 后台播放设置持久化', () {
    test('默认 true（对齐安卓切后台继续播）', () {
      expect(const AppSettings().erikaBackgroundPlayback, isTrue);
    });

    test('false 经 toJson / fromJson 往返', () {
      final original =
          const AppSettings(erikaBackgroundPlayback: false);
      final json = original.toJson();
      expect(json['erikaBackgroundPlayback'], isFalse);
      expect(
        AppSettings.fromJson(json).erikaBackgroundPlayback,
        isFalse,
      );
    });

    test('copyWith 可覆盖', () {
      final changed = const AppSettings()
          .copyWith(erikaBackgroundPlayback: false);
      expect(changed.erikaBackgroundPlayback, isFalse);
      expect(changed.copyWith(erikaBackgroundPlayback: true).erikaBackgroundPlayback,
          isTrue);
    });

    test('旧存档缺字段时回退默认 true', () {
      expect(
        AppSettings.fromJson(const <String, dynamic>{}).erikaBackgroundPlayback,
        isTrue,
      );
    });
  });

  group('② 工厂传递后台播放开关', () {
    test('create 有 erikaBackgroundPlayback 参数并传给 NipaErikaAdapter', () {
      expect(engine, contains('bool erikaBackgroundPlayback = false'));
      expect(engine, contains('allowBackgroundPlayback: erikaBackgroundPlayback'));
    });

    test('适配器构造 allowBackgroundPlayback 传给 ErikaPlayer', () {
      expect(erikaAdapter, contains('this.allowBackgroundPlayback = false'));
      expect(erikaAdapter,
          contains('allowBackgroundPlayback: allowBackgroundPlayback'));
    });
  });

  group('③ 元数据 + 上/下集按钮推送', () {
    test('播放页有 _pushNowPlayingInfo 且写片名/剧名/封面/按钮', () {
      expect(screen, contains('Future<void> _pushNowPlayingInfo() async'));
      expect(screen, contains('setNowPlaying('));
      expect(screen, contains('setSystemMediaNavigation('));
      expect(screen, contains('previousEnabled:'));
      expect(screen, contains('nextEnabled:'));
    });

    test('封面走缓存（不阻塞播放）', () {
      expect(screen, contains('getFileFromCache(poster)'));
    });

    test('Erika 档初始化属性后推一次 Now Playing', () {
      expect(screen, contains('unawaited(_pushNowPlayingInfo());'));
    });
  });

  group('④ 遥控上/下集事件闭环', () {
    test('适配器把 systemMediaNavigationRequested 转发为 himi 事件', () {
      expect(erikaAdapter,
          contains('ErikaEventKind.systemMediaNavigationRequested'));
      expect(erikaAdapter, contains("'erika.systemMediaNavigation'"));
    });

    test('播放页监听该类别并按 previous/next 切集', () {
      expect(screen, contains("case 'erika.systemMediaNavigation':"));
      expect(screen, contains('void _onSystemMediaNavigation(String command)'));
      expect(screen, contains("'previous' => _currentEpisodeIndex - 1"));
      expect(screen, contains("'next' => _currentEpisodeIndex + 1"));
    });

    test('桥接层转发能力方法', () {
      expect(bridge, contains('himi.ErikaSystemMediaPlayer'));
      expect(bridge, contains('ErikaSystemMediaCapable'));
    });
  });

  group('⑤ 设置页开关', () {
    test('Engine 配置页暴露后台播放开关', () {
      final settingsPage = File(
        'lib/screens/settings/engine_config_screen.dart',
      ).readAsStringSync();
      expect(settingsPage, contains('erikaBackgroundPlayback: v'));
      expect(settingsPage, contains('后台播放'));
    });
  });
}

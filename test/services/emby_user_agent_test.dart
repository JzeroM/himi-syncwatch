import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/emby_user_agent.dart';

/// 699：Emby User-Agent 修复守卫（「别的客户端能添加服务器，HIMI 不行」）。
///
/// 【真机根因】媒体中转/CDN 网关按 UA 关键词白名单拦截热链（cdn.fufuemby.top
/// 实测：含 Dalvik/ExoPlayer/VLC/mpv 放行；Dart 默认 `Dart/3.x (dart:io)`、
/// ffmpeg 流默认 `Lavf/...` 一律 520/502）。修复 = API 与播放流统一发
/// `kEmbyUserAgent`（含 mpv 关键词）。
void main() {
  String read(String p) => File(p).readAsStringSync();

  group('① 默认 UA 语义', () {
    test('含 mpv 关键词（中转白名单放行词），不含 Dart/Lavf 默认', () {
      expect(kEmbyUserAgent.toLowerCase(), contains('mpv'));
      expect(kEmbyUserAgent, isNot(contains('Dart/')));
      expect(kEmbyUserAgent, isNot(contains('Lavf')));
    });
  });

  group('② API 请求带默认 UA', () {
    test('EmbyService 三处 Dio（共享/探测/登录）都设 User-Agent', () {
      final src = read('lib/services/emby_service.dart');
      final mapSyntax = "'User-Agent': kEmbyUserAgent".allMatches(src).length;
      final assignSyntax =
          "['User-Agent'] = kEmbyUserAgent".allMatches(src).length;
      expect(mapSyntax + assignSyntax, greaterThanOrEqualTo(3),
          reason: '构造 _dio / pingServer / authenticate 都要带');
    });

    test('EmbyAuthService（createDio / pingServer）都设 User-Agent', () {
      final src = read('lib/services/emby_auth_service.dart');
      final count = "'User-Agent': kEmbyUserAgent".allMatches(src).length;
      expect(count, greaterThanOrEqualTo(2));
    });
  });

  group('③ 播放流 UA（mpv/ffmpeg 默认 Lavf 被中转拦截）', () {
    test('MpvPlayerAdapter load 前设 user-agent', () {
      final src = read('lib/services/player/mpv_player_adapter.dart');
      expect(src, contains("player.setProperty('user-agent', kEmbyUserAgent)"));
    });

    test('PlayerCoreBridge 构造即设 UA（mdk/erika 走 setUserAgent）', () {
      final src = read('lib/player_core/player_core_bridge.dart');
      expect(src, contains('core.setUserAgent(kEmbyUserAgent)'));
    });

    test('四端 mpv 创建期 options 都带 user-agent（与 kEmbyUserAgent 同值）', () {
      const ua = 'HIMI/1.0 (mpv)';
      expect(kEmbyUserAgent, ua, reason: '以下固化字符串与主工程常量同步');
      final files = {
        'plugins/himi_mpv_android/lib/himi_mpv_android.dart': 1,
        'plugins/himi_mpv_windows/lib/himi_mpv_windows.dart': 2,
        'plugins/himi_mpv_ohos/ohos/src/main/ets/components/plugin/HimiMpvOhosPlugin.ets':
            1,
        'native/windows_qt_player/src/mpv_window.cpp': 1,
      };
      files.forEach((p, minCount) {
        final src = read(p);
        final count = ua.allMatches(src).length;
        expect(count, greaterThanOrEqualTo(minCount), reason: p);
        expect(src, contains('user-agent'), reason: p);
      });
    });
  });
}

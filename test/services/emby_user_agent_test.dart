import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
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

    test('resolveEmbyUserAgent：空/纯空白 → 默认；非空 → 自定义（trim）', () {
      expect(resolveEmbyUserAgent(null), kEmbyUserAgent);
      expect(resolveEmbyUserAgent(''), kEmbyUserAgent);
      expect(resolveEmbyUserAgent('   '), kEmbyUserAgent);
      expect(resolveEmbyUserAgent(' Dalvik/2.1.0 '), 'Dalvik/2.1.0');
    });

    test('withEmbyUa：注入默认；已带 User-Agent 保留（每服务器优先）', () {
      expect(withEmbyUa(null)['User-Agent'], kEmbyUserAgent);
      expect(withEmbyUa(const {'X-Emby-Token': 't'})['User-Agent'],
          kEmbyUserAgent);
      final custom = withEmbyUa(const {'User-Agent': 'Dalvik/2.1.0'});
      expect(custom['User-Agent'], 'Dalvik/2.1.0');
      expect(custom['X-Emby-Token'], isNull);
    });
  });

  group('①B 每服务器自定义 UA（EmbyServerConfig）', () {
    test('序列化往返 + 旧存档无字段回退 null（=默认）', () {
      final cfg = EmbyServerConfig(
        id: 'srv_x',
        serverUrl: 'https://x',
        serverName: 'x',
        serverId: 'sid',
        username: 'u',
        userAgent: 'Dalvik/2.1.0',
      );
      final back = EmbyServerConfig.fromJson(cfg.toJson());
      expect(back.userAgent, 'Dalvik/2.1.0');
      final legacy = EmbyServerConfig.fromJson(const {
        'id': 'a',
        'serverUrl': 'https://a',
        'serverName': 'a',
        'serverId': 's',
        'username': 'u',
      });
      expect(legacy.userAgent, isNull);
    });

    test('copyWith 覆盖与 clearUserAgent 清空', () {
      final cfg = EmbyServerConfig(
        id: 'srv_x',
        serverUrl: 'https://x',
        serverName: 'x',
        serverId: 'sid',
        username: 'u',
        userAgent: 'Dalvik/2.1.0',
      );
      expect(cfg.copyWith(userAgent: 'mpv/0.36').userAgent, 'mpv/0.36');
      expect(cfg.copyWith(clearUserAgent: true).userAgent, isNull);
    });
  });

  group('② API 请求带默认 UA', () {
    test('EmbyService 三处 Dio（共享/探测/登录）都设 User-Agent', () {
      final src = read('lib/services/emby_service.dart');
      final count = "'User-Agent'".allMatches(src).length;
      expect(count, greaterThanOrEqualTo(3),
          reason: '构造 _dio / pingServer / authenticate 都要带');
      // 每服务器自定义 UA（resolve）在探测/登录两处生效
      expect(
          'resolveEmbyUserAgent(userAgent ?? this.userAgent)'
              .allMatches(src)
              .length,
          greaterThanOrEqualTo(2));
    });

    test('EmbyAuthService（createDio / pingServer）都设 User-Agent', () {
      final src = read('lib/services/emby_auth_service.dart');
      final count = "'User-Agent'".allMatches(src).length;
      expect(count, greaterThanOrEqualTo(2));
      expect(src, contains('resolveEmbyUserAgent(userAgent)'));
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

  group('④ 图片层注入（海报/轮播/背景/头像/调色）', () {
    test('EmbyImage 请求头带 User-Agent（按服务器自定义优先）', () {
      final src = read('lib/widgets/emby_image.dart');
      expect(src, contains("'User-Agent': resolveEmbyUserAgent("));
    });

    test('沉浸式氛围背景取色带鉴权头 + UA（700）', () {
      final src = read('lib/widgets/artwork_ambient_background.dart');
      expect(src, contains('mediaAuthHeaders('),
          reason: '飞牛图片鉴权在请求头，取色必须带');
      final palette = read('lib/services/poster_palette.dart');
      expect(palette, contains('withEmbyUa(headers)'));
    });

    test('PosterPalette 取色下载带 UA', () {
      final src = read('lib/services/poster_palette.dart');
      expect(src, contains('withEmbyUa(headers)'));
    });

    test('ServerCard 头像（Image.network）带 UA', () {
      final src = read('lib/widgets/server_card.dart');
      expect(src, contains('withEmbyUa(imageHeaders)'));
    });

    test('图片缓存 HttpFileService 兜底注入 UA', () {
      final src = read('lib/services/cache/himi_image_cache_manager.dart');
      expect(src, contains('_UaHttpFileService'));
      expect(src, contains('withEmbyUa(headers)'));
    });
  });

  group('⑤ 原生封面注入（Qt/安卓/鸿蒙）', () {
    test('Qt QNetworkAccessManager 全请求注入 UA（同值固化）', () {
      final src = read('native/windows_qt_player/src/main.cpp');
      expect(src, contains('class UaNetworkAccessManager'));
      expect(src, contains('r.setRawHeader("User-Agent", "HIMI/1.0 (mpv)")'));
    });

    test('安卓 NativeLogoLoader 带 UA（同值固化）', () {
      final src = read(
          'android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/NativeLogoLoader.kt');
      expect(src, contains('conn.setRequestProperty("User-Agent", "HIMI/1.0 (mpv)")'));
    });

    test('鸿蒙 UaImage 组件（Image 无 header 能力 → http+PixelMap）', () {
      const ua = 'HIMI/1.0 (mpv)';
      expect(kEmbyUserAgent, ua, reason: '固化字符串与主工程常量同步');
      final src = read(
          'plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/UaImage.ets');
      expect(src, contains('UA_IMAGE_USER_AGENT'));
      expect(src, contains(ua));
      expect(src, contains('createPixelMap'));
      // 三处图片出口都换 UaImage
      final panel = read(
          'plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/NativePlayerPanel.ets');
      expect(panel, contains('UaImage({ url: e.poster'));
      final view = read(
          'plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/HimiNativePlayerView.ets');
      expect(view, contains('UaImage({ url: ep.poster'));
      expect(view, contains('UaImage({ url: this.logoUrl'));
    });
  });

  group('⑥ 每服务器 UA 串线（服务/播放/表单）', () {
    test('服务工厂 configure 带 per-server UA', () {
      final src = read('lib/providers/emby_provider.dart');
      expect(src, contains('userAgent: server.userAgent'));
    });

    test('播放引擎下发 UA（mpv 流选项 + mdk/Erika 桥接）', () {
      final src = read('lib/screens/player/player_screen.dart');
      expect(src, contains('_applyPlaybackUserAgent('));
      expect(src, contains("player.applyUserAgent(ua)"));
      final bridge = read('lib/player_core/player_core_bridge.dart');
      expect(bridge, contains('void applyUserAgent(String ua)'));
    });

    test('服务器表单有自定义 UA 输入 + 全链路透传', () {
      final src = read('lib/screens/servers/server_manager_screen.dart');
      expect(src, contains('serverUserAgentField'));
      expect(src, contains('userAgent: _uaController.text.trim()'));
      final setup = read('lib/services/lan_config/emby_setup_service.dart');
      expect(setup, contains('String? userAgent'));
    });

    test('会话持久化带 userAgent（重启不丢自定义 UA）', () {
      final auth = read('lib/services/emby_auth_service.dart');
      expect(auth, contains("'userAgent': userAgent"));
      final backup = read('lib/services/backup/backup_service.dart');
      expect(backup, contains("'userAgent': session['userAgent']"));
    });
  });

  group('⑦ URL 鉴权门控（api_key 仅 Emby 流端点，700 观众闪退根因）', () {
    test('_authorizeUrl 门控：非 Emby 端点不追加 api_key', () {
      final src = read('lib/services/player/mpv_player_adapter.dart');
      // 门控标志：fnOS 云盘 AWS 预签名直链追加 api_key 会破坏签名 →
      // 403 XML 被 mpv 当 playlist → 观众开始播放即闪退。
      expect(src, contains('final isEmbyEndpoint'));
      expect(src, contains('if (!isEmbyEndpoint) return url;'));
    });

    test('原生面板海报走本机代理（不拼 api_key，U2/④）', () {
      final src = read('lib/screens/player/player_screen.dart');
      expect(src, contains('LocalMediaProxy.instance.image('));
      expect(src, isNot(contains(r'api_key=$_currentToken')),
          reason: '海报 URL 拼 api_key 破坏飞牛 Authx（含 query 签名）');
    });
  });
}

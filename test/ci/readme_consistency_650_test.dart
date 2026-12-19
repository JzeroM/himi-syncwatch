import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 650：README 与代码实际状态保持一致。
///
/// 【为什么需要】README 长期未更新，积累了多处过时描述：
/// - Windows 默认引擎写「MDK」，实际已是 **MPV**（646.1 起）
/// - Android 默认引擎写「MDK」，实际已是 **MPV**（2026-10 起）
/// - 引擎数量写「三播放引擎」，实际有四个（MDK/media_kit/Erika/MPV）
/// - 技术栈表 Windows 写「media_kit」，实际默认 MPV
/// - 说明文字写「自编译 libmpv 内核」，638 起已改为官方 + shinchiro
/// - 项目结构缺 `player_core/` 与 `plugins/`
void main() {
  late String readme;
  late String engineSrc;

  setUpAll(() {
    readme = File('README.md').readAsStringSync();
    engineSrc = File('lib/services/player/player_engine.dart').readAsStringSync();
  });

  group('① 引擎数量与列表', () {
    test('681：README 按平台描述引擎矩阵（不再写死数量）', () {
      // 681 收敛后各平台引擎数不同（安卓手机 1 / TV 3 / 其它 1），
      // 写死「四播放引擎」已不成立。
      expect(readme, isNot(contains('四播放引擎')));
      expect(readme, contains('## 播放引擎'));
    });

    test('特性表列出 MPV', () {
      expect(readme, contains('MPV'));
      expect(readme, contains('原生 Surface'));
    });
  });

  group('② 平台默认引擎与代码一致', () {
    test('代码：Windows 默认 MPV', () {
      final start = engineSrc.indexOf('static PlayerEngine defaultEngine()');
      expect(start, greaterThan(-1));
      final body = engineSrc.substring(start);
      final winIdx = body.indexOf('TargetPlatform.windows');
      expect(winIdx, greaterThan(-1));
      final winBlock = body.substring(winIdx);
      expect(winBlock, contains('return PlayerEngine.mpv'));
    });

    test('README：Windows 播放内核为 MPV', () {
      expect(readme, contains('Windows x64 | 10+ | MPV'));
    });

    test('代码：Android 默认 MPV', () {
      final start = engineSrc.indexOf('static PlayerEngine defaultEngine()');
      final body = engineSrc.substring(start);
      final andIdx = body.indexOf('TargetPlatform.android');
      expect(andIdx, greaterThan(-1));
      final andBlock = body.substring(andIdx);
      expect(andBlock, contains('return PlayerEngine.mpv'));
    });

    test('README：Android 播放内核为 MPV', () {
      expect(readme, contains('Android | 8.0（API 26） | MPV'));
    });

    test('694：README：Android TV 双引擎 MDK / MPV（Erika 已移除）', () {
      expect(readme, contains('MDK / MPV'));
      expect(readme, isNot(contains('MDK / Erika / MPV')),
          reason: '694：TV 移除 Erika（用户拍板），Erika 仅 iOS 保留');
    });
  });

  group('②b 694 新特性描述（防 README 再腐化）', () {
    test('弹幕弹窗/搜索绑定已写入', () {
      expect(readme, contains('弹幕弹窗'));
    });

    test('画质增强（Anime4K）已写入', () {
      expect(readme, contains('Anime4K'));
    });

    test('默认播放器设置已写入', () {
      expect(readme, contains('默认播放器'));
    });

    test('解码模式胶囊已写入', () {
      expect(readme, contains('解码模式胶囊'));
    });
  });

  group('②c HDR 与杜比视界描述（防 README 再腐化）', () {
    test('HDR 与杜比视界章节存在', () {
      expect(readme, contains('## HDR 与杜比视界'));
      expect(readme, contains('杜比视界'));
    });

    test('DV 动态元数据/感知映射已写入', () {
      expect(readme, contains('RPU'));
      expect(readme, contains('BT.2390'));
    });

    test('HDR 输出策略关键事实已写入', () {
      expect(readme, contains('HDR10'));
      expect(readme, contains('HLG'));
      expect(readme, contains('tone map'));
      expect(readme, contains('峰值亮度'));
    });
  });

  group('②d 817 定位：媒体客户端（多服务器）+ 画质增强超分', () {
    test('标题不再是「Emby 客户端」，而是「媒体客户端」', () {
      expect(readme, contains('跨平台媒体客户端'));
      expect(readme, isNot(contains('跨平台 Emby 客户端')),
          reason: '已支持飞牛影视，不能再自称 Emby 客户端');
    });

    test('列出飞牛影视（与代码 ServerTypes.fnos 一致）', () {
      final cfg =
          File('lib/models/emby_server_config.dart').readAsStringSync();
      expect(cfg, contains("static const String fnos = 'fnos'"),
          reason: '代码中的飞牛服务器类型');
      expect(readme, contains('飞牛影视'));
      expect(readme, contains('多服务器'));
    });

    test('画质增强写明超分档位与模式链（不只写一句 Anime4K）', () {
      for (final kw in ['ArtCNN', 'A/A+/B/B+/C/C+', '动态亮度增强']) {
        expect(readme, contains(kw), reason: '缺少画质增强要素 $kw');
      }
      expect(readme, contains('## 画质增强（实时超分）'));
    });

    test('iOS 原生超分档位已写明', () {
      for (final kw in ['MetalFX', 'VSR', 'FSR 1.0', '跟随画质增强']) {
        expect(readme, contains(kw), reason: '缺少 Erika 超分档位 $kw');
      }
    });
  });

  group('③ 过时描述已清除', () {
    test('不再写「自编译 libmpv 内核」', () {
      expect(
        readme,
        isNot(contains('自编译 libmpv 内核')),
        reason: '638 起改为 media_kit 官方 + shinchiro 完整版',
      );
    });

    test('技术栈不再把 media_kit 标为 Windows 默认', () {
      expect(
        readme,
        isNot(contains('播放引擎（Windows） | media_kit')),
      );
    });

    test('技术栈包含 MPV 行', () {
      expect(readme, contains('播放引擎（主力）'));
      expect(readme, contains('MPV（原生 Surface'));
    });

    test('不再声称鸿蒙「房间同步、扫码、选图、动态图标暂不可用」', () {
      // 该描述已过时：鸿蒙 RTM 已接入（629 NAPI 直连），选图有
      // file_picker_ohos 实现，扫码/动态图标也已可用。
      expect(
        readme,
        isNot(contains('房间同步、扫码、选图、动态图标暂不可用')),
      );
    });

    test('不再声称鸿蒙 P1 只输出 SDR 纹理', () {
      // 该描述已过时（鸿蒙也走 MPV 原生 Surface）。
      expect(
        readme,
        isNot(contains('鸿蒙 P1 输出经 tone map 的 SDR 纹理')),
      );
    });
  });

  group('④ 项目结构完整', () {
    test('列出 player_core/', () {
      expect(readme, contains('player_core/'));
    });

    test('列出 plugins/ 及各平台插件', () {
      expect(readme, contains('plugins/'));
      for (final p in [
        'himi_mpv_core',
        'himi_mpv_android',
        'himi_mpv_ohos',
        'himi_mpv_windows',
      ]) {
        expect(readme, contains(p), reason: '缺少插件 $p');
      }
    });
  });

  group('⑤ 基本信息', () {
    test('平台覆盖 5 个平台', () {
      for (final p in ['Android', 'iOS', 'Windows', 'Android TV', 'HarmonyOS']) {
        expect(readme, contains(p), reason: '缺少平台 $p');
      }
    });

    test('下载说明列出四类产物', () {
      expect(readme, contains('.apk'));
      expect(readme, contains('-setup.exe'));
      expect(readme, contains('.zip'));
      expect(readme, contains('.ipa'));
    });
  });
}

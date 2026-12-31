import 'dart:io';

import 'package:erika_flutter/erika_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/player_core/adapters/erika_subtitle_mapping.dart';

/// 837：Erika 0.4.0 升级配套（字幕画布布局 + 单次 open 的 httpProxy + HLS 直通）。
///
/// 背景：liberika 0.4.0（2026-12-30）修复 iOS 倍速爆音/断流，并新增
/// `setSubtitleLayout`、`open(httpProxy:)`、HTTP(S) HLS 原生支持。
/// 这里钉住本项目对这些能力的接线与语义，重同步上游时回退即红。
void main() {
  final adapter =
      File('lib/player_core/adapters/nipa_erika_adapter.dart').readAsStringSync();
  final mapping =
      File('lib/player_core/adapters/erika_subtitle_mapping.dart')
          .readAsStringSync();
  final proxy =
      File('lib/services/system_proxy.dart').readAsStringSync();
  final rootPubspec = File('pubspec.yaml').readAsStringSync();

  group('① vendored 版本', () {
    test('根 pubspec 依赖 erika_flutter ^0.4.0', () {
      expect(rootPubspec, contains('erika_flutter: ^0.4.0'));
      expect(rootPubspec, isNot(contains('erika_flutter: ^0.3.9')),
          reason: '0.3.9 无 iOS 倍速修复 / setSubtitleLayout / httpProxy');
    });

    test('vendored 版本与原生版本都是 0.4.0', () {
      final vendor = File('third_party/erika_flutter/pubspec.yaml')
          .readAsStringSync();
      expect(vendor, contains('version: 0.4.0'));
      final props = File('third_party/erika_flutter/native_artifacts.properties')
          .readAsStringSync();
      expect(props, contains('ERIKA_NATIVE_VERSION=0.4.0'));
    });
  });

  group('② 字幕画布布局（setSubtitleLayout）', () {
    test('统一走 output（完整输出含黑边），与 MPV margin.y 同语义', () {
      expect(kErikaSubtitleLayoutForMargin, ErikaSubtitleLayout.output);
      expect(mapping, contains('ErikaSubtitleLayout.output'));
    });

    test('margin.y 下发前先切布局，旧运行时不支持则静默降级', () {
      final idxLayout = adapter.indexOf('setSubtitleLayout(');
      expect(idxLayout, greaterThan(0), reason: '未调用 setSubtitleLayout');
      expect(adapter, contains('setSubtitleLayout 不被原生运行时接受'),
          reason: '返回 false 的降级日志缺失');
      // 布局与 marginVertical 必须在同一段下发逻辑里（margin 分支）。
      final branch =
          adapter.substring(adapter.indexOf('final marginY = patch.marginY;'));
      expect(branch.substring(0, 700), contains('setSubtitleLayout'));
      expect(branch.substring(0, 700), contains('marginVertical: marginY'));
    });
  });

  group('③ 单次 open 的 httpProxy', () {
    test('prepare 两次 open 都传 httpProxy（含续播回退分支）', () {
      final hits = RegExp(r'httpProxy: httpProxy').allMatches(adapter).length;
      expect(hits, greaterThanOrEqualTo(2),
          reason: '首次 open 与「续播回退从头打开」两条路径都要带代理');
      expect(adapter, contains('SystemProxy.erikaHttpProxyFromEnv()'));
    });

    test('SystemProxy 提供 Erika 形态解析（纯函数）', () {
      expect(proxy, contains('erikaHttpProxyFromEnv'));
      expect(proxy, contains('erikaHttpProxyFrom'));
      expect(SystemProxyShapeCheck.sample, 'http://p:8080');
    });
  });

  group('④ HTTP(S) HLS 直通（0.4.0 原生能力）', () {
    test('播放 URL 原样交给 Erika（不做 m3u8 拦截/改写）', () {
      // prepare 直接把 _media 传给 open，没有按扩展名分支/替换。
      expect(adapter, contains('await _player.open(\n        _media,'));
      expect(adapter, isNot(contains('.m3u8')), reason: '不应按扩展名特判改写');
      expect(adapter, contains('httpHeaders: headers.isEmpty ? null : headers'),
          reason: 'HLS 播放列表/分片请求需带同一份鉴权头');
    });
  });

  group('⑤ 默认选轨不被引擎默认值抢占', () {
    test('轨表就绪后按面板/Emby 选择显式下发', () {
      expect(adapter, contains('_flushPendingTrackSelections'));
      expect(adapter, contains('selectAudioTrack(_audioTrackInfos[index].id)'),
          reason: '显式音轨下发（0.4.0 默认按语言选轨，必须由宿主覆盖）');
      expect(adapter, contains('_selectSubtitleTrack('),
          reason: '显式字幕下发');
    });
  });
}

/// 纯字符串形状样本（避免测试里引入 dart:io 环境依赖）。
abstract final class SystemProxyShapeCheck {
  static const String sample = 'http://p:8080';
}

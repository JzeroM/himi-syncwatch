import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';

/// 823：iOS/Erika 网络缓冲设置。
///
/// 【背景】Erika 原生 HTTP 预读只有 **2 MiB**——40 Mbps 片源只够 0.4 秒，
/// 点「继续播放」时网络一抖就报「播放失败，重试」。MPV 侧一直有
/// `demuxer-max-bytes` 兜着，只有 iOS 缺，故新增两项并在设置页暴露。
void main() {
  group('823 Erika 缓冲设置', () {
    test('默认值：预读 32MB / 回退 64MB（足以覆盖 ~6.5s @40Mbps）', () {
      const s = AppSettings();
      expect(s.erikaReadAheadMb, 32);
      expect(s.erikaBackBufferMb, 64);
    });

    test('toJson 写入两项', () {
      const s = AppSettings();
      final json = s.toJson();
      expect(json['erikaReadAheadMb'], 32);
      expect(json['erikaBackBufferMb'], 64);
    });

    test('fromJson 往返一致', () {
      final s = const AppSettings().copyWith(
        erikaReadAheadMb: 64,
        erikaBackBufferMb: 128,
      );
      final back = AppSettings.fromJson(s.toJson());
      expect(back.erikaReadAheadMb, 64);
      expect(back.erikaBackBufferMb, 128);
    });

    test('旧存档缺字段 → 回落默认（不因升级丢配置/崩）', () {
      final legacy = const AppSettings().toJson()
        ..remove('erikaReadAheadMb')
        ..remove('erikaBackBufferMb');
      final back = AppSettings.fromJson(legacy);
      expect(back.erikaReadAheadMb, 32);
      expect(back.erikaBackBufferMb, 64);
    });

    test('copyWith 未传时保持原值', () {
      final s = const AppSettings().copyWith(erikaReadAheadMb: 48);
      final s2 = s.copyWith(erikaBackBufferMb: 96);
      expect(s2.erikaReadAheadMb, 48);
      expect(s2.erikaBackBufferMb, 96);
    });
  });
}

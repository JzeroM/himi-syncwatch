import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';

/// 700：音频直通（bitstream passthrough）——设置语义 / 三端下发 / 内核补丁钉子。
void main() {
  group('① 设置语义（默认关；子开关依赖主开关）', () {
    test('主开关/子开关默认全关', () {
      const s = AppSettings();
      expect(s.audioPassthrough, isFalse);
      expect(s.audioPassthroughFallback, isFalse);
    });

    test('序列化往返 + 旧存档缺 key 按关处理', () {
      final s = const AppSettings().copyWith(
          audioPassthrough: true, audioPassthroughFallback: true);
      final json = s.toJson();
      expect(json['audioPassthrough'], isTrue);
      expect(json['audioPassthroughFallback'], isTrue);
      final back = AppSettings.fromJson(json);
      expect(back.audioPassthrough, isTrue);
      expect(back.audioPassthroughFallback, isTrue);
      final old = AppSettings.fromJson(const {});
      expect(old.audioPassthrough, isFalse);
      expect(old.audioPassthroughFallback, isFalse);
    });

    test('关主开关时子开关一并关（UI onTap 语义钉住）', () {
      // 设置页 onTap/onChanged 在关主开关时连带
      // update(audioPassthroughFallback: false)——置灰子开关防「孤儿开启」。
      final ui = File('lib/screens/settings/engine_config_screen.dart')
          .readAsStringSync();
      expect(
          ui,
          contains(
              'if (!on && settings.audioPassthroughFallback)'));
      // 子开关 onChanged 为 null = 置灰不可点（依赖关系可见）。
      expect(ui, contains('onChanged: settings.audioPassthrough'));
      // 【700】三端可见（Windows/鸿蒙也要直通）：块在 Android 专属 if 之外，
      // 仅 iOS 隐藏（Erika 无 mpv 通路）。防回归：不能放回 Android 块内。
      expect(ui, contains('if (defaultTargetPlatform != TargetPlatform.iOS)'));
      final androidBlk = ui.indexOf(
          'if (defaultTargetPlatform == TargetPlatform.android) ...[');
      final ptBlk = ui.indexOf('音频直通（bitstream passthrough）');
      expect(ptBlk, greaterThan(0));
      expect(ptBlk, greaterThan(androidBlk));
    });

    test('update() 透传两个字段', () {
      // settings_provider.update 命名参数存在即视为接线（回归钉）。
      final p =
          File('lib/providers/settings_provider.dart').readAsStringSync();
      expect(p, contains('bool? audioPassthrough,'));
      expect(p, contains('bool? audioPassthroughFallback,'));
      expect(p, contains('audioPassthrough: audioPassthrough,'));
      expect(p, contains('audioPassthroughFallback: audioPassthroughFallback,'));
    });
  });

  group('② 下发钉子（player_screen._applyAudioPassthrough）', () {
    final screen =
        File('lib/screens/player/player_screen.dart').readAsStringSync();

    test('开关关 = audio-spdif 清空回 PCM', () {
      // spdif 变量：开=编码清单，关=空串 → 写空即回落 PCM。
      expect(screen, contains("_setMpvProperty('audio-spdif', spdif)"));
    });

    test('三端编码清单：鸿蒙 ac3,eac3（Kodi 兼容技巧），其余全格式', () {
      // AC3 裸帧可走 E-AC-3 兼容通路（DD+ 解码器收 DD core，Kodi 同款）。
      expect(screen, contains("'ac3,eac3,dts,dts-hd,truehd'"));
      expect(screen, contains("ohos ? 'ac3,eac3'"));
    });

    test('兜底 = lavcac3enc（鸿蒙转 eac3）；关时不挂 af', () {
      expect(screen, contains("'lavcac3enc=encoder=eac3'"));
      expect(screen, contains("_setMpvProperty('af', af)"));
    });

    test('鸿蒙喂法开关（验证期双喂法）+ iOS 跳过', () {
      expect(screen, contains("'ohaudio-passthrough-mode'"));
      expect(screen, contains('OHOS_PT_MODE'));
      expect(screen, contains('TargetPlatform.iOS'));
    });

    test('签名短路（设置变更自动重放）+ 换媒清零', () {
      expect(screen, contains('_audioPassthroughSig == sig'));
      expect(screen, contains('_audioPassthroughSig = null;'));
    });
  });

  group('③ 内核补丁钉子（鸿蒙 ao_ohaudio 直通）', () {
    test('补丁存在：E-AC-3 直通 + 双喂法 + IEC61937 剥离', () {
      final patch = File('scripts/mpv/patches/ohos-mpv-ohaudio-passthrough.patch')
          .readAsStringSync();
      expect(patch, contains('AUDIOSTREAM_ENCODING_TYPE_E_AC3'));
      // 喂法开关（1=IEC61937 原样 / 2=裸帧）
      expect(patch, contains('passthrough-mode'));
      // IEC61937 同步字剥离（0xF872 0x4E1F 小端字节）
      expect(patch, contains('0x72, 0xF8, 0x1F, 0x4E'));
      // Pd 语义分支：E-AC-3(0x15)=字节 / 其余=比特
      expect(patch, contains('0x15'));
    });

    test('build_ohos.sh 接入（恒打，与 EL 开关无关）', () {
      final sh = File('scripts/mpv/build_ohos.sh').readAsStringSync();
      expect(sh, contains('ohos-mpv-ohaudio-passthrough.patch'));
      // EL 补丁在 OHOS_ENABLE_DV_EL 门内；直通补丁在门外 = 恒打。
      final gateIdx = sh.indexOf('OHOS_ENABLE_DV_EL="\${OHOS_ENABLE_DV_EL');
      // 【钉的是调用点不是变量定义】变量可在门外、调用误入门内（700 踩过：
      // 默认跳过 EL 门 → 补丁从未应用，产物里根本没有直通代码）。
      final ptIdx =
          sh.indexOf('apply_kernel_patch "\$SRC/libmpv/mpv" "\$PASSTHROUGH_PATCH"');
      expect(gateIdx, greaterThan(0));
      expect(ptIdx, greaterThan(0));
      expect(ptIdx, lessThan(gateIdx), reason: '直通补丁调用须在 EL 门之外');
    });

    test('FFmpeg 编码器：兜底需要 ac3/eac3（两端 configure 已加）', () {
      final android =
          File('scripts/mpv/build_android.sh').readAsStringSync();
      expect(android, contains('--enable-encoder=mjpeg,png,ac3,eac3'));
      final ohos = File('scripts/mpv/build_ohos.sh').readAsStringSync();
      expect(ohos, contains('--enable-encoder=png,mjpeg,ac3,eac3'));
    });
  });
}

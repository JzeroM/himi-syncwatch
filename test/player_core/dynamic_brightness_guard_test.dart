import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/services/player/dynamic_brightness/dynamic_brightness_manager.dart';

/// 699：动态亮度增强守卫与管线测试（改名前为 SDR→HDR 上映射）。
///
/// 【生效判定（定稿）】跟随「输出是否 HDR」，不看片源类型：
/// - HDR/DV 片源（自动直出）→ 生效
/// - SDR 片源 + 开「SDR→HDR 直出」→ 生效
/// - SDR 片源 + 未开直出（SDR 输出）→ 不应用
/// - 非 HDR 屏 → 整体跳过
///
/// 开关①（SDR→HDR 直出）语义独立不变。
void main() {
  group('① 动态亮度增强守卫（跟随输出是否 HDR）', () {
    test('未选中 → 关', () {
      final r = DynamicBrightnessGuard.check(
        enabled: false,
        displayHdr: true,
        hdrOutput: true,
      );
      expect(r, DynamicBrightnessSkipReason.off);
    });

    test('非 HDR 屏 → 跳过', () {
      final r = DynamicBrightnessGuard.check(
        enabled: true,
        displayHdr: false,
        hdrOutput: true,
      );
      expect(r, DynamicBrightnessSkipReason.nonHdrDisplay);
    });

    test('SDR 输出（片源 SDR 且未开直出）→ 不应用', () {
      final r = DynamicBrightnessGuard.check(
        enabled: true,
        displayHdr: true,
        hdrOutput: false,
      );
      expect(r, DynamicBrightnessSkipReason.sdrOutput);
    });

    test('HDR 片源（自动直出，无需开关①）→ 生效', () {
      final r = DynamicBrightnessGuard.check(
        enabled: true,
        displayHdr: true,
        hdrOutput: true, // isHdrContent || directOn
      );
      expect(r, DynamicBrightnessSkipReason.none);
    });

    test('SDR 片源 + 开直出（输出变 HDR）→ 生效', () {
      // hdrOutput = isHdrContent(false) || directOn(true) = true
      final r = DynamicBrightnessGuard.check(
        enabled: true,
        displayHdr: true,
        hdrOutput: true,
      );
      expect(r, DynamicBrightnessSkipReason.none);
    });

    test('跳过标签文案', () {
      expect(DynamicBrightnessSkipReason.nonHdrDisplay.label, '跳过：非 HDR 屏');
      expect(DynamicBrightnessSkipReason.sdrOutput.label,
          '跳过：SDR 输出（开直出后生效）');
    });
  });

  group('② 开关①（SDR→HDR 直出）守卫——语义不变', () {
    test('未开 → 关', () {
      final r = SdrToHdrDirectGuard.check(
        directOn: false,
        displayHdr: true,
        isHdrContent: false,
      );
      expect(r, SdrToHdrDirectSkipReason.off);
    });

    test('非 HDR 屏 → 跳过', () {
      final r = SdrToHdrDirectGuard.check(
        directOn: true,
        displayHdr: false,
        isHdrContent: false,
      );
      expect(r, SdrToHdrDirectSkipReason.nonHdrDisplay);
    });

    test('片源原生 HDR → 跳过（无需再直出）', () {
      final r = SdrToHdrDirectGuard.check(
        directOn: true,
        displayHdr: true,
        isHdrContent: true,
      );
      expect(r, SdrToHdrDirectSkipReason.hdrContent);
    });

    test('全条件满足 → 生效', () {
      final r = SdrToHdrDirectGuard.check(
        directOn: true,
        displayHdr: true,
        isHdrContent: false,
      );
      expect(r, SdrToHdrDirectSkipReason.none);
    });
  });

  group('③ 设置序列化（dynamicBrightness，改名存档兼容）', () {
    test('默认值', () {
      const s = AppSettings();
      expect(s.sdrToHdr, isFalse);
      expect(s.sdrToHdrTargetNits, 1000);
      expect(s.dynamicBrightness, isFalse);
    });

    test('toJson / fromJson 往返（新 key）', () {
      const s = AppSettings(
        sdrToHdr: true,
        sdrToHdrTargetNits: 1500,
        dynamicBrightness: true,
      );
      final json = s.toJson();
      expect(json.containsKey('dynamicBrightness'), isTrue);
      final back = AppSettings.fromJson(json);
      expect(back.sdrToHdr, isTrue);
      expect(back.sdrToHdrTargetNits, 1500);
      expect(back.dynamicBrightness, isTrue);
    });

    test('旧存档 key sdrToHdrUpMapping（699 改名前）容错迁移', () {
      final back = AppSettings.fromJson(const <String, Object?>{
        'sdrToHdrUpMapping': true,
      });
      expect(back.dynamicBrightness, isTrue);
    });

    test('copyWith', () {
      const s = AppSettings();
      final s2 = s.copyWith(dynamicBrightness: true);
      expect(s2.dynamicBrightness, isTrue);
      expect(s2.sdrToHdr, isFalse);
    });

    test('旧存档（无字段）回退默认', () {
      final back = AppSettings.fromJson(const <String, Object?>{});
      expect(back.sdrToHdr, isFalse);
      expect(back.sdrToHdrTargetNits, 1000);
      expect(back.dynamicBrightness, isFalse);
    });
  });

  group('④ 着色器文件与管线（改名 dynamic_brightness.glsl）', () {
    test('GLSL 已改名且含 PQ 编解码与 BT.2020 亮度权重（移植自 ReShade）', () {
      final glsl = File(
        'third_party/hdr_dynamic_up_mapping/glsl/dynamic_brightness.glsl',
      ).readAsStringSync();
      expect(glsl, contains('nitsToPq'));
      expect(glsl, contains('pqToNits'));
      expect(glsl, contains('0.2627'));
      expect(glsl, contains('SDR_PEAK_NITS'));
      expect(glsl, contains('TARGET_PEAK_NITS'));
      expect(glsl, contains('//!HOOK MAIN'));
      // 旧文件名不得残留（改名彻底）
      expect(
        File('third_party/hdr_dynamic_up_mapping/glsl/sdr_to_hdr.glsl')
            .existsSync(),
        isFalse,
      );
    });

    test('管线常量与解包路径指向新文件名', () {
      expect(DynamicBrightnessPipeline.shaderFile, 'dynamic_brightness.glsl');
      expect(DynamicBrightnessAssets.assetVersion, 'v2');
    });

    test('vendor 含 GPL-3.0 LICENSE + NOTICE（注明改名与生效范围）', () {
      final license =
          File('third_party/hdr_dynamic_up_mapping/LICENSE').readAsStringSync();
      expect(license, contains('GNU GENERAL PUBLIC LICENSE'));
      expect(license, contains('Version 3'));
      final notice =
          File('third_party/hdr_dynamic_up_mapping/NOTICE.md').readAsStringSync();
      expect(notice, contains('MiyakoIsland/HDR-Dynamic-Up-Mapping-PQ'));
      expect(notice, contains('GPL-3.0'));
      expect(notice, contains('dynamic_brightness.glsl'));
      expect(notice, contains('动态亮度增强'));
    });
  });

  group('⑤ UI 文案与解耦（699）', () {
    test('设置页单选项为「动态亮度增强」，无「请先开启直出」硬拦截', () {
      final src =
          File('lib/screens/settings/engine_config_screen.dart').readAsStringSync();
      expect(src, contains("'dynamicBrightness': '动态亮度增强'"));
      expect(src, isNot(contains('请先开启 SDR→HDR 直出')));
      expect(src, isNot(contains('sdrToHdrUpMapping')));
    });

    test('播放页生效判定：hdrOutput = 片源 HDR || 开直出（解耦）', () {
      final src =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(src, contains('final hdrOutput = isHdrContent || directOn;'));
      expect(src, contains('DynamicBrightnessGuard.check('));
    });
  });
}

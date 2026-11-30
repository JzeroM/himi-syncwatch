import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/services/player/sdr_to_hdr/sdr_to_hdr_manager.dart';

/// 698：SDR→HDR 增强守卫与管线测试。
///
/// - 守卫：非 HDR 屏 / 片源 HDR / iOS / 未开直出 → 静默跳过
/// - 管线：着色器写入 glsl-shaders（与 Anime4K 单选互斥）
/// - 设置序列化：sdrToHdr / sdrToHdrTargetNits / sdrToHdrUpMapping
void main() {
  group('① SDR→HDR 上映射守卫', () {
    test('未开直出 → 跳过（前置约束）', () {
      final r = SdrToHdrGuard.checkUpMapping(
        directOn: false,
        upMappingOn: true,
        displayHdr: true,
        isHdrContent: false,
      );
      expect(r, SdrToHdrSkipReason.noDirect);
    });

    test('非 HDR 屏 → 跳过', () {
      final r = SdrToHdrGuard.checkUpMapping(
        directOn: true,
        upMappingOn: true,
        displayHdr: false,
        isHdrContent: false,
      );
      expect(r, SdrToHdrSkipReason.nonHdrDisplay);
    });

    test('片源原生 HDR → 跳过', () {
      final r = SdrToHdrGuard.checkUpMapping(
        directOn: true,
        upMappingOn: true,
        displayHdr: true,
        isHdrContent: true,
      );
      expect(r, SdrToHdrSkipReason.hdrContent);
    });

    test('全条件满足 → 生效', () {
      final r = SdrToHdrGuard.checkUpMapping(
        directOn: true,
        upMappingOn: true,
        displayHdr: true,
        isHdrContent: false,
      );
      expect(r, SdrToHdrSkipReason.none);
    });

    test('未开上映射 → 关', () {
      final r = SdrToHdrGuard.checkUpMapping(
        directOn: true,
        upMappingOn: false,
        displayHdr: true,
        isHdrContent: false,
      );
      expect(r, SdrToHdrSkipReason.off);
    });
  });

  group('② SDR→HDR 直出守卫', () {
    test('非 HDR 屏 → 跳过', () {
      final r = SdrToHdrGuard.checkDirect(
        directOn: true,
        displayHdr: false,
        isHdrContent: false,
      );
      expect(r, SdrToHdrSkipReason.nonHdrDisplay);
    });

    test('全条件满足 → 生效', () {
      final r = SdrToHdrGuard.checkDirect(
        directOn: true,
        displayHdr: true,
        isHdrContent: false,
      );
      expect(r, SdrToHdrSkipReason.none);
    });
  });

  group('③ 设置序列化', () {
    test('默认值', () {
      const s = AppSettings();
      expect(s.sdrToHdr, isFalse);
      expect(s.sdrToHdrTargetNits, 1000);
      expect(s.sdrToHdrUpMapping, isFalse);
    });

    test('toJson / fromJson 往返', () {
      final s = const AppSettings(
        sdrToHdr: true,
        sdrToHdrTargetNits: 1500,
        sdrToHdrUpMapping: true,
      );
      final json = s.toJson();
      final back = AppSettings.fromJson(json);
      expect(back.sdrToHdr, isTrue);
      expect(back.sdrToHdrTargetNits, 1500);
      expect(back.sdrToHdrUpMapping, isTrue);
    });

    test('copyWith', () {
      const s = AppSettings();
      final s2 = s.copyWith(sdrToHdr: true, sdrToHdrTargetNits: 2000);
      expect(s2.sdrToHdr, isTrue);
      expect(s2.sdrToHdrTargetNits, 2000);
    });

    test('旧存档（无字段）回退默认', () {
      final back = AppSettings.fromJson(const <String, Object?>{});
      expect(back.sdrToHdr, isFalse);
      expect(back.sdrToHdrTargetNits, 1000);
      expect(back.sdrToHdrUpMapping, isFalse);
    });
  });

  group('④ 着色器移植守卫（GLSL 源）', () {
    test('GLSL 含 PQ 编解码与 BT.2020 亮度权重（移植自 ReShade）', () {
      final glsl = File(
        'third_party/hdr_dynamic_up_mapping/glsl/sdr_to_hdr.glsl',
      ).readAsStringSync();
      expect(glsl, contains('nitsToPq'));
      expect(glsl, contains('pqToNits'));
      expect(glsl, contains('0.2627'));
      expect(glsl, contains('SDR_PEAK_NITS'));
      expect(glsl, contains('TARGET_PEAK_NITS'));
      expect(glsl, contains('//!HOOK MAIN'));
    });

    test('vendor 含 GPL-3.0 LICENSE + NOTICE', () {
      final license =
          File('third_party/hdr_dynamic_up_mapping/LICENSE').readAsStringSync();
      expect(license, contains('GNU GENERAL PUBLIC LICENSE'));
      expect(license, contains('Version 3'));
      final notice =
          File('third_party/hdr_dynamic_up_mapping/NOTICE.md').readAsStringSync();
      expect(notice, contains('MiyakoIsland/HDR-Dynamic-Up-Mapping-PQ'));
      expect(notice, contains('GPL-3.0'));
    });
  });
}

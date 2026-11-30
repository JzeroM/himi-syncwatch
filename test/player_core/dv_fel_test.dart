import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/services/player/dv_fel/dv_fel_manager.dart';

/// 699：杜比视界 P7 FEL 增强层合成——守卫/状态/字段名/构建钉子测试。
///
/// 【机制】mpv 0.42 `dovi_split` 把 P7 NALU 交织流拆出虚拟 EL dependent
/// 轨（`track-list/N/dependent`），gpu-next 合成；开关 = `track-list/N/
/// selected` 选中/取消该轨。**默认关**（逐帧合成占 GPU）。
void main() {
  group('① EL 轨定位（dependent 的 video 轨）', () {
    test('找到 dependent 轨', () {
      final idx = DvFelGuard.findElTrackIndex(const [
        DvFelTrack(index: 0, dependent: false, selected: true),
        DvFelTrack(index: 1, dependent: true, selected: true),
      ]);
      expect(idx, 1);
    });

    test('无 dependent 轨（旧内核/非交织 P7）→ null', () {
      final idx = DvFelGuard.findElTrackIndex(const [
        DvFelTrack(index: 0, dependent: false, selected: true),
      ]);
      expect(idx, isNull);
    });

    test('扫描上限防御（maxScanTracks）', () {
      expect(DvFelGuard.maxScanTracks, 32);
    });
  });

  group('② 生效状态判定', () {
    test('P7 + 开 + gpu-next + 有 EL → ✓ 已合成', () {
      expect(
        DvFelGuard.resolve(
            enabled: true, isP7: true, gpuNext: true, elTrackIndex: 1),
        DvFelState.on,
      );
    });

    test('开关关 → ✗ 开关关（默认态）', () {
      expect(
        DvFelGuard.resolve(
            enabled: false, isP7: true, gpuNext: true, elTrackIndex: 1),
        DvFelState.off,
      );
    });

    test('vo 非 gpu-next → ✗ 未合成（texture 档场景）', () {
      expect(
        DvFelGuard.resolve(
            enabled: true, isP7: true, gpuNext: false, elTrackIndex: 1),
        DvFelState.voUnsupported,
      );
    });

    test('引擎不支持（无 EL 轨，mpv<0.42）→ ✗ 引擎不支持', () {
      expect(
        DvFelGuard.resolve(
            enabled: true, isP7: true, gpuNext: true, elTrackIndex: null),
        DvFelState.engineUnsupported,
      );
    });

    test('非 P7 → — 非 P7（开关不下发）', () {
      expect(
        DvFelGuard.resolve(
            enabled: true, isP7: false, gpuNext: true, elTrackIndex: null),
        DvFelState.notP7,
      );
    });
  });

  group('③ 设置（dvFel 默认关）', () {
    test('默认关 + 序列化往返 + 旧存档回退关', () {
      const s = AppSettings();
      expect(s.dvFel, isFalse, reason: '默认关（逐帧合成占 GPU）');
      final back = AppSettings.fromJson(const AppSettings(dvFel: true).toJson());
      expect(back.dvFel, isTrue);
      final legacy = AppSettings.fromJson(const <String, Object?>{});
      expect(legacy.dvFel, isFalse);
    });

    test('copyWith', () {
      const s = AppSettings();
      expect(s.copyWith(dvFel: true).dvFel, isTrue);
    });
  });

  group('④ mpv 字段名固化（697 教训：不凭印象，防改名回归）', () {
    test('实现使用的字段与 mpv 0.42 真实字段一致', () {
      // 出处（mpv v0.42.0 源码/文档）：
      // - track-list/N/{type,dependent,selected} → player/command.c
      //   track_list 项字段（SUB_PROP_*）
      // - current-tracks/video/dolby-vision-profile → DOCS/man/input.rst
      // - current-vo → 标准属性
      // - --show-dependent-tracks → DOCS/man/options.rst
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      for (final field in const [
        'track-list/\$n/type',
        'track-list/\$n/dependent',
        'track-list/\$n/selected',
        'track-list/\$elIndex/selected',
        'current-tracks/video/dolby-vision-profile',
        'current-vo',
      ]) {
        expect(screen, contains(field), reason: '缺少字段 $field');
      }
      // 播放页应用入口存在
      expect(screen, contains('_applyDvFel()'));
    });
  });

  group('⑤ 构建钉子固化（P7 FEL 依赖 mpv 0.42 / libplacebo ≥7.387）', () {
    test('versions.env 钉 mpv 0.42 线 + libplacebo 7.387', () {
      final env = File('scripts/mpv/versions.env').readAsStringSync();
      // mpv v0.42.0 tag commit（P7 FEL 首个正式版）
      expect(env, contains('b985c3634ef056b185e3f13c7ac597b3611f5774'));
      // 鸿蒙 feat-ohos-fel（0.42-dev + ohos 适配）
      expect(env, contains('OHOS_MPV_BRANCH=feat-ohos-fel'));
      // libplacebo v7.387.0^{}（mpv 0.42 要求 ≥7.387）
      expect(env, contains('275f7dea27924cdd34ab2e6c20e448b6bc4fab65'));
    });

    test('鸿蒙补丁改用 patch -F3 容错（7.387 hunk 偏移，git apply 会挂）', () {
      final sh = File('scripts/mpv/build_ohos.sh').readAsStringSync();
      expect(sh, contains('patch -d "libmpv/\$dep" -p1 --dry-run -F3'));
      expect(sh, isNot(contains('./patch.sh')));
    });

    test('Windows 换钉 libplacebo GIT_TAG（mpv 0.42 要求）', () {
      final sh = File('scripts/mpv/build_windows.sh').readAsStringSync();
      expect(sh, contains('retag('));
      expect(sh, contains('libplacebo.cmake'));
    });

    test('vulkan.pc 版本声明过 mpv 0.42 关卡（>= 1.4.309）', () {
      // 【真机坑】mpv 0.42 meson `dependency('vulkan', version: '>= 1.4.309')`
      // ——pc 版本串如实写 1.3 会**静默禁用** mpv 侧 vulkan 上下文 →
      // libmpv 无 Vulkan 后端（构建期断言抓到）。
      final android = File('scripts/mpv/build_android.sh').readAsStringSync();
      expect(android, contains('Version: 1.4.309'));
      final ohos = File('scripts/mpv/build_ohos.sh').readAsStringSync();
      expect(ohos, contains('Version: 1.4.309'));
    });
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/player_core/player_data_models.dart';
import 'package:himi_syncwatch/services/player/anime4k/anime4k_catalog.dart';
import 'package:himi_syncwatch/services/player/anime4k/erika_upscaler_mapping.dart';

/// 766 阶段 4：iOS 画质增强 → Erika 原生超分（拍板：不走 mpv glsl-shaders）。
void main() {
  group('① 超分档映射（resolveErikaUpscaler）', () {
    test('关闭 → off', () {
      expect(
        resolveErikaUpscaler(
          enabled: false,
          choice: ErikaUpscalerChoice.followAnime4k,
          mode: Anime4KMode.b,
          quality: Anime4KQuality.high,
        ),
        PlayerUpscalerMode.off,
      );
    });

    test('iOS 独立档：MetalFX / VSR / FSR1', () {
      for (final (choice, expected) in [
        (ErikaUpscalerChoice.metalFx, PlayerUpscalerMode.erikaMetalFxSpatial),
        (ErikaUpscalerChoice.videoToolbox, PlayerUpscalerMode.erikaPlatformVideo),
        (ErikaUpscalerChoice.fsr1, PlayerUpscalerMode.erikaFsr1),
      ]) {
        expect(
          resolveErikaUpscaler(
            enabled: true,
            choice: choice,
            mode: Anime4KMode.b,
            quality: Anime4KQuality.balanced,
          ),
          expected,
          reason: '${choice.label} 映射错误',
        );
      }
    });

    test('follow + Anime4K 模式 → CNN S/M/L（质量档）', () {
      for (final (quality, expected) in [
        (Anime4KQuality.fast, PlayerUpscalerMode.erikaAnime4kS),
        (Anime4KQuality.balanced, PlayerUpscalerMode.erikaAnime4kM),
        (Anime4KQuality.high, PlayerUpscalerMode.erikaAnime4kL),
      ]) {
        expect(
          resolveErikaUpscaler(
            enabled: true,
            choice: ErikaUpscalerChoice.followAnime4k,
            mode: Anime4KMode.cPlus,
            quality: quality,
          ),
          expected,
          reason: '${quality.label} 映射错误',
        );
      }
    });

    test('follow + ArtCNN → C4F16 / C4F32（R8F64 仅桌面，iOS 不用）', () {
      for (final (quality, expected) in [
        (Anime4KQuality.fast, PlayerUpscalerMode.erikaArtCnnC4F16),
        (Anime4KQuality.balanced, PlayerUpscalerMode.erikaArtCnnC4F32),
        (Anime4KQuality.high, PlayerUpscalerMode.erikaArtCnnC4F32),
      ]) {
        expect(
          resolveErikaUpscaler(
            enabled: true,
            choice: ErikaUpscalerChoice.followAnime4k,
            mode: Anime4KMode.artCnn,
            quality: quality,
          ),
          expected,
          reason: 'ArtCNN ${quality.label} 映射错误',
        );
      }
    });

    test('Anime4K 全部模式档（含 + 柔和变体）都映射为 CNN（不丢档）', () {
      for (final mode in Anime4KMode.values) {
        if (mode == Anime4KMode.off || mode == Anime4KMode.artCnn) continue;
        final result = resolveErikaUpscaler(
          enabled: true,
          choice: ErikaUpscalerChoice.followAnime4k,
          mode: mode,
          quality: Anime4KQuality.balanced,
        );
        expect(result, PlayerUpscalerMode.erikaAnime4kM,
            reason: '${mode.label} 被错误丢弃');
      }
    });
  });

  group('② 状态串（erikaUpscalerStatusLabel）', () {
    PlayerUpscalerStatus st(PlayerUpscalerBackendStatus backend) =>
        PlayerUpscalerStatus(
          requestedMode: PlayerUpscalerMode.erikaAnime4kM,
          activeBackend: backend,
          fallbackCount: 0,
          upscaledFrames: 0,
          lastEncodeDuration: Duration.zero,
          lastGpuDuration: Duration.zero,
        );

    test('inactive 透出原因（别让用户开了没效果不知道为什么）', () {
      expect(
        erikaUpscalerStatusLabel(
          mode: PlayerUpscalerMode.erikaAnime4kM,
          status: st(PlayerUpscalerBackendStatus.inactive),
        ),
        contains('未生效'),
      );
    });

    test('building / 正常运行 / 关', () {
      expect(
        erikaUpscalerStatusLabel(
          mode: PlayerUpscalerMode.erikaAnime4kM,
          status: st(PlayerUpscalerBackendStatus.building),
        ),
        contains('编译中'),
      );
      expect(
        erikaUpscalerStatusLabel(
          mode: PlayerUpscalerMode.erikaAnime4kM,
          status: st(PlayerUpscalerBackendStatus.metalFx),
        ),
        contains('metalFx'),
      );
      expect(
        erikaUpscalerStatusLabel(
          mode: PlayerUpscalerMode.off,
          status: st(PlayerUpscalerBackendStatus.off),
        ),
        '关',
      );
    });
  });

  group('③ 设置持久化', () {
    test('默认 follow', () {
      expect(const AppSettings().erikaUpscalerChoice, 'follow');
    });

    test('round-trip + copyWith', () {
      final s = const AppSettings().copyWith(erikaUpscalerChoice: 'metalfx');
      expect(s.erikaUpscalerChoice, 'metalfx');
      expect(
        AppSettings.fromJson(s.toJson()).erikaUpscalerChoice,
        'metalfx',
      );
      expect(
        AppSettings.fromJson(const {}).erikaUpscalerChoice,
        'follow',
        reason: '旧存档缺字段回退 follow',
      );
    });
  });

  group('④ 续播 open(startPosition:) + 画质通道切换（源码钉死）', () {
    test('prepare 首选 startPosition，false 回退 seek', () {
      final adapter = File(
        'lib/player_core/adapters/nipa_erika_adapter.dart',
      ).readAsStringSync();
      expect(adapter, contains('startPosition: startDuration'));
      expect(adapter, contains('startTaken'));
      expect(adapter, contains('if (startTaken)'), reason: '成功落位不得再 seek');
    });

    test('画质增强在 Erika 档改走超分（不挂 glsl-shaders）', () {
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      final body = screen.substring(
        screen.indexOf('Future<void> _applyAnime4K({bool force = false}) async {'),
      );
      final nextMethod = body.indexOf('\n  Future<');
      final applyBody = nextMethod > 0 ? body.substring(0, nextMethod) : body;
      expect(applyBody, contains('PlayerEngine.erika'));
      expect(applyBody, contains('_applyErikaUpscaler'));
    });

    test('设置页暴露超分档选择器', () {
      final page = File(
        'lib/screens/settings/engine_config_screen.dart',
      ).readAsStringSync();
      expect(page, contains('ErikaUpscalerChoice.values'));
      expect(page, contains('erikaUpscalerChoice: v'));
    });
  });

  group('⑤ 章节 + 当前台词（0.3.x 新 API，诊断快照接入）', () {
    test('getDetailedMediaInfoAsync 采集 chapters / subtitleText', () {
      final adapter = File(
        'lib/player_core/adapters/nipa_erika_adapter.dart',
      ).readAsStringSync();
      // 章节（MKV 内嵌）与 HIMI「剧集选集」语义分离，进诊断快照。
      expect(adapter, contains('_player.chapters()'));
      expect(adapter, contains('_player.subtitleText()'));
      expect(adapter, contains("'chapters': _lastChapters"));
      expect(adapter, contains("'subtitleText': _lastSubtitleText"));
    });
  });
}

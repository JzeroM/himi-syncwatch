import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/top_bar_clock_format.dart';
import 'package:himi_syncwatch/models/version_preference.dart';

void main() {
  group('effectiveAudioRenderer（音频后端生效值）', () {
    test('Windows 固定为自动，忽略存档的 Android 后端', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      expect(AppSettings.effectiveAudioRenderer('AudioTrack'), 'auto');
      expect(AppSettings.effectiveAudioRenderer('aaudio'), 'auto');
      expect(AppSettings.effectiveAudioRenderer('opensl'), 'auto');
      expect(AppSettings.effectiveAudioRenderer('auto'), 'auto');
    });

    test('iOS 固定为自动——AudioTrack 是 Android 专属后端，设了会无声', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      expect(AppSettings.effectiveAudioRenderer('AudioTrack'), 'auto');
      expect(AppSettings.effectiveAudioRenderer('aaudio'), 'auto');
      expect(AppSettings.effectiveAudioRenderer('auto'), 'auto');
    });

    test('macOS/Linux 固定为自动', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      expect(AppSettings.effectiveAudioRenderer('AudioTrack'), 'auto');

      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      expect(AppSettings.effectiveAudioRenderer('OpenSL'), 'auto');
    });

    test('Android 放行用户设置（AAudio/OpenSL/AudioTrack 专属平台）', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      expect(AppSettings.effectiveAudioRenderer('AudioTrack'), 'AudioTrack');
      expect(AppSettings.effectiveAudioRenderer('aaudio'), 'aaudio');
      expect(AppSettings.effectiveAudioRenderer('auto'), 'auto');
    });
  });

  group('AppSettings', () {
    test('默认值', () {
      const settings = AppSettings();
      // 694：默认解码模式改为「硬解+」（Direct Surface）。
      expect(settings.decodeMode, equals('hwplus'));
      expect(settings.decodeModeUserSet, isFalse);
      expect(settings.showSyncDebug, isFalse);
      expect(settings.showNetworkSpeed, isTrue, reason: '网速显示默认开');
      expect(settings.stereoDownmix, isFalse);
      expect(settings.audioRenderer, equals('auto'));
      expect(settings.audioRendererUserSet, isFalse);
      expect(settings.eglFaultSeen, isFalse);
      expect(settings.homeCarousel, isTrue, reason: '首页轮播默认开');
    });

    test('homeCarousel：旧数据缺字段回退默认 true，可关闭并往返', () {
      expect(AppSettings.fromJson(const {}).homeCarousel, isTrue);
      expect(
        const AppSettings().copyWith(homeCarousel: false).homeCarousel,
        isFalse,
      );
      final json = const AppSettings(homeCarousel: false).toJson();
      expect(json['homeCarousel'], isFalse);
      expect(AppSettings.fromJson(json).homeCarousel, isFalse);
    });

    test('showNetworkSpeed：旧数据缺字段回退默认 true，可关闭并往返', () {
      expect(AppSettings.fromJson(const {}).showNetworkSpeed, isTrue);
      expect(
        const AppSettings().copyWith(showNetworkSpeed: false).showNetworkSpeed,
        isFalse,
      );
      final json = const AppSettings(showNetworkSpeed: false).toJson();
      expect(json['showNetworkSpeed'], isFalse);
      expect(AppSettings.fromJson(json).showNetworkSpeed, isFalse);
    });

    test('topBarClockFormat：默认关闭，非法值回退，三档可选并往返', () {
      expect(const AppSettings().topBarClockFormat, TopBarClockFormat.off);
      expect(
        AppSettings.fromJson(const {}).topBarClockFormat,
        TopBarClockFormat.off,
      );
      expect(
        AppSettings.fromJson(const {
          'topBarClockFormat': 'bogus',
        }).topBarClockFormat,
        TopBarClockFormat.off,
      );

      for (final format in TopBarClockFormat.values) {
        final json = AppSettings(topBarClockFormat: format).toJson();
        expect(json['topBarClockFormat'], format.storageValue);
        expect(AppSettings.fromJson(json).topBarClockFormat, format);
      }

      const base = AppSettings(topBarClockFormat: TopBarClockFormat.twelveHour);
      expect(base.copyWith().topBarClockFormat, TopBarClockFormat.twelveHour);
      expect(
        base
            .copyWith(topBarClockFormat: TopBarClockFormat.twentyFourHour)
            .topBarClockFormat,
        TopBarClockFormat.twentyFourHour,
      );
    });

    test('playbackSpeed：旧数据缺字段回退 1.0，可改档并往返', () {
      expect(AppSettings.fromJson(const {}).playbackSpeed, 1.0);
      expect(
        const AppSettings().copyWith(playbackSpeed: 1.5).playbackSpeed,
        1.5,
      );
      final json = const AppSettings(playbackSpeed: 2.5).toJson();
      expect(json['playbackSpeed'], 2.5);
      expect(AppSettings.fromJson(json).playbackSpeed, 2.5);
    });

    test('eglFaultSeen 旧数据缺字段 → 默认 false（未确认故障）', () {
      expect(AppSettings.fromJson(const {}).eglFaultSeen, isFalse);
      expect(
        AppSettings.fromJson(const {'videoOutput': 'surfaceView'}).eglFaultSeen,
        isFalse,
      );
    });

    test('eglFaultSeen toJson/fromJson 往返保留故障标记', () {
      final json = const AppSettings().copyWith(eglFaultSeen: true).toJson();
      expect(json['eglFaultSeen'], isTrue);
      expect(AppSettings.fromJson(json).eglFaultSeen, isTrue);
    });

    test('copyWith 透传 eglFaultSeen', () {
      const settings = AppSettings();
      expect(settings.copyWith(eglFaultSeen: true).eglFaultSeen, isTrue);
      // 未指定 → 保留原值，不被覆盖
      expect(
        settings
            .copyWith(eglFaultSeen: true)
            .copyWith(showSyncDebug: true)
            .eglFaultSeen,
        isTrue,
      );
      expect(settings.copyWith(showSyncDebug: true).eglFaultSeen, isFalse);
    });

    test('avsyncAudioAdaptive 旧数据缺字段 → 默认 false（默认关）', () {
      expect(AppSettings.fromJson(const {}).avsyncAudioAdaptive, isFalse);
    });

    test('avsyncAudioAdaptive toJson/fromJson 往返', () {
      final json =
          const AppSettings().copyWith(avsyncAudioAdaptive: true).toJson();
      expect(json['avsyncAudioAdaptive'], isTrue);
      expect(AppSettings.fromJson(json).avsyncAudioAdaptive, isTrue);
      expect(const AppSettings().toJson()['avsyncAudioAdaptive'], isFalse);
    });

    test('videoDecoderNoImage 旧数据缺字段 → 默认 false（保持 image=1）', () {
      expect(AppSettings.fromJson(const {}).videoDecoderNoImage, isFalse);
    });

    test('videoDecoderNoImage toJson/fromJson 往返（1.1.189 实验开关）', () {
      final json =
          const AppSettings().copyWith(videoDecoderNoImage: true).toJson();
      expect(json['videoDecoderNoImage'], isTrue);
      expect(AppSettings.fromJson(json).videoDecoderNoImage, isTrue);
      // 默认 false 也落盘
      expect(const AppSettings().toJson()['videoDecoderNoImage'], isFalse);
    });

    test('copyWith 透传 videoDecoderNoImage', () {
      const original = AppSettings();
      final copied = original.copyWith(videoDecoderNoImage: true);
      expect(copied.videoDecoderNoImage, isTrue);
      // 未指定时保留
      expect(copied.copyWith().videoDecoderNoImage, isTrue);
    });

    test('videoDecoderLowLatency 旧数据缺字段 → 默认 false（保持 low_latency=0）', () {
      expect(AppSettings.fromJson(const {}).videoDecoderLowLatency, isFalse);
    });

    test('videoDecoderLowLatency toJson/fromJson 往返（1.1.192 实验开关）', () {
      final json =
          const AppSettings().copyWith(videoDecoderLowLatency: true).toJson();
      expect(json['videoDecoderLowLatency'], isTrue);
      expect(AppSettings.fromJson(json).videoDecoderLowLatency, isTrue);
      // 默认 false 也落盘
      expect(const AppSettings().toJson()['videoDecoderLowLatency'], isFalse);
    });

    test('copyWith 透传 videoDecoderLowLatency', () {
      const original = AppSettings();
      final copied = original.copyWith(videoDecoderLowLatency: true);
      expect(copied.videoDecoderLowLatency, isTrue);
      // 未指定时保留
      expect(copied.copyWith().videoDecoderLowLatency, isTrue);
    });

    test('renderDepth8 旧数据缺字段 → 默认 false（保持 EGL_SDR_DEPTH=10）', () {
      expect(AppSettings.fromJson(const {}).renderDepth8, isFalse);
    });

    test('renderDepth8 toJson/fromJson 往返（1.1.193 实验开关）', () {
      final json = const AppSettings().copyWith(renderDepth8: true).toJson();
      expect(json['renderDepth8'], isTrue);
      expect(AppSettings.fromJson(json).renderDepth8, isTrue);
      // 默认 false 也落盘
      expect(const AppSettings().toJson()['renderDepth8'], isFalse);
    });

    test('copyWith 透传 renderDepth8', () {
      const original = AppSettings();
      final copied = original.copyWith(renderDepth8: true);
      expect(copied.renderDepth8, isTrue);
      // 未指定时保留
      expect(copied.copyWith().renderDepth8, isTrue);
    });

    // ── 1.1.198 单开关：hdrGlWorkaround（fvp#379 HDR GL 渲染方案）──

    test('hdrGlWorkaround 默认 false（1.1.199 起 A/B 验证中）', () {
      expect(const AppSettings().hdrGlWorkaround, isFalse);
      expect(AppSettings.fromJson(const {}).hdrGlWorkaround, isFalse);
    });

    test('hdrGlWorkaround toJson/fromJson 往返', () {
      final json = const AppSettings().copyWith(hdrGlWorkaround: true).toJson();
      expect(json['hdrGlWorkaround'], isTrue);
      expect(AppSettings.fromJson(json).hdrGlWorkaround, isTrue);
      expect(const AppSettings().toJson()['hdrGlWorkaround'], isFalse);
    });

    test('copyWith 透传 hdrGlWorkaround', () {
      final copied = const AppSettings().copyWith(hdrGlWorkaround: true);
      expect(copied.hdrGlWorkaround, isTrue);
      // 未指定时保留
      expect(copied.copyWith().hdrGlWorkaround, isTrue);
    });

    test(
        '旧 JSON 含 forceSdrOutput/renderClampHdrOnly 键 → 忽略，'
        'hdrGlWorkaround 取默认 false', () {
      final old = AppSettings.fromJson(const {
        'forceSdrOutput': false,
        'renderClampHdrOnly': true,
      });
      expect(old.hdrGlWorkaround, isFalse);
    });

    test('copyWith 保留未指定字段', () {
      const original = AppSettings(decodeMode: 'hw', stereoDownmix: true);
      final copied = original.copyWith(showSyncDebug: true);
      expect(copied.decodeMode, equals('hw'));
      expect(copied.stereoDownmix, isTrue);
      expect(copied.showSyncDebug, isTrue);
    });

    test('copyWith 修改字段', () {
      const original = AppSettings();
      final copied = original.copyWith(decodeMode: 'sw', stereoDownmix: true);
      expect(copied.decodeMode, equals('sw'));
      expect(copied.stereoDownmix, isTrue);
    });

    test('toJson 包含所有字段', () {
      const settings = AppSettings(
        decodeMode: 'hw',
        showSyncDebug: true,
        stereoDownmix: true,
        deepDiagnostics: true,
      );
      final json = settings.toJson();
      expect(json['decodeMode'], equals('hw'));
      expect(json['showSyncDebug'], isTrue);
      expect(json['stereoDownmix'], isTrue);
      expect(json['deepDiagnostics'], isTrue);
    });

    test('fromJson 解析所有字段', () {
      final json = {
        'decodeMode': 'hw',
        'showSyncDebug': true,
        'stereoDownmix': true,
        'deepDiagnostics': true,
      };
      final settings = AppSettings.fromJson(json);
      expect(settings.decodeMode, equals('hw'));
      expect(settings.showSyncDebug, isTrue);
      expect(settings.stereoDownmix, isTrue);
      expect(settings.deepDiagnostics, isTrue);
    });

    test('MDK 缓冲/段缓存默认值（v1.2.64）', () {
      const s = AppSettings();
      expect(s.mdkBufferMinMs, 3000);
      expect(s.mdkBufferMaxMs, 10000);
      expect(s.mdkDemuxCacheRanges, 8);
      final parsed = AppSettings.fromJson(const {});
      expect(parsed.mdkBufferMinMs, 3000);
      expect(parsed.mdkBufferMaxMs, 10000);
      expect(parsed.mdkDemuxCacheRanges, 8);
    });

    test('MDK 缓冲/段缓存 toJson/fromJson 往返', () {
      final json = const AppSettings()
          .copyWith(
            mdkBufferMinMs: 3000,
            mdkBufferMaxMs: 16000,
            mdkDemuxCacheRanges: 32,
          )
          .toJson();
      final s = AppSettings.fromJson(json);
      expect(s.mdkBufferMinMs, 3000);
      expect(s.mdkBufferMaxMs, 16000);
      expect(s.mdkDemuxCacheRanges, 32);
    });

    test('MDK 缓冲/段缓存越界夹紧', () {
      final s = AppSettings.fromJson(const {
        'mdkBufferMinMs': 999999,
        'mdkBufferMaxMs': 999999,
        'mdkDemuxCacheRanges': 9999,
      });
      expect(s.mdkBufferMinMs, AppSettings.mdkBufferMinMsUpper);
      expect(s.mdkBufferMaxMs, AppSettings.mdkBufferMaxMsUpper);
      expect(s.mdkDemuxCacheRanges, 32);
    });

    test('max<min 在 fromJson 归一为 min；max==0（无限）保留', () {
      expect(
        AppSettings.fromJson(
                const {'mdkBufferMinMs': 3000, 'mdkBufferMaxMs': 1000})
            .mdkBufferMaxMs,
        3000,
      );
      expect(
        AppSettings.fromJson(
            const {'mdkBufferMinMs': 3000, 'mdkBufferMaxMs': 0}).mdkBufferMaxMs,
        0,
      );
    });

    test('更新检查默认值（v1.2.30）', () {
      const s = AppSettings();
      expect(s.lastUpdateCheckAt, 0);
      expect(s.skipUpdateVersion, '');
      expect(s.updatePromptEnabled, isTrue);
      final parsed = AppSettings.fromJson(const {});
      expect(parsed.lastUpdateCheckAt, 0);
      expect(parsed.skipUpdateVersion, '');
      expect(parsed.updatePromptEnabled, isTrue);
    });

    test('更新检查 toJson/fromJson 往返', () {
      final json = const AppSettings()
          .copyWith(
            lastUpdateCheckAt: 1700000000000,
            skipUpdateVersion: '1.2.31',
            updatePromptEnabled: false,
          )
          .toJson();
      final s = AppSettings.fromJson(json);
      expect(s.lastUpdateCheckAt, 1700000000000);
      expect(s.skipUpdateVersion, '1.2.31');
      expect(s.updatePromptEnabled, isFalse);
    });

    test('lastUpdateCheckAt 负数/超界夹紧到合法范围', () {
      expect(
        AppSettings.fromJson(const {'lastUpdateCheckAt': -5}).lastUpdateCheckAt,
        0,
      );
      expect(
        AppSettings.fromJson(const {'lastUpdateCheckAt': 9223372036854775807})
            .lastUpdateCheckAt,
        1 << 62,
      );
    });

    test('deepDiagnostics 缺省为关闭', () {
      expect(const AppSettings().deepDiagnostics, isFalse);
      expect(AppSettings.fromJson(const {}).deepDiagnostics, isFalse);
    });

    test('copyWith 透传 deepDiagnostics', () {
      const settings = AppSettings();
      expect(settings.copyWith(deepDiagnostics: true).deepDiagnostics, isTrue);
      // 未指定时保持原值
      expect(settings.copyWith(showSyncDebug: true).deepDiagnostics, isFalse);
      expect(
        settings
            .copyWith(deepDiagnostics: true)
            .copyWith(showSyncDebug: true)
            .deepDiagnostics,
        isTrue,
      );
    });

    test('fromJson 默认值', () {
      final json = <String, dynamic>{};
      final settings = AppSettings.fromJson(json);
      // 694：默认解码模式改为「硬解+」（Direct Surface）。
      expect(settings.decodeMode, equals('hwplus'));
      expect(settings.decodeModeUserSet, isFalse);
      expect(settings.showSyncDebug, isFalse);
      expect(settings.stereoDownmix, isFalse);
      expect(settings.audioRenderer, equals('auto'));
    });

    test('decodeModeUserSet：旧值推断与显式值优先', () {
      // 640：默认值改为 'hw'。'hw'（当前默认）与 'auto'（历史默认）都
      // 不算「用户手动设置」——后者是旧数据的默认值，不代表用户选过智能。
      expect(AppSettings.fromJson(const {}).decodeModeUserSet, isFalse);
      expect(
        AppSettings.fromJson(const {'decodeMode': 'hw'}).decodeModeUserSet,
        isTrue,
        reason: 'hw 偏离新默认 hwplus，视为用户手动设置',
      );
      expect(
        AppSettings.fromJson(const {'decodeMode': 'auto'}).decodeModeUserSet,
        isFalse,
        reason: 'auto 迁移到默认 hwplus，不算用户手动设置',
      );
      expect(
        AppSettings.fromJson(const {'decodeMode': 'sw'}).decodeModeUserSet,
        isTrue,
        reason: '软解明确偏离默认，视为用户已设置',
      );
      expect(
        AppSettings.fromJson(const {
          'decodeMode': 'sw',
          'decodeModeUserSet': false,
        }).decodeModeUserSet,
        isFalse,
        reason: '显式 false 优先',
      );
      const settings = AppSettings(decodeModeUserSet: true);
      expect(settings.toJson()['decodeModeUserSet'], isTrue);
      expect(
        AppSettings.fromJson(settings.toJson()).decodeModeUserSet,
        isTrue,
      );
    });

    test('旧版落盘默认 AudioTrack 迁移为 auto（用户未手动设置过）', () {
      final settings = AppSettings.fromJson({'audioRenderer': 'AudioTrack'});
      expect(settings.audioRenderer, equals('auto'));
      expect(settings.audioRendererUserSet, isFalse);
    });

    test('用户主动选择的 AudioTrack 保留（已标记手动设置过）', () {
      final settings = AppSettings.fromJson({
        'audioRenderer': 'AudioTrack',
        'audioRendererUserSet': true,
      });
      expect(settings.audioRenderer, equals('AudioTrack'));
      expect(settings.audioRendererUserSet, isTrue);
    });

    test('用户主动选择的其他后端保留（AAudio 不受迁移影响）', () {
      final settings = AppSettings.fromJson({'audioRenderer': 'AAudio'});
      expect(settings.audioRenderer, equals('AAudio'));
    });

    test('toJson/fromJson 往返保留手动设置标记', () {
      final json = const AppSettings()
          .copyWith(audioRenderer: 'OpenSL', audioRendererUserSet: true)
          .toJson();
      final settings = AppSettings.fromJson(json);
      expect(settings.audioRenderer, equals('OpenSL'));
      expect(settings.audioRendererUserSet, isTrue);
    });

    test('fromJson 兼容旧版 bool hardwareDecoding', () {
      final json = {'hardwareDecoding': true};
      final settings = AppSettings.fromJson(json);
      // 640：默认改为硬解，旧版 true 与默认同向。
      expect(settings.decodeMode, equals('hw'));
    });

    test('fromJson 兼容旧版 false hardwareDecoding', () {
      final json = {'hardwareDecoding': false};
      final settings = AppSettings.fromJson(json);
      expect(settings.decodeMode, equals('sw'));
    });

    test('fromJson 兼容旧版 hw+ 迁移到 hwplus', () {
      final json = {'decodeMode': 'hw+'};
      final settings = AppSettings.fromJson(json);
      expect(settings.decodeMode, equals('hwplus'));
    });

    test('toJson/fromJson 往返保持一致', () {
      const original = AppSettings(
        decodeMode: 'hw',
        showSyncDebug: true,
        stereoDownmix: true,
      );
      final json = original.toJson();
      final restored = AppSettings.fromJson(json);
      expect(restored.decodeMode, equals(original.decodeMode));
      expect(restored.showSyncDebug, equals(original.showSyncDebug));
      expect(restored.stereoDownmix, equals(original.stereoDownmix));
    });

    test('hardwareDecoding getter', () {
      const autoSettings = AppSettings(decodeMode: 'auto');
      expect(autoSettings.hardwareDecoding, isTrue);

      const hwSettings = AppSettings(decodeMode: 'hw');
      expect(hwSettings.hardwareDecoding, isTrue);

      const swSettings = AppSettings(decodeMode: 'sw');
      expect(swSettings.hardwareDecoding, isFalse);
    });

    test('glassUi 缺省为开启', () {
      expect(const AppSettings().glassUi, isTrue);
      expect(AppSettings.fromJson(const {}).glassUi, isTrue);
    });

    test('copyWith 透传 glassUi', () {
      const settings = AppSettings();
      expect(settings.copyWith(glassUi: false).glassUi, isFalse);
      expect(settings.copyWith(decodeMode: 'hw').glassUi, isTrue);
    });

    test('toJson/fromJson 往返保持 glassUi', () {
      const original = AppSettings(glassUi: false);
      final restored = AppSettings.fromJson(original.toJson());
      expect(restored.glassUi, isFalse);

      const enabled = AppSettings();
      expect(AppSettings.fromJson(enabled.toJson()).glassUi, isTrue);
    });

    test('tvMode 缺省为关闭', () {
      expect(const AppSettings().tvMode, isFalse);
      expect(AppSettings.fromJson(const {}).tvMode, isFalse);
    });

    test('copyWith 透传 tvMode', () {
      const settings = AppSettings();
      expect(settings.copyWith(tvMode: true).tvMode, isTrue);
      expect(settings.copyWith(decodeMode: 'hw').tvMode, isFalse);
    });

    test('toJson/fromJson 往返保持 tvMode', () {
      const original = AppSettings(tvMode: true);
      final restored = AppSettings.fromJson(original.toJson());
      expect(restored.tvMode, isTrue);

      const disabled = AppSettings();
      expect(AppSettings.fromJson(disabled.toJson()).tvMode, isFalse);
    });

    test('themeColor 缺省为 null（跟随默认底色）', () {
      expect(const AppSettings().themeColor, isNull);
      expect(AppSettings.fromJson(const {}).themeColor, isNull);
    });

    test('copyWith 设置与显式清空 themeColor', () {
      const settings = AppSettings();
      final set = settings.copyWith(themeColor: 0xFF6366F1);
      expect(set.themeColor, equals(0xFF6366F1));

      // 其他字段更新不清掉 themeColor
      final kept = set.copyWith(decodeMode: 'hw');
      expect(kept.themeColor, equals(0xFF6366F1));

      // 显式清空为 null（依赖 unsetValue 哨兵区分「未传」）
      final cleared = kept.copyWith(themeColor: null);
      expect(cleared.themeColor, isNull);

      // 未传 themeColor 的 copyWith 不改变原值
      expect(set.copyWith(decodeMode: 'sw').themeColor, equals(0xFF6366F1));
    });

    test('toJson/fromJson 往返保持 themeColor', () {
      const withColor = AppSettings(themeColor: 0xFF22D3EE);
      expect(withColor.toJson()['themeColor'], equals(0xFF22D3EE));
      expect(
        AppSettings.fromJson(withColor.toJson()).themeColor,
        equals(0xFF22D3EE),
      );

      const withoutColor = AppSettings();
      expect(withoutColor.toJson().containsKey('themeColor'), isFalse);
      expect(AppSettings.fromJson(withoutColor.toJson()).themeColor, isNull);
    });
  });

  group('玻璃可调参数（v1.1.84）', () {
    test('默认全 null（渲染走 glassParamSpecs 应用默认，v1.1.85）', () {
      const s = AppSettings();
      expect(s.glassBlur, isNull);
      expect(s.glassThickness, isNull);
      expect(s.glassEdgeZone, isNull);
      expect(s.glassSaturation, isNull);
      expect(s.glassChromatic, isNull);
      expect(s.glassLightIntensity, isNull);
      expect(s.glassRefractiveIndex, isNull);
    });

    test('json roundtrip：写入读回', () {
      const s = AppSettings(
        glassBlur: 8.5,
        glassThickness: 30,
        glassEdgeZone: 22,
        glassSaturation: 2.0,
        glassChromatic: 0.05,
        glassLightIntensity: 0.8,
        glassRefractiveIndex: 1.4,
      );
      final back = AppSettings.fromJson(s.toJson());
      expect(back.glassBlur, 8.5);
      expect(back.glassThickness, 30);
      expect(back.glassEdgeZone, 22);
      expect(back.glassSaturation, 2.0);
      expect(back.glassChromatic, 0.05);
      expect(back.glassLightIntensity, 0.8);
      expect(back.glassRefractiveIndex, 1.4);
    });

    test('缺字段 → null；存盘 int → double 归一', () {
      expect(AppSettings.fromJson(const {}).glassBlur, isNull);
      expect(AppSettings.fromJson(const {}).glassEdgeZone, isNull);
      final fromInt = AppSettings.fromJson(const {'glassBlur': 10});
      expect(fromInt.glassBlur, 10.0);
      expect(fromInt.glassBlur, isA<double>());
      final edgeFromInt = AppSettings.fromJson(const {'glassEdgeZone': 22});
      expect(edgeFromInt.glassEdgeZone, 22.0);
      expect(edgeFromInt.glassEdgeZone, isA<double>());
    });

    test('toJson 仅输出非 null 字段（默认态不落盘）', () {
      expect(const AppSettings().toJson().containsKey('glassBlur'), isFalse);
      expect(
          const AppSettings().toJson().containsKey('glassThickness'), isFalse);
      expect(const AppSettings(glassBlur: 7).toJson()['glassBlur'], 7);
    });

    test('copyWith：未传保留，显式 null 清空（unsetValue 语义）', () {
      const s = AppSettings(glassBlur: 5, tvMode: true);
      expect(s.copyWith().glassBlur, 5, reason: '未传保留');
      expect(s.copyWith(decodeMode: 'hw').glassBlur, 5, reason: '无关字段');
      expect(s.copyWith(glassBlur: null).glassBlur, isNull,
          reason: '显式 null 恢复包默认');
    });
  });

  group('videoOutput（视频输出通道）', () {
    test('默认 surfaceView（694 用户拍板）', () {
      expect(const AppSettings().videoOutput, 'surfaceView');
      expect(AppSettings.fromJson(const {}).videoOutput, 'surfaceView');
    });

    test('copyWith 透传 videoOutput', () {
      const settings = AppSettings();
      expect(
        settings.copyWith(videoOutput: 'surfaceView').videoOutput,
        'surfaceView',
      );
      // 未指定时保持原值
      expect(
        settings
            .copyWith(videoOutput: 'surfaceView')
            .copyWith(decodeMode: 'hw')
            .videoOutput,
        'surfaceView',
      );
      expect(settings.copyWith(decodeMode: 'hw').videoOutput, 'surfaceView');
    });

    test('toJson/fromJson 往返保持 videoOutput', () {
      const original = AppSettings(videoOutput: 'tunnel');
      expect(
        AppSettings.fromJson(original.toJson()).videoOutput,
        'tunnel',
      );
    });

    test('fromJson 非法值回退 surfaceView（不落三档之外的值）', () {
      expect(
        AppSettings.fromJson({'videoOutput': 'hdmi'}).videoOutput,
        'surfaceView',
      );
      expect(
        AppSettings.fromJson({'videoOutput': 42}).videoOutput,
        'surfaceView',
      );
    });

    test('surfaceViewDirect 档：白名单放行 + 往返 + getter', () {
      expect(
        AppSettings.fromJson({'videoOutput': 'surfaceViewDirect'}).videoOutput,
        'surfaceViewDirect',
      );
      const original = AppSettings(videoOutput: 'surfaceViewDirect');
      expect(
        AppSettings.fromJson(original.toJson()).videoOutput,
        'surfaceViewDirect',
      );

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      expect(original.usesSurfaceView, isTrue);
      expect(original.surfaceViewDirect, isTrue);
      // surfaceView 也算 SurfaceView 系列，但非直写
      const sv = AppSettings(videoOutput: 'surfaceView');
      expect(sv.usesSurfaceView, isTrue);
      expect(sv.surfaceViewDirect, isFalse);
      // 非 SurfaceView 系列
      expect(
          const AppSettings(videoOutput: 'texture').usesSurfaceView, isFalse);
      expect(const AppSettings(videoOutput: 'tunnel').usesSurfaceView, isFalse);

      expect(AppSettings.isSurfaceViewMode('surfaceView'), isTrue);
      expect(AppSettings.isSurfaceViewMode('surfaceViewDirect'), isTrue);
      expect(AppSettings.isSurfaceViewMode('tunnel'), isFalse);
      expect(AppSettings.isSurfaceViewMode('texture'), isFalse);
    });

    test('surfaceViewDirect 非 Android 归一 texture（不可用）', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const s = AppSettings(videoOutput: 'surfaceViewDirect');
      expect(s.usesSurfaceView, isFalse);
      expect(s.surfaceViewDirect, isFalse);
    });

    test('routeVideoOutput：HDR 时直写档降级为同载体 GL（mdk#361）', () {
      // HDR + 直写 → 同载体 GL
      expect(AppSettings.routeVideoOutput('surfaceViewDirect', isHdr: true),
          'surfaceView');
      expect(AppSettings.routeVideoOutput('tunnel', isHdr: true), 'texture');
      // HDR + 本就 GL → 不变
      expect(AppSettings.routeVideoOutput('surfaceView', isHdr: true),
          'surfaceView');
      expect(AppSettings.routeVideoOutput('texture', isHdr: true), 'texture');
      // SDR → 原样（直写保留）
      expect(AppSettings.routeVideoOutput('surfaceViewDirect', isHdr: false),
          'surfaceViewDirect');
      expect(AppSettings.routeVideoOutput('tunnel', isHdr: false), 'tunnel');
    });

    test('routeVideoOutput：enabled=false 时不降级（1.1.198 A/B 基线）', () {
      expect(
          AppSettings.routeVideoOutput('surfaceViewDirect',
              isHdr: true, enabled: false),
          'surfaceViewDirect');
      expect(
          AppSettings.routeVideoOutput('tunnel', isHdr: true, enabled: false),
          'tunnel');
      // enabled 默认 true（旧行为不变）
      expect(AppSettings.routeVideoOutput('surfaceViewDirect', isHdr: true),
          'surfaceView');
    });

    test('is10BitPixelFormat：识别 10/16-bit 像素格式（非 HDR 判定）', () {
      expect(AppSettings.is10BitPixelFormat('p010le'), isTrue);
      expect(AppSettings.is10BitPixelFormat('p210le'), isTrue);
      expect(AppSettings.is10BitPixelFormat('p410le'), isTrue);
      expect(AppSettings.is10BitPixelFormat('yuv420p10le'), isTrue);
      expect(AppSettings.is10BitPixelFormat('yuv420p10be'), isTrue);
      expect(AppSettings.is10BitPixelFormat('yuv420p16le'), isTrue);
      expect(AppSettings.is10BitPixelFormat('P010LE'), isTrue);
      expect(AppSettings.is10BitPixelFormat('nv12'), isFalse);
      expect(AppSettings.is10BitPixelFormat(null), isFalse);
      expect(AppSettings.is10BitPixelFormat('yuv420p'), isFalse);
    });

    test('tenBitAwareVideoOutput：GL 10-bit 纹理不可用 → 强制直写', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      // 10-bit 内容 + GL 纹理不可用 → 直写
      expect(
        AppSettings.tenBitAwareVideoOutput('surfaceView',
            tenBit: true, gl10BitOk: false),
        'surfaceViewDirect',
      );
      expect(
        AppSettings.tenBitAwareVideoOutput('tunnel',
            tenBit: true, gl10BitOk: false),
        'surfaceViewDirect',
      );
      // GL 可用 / 非 10-bit / 用户手动档 → 原样
      expect(
        AppSettings.tenBitAwareVideoOutput('surfaceView',
            tenBit: true, gl10BitOk: true),
        'surfaceView',
      );
      expect(
        AppSettings.tenBitAwareVideoOutput('surfaceView',
            tenBit: false, gl10BitOk: false),
        'surfaceView',
      );
      expect(
        AppSettings.tenBitAwareVideoOutput('tunnel',
            tenBit: true, gl10BitOk: false, userSet: true),
        'tunnel',
      );
      // 非 Android 不介入
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(
        AppSettings.tenBitAwareVideoOutput('surfaceView',
            tenBit: true, gl10BitOk: false),
        'surfaceView',
      );
    });

    test('Android 放行用户档位，其余平台固定 texture', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      expect(AppSettings.effectiveVideoOutput('surfaceView'), 'surfaceView');
      expect(AppSettings.effectiveVideoOutput('tunnel'), 'tunnel');

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(AppSettings.effectiveVideoOutput('surfaceView'), 'texture');
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(AppSettings.effectiveVideoOutput('tunnel'), 'texture');
    });

    test('eglAwareVideoOutput：EGL 故障强制直写 SurfaceView，无故障按档位', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      // 故障持久：任意档位归一 SurfaceView（含已是 surfaceView 的幂等）
      expect(
        AppSettings.eglAwareVideoOutput('texture', eglFault: true),
        'surfaceView',
      );
      expect(
        AppSettings.eglAwareVideoOutput('tunnel', eglFault: true),
        'surfaceView',
      );
      expect(
        AppSettings.eglAwareVideoOutput('surfaceView', eglFault: true),
        'surfaceView',
      );

      // 无故障：行为与 effectiveVideoOutput 一致
      expect(
        AppSettings.eglAwareVideoOutput('texture', eglFault: false),
        'texture',
      );
      expect(
        AppSettings.eglAwareVideoOutput('tunnel', eglFault: false),
        'tunnel',
      );

      // 非 Android：即使故障也归一 texture（无 SurfaceView 通道）
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(
        AppSettings.eglAwareVideoOutput('texture', eglFault: true),
        'texture',
      );
    });

    test('eglAwareVideoOutput userSet：手动改过输出则尊重，未手动仍归一', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      // 故障 + 未手动 → 保守归一 SurfaceView（与旧行为一致）
      expect(
        AppSettings.eglAwareVideoOutput('texture', eglFault: true),
        'surfaceView',
      );
      expect(
        AppSettings.eglAwareVideoOutput('tunnel',
            eglFault: true, userSet: false),
        'surfaceView',
      );

      // 故障 + 已手动 → 尊重手动选择（texture 档对照实验逃生口）
      expect(
        AppSettings.eglAwareVideoOutput('texture',
            eglFault: true, userSet: true),
        'texture',
      );
      expect(
        AppSettings.eglAwareVideoOutput('tunnel',
            eglFault: true, userSet: true),
        'tunnel',
      );
      expect(
        AppSettings.eglAwareVideoOutput(
          'surfaceView',
          eglFault: true,
          userSet: true,
        ),
        'surfaceView',
      );

      // 无故障：userSet 不改变行为
      expect(
        AppSettings.eglAwareVideoOutput('texture',
            eglFault: false, userSet: true),
        'texture',
      );

      // 非 Android：手动选择也归一 texture（无 SurfaceView 通道）
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(
        AppSettings.eglAwareVideoOutput('texture',
            eglFault: true, userSet: true),
        'texture',
      );
    });

    test('eglFaultWriteBack：手动改过不写回，未手动才自动切档', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      // 手动改过 → 一律不写回（尊重手动选择，逃生口）
      expect(
        AppSettings.eglFaultWriteBack('texture', userSet: true),
        isNull,
      );
      expect(
        AppSettings.eglFaultWriteBack('tunnel', userSet: true),
        isNull,
      );
      expect(
        AppSettings.eglFaultWriteBack('surfaceView', userSet: true),
        isNull,
      );

      // 未手动 → 非 SurfaceView 写回 surfaceView（老自愈行为）
      expect(
        AppSettings.eglFaultWriteBack('texture', userSet: false),
        'surfaceView',
      );
      expect(
        AppSettings.eglFaultWriteBack('tunnel', userSet: false),
        'surfaceView',
      );

      // 未手动 → 已在 surfaceView 幂等不写回
      expect(
        AppSettings.eglFaultWriteBack('surfaceView', userSet: false),
        isNull,
      );

      // 非 Android：无 SurfaceView 通道，一律不写回
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(
        AppSettings.eglFaultWriteBack('texture', userSet: false),
        isNull,
      );
    });

    test('videoOutputUserSet 往返与旧数据默认值', () {
      // toJson/fromJson 往返保留手动标记
      final json = const AppSettings()
          .copyWith(videoOutput: 'texture', videoOutputUserSet: true)
          .toJson();
      final settings = AppSettings.fromJson(json);
      expect(settings.videoOutput, 'texture');
      expect(settings.videoOutputUserSet, isTrue);

      // 旧数据无此字段 → 默认 false（未手动设置）
      expect(
        AppSettings.fromJson({'videoOutput': 'surfaceView'}).videoOutputUserSet,
        isFalse,
      );
      expect(const AppSettings().videoOutputUserSet, isFalse);
    });

    test('usesSurfaceView / textureTunnel 跟随生效值', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      const surface = AppSettings(videoOutput: 'surfaceView');
      expect(surface.usesSurfaceView, isTrue);
      expect(surface.textureTunnel, isFalse);

      const tunnel = AppSettings(videoOutput: 'tunnel');
      expect(tunnel.usesSurfaceView, isFalse);
      expect(tunnel.textureTunnel, isTrue);

      // 694：默认 surfaceView。
      const defaults = AppSettings();
      expect(defaults.usesSurfaceView, isTrue);
      expect(defaults.textureTunnel, isFalse);
    });

    test('非 Android 平台存了 surfaceView 也不进 platform view 分支', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      const saved = AppSettings(videoOutput: 'surfaceView');
      expect(saved.usesSurfaceView, isFalse,
          reason: '非 Android 固定纹理通道，避免误走 SurfaceView 分支');
      expect(saved.textureTunnel, isFalse);
    });

    test('三档标签齐全', () {
      expect(AppSettings.videoOutputLabels.keys,
          containsAll(['texture', 'tunnel', 'surfaceView']));
      expect(AppSettings.videoOutputLabels['texture'], '纹理');
      expect(AppSettings.videoOutputLabels['surfaceView'], 'SurfaceView');
    });
  });

  group('renderCompatMode（渲染兼容模式）', () {
    test('默认关闭', () {
      expect(const AppSettings().renderCompatMode, isFalse);
      expect(AppSettings.fromJson(const {}).renderCompatMode, isFalse);
    });

    test('copyWith 透传 renderCompatMode', () {
      const settings = AppSettings();
      expect(
        settings.copyWith(renderCompatMode: true).renderCompatMode,
        isTrue,
      );
      expect(
        settings
            .copyWith(renderCompatMode: true)
            .copyWith(decodeMode: 'hw')
            .renderCompatMode,
        isTrue,
      );
      expect(settings.copyWith(decodeMode: 'hw').renderCompatMode, isFalse);
    });

    test('toJson/fromJson 往返保持 renderCompatMode', () {
      const original = AppSettings(renderCompatMode: true);
      expect(
        AppSettings.fromJson(original.toJson()).renderCompatMode,
        isTrue,
      );
    });

    test('effectiveRenderCompatMode：Android 放行、其余平台固定关闭', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      expect(AppSettings.effectiveRenderCompatMode(true), isTrue);

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(AppSettings.effectiveRenderCompatMode(true), isFalse);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(AppSettings.effectiveRenderCompatMode(true), isFalse);
    });
  });

  group('categoryColumns（分类页每行海报数）', () {
    test('默认 null（自动跟随屏幕）', () {
      expect(const AppSettings().categoryColumns, isNull);
      expect(AppSettings.fromJson(const {}).categoryColumns, isNull);
    });

    test('copyWith：未传保留、显式 null 清回自动、数字覆盖', () {
      const withValue = AppSettings(categoryColumns: 8);

      expect(withValue.copyWith().categoryColumns, 8, reason: '未传应保留原值');
      expect(withValue.copyWith(categoryColumns: 10).categoryColumns, 10);
      expect(
        withValue.copyWith(categoryColumns: null).categoryColumns,
        isNull,
        reason: '显式 null 应回到自动（unsetValue 语义）',
      );
      expect(
        withValue.copyWith(decodeMode: 'hw').categoryColumns,
        8,
        reason: '无关字段更新不得丢值',
      );
    });

    test('toJson/fromJson 往返；null 不落键；double 归一为 int', () {
      expect(
        const AppSettings().toJson().containsKey('categoryColumns'),
        isFalse,
        reason: 'null（自动）不写盘',
      );

      final restored =
          AppSettings.fromJson(const AppSettings(categoryColumns: 6).toJson());
      expect(restored.categoryColumns, 6);

      expect(
        AppSettings.fromJson(const {'categoryColumns': 10}).categoryColumns,
        10,
      );
      expect(
        AppSettings.fromJson(const {'categoryColumns': 10.0}).categoryColumns,
        10,
        reason: '外部写成 double 也应归一',
      );
    });

    test('弹幕字段默认值（默认开 / 滚动上限 30 / 上限 500 / 速度 0.7 / 大小 0.5）', () {
      const s = AppSettings();
      expect(s.danmakuDefaultOn, isTrue);
      expect(s.danmakuApiUrl, '');
      expect(s.danmakuScrollRows, 30);
      expect(s.danmakuTopRows, 4);
      expect(s.danmakuBottomRows, 4);
      expect(s.danmakuBlockTop, isFalse);
      expect(s.danmakuBlockBottom, isFalse);
      expect(s.danmakuBlockWords, '');
      expect(s.danmakuSpeed, 0.7);
      expect(s.danmakuFontSize, 0.5);
      expect(s.danmakuOpacity, 0.8);
    });

    test('弹幕速度迁移：旧默认 1.0 → 0.7，其余值保留', () {
      // 强制迁移（用户确认）：无「是否手动设过」记录，存值恰为旧默认 1.0
      // 的一并迁到 0.7；其它用户所选值不动；缺字段走新默认 0.7。
      expect(
        AppSettings.fromJson(const {'danmakuSpeed': 1.0}).danmakuSpeed,
        0.7,
      );
      expect(
        AppSettings.fromJson(const {'danmakuSpeed': 1.5}).danmakuSpeed,
        1.5,
      );
      expect(
        AppSettings.fromJson(const {'danmakuSpeed': 0.7}).danmakuSpeed,
        0.7,
      );
      expect(AppSettings.fromJson(const {}).danmakuSpeed, 0.7);
    });

    test('旧数据缺弹幕字段回退默认', () {
      final s = AppSettings.fromJson(const {});
      expect(s.danmakuDefaultOn, isTrue);
      expect(s.danmakuApiUrl, '');
      expect(s.danmakuScrollRows, 30);
      expect(s.danmakuOpacity, 0.8);
    });

    test('弹幕字段 toJson/fromJson 往返', () {
      const custom = AppSettings(
        danmakuDefaultOn: false,
        danmakuApiUrl: 'http://10.0.0.2:9321/TOKEN',
        danmakuScrollRows: 6,
        danmakuTopRows: 2,
        danmakuBottomRows: 3,
        danmakuBlockTop: true,
        danmakuBlockBottom: true,
        danmakuBlockWords: '广告,刷屏',
        danmakuSpeed: 1.5,
        danmakuFontSize: 0.8,
        danmakuOpacity: 0.7,
      );
      final back = AppSettings.fromJson(custom.toJson());
      expect(back.danmakuDefaultOn, isFalse);
      expect(back.danmakuApiUrl, 'http://10.0.0.2:9321/TOKEN');
      expect(back.danmakuScrollRows, 6);
      expect(back.danmakuTopRows, 2);
      expect(back.danmakuBottomRows, 3);
      expect(back.danmakuBlockTop, isTrue);
      expect(back.danmakuBlockBottom, isTrue);
      expect(back.danmakuBlockWords, '广告,刷屏');
      expect(back.danmakuSpeed, 1.5);
      expect(back.danmakuFontSize, 0.8);
      expect(back.danmakuOpacity, 0.7);
    });

    test('copyWith 透传弹幕字段；未指定保留原值', () {
      const base = AppSettings(danmakuApiUrl: 'http://a.b', danmakuSpeed: 1.2);
      final changed = base.copyWith(danmakuScrollRows: 8);
      expect(changed.danmakuScrollRows, 8);
      expect(changed.danmakuApiUrl, 'http://a.b');
      expect(changed.danmakuSpeed, 1.2);
      // update() 传空串可清空地址（'' 非 null 不回退）
      expect(base.copyWith(danmakuApiUrl: '').danmakuApiUrl, '');
    });

    test('fromJson 数值按范围钳制（行数/速度/透明度/上限）', () {
      final s = AppSettings.fromJson(const {
        'danmakuScrollRows': 99,
        'danmakuTopRows': 0,
        'danmakuBottomRows': 3.0,
        'danmakuSpeed': 99.0,
        'danmakuFontSize': 0.1,
        'danmakuOpacity': 5,
      });
      expect(s.danmakuScrollRows, AppSettings.danmakuRowsMax);
      expect(s.danmakuTopRows, AppSettings.danmakuRowsMin);
      expect(s.danmakuBottomRows, 3, reason: 'double 归一为 int');
      expect(s.danmakuSpeed, AppSettings.danmakuSpeedMax);
      expect(s.danmakuFontSize, AppSettings.danmakuFontSizeMin);
      expect(s.danmakuOpacity, AppSettings.danmakuOpacityMax);
    });
  });

  group('旧引擎键忽略（v1.1.222 移除 defaultEngine/hdrAutoRoute）', () {
    test('defaultEngine/playerEngine/hdrAutoRoute 旧键被忽略不抛错', () {
      final s = AppSettings.fromJson({
        'defaultEngine': 'erika',
        'playerEngine': 'media_kit',
        'hdrAutoRoute': false,
      });
      // 字段已移除：仅验证 fromJson 不抛错且其余字段正常
      // 640：默认解码模式改为 'hw'。
      expect(s.decodeMode, 'hwplus');
      expect(s.toJson().containsKey('defaultEngine'), isFalse);
      expect(s.toJson().containsKey('hdrAutoRoute'), isFalse);
    });
  });

  group('danmakuOpacity 默认与迁移', () {
    test('默认 0.8', () {
      expect(const AppSettings().danmakuOpacity, 0.8);
      expect(AppSettings.fromJson({}).danmakuOpacity, 0.8);
    });

    test('旧默认 0.6 迁移到 0.8', () {
      expect(AppSettings.fromJson({'danmakuOpacity': 0.6}).danmakuOpacity, 0.8);
    });

    test('其余值保留并钳制', () {
      expect(AppSettings.fromJson({'danmakuOpacity': 0.5}).danmakuOpacity, 0.5);
      expect(AppSettings.fromJson({'danmakuOpacity': 2.0}).danmakuOpacity,
          AppSettings.danmakuOpacityMax);
    });
  });

  group('versionPreference（视频版本偏好）', () {
    test('默认顺序', () {
      expect(
        const AppSettings().versionPreferenceOrder,
        VersionPreference.defaults,
      );
      expect(AppSettings.fromJson(const {}).versionPreferenceOrder,
          VersionPreference.defaults);
    });

    test('toJson/fromJson 往返保留顺序', () {
      final settings = const AppSettings(
        versionPreference: 'dolbyVision,hdr,highBitrate',
      );
      final back = AppSettings.fromJson(settings.toJson());
      expect(back.versionPreferenceOrder.take(3).toList(), [
        VersionPreference.dolbyVision,
        VersionPreference.hdr,
        VersionPreference.highBitrate,
      ]);
    });

    test('copyWith 更新', () {
      final updated =
          const AppSettings().copyWith(versionPreference: 'sdr,lowBitrate');
      expect(updated.versionPreferenceOrder.first, VersionPreference.sdr);
    });
  });

  group('appIcon 图标集迁移', () {
    test('旧 neon 存档迁移为 mint', () {
      expect(AppSettings.fromJson(const {'appIcon': 'neon'}).appIcon, 'mint');
      expect(AppSettings.fromJson(const {'appIcon': 'mint'}).appIcon, 'mint');
      expect(AppSettings.fromJson(const {'appIcon': 'glass'}).appIcon, 'glass');
      expect(AppSettings.fromJson(const {'appIcon': null}).appIcon, isNull);
    });
  });

  group('autoSkipIntroOutroEnabled（自动跳过片头片尾开关）', () {
    test('默认关闭', () {
      expect(const AppSettings().autoSkipIntroOutroEnabled, isFalse);
      expect(
        AppSettings.fromJson(const {}).autoSkipIntroOutroEnabled,
        isFalse,
      );
    });

    test('toJson/fromJson 往返保留', () {
      const enabled = AppSettings(autoSkipIntroOutroEnabled: true);
      expect(
        AppSettings.fromJson(enabled.toJson()).autoSkipIntroOutroEnabled,
        isTrue,
      );
    });

    test('copyWith 更新', () {
      expect(
        const AppSettings()
            .copyWith(autoSkipIntroOutroEnabled: true)
            .autoSkipIntroOutroEnabled,
        isTrue,
      );
    });
  });

  group('TMDB 聚合模式设置', () {
    test('默认服务器模式、无凭据、US 区域', () {
      const settings = AppSettings();
      expect(settings.homeSourceMode, 'server');
      expect(settings.isTmdbHome, isFalse);
      expect(settings.hasTmdbCredentials, isFalse);
      expect(settings.tmdbWatchRegion, 'US');
      expect(settings.effectiveTmdbApiBase, 'https://api.tmdb.org/3');
      expect(
        settings.effectiveTmdbImageBase,
        'https://wsrv.nl/?url=https://image.tmdb.org/t/p',
      );
    });

    test('copyWith 与 toJson/fromJson 往返保留', () {
      final settings = const AppSettings().copyWith(
        homeSourceMode: 'tmdb',
        tmdbApiKey: '  eyJtoken  ',
        tmdbApiBase: ' https://tmdb.example.com/3/ ',
        tmdbImageBase: ' https://img.example.com/t/p/ ',
        tmdbWatchRegion: 'JP',
      );
      expect(settings.isTmdbHome, isTrue);
      expect(settings.hasTmdbCredentials, isTrue);
      expect(settings.effectiveTmdbApiBase, 'https://tmdb.example.com/3');
      expect(settings.effectiveTmdbImageBase, 'https://img.example.com/t/p');

      final round = AppSettings.fromJson(settings.toJson());
      expect(round.homeSourceMode, 'tmdb');
      expect(round.tmdbApiKey, '  eyJtoken  ');
      expect(round.tmdbWatchRegion, 'JP');
    });

    test('非法模式/区域回退默认值', () {
      final settings = AppSettings.fromJson(const {
        'homeSourceMode': 'bogus',
        'tmdbWatchRegion': 'XX',
      });
      expect(settings.homeSourceMode, 'server');
      expect(settings.tmdbWatchRegion, 'US');
    });

    test('代理根地址自动补齐 /3 与 /t/p，留空回退官方地址', () {
      final roots = const AppSettings().copyWith(
        tmdbApiBase: 'https://tmdb.example.com',
        tmdbImageBase: 'https://img.example.com',
      );
      expect(roots.effectiveTmdbApiBase, 'https://tmdb.example.com/3');
      expect(roots.effectiveTmdbImageBase, 'https://img.example.com/t/p');

      final blank = const AppSettings().copyWith(
        tmdbApiBase: '  ',
        tmdbImageBase: '',
      );
      expect(blank.effectiveTmdbApiBase, 'https://api.themoviedb.org/3');
      expect(blank.effectiveTmdbImageBase, 'https://image.tmdb.org/t/p');

      final legacy = AppSettings.fromJson(const {
        'tmdbApiBase': ' https://tmdb.example.com/3/ ',
        'tmdbImageBase': ' https://img.example.com/t/p/ ',
      });
      expect(legacy.effectiveTmdbApiBase, 'https://tmdb.example.com/3');
      expect(legacy.effectiveTmdbImageBase, 'https://img.example.com/t/p');
    });
  });

  group('多平台评分 key（698 OMDb，可选覆盖内置 key）', () {
    test('旧数据缺字段回退空串（空 = 用内置 key）', () {
      expect(AppSettings.fromJson(const {}).omdbApiKey, '');
      expect(const AppSettings().omdbApiKey, '');
    });

    test('toJson/fromJson 往返保留', () {
      const settings = AppSettings(omdbApiKey: 'omdb-k');
      final round = AppSettings.fromJson(settings.toJson());
      expect(round.omdbApiKey, 'omdb-k');
    });

    test('copyWith 更新与 null 保持', () {
      const base = AppSettings(omdbApiKey: 'a');
      expect(base.copyWith(omdbApiKey: 'x').omdbApiKey, 'x');
      // null = 不改（与 settings_provider.update 语义一致）。
      expect(base.copyWith().omdbApiKey, 'a');
    });
  });

  group('skipIntroOutroEnabled（跳过片头片尾开关）', () {
    test('默认关闭', () {
      expect(const AppSettings().skipIntroOutroEnabled, isFalse);
      expect(AppSettings.fromJson(const {}).skipIntroOutroEnabled, isFalse);
    });

    test('toJson/fromJson 往返保留', () {
      final enabled = const AppSettings(skipIntroOutroEnabled: true);
      expect(
        AppSettings.fromJson(enabled.toJson()).skipIntroOutroEnabled,
        isTrue,
      );
    });

    test('copyWith 更新', () {
      expect(
        const AppSettings()
            .copyWith(skipIntroOutroEnabled: true)
            .skipIntroOutroEnabled,
        isTrue,
      );
    });
  });
  group('Trakt 同步设置', () {
    test('默认自动同步开启、30 分钟且全部服务器参与', () {
      final s = AppSettings.fromJson(const {});
      expect(s.traktAutoSync, isTrue);
      expect(s.traktSyncIntervalMinutes, 30);
      expect(s.traktSyncInterval, const Duration(minutes: 30));
      expect(s.traktDisabledServerIdSet, isEmpty);
      expect(s.isTraktServerEnabled('server-a'), isTrue);
    });

    test('toJson/fromJson 往返保留开关、间隔与禁用服务器', () {
      const s = AppSettings(
        traktAutoSync: false,
        traktSyncIntervalMinutes: 40,
        traktDisabledServerIds: 'b, a',
      );
      final decoded = AppSettings.fromJson(s.toJson());
      expect(decoded.traktAutoSync, isFalse);
      expect(decoded.traktSyncIntervalMinutes, 40);
      expect(decoded.traktDisabledServerIdSet, {'a', 'b'});
      expect(decoded.isTraktServerEnabled('a'), isFalse);
      expect(decoded.isTraktServerEnabled('c'), isTrue);
    });

    test('间隔按 10 分钟归一并限制在 10-60', () {
      expect(AppSettings.normalizeTraktSyncInterval(null), 30);
      expect(AppSettings.normalizeTraktSyncInterval('x'), 30);
      expect(AppSettings.normalizeTraktSyncInterval(5), 10);
      expect(AppSettings.normalizeTraktSyncInterval(14), 10);
      expect(AppSettings.normalizeTraktSyncInterval(25), 30);
      expect(AppSettings.normalizeTraktSyncInterval(60), 60);
      expect(AppSettings.normalizeTraktSyncInterval(64), 60);
    });

    test('copyWith 更新', () {
      final s = const AppSettings().copyWith(
        traktAutoSync: false,
        traktSyncIntervalMinutes: 20,
        traktDisabledServerIds: 'x',
      );
      expect(s.traktAutoSync, isFalse);
      expect(s.traktSyncIntervalMinutes, 20);
      expect(s.isTraktServerEnabled('x'), isFalse);
    });
  });

  group('mpvVideoOutput（MPV 视频路径）', () {
    test('默认 Surface', () {
      expect(const AppSettings().mpvVideoOutput, 'surface');
      expect(const AppSettings().mpvVideoOutputUserSet, isFalse);
      expect(AppSettings.fromJson(const {}).mpvVideoOutput, 'surface');
    });

    test('toJson/fromJson 往返保留用户选择（迁移已完成的前提下）', () {
      // 655：`texture + userSet=true` 的组合会被 `mpvTextureMigration`
      // 视为「640 自动回退留下的锁死值」并一次性迁回 surface。因此这里
      // 必须显式带上 `mpvTextureAutoMigrated: true`（表示迁移已跑过），
      // 才能验证「往返保留用户选择」这个本意。
      //
      // 迁移本身的正确性见 test/models/mpv_texture_migration_655_test.dart。
      const s = AppSettings(
        mpvVideoOutput: 'texture',
        mpvVideoOutputUserSet: true,
        mpvTextureAutoMigrated: true,
      );
      final decoded = AppSettings.fromJson(s.toJson());
      expect(decoded.mpvVideoOutput, 'texture');
      expect(decoded.mpvVideoOutputUserSet, isTrue);
    });

    test('Windows 未手动设置默认 surface（646.1），手动设置尊重用户', () {
      // 646.1：Windows 默认从 texture 改为 surface——原生顶层窗口需要
      // vo=gpu-next + wid 才能 HDR 直出；texture 路径会崩（0x1551f）。
      expect(
        AppSettings.effectiveMpvVideoOutput(
          'texture',
          userSet: false,
          platform: TargetPlatform.windows,
        ),
        'surface',
      );
      expect(
        AppSettings.effectiveMpvVideoOutput(
          'surface',
          userSet: true,
          platform: TargetPlatform.windows,
        ),
        'surface',
      );
      expect(
        AppSettings.effectiveMpvVideoOutput(
          'surface',
          userSet: false,
          platform: TargetPlatform.android,
        ),
        'surface',
      );
    });
  });

  group('playerKernel（播放内核）', () {
    test('旧数据缺字段回退空串（平台默认）', () {
      expect(AppSettings.fromJson(const {}).playerKernel, '');
    });

    test('toJson/fromJson 往返保留合法内核', () {
      for (final kernel in const ['mdk', 'erika', 'mpv']) {
        final json = AppSettings(playerKernel: kernel).toJson();
        expect(json['playerKernel'], kernel);
        expect(AppSettings.fromJson(json).playerKernel, kernel);
      }
    });

    test('已移除引擎 media_kit 旧存档容错回落空串（平台默认）', () {
      // 694 引擎收敛：media_kit 引擎整体移除，'media_kit' 不再是合法值，
      // 旧存档回落 '' → resolveSelectedEngine 走平台默认（与移除前等价）。
      expect(
        AppSettings.fromJson(const {'playerKernel': 'media_kit'}).playerKernel,
        '',
      );
    });

    test('非法内核回退空串', () {
      expect(
        AppSettings.fromJson(const {'playerKernel': 'bogus'}).playerKernel,
        '',
      );
    });
  });

  group('appearanceMode（795 明暗三档：暗色/亮色/跟随系统）', () {
    test('存档读回：light/dark/system 不丢，未知值/缺省容错 dark', () {
      for (final mode in ['light', 'dark', 'system']) {
        final settings = AppSettings.fromJson({'appearanceMode': mode});
        expect(settings.appearanceMode, mode, reason: '$mode 读回不丢');
      }
      expect(AppSettings.fromJson({'appearanceMode': 'x'}).appearanceMode,
          'dark');
      expect(AppSettings.fromJson(const {}).appearanceMode, 'dark');
      expect(const AppSettings().appearanceMode, 'dark',
          reason: '795 默认暗色系（保持既有暗色观感）');
    });
  });

  group('navBarStyle（698 N15-E 导航栏样式）', () {
    test('存档读回：squircle/fluidGlass/glassCapsule 不丢（N36 回归）', () {
      for (final style in ['squircle', 'fluidGlass', 'glassCapsule']) {
        final settings = AppSettings.fromJson({'navBarStyle': style});
        expect(settings.navBarStyle, style, reason: '$style 读回不丢');
      }
      // 未知值/缺省容错回默认款。
      expect(AppSettings.fromJson({'navBarStyle': 'unknown'}).navBarStyle,
          'glassCapsule');
      expect(AppSettings.fromJson(const {}).navBarStyle, 'glassCapsule');
    });
    test('默认玻璃水滴款；JSON 往返与未知值容错', () {
      const d = AppSettings();
      expect(d.navBarStyle, 'glassCapsule');
      final round =
          AppSettings.fromJson(const {'navBarStyle': 'fluidGlass'});
      expect(round.navBarStyle, 'fluidGlass');
      expect(AppSettings.fromJson(const {'navBarStyle': 'x'}).navBarStyle,
          'glassCapsule', reason: '未知值回默认款');
    });

    test('copyWith 更新与 null 保持', () {
      const base = AppSettings(navBarStyle: 'fluidGlass');
      expect(base.copyWith().navBarStyle, 'fluidGlass');
      expect(base.copyWith(navBarStyle: 'glassCapsule').navBarStyle,
          'glassCapsule');
    });
  });
}

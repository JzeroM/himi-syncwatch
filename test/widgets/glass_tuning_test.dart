import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/glass/glass_tuning.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../helpers/test_fakes.dart';

void main() {
  group('GlassParamSpec（滑杆规格单一事实源）', () {
    test('6 个参数、key 唯一、默认值均在范围内（701 裁 edgeZone）', () {
      expect(glassParamSpecs, hasLength(6));
      final keys = glassParamSpecs.map((s) => s.key).toList();
      expect(keys.toSet(), hasLength(6));
      expect(
        keys,
        [
          'glassBlur',
          'glassThickness',
          'glassSaturation',
          'glassChromatic',
          'glassLightIntensity',
          'glassRefractiveIndex',
        ],
        reason: '701：glassEdgeZone 滑杆裁剪（1.25.2 原厂无此字段）',
      );
      for (final spec in glassParamSpecs) {
        expect(spec.defaultValue, inInclusiveRange(spec.min, spec.max),
            reason: '${spec.key} 默认值越界');
        expect(spec.divisions, greaterThan(0));
      }
      expect(
        glassParamSpecs.firstWhere((s) => s.key == 'glassChromatic').decimals,
        3,
        reason: '色散数值极小，需 3 位小数回显',
      );
    });

    test('read：有值读值，null 回默认', () {
      final tuning = const GlassTuning(blur: 9, thickness: null);
      final blurSpec = glassParamSpecs.firstWhere((s) => s.key == 'glassBlur');
      final thicknessSpec =
          glassParamSpecs.firstWhere((s) => s.key == 'glassThickness');
      expect(blurSpec.read(tuning), 9);
      expect(thicknessSpec.read(tuning), thicknessSpec.defaultValue);
      expect(blurSpec.read(const GlassTuning(blur: null)),
          blurSpec.defaultValue);
    });

    test('apply：写回对应字段且不动其余字段', () {
      const s = AppSettings(glassBlur: 3, glassThickness: 44);
      final spec =
          glassParamSpecs.firstWhere((s) => s.key == 'glassSaturation');
      final out = spec.apply(s, 2.2);
      expect(out.glassSaturation, 2.2);
      expect(out.glassBlur, 3, reason: '无关字段保留');
      expect(out.glassThickness, 44);
    });
  });

  group('GlassTuning', () {
    test('fromSettings 映射 6 字段', () {
      const s = AppSettings(
        glassBlur: 7,
        glassThickness: 25,
        glassSaturation: 1.8,
        glassChromatic: 0.02,
        glassLightIntensity: 0.6,
      );
      final t = GlassTuning.fromSettings(s);
      expect(t.blur, 7);
      expect(t.thickness, 25);
      expect(t.saturation, 1.8);
      expect(t.chromatic, 0.02);
      expect(t.lightIntensity, 0.6);
      expect(t.isDefault, isFalse);
    });

    test('isDefault：全 null 才是默认', () {
      expect(const GlassTuning().isDefault, isTrue);
      expect(const GlassTuning(blur: 5).isDefault, isFalse);
    });

    test('toThemeData 全默认 = iOS 27 原厂基底（零覆盖）', () {
      final data = const GlassTuning().toThemeData();
      expect(data, isA<GlassThemeData>());
      expect(data.style, GlassStyle.ios27);
      // 全 null → isDefault → 直接返回 GlassThemeData.ios27()（不 copyWith）
      final base = const GlassThemeData.ios27();
      expect(data.light.settings?.blur, base.light.settings?.blur,
          reason: '基底 blur = iOS27 原厂值');
      expect(data.dark.settings?.thickness, base.dark.settings?.thickness);
      expect(data.dark.settings?.refractiveIndex,
          base.dark.settings?.refractiveIndex);
    });

    test('toThemeData：滑杆显式值覆盖对应字段', () {
      final s = const GlassTuning(chromatic: 0.3, blur: 9)
          .toThemeData()
          .light
          .settings!;
      expect(s.chromaticAberration, 0.3);
      expect(s.blur, 9);
      // 未显式设置字段保留 iOS27 原厂值
      final base = const GlassThemeData.ios27().light.settings!;
      expect(s.thickness, base.thickness, reason: '未显式设置 → 保持 iOS27 原厂');
    });
  });

  group('glassDefault（应用默认值 helper，iOS27 对齐）', () {
    test('6 个 key 返回与 spec 一致的默认值', () {
      for (final key in const [
        'glassBlur',
        'glassThickness',
        'glassSaturation',
        'glassChromatic',
        'glassLightIntensity',
        'glassRefractiveIndex',
      ]) {
        expect(
          glassDefault(key),
          glassParamSpecs.firstWhere((s) => s.key == key).defaultValue,
          reason: '$key 与 spec 同源',
        );
      }
    });

    test('默认值与 iOS 27 暗版原厂对齐', () {
      expect(glassDefault('glassBlur'), 0.6);
      expect(glassDefault('glassThickness'), 32);
      expect(glassDefault('glassSaturation'), 1.4);
      expect(glassDefault('glassChromatic'), 0);
      expect(glassDefault('glassLightIntensity'), 0);
      expect(glassDefault('glassRefractiveIndex'), 1.24);
    });

    test('未知 key 抛 StateError', () {
      expect(() => glassDefault('nope'), throwsStateError);
    });
  });

  group('glassRefractiveIndexVisible（折射强度滑杆：全平台隐藏）', () {
    test('所有平台均隐藏（1.25.2 lensModel 内建折射剖面）', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      for (final p in const [
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
      ]) {
        debugDefaultTargetPlatformOverride = p;
        expect(glassRefractiveIndexVisible(tvMode: false), isFalse,
            reason: '$p 不显示折射强度滑杆');
        expect(glassRefractiveIndexVisible(tvMode: true), isFalse);
      }
    });
  });

  group('glassTuningProvider（settings → tuning 实时联动）', () {
    ProviderContainer makeContainer(AppSettings initial) {
      final c = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => FakeSettingsNotifier(initial)),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('初始映射', () {
      final c = makeContainer(const AppSettings(glassBlur: 6));
      expect(c.read(glassTuningProvider).blur, 6);
      expect(c.read(glassTuningProvider).isDefault, isFalse);
    });

    test('update 写入后 provider 即时跟随', () async {
      final c = makeContainer(const AppSettings());
      expect(c.read(glassTuningProvider).isDefault, isTrue);

      await c
          .read(settingsProvider.notifier)
          .update(glassThickness: 35, glassSaturation: 2.0);
      final t = c.read(glassTuningProvider);
      expect(t.thickness, 35);
      expect(t.saturation, 2.0);
      expect(t.blur, isNull, reason: '未动的字段保持 null（渲染走 iOS27 原厂）');
    });

    test('恢复默认（显式 null）后回到 isDefault', () async {
      final c = makeContainer(const AppSettings(glassBlur: 9));
      await c.read(settingsProvider.notifier).update(
            glassBlur: null,
            glassThickness: null,
            glassSaturation: null,
            glassChromatic: null,
            glassLightIntensity: null,
            glassRefractiveIndex: null,
          );
      expect(c.read(glassTuningProvider).isDefault, isTrue);
    });

    test('无关设置变化不改变 tuning 快照值', () async {
      final c = makeContainer(const AppSettings(glassBlur: 6));
      final before = c.read(glassTuningProvider);
      await c.read(settingsProvider.notifier).update(tvMode: true);
      final after = c.read(glassTuningProvider);
      expect(after.blur, before.blur);
      expect(after.isDefault, before.isDefault);
    });
  });
}

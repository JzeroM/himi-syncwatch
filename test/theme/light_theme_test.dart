import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/app.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/appearance_settings_screen.dart';
import 'package:himi_syncwatch/services/ambient_palette.dart';
import 'package:himi_syncwatch/widgets/artwork_ambient_background.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';

import '../helpers/test_fakes.dart';

double _luminance(Color c) {
  double f(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
}

double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// 半透明前景叠到底色上的实际合成色（按实际 alpha 合成后再算对比度）。
Color _blend(Color fg, Color bg) {
  final a = fg.a;
  return Color.from(
    alpha: 1.0,
    red: fg.r * a + bg.r * (1 - a),
    green: fg.g * a + bg.g * (1 - a),
    blue: fg.b * a + bg.b * (1 - a),
  );
}

void main() {
  group('795 亮色系：文字对比度硬门槛（WCAG）', () {
    const c = HimiColors.light;
    final surfaces = <String, Color>{
      'pageBg': c.pageBg,
      'cardBg': c.cardBg,
      'inputFill': c.inputFill,
      'panelBg(叠加)': _blend(c.panelBg, c.pageBg),
      'popupBg(叠加)': _blend(c.popupBg, c.pageBg),
    };
    final readable = <String, Color>{
      'textPrimary': c.textPrimary,
      'textSecondary': c.textSecondary,
      'textT75': c.textT75,
      'text62': c.text62,
      'text54': c.text54,
      'text38': c.text38,
    };

    test('正文/标签级文字在所有表面组合上 ≥ 4.5:1', () {
      for (final s in surfaces.entries) {
        for (final f in readable.entries) {
          final ratio = _contrast(f.value, s.value);
          expect(ratio, greaterThanOrEqualTo(4.5),
              reason: '亮色 ${f.key} on ${s.key} 对比度 '
                  '${ratio.toStringAsFixed(2)} < 4.5');
        }
      }
    });

    test('大标题主文字 ≥ 7:1（远超 AA）', () {
      for (final s in surfaces.entries) {
        final ratio = _contrast(c.textPrimary, s.value);
        expect(ratio, greaterThanOrEqualTo(7.0),
            reason: '亮色 primary on ${s.key} ${ratio.toStringAsFixed(2)}');
      }
    });

    test('亮色 token 是深色而非白色，暗色 token 保持既有白系不变', () {
      expect(c.textPrimary.computeLuminance(), lessThan(0.05),
          reason: '亮色主文字必须近黑');
      expect(HimiColors.dark.textPrimary, Colors.white,
          reason: '暗色系零回归');
      expect(HimiColors.dark.textSecondary, Colors.white.withValues(alpha: 0.70));
      expect(HimiColors.dark.pageBg, const Color(0xFF0F1116));
    });
  });

  group('795 主题构建：亮/暗两套 ThemeData', () {
    test('亮色主题：brightness/底色/弹层/设置行全部走亮色色板', () {
      final t = HimiSyncApp.buildHimiTheme(Brightness.light, null);
      final c = HimiColors.light;
      expect(t.brightness, Brightness.light);
      expect(t.colorScheme.brightness, Brightness.light);
      expect(t.scaffoldBackgroundColor, c.pageBg);
      expect(t.dialogTheme.backgroundColor, c.popupBg);
      expect(t.bottomSheetTheme.backgroundColor, c.popupBg);
      expect(t.listTileTheme.iconColor, c.iconMuted);
      expect(t.listTileTheme.titleTextStyle!.color, c.textPrimary);
      expect(t.listTileTheme.subtitleTextStyle!.color, c.textSecondary);
    });

    test('暗色主题：与既有暗色值一致（零回归）', () {
      final t = HimiSyncApp.buildHimiTheme(Brightness.dark, null);
      expect(t.brightness, Brightness.dark);
      expect(t.scaffoldBackgroundColor, const Color(0xFF0F1116));
      expect(t.dialogTheme.backgroundColor, const Color(0xF01A1D23));
      expect(t.listTileTheme.titleTextStyle!.color, Colors.white);
    });
  });

  group('795 HimiText / HimiBrightnessScope', () {
    testWidgets('HimiText 按主题亮度切换：亮色深字 / 暗色白字', (tester) async {
      late Color lightPrimary;
      late Color darkPrimary;
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: Brightness.light),
        home: Builder(builder: (ctx) {
          lightPrimary = HimiText.primary(ctx);
          return const SizedBox();
        }),
      ));
      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('darkApp'),
        theme: ThemeData(brightness: Brightness.dark),
        home: Builder(builder: (ctx) {
          darkPrimary = HimiText.primary(ctx);
          return const SizedBox();
        }),
      ));
      expect(lightPrimary, HimiColors.light.textPrimary);
      expect(darkPrimary, Colors.white);
    });

    testWidgets('HimiBrightnessScope 在亮色主题内强制暗色（播放器恒暗）', (tester) async {
      late HimiColors underLight;
      late HimiColors underDarkScope;
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: Brightness.light),
        home: Builder(builder: (ctx) {
          underLight = HimiColors.of(ctx);
          return HimiBrightnessScope(
            brightness: Brightness.dark,
            child: Builder(builder: (inner) {
              underDarkScope = HimiColors.of(inner);
              return const SizedBox();
            }),
          );
        }),
      ));
      expect(underLight.isDark, isFalse);
      expect(underDarkScope.isDark, isTrue);
      expect(underDarkScope.textPrimary, Colors.white);
    });
  });

  group('795 亮色氛围背景', () {
    test('ambientTint(light)：极浅低饱和（文字对比度可控）', () {
      final out = HSLColor.fromColor(
          ambientTint(const Color(0xFF336699), brightness: Brightness.light));
      expect(out.lightness, inInclusiveRange(0.92, 0.95));
      expect(out.saturation, inInclusiveRange(0.04, 0.101));
    });

    test('默认底亮色为 kAmbientBaseLight（浅灰蓝，非白非黑）', () {
      expect(kAmbientBaseLight, const Color(0xFFEEF1F6));
      expect(kAmbientBaseLight.computeLuminance(), greaterThan(0.8));
    });

    testWidgets('亮色主题下 ArtworkAmbientBackground 用亮色渐变', (tester) async {
      ArtworkAmbientBackground.debugClearCache();
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          theme: ThemeData(brightness: Brightness.light),
          home: Scaffold(body: ArtworkAmbientBackground(fetchColor: (_, {headers}) async => null)),
        ),
      ));
      await tester.pumpAndSettle();
      final box = tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
      final g = (box.decoration! as BoxDecoration).gradient! as LinearGradient;
      expect(g.colors[0], ambientBoost(kAmbientBaseLight, brightness: Brightness.light));
      expect(g.colors[1], kAmbientBaseLight);
      expect(g.colors[2], ambientGlow(kAmbientBaseLight, brightness: Brightness.light));
    });
  });

  group('795 外观模式三档设置', () {
    test('默认暗色系；三档存档读回不丢', () {
      expect(const AppSettings().appearanceMode, 'dark');
      for (final m in ['dark', 'light', 'system']) {
        expect(AppSettings.fromJson({'appearanceMode': m}).appearanceMode, m);
      }
      expect(AppSettings.fromJson({'appearanceMode': 'bad'}).appearanceMode,
          'dark');
    });

    testWidgets('GlassContainer 亮色主题走白膜 / 深边（暗色主题保持原值）', (tester) async {
      Widget build(Brightness b) => ProviderScope(
            overrides: [
              settingsProvider.overrideWith((ref) =>
                  FakeSettingsNotifier(const AppSettings(glassUi: false))),
            ],
            child: MaterialApp(
              theme: ThemeData(brightness: b),
              home: const Scaffold(body: GlassContainer(child: Text('x'))),
            ),
          );
      await tester.pumpWidget(build(Brightness.light));
      final lightBoxes = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .toList();
      expect(
        lightBoxes.any((b) => b.color == HimiColors.light.fallbackColor),
        isTrue,
        reason: '亮色降级底应为高不透明度白',
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(KeyedSubtree(key: const ValueKey('darkGlass'), child: build(Brightness.dark)));
      final darkBoxes = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .toList();
      expect(
        darkBoxes.any((b) => b.color == const Color(0x1A1A1D23)),
        isTrue,
        reason: '暗色降级底保持原常量',
      );
    });
  });

  group('795 外观设置页：主题三档入口', () {
    testWidgets('外观模式行 → 底部弹层三档（暗色系/亮色系/跟随系统）→ 写入设置', (tester) async {
      tester.view.physicalSize = const Size(1000, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(
              (ref) => FakeSettingsNotifier(const AppSettings())),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: AppearanceSettingsScreen()),
        ),
      );
      await tester.pump();

      final entry = find.byKey(const ValueKey('appearanceModeEntry'));
      expect(entry, findsOneWidget);
      expect(find.textContaining('当前：暗色系'), findsOneWidget);

      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('appearanceMode_dark')), findsOneWidget);
      expect(find.byKey(const ValueKey('appearanceMode_light')), findsOneWidget);
      expect(find.byKey(const ValueKey('appearanceMode_system')), findsOneWidget);
      expect(find.text('跟随系统'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('appearanceMode_light')));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).appearanceMode, 'light');
      expect(find.textContaining('当前：亮色系'), findsOneWidget);
    });
  });
}

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/app.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/agora_provider.dart';
import 'package:himi_syncwatch/screens/agora/agora_config_screen.dart';
import 'package:himi_syncwatch/widgets/step_progress_dots.dart';
import 'package:himi_syncwatch/screens/settings/appearance_settings_screen.dart';
import 'package:himi_syncwatch/services/ambient_palette.dart';
import 'package:himi_syncwatch/widgets/artwork_ambient_background.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/agora/agora_book_palette.dart';
import 'package:himi_syncwatch/widgets/home_hero_carousel.dart';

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
  group('795b 亮色系：文字对比度硬门槛（WCAG，含彩色氛围/半透玻璃）', () {
    const c = HimiColors.light;
    // 亮色氛围可能的最暗色：boost 停靠（明度 0.82、饱和 0.38）各种色相。
    final ambientStops = <Color>[];
    for (final src in const [
      Color(0xFFE53935), Color(0xFF43A047), Color(0xFF1E88E5),
      Color(0xFFFDD835), Color(0xFF00ACC1), Color(0xFFD81B60),
      Color(0xFF336699), Color(0xFFFFFFFF), Color(0xFF000000),
    ]) {
      final tint = ambientTint(src, brightness: Brightness.light);
      ambientStops.addAll([
        ambientBoost(tint, brightness: Brightness.light),
        tint,
        ambientGlow(tint, brightness: Brightness.light),
      ]);
    }
    final worstAmbient = ambientStops.reduce(
        (a, b) => _luminance(a) < _luminance(b) ? a : b);
    final surfaces = <String, Color>{
      'pageBg': c.pageBg,
      'ambientWorst(原始最暗氛围)': worstAmbient,
      'inputFill': c.inputFill,
      'cardBg(叠加氛围)': _blend(c.cardBg, worstAmbient),
      'panelBg(叠加氛围)': _blend(c.panelBg, worstAmbient),
      'glassTint(叠加氛围)': _blend(c.glassTint, worstAmbient),
      'popupBg(叠加氛围)': _blend(c.popupBg, worstAmbient),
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

    test('835 亮色 inputFill 必须完全不透明（防 6 位 hex 丢 FF 变全透明）', () {
      // 旧值 Color(0xF2F4F9) 只有 6 位 hex → Dart 解析为 alpha=0，
      // 收藏页票券搜索框等直接用它作底色 → 亮色下整块消失看不清。
      expect(HimiColors.light.inputFill, const Color(0xFFF2F4F9));
      expect(HimiColors.light.inputFill.a, 1.0);
      final src = File('lib/core/himi_colors.dart').readAsStringSync();
      final bad = RegExp(r'Color\(0x[0-9A-Fa-f]{6}\)')
          .allMatches(src)
          .map((m) => m.group(0))
          .toList();
      expect(bad, isEmpty,
          reason: 'Color 必须 0xAARRGGBB；6 位 hex 会变成 alpha=0 全透明: $bad');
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
    test('ambientTint(light)：保留色相、有明显色彩（不再近白）', () {
      final blue = HSLColor.fromColor(
          ambientTint(const Color(0xFF336699), brightness: Brightness.light));
      // 802：氛围降一档（用户反馈 801 过重）：明度 0.77~0.81、饱和 0.42~0.58。
      expect(blue.lightness, inInclusiveRange(0.765, 0.815));
      expect(blue.saturation, inInclusiveRange(0.415, 0.585));
      expect(blue.hue, closeTo(HSLColor.fromColor(const Color(0xFF336699)).hue, 2.0),
          reason: '保留源图色相');
      final red = HSLColor.fromColor(
          ambientTint(const Color(0xFFCC3333), brightness: Brightness.light));
      expect((red.hue - blue.hue).abs(), greaterThan(60),
          reason: '不同海报 → 明显不同色调');
    });

    test('默认底亮色为 kAmbientBaseLight（带色浅灰蓝）', () {
      expect(kAmbientBaseLight, const Color(0xFFB7D0F0));
      expect(kAmbientBaseLight.computeLuminance(), greaterThan(0.4));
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

  group('795b 亮色玻璃/胶囊恢复通透（不再是白板）', () {
    test('亮色玻璃膜/胶囊/降级底均为半透明白，弹层保留高不透明白', () {
      final c = HimiColors.light;
      // 802：玻璃加回「体感」（801 过透被否）：胶囊 12% / 顶栏 8% /
      // 控件 12% / 卡片 16% / 降级 14% 白膜——仍浅色通透，无深色膜。
      expect(c.glassTint.a, inInclusiveRange(0.11, 0.13), reason: '亮色玻璃膜 12% 白');
      expect(c.glassTintSoft.a, inInclusiveRange(0.07, 0.09), reason: '亮色顶栏 8% 白');
      expect(c.panelBg.a, inInclusiveRange(0.11, 0.13), reason: '亮色胶囊 12% 白');
      expect(c.cardBg.a, inInclusiveRange(0.15, 0.17), reason: '亮色玻璃卡片 16% 白');
      expect(c.fallbackColor.a, inInclusiveRange(0.13, 0.15), reason: '亮色关玻璃降级 14%');
      // 暗色系保持现状（玻璃 8% / 顶栏 5% / 胶囊 10%），不跟着变。
      expect(HimiColors.dark.glassTint.a, inInclusiveRange(0.07, 0.09),
          reason: '暗色玻璃膜 8% 不动');
      expect(HimiColors.dark.glassTintSoft.a, inInclusiveRange(0.04, 0.06));
      expect(HimiColors.dark.panelBg.a, inInclusiveRange(0.09, 0.11));
      expect(c.popupBg.a, greaterThan(0.9), reason: '弹层/菜单保高不透明可读');
      expect(kCardLiftVeil, const Color(0x0FFFFFFF), reason: '暗色白纱常量不动');
    });

    testWidgets('GlassContainer 亮色降级底 == 半透 fallbackColor（非不透明）', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) =>
              FakeSettingsNotifier(const AppSettings(glassUi: false))),
        ],
        child: MaterialApp(
          theme: ThemeData(brightness: Brightness.light),
          home: const Scaffold(body: GlassContainer(child: Text('x'))),
        ),
      ));
      final boxes = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .toList();
      final hit = boxes.where(
          (b) => b.color == HimiColors.light.fallbackColor).toList();
      expect(hit, isNotEmpty);
      expect(hit.first.color!.a, lessThan(0.85));
    });
  });

  group('795b 声网页亮色可读性', () {
    Widget wrap() => ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
                (ref) => FakeSettingsNotifier(const AppSettings())),
            agoraConfigProvider
                .overrideWith((ref) => FakeAgoraConfigNotifier()),
          ],
          child: MaterialApp(
            theme: ThemeData(brightness: Brightness.light),
            home: const AgoraConfigScreen(),
          ),
        );

    testWidgets('顶栏标题/状态文字为亮色深字（不再白字隐形），进度点非白', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      final title = tester.widget<Text>(find.text('声网配置'));
      expect(title.style?.color, HimiColors.light.textPrimary,
          reason: '亮色顶栏标题深色可读（非白）');
      final status = tester.widget<Text>(find.text('待配置 · 共 5 步'));
      expect(status.style?.color, HimiColors.light.text62);
      expect(find.byType(StepProgressDots), findsOneWidget);
    });

    testWidgets('书封面按底色取深色字、无黑描边（磨砂白玻璃封面可读）', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      final palette = AgoraBookPalette.fromTone(null);
      final title = tester.widget<Text>(find.text('声网接入指南'));
      expect(title.style?.color, palette.ink, reason: '浅色封面用深灰字');
      expect(title.style?.shadows, anyOf(isNull, isEmpty),
          reason: '封面不再用黑描边阴影');
      final sub = tester.widget<Text>(find.text('四步完成声网配置'));
      expect(sub.style?.color, palette.mutedInk);
      expect(sub.style?.shadows, anyOf(isNull, isEmpty));
      // 799：亮/暗主题封面文字完全一致（与暗色系同款）。
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
              (ref) => FakeSettingsNotifier(const AppSettings())),
          agoraConfigProvider.overrideWith((ref) => FakeAgoraConfigNotifier()),
        ],
        child: MaterialApp(
          theme: ThemeData(brightness: Brightness.dark),
          home: const AgoraConfigScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      final darkTitle = tester.widget<Text>(find.text('声网接入指南'));
      final darkSub = tester.widget<Text>(find.text('四步完成声网配置'));
      expect(darkTitle.style?.color, title.style?.color,
          reason: '亮/暗封面主标题文字同色（palette.ink）');
      expect(darkSub.style?.color, sub.style?.color,
          reason: '亮/暗封面副题文字同色（palette.mutedInk）');
    });
  });

  group('798 亮色 hero 与背景融合（压暗罩随图片渐隐，不压暗氛围背景）', () {
    testWidgets('亮色 hero 底部已淡出区域不被黑罩压暗', (tester) async {
      final key = GlobalKey();
      final controller = PageController();
      addTearDown(controller.dispose);
      await tester.binding.setSurfaceSize(const Size(390, 420));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: Brightness.light),
        home: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: Colors.white,
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: 390,
                height: 400,
                child: HomeHeroCarousel(
                  items: [HomeHeroItem(title: '影片', imageUrl: 'https://a/x.jpg')],
                  controller: controller,
                  height: 400,
                  onPageChanged: (_) {},
                  imageBuilder: (url,
                          {BoxFit fit = BoxFit.cover,
                          int? cacheWidth,
                          bool transparent = false,
                          Widget? errorWidget,
                          FilterQuality filterQuality = FilterQuality.low}) =>
                      const ColoredBox(color: Color(0xFF888888)),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = (await tester.runAsync(() => boundary.toImage()))!;
      final data = (await tester.runAsync(() async {
        final b = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        return b!.buffer.asUint8List();
      }))!;
      final w = image.width;
      // y=350（0.875×hero，图片已淡出大半）：若压暗罩仍在图外叠加，
      // 白底会被压成 ~90 灰；随图渐隐后应保持明亮（>150）。
      //
      // 819：取样点从「正中」移到「左侧 1/8 处」。片名大标题居中排版，
      // 加上光学字距后宽度变化会挤到正中取样点（实测亮度 149，差 1 卡阈值），
      // 那是**文字像素**不是背景。左侧 1/8 恒为背景区，判据更稳。
      final idx = (350 * w + (w ~/ 8)) * 4;
      final brightness = (data[idx] + data[idx + 1] + data[idx + 2]) / 3;
      expect(brightness, greaterThan(150),
          reason: '亮色 hero 底部背景不应被黑罩压暗（实际亮度 $brightness）');
      image.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    test('hero 渐隐统一：亮暗同曲线（62% 起、80% 后加速淡出）', () {
      final dark = HomeHeroCarousel.imageFadeGradientFor(Brightness.dark);
      final light = HomeHeroCarousel.imageFadeGradientFor(Brightness.light);
      // 803：两档统一为四停靠加速曲线——62% 前全不透明。
      expect(identical(dark, HomeHeroCarousel.imageFadeGradient), isTrue);
      expect(identical(light, HomeHeroCarousel.imageFadeGradient), isTrue);
      expect(dark.stops, [0.0, 0.62, 0.80, 1.0]);
      expect(light.stops, [0.0, 0.62, 0.80, 1.0]);
      expect(dark.colors.last, Colors.transparent);
      expect(light.colors.last, Colors.transparent);
    });

    test('亮色搜索结果页搜索框：浅白底 + 清晰描边（避免看不清）', () {
      final src = File('lib/screens/search/global_search_screen.dart')
          .readAsStringSync();
      expect(src, contains('enabledBorder'));
      expect(src, contains('0xE6FFFFFF'));
      expect(src, contains('focusedBorder'));
    });

    test('资源渠道「切换资源」亮色深字、暗色保持白灰；选中态走主题色', () {
      final src = File('lib/screens/detail/tmdb_server_sources_section.dart')
          .readAsStringSync();
      expect(src, contains('Brightness.dark'));
      expect(src, contains('HimiText.primary(context)'));
    });
  });

  group('801 亮色首页胶囊/房间面板/搜索提示：浅玻璃 + 纯白前景（原型）', () {
    test('纯白前景常量；玻璃仍为浅色低白膜（不加深色膜/描边/投影）', () {
      expect(HimiColors.onGlassPrimary, Colors.white);
      expect(HimiColors.onGlassInactiveIcon, Colors.white,
          reason: '未选态图标纯白（比 82% 更亮）');
      final c = HimiColors.light;
      // 802：玻璃加回体感（12% 白膜），但仍是白色系浅玻璃——
      // 无深色膜、无黑描边、无投影。
      expect(c.glassTint.a, inInclusiveRange(0.11, 0.13),
          reason: '浅玻璃 12% 白膜，可见体感');
      expect(c.glassTint.r, greaterThan(0.9),
          reason: '玻璃膜仍是白色系而非深色膜');
    });

    test('各组件前景走 onGlass 纯白色（无黑描边/投影）', () {
      final desktop = File('lib/screens/shell/desktop_shell.dart').readAsStringSync();
      expect(desktop, contains('HimiColors.onGlassInactiveIcon'));
      expect(desktop, contains('HimiColors.onGlassPrimary'));
      final dropdown = File('lib/widgets/server_title_dropdown.dart').readAsStringSync();
      expect(dropdown, contains('HimiColors.onGlassPrimary'));
      final room = File('lib/widgets/room_menu_button.dart').readAsStringSync();
      expect(room, contains('HimiColors.onGlassPrimary'));
      expect(room, contains('HimiColors.onGlassSecondary'));
      final search = File('lib/widgets/media_search_button.dart').readAsStringSync();
      expect(search, contains('HimiColors.onGlassPrimary'));
      // 不加描边/投影：这些组件源码不引入多向阴影/onGlass 暗影 API。
      for (final src in [desktop, dropdown, room, search]) {
        expect(src, isNot(contains('onGlassOutline')));
      }
    });
  });
}

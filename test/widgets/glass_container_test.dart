import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../helpers/test_fakes.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';

Widget _wrap(Widget child, AppSettings settings) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => FakeSettingsNotifier(settings)),
    ],
    child: MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  group('GlassContainer', () {
    testWidgets('开启玻璃时渲染玻璃底与子组件（桌面=原生磨砂 / 手机=真折射）', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const GlassContainer(child: Text('面板内容')),
          const AppSettings(glassUi: true),
        ),
      );

      // 714（W3）：桌面三端改走原生 BackdropFilter 磨砂（v1.6.33 同款，
      // 零 FragmentProgram 编译）；手机/TV 仍由 liquid_glass_widgets 真折射。
      final desktopNative = GlassContainer.useDesktopNativeGlass();
      if (desktopNative) {
        expect(find.byType(lg.GlassContainer), findsNothing,
            reason: '桌面端不得再走 1.25.2 折射管线（FXC 编译 ~10 秒）');
        expect(find.byType(BackdropFilter), findsOneWidget);
      } else {
        expect(find.byType(lg.GlassContainer), findsOneWidget);
      }
      expect(find.text('面板内容'), findsOneWidget);
      // 701：1.25.2 原厂 GlassContainer 内渲染多层 ClipRRect（结构变化）→
      // 断言「至少存在裁切层」，不再精确 1 个（与旧 1.8.1 的差异）。
      expect(find.byType(ClipRRect), findsWidgets);
    });

    testWidgets('关闭玻璃时降级为约 90% 透明着色底，不渲染任何玻璃层', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const GlassContainer(child: Text('面板内容')),
          const AppSettings(glassUi: false),
        ),
      );

      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(lg.GlassContainer), findsNothing);
      expect(find.text('面板内容'), findsOneWidget);

      // 700：ClipRRect 下多一层卡片浮起白纱（kCardLiftVeil）——按
      // fallbackColor 精确锁定降级底（旧取「第一个 DecoratedBox」会歧义）。
      final boxes = tester
          .widgetList<DecoratedBox>(find.descendant(
            of: find.byType(ClipRRect),
            matching: find.byType(DecoratedBox),
          ))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .toList();
      final fallback = boxes.where((b) => b.color == GlassConfig.fallbackColor);
      expect(fallback, hasLength(1), reason: '降级底唯一存在');
      final box = fallback.single;
      expect(box.color!.a, moreOrLessEquals(0.10, epsilon: 0.01),
          reason: '关闭玻璃后底色约 90% 透明（仅 10% 深色膜），不要黑底');
      expect(box.gradient, isNull);
    });

    testWidgets('开启玻璃时面板带本层悬浮投影', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const GlassContainer(child: Text('面板内容')),
          const AppSettings(glassUi: true),
        ),
      );

      expect(_hasOwnPanelShadow(tester), isTrue);
    });

    testWidgets('showShadow 为 false 时不绘制本层悬浮投影', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const GlassContainer(
            showShadow: false,
            child: Text('面板内容'),
          ),
          const AppSettings(glassUi: true),
        ),
      );

      // 只认 GlassConfig.panelShadow 精确样式（包玻璃内部装饰不计）
      expect(_hasOwnPanelShadow(tester), isFalse);
      expect(find.text('面板内容'), findsOneWidget);
    });

    testWidgets('玻璃着色为三段渐变（上亮、中主体、下透）', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const GlassContainer(child: Text('面板内容')),
          const AppSettings(glassUi: true),
        ),
      );

      final boxes = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .toList();
      expect(
        boxes.any((b) {
          final g = b.gradient;
          return g is LinearGradient && g.colors.length == 3;
        }),
        isTrue,
        reason: '本层着色为三段渐变（上亮、中主体、下透）',
      );
    });

    testWidgets('玻璃开启时不再叠本层白描边与 GlassRimPainter（v1.1.85 弱化）', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const GlassContainer(child: Text('面板内容')),
          const AppSettings(glassUi: true),
        ),
      );

      final boxes = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .toList();
      // 714（W3）：桌面端走原生 BackdropFilter 磨砂（无包的菲涅尔边缘），
      // 文本对比度需要本层边线兜底——该断言仅适用于真折射路径。
      if (!GlassContainer.useDesktopNativeGlass()) {
        expect(boxes.any((b) => b.border != null), isFalse,
            reason: '包折射自带菲涅尔边缘，本层白描边压灰观感');
        expect(
          tester
              .widgetList<CustomPaint>(find.byType(CustomPaint))
              .any((p) => p.foregroundPainter is GlassRimPainter),
          isFalse,
          reason: '玻璃开启不再叠 GlassRimPainter 双描边',
        );
      } else {
        // 桌面磨砂：不再有玻璃 shader，白描边作为纹理边界保留/或允许存在。
        expect(find.byType(BackdropFilter), findsOneWidget);
      }
    });

    testWidgets('纯色降级态保留 rim 边线定界', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const GlassContainer(child: Text('面板内容')),
          const AppSettings(glassUi: false),
        ),
      );

      final boxes = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .toList();
      expect(
        boxes.any((b) => b.border?.top.color == GlassConfig.rimColor),
        isTrue,
        reason: '关闭玻璃后不透明纯色需要边线与背景区分',
      );
    });
  });

  group('GlassBackdrop', () {
    testWidgets('开启玻璃时渲染玻璃条（桌面=原生磨砂 / 手机=真折射）', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const GlassBackdrop(),
          const AppSettings(glassUi: true),
        ),
      );
      expect(find.byType(ClipRect), findsOneWidget);
      // 714（W3）：桌面三端回退原生 BackdropFilter 磨砂（零 shader 编译）；
      // 手机/TV 仍走包真折射管线。
      if (GlassContainer.useDesktopNativeGlass()) {
        expect(find.byType(lg.GlassContainer), findsNothing);
        expect(find.byType(BackdropFilter), findsOneWidget);
      } else {
        expect(find.byType(lg.GlassContainer), findsOneWidget);
        expect(
          find.byType(BackdropFilter),
          findsNothing,
          reason: 'v1.1.85 起顶栏由包折射管线取代 BackdropFilter',
        );
      }
    });

    testWidgets('关闭玻璃时保留普通磨砂模糊与渐变高光边', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const GlassBackdrop(),
          const AppSettings(glassUi: false),
        ),
      );
      expect(find.byType(lg.GlassContainer), findsNothing);
      expect(find.byType(BackdropFilter), findsOneWidget);

      final decoration = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(GlassBackdrop),
          matching: find.byType(DecoratedBox),
        ),
      );
      final box = decoration.decoration as BoxDecoration;
      expect(box.gradient, isA<LinearGradient>());
      expect(
        (box.gradient! as LinearGradient).colors,
        [HimiColors.dark.glassTint, HimiColors.dark.glassTintSoft],
      );
      expect(box.border?.bottom.color, GlassConfig.rimColor);
      expect(box.border?.bottom.width, 1);
    });
  });

  group('玻璃着色按平台（iOS 更淡，尽量透）', () {
    Color midTint(WidgetTester tester) {
      final boxes = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>();
      final g = boxes
          .map((b) => b.gradient)
          .whereType<LinearGradient>()
          .firstWhere((g) => g.colors.length == 3);
      return g.colors[1];
    }

    testWidgets('iOS 用更淡默认 tint（约 5%，低于 12%）', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await tester.pumpWidget(_wrap(
        const GlassContainer(child: Text('面板内容')),
        const AppSettings(glassUi: true),
      ));
      expect(midTint(tester), GlassConfig.panelTintIos);
      expect(GlassConfig.panelTintIos.a, lessThan(GlassConfig.panelTint.a));
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Android 沿用新暗色膜（8%，799 与亮色同级）', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await tester.pumpWidget(_wrap(
        const GlassContainer(child: Text('面板内容')),
        const AppSettings(glassUi: true),
      ));
      expect(midTint(tester), HimiColors.dark.glassTint);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('调用方自定义 tint 不被平台默认覆盖', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      const custom = Color(0x55ABCDEF);
      await tester.pumpWidget(_wrap(
        const GlassContainer(tint: custom, child: Text('面板内容')),
        const AppSettings(glassUi: true),
      ));
      expect(midTint(tester), custom);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('703b solidSurface：玻璃开启也不渲染包折射层（零 shader 实底）',
        (tester) async {
      await tester.pumpWidget(_wrap(
        const GlassContainer(solidSurface: true, child: Text('面板内容')),
        const AppSettings(glassUi: true),
      ));
      expect(find.byType(lg.GlassContainer), findsNothing,
          reason: '内容层实底 = 零 shader（example 同款配方）');
      expect(find.text('面板内容'), findsOneWidget);
      // 无包菲涅尔边 → 本层 rim 描边定界。
      final hasRim = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .any((d) {
        final box = d.decoration;
        return box is BoxDecoration && box.border != null;
      });
      expect(hasRim, isTrue, reason: '实底态靠 rim 边线定界');
    });

    testWidgets('703b solidSurface：glassUi 关闭仍走纯色降级', (tester) async {
      await tester.pumpWidget(_wrap(
        const GlassContainer(solidSurface: true, child: Text('面板内容')),
        const AppSettings(glassUi: false),
      ));
      expect(find.byType(lg.GlassContainer), findsNothing);
      expect(find.text('面板内容'), findsOneWidget);
    });
  });

  group('GlassRimPainter', () {
    test('尺寸为空时不抛异常', () {
      const painter = GlassRimPainter(BorderRadius.all(Radius.circular(12)));
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      painter.paint(canvas, Size.zero);
      expect(
          painter.shouldRepaint(
              const GlassRimPainter(BorderRadius.all(Radius.circular(12)))),
          isFalse);
      expect(
        painter.shouldRepaint(
            const GlassRimPainter(BorderRadius.all(Radius.circular(20)))),
        isTrue,
      );
    });
  });

  group('GlassConfig', () {
    test('饱和度矩阵为 4x5 结构且中性色不偏移', () {
      final m = GlassConfig.saturationMatrix(1.0);
      expect(m.length, 20);
      // s=1 时为单位阵
      expect(m[0], closeTo(1.0, 1e-9));
      expect(m[6], closeTo(1.0, 1e-9));
      expect(m[12], closeTo(1.0, 1e-9));
      expect(m[18], 1);
      expect(m[19], 0);
    });

    test('blur 与饱和增强可合成滤镜', () {
      expect(GlassConfig.filter(), isA<ImageFilter>());
      expect(GlassConfig.blurSigma, 20);
      expect(GlassConfig.saturation, 1.6);
    });

    test('底部预留高度为常量', () {
      expect(GlassConfig.shellBottomReserve, 96);
    });

    test('玻璃着色透明度约 12%，背景尽量透出', () {
      expect(GlassConfig.panelTint.a, closeTo(0x1F / 255, 0.001));
      expect(GlassConfig.barTint.a, closeTo(0x1F / 255, 0.001));
      expect(GlassConfig.barTintSoft.a, closeTo(0x12 / 255, 0.001));
      expect(GlassConfig.panelTint.a, lessThan(0.3));
      expect(GlassConfig.barTint.a, lessThan(0.3));
    });
  });

  group('800 亮色包内玻璃降白（ios27Light glassColor 53% → 10%）', () {
    testWidgets('亮色 GlassContainer/GlassBackdrop 显式传低白 settings；暗色保持包默认', (tester) async {
      GlassContainer.desktopNativeGlassOverride = () => false;
      addTearDown(() => GlassContainer.desktopNativeGlassOverride = null);
      Widget host(Brightness b) => ProviderScope(
            overrides: [
              settingsProvider.overrideWith((ref) =>
                  FakeSettingsNotifier(const AppSettings(glassUi: true))),
            ],
            child: MaterialApp(
              theme: ThemeData(brightness: b),
              home: const Scaffold(
                body: Column(
                  children: [
                    GlassContainer(child: Text('面板')),
                    SizedBox(height: 40, child: GlassBackdrop()),
                  ],
                ),
              ),
            ),
          );
      await tester.pumpWidget(host(Brightness.light));
      final lightPkg = tester.widgetList<lg.GlassContainer>(
          find.byType(lg.GlassContainer)).toList();
      expect(lightPkg, isNotEmpty);
      for (final g in lightPkg) {
        expect(g.settings, isNotNull, reason: '亮色需显式覆盖包内白底');
        expect(g.settings!.glassColor.a, lessThanOrEqualTo(0.11),
            reason: '包内亮色玻璃色 ≤10% 白（默认 53%）');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(host(Brightness.dark));
      final darkPkg = tester.widgetList<lg.GlassContainer>(
          find.byType(lg.GlassContainer)).toList();
      if (darkPkg.isNotEmpty) {
        expect(darkPkg.every((g) => g.settings == null), isTrue,
            reason: '暗色沿用包默认主题（零回归）');
      }
    });
  });
}

/// 本层悬浮投影（GlassConfig.panelShadow）是否存在——按样式精确匹配，
/// 避免把包玻璃内部装饰误判为投影。
bool _hasOwnPanelShadow(WidgetTester tester) {
  final panels = GlassConfig.panelShadow;
  return tester.widgetList<DecoratedBox>(find.byType(DecoratedBox)).any((d) {
    final box = d.decoration;
    if (box is! BoxDecoration) return false;
    final shadow = box.boxShadow;
    if (shadow == null || shadow.length != panels.length) return false;
    for (var i = 0; i < shadow.length; i++) {
      if (shadow[i].color != panels[i].color ||
          shadow[i].blurRadius != panels[i].blurRadius ||
          shadow[i].offset != panels[i].offset) {
        return false;
      }
    }
    return true;
  });
}

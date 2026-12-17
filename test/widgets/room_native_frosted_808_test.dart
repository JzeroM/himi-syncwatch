import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../helpers/test_fakes.dart';

/// 808：房间面板玻璃定向降级为原生磨砂（非设置开关）。
///
/// 首开房间 3~4 秒卡顿 = Windows FXC 现场编译玻璃着色器（只卡首次 =
/// 编译结果被缓存的签名）。作用域内跳过折射管线 → 零 FragmentProgram。
Widget _wrap(Widget child, {bool inScope = false}) {
  final body = inScope
      ? NativeFrostedScope(child: child)
      : child;
  return ProviderScope(
    overrides: [
      settingsProvider
          .overrideWith((ref) => FakeSettingsNotifier(const AppSettings(glassUi: true))),
    ],
    child: MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      home: Scaffold(body: Center(child: body)),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 复位 debug 变量（Flutter 测试 invariant 要求在测试体内完成）。
  void reset() {
    debugDefaultTargetPlatformOverride = null;
    GlassContainer.desktopNativeGlassOverride = null;
  }

  group('808 房间面板玻璃定向降级（NativeFrostedScope）', () {
    testWidgets('作用域内：跳过折射管线，走原生磨砂（零 shader 编译）',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      // 关掉「桌面本就走磨砂」的默认——证明是**作用域**在生效。
      GlassContainer.desktopNativeGlassOverride = () => false;

      try {
        await tester.pumpWidget(
          _wrap(const GlassContainer(child: Text('房间面板')), inScope: true),
        );

        expect(find.byType(lg.GlassContainer), findsNothing,
            reason: '作用域内不得进折射管线（否则首开仍要现场编译着色器）');
        expect(find.byType(BackdropFilter), findsOneWidget,
            reason: '原生磨砂分支（714 W3，零 FragmentProgram 编译）');
        expect(find.text('房间面板'), findsOneWidget);
      } finally {
        reset();
      }
    });

    testWidgets('无作用域：仍走折射（其他页面观感不变）', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      GlassContainer.desktopNativeGlassOverride = () => false;

      try {
        await tester.pumpWidget(
          _wrap(const GlassContainer(child: Text('普通页面'))),
        );

        expect(find.byType(lg.GlassContainer), findsOneWidget,
            reason: '普通页面保持折射观感（启动预热已覆盖，无现场编译）');
      } finally {
        reset();
      }
    });

    testWidgets('非 Windows 平台不消费作用域（移动端/鸿蒙保持折射）',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      GlassContainer.desktopNativeGlassOverride = () => false;

      try {
        await tester.pumpWidget(
          _wrap(const GlassContainer(child: Text('移动端房间面板')),
              inScope: true),
        );

        expect(find.byType(lg.GlassContainer), findsOneWidget,
            reason: '作用域只对 Windows 生效');
      } finally {
        reset();
      }
    });

    testWidgets('作用域内关玻璃 → 仍降级实底（现行为不变）', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      GlassContainer.desktopNativeGlassOverride = () => false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
                (ref) => FakeSettingsNotifier(const AppSettings(glassUi: false))),
          ],
          child: MaterialApp(
            theme: ThemeData(brightness: Brightness.dark),
            home: Scaffold(
              body: Center(
                child: NativeFrostedScope(
                  child: GlassContainer(child: Text('关闭玻璃')),
                ),
              ),
            ),
          ),
        ),
      );

      try {
        expect(find.byType(lg.GlassContainer), findsNothing);
        expect(find.byType(BackdropFilter), findsNothing,
            reason: '玻璃关闭时走实底降级，不画磨砂');
        expect(find.text('关闭玻璃'), findsOneWidget);
      } finally {
        reset();
      }
    });
  });
}

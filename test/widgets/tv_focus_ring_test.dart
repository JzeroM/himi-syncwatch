import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';

import '../helpers/test_fakes.dart';

Widget wrap({bool disableAnimations = false}) {
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => FakeSettingsNotifier(const AppSettings(tvMode: true)),
      ),
    ],
  );
  addTearDown(container.dispose);
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TvFocusable(
                  onTap: () {},
                  autofocus: true,
                  child: const SizedBox(width: 120, height: 60, child: Text('A')),
                ),
                TvFocusable(
                  onTap: () {},
                  child: const SizedBox(width: 120, height: 60, child: Text('B')),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Finder _haloOf(WidgetTester tester, String label) => find.descendant(
      of: find.ancestor(
        of: find.text(label),
        matching: find.byType(TvFocusable),
      ),
      matching: find.byKey(const ValueKey('tvFocusHalo')),
    );

Finder _trailOf(WidgetTester tester, String label) => find.descendant(
      of: find.ancestor(
        of: find.text(label),
        matching: find.byType(TvFocusable),
      ),
      matching: find.byKey(const ValueKey('tvFocusTrail')),
    );

void main() {
  tearDown(() {
    UiLoop.debugEnableLoops = false;
    TvFocusable.fastFocusMoveWindow = const Duration(milliseconds: 280);
  });

  group('70X #12 焦点微光晕', () {
    testWidgets('聚焦项有微光晕，非聚焦项没有', (tester) async {
      await tester.pumpWidget(wrap());
      await tester.pump();

      expect(_haloOf(tester, 'A'), findsOneWidget, reason: 'A 聚焦 → 光晕');
      expect(_haloOf(tester, 'B'), findsNothing, reason: 'B 未聚焦无光晕');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(_haloOf(tester, 'B'), findsOneWidget);
      expect(_haloOf(tester, 'A'), findsNothing);
    });

    testWidgets('低调呼吸：光晕明暗随时间缓变（循环开启时）', (tester) async {
      UiLoop.debugEnableLoops = true;
      await tester.pumpWidget(wrap());
      await tester.pump();

      double glowAlpha(WidgetTester t) {
        final deco = t
            .widget<DecoratedBox>(find.byKey(const ValueKey('tvFocusHalo')))
            .decoration as BoxDecoration;
        return deco.boxShadow!.first.color.a;
      }

      final a0 = glowAlpha(tester);
      await tester.pump(const Duration(milliseconds: 450));
      final a1 = glowAlpha(tester);
      await tester.pump(const Duration(milliseconds: 450));
      final a2 = glowAlpha(tester);

      expect(a1, isNot(a0), reason: '呼吸 = 光晕明暗缓变');
      expect(a2, isNot(a1), reason: '循环呼吸持续');
    });

    testWidgets('循环动效禁用（测试/无障碍）时光晕静态但存在', (tester) async {
      await tester.pumpWidget(wrap());
      await tester.pump();

      final deco = tester
          .widget<DecoratedBox>(find.byKey(const ValueKey('tvFocusHalo')))
          .decoration as BoxDecoration;
      final a0 = deco.boxShadow!.first.color.a;
      await tester.pump(const Duration(milliseconds: 600));
      final deco2 = tester
          .widget<DecoratedBox>(find.byKey(const ValueKey('tvFocusHalo')))
          .decoration as BoxDecoration;
      expect(deco2.boxShadow!.first.color.a, a0, reason: '静态光晕（不呼吸）');
    });
  });

  group('70X #14 焦点环短光尾（快速移动残影）', () {
    testWidgets('快速移动：旧焦点留残影并数帧内淡出', (tester) async {
      await tester.pumpWidget(wrap());
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(_trailOf(tester, 'A'), findsOneWidget,
          reason: '快速移动后旧焦点留光尾残影');
      expect(_trailOf(tester, 'B'), findsNothing, reason: '新焦点本身无残影');

      // 残影有限帧淡出后消失（可正常 settle）
      await tester.pumpAndSettle();
      expect(_trailOf(tester, 'A'), findsNothing);
    });

    testWidgets('残影淡出是有限帧（1-3 帧量级，不挂循环）', (tester) async {
      await tester.pumpWidget(wrap());
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      // 逐帧推进：残影应在数帧内结束
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(_trailOf(tester, 'A'), findsNothing, reason: '≤4 帧内淡出完毕');
    });

    testWidgets('慢速移动（驻留超过阈值）不留光尾', (tester) async {
      TvFocusable.fastFocusMoveWindow = Duration.zero;
      await tester.pumpWidget(wrap());
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(_trailOf(tester, 'A'), findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('减少动画：光尾禁用', (tester) async {
      await tester.pumpWidget(wrap(disableAnimations: true));
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(_trailOf(tester, 'A'), findsNothing,
          reason: '减少动画时残影光尾静止');
      await tester.pumpAndSettle();
    });
  });
}

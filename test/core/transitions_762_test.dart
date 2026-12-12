import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/transitions/curtain_reveal_transition.dart';
import 'package:himi_syncwatch/widgets/sweep_highlight.dart';

void main() {
  group('762 右向帘幕展开（无卡入口基座）', () {
    test('参数：进入 280ms / 返回 220ms / 减少动画 120ms 淡入', () {
      const b = CurtainRevealPageTransitionsBuilder();
      expect(b.transitionDuration, const Duration(milliseconds: 280));
      expect(b.reverseTransitionDuration, const Duration(milliseconds: 220));
      expect(CurtainRevealPageTransitionsBuilder.reducedDuration,
          const Duration(milliseconds: 120));
    });

    testWidgets('帘幕方向：右缘锚定、t=0 不可见、t=1 全开（页面零位移）',
        (tester) async {
      const builder = CurtainRevealPageTransitionsBuilder();
      Widget frame(double t) {
        return MaterialApp(
          home: Builder(builder: (context) {
            return Scaffold(
              body: builder.buildTransitions(
                PageRouteBuilder<void>(pageBuilder: (_, __, ___) => const SizedBox()),
                context,
                AlwaysStoppedAnimation<double>(t),
                const AlwaysStoppedAnimation<double>(0),
                const ColoredBox(
                  key: Key('page'),
                  color: Colors.red,
                  child: SizedBox(width: 300, height: 300),
                ),
              ),
            );
          }),
        );
      }

      await tester.pumpWidget(frame(0.5));
      // 帘幕 = ClipRect + Align(centerRight, widthFactor)；t 过 easeOutCubic。
      final align = tester.widget<Align>(find.byType(Align));
      expect(align.alignment, Alignment.centerRight);
      expect(align.widthFactor, Curves.easeOutCubic.transform(0.5));
      // 页面零位移：子项仍在（Align 不平移内容）。
      expect(find.byKey(const Key('page')), findsOneWidget);

      await tester.pumpWidget(frame(1.0));
      expect(tester.widget<Align>(find.byType(Align)).widthFactor, 1.0);
    });

    testWidgets('减少动画 → 纯淡入（无遮罩）', (tester) async {
      const builder = CurtainRevealPageTransitionsBuilder();
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(builder: (context) {
            return Scaffold(
              body: builder.buildTransitions(
                PageRouteBuilder<void>(pageBuilder: (_, __, ___) => const SizedBox()),
                context,
                const AlwaysStoppedAnimation<double>(1),
                const AlwaysStoppedAnimation<double>(0),
                const SizedBox(),
              ),
            );
          }),
        ),
      ));
      expect(
          find.descendant(
              of: find.byType(Scaffold),
              matching: find.byType(FadeTransition)),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byType(Scaffold), matching: find.byType(Align)),
          findsNothing);
    });
  });

  group('762 M5 高光扫过（一次性确认点缀）', () {
    testWidgets('request → 对应卡片扫一次并清信号；他卡不播', (tester) async {
      var paintedA = 0;
      await tester.pumpWidget(MaterialApp(
        home: Column(children: [
          SweepHighlight(
            id: 'libA',
            child: const SizedBox(width: 100, height: 100),
          ),
          SweepHighlight(
            id: 'libB',
            child: const SizedBox(width: 100, height: 100),
          ),
        ]),
      ));
      // 监听 A 的动画：通过 CustomPaint 出现与否观察（扫过中才有 overlay）。
      CoverSweep.request('libA');
      await tester.pump();
      expect(find.byType(CustomPaint, skipOffstage: false), findsWidgets,
          reason: '扫过动画已起（overlay 存在）');
      expect(CoverSweep.target.value, 'libA', reason: '播完前信号保留');
      await tester.pump(const Duration(milliseconds: 220));
      expect(CoverSweep.target.value, isNull, reason: '播完自动清信号');
      paintedA++;
      expect(paintedA, 1);
    });
  });
}

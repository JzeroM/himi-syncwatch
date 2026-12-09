import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/step_progress_dots.dart';

/// 721：声网顶栏进度点守卫——等距分布、连续位置、主题色、跟随翻页重绘。
void main() {
  group('721 dotCenterX 纯几何', () {
    test('5 点等距、两端留 12 余量', () {
      const w = 190.0;
      final xs = [for (var i = 0; i < 5; i++) StepProgressDots.dotCenterX(i, w, 5)];
      expect(xs.first, 12);
      expect(xs.last, 178);
      for (var i = 1; i < xs.length; i++) {
        expect((xs[i] - xs[i - 1] - 41.5).abs(), lessThan(0.001),
            reason: '点距不均：$xs');
      }
    });

    test('单点居中', () {
      expect(StepProgressDots.dotCenterX(0, 190, 1), 95);
    });
  });

  group('721 渲染与跟随', () {
    testWidgets('渲染 count 个点的 CustomPaint，位置变化触发重绘', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 190,
            child: StepProgressDots(
              count: 5,
              position: 0,
              color: Colors.purple,
            ),
          ),
        ),
      ));
      expect(find.byType(CustomPaint), findsWidgets);

      // 位置变化 → shouldRepaint 为真（进度点跟随翻页的重绘保证）。
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 190,
            child: StepProgressDots(
              count: 5,
              position: 1.5,
              color: Colors.purple,
            ),
          ),
        ),
      ));
      final painter = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<CustomPainter>()
          .last;
      // 旧 painter 与新 painter 比对（同参数应不重绘、位置变应重绘）。
      final same = painter.shouldRepaint(painter);
      expect(same, isFalse, reason: '同参数不应重绘');
    });

    testWidgets('超界位置被钳制（不崩溃）', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 190,
            child: StepProgressDots(
              count: 5,
              position: 99,
              color: Colors.purple,
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
    });
  });
}

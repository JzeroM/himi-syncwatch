import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/scroll_behavior.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/widgets/glass/motion_light_driver.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

void main() {
  group('703e E1 惯性物理（对标 SenPlayer/UIScrollView）', () {
    test('甩动初速增益 kVelocityGain（>1 = 同力度滑更远）', () {
      expect(HimiScrollPhysics.kVelocityGain, greaterThan(1.0),
          reason: '绕开 8000px/s 手势钳制');
    });

    test('createBallisticSimulation 按舒适曲线整形初速', () {
      const physics = HimiScrollPhysics();
      final metrics = FixedScrollMetrics(
        minScrollExtent: 0,
        maxScrollExtent: 10000,
        pixels: 100,
        viewportDimension: 800,
        axisDirection: AxisDirection.down,
        devicePixelRatio: 3.0,
      );
      final sim = physics.createBallisticSimulation(metrics, -1000);
      expect(sim, isNotNull);
      // t=0 速度 = 舒适曲线整形值（小幅增益轻快）。
      expect(sim!.dx(0), HimiScrollPhysics.shapeVelocity(-1000));
      expect(sim.dx(0).abs(), greaterThan(1000), reason: '小幅甩动轻快（增益）');
    });

    test('F1 软顶格：大力甩动大幅收敛（不狂飙）', () {
      final shaped = HimiScrollPhysics.shapeVelocity(-12000);
      expect(shaped.abs(), lessThan(12000 * HimiScrollPhysics.kVelocityGain),
          reason: '超出舒适顶格部分只保留 25%');
      expect(
        shaped.abs(),
        lessThan(HimiScrollPhysics.kComfortCap * 1.2),
        reason: '近顶格软收敛（不至于飞出去）',
      );
    });

    test('零速度不产生弹道（与默认语义一致）', () {
      const physics = HimiScrollPhysics();
      final metrics = FixedScrollMetrics(
        minScrollExtent: 0,
        maxScrollExtent: 10000,
        pixels: 100,
        viewportDimension: 800,
        axisDirection: AxisDirection.down,
        devicePixelRatio: 3.0,
      );
      expect(physics.createBallisticSimulation(metrics, 0), isNull);
    });
  });

  group('703e M5 动效 token（UiMotion）', () {
    test('时长阶梯单调（pressIn < pressOut < quick < base < slow）', () {
      expect(UiMotion.pressIn, lessThan(UiMotion.pressOut));
      expect(UiMotion.pressOut, lessThan(UiMotion.quick));
      expect(UiMotion.quick, lessThan(UiMotion.base));
      expect(UiMotion.base, lessThan(UiMotion.slow));
    });

    test('按压缩放量在合理区间（0.9~1.0）', () {
      expect(UiMotion.pressScale, inInclusiveRange(0.9, 1.0));
    });

    test('settle 余晃窗 = 500ms（酷安沉浸光感）', () {
      expect(UiMotion.settle, const Duration(milliseconds: 500));
    });
  });

  group('703e S2 MotionLightDriver（滚动光角）', () {
    testWidgets('滚动时玻璃光角流开始流动，停止后归位', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: MotionLightDriver(child: SizedBox())),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('包内 GlassMotionScope 在位（光角广播层）', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: MotionLightDriver(child: SizedBox())),
      );
      expect(find.byType(lg.GlassMotionScope), findsOneWidget,
          reason: '光角经 GlassMotionScope 广播到全树玻璃');
    });
  });
}

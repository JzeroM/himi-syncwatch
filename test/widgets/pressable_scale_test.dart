import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/pressable_scale.dart';

Widget _host(
  Widget child, {
  bool disableAnimations = false,
  Key? key,
}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Scaffold(
        body: Center(
          child: PressableScale(
            key: key,
            onTap: () {},
            child: child,
          ),
        ),
      ),
    ),
  );
}

Transform _squashTransform(WidgetTester tester) =>
    tester.widget<Transform>(find.byKey(PressableScale.squashKey));

void main() {
  group('PressableScale 果冻按压（701）', () {
    testWidgets('按下缩到 0.97、松开回弹 1.0', (tester) async {
      await tester.pumpWidget(_host(const SizedBox(
        key: Key('target'),
        width: 60,
        height: 60,
        child: Text('按钮'),
      )));
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        1.0,
      );

      final gesture =
          await tester.startGesture(tester.getCenter(find.byKey(Key('target'))));
      await tester.pump(const Duration(milliseconds: 120));
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        0.97,
        reason: '按下缩到 pressedScale',
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        1.0,
        reason: '松开回弹到位',
      );
    });

    testWidgets('果冻形变：按下横向略伸、纵向略压（双轴微 squash）',
        (tester) async {
      await tester.pumpWidget(_host(const SizedBox(
        key: Key('target'),
        width: 60,
        height: 60,
        child: Text('按钮'),
      )));
      await tester.pumpAndSettle();

      final gesture =
          await tester.startGesture(tester.getCenter(find.byKey(Key('target'))));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 120));
      final m = _squashTransform(tester).transform;
      expect(m.storage[0], greaterThan(1.0), reason: '横向略伸');
      expect(m.storage[5], lessThan(1.0), reason: '纵向略压');
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('松开弹簧过冲回弹（果冻回弹：中途反向拉伸后归位）',
        (tester) async {
      await tester.pumpWidget(_host(const SizedBox(
        key: Key('target'),
        width: 60,
        height: 60,
        child: Text('按钮'),
      )));
      await tester.pumpAndSettle();

      final gesture =
          await tester.startGesture(tester.getCenter(find.byKey(Key('target'))));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 120));
      await gesture.up();
      await tester.pump();

      // 采样整个回弹过程：应出现 scaleX < 1 的过冲帧（反向拉伸）。
      var minScaleX = double.infinity;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        final sx = _squashTransform(tester).transform.storage[0];
        if (sx < minScaleX) minScaleX = sx;
      }
      expect(minScaleX, lessThan(1.0), reason: '弹簧过冲（短暂反向形变）');

      await tester.pumpAndSettle();
      expect(
        _squashTransform(tester).transform.storage[0],
        closeTo(1.0, 0.001),
        reason: '最终归位（弹簧收尾余量内）',
      );
    });

    testWidgets('squash 传 0：无形变零开销（不挂 Transform）', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PressableScale(
            squash: 0,
            onTap: () {},
            child: const SizedBox(
            key: Key('target'),
            width: 60,
            height: 60,
            child: Text('按钮'),
          ),
          ),
        ),
      ));
      final gesture =
          await tester.startGesture(tester.getCenter(find.byKey(Key('target'))));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.byKey(PressableScale.squashKey), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('减少动画：不缩放也无形变', (tester) async {
      await tester.pumpWidget(_host(
        const SizedBox(
            key: Key('target'),
            width: 60,
            height: 60,
            child: Text('按钮'),
          ),
        disableAnimations: true,
      ));
      final gesture =
          await tester.startGesture(tester.getCenter(find.byKey(Key('target'))));
      await tester.pump(const Duration(milliseconds: 220));
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        1.0,
      );
      expect(find.byKey(PressableScale.squashKey), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('enabled=false：无按压反馈', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PressableScale(
            enabled: false,
            onTap: () {},
            child: const SizedBox(
            key: Key('target'),
            width: 60,
            height: 60,
            child: Text('按钮'),
          ),
          ),
        ),
      ));
      final gesture =
          await tester.startGesture(tester.getCenter(find.byKey(Key('target'))));
      await tester.pump(const Duration(milliseconds: 220));
      expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
        1.0,
      );
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('回调：onTap / onLongPress / onSecondaryTap 均触发',
        (tester) async {
      var taps = 0;
      var longs = 0;
      var secondaries = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PressableScale(
            onTap: () => taps++,
            onLongPress: () => longs++,
            onSecondaryTap: () => secondaries++,
            child: const SizedBox(
            key: Key('target'),
            width: 60,
            height: 60,
            child: Text('按钮'),
          ),
          ),
        ),
      ));
      final target = find.byKey(Key('target'));

      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(taps, 1);

      await tester.longPress(target);
      await tester.pumpAndSettle();
      expect(longs, 1);

      await tester.tap(target, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      expect(secondaries, 1);
    });
  });
}

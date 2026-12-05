import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/shake.dart';

Widget _host(
  Widget Function(GlobalKey<ShakeWidgetState>) builder, {
  ShakeController? controller,
  bool disableAnimations = false,
}) {
  final key = GlobalKey<ShakeWidgetState>();
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Scaffold(
        body: Center(
          child: ShakeWidget(
            key: key,
            controller: controller ?? ShakeController(),
            child: builder(key),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('Shake 错误抖动（701）', () {
    testWidgets('构建：子项正常渲染、静置无位移', (tester) async {
      await tester.pumpWidget(_host((key) => const Text('输入框')));
      expect(find.text('输入框'), findsOneWidget);
      expect(find.byKey(ShakeWidget.transformKey), findsNothing);
    });

    testWidgets('shake() 触发左右轻抖、衰减收敛', (tester) async {
      late GlobalKey<ShakeWidgetState> shakeKey;
      await tester.pumpWidget(_host((key) {
        shakeKey = key;
        return const Text('输入框');
      }));

      shakeKey.currentState!.shake();
      await tester.pump(); // 动画 tick 0
      await tester.pump(const Duration(milliseconds: 50));
      final first =
          tester.widget<Transform>(find.byKey(ShakeWidget.transformKey));
      expect(first.transform.storage[12], isNot(0.0), reason: '触发后应有位移');

      // 采样一个来回：应出现左右两个方向（sin 振荡）。
      var sawRight = false;
      var sawLeft = false;
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        final t = find.byKey(ShakeWidget.transformKey);
        if (t.evaluate().isEmpty) continue;
        final dx = tester.widget<Transform>(t).transform.storage[12];
        if (dx > 0) sawRight = true;
        if (dx < 0) sawLeft = true;
      }
      expect(sawRight && sawLeft, isTrue, reason: '左右轻抖（方向交替）');

      await tester.pumpAndSettle();
      expect(find.byKey(ShakeWidget.transformKey), findsNothing,
          reason: '收敛后归位（无 Transform，零开销）');
    });

    testWidgets('值驱动：ShakeController.shake() 同样触发', (tester) async {
      final controller = ShakeController();
      var seq = -1;
      controller.addListener(() => seq = controller.value);
      await tester.pumpWidget(_host(
        (key) => const Text('卡片'),
        controller: controller,
      ));

      expect(controller.value, 0);
      controller.shake();
      expect(controller.value, 1, reason: '值驱动语义：每次自增');
      expect(seq, 1, reason: '监听者收到回调');

      await tester.pump(); // 动画 tick 0
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(ShakeWidget.transformKey), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('GlobalKey 扩展触发', (tester) async {
      late GlobalKey<ShakeWidgetState> shakeKey;
      await tester.pumpWidget(_host((key) {
        shakeKey = key;
        return const Text('卡片');
      }));
      shakeKey.shake(); // ShakeTrigger 扩展
      await tester.pump(); // 动画 tick 0
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(ShakeWidget.transformKey), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('减少动画：抖动被忽略', (tester) async {
      late GlobalKey<ShakeWidgetState> shakeKey;
      await tester.pumpWidget(_host((key) {
        shakeKey = key;
        return const Text('卡片');
      }, disableAnimations: true));
      shakeKey.currentState!.shake();
      await tester.pump(); // 动画 tick 0
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(ShakeWidget.transformKey), findsNothing);
      await tester.pumpAndSettle();
    });
  });
}

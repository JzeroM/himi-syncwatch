import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/rolling_digit.dart';

Widget _host(Widget child, {bool disableAnimations = false}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

Widget _intHost(int value, {bool disableAnimations = false}) => _host(
      RollingDigit(value: value, style: const TextStyle(fontSize: 24)),
      disableAnimations: disableAnimations,
    );

Widget _textHost(String value, {bool disableAnimations = false}) => _host(
      RollingDigitText(value: value, style: const TextStyle(fontSize: 24)),
      disableAnimations: disableAnimations,
    );

void main() {
  group('RollingDigit 数字滚轮（701）', () {
    testWidgets('构建：int 直接显示（含负号）', (tester) async {
      await tester.pumpWidget(_intHost(7));
      expect(find.text('7'), findsOneWidget);

      await tester.pumpWidget(_intHost(-5));
      await tester.pumpAndSettle();
      expect(find.text('-'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
    });

    testWidgets('值变化：上下滚轮翻动、落定后只显示新值', (tester) async {
      await tester.pumpWidget(_intHost(7));
      expect(find.text('7'), findsOneWidget);

      // 值变化触发翻滚：过渡中新旧字符同时在（滚轮两格）。
      await tester.pumpWidget(_intHost(8));
      await tester.pump();
      expect(find.text('7'), findsOneWidget, reason: '翻滚中：旧值滚出');
      expect(find.text('8'), findsOneWidget, reason: '翻滚中：新值滚入');

      await tester.pumpAndSettle();
      expect(find.text('7'), findsNothing);
      expect(find.text('8'), findsOneWidget);
    });

    testWidgets('进位位宽不抖（tabular 等宽槽位）', (tester) async {
      await tester.pumpWidget(_intHost(9));
      final oneSlot = tester.getSize(find.text('9'));
      await tester.pumpWidget(_intHost(10));
      await tester.pumpAndSettle();
      expect(find.text('9'), findsNothing);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      // 槽位等宽：数字位宽度与单字符时一致（不随字形宽度跳动）。
      expect(tester.getSize(find.text('1')).width, oneSlot.width);
    });

    testWidgets('字符串用法：RollingDigitText 逐字符翻滚', (tester) async {
      await tester.pumpWidget(_textHost('12:34'));
      expect(find.text(':'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);

      await tester.pumpWidget(_textHost('12:35'));
      await tester.pump();
      expect(find.text('4'), findsOneWidget, reason: '翻滚中：旧字符');
      expect(find.text('5'), findsOneWidget, reason: '翻滚中：新字符');

      await tester.pumpAndSettle();
      expect(find.text('4'), findsNothing);
      expect(find.text('5'), findsOneWidget);
      expect(find.text(':'), findsOneWidget);
    });

    testWidgets('减少动画：直接落位（无翻滚）', (tester) async {
      await tester.pumpWidget(_intHost(7, disableAnimations: true));
      await tester.pumpWidget(_intHost(8, disableAnimations: true));
      await tester.pump();
      expect(find.text('7'), findsNothing);
      expect(find.text('8'), findsOneWidget);
      await tester.pumpAndSettle();
    });
  });
}

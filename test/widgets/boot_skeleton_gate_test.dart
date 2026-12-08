import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/boot_skeleton_gate.dart';

void main() {
  tearDown(() {
    BootSkeletonGate.gateOverride = null;
  });

  testWidgets('门未启用（非 Windows）→ 真树立即可见，无骨架期',
      (tester) async {
    BootSkeletonGate.gateOverride = () => false;
    await tester.pumpWidget(
      const MaterialApp(
        home: BootSkeletonGate(child: Text('real-ui')),
      ),
    );
    expect(find.text('real-ui'), findsOneWidget);
  });

  testWidgets('门启用 → 首帧只出骨架（真树未挂），450ms 后揭示真树',
      (tester) async {
    BootSkeletonGate.gateOverride = () => true;
    await tester.pumpWidget(
      const MaterialApp(
        home: BootSkeletonGate(child: Text('real-ui')),
      ),
    );
    // 首帧：纯色骨架，真树不在。
    expect(find.text('real-ui'), findsNothing);
    expect(find.byType(ColoredBox), findsWidgets);

    // 等骨架期结束 → 真树挂载。
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('real-ui'), findsOneWidget);
  });

  testWidgets('骨架期内销毁 → 定时器被取消（无 pending timer 报错）',
      (tester) async {
    BootSkeletonGate.gateOverride = () => true;
    await tester.pumpWidget(
      const MaterialApp(
        home: BootSkeletonGate(child: Text('real-ui')),
      ),
    );
    // 未到 450ms 就整树销毁：dispose 必须 cancel 定时器。
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 1000));
  });
}

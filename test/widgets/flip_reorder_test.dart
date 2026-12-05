import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/flip_reorder.dart';

Widget _item(String id) => SizedBox(
      key: ValueKey(id),
      width: double.infinity,
      height: 40,
      child: Text(id),
    );

Widget _host(
  List<Widget> items, {
  bool disableAnimations = false,
  Duration duration = const Duration(milliseconds: 300),
}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Scaffold(
        body: FlipReorder(
          duration: duration,
          runSpacing: 8,
          children: items,
        ),
      ),
    ),
  );
}

/// 状态探针：initState 计数（验证重排不销毁重建）。
class _Probe extends StatefulWidget {
  const _Probe({super.key, required this.label});

  final String label;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  static final Map<String, int> initCount = {};

  @override
  void initState() {
    super.initState();
    initCount[widget.label] = (initCount[widget.label] ?? 0) + 1;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(width: double.infinity, height: 40, child: Text(widget.label));
  }
}

void main() {
  group('FlipReorder FLIP 平滑重排（701）', () {
    testWidgets('构建：子项按序排布', (tester) async {
      await tester.pumpWidget(_host([_item('A'), _item('B'), _item('C')]));
      await tester.pumpAndSettle();
      final a = tester.getTopLeft(find.text('A')).dy;
      final b = tester.getTopLeft(find.text('B')).dy;
      final c = tester.getTopLeft(find.text('C')).dy;
      expect(a, lessThan(b));
      expect(b, lessThan(c));
    });

    testWidgets('重排：同帧反演（无闪变）、平滑滑到新位置', (tester) async {
      await tester.pumpWidget(_host([_item('A'), _item('B'), _item('C')]));
      await tester.pumpAndSettle();

      // 重排：A 掉到最底下。
      await tester.pumpWidget(_host([_item('C'), _item('B'), _item('A')]));

      // 同一帧（新布局已生效）就应带着反演位移画回旧位置。
      final state = tester.state<FlipReorderState>(find.byType(FlipReorder));
      final vA = state.debugVisualOffsetOf(const ValueKey('A'));
      expect(vA, isNot(Offset.zero), reason: '重排帧即反演（无闪变帧）');
      expect(vA.dy, lessThan(0), reason: 'A 从顶到底：画回上方旧位置');

      await tester.pumpAndSettle();
      expect(state.debugVisualOffsetOf(const ValueKey('A')), Offset.zero,
          reason: '动画收敛到位');
      expect(
        tester.getTopLeft(find.text('A')).dy,
        greaterThan(tester.getTopLeft(find.text('C')).dy),
        reason: '落位后顺序正确',
      );
    });

    testWidgets('重排平滑移动而非闪变重建（State 全程保留）', (tester) async {
      _ProbeState.initCount.clear();
      await tester.pumpWidget(_host([
        const _Probe(key: ValueKey('A'), label: 'A'),
        const _Probe(key: ValueKey('B'), label: 'B'),
      ]));
      await tester.pumpAndSettle();
      expect(_ProbeState.initCount, {'A': 1, 'B': 1});

      await tester.pumpWidget(_host([
        const _Probe(key: ValueKey('B'), label: 'B'),
        const _Probe(key: ValueKey('A'), label: 'A'),
      ]));
      await tester.pumpAndSettle();

      expect(_ProbeState.initCount, {'A': 1, 'B': 1},
          reason: '重排后不重新 initState（同元素移动，非销毁重建）');
      expect(
        tester.getTopLeft(find.text('B')).dy,
        lessThan(tester.getTopLeft(find.text('A')).dy),
        reason: '顺序已变',
      );
    });

    testWidgets('减少动画：直接落位（无反演）', (tester) async {
      await tester.pumpWidget(_host([_item('A'), _item('B')],
          disableAnimations: true));
      await tester.pumpAndSettle();

      await tester.pumpWidget(_host([_item('B'), _item('A')],
          disableAnimations: true));
      await tester.pump();

      final state = tester.state<FlipReorderState>(find.byType(FlipReorder));
      expect(state.debugVisualOffsetOf(const ValueKey('A')), Offset.zero);
      expect(
        tester.getTopLeft(find.text('B')).dy,
        lessThan(tester.getTopLeft(find.text('A')).dy),
      );
      await tester.pumpAndSettle();
    });

    testWidgets('duration 为零：直接落位', (tester) async {
      await tester.pumpWidget(_host([_item('A'), _item('B')],
          duration: Duration.zero));
      await tester.pumpAndSettle();
      await tester.pumpWidget(_host([_item('B'), _item('A')],
          duration: Duration.zero));
      await tester.pump();
      final state = tester.state<FlipReorderState>(find.byType(FlipReorder));
      expect(state.debugVisualOffsetOf(const ValueKey('A')), Offset.zero);
      await tester.pumpAndSettle();
    });

    testWidgets('子项必须带 Key（assert 强制）', (tester) async {
      await tester.pumpWidget(_host([const Text('无 key 子项')]));
      expect(tester.takeException(), isA<AssertionError>());
    });
  });
}

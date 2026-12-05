import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_control_curtain.dart';

/// 11 玻璃幕布进出：控制层显隐 = 磨砂层自边缘滑入 + 透明度呼吸，
/// 隐藏反向；显隐时机由调用方 `visible` 决定，退场完成即整棵卸载。
class _CurtainHost extends StatefulWidget {
  const _CurtainHost({
    required this.edge,
    required this.tvMode,
    required this.initialVisible,
  });

  final PlayerCurtainEdge edge;
  final bool tvMode;
  final bool initialVisible;

  @override
  State<_CurtainHost> createState() => _CurtainHostState();
}

class _CurtainHostState extends State<_CurtainHost> {
  late bool visible = widget.initialVisible;

  void toggle() => setState(() => visible = !visible);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: PlayerControlCurtain(
                visible: visible,
                edge: widget.edge,
                tvMode: widget.tvMode,
                child: Container(
                  key: const ValueKey('curtainChild'),
                  height: 60,
                  color: Colors.black26,
                  alignment: Alignment.center,
                  child: const Text('bar'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

SlideTransition _slide(WidgetTester tester) => tester.widget<SlideTransition>(
      find.byKey(const ValueKey('playerCurtainSlide')),
    );

FadeTransition _fade(WidgetTester tester) => tester.widget<FadeTransition>(
      find.byKey(const ValueKey('playerCurtainFade')),
    );

Future<_CurtainHostState> _pump(
  WidgetTester tester, {
  required PlayerCurtainEdge edge,
  bool tvMode = false,
  bool initialVisible = true,
}) async {
  await tester.pumpWidget(_CurtainHost(
    edge: edge,
    tvMode: tvMode,
    initialVisible: initialVisible,
  ));
  return tester.state<_CurtainHostState>(find.byType(_CurtainHost));
}

void main() {
  group('滑入方向（顶栏自上 / 底栏自下 / 浮层自右）', () {
    testWidgets('顶栏：首帧自上方滑入 + 淡入，随后就位', (tester) async {
      await _pump(tester, edge: PlayerCurtainEdge.top);

      // 首帧：在位移途中（方向朝上 = dy < 0）且透明度未满
      expect(find.byKey(const ValueKey('curtainChild')), findsOneWidget);
      expect(_slide(tester).position.value.dy, lessThan(0));
      expect(_fade(tester).opacity.value, lessThan(1));

      await tester.pumpAndSettle();
      expect(_slide(tester).position.value, Offset.zero);
      expect(_fade(tester).opacity.value, 1);
    });

    testWidgets('底栏：自下方滑入（dy > 0）', (tester) async {
      await _pump(tester, edge: PlayerCurtainEdge.bottom);
      expect(_slide(tester).position.value.dy, greaterThan(0));
      await tester.pumpAndSettle();
      expect(_slide(tester).position.value, Offset.zero);
    });

    testWidgets('浮层：自右滑入（dx > 0）', (tester) async {
      await _pump(tester, edge: PlayerCurtainEdge.right);
      expect(_slide(tester).position.value.dx, greaterThan(0));
      await tester.pumpAndSettle();
      expect(_slide(tester).position.value, Offset.zero);
    });
  });

  group('隐藏反向 + 显隐时机不变', () {
    testWidgets('隐藏：反向滑出，退场期间仍在树上且不挡命中，播完卸载',
        (tester) async {
      final host = await _pump(tester, edge: PlayerCurtainEdge.top);
      await tester.pumpAndSettle();

      host.toggle();
      await tester.pump();
      // 退场中：子树还在（反向过渡），但整层 IgnorePointer 不吃手势
      expect(find.byKey(const ValueKey('curtainChild')), findsOneWidget);
      final ignoring = tester.widget<IgnorePointer>(
        find.descendant(
          of: find.byType(PlayerControlCurtain),
          matching: find.byType(IgnorePointer),
        ),
      );
      expect(ignoring.ignoring, isTrue, reason: '退场期间不得吞掉视频区手势');

      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('curtainChild')), findsNothing,
          reason: '退场完成整棵卸载，与旧硬切一致');
    });

    testWidgets('重新显示：再次自边缘滑入（可见性仍由 visible 决定）',
        (tester) async {
      final host = await _pump(tester, edge: PlayerCurtainEdge.bottom);
      await tester.pumpAndSettle();

      host.toggle();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('curtainChild')), findsNothing);

      host.toggle();
      await tester.pump();
      expect(_slide(tester).position.value.dy, greaterThan(0),
          reason: '再次显示走滑入过渡');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('curtainChild')), findsOneWidget);
    });

    testWidgets('从未显示：不渲染子树', (tester) async {
      await _pump(tester, edge: PlayerCurtainEdge.top, initialVisible: false);
      await tester.pump();
      expect(find.byKey(const ValueKey('curtainChild')), findsNothing);
    });
  });

  group('TV 动效幅度自动减弱', () {
    testWidgets('TV 滑移距离小于手机/桌面档', (tester) async {
      await _pump(tester, edge: PlayerCurtainEdge.bottom, tvMode: true);
      final tvOffset = _slide(tester).position.value.dy;
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_CurtainHost(
        edge: PlayerCurtainEdge.bottom,
        tvMode: false,
        initialVisible: true,
      ));
      final normalOffset = _slide(tester).position.value.dy;

      expect(tvOffset, greaterThan(0));
      expect(tvOffset, lessThan(normalOffset),
          reason: 'TV 档滑移约为手机/桌面一半');
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_seek_bar_fx.dart';

/// 13 进度条动效：a) 缓冲段流光（低开销 CustomPainter）；b) 拖动时间气泡
/// （放大跟随手指/鼠标，松开淡出）。既有拖动手感/命中测试不得被破坏——
/// 流光与气泡都走 IgnorePointer 覆盖层，滑杆本体布局（Stack passthrough）
/// 与改造前一致。

/// 与播放器同构的进度条组合（Slider + 流光/气泡覆盖层）。
class _SeekBarHost extends StatefulWidget {
  const _SeekBarHost();

  @override
  State<_SeekBarHost> createState() => _SeekBarHostState();
}

class _SeekBarHostState extends State<_SeekBarHost> {
  double value = 20;
  bool dragging = false;
  double dragValue = 20;
  double? lastChanged;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 400,
            height: 48,
            child: Stack(
              fit: StackFit.passthrough,
              clipBehavior: Clip.none,
              children: [
                Slider(
                  value: value,
                  max: 100,
                  onChangeStart: (v) => setState(() {
                    dragging = true;
                    dragValue = v;
                  }),
                  onChanged: (v) => setState(() {
                    lastChanged = v;
                    dragValue = v;
                  }),
                  onChangeEnd: (v) => setState(() => dragging = false),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: BufferedShimmerOverlay(
                      key: const ValueKey('shimmer'),
                      positionFraction: value / 100,
                      bufferedFraction: 0.8,
                    ),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: SeekDragBubble(
                      dragging: dragging,
                      valueMs: dragValue * 1000,
                      durationMs: 100000,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void main() {
  group('轨道几何（与 Slider 值→x 映射严格同轴）', () {
    test('trackRect 按 thumb/overlay 内缩、垂直居中', () {
      final rect = seekTrackRect(const Size(400, 48), trackHeight: 6);
      expect(rect.left, 14, reason: 'overlay 28/2 = thumb 16/2 取大者');
      expect(rect.right, 386);
      expect(rect.height, 6);
      expect(rect.top, 21);
    });

    test('seekFractionToDx 线性映射（t=0 → 轨左缘，t=1 → 轨右缘）', () {
      final rect = seekTrackRect(const Size(400, 48), trackHeight: 6);
      expect(seekFractionToDx(rect, 0), rect.left);
      expect(seekFractionToDx(rect, 1), rect.right);
      expect(seekFractionToDx(rect, 0.5), closeTo(200, 0.001));
      expect(seekFractionToDx(rect, -1), rect.left, reason: '越界钳制');
      expect(seekFractionToDx(rect, 2), rect.right, reason: '越界钳制');
    });
  });

  group('13a 缓冲段流光', () {
    testWidgets('有缓冲领先量：渲染流光 painter，动画 tick 只重绘不重建',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 48,
            child: BufferedShimmerOverlay(
              key: ValueKey('shimmer'),
              positionFraction: 0.2,
              bufferedFraction: 0.6,
            ),
          ),
        ),
      ));

      final paints = find.descendant(
        of: find.byKey(const ValueKey('shimmer')),
        matching: find.byType(CustomPaint),
      );
      expect(paints, findsOneWidget, reason: '缓冲段有流光');
      final before = tester.widget<CustomPaint>(paints);

      // 若干帧推进不抛错，且动画帧不重建 widget（低开销：painter 绑定
      // 动画 Listenable 只重绘，mpv 播放中不掉帧的前提）
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(paints, findsOneWidget);
      expect(identical(tester.widget<CustomPaint>(paints), before), isTrue,
          reason: '动画 tick 不重建子树，只触发 painter 重绘');
    });

    testWidgets('无缓冲领先量：不渲染流光（动画停走、零开销）', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 48,
            child: BufferedShimmerOverlay(
              key: ValueKey('shimmer'),
              positionFraction: 0.6,
              bufferedFraction: 0.6,
            ),
          ),
        ),
      ));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('shimmer')),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
    });
  });

  group('13b 拖动时间气泡', () {
    testWidgets('拖动中放大浮现并跟随手指位置，数值取拖动值', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 48,
            child: SeekDragBubble(
              dragging: true,
              valueMs: 65000,
              durationMs: 100000,
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('01:05'), findsOneWidget, reason: '气泡显示拖动时刻');
      // 0.65 比例 → x = 14 + 0.65 * 372 = 255.8（与 thumb 同轴）
      final dx = tester.getCenter(find.text('01:05')).dx;
      expect(dx, closeTo(255.8, 1.5), reason: '气泡中心跟随手指 x');
    });

    testWidgets('松开淡出：退场期间仍在（渐隐），播完卸载', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 48,
            child: SeekDragBubble(
              dragging: true,
              valueMs: 10000,
              durationMs: 100000,
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('00:10'), findsOneWidget);

      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 48,
            child: SeekDragBubble(
              dragging: false,
              valueMs: 10000,
              durationMs: 100000,
            ),
          ),
        ),
      ));
      // 松开后淡出（~200ms）：短时间内仍在渐隐
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('00:10'), findsOneWidget, reason: '松开淡出而非硬切');
      await tester.pumpAndSettle();
      expect(find.text('00:10'), findsNothing, reason: '淡出完成卸载');
    });
  });

  group('既有拖动手感/命中不被覆盖层破坏', () {
    testWidgets('流光/气泡覆盖层不挡滑杆命中：拖动照常回调', (tester) async {
        final state = await _pumpSeekBar(tester);
      // 注意：不 pumpAndSettle——流光是 repeat 动画，只按帧推进
      await tester.pump(const Duration(milliseconds: 250));

      await tester.drag(find.byType(Slider), const Offset(120, 0));
      await tester.pump(const Duration(milliseconds: 250));

      expect(state.lastChanged, isNotNull, reason: '拖动仍到达 Slider');
      expect(state.lastChanged!, greaterThan(20), reason: '拖动推进数值');
      expect(find.text('00:20'), findsNothing);
    });
  });
}

Future<_SeekBarHostState> _pumpSeekBar(WidgetTester tester) async {
  await tester.pumpWidget(const _SeekBarHost());
  return tester.state<_SeekBarHostState>(find.byType(_SeekBarHost));
}

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/widgets/window_title_bar.dart';

/// 780：标题栏 hover 白条根治守卫。
///
/// 真机回归：hover 窗口三钮 0.6s 后冒出**白条**，并把相邻按钮顶到最左
/// （布局错位）。根因 = Material `Tooltip`：Flutter 3.47 的 Tooltip 在
/// visible 时给子树换层（`RawTooltip`/`OverlayPortal.overlayChildLayoutBuilder`），
/// 暗主题浮层是白底（`white@0.9`），叠加 hover `AnimatedScale` 的 Transform
/// 定位链 → 浮层错位 + 按钮行被顶乱。
///
/// 守卫：
/// 1. 三钮**不渲染 Tooltip**（可访问性用 Semantics label）；
/// 2. 不用 AnimatedScale/Transform（按下反馈 = 底色加深）；
/// 3. RepaintBoundary 隔离（按钮行 + 单钮 + 玻璃臂）；
/// 4. hover 各按钮后按钮坐标**零位移**（布局锁）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    WindowControls.supportedOverride = () => true;
    WindowControls.frameless.value = true;
  });

  tearDown(() {
    WindowControls.supportedOverride = null;
    WindowControls.frameless.value = false;
    WindowControls.isFocused.value = true;
    WindowControls.isMaximized.value = false;
    WindowControls.onCloseTap = null;
  });

  group('780 白条根治（结构）', () {
    test('window_title_bar 不再用 Tooltip / AnimatedScale', () {
      final src = File('lib/widgets/window_title_bar.dart').readAsStringSync();
      expect(src, isNot(contains('Tooltip(')),
          reason: 'Tooltip = 白条真凶（换树 + 白底浮层 + 定位链）');
      expect(src, isNot(contains('AnimatedScale(')),
          reason: 'Transform 进浮层定位链是错位温床');
      expect(src, contains('Semantics('), reason: '可访问性 label 保留');
      expect(src, contains('RepaintBoundary'),
          reason: '按钮行/单钮重绘隔离');
    });

    test('⌐ 玻璃臂 RepaintBoundary 隔离（与按钮 hover 重绘分层）', () {
      final src =
          File('lib/widgets/glass/connected_title_glass.dart').readAsStringSync();
      expect(src, contains('RepaintBoundary'));
    });
  });

  group('780 白条根治（hover 布局锁）', () {
    Future<void> pumpBar(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Stack(children: [
            Positioned(
              top: 0,
              right: 0,
              child: WindowControlButtons(
                key: const ValueKey('windowControlButtons'),
              ),
            ),
          ]),
        ),
      ));
      await tester.pump();
    }

    Map<String, Offset> positions(WidgetTester tester) => {
          'min': tester.getTopLeft(find.byKey(const ValueKey('windowCaptionMinimize'))),
          'max': tester.getTopLeft(find.byKey(const ValueKey('windowCaptionMaximize'))),
          'close': tester.getTopLeft(find.byKey(const ValueKey('windowCaptionClose'))),
        };

    testWidgets('hover 各按钮：无 Tooltip 浮层、坐标零位移', (tester) async {
      await pumpBar(tester);
      expect(find.byType(Tooltip), findsNothing);

      final before = positions(tester);
      // 单一 mouse 指针贯穿全程（多个 addPointer 会撞 pointer id 断言）。
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: Offset.zero);
      for (final key in [
        'windowCaptionClose',
        'windowCaptionMaximize',
        'windowCaptionMinimize',
      ]) {
        await gesture.moveTo(tester.getCenter(find.byKey(ValueKey(key))));
        await tester.pump();
        // 过原 Tooltip 的 600ms 等待窗（若有人把 Tooltip 加回来，这里会现形）。
        await tester.pump(const Duration(milliseconds: 700));
        expect(find.byType(Tooltip), findsNothing,
            reason: 'hover $key 后不得出现 Tooltip 浮层（白条）');
        final after = positions(tester);
        expect(after, before,
            reason: 'hover $key 后按钮不得位移（白条顶布局回归）');
        await gesture.moveTo(Offset.zero);
        await tester.pump(const Duration(milliseconds: 200));
      }
    });

    testWidgets('三钮按下反馈 = 底色加深（无缩放）', (tester) async {
      await pumpBar(tester);
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: Offset.zero);
      final closeCenter = tester.getCenter(find.byKey(const ValueKey('windowCaptionClose')));
      await gesture.moveTo(closeCenter);
      await tester.pump();
      await gesture.down(closeCenter);
      await tester.pump(const Duration(milliseconds: 200));

      BoxDecoration decorationOf() {
        final container = tester.widget<Container>(
          find
              .descendant(
                of: find.byKey(const ValueKey('windowCaptionClose')),
                matching: find.byType(Container),
              )
              .first,
        );
        return container.decoration! as BoxDecoration;
      }

      final pressed = decorationOf();
      await gesture.up();
      await gesture.moveTo(Offset.zero);
      await tester.pump(const Duration(milliseconds: 200));
      final idle = decorationOf();
      expect(pressed.color, isNot(idle.color), reason: '按下应有底色反馈');
    });
  });
}

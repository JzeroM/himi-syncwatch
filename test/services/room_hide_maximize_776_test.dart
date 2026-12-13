import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/widgets/window_title_bar.dart';

/// 776：房间内**隐藏**最大化按钮（用户拍板「去掉最大化意思是隐藏」）。
///
/// 语义边界（钉死）：
/// - 只隐藏自绘三钮里的最大化，不改原生样式位、不拦双击/贴边；
/// - 房间进出切换显隐（进房 true / 退房 false）；
/// - 669 旧做法摘 `WS_MAXIMIZEBOX` 会让 `IsZoomed` 失效，禁止回退。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => WindowControls.maximizeButtonHidden.value = false);

  group('776 最大化按钮隐藏', () {
    testWidgets('房间态隐藏最大化、最小化/关闭保留', (tester) async {
      WindowControls.maximizeButtonHidden.value = false;
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Center(child: WindowControlButtons())),
      ));
      expect(find.byTooltip('最大化'), findsOneWidget);
      expect(find.byTooltip('最小化'), findsOneWidget);
      expect(find.byTooltip('关闭'), findsOneWidget);

      WindowControls.maximizeButtonHidden.value = true;
      await tester.pumpAndSettle();
      expect(find.byTooltip('最大化'), findsNothing, reason: '房间内隐藏');
      expect(find.byTooltip('还原'), findsNothing);
      expect(find.byTooltip('最小化'), findsOneWidget);
      expect(find.byTooltip('关闭'), findsOneWidget);
    });

    testWidgets('退房恢复显示', (tester) async {
      WindowControls.maximizeButtonHidden.value = true;
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Center(child: WindowControlButtons())),
      ));
      expect(find.byTooltip('最大化'), findsNothing);
      WindowControls.maximizeButtonHidden.value = false;
      await tester.pumpAndSettle();
      expect(find.byTooltip('最大化'), findsOneWidget);
    });

    test('房间进出接线（进房 true / 退房 false）', () {
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(screen, contains('setMaximizeButtonHidden(true)'),
          reason: '进房隐藏最大化');
      expect(screen, contains('setMaximizeButtonHidden(false)'),
          reason: '退房恢复');
    });

    test('只隐藏、不拦（禁止原生闸回退）', () {
      final ctrl =
          File('lib/services/window_controls.dart').readAsStringSync();
      expect(ctrl, isNot(contains('setMaximizeBlocked')),
          reason: '原生闸方案已弃用（只隐藏）');
      // 双击标题条 / 贴边最大化不受影响：toggleMaximize 无前置判断。
      final toggle = ctrl.substring(
          ctrl.indexOf('static Future<void> toggleMaximize'));
      expect(toggle.split(';').first, isNot(contains('value')),
          reason: 'toggleMaximize 不得被闸/判断拦住');
    });
  });
}

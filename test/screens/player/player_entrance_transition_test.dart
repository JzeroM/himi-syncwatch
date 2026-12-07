import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_entrance_transition.dart';

/// 9-动效 / 706：播放器入场——**纯淡入**（去掉缩放；CRT 特效由路由层承担）。
class _EntranceHost extends StatelessWidget {
  const _EntranceHost({required this.tvMode});

  final bool tvMode;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: PlayerEntranceTransition(
        tvMode: tvMode,
        child: const Scaffold(body: Center(child: Text('player'))),
      ),
    );
  }
}

FadeTransition _fade(WidgetTester tester) => tester.widget<FadeTransition>(
      find.byKey(const ValueKey('playerEntranceFade')),
    );

void main() {
  group('706 纯淡入（去缩放）', () {
    testWidgets('淡入期间 opacity < 1，就位后 = 1', (tester) async {
      await tester.pumpWidget(const _EntranceHost(tvMode: false));

      expect(find.text('player'), findsOneWidget);
      expect(_fade(tester).opacity.value, lessThan(1), reason: '首帧淡入途中');

      await tester.pumpAndSettle();
      expect(_fade(tester).opacity.value, 1);
    });

    testWidgets('不再有缩放层（ScaleTransition 已删除）', (tester) async {
      await tester.pumpWidget(const _EntranceHost(tvMode: false));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('playerEntranceScale')), findsNothing,
          reason: '706 拍板：缩放与路由转场叠加不好看，已移除');
    });

    testWidgets('TV 模式同样纯淡入（无缩放分支）', (tester) async {
      await tester.pumpWidget(const _EntranceHost(tvMode: true));
      await tester.pumpAndSettle();
      // MaterialApp 默认页转场自带 ScaleTransition（框架行为）——改为断言
      // 组件源码层面不再引入缩放（706 去缩放的硬约束）。
      final src = File(
              'lib/screens/player/widgets/player_entrance_transition.dart')
          .readAsStringSync();
      expect(src.contains('ScaleTransition'), isFalse,
          reason: '706：入场组件不得再挂缩放');
      expect(_fade(tester).opacity.value, 1);
    });

    test('淡入时长 220ms', () {
      expect(PlayerEntranceTransition.fadeDuration,
          const Duration(milliseconds: 220));
    });
  });
}

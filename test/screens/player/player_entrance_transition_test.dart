import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_entrance_transition.dart';

/// 9-动效：播放器入场转场——缩放淡入（0.92→1.0 + 淡入，~250ms），
/// 纯播放器侧实现；TV 动效幅度自动减弱。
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

ScaleTransition _scale(WidgetTester tester) => tester.widget<ScaleTransition>(
      find.byKey(const ValueKey('playerEntranceScale')),
    );

FadeTransition _fade(WidgetTester tester) => tester.widget<FadeTransition>(
      find.byKey(const ValueKey('playerEntranceFade')),
    );

void main() {
  group('缩放淡入（0.92→1.0 + 淡入，~250ms）', () {
    testWidgets('首帧缩放/透明度 < 1，就位后均为 1', (tester) async {
      await tester.pumpWidget(const _EntranceHost(tvMode: false));

      // 首帧：0.92 起步、淡入途中
      expect(find.text('player'), findsOneWidget, reason: '转场期间页面在树上');
      expect(_scale(tester).scale.value, lessThan(1));
      expect(_fade(tester).opacity.value, lessThan(1));

      // ~250ms 收尾
      await tester.pump(const Duration(milliseconds: 120));
      expect(_scale(tester).scale.value, lessThan(1), reason: '途中未就位');
      await tester.pumpAndSettle();
      expect(_scale(tester).scale.value, 1);
      expect(_fade(tester).opacity.value, 1);
    });

    testWidgets('起始缩放为 0.92（非 TV）', (tester) async {
      await tester.pumpWidget(const _EntranceHost(tvMode: false));
      // Tween begin 即首帧值（forward 自 0 起跑）
      expect(_scale(tester).scale.value, closeTo(0.92, 0.02));
    });
  });

  group('TV 动效幅度自动减弱', () {
    testWidgets('TV 起始缩放更接近 1（0.97 档）', (tester) async {
      await tester.pumpWidget(const _EntranceHost(tvMode: true));
      expect(_scale(tester).scale.value, closeTo(0.97, 0.02));
      expect(_scale(tester).scale.value, greaterThan(0.92),
          reason: 'TV 缩放幅度小于手机/桌面档');
      await tester.pumpAndSettle();
      expect(_scale(tester).scale.value, 1);
    });
  });
}

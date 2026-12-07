import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/transitions/crt_transition.dart';
import 'package:himi_syncwatch/core/transitions/depth_push_transition.dart';

/// 706：转场守卫——景深推移参数 / CRT 老电视分段 / 减少动画降级。
void main() {
  group('景深推移（全平台）', () {
    test('参数：进入 320ms / 返回 260ms / 新页 0.94→1 / 旧页 1→1.06', () {
      const b = DepthPushPageTransitionsBuilder();
      expect(b.transitionDuration, const Duration(milliseconds: 320));
      expect(b.reverseTransitionDuration, const Duration(milliseconds: 260));
      expect(DepthPushPageTransitionsBuilder.enterBeginScale, 0.94);
      expect(DepthPushPageTransitionsBuilder.previousEndScale, 1.06);
      expect(DepthPushPageTransitionsBuilder.previousEndOpacity, 0.72);
    });

    testWidgets('新页首帧缩放 < 1、旧页不位移（只缩放+压暗）', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Text('page')),
      ));
      late final PageRouteBuilder<void> route;
      route = PageRouteBuilder<void>(
        pageBuilder: (_, __, ___) => const Scaffold(body: Text('next')),
        transitionDuration: const Duration(milliseconds: 320),
        transitionsBuilder: (context, animation, secondary, child) =>
            const DepthPushPageTransitionsBuilder()
                .buildTransitions(route, context, animation, secondary, child),
      );
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(route);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      // 新页在转场中缩放（< 1），且没有任何水平位移。
      // 景深分支 = AnimatedBuilder（转场自建），其内必须有缩放 < 1 的 Transform。
      final animBuilders = find.byType(AnimatedBuilder);
      expect(animBuilders, findsWidgets, reason: '景深用 AnimatedBuilder 驱动');
      final transforms = tester
          .widgetList<Transform>(find.descendant(
            of: find.byType(Opacity),
            matching: find.byType(Transform),
          ))
          .where((t) => t.transform.storage[0] < 0.999)
          .toList();
      expect(transforms, isNotEmpty, reason: '景深缩放已生效');
      for (final t in transforms) {
        expect(t.transform.storage[12], 0,
            reason: '景深推移不做水平位移（消重叠感的根因约束）');
      }
      await tester.pumpAndSettle();
    });

    testWidgets('减少动画 → 纯淡入（无缩放）', (tester) async {
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: const MaterialApp(home: Scaffold(body: Text('x'))),
      ));
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      late final PageRouteBuilder<void> route2;
      route2 = PageRouteBuilder<void>(
        pageBuilder: (_, __, ___) => const Scaffold(body: Text('y')),
        transitionDuration: const Duration(milliseconds: 320),
        transitionsBuilder: (context, animation, secondary, child) =>
            const DepthPushPageTransitionsBuilder()
                .buildTransitions(route2, context, animation, secondary, child),
      );
      nav.push(route2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      // 减少动画：转场 builder 直接返回 FadeTransition（不含
      // Opacity→Transform→Transform 景深链）。用 route 关闭后残留的
      // 子树结构判定：景深分支独有的 Opacity（带 key 之外）不应出现
      // 在该路由内容之下——这里直接校验 builder 产物类型。
      final builder = const DepthPushPageTransitionsBuilder();
      final built = builder.buildTransitions<void>(
        route2,
        tester.element(find.byType(Scaffold).first),
        const AlwaysStoppedAnimation<double>(0.5),
        const AlwaysStoppedAnimation<double>(0),
        const SizedBox(),
      );
      expect(built, isA<FadeTransition>(),
          reason: '减少动画 → 纯淡入（FadeTransition），不是 AnimatedBuilder 景深链');
      await tester.pumpAndSettle();
    });
  });

  group('CRT 老电视（仅播放器）', () {
    test('时长：开机 520ms / 关机 380ms / 减少动画 120ms', () {
      expect(CrtTransition.openDuration, const Duration(milliseconds: 520));
      expect(CrtTransition.closeDuration, const Duration(milliseconds: 380));
      expect(CrtTransition.reducedDuration, const Duration(milliseconds: 120));
    });

    testWidgets('开机：首帧无画面（只亮线）→ 播完画面全幅且有亮线痕迹', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: CrtTransition.open(
          child: ColoredBox(color: Colors.blue, child: Text('video')),
        ),
      ));
      await tester.pump();
      // 首帧：scaleY = 0 → 只渲染黑底 + 亮点
      expect(find.byKey(const ValueKey('crtScanLine')), findsOneWidget,
          reason: '开机必须有白光条');
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('crtScanLine')), findsOneWidget,
          reason: '亮线阶段仍在');
      await tester.pumpAndSettle();
      // 播完：画面可见
      expect(find.text('video'), findsOneWidget);
    });

    testWidgets('关机：末帧只剩黑，白光收灭', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: CrtTransition.close(
          child: ColoredBox(color: Colors.blue, child: Text('video')),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      // 压扁/聚线段：光条存在
      expect(find.byKey(const ValueKey('crtScanLine')), findsOneWidget);
      await tester.pumpAndSettle();
      // 播完：画面已完全收起到黑底（scaleY=0 → 只有黑）
      expect(find.text('video'), findsNothing,
          reason: '关机终态画面收成一条线后消失');
    });

    testWidgets('减少动画 → 纯淡入（无白光条）', (tester) async {
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: const MaterialApp(
          home: CrtTransition.open(
            child: ColoredBox(color: Colors.blue, child: Text('video')),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byKey(const ValueKey('crtScanLine')), findsNothing,
          reason: '减少动画时不闪光条');
      await tester.pumpAndSettle();
      expect(find.text('video'), findsOneWidget);
    });
  });
}

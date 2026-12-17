import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:himi_syncwatch/core/no_barrier_page.dart';
import 'package:himi_syncwatch/core/page_transitions.dart';
import 'package:himi_syncwatch/core/transitions/cover_slide_transition.dart';

/// 806：单人 Qt 播放（隐身播放页）两个真机问题的回归锁：
/// 1. 803 iOS 滑动推入的 1/3 视差把下方详情页推左（「变形，右边空一块」）
/// 2. ESC 只弹掉隐身播放页，要按两次才回首页
void main() {
  group('806 透明播放页压栈不驱动下层视差（变形根治）', () {
    testWidgets('_NoBarrierPageRoute.canTransitionFrom 恒 false（框架钩子）',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      final context = tester.element(find.byType(SizedBox).first);
      final route = const NoBarrierPage<void>(
        opaque: false,
        child: SizedBox.shrink(),
      ).createRoute(context) as TransitionRoute<void>;
      final other = MaterialPageRoute<void>(
        builder: (_) => const SizedBox.shrink(),
      );
      // 803 的 iOS 滑动推入用 secondaryAnimation 做被覆盖页的 1/3 视差；
      // 透明零尺寸播放页若不关掉这个钩子，会把详情页整体推左（真机截图）。
      expect(route.canTransitionFrom(other), isFalse,
          reason: '透明页压栈不得驱动下层转场（否则详情页被推左 1/3）');
      // 反向保持：普通页面之间依旧联动（803 手感不回退）。
      expect(other.canTransitionFrom(other), isTrue);
    });

    testWidgets('普通 PageRoute 详情页被透明播放页覆盖后零位移（真机复现）',
        (tester) async {
      // 真机链路：详情页是 go_router 的 CustomTransitionPage（纯 PageRoute，
      // canTransitionTo 默认 true）→ 透明播放页压栈会驱动它的 1/3 视差。
      // MaterialApp.home 是 MaterialPageRoute（canTransitionTo 只认
      // Material 页），所以必须用纯 PageRoute 才能复现。
      final navKey = GlobalKey<NavigatorState>();
      late BuildContext detailCtx;
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navKey,
        initialRoute: '/detail',
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          transitionDuration: const Duration(milliseconds: 340),
          pageBuilder: (c, _, __) => Builder(builder: (ctx) {
            detailCtx = ctx;
            return const Scaffold(body: SizedBox.expand());
          }),
          transitionsBuilder: (c, a, s, child) =>
              CoverSlidePageTransitionsBuilder.build(c, a, s, child),
        ),
      ));
      final detailRoute = ModalRoute.of(detailCtx)!;
      final nav = navKey.currentState!;
      nav.push(
        const NoBarrierPage<void>(
          opaque: false,
          child: SizedBox.shrink(),
        ).createRoute(nav.context),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // 修复前：secondary=1 → 详情页被左移 1/3（截图里的「右边空一块」）。
      expect(detailRoute.secondaryAnimation?.value ?? 0, 0,
          reason: '透明播放页不得驱动详情页转场');
      final offsets = tester
          .widgetList<SlideTransition>(find.byType(SlideTransition))
          .map((st) => st.position.value)
          .toList();
      expect(offsets, isNotEmpty);
      for (final o in offsets) {
        expect(o, Offset.zero, reason: '详情页零位移（修复前为 -1/3）');
      }
      await tester.pumpAndSettle();
    });

    testWidgets('807 纯覆盖：普通页面 push 时被覆盖页也零位移', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navKey,
        theme: ThemeData(pageTransitionsTheme: buildHimiPageTransitions()),
        home: const Scaffold(body: SizedBox.expand()),
      ));

      navKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: SizedBox.expand()),
        ),
      );
      // 动画中段：被覆盖页应当有横向后撤。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final offsets = tester
          .widgetList<SlideTransition>(find.byType(SlideTransition))
          .map((st) => st.position.value)
          .toList();
      expect(offsets.any((o) => o.dx < 0), isFalse,
          reason: '807 纯覆盖：被覆盖页零位移（不再有 1/3 视差）');
      await tester.pumpAndSettle();
    });
  });

  group('806 隐身播放页 ESC 一次退两层（Pattern 验证）', () {
    testWidgets('maybePop 被 PopScope(canPop:false) 拦截后连弹两层', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navKey,
        home: const Scaffold(body: SizedBox.expand(key: Key('home'))),
      ));
      final nav = navKey.currentState!;

      // 详情页
      nav.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: SizedBox.expand(key: Key('detail'))),
      ));
      await tester.pumpAndSettle();
      expect(nav.canPop(), isTrue);

      // 隐身播放页（与 PlayerScreen._qtUiHidden 分支同构）
      nav.push(NoBarrierPage<void>(
        opaque: false,
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            nav.pop();
            if (nav.canPop()) nav.pop();
          },
          child: const SizedBox.shrink(),
        ),
      ).createRoute(nav.context));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detail')), findsOneWidget);

      // ESC（全局热键走 routerKey.maybePop）→ 一次退到首页
      await nav.maybePop();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home')), findsOneWidget,
          reason: '一次返回应直接回到首页（播放页 + 详情页一起弹掉）');
      expect(find.byKey(const Key('detail')), findsNothing);
    });
  });

  group('806 隐身播放页 ESC 一次退首页（源码契约）', () {
    final screen =
        File('lib/screens/player/player_screen.dart').readAsStringSync();

    test('隐身分支包 PopScope(canPop:false) 并连弹两层', () {
      final idx = screen.indexOf('if (_qtUiHidden) {');
      expect(idx, greaterThan(0));
      final block = screen.substring(idx, idx + 1400);
      expect(block, contains('PopScope('));
      expect(block, contains('canPop: false'));
      expect(block, contains('_popPastHiddenPlayer()'));
      // 帮助方法：先弹播放页、再弹详情页
      final helper = screen.indexOf('void _popPastHiddenPlayer()');
      expect(helper, greaterThan(0));
      final helperBody = screen.substring(helper, helper + 700);
      expect(helperBody, contains('nav.pop()'));
      expect('nav.pop()'.allMatches(helperBody).length, 2,
          reason: '一次返回连弹「播放页 + 详情页」两层');
    });

    test('Qt 播放窗不跟着关（会话已交接时不 closeQtPlayer）', () {
      final idx = screen.indexOf('if (_qtUiHidden && !_qtHandedOver)');
      expect(idx, greaterThan(0),
          reason: '只在前置未交接时关 Qt；已交接 = 播放窗继续播放');
    });
  });
}

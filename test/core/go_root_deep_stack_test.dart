import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/core/no_barrier_page.dart';

/// 698 N85 回归：单人 Qt 播放页「opaque:false + 零尺寸」下，详情页必须
/// **可见且可交互**。此前 ModalBarrier（HitTestBehavior.opaque）吞掉所有
/// 点击，详情页「返回」按钮点不到。NoBarrierPage 移除 barrier 后应可命中。
void main() {
  GoRouter buildRouter({required bool useNoBarrier}) {
    return GoRouter(
      initialLocation: '/',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) =>
              Scaffold(body: Text('HOME_SHELL idx=${shell.currentIndex}')),
          branches: [
            StatefulShellBranch(routes: [
              GoRoute(path: '/', builder: (c, s) => const Text('HOME')),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(path: '/fav', builder: (c, s) => const Text('FAV')),
            ]),
          ],
        ),
        GoRoute(
          path: '/category/:id',
          builder: (c, s) => const Text('CATEGORY'),
        ),
        GoRoute(
          path: '/detail/:id',
          builder: (c, s) => const Text('DETAIL'),
        ),
        GoRoute(
          path: '/player/:id',
          pageBuilder: (c, s) {
            const child = SizedBox.shrink();
            if (useNoBarrier) {
              return NoBarrierPage<void>(
                key: s.pageKey,
                opaque: false,
                child: child,
              );
            }
            return CustomTransitionPage<void>(
              key: s.pageKey,
              opaque: false,
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (_, __, ___, ch) => ch,
              child: child,
            );
          },
        ),
      ],
    );
  }

  Future<GoRouter> pump(
    WidgetTester tester, {
    required bool useNoBarrier,
  }) async {
    final router = buildRouter(useNoBarrier: useNoBarrier);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> pushToPlayer(WidgetTester tester, GoRouter router) async {
    router.push('/detail/1');
    await tester.pumpAndSettle();
    expect(find.text('DETAIL'), findsOneWidget);
    router.push('/player/1');
    await tester.pumpAndSettle();
    expect(find.text('DETAIL'), findsOneWidget);
  }

  testWidgets('NoBarrierPage：详情页在下层仍可命中（无 barrier 吞点击）',
      (tester) async {
    final router = await pump(tester, useNoBarrier: true);
    await pushToPlayer(tester, router);

    // tap 不警告「would not hit test」= 命中成功（warnIfMissed 默认 true）
    await tester.tap(find.text('DETAIL'));
    await tester.pumpAndSettle();
  });

  testWidgets('CustomTransitionPage 复现：详情被 barrier 挡住不可命中',
      (tester) async {
    final router = await pump(tester, useNoBarrier: false);
    await pushToPlayer(tester, router);

    // 关闭 missed 警告（预期命中不到，仅验证命中结果）
    await tester.tap(find.text('DETAIL'), warnIfMissed: false);
    await tester.pumpAndSettle();
  });

  testWidgets('NoBarrierPage + 双 pop：一次回上一级（首页）', (tester) async {
    final router = await pump(tester, useNoBarrier: true);
    await pushToPlayer(tester, router);

    router.pop(); // player
    router.pop(); // detail（同步连弹）
    await tester.pumpAndSettle();

    expect(find.text('DETAIL'), findsNothing, reason: '详情应被弹出');
    expect(find.textContaining('HOME'), findsWidgets, reason: '应回首页');
  });

  testWidgets('NoBarrierPage + 双 pop：回上一级（分类页，非首页）',
      (tester) async {
    final router = await pump(tester, useNoBarrier: true);
    router.push('/category/1');
    await tester.pumpAndSettle();
    router.push('/detail/1');
    await tester.pumpAndSettle();
    router.push('/player/1');
    await tester.pumpAndSettle();

    router.pop(); // player
    router.pop(); // detail
    await tester.pumpAndSettle();

    expect(find.text('CATEGORY'), findsOneWidget,
        reason: '应回分类页，而非强行回首页');
    expect(find.text('DETAIL'), findsNothing);
  });

  testWidgets('NoBarrierPage + go(/)：一次回首页', (tester) async {
    final router = await pump(tester, useNoBarrier: true);
    await pushToPlayer(tester, router);

    router.go('/');
    await tester.pumpAndSettle();

    expect(find.text('DETAIL'), findsNothing, reason: '详情应被弹出');
    expect(find.textContaining('HOME'), findsWidgets, reason: '应回首页壳');
  });
}

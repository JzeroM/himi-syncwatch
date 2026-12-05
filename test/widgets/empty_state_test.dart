import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/widgets/empty_state.dart';

Widget _host(Widget child, {bool disableAnimations = false}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  tearDown(() => UiLoop.debugEnableLoops = false);

  testWidgets('渲染图标 + 标题 + 副文案 + 引导按钮，按钮触发回调', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(_host(
      EmptyStateWidget(
        icon: Icons.inbox_outlined,
        title: '暂无内容',
        subtitle: '媒体库为空，或内容尚未同步',
        actionLabel: '刷新',
        actionKey: const Key('emptyAction'),
        onAction: () => tapped++,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.inbox_outlined), findsOneWidget);
    expect(find.text('暂无内容'), findsOneWidget);
    expect(find.text('媒体库为空，或内容尚未同步'), findsOneWidget);
    expect(find.byKey(const Key('emptyAction')), findsOneWidget);

    await tester.tap(find.byKey(const Key('emptyAction')));
    await tester.pump();
    expect(tapped, 1);
  });

  testWidgets('无 actionLabel 不渲染按钮；空副文案不渲染', (tester) async {
    await tester.pumpWidget(_host(
      EmptyStateWidget(icon: Icons.dns, title: '暂无服务器', subtitle: ''),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(ElevatedButton), findsNothing);
    expect(find.text('暂无服务器'), findsOneWidget);
    // 空串副文案不产生空白 Text
    expect(
      find.descendant(
        of: find.byType(EmptyStateWidget),
        matching: find.text(''),
      ),
      findsNothing,
    );
  });

  testWidgets('默认（循环动效禁用）可正常 pumpAndSettle', (tester) async {
    await tester.pumpWidget(_host(
      EmptyStateWidget(icon: Icons.inbox_outlined, title: '空'),
    ));
    // 循环动效在 widget 测试环境静止——settle 立即收敛（不会挂无限动画）
    await tester.pumpAndSettle();
    expect(find.byType(EmptyStateWidget), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('#12 漂浮循环：开启时图标轻微上下漂浮', (tester) async {
    UiLoop.debugEnableLoops = true;
    await tester.pumpWidget(_host(
      EmptyStateWidget(icon: Icons.inbox_outlined, title: '空'),
    ));
    await tester.pump();

    final iconFinder = find.byIcon(Icons.inbox_outlined);
    final y0 = tester.getTopLeft(iconFinder).dy;
    await tester.pump(const Duration(milliseconds: 400));
    final y1 = tester.getTopLeft(iconFinder).dy;
    await tester.pump(const Duration(milliseconds: 400));
    final y2 = tester.getTopLeft(iconFinder).dy;

    // 漂浮幅度轻微（±3px 量级）且位置在动
    expect((y1 - y0).abs(), greaterThan(0.2), reason: '图标应随时间漂浮');
    expect((y2 - y1).abs(), greaterThan(0.2), reason: '循环持续漂浮');
    expect((y1 - y0).abs(), lessThan(6), reason: '漂浮幅度轻微');
  });

  testWidgets('#12 停用动画无障碍：图标静止', (tester) async {
    UiLoop.debugEnableLoops = true;
    await tester.pumpWidget(_host(
      EmptyStateWidget(icon: Icons.inbox_outlined, title: '空'),
      disableAnimations: true,
    ));
    await tester.pump();

    final iconFinder = find.byIcon(Icons.inbox_outlined);
    final y0 = tester.getTopLeft(iconFinder).dy;
    await tester.pump(const Duration(milliseconds: 500));
    final y1 = tester.getTopLeft(iconFinder).dy;

    expect(y1, y0, reason: '减少动画时漂浮循环必须静止');
  });

  testWidgets('float: false 强制静止', (tester) async {
    UiLoop.debugEnableLoops = true;
    await tester.pumpWidget(_host(
      EmptyStateWidget(icon: Icons.inbox_outlined, title: '空', float: false),
    ));
    await tester.pump();

    final iconFinder = find.byIcon(Icons.inbox_outlined);
    final y0 = tester.getTopLeft(iconFinder).dy;
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.getTopLeft(iconFinder).dy, y0);
  });
}

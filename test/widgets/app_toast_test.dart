import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/widgets/app_toast.dart';

void main() {
  Future<void> pumpHost(WidgetTester tester, VoidCallback onTap) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showAppToast(context, '测试提示',
                    duration: const Duration(seconds: 2)),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('居中显示、无 SnackBar 底、文本可见', (tester) async {
    await pumpHost(tester, () {});
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const ValueKey('appToast')), findsOneWidget);
    expect(find.text('测试提示'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing, reason: '不再是底部 SnackBar');

    // 屏幕正中（默认测试窗口 800×600）
    final center = tester.getCenter(find.byKey(const ValueKey('appToast')));
    expect(center.dx, closeTo(400, 1), reason: '水平居中');
    expect(center.dy, closeTo(300, 1), reason: '垂直居中');
  });

  testWidgets('duration 后自动淡出移除', (tester) async {
    await pumpHost(tester, () {});
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('appToast')), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('appToast')), findsNothing);
  });

  testWidgets('连续调用只保留最新一条', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(builder: (context) {
            ctx = context;
            return const SizedBox.expand();
          }),
        ),
      ),
    );
    showAppToast(ctx, '第一条');
    await tester.pump();
    showAppToast(ctx, '第二条');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('第一条'), findsNothing);
    expect(find.text('第二条'), findsOneWidget);
    expect(find.byKey(const ValueKey('appToast')), findsOneWidget);
  });

  // ═══════════════════════════════════════════════════════════
  // 70X #2：玻璃化 + ✓/✗/⚠ 分级图标（向后兼容：旧调用零改动）
  // ═══════════════════════════════════════════════════════════

  Future<BuildContext> pumpHostCtx(WidgetTester tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(builder: (context) {
            ctx = context;
            return const SizedBox.expand();
          }),
        ),
      ),
    );
    return ctx;
  }

  group('70X #2 玻璃化', () {
    testWidgets('玻璃胶囊外壳（磨砂 + 胶囊圆角 + 高光描边）', (tester) async {
      final ctx = await pumpHostCtx(tester);
      showAppToast(ctx, '玻璃提示');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final pill = find.byKey(const ValueKey('appToast'));
      expect(pill, findsOneWidget);
      expect(
        find.descendant(of: pill, matching: find.byType(BackdropFilter)),
        findsOneWidget,
        reason: '玻璃质感 = 磨砂滤镜',
      );
      final clip = tester.widget<ClipRRect>(
        find.descendant(of: pill, matching: find.byType(ClipRRect)),
      );
      expect(
        clip.borderRadius,
        BorderRadius.circular(UiTokens.radiusPill),
        reason: '胶囊圆角',
      );
    });

    testWidgets('level 显式：✓ 成功 / ✗ 失败 / ⚠ 警告分级图标', (tester) async {
      final ctx = await pumpHostCtx(tester);

      showAppToast(ctx, '保存成功', level: AppToastLevel.success);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      expect(find.byIcon(Icons.cancel_outlined), findsNothing);

      showAppToast(ctx, '播放失败', level: AppToastLevel.error);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byIcon(Icons.cancel_outlined), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsNothing);

      showAppToast(ctx, '请稍后重试', level: AppToastLevel.warning);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    testWidgets('未传 level：按文案自动推断分级', (tester) async {
      final ctx = await pumpHostCtx(tester);

      showAppToast(ctx, '操作失败，请检查网络');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byIcon(Icons.cancel_outlined), findsOneWidget);

      showAppToast(ctx, '已保存到相册');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);

      showAppToast(ctx, '请先填写 App ID');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    testWidgets('中性信息不带图标（旧观感不变）', (tester) async {
      final ctx = await pumpHostCtx(tester);
      showAppToast(ctx, '测试提示');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(Icon), findsNothing, reason: '中性信息保持纯文字');
    });

    testWidgets('AppToast 门面：show / success / error 可用', (tester) async {
      final ctx = await pumpHostCtx(tester);

      AppToast.success(ctx, '操作成功');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('操作成功'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);

      AppToast.error(ctx, '网络异常');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('网络异常'), findsOneWidget);
      expect(find.byIcon(Icons.cancel_outlined), findsOneWidget);

      AppToast.show(ctx, '普通提示');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('普通提示'), findsOneWidget);
    });

    testWidgets('入场为轻微上滑 + 淡入（SlideTransition 包裹）', (tester) async {
      final ctx = await pumpHostCtx(tester);
      showAppToast(ctx, '上滑入场');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('appToast')),
          matching: find.byType(SlideTransition),
        ),
        findsOneWidget,
      );
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/glass/glass_context_menu.dart';

import '../helpers/test_fakes.dart';

Widget _host(List<GlassMenuAction> actions) {
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith((ref) => FakeSettingsNotifier()),
    ],
  );
  addTearDown(container.dispose);
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showGlassContextMenu(
                context,
                anchor: const Rect.fromLTWH(80, 120, 100, 120),
                actions: actions,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('70X #8 菜单分组 + 危险操作', () {
    testWidgets('dividerBefore 插入分组隔断线；首项不画', (tester) async {
      await tester.pumpWidget(_host([
        GlassMenuAction(icon: Icons.favorite_border, label: '收藏', onTap: () {}),
        GlassMenuAction(
          icon: Icons.visibility_outlined,
          label: '标记已观看',
          onTap: () {},
        ),
        GlassMenuAction(
          icon: Icons.delete_outline,
          label: '移除历史',
          destructive: true,
          dividerBefore: true,
          onTap: () {},
        ),
      ]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(GlassMenuDivider), findsOneWidget,
          reason: '只在「移除历史」上方画一条分组隔断线');
    });

    testWidgets('首项即使 dividerBefore 也不画线', (tester) async {
      await tester.pumpWidget(_host([
        GlassMenuAction(
          icon: Icons.delete_outline,
          label: '清空',
          destructive: true,
          dividerBefore: true,
          onTap: () {},
        ),
        GlassMenuAction(icon: Icons.favorite_border, label: '收藏', onTap: () {}),
      ]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(GlassMenuDivider), findsNothing,
          reason: '首项上方无处可分组');
    });

    testWidgets('危险项红色系：红字 + 红图标 + 红色微底', (tester) async {
      await tester.pumpWidget(_host([
        GlassMenuAction(icon: Icons.favorite_border, label: '收藏', onTap: () {}),
        GlassMenuAction(
          icon: Icons.delete_outline,
          label: '移除历史',
          destructive: true,
          dividerBefore: true,
          onTap: () {},
        ),
      ]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final dangerText = tester.widget<Text>(find.text('移除历史'));
      expect(dangerText.style?.color, UiTokens.dangerColor, reason: '危险红字');
      final dangerIcon = tester.widget<Icon>(find.byIcon(Icons.delete_outline));
      expect(dangerIcon.color, UiTokens.dangerColor, reason: '危险红图标');

      final tints = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .where((w) =>
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).color == UiTokens.dangerTint)
          .toList();
      expect(tints.length, 1, reason: '危险项红色微底');
    });

    testWidgets('常规项白字、无红底', (tester) async {
      await tester.pumpWidget(_host([
        GlassMenuAction(icon: Icons.favorite_border, label: '收藏', onTap: () {}),
      ]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final text = tester.widget<Text>(find.text('收藏'));
      expect(text.style?.color, Colors.white);
      final tints = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .where((w) =>
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).color == UiTokens.dangerTint)
          .toList();
      expect(tints, isEmpty);
    });

    testWidgets('分组菜单点危险项仍执行并关闭', (tester) async {
      var fired = 0;
      await tester.pumpWidget(_host([
        GlassMenuAction(icon: Icons.favorite_border, label: '收藏', onTap: () {}),
        GlassMenuAction(
          icon: Icons.delete_outline,
          label: '移除历史',
          destructive: true,
          dividerBefore: true,
          onTap: () => fired++,
        ),
      ]));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('移除历史'));
      await tester.pumpAndSettle();
      expect(fired, 1);
      expect(find.text('移除历史'), findsNothing, reason: '选择后菜单关闭');
    });
  });
}

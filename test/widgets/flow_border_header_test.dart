import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/flow_border_header.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';

import '../helpers/test_fakes.dart';

/// 707：流光边框玻璃卡头守卫。
void main() {
  Widget wrap(Widget child, {bool reduce = false}) => ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => FakeSettingsNotifier()),
        ],
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: MaterialApp(
            home: Scaffold(body: SafeArea(child: child)),
          ),
        ),
      );

  testWidgets('徽章 + 标题 + 副标题 + 操作钮齐全', (tester) async {
    await tester.pumpWidget(wrap(FlowBorderHeaderCard(
      title: '收藏',
      subtitle: '电影 3 · 电视剧 3',
      icon: Icons.favorite,
      actions: [
        FlowBorderAction(
          key: const ValueKey('act1'),
          icon: Icons.search,
          tooltip: '搜索',
          onPressed: () {},
        ),
      ],
    )));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('电影 3 · 电视剧 3'), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget, reason: '徽章图标');
    expect(find.byKey(const ValueKey('act1')), findsOneWidget);
    expect(find.byType(FlowBorderPainterProbe), findsNothing);
  });

  testWidgets('无副标题（TMDB / 设置）→ 不渲染副标题行', (tester) async {
    await tester.pumpWidget(wrap(const FlowBorderHeaderCard(
      title: '设置',
      icon: Icons.settings_outlined,
    )));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('设置'), findsOneWidget);
    expect(find.textContaining('·'), findsNothing);
  });

  testWidgets('子页：传 onBack 才显示返回钮', (tester) async {
    var backed = false;
    await tester.pumpWidget(wrap(FlowBorderHeaderCard(
      title: '分类',
      icon: Icons.video_library,
      onBack: () => backed = true,
    )));
    await tester.pump(const Duration(milliseconds: 50));

    final backPng = find.byWidgetPredicate(
        (w) => w is TintableIcon && w.fallback == Icons.arrow_back);
    expect(backPng, findsOneWidget, reason: '返回钮用自绘 back PNG');
    await tester.tap(backPng);
    expect(backed, isTrue);
  });

  testWidgets('tab 页：不传 onBack → 无返回钮', (tester) async {
    await tester.pumpWidget(wrap(const FlowBorderHeaderCard(
      title: '收藏',
      icon: Icons.favorite,
    )));
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      find.byWidgetPredicate(
          (w) => w is TintableIcon && w.fallback == Icons.arrow_back),
      findsNothing,
    );
  });

  testWidgets('流光周期 6s；减少动画时不循环（静态）', (tester) async {
    expect(FlowBorderHeaderCard.glowPeriod,
        const Duration(milliseconds: 6000));

    // 减少动画：pump 数帧后不应当因动画而一直需要 settle。
    await tester.pumpWidget(wrap(
      const FlowBorderHeaderCard(title: '收藏', icon: Icons.favorite),
      reduce: true,
    ));
    await tester.pumpAndSettle();
    expect(find.text('收藏'), findsOneWidget);
  });

  test('FlowBorderAppBar preferredSize 容纳徽章+副标题', () {
    const bar = FlowBorderAppBar(title: 'x', subtitle: 'y');
    expect(bar.preferredSize.height, greaterThanOrEqualTo(88),
        reason: '48 徽章 + 内外距，高度不足会 RenderFlex 溢出');
  });
}

/// 占位类型（保证 unused import 不触发，同时表达「画布内无探针组件」）。
class FlowBorderPainterProbe extends StatelessWidget {
  const FlowBorderPainterProbe({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox();
}
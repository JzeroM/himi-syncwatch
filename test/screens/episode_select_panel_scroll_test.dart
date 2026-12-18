import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/episode_info.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/player/widgets/episode_select_panel.dart';
import 'package:himi_syncwatch/screens/player/widgets/selector_side_panel.dart';

import '../helpers/test_fakes.dart';

/// 816 回归：选集面板打开时**必须把当前集滚进视口**。
///
/// 旧实现用硬编码 `_cardStride = 196` 估算行高，而真实行高随面板宽度
/// 变化（缩略图 16:9 自适应宽）：面板 260/280 时偏低 581/300px（卡被
/// 推到视口上方外），320 时偏高 262px（卡被推到视口下方外）。
/// iPhone 横屏屏宽 667–844 → 面板 280–320 → 用户看到「面板打开停在
/// 中间，看不到当前集」。
Widget _host(Widget child) {
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => FakeSettingsNotifier(const AppSettings()),
      ),
    ],
  );
  addTearDown(container.dispose);
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(home: Scaffold(body: child)),
  );
}

List<EpisodeInfo> _episodes(int n) => List.generate(
      n,
      (i) => EpisodeInfo(
        id: 'e$i',
        name: '第 ${i + 1} 集',
        season: 1,
        number: i + 1,
        seriesName: 'S',
      ),
    );

Widget _panel({
  required int count,
  required int currentIndex,
  required double height,
}) =>
    Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: 300,
        height: height,
        child: SelectorSidePanel(
          title: '选集',
          child: EpisodeSelectPanel(
            episodes: _episodes(count),
            currentIndex: currentIndex,
            onEpisodeSelected: (_) {},
          ),
        ),
      ),
    );

void main() {
  // 面板宽 = (屏宽 × 0.42).clamp(260, 320)：覆盖「偏低 / 碰巧准 / 偏高」
  // 三档（260 与 320 是偏差最大的两端）。
  for (final panelWidth in [260.0, 280.0, 300.0, 320.0]) {
    // 390 ≈ iPhone 横屏可见区；744 ≈ 竖屏（面板更高）。
    for (final panelHeight in [390.0, 744.0]) {
      testWidgets(
          '面板 ${panelWidth.toInt()}×${panelHeight.toInt()}：打开即定位到当前集（完整可见）',
          (tester) async {
        await tester.pumpWidget(_host(SizedBox(
          width: panelWidth,
          height: panelHeight,
          child: SelectorSidePanel(
            title: '选集',
            child: EpisodeSelectPanel(
              episodes: _episodes(40),
              currentIndex: 25,
              onEpisodeSelected: (_) {},
            ),
          ),
        )));
        await tester.pumpAndSettle();

        final listRect = tester.getRect(find.byType(ListView));
        final card = find.byKey(const Key('playerEpisodeCard_25'));
        expect(card, findsOneWidget,
            reason: '当前集卡必须已构建（在视口内）');
        final cardRect = tester.getRect(card);
        expect(cardRect.top, greaterThanOrEqualTo(listRect.top - 0.5),
            reason: '当前集卡不能超出视口上方');
        expect(cardRect.bottom, lessThanOrEqualTo(listRect.bottom + 0.5),
            reason: '当前集卡不能超出视口下方');
      });
    }
  }

  testWidgets('当前集为首集时不滚动（offset 0）', (tester) async {
    await tester.pumpWidget(_host(_panel(count: 40, currentIndex: 0, height: 390)));
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(find.byType(Scrollable).first)
        .position.pixels, 0);
  });

  testWidgets('末尾集同样滚进视口（夹在 maxScrollExtent 内）', (tester) async {
    await tester.pumpWidget(_host(_panel(count: 40, currentIndex: 39, height: 390)));
    await tester.pumpAndSettle();
    final listRect = tester.getRect(find.byType(ListView));
    final cardRect =
        tester.getRect(find.byKey(const Key('playerEpisodeCard_39')));
    expect(cardRect.top, greaterThanOrEqualTo(listRect.top - 0.5));
    expect(cardRect.bottom, lessThanOrEqualTo(listRect.bottom + 0.5));
  });

  testWidgets('currentIndex 变化后面板跟随重新居中（面板复用时切集）',
      (tester) async {
    Widget build(int current) => _host(_panel(
        count: 40, currentIndex: current, height: 390));

    await tester.pumpWidget(build(1));
    await tester.pumpAndSettle();
    final before = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;

    // 复用同一棵子树（同 key 类型 → 只走 didUpdateWidget）。
    await tester.pumpWidget(build(30));
    await tester.pumpAndSettle();

    final after = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    expect(after, greaterThan(before + 100),
        reason: '切到第 31 集后列表必须跟随下滚（不再是打开时那次定位）');

    final listRect = tester.getRect(find.byType(ListView));
    final cardRect =
        tester.getRect(find.byKey(const Key('playerEpisodeCard_30')));
    expect(cardRect.top, greaterThanOrEqualTo(listRect.top - 0.5),
        reason: '切集后应自动跟随到新的当前集');
    expect(cardRect.bottom, lessThanOrEqualTo(listRect.bottom + 0.5));
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';

import '../helpers/test_fakes.dart';

Widget _wrap(Widget child) => ProviderScope(
      overrides: [
        embyServiceProvider.overrideWith((ref) => FakeEmbyService()),
        settingsProvider.overrideWith((ref) => FakeSettingsNotifier()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(width: 122, child: child),
          ),
        ),
      ),
    );

MediaItem _item({String? year = '2026', double? communityRating = 8.5}) =>
    MediaItem(
      id: 'm1',
      name: '测试影片',
      type: 'Movie',
      posterUrl: '',
      year: year,
      communityRating: communityRating,
    );

/// 找包裹 [text] 的胶囊徽章 Container。
Finder _badgeOf(String text) => find.ancestor(
      of: find.text(text),
      matching: find.byType(Container),
    );

void main() {
  group('70X #4 海报徽章', () {
    // 706：年份改纯文字副标题（用户拍板「不要胶囊」），评分仍为胶囊徽章。
    testWidgets('评分徽章仍为半透明圆角胶囊；年份为纯文字（无胶囊）',
        (tester) async {
      await tester.pumpWidget(_wrap(PosterCard(item: _item(), width: 122)));
      await tester.pumpAndSettle();

      final badge = tester.widget<Container>(_badgeOf('8.5'));
      final deco = badge.decoration! as BoxDecoration;
      expect(deco.borderRadius, BorderRadius.circular(UiTokens.radiusPill),
          reason: '评分徽章保持胶囊');
      expect(deco.color!.a, lessThan(1.0), reason: '半透明底');

      // 年份不应再被带底色的胶囊 Container 包裹。
      final yearContainers = find.ancestor(
        of: find.text('2026'),
        matching: find.byType(Container),
      );
      for (final e in yearContainers.evaluate()) {
        final d = (e.widget as Container).decoration;
        expect(d is BoxDecoration && d.color != null, isFalse,
            reason: '706：年份不要胶囊（纯文字）');
      }
    });

    testWidgets('内容为空不显示徽章（有值才显示）', (tester) async {
      await tester.pumpWidget(_wrap(PosterCard(
        item: _item(year: '', communityRating: null),
        width: 122,
      )));
      await tester.pumpAndSettle();

      expect(find.text('2026'), findsNothing);
      expect(find.byIcon(Icons.star), findsNothing);
      expect(find.text(''), findsNothing, reason: '空串不产生空徽章');
    });

    // 706：pop-in 仍作用于胶囊徽章（评分）；年份已不走徽章。
    testWidgets('评分徽章出现时 spring pop-in（缩放 + 轻微过冲）', (tester) async {
      await tester.pumpWidget(_wrap(PosterCard(item: _item(), width: 122)));

      final before = tester.getRect(find.text('8.5'));
      await tester.pumpAndSettle();
      final after = tester.getRect(find.text('8.5'));

      expect(after.height, greaterThan(before.height),
          reason: '徽章从小放大（pop-in）');
      expect(before.height / after.height, closeTo(0.55, 0.06),
          reason: '初始缩放约 0.55');
    });

    testWidgets('pop-in 动画为有限时长（可正常 settle）', (tester) async {
      await tester.pumpWidget(_wrap(PosterCard(item: _item(), width: 122)));
      // 无限循环会卡 settle——徽章入场必须是有限动画
      await tester.pumpAndSettle();
      expect(find.text('8.5'), findsOneWidget);
    });
  });

  group('70X #10 选中态统一（主题色描边 + 勾角标）', () {
    testWidgets('selected: true 渲染主题色描边 + 勾角标', (tester) async {
      await tester.pumpWidget(_wrap(PosterCard(
        item: _item(),
        width: 122,
        selected: true,
      )));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_rounded), findsOneWidget,
          reason: '勾角标');
      // 描边：2px 主题色边框 DecoratedBox
      final bordered = tester.widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .where((w) {
        final d = w.decoration;
        return d is BoxDecoration &&
            d.border != null &&
            d.border!.top.width == UiTokens.selectedBorderWidth;
      }).toList();
      expect(bordered.length, 1, reason: '统一选中描边只出现一处');
    });

    testWidgets('未选中无勾角标、无选中描边', (tester) async {
      await tester.pumpWidget(_wrap(PosterCard(item: _item(), width: 122)));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_rounded), findsNothing);
      final bordered = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .where((w) =>
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).border?.top.width ==
                  UiTokens.selectedBorderWidth)
          .toList();
      expect(bordered, isEmpty);
    });

    testWidgets('勾角标用主题色', (tester) async {
      await tester.pumpWidget(_wrap(PosterCard(
        item: _item(),
        width: 122,
        selected: true,
      )));
      await tester.pumpAndSettle();

      final context = tester.element(find.byType(PosterCard));
      final primary = Theme.of(context).colorScheme.primary;
      final badge = tester.widget<Container>(
        find.ancestor(
          of: find.byIcon(Icons.check_rounded),
          matching: find.byType(Container),
        ),
      );
      expect((badge.decoration! as BoxDecoration).color, primary);
    });
  });
}

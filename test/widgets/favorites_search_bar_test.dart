import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import 'package:himi_syncwatch/widgets/favorites_search_bar.dart';

/// 721：收藏页票券形搜索条守卫。
///
/// - 形状：圆角矩形左右垂直居中挖半圆缺口（[TicketClipper]，设计稿
///   v17 实测几何）——`Path.contains` 锁形，缺口/圆角回潮即红
/// - 行为：点「搜索」/回车才触发、空词不触发（拍板）
void main() {
  group('721 TicketClipper 票券形几何', () {
    final clipper = const TicketClipper();
    const size = Size(300, 40);

    test('左缺口处不含点、上下方含（半圆缺口真的挖开了）', () {
      final path = clipper.getClip(size);
      // 左边缘垂直居中 = 缺口圆心，半径 7.5 → 缺口内点不含。
      expect(path.contains(const Offset(1, 20)), isFalse,
          reason: '左缺口没挖开——票券形没了');
      expect(path.contains(const Offset(6, 20)), isFalse);
      // 缺口上下方（同 x，避开圆角区 y∈[7.2,32.8]）应含。
      expect(path.contains(const Offset(1, 10)), isTrue);
      expect(path.contains(const Offset(1, 30)), isTrue);
    });

    test('右缺口对称挖开', () {
      final path = clipper.getClip(size);
      expect(path.contains(const Offset(299, 20)), isFalse);
      expect(path.contains(const Offset(294, 20)), isFalse);
      expect(path.contains(const Offset(299, 10)), isTrue);
      expect(path.contains(const Offset(299, 30)), isTrue);
    });

    test('中心与中段含、四角被圆角切掉', () {
      final path = clipper.getClip(size);
      expect(path.contains(const Offset(150, 20)), isTrue);
      expect(path.contains(const Offset(50, 20)), isTrue);
      expect(path.contains(Offset.zero), isFalse,
          reason: '圆角被切——左上角不该含');
      expect(path.contains(const Offset(300, 0)), isFalse);
    });

    test('框高常量与设计稿标尺一致（40）', () {
      expect(TicketClipper.height, 40);
    });
  });

  group('721 搜索条交互（点搜索/回车才跳，空词不跳）', () {
    Future<void> pumpBar(WidgetTester tester, ValueChanged<String> onSearch) {
      return tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 340,
              child: FavoritesSearchBar(
                accent: const Color(0xFF86E3D6),
                onSearch: onSearch,
              ),
            ),
          ),
        ),
      ));
    }

    testWidgets('点「搜索」按钮触发 onSearch（携带关键词）', (tester) async {
      final calls = <String>[];
      await pumpBar(tester, calls.add);
      await tester.enterText(
          find.byKey(const ValueKey('favoritesSearchField')), '  功夫  ');
      await tester.tap(find.byKey(const ValueKey('favoritesSearchButton')));
      expect(calls, ['功夫'], reason: '关键词应 trim 后回调');
    });

    testWidgets('回车同样触发', (tester) async {
      final calls = <String>[];
      await pumpBar(tester, calls.add);
      await tester.enterText(
          find.byKey(const ValueKey('favoritesSearchField')), '钢琴');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      expect(calls, ['钢琴']);
    });

    testWidgets('空词不触发（拍板）', (tester) async {
      final calls = <String>[];
      await pumpBar(tester, calls.add);
      await tester.enterText(
          find.byKey(const ValueKey('favoritesSearchField')), '   ');
      await tester.tap(find.byKey(const ValueKey('favoritesSearchButton')));
      await tester.testTextInput.receiveAction(TextInputAction.search);
      expect(calls, isEmpty);
    });

    testWidgets('835 亮色：高不透明浅白底 + 清晰描边 + 深色文字（看清）', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: Brightness.light),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 340,
              child: FavoritesSearchBar(
                accent: const Color(0xFF8B5CF6),
                onSearch: (_) {},
              ),
            ),
          ),
        ),
      ));
      final container = tester.widget<Container>(
        find.descendant(
          of: find.byType(FavoritesSearchBar),
          matching: find.byType(Container),
        ).first,
      );
      final deco = container.decoration! as BoxDecoration;
      expect(deco.color, const Color(0xE6FFFFFF),
          reason: '亮色搜索框需高不透明浅白底（不能透明融进氛围底）');
      expect(deco.border, isNotNull, reason: '亮色需清晰描边标识搜索框边界');

      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('favoritesSearchField')),
      );
      expect(field.style!.color, HimiColors.light.textPrimary);
      expect(field.decoration!.hintStyle!.color, HimiColors.light.text54);
    });

    testWidgets('暗色保持白 10% 无描边（零回归）', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 340,
              child: FavoritesSearchBar(
                accent: const Color(0xFF86E3D6),
                onSearch: (_) {},
              ),
            ),
          ),
        ),
      ));
      final container = tester.widget<Container>(
        find.descendant(
          of: find.byType(FavoritesSearchBar),
          matching: find.byType(Container),
        ).first,
      );
      final deco = container.decoration! as BoxDecoration;
      expect(deco.color, HimiColors.dark.inputFill);
      expect(deco.border, isNull);
    });
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:himi_syncwatch/core/transitions/card_expand_transition.dart';
import 'package:himi_syncwatch/core/transitions/cover_slide_transition.dart';
import 'package:himi_syncwatch/models/media_item.dart';

MediaItem _item({String? poster}) => MediaItem(
      id: 'p1',
      name: '海报',
      type: 'Movie',
      posterUrl: poster,
    );

void main() {
  group('807 常规页面转场：纯覆盖滑入', () {
    test('时长参数（807 纯覆盖滑入，无旧页视差）', () {
      expect(CoverSlidePageTransitionsBuilder.enterDuration,
          const Duration(milliseconds: 340));
      expect(CoverSlidePageTransitionsBuilder.exitDuration,
          const Duration(milliseconds: 300));
      expect(CoverSlidePageTransitionsBuilder.reducedDuration,
          const Duration(milliseconds: 120));
    });

    testWidgets('前进：新页从右滑入（位移归零）；减少动画退化为纯淡入', (tester) async {
      final builder = const CoverSlidePageTransitionsBuilder();

      Widget host({required bool reduce, required double t}) =>
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: MediaQueryData(disableAnimations: reduce),
              child: Builder(builder: (context) {
                return builder.buildTransitions<double>(
                  _FakeRoute(),
                  context,
                  _tween(t),
                  _tween(0.0),
                  const ColoredBox(color: Colors.red),
                );
              }),
            ),
          );

      // 前进完成态：新页位移归零。
      await tester.pumpWidget(host(reduce: false, t: 1.0));
      await tester.pump();
      final slides = tester.widgetList<SlideTransition>(
        find.byType(SlideTransition),
      );
      expect(slides, isNotEmpty);
      for (final st in slides) {
        expect(st.position.value, Offset.zero);
      }
      // 807：只包新页一层（没有旧页视差层）。
      expect(slides.length, 1, reason: '纯覆盖：仅新页位移，无旧页视差层');

      // 中段：存在右移（滑入过程中）。
      await tester.pumpWidget(host(reduce: false, t: 0.5));
      await tester.pump();
      final mid = tester
          .widgetList<SlideTransition>(find.byType(SlideTransition))
          .map((st) => st.position.value)
          .toList();
      expect(mid.any((o) => o.dx > 0), isTrue,
          reason: '新页从右缘滑入（dx > 0）');

      // 减少动画：无 SlideTransition（纯淡入）。
      await tester.pumpWidget(host(reduce: true, t: 1.0));
      await tester.pump();
      expect(find.byType(SlideTransition), findsNothing);
      expect(find.byType(FadeTransition), findsOneWidget);
    });
  });

  group('803 卡片展开（缩放铺满 + 渐隐揭示）', () {
    test('时长/节奏参数（450ms，50% 起淡出，62% 详情全清晰）', () {
      expect(CardExpandTransition.duration,
          const Duration(milliseconds: 450));
      expect(CardExpandTransition.fadeStart, 0.5);
      expect(CardExpandTransition.pageRevealEnd, 0.62);
    });

    Future<List<double>> opacitiesAt(WidgetTester tester, double t) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(400, 800)),
            child: CardExpandTransition(
              animation: _tween(t),
              fromRect: const Rect.fromLTWH(40, 80, 120, 180),
              item: _item(),
              child: const ColoredBox(color: Colors.blue),
            ),
          ),
        ),
      );
      await tester.pump();
      return tester
          .widgetList<Opacity>(find.byType(Opacity))
          .map((o) => o.opacity)
          .toList();
    }

    testWidgets('起始：详情不可见；中段：海报渐隐 + 详情渐显；终点：详情全清晰',
        (tester) async {
      final start = await opacitiesAt(tester, 0.0);
      expect(start, contains(0.0), reason: '详情页起始 opacity 0');
      expect(start.length, 1, reason: '起始只有详情页（海报无图时不出层）');

      final mid = await opacitiesAt(tester, 0.5);
      expect(mid.any((v) => v > 0.0 && v < 1.0), isTrue,
          reason: '过渡中段详情页半显');

      final end = await opacitiesAt(tester, 1.0);
      expect(end, contains(1.0), reason: '详情页落位全清晰');
      expect(end.length, 1, reason: '海报层已撤下');
    });

    testWidgets('有海报图时出现放大层（ClipRRect + 双透明度）', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(400, 800)),
            child: CardExpandTransition(
              animation: _tween(0.2),
              fromRect: const Rect.fromLTWH(40, 80, 120, 180),
              item: _item(poster: '/p.jpg'),
              child: const ColoredBox(color: Colors.blue),
            ),
          ),
        ),
        ),
      );
      await tester.pump();
      expect(find.byType(ClipRRect), findsOneWidget, reason: '海报放大层');
      final ops = tester
          .widgetList<Opacity>(find.byType(Opacity))
          .map((o) => o.opacity)
          .toList();
      expect(ops.length, 2, reason: '详情层 + 海报层');
      expect(ops, contains(1.0), reason: '前半程海报全不透明');
    });

    testWidgets('减少动画：纯交叉淡化（无放大层）', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: CardExpandTransition(
            animation: _tween(0.4),
            fromRect: const Rect.fromLTWH(0, 0, 100, 150),
            item: _item(),
            child: const ColoredBox(color: Colors.blue),
          ),
        ),
        ),
      );
      await tester.pump();
      expect(find.byType(FadeTransition), findsOneWidget);
      expect(find.byType(ClipRRect), findsNothing,
          reason: '减少动画不做放大/圆角形变');
    });

    testWidgets('CardExpandOrigin：记录卡片矩形并可取走（取完即清）', (tester) async {
      CardExpandOrigin.debugReset();
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: Builder(builder: (cardCtx) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => CardExpandOrigin.record(cardCtx, _item()),
              child: const SizedBox(width: 120, height: 180),
            );
          }),
        ),
      ));
      await tester.tap(find.byType(GestureDetector));
      final origin = CardExpandOrigin.take();
      expect(origin, isNotNull);
      expect(origin!.$1.width, 120);
      expect(origin.$1.height, 180);
      expect(origin.$2.id, 'p1');
      expect(CardExpandOrigin.take(), isNull, reason: '取走即清，不串下一次导航');
    });

    test('路由与卡片接线（源码契约）', () {
      final router = File('lib/core/router.dart').readAsStringSync();
      expect(router, contains('CardExpandOrigin.peek()'));
      expect(router, contains('CustomTransitionPage<void>'));
      expect(router, contains('CardExpandTransition.duration'));
      final card = File('lib/widgets/poster_card.dart').readAsStringSync();
      expect(card, contains('CardExpandOrigin.record(cardCtx, item)'));
      final detail =
          File('lib/screens/detail/detail_screen.dart').readAsStringSync();
      expect(detail, contains('initialItem'),
          reason: '首帧即渲染详情（背后渐显的不是骨架屏）');
      expect(detail, contains('enabled: false'),
          reason: 'Hero 落点关闭（避免与路由级展开双重动画）');
    });
  });
}

Animation<double> _tween(double value) =>
    AlwaysStoppedAnimation<double>(value);


/// 最小 PageRoute 桩（buildTransitions 只用到类型）。
class _FakeRoute extends PageRoute<double> {
  @override
  bool get opaque => true;
  @override
  bool get barrierDismissible => false;
  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 1);
  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation) =>
      const SizedBox();
}

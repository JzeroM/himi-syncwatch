import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/transitions/liquid_wipe_transition.dart';

/// 707：液态擦除（前进）+ 玻璃融化（返回）转场守卫。
void main() {
  test('时长：进 340 / 返 280 / 减少动画 120；边缘光宽 12', () {
    const b = LiquidWipePageTransitionsBuilder();
    expect(b.transitionDuration, const Duration(milliseconds: 340));
    expect(b.reverseTransitionDuration, const Duration(milliseconds: 280));
    expect(LiquidWipePageTransitionsBuilder.reducedDuration,
        const Duration(milliseconds: 120));
    expect(LiquidWipePageTransitionsBuilder.glowWidth, 12);
  });

  testWidgets('前进中态：有 ClipRect 擦除 + 边缘高光', (tester) async {
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(size: Size(400, 800)),
      child: MaterialApp(
        home: Builder(builder: (context) {
          return const LiquidWipePageTransitionsBuilder().buildTransitions<void>(
            _FakeRoute(),
            context,
            const AlwaysStoppedAnimation<double>(0.5),
            const AlwaysStoppedAnimation<double>(0),
            const ColoredBox(color: Colors.blue),
          );
        }),
      ),
    ));
    await tester.pump();
    expect(find.byType(ClipRect), findsWidgets, reason: '擦除靠 ClipRect 裁切');
    expect(find.byKey(const ValueKey('liquidWipeGlow')), findsOneWidget,
        reason: '擦除边缘高光');
  });

  testWidgets('边界态：进度 0 无高光（尚未擦入）', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        return const LiquidWipePageTransitionsBuilder().buildTransitions<void>(
          _FakeRoute(),
          context,
          const AlwaysStoppedAnimation<double>(0),
          const AlwaysStoppedAnimation<double>(0),
          const ColoredBox(color: Colors.blue),
        );
      }),
    ));
    await tester.pump();
    expect(find.byKey(const ValueKey('liquidWipeGlow')), findsNothing);
  });

  testWidgets('减少动画 → 纯淡入（无 ClipRect / 无高光）', (tester) async {
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: MaterialApp(
        home: Builder(builder: (context) {
          return const LiquidWipePageTransitionsBuilder().buildTransitions<void>(
            _FakeRoute(),
            context,
            const AlwaysStoppedAnimation<double>(0.5),
            const AlwaysStoppedAnimation<double>(0),
            const ColoredBox(color: Colors.blue),
          );
        }),
      ),
    ));
    await tester.pump();
    expect(find.byType(FadeTransition), findsWidgets);
    expect(find.byType(ClipRect), findsNothing,
        reason: '减少动画时不裁切/擦除');
    expect(find.byKey(const ValueKey('liquidWipeGlow')), findsNothing);
  });
}

/// 伪 Route（仅用于 buildTransitions 签名）。
class _FakeRoute extends PageRoute<void> {
  _FakeRoute() : super(settings: const RouteSettings(name: '/fake'));

  @override
  Duration get transitionDuration => const Duration(milliseconds: 340);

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
  Widget buildPage(BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation) =>
      const SizedBox();

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation, Widget child) =>
      child;
}

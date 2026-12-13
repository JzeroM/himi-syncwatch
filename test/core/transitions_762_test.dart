import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/transitions/curtain_reveal_transition.dart';
import 'package:himi_syncwatch/core/ui/liquid_spring.dart';
import 'package:himi_syncwatch/widgets/sweep_highlight.dart';

void main() {
  group('763/773 右向帘幕展开（全站统一）', () {
    test('参数：进入 280ms / 返回 240ms（逆播）/ 减少动画 120ms', () {
      const b = CurtainRevealPageTransitionsBuilder();
      expect(b.transitionDuration, const Duration(milliseconds: 280));
      // 773（Option A）：返回改为前进逆播（收拢 + 淡出），240ms。
      expect(b.reverseTransitionDuration, const Duration(milliseconds: 240));
      expect(CurtainRevealPageTransitionsBuilder.reducedDuration,
          const Duration(milliseconds: 120));
    });

    test('763 帘幕遮罩几何（渲染级，Align 紧约束坑的回归锁）', () {
      // t=0.5：右缘锚定半宽裁剪——Align(widthFactor) 方案在紧约束下给不出
      // 这个几何（当年帘幕视觉死的根因），此断言直接钉 clip 矩形。
      expect(const RightRevealClipper(0.5).getClip(const Size(300, 200)),
          const Rect.fromLTWH(150, 0, 150, 200));
      expect(const RightRevealClipper(0).getClip(const Size(300, 200)),
          const Rect.fromLTWH(300, 0, 0, 200), reason: 't=0 不可见');
      expect(const RightRevealClipper(1).getClip(const Size(300, 200)),
          const Rect.fromLTWH(0, 0, 300, 200), reason: 't=1 全开');
    });

    testWidgets('前进：ClipRect 遮罩显形、页面零位移', (tester) async {
      const builder = CurtainRevealPageTransitionsBuilder();
      Widget frame(double t) => MaterialApp(
            home: Builder(builder: (context) {
              return Scaffold(
                body: builder.buildTransitions(
                  PageRouteBuilder<void>(
                      pageBuilder: (_, __, ___) => const SizedBox()),
                  context,
                  AlwaysStoppedAnimation<double>(t),
                  const AlwaysStoppedAnimation<double>(0),
                  const ColoredBox(
                    key: Key('page'),
                    color: Colors.red,
                    child: SizedBox(width: 300, height: 300),
                  ),
                ),
              );
            }),
          );

      await tester.pumpWidget(frame(0.5));
      final clip = tester.widget<ClipRect>(find.byType(ClipRect));
      // 773：曲线换 LiquidSpring.gentle（液态揭开，轻回弹）。
      expect((clip.clipper! as RightRevealClipper).t,
          LiquidSpring.gentle.transform(0.5));
      expect(find.byKey(const Key('page')), findsOneWidget);

      await tester.pumpWidget(frame(1.0));
      expect(find.byKey(const Key('page')), findsOneWidget);
    });

    testWidgets('后退：逆播收拢 + 淡出（773 Option A）', (tester) async {
      const builder = CurtainRevealPageTransitionsBuilder();
      // status=reverse 判定 pop；animation.value 1→0 模拟离场。
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) {
          return Scaffold(
            body: builder.buildTransitions(
              PageRouteBuilder<void>(
                  pageBuilder: (_, __, ___) => const SizedBox()),
              context,
              const _ReverseAnimation(0.4),
              const AlwaysStoppedAnimation<double>(0),
              const ColoredBox(
                key: Key('page'),
                color: Colors.red,
                child: SizedBox(width: 300, height: 300),
              ),
            ),
          );
        }),
      ));
      // 773：返回 = 前进逆播——同一张右缘锚定遮罩收拢（t = spring(0.4)）
      // + 淡出（opacity = 1 - raw）。无位移（687「双层反向位移重叠」坑）。
      final clip = tester.widget<ClipRect>(find.byType(ClipRect));
      expect((clip.clipper! as RightRevealClipper).t,
          LiquidSpring.gentle.transform(0.4));
      final fades = tester
          .widgetList<Opacity>(find.byType(Opacity))
          .map((o) => o.opacity)
          .where((o) => o < 0.999)
          .toList();
      expect(fades, isNotEmpty, reason: '淡出主导');
      expect(fades.first, closeTo(0.6, 0.001));
      final moves = tester
          .widgetList<Transform>(find.byType(Transform))
          .map((t) => t.transform.storage[12])
          .where((dx) => dx > 0.01)
          .toList();
      expect(moves, isEmpty, reason: '773：逆播零位移（旧「轻退右移」退役）');
    });

    testWidgets('减少动画 → 纯淡入（无遮罩无位移）', (tester) async {
      const builder = CurtainRevealPageTransitionsBuilder();
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(builder: (context) {
            return Scaffold(
              body: builder.buildTransitions(
                PageRouteBuilder<void>(
                    pageBuilder: (_, __, ___) => const SizedBox()),
                context,
                const AlwaysStoppedAnimation<double>(1),
                const AlwaysStoppedAnimation<double>(0),
                const SizedBox(),
              ),
            );
          }),
        ),
      ));
      expect(
          find.descendant(
              of: find.byType(Scaffold),
              matching: find.byType(FadeTransition)),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byType(Scaffold), matching: find.byType(ClipRect)),
          findsNothing);
    });
  });

  group('762 M5 高光扫过（一次性确认点缀）', () {
    testWidgets('request → 对应卡片扫一次并清信号', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Column(children: [
          SweepHighlight(
            id: 'libA',
            child: const SizedBox(width: 100, height: 100),
          ),
          SweepHighlight(
            id: 'libB',
            child: const SizedBox(width: 100, height: 100),
          ),
        ]),
      ));
      CoverSweep.request('libA');
      await tester.pump();
      expect(CoverSweep.target.value, 'libA', reason: '播完前信号保留');
      await tester.pump(const Duration(milliseconds: 220));
      expect(CoverSweep.target.value, isNull, reason: '播完自动清信号');
    });
  });

  group('766 CRT 老电视转场只在退出播放器用', () {
    String src(String p) => File(p).readAsStringSync();

    test('进场摘掉 CRT：/player 路由不含 CrtTransition.open', () {
      // 766 拍板「CRT 改成只在退出播放器用」+ 真机取证：开机 520ms 期间
      // opaque:false 双玻璃树逐帧实绘 = 进房「卡一会儿」。进场改纯淡入。
      final router = src('lib/core/router.dart');
      expect(router, isNot(contains('CrtTransition.open')),
          reason: '路由进场不得再接 CRT 开机段');
      expect(router, isNot(contains('CrtTransition.closeDuration')),
          reason: '路由反向也不用 CRT 时长（退出关机由 _crtClosing 叠层承担）');
      expect(
          router,
          contains(
              'transitionDuration: const Duration(milliseconds: 150)'),
          reason: '进场 = 纯淡入 150ms');
    });

    test('退出保留 CRT 关机：_crtClosing 播 380ms 再 pop', () {
      final ps = src('lib/screens/player/player_screen.dart');
      expect(ps, contains('CrtTransition.close('),
          reason: '退出关机叠层（压扁→聚线→收灭）保留');
      expect(ps, contains('CrtTransition.closeDuration'),
          reason: 'pop 前等待关机动画播完（706 拍板「等播完再 pop」）');
    });

    test('CrtTransition.open 仅存实现不接线（组件注释标注 766）', () {
      final crt = src('lib/core/transitions/crt_transition.dart');
      expect(crt, contains('766'), reason: '组件文档标注收敛语义');
    });
  });
}

/// 模拟 pop 离场：value 递减、status=reverse。
class _ReverseAnimation extends Animation<double> {
  const _ReverseAnimation(this._value);

  final double _value;

  @override
  double get value => _value;

  @override
  AnimationStatus get status => AnimationStatus.reverse;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  void addStatusListener(AnimationStatusListener listener) {}

  @override
  void removeStatusListener(AnimationStatusListener listener) {}
}

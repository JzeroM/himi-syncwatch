import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/glass/glass_button.dart';
import 'package:himi_syncwatch/widgets/pressable_scale.dart';

/// 不触碰平台通道的设置通知器（本地极简版，避免拉入全站依赖图）。
class _FakeSettings extends SettingsNotifier {
  _FakeSettings(AppSettings initial) {
    state = initial;
  }

  @override
  Future<void> load() async {}

  @override
  Future<void> persist() async {}
}

Widget _host(Widget child, {AppSettings settings = const AppSettings()}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => _FakeSettings(settings)),
    ],
    child: MaterialApp(home: Scaffold(body: Center(child: child))),
  );
}

Finder _inButton(Finder matcher) =>
    find.descendant(of: find.byType(GlassButton), matching: matcher);

void main() {
  group('GlassButton 三级按钮体系（701）', () {
    testWidgets('主按钮：实心主题色渐变 + 白字加粗', (tester) async {
      await tester.pumpWidget(_host(
        GlassButton.primary(label: '播放', onPressed: () {}),
      ));
      expect(find.text('播放'), findsOneWidget);
      final text = tester.widget<Text>(find.text('播放'));
      expect(text.style?.color, Colors.white);
      expect(text.style?.fontWeight, FontWeight.w600);

      final gradient = tester
          .widgetList<DecoratedBox>(_inButton(find.byType(DecoratedBox)))
          .map((b) => b.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.gradient)
          .whereType<LinearGradient>()
          .firstOrNull;
      expect(gradient, isNotNull, reason: '主按钮实心渐变');
    });

    testWidgets('次按钮：玻璃描边（半透明底 + 高光描边）', (tester) async {
      await tester.pumpWidget(_host(
        GlassButton.secondary(label: '详情', onPressed: () {}),
      ));
      final box = tester
          .widgetList<DecoratedBox>(_inButton(find.byType(DecoratedBox)))
          .map((b) => b.decoration)
          .whereType<BoxDecoration>()
          .first;
      expect(box.gradient, isNull);
      expect(box.border, isNotNull, reason: '玻璃描边');
    });

    testWidgets('文字按钮：无表面、主题色文字', (tester) async {
      await tester.pumpWidget(_host(
        GlassButton.text(label: '更多', onPressed: () {}),
      ));
      expect(_inButton(find.byType(DecoratedBox)), findsNothing);
      final text = tester.widget<Text>(find.text('更多'));
      expect(text.style?.color, isNotNull);
    });

    testWidgets('统一按压反馈（内部走 PressableScale）与自定义 child 形态',
        (tester) async {
      await tester.pumpWidget(_host(
        GlassButton(
          onPressed: () {},
          child: const Text('自定义'),
        ),
      ));
      expect(find.text('自定义'), findsOneWidget);
      expect(_inButton(find.byType(PressableScale)), findsOneWidget);
    });

    testWidgets('点击回调触发；禁用态半透明且不触发', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_host(
        GlassButton.primary(label: '播放', onPressed: () => taps++),
      ));
      await tester.tap(find.text('播放'));
      await tester.pumpAndSettle();
      expect(taps, 1);

      await tester.pumpWidget(_host(
        GlassButton.primary(label: '播放', onPressed: null),
      ));
      await tester.pumpAndSettle();
      final opacity =
          tester.widget<Opacity>(_inButton(find.byType(Opacity)));
      expect(opacity.opacity, 0.5, reason: '禁用态半透明');
      await tester.tap(find.text('播放'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(taps, 1, reason: '禁用不触发');
    });

    testWidgets('桌面磁吸：鼠标靠近向光标偏移（≤3px）、移开归位',
        (tester) async {
      debugGlassDesktopOverride = true;
      addTearDown(() => debugGlassDesktopOverride = null);

      await tester.pumpWidget(_host(
        GlassButton.secondary(label: '详情', onPressed: () {}),
      ));
      await tester.pumpAndSettle();

      final region = _inButton(find.byType(MouseRegion));
      expect(region, findsOneWidget, reason: '桌面端才挂 MouseRegion');
      final rect = tester.getRect(region);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(rect.bottomRight - const Offset(2, 2));
      await tester.pump();

      Matrix4 target() => tester
          .widget<AnimatedContainer>(_inButton(find.byType(AnimatedContainer)))
          .transform!;
      final m = target();
      expect(m.storage[12], greaterThan(0), reason: '向光标（右侧）偏移');
      expect(m.storage[12], lessThanOrEqualTo(GlassButton.maxMagnetPull));
      expect(m.storage[13], greaterThan(0), reason: '向光标（下侧）偏移');
      expect(m.storage[13], lessThanOrEqualTo(GlassButton.maxMagnetPull));

      await gesture.moveTo(const Offset(0, 0));
      await tester.pump();
      final back = target();
      expect(back.storage[12], 0, reason: '移开归位');
      expect(back.storage[13], 0);
    });

    testWidgets('桌面指针跟随高光：RadialGradient 中心随光标移动',
        (tester) async {
      debugGlassDesktopOverride = true;
      addTearDown(() => debugGlassDesktopOverride = null);

      await tester.pumpWidget(_host(
        GlassButton.secondary(label: '详情', onPressed: () {}),
      ));
      await tester.pumpAndSettle();

      Iterable<RadialGradient> highlights() => tester
          .widgetList<DecoratedBox>(_inButton(find.byType(DecoratedBox)))
          .map((b) => b.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.gradient)
          .whereType<RadialGradient>();
      expect(highlights(), isEmpty, reason: '未悬停无高光');

      final rect = tester.getRect(_inButton(find.byType(MouseRegion)));
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(rect.centerLeft + const Offset(2, 0));
      await tester.pump();

      final gradient = highlights().single;
      expect(gradient.center, isNot(Alignment.center));
      final center = gradient.center.resolve(TextDirection.ltr);
      expect(center.x, lessThan(0), reason: '高光斑随光标在左侧');
    });

    testWidgets('手机端零开销：不挂 MouseRegion / 磁吸', (tester) async {
      debugGlassDesktopOverride = false;
      addTearDown(() => debugGlassDesktopOverride = null);

      await tester.pumpWidget(_host(
        GlassButton.primary(label: '播放', onPressed: () {}),
      ));
      await tester.pumpAndSettle();
      expect(_inButton(find.byType(MouseRegion)), findsNothing);
      expect(_inButton(find.byType(AnimatedContainer)), findsNothing);
    });

    testWidgets('TV 端零开销：桌面判定命中也不挂磁吸/高光', (tester) async {
      debugGlassDesktopOverride = true;
      addTearDown(() => debugGlassDesktopOverride = null);

      await tester.pumpWidget(_host(
        GlassButton.primary(label: '播放', onPressed: () {}),
        settings: const AppSettings(tvMode: true),
      ));
      await tester.pumpAndSettle();
      expect(_inButton(find.byType(MouseRegion)), findsNothing);
      expect(_inButton(find.byType(AnimatedContainer)), findsNothing);
    });
  });
}

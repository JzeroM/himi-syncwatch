import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/player/widgets/subtitle_style_panel.dart';

import '../helpers/test_fakes.dart';

Widget _host(Widget child, {AppSettings settings = const AppSettings()}) {
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith((ref) => FakeSettingsNotifier(settings)),
    ],
  );
  addTearDown(container.dispose);
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(width: 260, child: child))),
    ),
  );
}

void main() {
  group('回显与格式化', () {
    test('formatScale / formatMarginY / formatDelay', () {
      expect(SubtitleStylePanel.formatScale(1), '1.00×');
      expect(SubtitleStylePanel.formatScale(1.45), '1.45×');
      expect(SubtitleStylePanel.formatMarginY(68), '68px');
      expect(SubtitleStylePanel.formatDelay(0), '0.0s');
      expect(SubtitleStylePanel.formatDelay(800), '+0.8s');
      expect(SubtitleStylePanel.formatDelay(-1200), '-1.2s');
    });

    testWidgets('三行滑杆回显传入值与标签', (tester) async {
      await tester.pumpWidget(_host(
        SubtitleStylePanel(
          scale: 1.4,
          marginY: 68,
          delayMs: -800,
          onScaleChanged: (_) {},
          onMarginYChanged: (_) {},
          onDelayChanged: (_) {},
          onReset: () {},
        ),
      ));
      await tester.pump();

      expect(find.text('大小'), findsOneWidget);
      expect(find.text('位置'), findsOneWidget);
      expect(find.text('延迟'), findsOneWidget);
      expect(find.text('1.40×'), findsOneWidget);
      expect(find.text('68px'), findsOneWidget);
      expect(find.text('-0.8s'), findsOneWidget);
      expect(
        tester
            .widget<Slider>(
              find.byKey(const ValueKey('subtitleStyleScaleSlider')),
            )
            .value,
        1.4,
      );
      expect(find.text('恢复默认'), findsOneWidget);
    });
  });

  group('交互（非 TV）', () {
    testWidgets('拖动大小滑杆回调新值', (tester) async {
      double? got;
      await tester.pumpWidget(_host(
        SubtitleStylePanel(
          scale: 1.0,
          marginY: 22,
          delayMs: 0,
          onScaleChanged: (v) => got = v,
          onMarginYChanged: (_) {},
          onDelayChanged: (_) {},
          onReset: () {},
        ),
      ));
      await tester.pump();

      await tester.drag(
        find.byKey(const ValueKey('subtitleStyleScaleSlider')),
        const Offset(60, 0),
      );
      await tester.pump();

      expect(got, isNotNull, reason: '拖动应触发 onChanged');
      expect(got!, greaterThan(1.0));
      expect((got! * 100).round() % 5, 0,
          reason: '取值应对齐 0.05 步进（×100 为 5 的倍数）');
    });

    testWidgets('无激活字幕轨时延迟滑杆禁用', (tester) async {
      await tester.pumpWidget(_host(
        SubtitleStylePanel(
          scale: 1.0,
          marginY: 22,
          delayMs: 0,
          delayEnabled: false,
          onScaleChanged: (_) {},
          onMarginYChanged: (_) {},
          onDelayChanged: (_) {},
          onReset: () {},
        ),
      ));
      await tester.pump();

      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('subtitleStyleDelaySlider')),
      );
      expect(slider.onChanged, isNull, reason: '无字幕轨延迟不可调');
      expect(find.text('当前无激活字幕轨，延迟不可调'), findsOneWidget);
    });

    testWidgets('点「恢复默认」触发 onReset；默认态高亮选中', (tester) async {
      bool reset = false;
      await tester.pumpWidget(_host(
        SubtitleStylePanel(
          scale: SubtitleStylePanel.defaultScale,
          marginY: SubtitleStylePanel.defaultMarginY,
          delayMs: SubtitleStylePanel.defaultDelayMs,
          onScaleChanged: (_) {},
          onMarginYChanged: (_) {},
          onDelayChanged: (_) {},
          onReset: () => reset = true,
        ),
      ));
      await tester.pump();
      expect(find.text('恢复默认'), findsOneWidget);

      await tester.tap(find.text('恢复默认'));
      await tester.pump();
      expect(reset, isTrue);
    });
  });

  group('布局（行距/滚动）', () {
    testWidgets('三行净距 ≥40px（行间上下各 10px padding，方便拖动）', (tester) async {
      await tester.pumpWidget(_host(
        SubtitleStylePanel(
          scale: 1.0,
          marginY: 22,
          delayMs: 0,
          onScaleChanged: (_) {},
          onMarginYChanged: (_) {},
          onDelayChanged: (_) {},
          onReset: () {},
        ),
      ));
      await tester.pump();

      final yScale = tester
          .getTopLeft(find.byKey(const ValueKey('subtitleStyleScaleValue')))
          .dy;
      final yMargin = tester
          .getTopLeft(find.byKey(const ValueKey('subtitleStyleMarginValue')))
          .dy;
      final yDelay = tester
          .getTopLeft(find.byKey(const ValueKey('subtitleStyleDelayValue')))
          .dy;

      expect(yMargin - yScale, greaterThanOrEqualTo(40.0),
          reason: '大小→位置净距（+20px 行距后应 ≥40）');
      expect(yDelay - yMargin, greaterThanOrEqualTo(40.0), reason: '位置→延迟净距');
    });

    testWidgets('内容超框时面板可上下滑动（ListView 滚动容器）', (tester) async {
      await tester.pumpWidget(_host(
        SizedBox(
          height: 140,
          child: SubtitleStylePanel(
            scale: 1.0,
            marginY: 22,
            delayMs: 0,
            onScaleChanged: (_) {},
            onMarginYChanged: (_) {},
            onDelayChanged: (_) {},
            onReset: () {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(ListView), findsOneWidget, reason: '滚动容器');
      final scrollable =
          tester.state<ScrollableState>(find.byType(Scrollable).first);
      expect(scrollable.position.maxScrollExtent, greaterThan(0),
          reason: '内容（三行+恢复默认）超出 140px 视口');

      await tester.drag(find.byType(ListView), const Offset(0, -60));
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, greaterThan(0), reason: '可向上滑动');
    });
  });

  group('TV 交互', () {
    testWidgets('打开面板落焦第一行滑杆，左右键调值', (tester) async {
      double? got;
      final firstRowNode = FocusNode(debugLabel: 'stylePanelFirst');
      addTearDown(firstRowNode.dispose);

      await tester.pumpWidget(_host(
        SubtitleStylePanel(
          scale: 1.0,
          marginY: 22,
          delayMs: 0,
          onScaleChanged: (v) => got = v,
          onMarginYChanged: (_) {},
          onDelayChanged: (_) {},
          onReset: () {},
          focusNode: firstRowNode,
        ),
        settings: const AppSettings(tvMode: true),
      ));
      firstRowNode.requestFocus();
      await tester.pump();

      expect(FocusManager.instance.primaryFocus, firstRowNode,
          reason: '面板打开后精确落焦第一行（大小）');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();

      expect(got, isNotNull, reason: '左右键应调整大小滑杆');
      expect(got!, greaterThan(1.0));
    });

    testWidgets('恢复默认行 TV 可聚焦（D-pad 焦点环）', (tester) async {
      await tester.pumpWidget(_host(
        SubtitleStylePanel(
          scale: 1.2,
          marginY: 22,
          delayMs: 0,
          onScaleChanged: (_) {},
          onMarginYChanged: (_) {},
          onDelayChanged: (_) {},
          onReset: () {},
        ),
        settings: const AppSettings(tvMode: true),
      ));
      await tester.pump();

      expect(
        find.byWidgetPredicate(
          (w) => w is Focus && w.focusNode?.debugLabel == 'TvFocusable',
        ),
        findsOneWidget,
        reason: '仅恢复默认行是 TvFocusable（滑杆直接 D-pad 聚焦）',
      );
    });
  });

  group('766：styleEnabled 粒度（位图字幕档只禁大小/位置）', () {
    testWidgets('styleEnabled=false 隐藏大小/位置，延迟行保留', (tester) async {
      await tester.pumpWidget(_host(
        SubtitleStylePanel(
          scale: 1.0,
          marginY: 22,
          delayMs: 800,
          styleEnabled: false,
          onScaleChanged: (_) {},
          onMarginYChanged: (_) {},
          onDelayChanged: (_) {},
          onReset: () {},
        ),
      ));
      await tester.pump();

      expect(find.text('大小'), findsNothing);
      expect(find.text('位置'), findsNothing);
      expect(find.text('延迟'), findsOneWidget,
          reason: '766：引擎级 setSubtitleDelay 对位图生效，延迟必须可调');
      expect(find.text('+0.8s'), findsOneWidget);
      expect(find.byKey(const ValueKey('subtitleStyleDelaySlider')),
          findsOneWidget);
      expect(find.text('恢复默认'), findsOneWidget);
    });

    testWidgets('styleEnabled=false 延迟滑杆仍可拖', (tester) async {
      final changes = <int>[];
      await tester.pumpWidget(_host(
        SubtitleStylePanel(
          scale: 1.0,
          marginY: 22,
          delayMs: 0,
          styleEnabled: false,
          onScaleChanged: (_) {},
          onMarginYChanged: (_) {},
          onDelayChanged: changes.add,
          onReset: () {},
        ),
      ));
      await tester.pump();

      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('subtitleStyleDelaySlider')),
      );
      expect(slider.onChanged, isNotNull);
      slider.onChanged!(900);
      expect(changes, [900]);
    });

    testWidgets('styleEnabled=true 三行齐全（默认回归）', (tester) async {
      await tester.pumpWidget(_host(
        SubtitleStylePanel(
          scale: 1.0,
          marginY: 22,
          delayMs: 0,
          onScaleChanged: (_) {},
          onMarginYChanged: (_) {},
          onDelayChanged: (_) {},
          onReset: () {},
        ),
      ));
      await tester.pump();

      expect(find.text('大小'), findsOneWidget);
      expect(find.text('位置'), findsOneWidget);
      expect(find.text('延迟'), findsOneWidget);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/glass/glass_controls.dart';

import '../helpers/test_fakes.dart';

/// 701：设置页玻璃控件三件套单测——构建/渲染、切换回调、TV 可达性。
void main() {
  // TV 弹层的选项行是 TvFocusable（ConsumerWidget），需要 settingsProvider。
  Widget wrap(Widget child) {
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          (ref) => FakeSettingsNotifier(const AppSettings(tvMode: true)),
        ),
      ],
    );
    addTearDown(container.dispose);
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(body: Center(child: child)),
      ),
    );
  }

  const options = [
    GlassSelectOption<String>(value: 'a', label: '选项 A', key: Key('sel_a')),
    GlassSelectOption<String>(value: 'b', label: '选项 B', key: Key('sel_b')),
    GlassSelectOption<String>(value: 'c', label: '选项 C', key: Key('sel_c')),
  ];

  group('构建 / 渲染', () {
    testWidgets('三控件同树渲染，语义控件本体保留', (tester) async {
      await tester.pumpWidget(
        wrap(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassSwitch(value: true, onChanged: (_) {}),
              GlassSlider(value: 0.5, onChanged: (_) {}),
              const GlassSelect<String>(
                value: 'b',
                options: options,
                onSelected: _noop,
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(GlassSwitch), findsOneWidget);
      expect(find.byType(GlassSlider), findsOneWidget);
      expect(find.byType(GlassSelect<String>), findsOneWidget);
      // 语义控件本体保留：无障碍 / 焦点 / 测试定位零退化。
      expect(find.byType(Switch), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);
      // GlassSelect 显示当前值文案。
      expect(find.text('选项 B'), findsOneWidget);
    });

    testWidgets('GlassSlider 值显示随动（valueText 随值刷新）', (tester) async {
      Widget build(double v) => wrap(
            SizedBox(
              width: 320,
              child: GlassSlider(
                value: v,
                min: 0,
                max: 10,
                divisions: 10,
                label: v.toStringAsFixed(0),
                valueText: v.toStringAsFixed(0),
                onChanged: (_) {},
              ),
            ),
          );
      await tester.pumpWidget(build(3));
      expect(find.text('3'), findsOneWidget);

      await tester.pumpWidget(build(7));
      await tester.pump();
      expect(find.text('7'), findsOneWidget);
      expect(find.text('3'), findsNothing);
    });

    testWidgets('GlassSwitch 置灰态：语义 Switch 的 onChanged 为 null', (tester) async {
      await tester.pumpWidget(
        wrap(GlassSwitch(value: false, onChanged: null)),
      );
      await tester.pump();
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
    });
  });

  group('切换回调', () {
    testWidgets('GlassSwitch 点击拨钮回调新值', (tester) async {
      bool? got;
      await tester.pumpWidget(
        wrap(GlassSwitch(value: false, onChanged: (v) => got = v)),
      );
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(got, isTrue);
    });

    testWidgets('GlassSlider 拖动回调新值（拖动中值气泡随动）', (tester) async {
      double? got;
      await tester.pumpWidget(
        wrap(
          SizedBox(
            width: 320,
            child: GlassSlider(
              value: 2,
              min: 0,
              max: 10,
              divisions: 10,
              label: 'label',
              onChanged: (v) => got = v,
            ),
          ),
        ),
      );
      await tester.drag(find.byType(Slider), const Offset(240, 0));
      await tester.pump();
      expect(got, isNotNull);
      expect(got, greaterThan(2));
    });

    testWidgets('GlassSelect 非 TV：玻璃菜单选中回调并收起', (tester) async {
      String current = 'b';
      String? got;
      await tester.pumpWidget(
        wrap(
          StatefulBuilder(
            builder: (context, setState) => GlassSelect<String>(
              value: current,
              options: options,
              onSelected: (v) => setState(() {
                current = v;
                got = v;
              }),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(GlassSelect<String>));
      await tester.pumpAndSettle();

      // 锚定下拉菜单：三个选项齐出。
      expect(find.byKey(const Key('sel_a')), findsOneWidget);
      expect(find.byKey(const Key('sel_c')), findsOneWidget);

      await tester.tap(find.byKey(const Key('sel_c')));
      await tester.pumpAndSettle();

      expect(got, 'c');
      // 菜单收起后胶囊回显新值（值由调用方持有，随 setState 刷新）。
      expect(find.byKey(const Key('sel_a')), findsNothing);
      expect(find.text('选项 C'), findsOneWidget);
    });
  });

  group('TV 可达性', () {
    testWidgets('GlassSelect tvMode：居中弹层（D-pad 弹层语义键齐备）', (tester) async {
      String? got;
      await tester.pumpWidget(
        wrap(
          GlassSelect<String>(
            value: 'b',
            options: options,
            tvMode: true,
            title: '测试选择',
            onSelected: (v) => got = v,
          ),
        ),
      );
      await tester.tap(find.byType(GlassSelect<String>));
      await tester.pumpAndSettle();

      // TV 弹层 = AlertDialog + 选项行键（与设置行整行聚焦同一套键）。
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('测试选择'), findsOneWidget);
      expect(find.byKey(const Key('sel_a')), findsOneWidget);
      expect(find.byKey(const Key('sel_b')), findsOneWidget);
      expect(find.byKey(const Key('sel_c')), findsOneWidget);

      await tester.tap(find.byKey(const Key('sel_a')));
      await tester.pumpAndSettle();

      expect(got, 'a');
      expect(find.byType(AlertDialog), findsNothing, reason: '选中后弹层关闭');
    });

    testWidgets('GlassSelect 胶囊点击区与按钮语义（触屏/遥控/读屏可达）',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        wrap(
          const GlassSelect<String>(
            value: 'a',
            options: options,
            onSelected: _noop,
          ),
        ),
      );
      await tester.pump();

      // 读屏可达：按钮语义 + 当前值文案。
      expect(find.bySemanticsLabel(RegExp('选项 A')), findsOneWidget);
      // 点击区 = 整个胶囊（触屏 / 鼠标 / 遥控 OK 都够得着）。
      final rect = tester.getRect(find.byType(GlassSelect<String>));
      expect(rect.height, greaterThanOrEqualTo(28));
      expect(
        tester.widget<GlassSelect<String>>(find.byType(GlassSelect<String>))
            .enabled,
        isTrue,
      );
      handle.dispose();
    });
  });
}

void _noop(String _) {}

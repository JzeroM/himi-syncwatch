import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';
import 'package:himi_syncwatch/widgets/glass/glass_controls.dart';

/// 701 A/B：设置页统一行规格（四段式）与「减文字墙」（长副标题收进「ⓘ」）。
void main() {
  Widget wrap(Widget child) => MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(body: child),
      );

  group('统一行规格（A）', () {
    testWidgets('图标 + 标题 + 副标题 + 右控件四段式，字号/图标尺寸统一',
        (tester) async {
      await tester.pumpWidget(
        wrap(
          SettingsRow(
            icon: Icons.tune_outlined,
            title: '示例标题',
            subtitle: '短说明',
            trailing: GlassSwitch(value: true, onChanged: (_) {}),
          ),
        ),
      );
      await tester.pump();

      final icon = tester.widget<Icon>(find.byIcon(Icons.tune_outlined));
      expect(icon.size, SettingsRowSpec.iconSize, reason: '行图标统一 20px');

      final title = tester.widget<Text>(find.text('示例标题'));
      expect(title.style?.fontSize, SettingsRowSpec.titleSize,
          reason: '标题统一 15');
      expect(title.style?.fontWeight, SettingsRowSpec.titleWeight,
          reason: '标题统一 w600');

      final subtitle = tester.widget<Text>(find.text('短说明'));
      expect(subtitle.style?.fontSize, SettingsRowSpec.subtitleSize,
          reason: '副标题统一 12');

      // 右控件槽：语义开关在行尾。
      expect(
        find.descendant(
          of: find.byType(SettingsRow),
          matching: find.byType(Switch),
        ),
        findsOneWidget,
      );
    });

    testWidgets('无图标行不占图标槽（标题左对齐起始位一致）', (tester) async {
      await tester.pumpWidget(
        wrap(const SettingsRow(title: '无图标行', subtitle: '说明')),
      );
      await tester.pump();
      expect(find.byType(Icon), findsNothing);
      expect(find.text('无图标行'), findsOneWidget);
    });
  });

  group('减文字墙（B）：长副标题收进行尾「ⓘ」', () {
    const longText =
        '液态折射与动态高光；关闭后顶栏保留轻量磨砂，其余面板降级为纯色以提升流畅度';

    testWidgets('长副标题单行省略 + ⓘ tooltip 承载全文', (tester) async {
      await tester.pumpWidget(
        wrap(const SettingsRow(
          icon: Icons.blur_on_outlined,
          title: '液态玻璃',
          subtitle: longText,
        )),
      );
      await tester.pump();

      // 全文仍是 Text 数据（find.text 语义不变），但只占一行。
      final subtitle = tester.widget<Text>(find.text(longText));
      expect(subtitle.maxLines, 1, reason: '行高统一：不随文案高度跳动');
      expect(subtitle.overflow, TextOverflow.ellipsis);
      // 行尾「ⓘ」：内置 Tooltip 承载全文（悬停/长按可读）。
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
      expect(find.byTooltip(longText), findsOneWidget);
    });

    testWidgets('点击「ⓘ」展开全文，再点收回', (tester) async {
      await tester.pumpWidget(
        wrap(const SettingsRow(
          title: '液态玻璃',
          subtitle: longText,
        )),
      );
      await tester.pump();

      await tester.tap(find.byIcon(Icons.info_outline));
      await tester.pump();
      expect(tester.widget<Text>(find.text(longText)).maxLines, isNull,
          reason: '展开态全文换行显示');

      await tester.tap(find.byIcon(Icons.keyboard_arrow_up_outlined));
      await tester.pump();
      expect(tester.widget<Text>(find.text(longText)).maxLines, 1,
          reason: '收回后恢复单行');
    });

    testWidgets('短副标题不挂「ⓘ」（不打扰）', (tester) async {
      await tester.pumpWidget(
        wrap(const SettingsRow(title: '标题', subtitle: '短说明')),
      );
      await tester.pump();
      expect(find.byIcon(Icons.info_outline), findsNothing);
      expect(find.byTooltip('短说明'), findsNothing);
    });

    testWidgets('detail 长说明：副标题短句 + ⓘ 展开补全文', (tester) async {
      await tester.pumpWidget(
        wrap(const SettingsRow(
          icon: Icons.speaker_outlined,
          title: '音频直通',
          subtitle: '比特流直发功放解码',
          detail: '需外接设备且系统输出设为 RAW/直通；ARC 只过 AC3/DTS 核心',
        )),
      );
      await tester.pump();

      expect(find.text('比特流直发功放解码'), findsOneWidget);
      expect(
        find.byTooltip('需外接设备且系统输出设为 RAW/直通；ARC 只过 AC3/DTS 核心'),
        findsOneWidget,
        reason: '长说明挂在 ⓘ tooltip',
      );

      await tester.tap(find.byIcon(Icons.info_outline));
      await tester.pump();
      expect(
        find.text('需外接设备且系统输出设为 RAW/直通；ARC 只过 AC3/DTS 核心'),
        findsOneWidget,
        reason: '点击 ⓘ 展开长说明',
      );
    });
  });

  group('统一行的右控件槽（C）', () {
    testWidgets('settingOptionTile 非 TV：GlassSelect 玻璃胶囊接 DropdownButton',
        (tester) async {
      await tester.pumpWidget(
        wrap(Builder(
          builder: (context) => settingOptionTile(
            context: context,
            tvMode: false,
            icon: Icons.video_settings_outlined,
            title: '视频输出',
            subtitle: '输出通道',
            labels: const {'texture': '纹理', 'surfaceView': '独立显示层'},
            value: 'texture',
            onSelected: (_) {},
          ),
        )),
      );
      await tester.pump();

      expect(find.byType(GlassSelect<String>), findsOneWidget);
      expect(find.byType(DropdownButton<String>), findsNothing,
          reason: 'DropdownButton 已被玻璃胶囊替代');
      expect(find.text('纹理'), findsOneWidget, reason: '胶囊回显当前值');
    });
  });
}

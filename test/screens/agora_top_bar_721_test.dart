import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/agora_config_model.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/agora_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/agora/agora_config_screen.dart';
import 'package:himi_syncwatch/widgets/agora/agora_guide_book.dart';
import 'package:himi_syncwatch/widgets/step_progress_dots.dart';

import '../helpers/test_fakes.dart';

/// 721：声网页顶栏守卫——状态胶囊（●黄 待配置 / ●绿 已配置 · 共 N 步）
/// + 进度点主题色、连续跟随翻页；TV 版不改（拍板）。

Widget _wrap({bool tvMode = false, AgoraConfigModel? config}) => ProviderScope(
      overrides: [
        settingsProvider
            .overrideWith((ref) => FakeSettingsNotifier(AppSettings(tvMode: tvMode))),
        agoraConfigProvider.overrideWith((ref) => FakeAgoraConfigNotifier(config)),
      ],
      child: const MaterialApp(home: AgoraConfigScreen()),
    );

void main() {
  group('721 状态胶囊（待配置/已配置 · 共 5 步）', () {
    testWidgets('未配置：「待配置 · 共 5 步」', (tester) async {
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      expect(find.text('待配置 · 共 5 步'), findsOneWidget);
      expect(find.text('已配置 · 共 5 步'), findsNothing);
    });

    testWidgets('已配置：「已配置 · 共 5 步」', (tester) async {
      await tester.pumpWidget(_wrap(
        config: const AgoraConfigModel(
          appId: 'id',
          appCertificate: 'cert',
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('已配置 · 共 5 步'), findsOneWidget);
    });

    testWidgets('步数动态取书本页数（4 指南步 + 1 配置页 = 5）', (tester) async {
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      final dots = tester.widget<StepProgressDots>(find.byType(StepProgressDots));
      expect(dots.count, 5);
    });
  });

  group('721 进度点（主题色）', () {
    testWidgets('进度点跟随主题色（默认薄荷绿）', (tester) async {
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      final dots = tester.widget<StepProgressDots>(find.byType(StepProgressDots));
      expect(dots.color, UiTokens.navFallbackAccent);
    });

    testWidgets('进度点跟随主题色（自定义主题）', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) =>
              FakeSettingsNotifier(const AppSettings(themeColor: 0xFFAA55FF))),
          agoraConfigProvider.overrideWith((ref) => FakeAgoraConfigNotifier()),
        ],
        child: const MaterialApp(home: AgoraConfigScreen()),
      ));
      await tester.pumpAndSettle();

      final dots = tester.widget<StepProgressDots>(find.byType(StepProgressDots));
      expect(dots.color, const Color(0xFFAA55FF));
    });
  });

  group('721 翻页联动（进度点连续跟随）', () {
    testWidgets('AgoraGuideBook.onPagePosition 逐帧上报页位', (tester) async {
      final positions = <double>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 340,
              height: 700,
              child: AgoraGuideBook(onPagePosition: positions.add),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // 轻触封面翻开（→ 第 0 步）。
      await tester.tap(find.byKey(const ValueKey('agoraBookCover')));
      await tester.pumpAndSettle();
      expect(positions.last, 0.0);

      // 左滑翻到第 1 步：拖拽/动画中应有**连续**中间值（0..1）。
      await tester.drag(find.byType(AgoraGuideBook), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(positions.last, 1.0);
      expect(positions.any((p) => p > 0 && p < 1), isTrue,
          reason: '翻页过程必须有连续中间页位——进度点才能「跟随翻页移动」');
    });

    testWidgets('重置信号 → 回封面（页位回 0）', (tester) async {
      final positions = <double>[];
      final reset = ValueNotifier<int>(0);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 340,
              height: 700,
              child: AgoraGuideBook(
                resetSignal: reset,
                onPagePosition: positions.add,
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('agoraBookCover')));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(AgoraGuideBook), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(positions.last, 1.0);

      reset.value++;
      await tester.pumpAndSettle();
      expect(positions.last, 0.0);
    });
  });

  group('721 TV 版不改', () {
    testWidgets('TV 模式无进度点/胶囊（旧顶栏）', (tester) async {
      await tester.pumpWidget(_wrap(tvMode: true));
      await tester.pumpAndSettle();

      expect(find.byType(StepProgressDots), findsNothing);
      expect(find.text('待配置 · 共 5 步'), findsNothing);
      expect(find.text('声网配置'), findsOneWidget);
    });
  });
}

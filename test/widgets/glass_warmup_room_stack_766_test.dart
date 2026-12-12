import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/glass/glass_pipeline_warmup.dart';

import '../helpers/test_fakes.dart';

/// 766（W4）：进房玻璃栈预热覆盖守卫。
///
/// 背景（766 真机取证）：进房「卡一会儿」= 转场期双玻璃树逐帧实绘 +
/// 窗口摆位 surface 重建叠加。玻璃着色器编译由 `GlassWarmUpMode.always`
/// 全量预载覆盖（1.27.0 升级），本守卫钉死**真实绘制**兜底：房间面板
/// 同款包装层变体（popup 深色磨砂弹层面 + 普通面板面）必须在启动预热体
/// 里画过，进房首用零装配/零编译。
void main() {
  group('766 进房玻璃栈预热', () {
    testWidgets('预热体含房间面板同款包装层变体（popup + 普通）',
        (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
              (ref) => FakeSettingsNotifier(const AppSettings(glassUi: true))),
        ],
        child: const MaterialApp(
          home: Scaffold(body: GlassPipelineWarmup()),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        find.byWidgetPredicate((w) => w is GlassContainer && w.popup),
        findsOneWidget,
        reason: '房间面板 popup 深色磨砂变体须进预热体',
      );
      expect(
        find.byWidgetPredicate((w) => w is GlassContainer && !w.popup),
        findsOneWidget,
        reason: '房间面板普通面板面变体须进预热体',
      );
    });

    test('源码守卫：popup 变体在预热清单（防回归删行）', () {
      final code =
          File('lib/widgets/glass/glass_pipeline_warmup.dart').readAsStringSync();
      expect(code, contains('GlassContainer(popup: true'),
          reason: 'popup 变体预热丢失——进房首用会现场装配/编译');
    });
  });
}

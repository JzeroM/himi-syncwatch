import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/glass/glass_pipeline_warmup.dart';

import '../helpers/test_fakes.dart';

/// 723 E：动态光角预热守卫——Windows 首滚动黑闪根因（动态高光管线
/// 首次现场编译）修复：预热期用 GlassMotionScope 广播非静止角度，
/// 覆盖 GlassContainer 子树。
void main() {
  test('restLightAngle = π/2（与 MotionLightDriver 一致）', () {
    expect(GlassPipelineWarmup.restLightAngle, closeTo(1.57079632679, 1e-9));
  });

  testWidgets('预热 widget 正常构建（GlassMotionScope 覆盖 GlassContainer）',
      (tester) async {
    // 766：预热体含包装层 GlassContainer（ConsumerWidget）——需 ProviderScope。
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
            (ref) => FakeSettingsNotifier(const AppSettings(glassUi: true))),
      ],
      child: const MaterialApp(
        home: Scaffold(body: GlassPipelineWarmup()),
      ),
    ));
    await tester.pump(); // post-frame 广播非静止角度
    expect(tester.takeException(), isNull);
  });

  test('源码守卫：预热在 GlassMotionScope 内广播非静止角度', () {
    final code = File('lib/widgets/glass/glass_pipeline_warmup.dart')
        .readAsStringSync();
    expect(code, contains('GlassMotionScope'),
        reason: '预热必须在 GlassMotionScope 内，否则动态角度不生效');
    expect(code, contains('lightAngle: motionAngles.stream'));
    // 广播角度都是「rest ± 偏移」——非静止，触发动态高光编译。
    expect(code, contains('restLightAngle + 0.3'));
    expect(code, contains('restLightAngle - 0.3'));
  });
}

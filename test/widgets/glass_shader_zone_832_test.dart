import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/app.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/services/debug/page_open_trace.dart';
import 'package:himi_syncwatch/widgets/glass/glass_shader_zone.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../helpers/test_fakes.dart';

/// 832：Windows 玻璃档位分区守卫——「根层 minimal 零 shader + 首页胶囊
/// standard shader」，按 liquid_glass_widgets 官方 Windows 定位执行。
///
/// 锁死语义：
/// 1. 非 Windows 平台 [GlassShaderZone] 纯透传（行为零变化）；
/// 2. Windows 子树 scope 静态钉 standard（min=max=initial、无热降档）；
/// 3. 子树 scope 覆盖根层 ceiling（最近祖先不叠加——官方机制）；
/// 4. app 根层在 Windows 插入 minimal scope（全树零 shader），其他平台无；
/// 5. 源码守卫：desktop_shell 4 处胶囊 zone、warmup 在 standard zone 内、
///    router/main 打点接线存在。
void main() {
  group('GlassShaderZone 平台分区', () {
    testWidgets('Windows：插入 GlassAdaptiveScope 并钉死 standard',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await tester.pumpWidget(
          const MaterialApp(
            home: GlassShaderZone(child: SizedBox(width: 10, height: 10)),
          ),
        );
        final scope = tester.widget<lg.GlassAdaptiveScope>(
          find.byType(lg.GlassAdaptiveScope),
        );
        expect(scope.minQuality, lg.GlassQuality.standard);
        expect(scope.maxQuality, lg.GlassQuality.standard);
        expect(scope.initialQuality, lg.GlassQuality.standard);
        expect(scope.allowStepUp, isFalse,
            reason: '静态钉档：升档关死，观感恒定（703e 拍板不引入热降档）');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('iOS/Android：纯透传，不插入任何 scope', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await tester.pumpWidget(
          const MaterialApp(
            home: GlassShaderZone(child: SizedBox(width: 10, height: 10)),
          ),
        );
        expect(find.byType(lg.GlassAdaptiveScope), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('子树 scope 覆盖根层 ceiling（最近祖先不叠加）',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        lg.GlassQuality? readQuality;
        await tester.pumpWidget(
          MaterialApp(
            home: lg.GlassAdaptiveScope(
              minQuality: lg.GlassQuality.minimal,
              maxQuality: lg.GlassQuality.minimal,
              initialQuality: lg.GlassQuality.minimal,
              allowStepUp: false,
              child: GlassShaderZone(
                child: Builder(
                  builder: (ctx) {
                    readQuality = lg.GlassAdaptiveScopeData.maybeOf(ctx)
                        ?.effectiveQuality;
                    return const SizedBox(width: 10, height: 10);
                  },
                ),
              ),
            ),
          ),
        );
        expect(readQuality, lg.GlassQuality.standard,
            reason: '胶囊子树必须拿到 standard——GlassAdaptiveScope 取最近祖先，'
                '内层完全覆盖根层 minimal ceiling');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('app 根层钉档（832）', () {
    // 结构测试不关心首开打点：关掉 PageOpenTrace，避免 observer begin
    // 创建的 3s 超时 Timer 在测试结束时被 flutter_test 判为 pending。
    setUp(() {
      PageOpenTrace.instance
        ..reset()
        ..enabled = false;
    });
    tearDown(() => PageOpenTrace.instance
      ..reset()
      ..enabled = true);

    Future<void> pumpApp(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              (ref) => FakeSettingsNotifier(const AppSettings()),
            ),
            embyAuthServiceProvider.overrideWith((ref) => FakeEmbyAuthService()),
            embyServiceProvider.overrideWith((ref) => FakeEmbyService()),
          ],
          child: const HimiSyncApp(),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Windows：根层存在 minimal scope（全树零 shader）',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await pumpApp(tester);
        final roots = tester
            .widgetList<lg.GlassAdaptiveScope>(find.byType(lg.GlassAdaptiveScope))
            .where((s) =>
                s.minQuality == lg.GlassQuality.minimal &&
                s.maxQuality == lg.GlassQuality.minimal &&
                s.initialQuality == lg.GlassQuality.minimal)
            .toList();
        expect(roots, isNotEmpty,
            reason: 'Windows 根层必须钉 minimal（BackdropFilter 零 shader）');
        expect(roots.first.allowStepUp, isFalse,
            reason: '静态钉档：floor=ceiling，无热降档');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('iOS：不插入根层钉档 scope（手机端观感零变化）',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await pumpApp(tester);
        final roots = tester
            .widgetList<lg.GlassAdaptiveScope>(find.byType(lg.GlassAdaptiveScope))
            .where((s) => s.maxQuality == lg.GlassQuality.minimal)
            .toList();
        expect(roots, isEmpty,
            reason: '钉档是 Windows 专属；手机/TV 玻璃档位不得被改动');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('源码守卫（防回退）', () {
    String src(String path) => _read(path);

    test('desktop_shell 胶囊 4 处包 GlassShaderZone', () {
      final code = src('lib/screens/shell/desktop_shell.dart');
      final hits = 'GlassShaderZone'.allMatches(code).length;
      expect(hits, greaterThanOrEqualTo(4),
          reason: '标题+搜索行、内容坞、工具坞、房间胶囊——4 处必须都在 standard zone');
      expect(code, contains('import '
          "'package:himi_syncwatch/widgets/glass/glass_shader_zone.dart'"));
    });

    test('app 根层挂 adaptiveQuality + minimal 钉档配置', () {
      final code = src('lib/core/app.dart');
      expect(code, contains('adaptiveQuality: glassCeiling'));
      expect(code, contains('minQuality: GlassQuality.minimal'));
      expect(code, contains('maxQuality: GlassQuality.minimal'));
      expect(code, contains('initialQuality: GlassQuality.minimal'));
      expect(code, contains('allowStepUp: false'));
    });

    test('warmup 画在 standard zone 内且打 GlassPerf 日志', () {
      final code = src('lib/widgets/glass/glass_pipeline_warmup.dart');
      expect(code, contains('GlassShaderZone('),
          reason: '预热必须抬回 standard，否则 Windows 上预热画 minimal = 白热');
      expect(code, contains("'GlassPerf'"));
      expect(code, contains('管线预热开始'));
      expect(code, contains('管线预热结束'));
    });

    test('router 根级与分支均挂 PageOpenTraceObserver', () {
      final code = src('lib/core/router.dart');
      final hits = 'PageOpenTraceObserver()'.allMatches(code).length;
      expect(hits, greaterThanOrEqualTo(2),
          reason: '根 observers 与 branchObservers 各一处');
    });

    test('main 喂 PagePerf 帧 + GlassPerf 预载耗时', () {
      final code = src('lib/main.dart');
      expect(code, contains('PageOpenTrace.instance.onFrame'));
      expect(code, contains("'GlassPerf'"));
      expect(code, contains('shader 预载完成'));
    });
  });
}
String _read(String path) => File(path).readAsStringSync();

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/app.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../helpers/test_fakes.dart';

/// 全平台统一 standard 玻璃路径（自带 RepaintBoundary 捕获），app 根层不再
/// 挂载 iOS premium 专用根层 [lg.AdaptiveLiquidGlassLayer]。
///
/// 701 换核：①款 GlassTabBar 组件内部自建 pillLayer（tab_bar_bottom_layout
/// 内的 [lg.AdaptiveLiquidGlassLayer]）属成品组件正常构造——断言语义收窄为
/// 「根层零挂载，GlassTabBar 内部 pillLayer 除外」。
void main() {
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

  /// 断言：全部 [lg.AdaptiveLiquidGlassLayer] 都位于 [lg.GlassTabBar] 内部
  /// （即 app 根层零挂载）。
  void expectNoRootLayer(WidgetTester tester) {
    final layers = find.byType(lg.AdaptiveLiquidGlassLayer).evaluate().toList();
    for (final element in layers) {
      expect(
        element.findAncestorWidgetOfExactType<lg.GlassTabBar>(),
        isNotNull,
        reason: 'app 根层不挂载 premium 层（仅 GlassTabBar 内部 pillLayer 允许）',
      );
    }
  }

  testWidgets('iOS：不挂载 premium 根层 AdaptiveLiquidGlassLayer',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await pumpApp(tester);
      expectNoRootLayer(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Android：不挂载（标准路径无需共享层）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await pumpApp(tester);
      expectNoRootLayer(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

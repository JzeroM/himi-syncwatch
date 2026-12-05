import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_glass_tiers.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';

/// 11 三级磨砂深度体系：顶栏 → 底栏 → 弹出面板，深度递进且全部引用
/// [GlassConfig] 既有玻璃 token（勿硬编码刺眼白）。
void main() {
  group('三级磨砂深度递进（全部引用 GlassConfig token）', () {
    test('顶栏一级 = barTintSoftOf / 底栏二级 = barTintOf', () {
      expect(PlayerGlassTiers.topBarTint, GlassConfig.barTintSoftOf());
      expect(PlayerGlassTiers.bottomBarTint, GlassConfig.barTintOf());
    });

    test('弹出面板三级 = playerPanelBase（弹层既有深色磨砂基调）', () {
      expect(PlayerGlassTiers.panelTint, GlassConfig.playerPanelBase);
    });

    test('深度递进：顶栏 < 底栏 < 弹出面板', () {
      final top = PlayerGlassTiers.topBarTint.a;
      final bottom = PlayerGlassTiers.bottomBarTint.a;
      final panel = PlayerGlassTiers.panelTint.a;
      expect(top, lessThan(bottom), reason: '顶栏磨砂最浅');
      expect(bottom, lessThan(panel), reason: '弹出面板磨砂最深');
    });

    test('三层均为深色膜（无刺眼白）', () {
      for (final tint in [
        PlayerGlassTiers.topBarTint,
        PlayerGlassTiers.bottomBarTint,
        PlayerGlassTiers.panelTint,
      ]) {
        expect(tint.computeLuminance(), lessThan(0.2),
            reason: '磨砂膜必须是深色系 token（0x1A1D23 族）');
      }
    });
  });

  group('动效幅度/时长收口（TV 自动减弱）', () {
    test('幕布进出 ~200-250ms；TV 档更短', () {
      final normal = PlayerGlassTiers.curtainDuration(tvMode: false);
      final tv = PlayerGlassTiers.curtainDuration(tvMode: true);
      expect(normal.inMilliseconds, inInclusiveRange(200, 250));
      expect(tv.inMilliseconds, lessThanOrEqualTo(normal.inMilliseconds));
    });

    test('幕布滑移：TV 约为手机/桌面一半', () {
      final normal = PlayerGlassTiers.slideExtent(tvMode: false);
      final tv = PlayerGlassTiers.slideExtent(tvMode: true);
      expect(normal, greaterThan(0));
      expect(tv, lessThan(normal));
    });

    test('入场缩放：0.92 起步；TV 0.97（幅度减弱）', () {
      expect(PlayerGlassTiers.entranceBeginScale(tvMode: false), 0.92);
      expect(PlayerGlassTiers.entranceBeginScale(tvMode: true), 0.97);
      expect(PlayerGlassTiers.entranceDuration.inMilliseconds, 250);
    });
  });
}

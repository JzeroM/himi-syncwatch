import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';

/// 714（W3）：桌面端玻璃回退守卫。
///
/// 背景：真机取证「窗口秒出但内容等 ~10 秒」= Windows 首帧光栅化时 FXC
/// 现场编译 liquid_glass_widgets 1.25.2 的 FragmentProgram。用户确认
/// v1.6.33（BackdropFilter 磨砂玻璃）首启很快且观感可接受 → 桌面三端
/// 回到原生磨砂路径（零 shader 编译），手机/TV 保留真折射。
///
/// 本测试锁死：
/// 1. 桌面三端 `useDesktopNativeGlass()` == true；
/// 2. 手机端 == false（酷安式真折射必须保留）；
/// 3. 源码层面 `lg.GlassContainer` 被 `useRefraction` 守卫（不能无条件）；
/// 4. 原生磨砂分支确实存在（BackdropFilter + GlassConfig.filter）。
void main() {
  tearDown(() => GlassContainer.desktopNativeGlassOverride = null);

  group('784 Windows 玻璃对齐手机', () {
    test('Windows 走真折射管线；mac/linux 暂维持原生磨砂', () {
      if (kIsWeb) return;
      // 784 拍板：Windows 对齐手机（上游官方档位 standard 轻量 shader，
      // premium 由引擎自动封顶）。macOS/Linux 本期维持原生磨砂；
      // 测试机（Linux host）因此仍为 true——widget 测试无 shader 运行环境。
      expect(
        GlassContainer.useDesktopNativeGlass(),
        Platform.isMacOS || Platform.isLinux,
        reason: 'Windows 不得再走磨砂捷径（玻璃/水滴需与手机同档）',
      );
    });

    test('注入覆盖可模拟手机端（真折射保留）', () {
      GlassContainer.desktopNativeGlassOverride = () => false;
      expect(GlassContainer.useDesktopNativeGlass(), isFalse);
      GlassContainer.desktopNativeGlassOverride = () => true;
      expect(GlassContainer.useDesktopNativeGlass(), isTrue);
    });
  });

  group('714 W3 源码守卫（防回退）', () {
    String src() =>
        File('lib/widgets/glass/glass_container.dart').readAsStringSync();

    test('lg.GlassContainer 只出现在 useRefraction 守卫之后', () {
      final code = src();
      final refractionGuard = code.indexOf('if (useRefraction)');
      expect(refractionGuard, greaterThan(0), reason: '真折射守卫应保留（手机端）');

      final lgCalls = <int>[];
      var from = 0;
      while (true) {
        final i = code.indexOf('lg.GlassContainer(', from);
        if (i < 0) break;
        lgCalls.add(i);
        from = i + 1;
      }
      expect(lgCalls, isNotEmpty);
      for (final i in lgCalls) {
        expect(i, greaterThan(refractionGuard),
            reason: 'lg.GlassContainer 必须在真折射守卫内，否则桌面端又会编译重 shader');
      }
    });

    test('useRefraction 排除桌面端', () {
      final code = src();
      final idx = code.indexOf('final useRefraction');
      expect(idx, greaterThan(0));
      final stmt = code.substring(idx, idx + 300);
      expect(stmt, contains('useDesktopNative'),
          reason: 'useRefraction 必须排除桌面端');
    });

    test('原生磨砂分支存在（BackdropFilter + GlassConfig.filter）', () {
      final code = src();
      expect(code, contains('else if (useDesktopNative && glassEnabled)'));
      expect(code, contains('BackdropFilter('));
      expect(code, contains('GlassConfig.filter()'));
    });

    test('GlassBackdrop 也走桌面原生判定', () {
      final code = src();
      final backdropIdx = code.indexOf('class GlassBackdrop');
      expect(backdropIdx, greaterThan(0));
      final body = code.substring(backdropIdx);
      expect(body, contains('useDesktopNativeGlass()'),
          reason: '顶栏玻璃条在桌面端也大量使用，必须一起回退');
    });
  });
}

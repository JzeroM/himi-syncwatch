import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/screens/home/home_screen.dart';

/// 716（W-C）：桌面端首页顶栏胶囊**不随滚动隐藏**守卫。
///
/// 背景：703d 起首页两胶囊（标题/搜索+房间）滚动即隐、停 120ms 恢复；
/// 用户拍板桌面三端（Win/macOS/Linux）胶囊常驻——桌面有鼠标滚轮，
/// 隐藏顶栏控件反添操作成本。手机/TV 保持原行为。
///
/// 锁死：
/// 1. `_handleCapsuleScroll` 首行按平台短路（桌面不隐藏）；
/// 2. 平台集合与 main_shell `_isDesktopPlatform` 同构（防漂移）；
/// 3. 手机端包裹仍在（`_capsulesVisible` → 两处 `_CapsuleScrollVisibility`）。
void main() {
  tearDown(() => HomeScreen.debugCapsuleScrollHideOverride = null);

  group('716 W-C 桌面胶囊常驻', () {
    test('平台判定覆盖桌面三端（windows/macOS/linux）', () {
      final src = File('lib/screens/home/home_screen.dart').readAsStringSync();
      final idx = src.indexOf('bool get _capsuleScrollHideEnabled');
      expect(idx, greaterThan(0), reason: '判定 getter 应存在');
      final body = src.substring(idx, idx + 400);
      expect(body, contains('TargetPlatform.windows'));
      expect(body, contains('TargetPlatform.macOS'));
      expect(body, contains('TargetPlatform.linux'));
      // 与 main_shell 的桌面平台集合一致（防两处判定漂移）。
      final shell =
          File('lib/screens/shell/main_shell.dart').readAsStringSync();
      final shellIdx = shell.indexOf('bool get _isDesktopPlatform');
      expect(shellIdx, greaterThan(0));
      final shellBody = shell.substring(shellIdx, shellIdx + 500);
      for (final p in ['windows', 'macOS', 'linux']) {
        expect(body.contains('TargetPlatform.$p'), isTrue);
        expect(shellBody.contains('TargetPlatform.$p'), isTrue,
            reason: 'home_screen 与 main_shell 桌面平台集合必须一致（$p）');
      }
    });

    test('_handleCapsuleScroll 首行短路（桌面直接忽略滚动）', () {
      final src = File('lib/screens/home/home_screen.dart').readAsStringSync();
      final fnIdx = src.indexOf('bool _handleCapsuleScroll(');
      expect(fnIdx, greaterThan(0));
      final body = src.substring(fnIdx, fnIdx + 300);
      final firstBrace = body.indexOf('{');
      final firstStatement = body
          .substring(firstBrace + 1, firstBrace + 80)
          .trimRight();
      expect(
        firstStatement.contains('if (!_capsuleScrollHideEnabled) return false;'),
        isTrue,
        reason: '短路必须是函数第一条语句——放在后面桌面端仍会先改 _capsulesVisible',
      );
    });

    test('手机端行为保留：_capsulesVisible 仍包裹两处胶囊', () {
      final src = File('lib/screens/home/home_screen.dart').readAsStringSync();
      final wraps = '_CapsuleScrollVisibility('.allMatches(src).length;
      expect(wraps, greaterThanOrEqualTo(2),
          reason: '左标题胶囊与右搜索/房间胶囊都必须仍包在可见性包装内');
      expect(src, contains('valueListenable: visible'),
          reason: '包装的 ValueListenableBuilder 不许被删（手机端隐藏靠它）');
    });

    test('注入点可用（测试可强制开/关隐藏）', () {
      // 静态字段存在即可——行为由源码守卫 + 平台集合守卫覆盖。
      HomeScreen.debugCapsuleScrollHideOverride = () => true;
      expect(HomeScreen.debugCapsuleScrollHideOverride!(), isTrue);
      HomeScreen.debugCapsuleScrollHideOverride = () => false;
      expect(HomeScreen.debugCapsuleScrollHideOverride!(), isFalse);
    });
  });
}

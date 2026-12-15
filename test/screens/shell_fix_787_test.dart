import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/shell/shell_push_observer.dart';

/// 787：三项修正守卫（用户反馈）。
/// 1. 房间弹出面板宽度封顶（此前横贯整窗）；
/// 2. 非首页内容列按胶囊可见性让安全轨道（收藏/资源/设置不被胶囊压住）；
/// 3. 分支内 push（设置子页等）也收起胶囊。
void main() {
  String src(String p) => File(p).readAsStringSync();

  group('787 房间面板约束', () {
    test('Dialog 内容 maxWidth=520（不再横贯整窗）', () {
      final s = src('lib/widgets/room_menu_button.dart');
      expect(s, contains('BoxConstraints(maxWidth: 520)'));
      // ConstrainedBox 必须包住 GlassContainer。
      final i1 = s.indexOf('ConstrainedBox(');
      final i2 = s.indexOf('GlassContainer(', i1);
      expect(i1, greaterThan(0));
      expect(i2, greaterThan(i1), reason: 'ConstrainedBox 在玻璃面板外层');
    });
  });

  group('788 安全区只包 body', () {
    test('壳层不再整列内缩（顶栏通栏）；新增 DesktopSafeBody', () {
      final s = src('lib/screens/shell/desktop_shell.dart');
      expect(s, isNot(contains('left: sideInset, right: sideInset')),
          reason: '整列内缩会把 AppBar 也缩进安全区');
      expect(s, contains('class DesktopSafeBody'));
      expect(s, contains('DesktopShellLayout.railWidth'));
    });

    test('四个 tab 页 body 都包 DesktopSafeBody（AppBar 不动）', () {
      for (final p in [
        'lib/screens/favorites/favorites_screen.dart',
        'lib/screens/servers/server_manager_screen.dart',
        'lib/screens/agora/agora_config_screen.dart',
        'lib/screens/settings/settings_screen.dart',
      ]) {
        expect(src(p), contains('DesktopSafeBody('), reason: '$p 缺安全区');
      }
    });
  });

  group('787 分支观察者', () {
    test('分支也挂 ShellPushObserver（设置子页收起胶囊）', () {
      final s = src('lib/core/router.dart');
      expect(s, contains('ShellPushObserver()'),
          reason: '分支 Navigator 必须挂观察者');
    });

    test('notify 延迟到 build 之后（scheduleMicrotask）', () {
      final s = src('lib/services/shell/shell_push_observer.dart');
      expect(s, contains('scheduleMicrotask'),
          reason: '分支路由可能在 shell build 中推送，同步 notify 会炸');
      expect(s, contains('static int _depth'),
          reason: '根/分支多实例共享深度计数');
    });

    testWidgets('push 子页 → 覆盖；pop → 恢复（microtask 后生效）',
        (tester) async {
      ShellPushObserver.resetForTest();
      final obs = ShellPushObserver();
      final child = MaterialPageRoute<void>(
        builder: (_) => const SizedBox.shrink(),
      );
      obs.didPush(child, null);
      // notify 走 microtask——需让出一帧。
      await tester.pump();
      expect(ShellPushObserver.visibility.value, isTrue);
      obs.didPop(child, null);
      await tester.pump();
      expect(ShellPushObserver.visibility.value, isFalse);
      ShellPushObserver.resetForTest();
    });
  });
}

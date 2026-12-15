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

  group('787 安全轨道联动', () {
    test('非首页 + 胶囊可见 → 左右各让 railWidth；首页/push 页全宽', () {
      final s = src('lib/screens/shell/desktop_shell.dart');
      expect(s, contains('(!isHome && _chromeVisible)'),
          reason: '轨道随胶囊可见性联动');
      expect(s, contains('left: sideInset, right: sideInset'));
      expect(s, contains('DesktopShellLayout.railWidth'));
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

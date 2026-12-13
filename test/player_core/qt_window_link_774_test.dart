import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/player/qt_window_link.dart';
import 'package:himi_syncwatch/services/window_controls.dart';

/// 774：房间双窗联动守卫（Qt ↔ Flutter）。
///
/// 用户拍板：
/// - Flutter 窗口按钮联动 Qt：跟随最小化/最大化（双向）；
/// - 选中联动：选中其中一个窗口，两窗口都选中（伪激活 + 合并焦点态）。
void main() {
  group('774 窗口态映射（纯函数）', () {
    test('双布尔态 → Qt 命令态', () {
      expect(QtWindowLink.qtStateFor(minimized: true, maximized: true),
          'minimized', reason: '最小化优先（IsIconic 与 Zoomed 不同真）');
      expect(QtWindowLink.qtStateFor(minimized: true, maximized: false),
          'minimized');
      expect(QtWindowLink.qtStateFor(minimized: false, maximized: true),
          'maximized');
      expect(QtWindowLink.qtStateFor(minimized: false, maximized: false),
          'normal');
    });
  });

  group('774 合并焦点态（两窗都选中）', () {
    test('任一窗激活 = 两窗「选中」观感（C6 不减淡）', () {
      WindowControls.flutterActive.value = true;
      WindowControls.qtActive.value = false;
      WindowControls.recomputeFocus();
      expect(WindowControls.isFocused.value, isTrue);

      WindowControls.flutterActive.value = false;
      WindowControls.qtActive.value = true;
      WindowControls.recomputeFocus();
      expect(WindowControls.isFocused.value, isTrue,
          reason: 'Qt 激活时 Flutter 不减淡（两窗都选中）');

      WindowControls.flutterActive.value = false;
      WindowControls.qtActive.value = false;
      WindowControls.recomputeFocus();
      expect(WindowControls.isFocused.value, isFalse,
          reason: '切到第三方软件两窗一起失焦观感');
    });
  });

  group('774 协议两侧一致（源码守卫）', () {
    String src(String p) => File(p).readAsStringSync();

    test('Flutter→Qt 命令名两侧一致（setWindowState / setFocused）', () {
      final dart = src('lib/services/player/qt_player_adapter.dart');
      final cpp = src('native/windows_qt_player/src/main.cpp');
      for (final name in ['setWindowState', 'setFocused']) {
        expect(dart, contains("'$name'"), reason: 'Dart 缺命令 $name');
        expect(cpp, contains('"$name"'), reason: 'Qt 分发缺命令 $name');
      }
    });

    test('Qt→Flutter 帧名两侧一致（activationChanged / windowState min/max）',
        () {
      final pipe = src('lib/services/player/qt_player_pipe.dart');
      final cppPipe = src('native/windows_qt_player/src/pipe_server.cpp');
      final cppMain = src('native/windows_qt_player/src/main.cpp');
      expect(pipe, contains("'activationChanged'"));
      expect(cppPipe, contains('"activationChanged"'));
      // min/max 字段在 main.cpp 的帧组装处（sendWindowState 复用）。
      expect(cppMain, contains('"minimized"'), reason: 'windowState 帧扩展');
      expect(cppMain, contains('"maximized"'));
    });

    test('runner 回传最小化态（IsIconic → minimized）', () {
      final win = src('windows/runner/flutter_window.cpp');
      expect(win, contains('IsIconic'),
          reason: 'Flutter 最小化态必须回传（联动跟随的前提）');
      expect(win, contains('"minimized"'));
    });

    test('Qt 侧防环 + 伪激活维持', () {
      final mpvWin = src('native/windows_qt_player/src/mpv_window.cpp');
      expect(mpvWin, contains('applyingLinkedState_'),
          reason: '程序性 ShowWindow 不回报（防环）');
      expect(mpvWin, contains('WM_NCACTIVATE'),
          reason: '伪激活观感（两窗都选中）');
      final main = src('native/windows_qt_player/src/main.cpp');
      expect(main, contains('LinkedActiveFilter'),
          reason: '联动态下强制 WM_NCACTIVATE=TRUE 维持观感');
    });

    test('联动服务挂接在 Qt 生命周期（launch/close）', () {
      final msp = src('lib/services/player/mpv_session_platform.dart');
      expect(msp, contains('QtWindowLink(adapter)..attach()'));
      expect(msp, contains('_qtWindowLink?.detach()'));
    });
  });
}

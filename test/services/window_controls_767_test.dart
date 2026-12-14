import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 767/796：Windows **非房间**自绘标题栏（Win32 侧）守卫。
///
/// 796 整树回退后重做，结构要点：
/// - `frameless_` **默认 false**：房间/默认态走 DefWindowProc 标准标题栏
///   （用户红线：重做时不动房间标题栏）；
/// - 只有非房间置 true，才接管 `WM_NCCALCSIZE`（整窗客户区）与
///   `WM_NCHITTEST`（边缘八向缩放带）；
/// - `himi/window_controls` 五命令 + frameless 开关 + 状态反向推送。
void main() {
  final win32 = File('windows/runner/win32_window.cpp').readAsStringSync();
  final win32H = File('windows/runner/win32_window.h').readAsStringSync();
  final flutterWin =
      File('windows/runner/flutter_window.cpp').readAsStringSync();
  final flutterH = File('windows/runner/flutter_window.h').readAsStringSync();
  final dart = File('lib/services/window_controls.dart').readAsStringSync();

  group('767/796 非房间自绘标题栏（Win32）', () {
    test('frameless 默认 false（房间安全）', () {
      expect(win32H, contains('bool frameless_ = false;'));
      expect(dart, contains('ValueNotifier<bool>(false)'));
    });

    test('NCCALCSIZE/NCHITTEST 受 frameless 门控 + 最大化按工作区', () {
      final seg = win32.substring(win32.indexOf('case WM_NCCALCSIZE:'));
      expect(seg, contains('if (!frameless_)'));
      expect(seg, contains('mi.rcWork'), reason: '最大化钳制（防盖任务栏）');
      expect(seg, isNot(contains('rgrc[0] = params->rgrc[1]')),
          reason: '禁止把客户区钉在旧矩形');
      expect(win32, contains('FramelessHitTest'));
      for (final h in ['HTTOPLEFT', 'HTTOPRIGHT', 'HTBOTTOMLEFT',
        'HTBOTTOMRIGHT', 'HTLEFT', 'HTRIGHT', 'HTTOP', 'HTBOTTOM']) {
        expect(win32, contains(h), reason: '缺 $h');
      }
    });

    test('子窗边缘穿透（缩放带交给父窗）', () {
      expect(win32, contains('ChildEdgeResizeWndProc'));
      expect(win32, contains('HTTRANSPARENT'));
      expect(win32, contains('GWLP_WNDPROC'));
    });

    test('通道：五命令 + frameless + 状态推送', () {
      for (final m in ['startDrag', 'toggleMaximize', 'minimize', 'close',
        'systemMenu', 'setFrameless', 'onWindowStateChanged',
        'onFocusChanged']) {
        expect(dart, contains("'$m'"), reason: 'Dart 缺 $m');
        expect(flutterWin, contains('"$m"'), reason: 'runner 缺 $m');
      }
      expect(flutterWin, contains('WM_NCLBUTTONDOWN'),
          reason: 'startDrag 进原生移动循环');
      expect(flutterWin, contains('WM_CLOSE'),
          reason: 'close 走 WM_CLOSE（setPreventClose 拦截保留）');
    });

    test('透明合成保持（Qt 视频窗透出，勿再关）', () {
      final fn = win32.substring(win32.indexOf('void Win32Window::SetChildContent'));
      expect(fn, contains('EnableTransparentWindowBackground(window_handle_)'),
          reason: '关掉会让房间 Qt 控件全没/播不了');
    });
  });
}

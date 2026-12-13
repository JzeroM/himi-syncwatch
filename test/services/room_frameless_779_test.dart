import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 779：房间模式**真正回退**到系统标题栏 + 恢复透明合成（779 白条真因）。
///
/// 背景：778 只改了按钮/联动，房间主窗仍是 767 的无边框自绘标题栏——用户
/// 指出「房间模式标题栏还是改过的」；同时 778 关掉透明合成，把房间 Qt 视频
/// 窗盖住（控件全没 / 拖不动 / 空房选片播不了）。
void main() {
  String src(String p) => File(p).readAsStringSync();
  final runner = src('windows/runner/win32_window.cpp');
  final flutterWin = src('windows/runner/flutter_window.cpp');
  final ctrl = src('lib/services/window_controls.dart');
  final player = src('lib/screens/player/player_screen.dart');

  group('779 房间回退到系统标题栏', () {
    test('runner 受 frameless 标志控制（false → DefWindowProc）', () {
      expect(flutterWin, contains('"setFrameless"'));
      final header = src('windows/runner/flutter_window.h');
      expect(header, contains('bool frameless_ = true;'));
      final seg = flutterWin.substring(flutterWin.indexOf('case WM_NCCALCSIZE:'));
      expect(seg, contains('if (!frameless_)'));
      expect(seg, contains('break;'), reason: '不介入 → 系统标题栏几何');
    });

    test('Dart 通道 + 三处消费点由 frameless 驱动', () {
      expect(ctrl, contains('setFramelessMethod'));
      expect(ctrl, contains('static final ValueNotifier<bool> frameless'));
      final shell = src('lib/screens/shell/shell_side_drawer.dart');
      expect(shell, contains('WindowControls.frameless'),
          reason: '⌐ 玻璃/HIMI/内容下沉随 frameless');
      final app = src('lib/core/app.dart');
      expect(app, contains('_FramelessWindowChrome'),
          reason: '自绘三钮随 frameless');
      final inset = src('lib/widgets/window_chrome_inset.dart');
      expect(inset, contains('WindowControls.frameless'));
    });

    test('房间进出切 frameless（进 false / 退 true）', () {
      expect(
          RegExp(r'setFrameless\(false\)[\s\S]{0,200}setRoomCloseOnly\(true\)|'
                  r'setRoomCloseOnly\(true\)[\s\S]{0,260}setFrameless\(false\)')
              .hasMatch(player),
          isTrue,
          reason: '进房：只留关闭 + 系统标题栏');
      expect(player, contains('setFrameless(true)'), reason: '退房恢复自绘');
    });
  });

  group('779 透明合成恢复 + 白条真因移除', () {
    test('SetChildContent 恢复主窗 {-1} 透明合成（房间 Qt 窗不被盖）', () {
      final fn = runner.substring(
          runner.indexOf('void Win32Window::SetChildContent'));
      expect(fn, contains('EnableTransparentWindowBackground(window_handle_)'),
          reason: '778 关掉它 → Qt 控件全没/拖不动/播不了');
      expect(fn, contains('EnableTransparentWindowBackground(content)'));
    });

    test('UpdateTheme 不得再设 DWMNCRP_DISABLED（白条直接来源）', () {
      final fn = runner.substring(runner.indexOf('void Win32Window::UpdateTheme'));
      expect(fn, isNot(contains('DWMWA_NCRENDERING_POLICY')),
          reason: '777 引入、779 移除：会让窗口 1px 边框被画成白色');
    });
  });
}

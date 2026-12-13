import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 777：三项 Windows 真机回归守卫。
///
/// ① 悬停窗口按钮仍出现白条——`DwmExtendFrameIntoClientArea{-1}` 让 DWM
///    在窗口边缘按主题色绘制系统框，`WM_NCACTIVATE` 时该带被补白。
///    修：`DWMWA_NCRENDERING_POLICY = DWMNCRP_DISABLED`。
/// ② 房间内 Qt 窗又出现标题栏——只摘 `WS_CAPTION` 样式位不够，DWM 不看
///    样式位照样画。修：房间态同步停用 DWM 非客户区绘制。
/// ③ 最小化后点任务栏 Qt 窗不出来——`setWindowVisible(false)` 是 hide，
///    会让 Qt 窗**离开任务栏**；修：进过任务栏后用最小化（保条目）。
void main() {
  String src(String p) => File(p).readAsStringSync();
  final runner = src('windows/runner/win32_window.cpp');
  final qtWin = src('native/windows_qt_player/src/mpv_window.cpp');
  final msp = src('lib/services/player/mpv_session_platform.dart');
  final link = src('lib/services/player/qt_window_link.dart');

  group('777 ① 主窗白条（DWM 非客户区停用）', () {
    test('UpdateTheme 停用 NCRENDERING + 旧 SDK 宏兜底', () {
      expect(runner, contains('DWMWA_NCRENDERING_POLICY'));
      expect(runner, contains('DWMNCRP_DISABLED'));
      expect(runner, contains('#ifndef DWMWA_NCRENDERING_POLICY'),
          reason: '旧 SDK 无定义时兜底');
      // 766 深灰边框拍板不变（守卫钉死，不得被顺手改成 NONE）。
      expect(runner, contains('kHimiCaptionBorderColor'),
          reason: '766 三色标题栏属性保留');
    });

    test('窗口显示后补设一次（DWM 会重置属性）', () {
      // Create() 里 UpdateTheme(window) + 其后 UpdateTheme(GetHandle()) 双点。
      final creates =
          RegExp(r'UpdateTheme\((window|GetHandle\(\))\)').allMatches(runner).length;
      expect(creates, greaterThanOrEqualTo(2),
          reason: '创建时 + 显示前各设一次（属性可能被 DWM 重置）');
    });
  });

  group('777/778 房间 Qt 窗无标题栏（回退 766 样式位方案）', () {
    test('778：setRoomChrome 只摘样式位，**不动** DWM NC 策略', () {
      final fn = qtWin.substring(qtWin.indexOf('void MpvWindow::setRoomChrome'));
      expect(fn, contains('WS_CAPTION'));
      expect(fn, contains('SWP_FRAMECHANGED'));
      expect(fn, isNot(contains('DWMWA_NCRENDERING_POLICY')),
          reason: '777 引入的 DWM 策略联动反而让标题栏回来（778 回退）');
      expect(fn, contains('if (next == style) return;'),
          reason: '766 幂等语义恢复（687 A3）');
      expect(fn, contains('applyHimiTitleBar(h)'),
          reason: '退房恢复单人态 HIMI 标题栏配色');
    });
  });

  group('778 ③ 任务栏联动已回退（只留 min/max）', () {
    test('parkQtPlayer 恢复纯隐藏（无任务栏最小化联动）', () {
      final park =
          msp.substring(msp.indexOf('static Future<void> parkQtPlayer'));
      expect(park, contains('setWindowVisible(false)'));
      expect(park, isNot(contains("setLinkedWindowState('minimized')")),
          reason: '778：任务栏最小化联动回退');
      expect(msp, isNot(contains('_qtEnteredTaskbar')));
      expect(msp, isNot(contains('markQtTaskbarEntered')));
    });

    test('QtWindowLink 只做 min/max（无焦点合并/任务栏归位）', () {
      // 注释里会提到「已回退」字样，故只断言**代码形态**不得出现。
      expect(link, isNot(contains('WindowControls.qtActive')),
          reason: '焦点合并已回退（778）');
      expect(link, isNot(contains('markQtTaskbarEntered()')));
      expect(link, contains("case 'minimized':"));
      expect(link, contains('windowManager.minimize()'));
      expect(link, contains("setLinkedWindowState(state)"));
    });

    test('778：房间三钮只留关闭', () {
      final ctrl =
          File('lib/services/window_controls.dart').readAsStringSync();
      expect(ctrl, contains('roomCloseOnly'));
      expect(ctrl, contains('setRoomCloseOnly'));
      final bar = src('lib/widgets/window_title_bar.dart');
      expect(bar, contains('WindowControls.roomCloseOnly'));
      final player = src('lib/screens/player/player_screen.dart');
      expect(player, contains('WindowControls.setRoomCloseOnly(true)'));
      expect(player, contains('WindowControls.setRoomCloseOnly(false)'));
    });

    test('778：主窗透明合成默认关（白条根因），仅按需开启', () {
      expect(runner, contains('void SetTransparentCompositing'));
      final childFn = runner.substring(
          runner.indexOf('void Win32Window::SetChildContent'));
      expect(childFn, isNot(contains('EnableTransparentWindowBackground(window_handle_)')),
          reason: '主窗默认不启用 {-1} 透明合成（子窗局部重绘会透出系统底色 = 白条）');
    });
  });
}

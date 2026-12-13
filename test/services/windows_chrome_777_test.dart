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

  group('777 ② 房间 Qt 窗无标题栏', () {
    test('setRoomChrome 同步切 DWM 非客户区策略', () {
      final fn = qtWin.substring(qtWin.indexOf('void MpvWindow::setRoomChrome'));
      expect(fn, contains('DWMWA_NCRENDERING_POLICY'));
      expect(fn, contains('DWMNCRP_DISABLED'), reason: '房间态停用');
      expect(fn, contains('DWMNCRP_ENABLED'), reason: '单人态恢复');
      // 幂等早退必须去掉：NC 策略变了也要发 FRAMECHANGED。
      expect(fn, isNot(contains('if (next == style) return;')),
          reason: 'style 无变化但 NC 策略变了也必须重绘');
      expect(fn, contains('SWP_FRAMECHANGED'));
    });
  });

  group('777 ③ 任务栏联动（最小化不丢条目）', () {
    test('parkQtPlayer 分两路：进过任务栏 → 最小化；否则隐藏', () {
      final park = msp.substring(msp.indexOf('static Future<void> parkQtPlayer'));
      expect(park, contains("setLinkedWindowState('minimized')"),
          reason: '进过任务栏必须最小化（hide 会丢条目）');
      expect(park, contains('setWindowVisible(false)'),
          reason: '未进过任务栏仍可隐藏（预热待命）');
      expect(msp, contains('_qtEnteredTaskbar'));
      expect(msp, contains('markQtTaskbarEntered'));
    });

    test('收到 Qt 态回报 / 显示 Qt 窗时标记已进任务栏', () {
      expect(link, contains('MpvSessionPlatform.markQtTaskbarEntered()'),
          reason: '联动回报即视为进过任务栏');
      final player = src('lib/screens/player/player_screen.dart');
      expect(player, contains('markQtTaskbarEntered()'),
          reason: '进房显示 Qt 窗即标记');
    });

    test('双向最小化/恢复映射仍在（两窗一起收、一起开）', () {
      expect(link, contains("case 'minimized':"));
      expect(link, contains('windowManager.minimize()'));
      expect(link, contains("case 'maximized':"));
      expect(link, contains('windowManager.restore()'));
      expect(link, contains("setLinkedWindowState(state)"),
          reason: 'Flutter → Qt 方向');
    });
  });
}

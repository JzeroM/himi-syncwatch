import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/window_controls.dart';

/// 796：**整树回退到 v1.6.86（bbe26902）后重做**——红线：
/// 「重做时不要动房间模式的标题栏」。
///
/// 设计：
/// - `WindowControls.frameless` **默认 false** = 系统标题栏（房间安全）；
/// - 只有「Windows + 非房间」才置 true（shell 启动 / 退房）；
/// - 进房间立刻置 false → runner `WM_NCCALCSIZE`/`WM_NCHITTEST` 走
///   DefWindowProc 标准几何，房间标题栏与 766 完全一致；
/// - Qt 侧 `setRoomChrome` 保持 766 原版（只摘样式位，无 DWM 属性）。
void main() {
  String src(String p) => File(p).readAsStringSync();
  final ctrl = src('lib/services/window_controls.dart');
  final runner = src('windows/runner/win32_window.cpp');
  final runnerH = src('windows/runner/win32_window.h');
  final flutterWin = src('windows/runner/flutter_window.cpp');
  final player = src('lib/screens/player/player_screen.dart');
  final qtWin = src('native/windows_qt_player/src/mpv_window.cpp');

  group('796 房间标题栏零改动（红线）', () {
    test('frameless 默认 false（系统标题栏）', () {
      expect(ctrl, contains('ValueNotifier<bool> frameless = ValueNotifier<bool>(false)'),
          reason: '默认必须是系统标题栏（房间安全）');
      expect(runnerH, contains('bool frameless_ = false;'));
    });

    test('runner 在 frameless=false 时完全不介入非客户区', () {
      final seg = runner.substring(runner.indexOf('case WM_NCCALCSIZE:'));
      expect(seg, contains('if (!frameless_)'));
      expect(
          RegExp(r'if \(!frameless_\) \{\s*return DefWindowProc').hasMatch(seg),
          isTrue,
          reason: '房间/默认：走 DefWindowProc 标准标题栏几何');
      final seg2 = runner.substring(runner.indexOf('case WM_NCHITTEST:'));
      expect(RegExp(r'if \(!frameless_\)').hasMatch(seg2), isTrue);
    });

    test('进房 setFrameless(false)；退房 true', () {
      expect(player, contains('WindowControls.setFrameless(false)'));
      expect(player, contains('WindowControls.setFrameless(true)'));
      // 进房分支必须先关掉自绘（顺序：false 在 _wireRoomQtAdapter 之前）。
      final enter = player.substring(
          player.indexOf('WindowControls.setFrameless(false)'));
      expect(enter.indexOf('_wireRoomQtAdapter'), lessThan(400));
    });

    test('Qt setRoomChrome 保持 766 原版（无 DWM 属性）', () {
      final fn = qtWin.substring(qtWin.indexOf('void MpvWindow::setRoomChrome'));
      expect(fn, isNot(contains('DWMWA_NCRENDERING_POLICY')),
          reason: '796：不得重新引入导致标题栏回归的 DWM 属性');
      expect(fn, contains('WS_CAPTION'));
    });
  });

  group('796 非房间自绘标题栏', () {
    test('通道命令齐 + setFrameless', () {
      for (final m in [
        'startDrag',
        'toggleMaximize',
        'minimize',
        'close',
        'systemMenu',
        'setFrameless',
      ]) {
        expect(ctrl, contains("'$m'"), reason: 'Dart 缺 $m');
        expect(flutterWin, contains('"$m"'), reason: 'runner 缺 $m');
      }
    });

    test('shell / app / inset 全由 frameless 门控', () {
      expect(src('lib/screens/shell/shell_side_drawer.dart'),
          contains('WindowControls.frameless'));
      expect(src('lib/core/app.dart'), contains('_FramelessWindowChrome'));
      expect(src('lib/widgets/window_chrome_inset.dart'),
          contains('WindowControls.frameless'));
    });

    test('启动即启用（非房间默认态）', () {
      expect(src('lib/main.dart'), contains('WindowControls.setFrameless(true)'));
    });

    test('796：原生播放器改动一并重做（安卓去胶囊 / 鸿蒙去内核）', () {
      final kt = src(
          'android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/NativePlayerScreenView.kt');
      expect(kt, contains('decodeChip.background = null'),
          reason: '771：解码去玻璃胶囊');
      expect(kt, contains('subtitleStyleChip.setTextColor(if (panel == PANEL_DISPLAY)'),
          reason: '771：显示调节改文字变色');
      final ets = src(
          'plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/HimiNativePlayerView.ets');
      expect(ets, contains("this.Chip('', this.decodeModeLabel(), 0, true,"),
          reason: '771：鸿蒙解码 plain');
      expect(ets, isNot(contains("this.Chip('', this.engineLabel")),
          reason: '772：鸿蒙去播放内核控件');
    });
  });
}

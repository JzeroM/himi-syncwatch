import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:himi_syncwatch/services/player/brightness_curve.dart';

void main() {
  group('803 亮度统一处理语义（三端同源纯函数）', () {
    test('感知曲线：端点不动、单调递增、低段放大', () {
      expect(PlayerBrightness.curve(0), 0);
      expect(PlayerBrightness.curve(1), 1);
      var prev = 0.0;
      for (var i = 1; i <= 20; i++) {
        final v = PlayerBrightness.curve(i / 20);
        expect(v, greaterThan(prev), reason: '必须单调（i=$i）');
        prev = v;
      }
      // 低段被压暗（同一滑杆位置比线性更暗 → 暗部变化更明显）。
      expect(PlayerBrightness.curve(0.2), closeTo(0.128, 1e-9));
      expect(PlayerBrightness.curve(0.5), closeTo(0.3875, 1e-9));
      expect(PlayerBrightness.curve(1.0), 1.0);
    });

    test('曲线反解：sliderFromApplied(curve(t)) == t', () {
      for (final t in [0.0, 0.1, 0.25, 0.5, 0.75, 0.9, 1.0]) {
        final applied = PlayerBrightness.curve(t);
        expect(PlayerBrightness.sliderFromApplied(applied), closeTo(t, 1e-6));
      }
    });

    test('mpv 视频亮度映射：50% = 原始（0），两端 ±100', () {
      expect(PlayerBrightness.mpvBrightness(0.5), 0);
      expect(PlayerBrightness.mpvBrightness(0.0), -100);
      expect(PlayerBrightness.mpvBrightness(1.0), 100);
      expect(PlayerBrightness.mpvBrightness(0.75), 50);
      // 越界钳制
      expect(PlayerBrightness.mpvBrightness(-1), -100);
      expect(PlayerBrightness.mpvBrightness(2), 100);
    });

    test('Kotlin 原生 UI 镜像公式（源码契约）', () {
      final kt = File(
        'android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/'
        'AndroidNativePlayerHost.kt',
      ).readAsStringSync();
      // 曲线同公式
      expect(kt, contains('v * (0.55 + 0.45 * v)'));
      // 反解闭式同式
      expect(kt, contains('0.3025 + 1.8 * a'));
      // 基准 = 真实亮度（不再硬编码 1.0）
      expect(kt, contains('currentBrightness01'));
      expect(kt, contains('Settings.System.SCREEN_BRIGHTNESS'));
      // 双窗写入（surface + 控件窗）
      expect(kt, contains('listOf(surfaceDialog, controlsDialog)'));
      // 失败不静默
      expect(kt, contains('亮度写入失败'));
    });

    test('手势柱条基准同步（不再恒 1.0 起步）', () {
      final view = File(
        'android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/'
        'NativePlayerScreenView.kt',
      ).readAsStringSync();
      expect(view, contains('syncDragBaseline()'));
      expect(view, contains('fun currentBrightness01()'));
    });

    test('Win Qt：mpv 视频亮度机制（映射 -100~+100）+ 控件还原', () {
      final cpp =
          File('native/windows_qt_player/src/mpv_window.cpp').readAsStringSync();
      expect(cpp, contains('void MpvWindow::setBrightness'));
      expect(cpp, contains('(clamped * 2.0 - 1.0) * 100.0'));
      expect(cpp, contains('"brightness"'));
      final h =
          File('native/windows_qt_player/src/mpv_window.h').readAsStringSync();
      expect(h, contains('Q_INVOKABLE void setBrightness(double brightness)'));
      final bottomBar =
          File('native/windows_qt_player/src/qml/BottomBar.qml').readAsStringSync();
      expect(bottomBar, contains('Icons.brightness'));
      expect(bottomBar, contains('playerState.brightness'));
      expect(bottomBar, contains('brightnessChanged'));
      final overlay =
          File('native/windows_qt_player/src/qml/Overlay.qml').readAsStringSync();
      expect(overlay, contains('mpvWindow.setBrightness'));
      expect(overlay, contains('adjustByWheel'));
      expect(overlay, contains('"brightness"'));
      // 不写系统亮度（拍板：mpv 视频亮度）
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(screen, contains('_wireQtBrightness'));
    });

    test('Flutter 侧亮度失败不静默 + 走统一曲线', () {
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(screen, contains('PlayerBrightness.curve(value)'));
      expect(screen, contains('亮度设置失败'));
    });
  });
}

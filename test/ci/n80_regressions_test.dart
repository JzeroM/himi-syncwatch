import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 698 N80 回归守卫：
/// 1. Windows 详情页返回：单人 Qt 播放中连弹两层（player+detail）回上一级。
/// 2. 置灰立即生效：去 hasMedia 时序依赖 + 停止时 provider 置 null。
/// 3. Qt HDR 日志去重 + 首帧信号只发一次。
/// 4. 安卓原生播放器锁钮自动隐藏（对齐 Flutter，锁仍仅手机模式）。
void main() {
  final detail =
      File('lib/screens/detail/detail_screen.dart').readAsStringSync();
  final player =
      File('lib/screens/player/player_screen.dart').readAsStringSync();
  final cpp = File('native/windows_qt_player/src/mpv_window.cpp').readAsStringSync();
  final native = File(
          'android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/NativePlayerScreenView.kt')
      .readAsStringSync();

  test('详情页返回：播放中 popUntil 一次回首页', () {
    expect(detail, contains('popUntil((r) => r.isFirst)'),
        reason: '播放中一次弹掉隐身 player + detail 回首页');
    expect(detail, contains('!widget.roomMode && qt != null && qt.isAlive'),
        reason: '仅单人 Qt 播放中回首页');
  });

  test('置灰立即生效：不再依赖 hasMedia', () {
    expect(detail, contains('final playingId = ref.watch(currentPlayingItemIdProvider)'));
    expect(detail, isNot(contains('!qt.hasMedia')),
        reason: 'hasMedia 是 Qt 加载后才变 true 且不响应式，导致置灰延后');
  });

  test('停止时清空当前播放资源（避免停止后残留置灰）', () {
    expect(player, contains('currentPlayingItemIdProvider.notifier).state = null'),
        reason: '退出时 provider 置 null');
  });

  test('Qt HDR 日志去重 + 首帧信号只发一次', () {
    expect(cpp, contains('lastHdrLog_'));
    expect(cpp, contains('actual != lastHdrLog_'),
        reason: '只在输出变化时打一行');
    expect(cpp, contains('firstFrameEmitted_'),
        reason: 'firstFrameRendered 只发一次');
  });

  test('安卓锁钮自动隐藏（对齐 Flutter，锁仅手机模式）', () {
    expect(native, contains('if (lastState.locked) {\n                setControlsVisible(true)'),
        reason: '锁定态点屏浮现锁钮 + 重起自动隐藏');
    expect(native, contains('bottomBar.visibility = if (controlsVisible) VISIBLE else GONE'),
        reason: '锁定态底栏也按 controlsVisible 显隐');
    expect(native, isNot(contains('if (!lastState.tvMode && lastState.locked) return')),
        reason: 'scheduleAutoHide 不再对锁定态 early-return');
    expect(native, contains('leadingGroup.visibility = if (!tv) VISIBLE else GONE'),
        reason: '锁控件仅手机模式（TV 下 GONE）');
  });
}
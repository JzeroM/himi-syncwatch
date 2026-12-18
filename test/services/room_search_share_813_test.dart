import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 813：房间内搜索/分享「等几秒」根治——Qt 让位补漏 + 点击即醒 + 打点闭环。
///
/// 两个实锤原因：
/// ① 678 原定「分享/搜索/确认框全被顶层 Qt 窗盖住」，当时只给分享/确认框
///   接了让位，**搜索页漏了**——点搜索后页面被 Qt 视频窗压住看不见，
///   几秒后层级变化才露出（体感「等几秒才出来」）。
/// ② 812 实锤帧饿死（引擎数秒不出帧）——弹窗/路由 push 也要等出帧才画。
///   点击路径补 `scheduleForcedFrame` 强制唤醒。
void main() {
  final player = File('lib/screens/player/player_screen.dart').readAsStringSync();
  final pubspec = File('pubspec.yaml').readAsStringSync();

  group('813 搜索 Qt 让位补漏（678 语义补全）', () {
    test('面板 header 搜索：push 前让位、返回后恢复', () {
      final idx = player.indexOf('roomCode: widget.roomCode!,');
      expect(idx, greaterThan(0));
      // 搜索 onTap 体（widget.roomCode! 那处 push）附近 700 字符
      final body = player.substring(idx - 500, idx + 700);
      expect(body, contains('_suspendQtForDialog()'));
      expect(body, contains('_resumeQtAfterDialog(await qtSuspendedFuture)'));
    });

    test('原生入口搜索：同样补 Qt 让位', () {
      final idx = player.indexOf('final resourceData = await pushRoomResourceSearch(context, roomCode: code);');
      expect(idx, greaterThan(0));
      final body = player.substring(idx - 500, idx + 300);
      expect(body, contains('_suspendQtForDialog()'));
      expect(body, contains('_resumeQtAfterDialog(await qtSuspendedFuture)'));
    });

    test('pushRoomResourceSearch 的两个调用点都配让位（全局清点）', () {
      final calls = RegExp('pushRoomResourceSearch\\(').allMatches(player).length;
      // 2 个调用点 + 1-2 处注释引用；调用点均已在上两测断言
      expect(calls, greaterThanOrEqualTo(2));
    });
  });

  group('813 点击即醒（帧饿死兜底）', () {
    test('_wakeOnTap 用 scheduleForcedFrame 强制出帧、不敲窗', () {
      final idx = player.indexOf('void _wakeOnTap(String reason)');
      expect(idx, greaterThan(0));
      final body = player.substring(idx, idx + 400);
      expect(body, contains('scheduleForcedFrame()'));
      // 点击路径禁止敲窗（同值 setSize 与弹窗布局并行会抖）
      expect(body, isNot(contains('setSize')));
    });

    test('搜索/分享/退出确认三入口都调 _wakeOnTap', () {
      expect(player, contains("_wakeOnTap('搜索')"));
      expect(player, contains("_wakeOnTap('分享')"));
      expect(player, contains("_wakeOnTap('退出确认')"));
    });
  });

  group('813 点击→界面首帧打点', () {
    test('_logClickToShow 成对打点（点击时刻 + 首帧时刻）', () {
      expect(player, contains('void _logClickToShow(String what)'));
      expect(player, contains("'[可感知] 点击\$what'"));
      expect(player, contains('界面首帧 +\${ms}ms'));
    });

    test('搜索/分享都接了打点', () {
      expect(player, contains("_logClickToShow('搜索')"));
      expect(player, contains("_logClickToShow('分享')"));
    });
  });

  group('813 回归锁', () {
    test('803 分享先弹后让位不回退（并行让位保留）', () {
      final idx = player.indexOf('Future<void> _showShareRoomDialog() async {');
      expect(idx, greaterThan(0));
      final body = player.substring(idx, idx + 1400);
      // 让位命令在 showDialog 之前同步发出（fire-and-forget 并行）
      expect(body, contains('final suspendedFuture = _suspendNativeUiForDialog();'));
      expect(body, contains('final qtSuspendedFuture = _suspendQtForDialog();'));
    });

    test('812 帧守卫/心跳不回退', () {
      expect(player, contains('void _armRoomFrameGuard(String reason)'));
      expect(player, contains('void _startRoomFrameHeartbeat()'));
      expect(player, contains('scheduleForcedFrame'));
    });
  });

  test('版本构建号单调递增（≥813）', () {
    final m = RegExp(r'version: 1\.7\.(\d+)\+(\d+)').firstMatch(pubspec);
    expect(m, isNotNull);
    expect(int.parse(m!.group(2)!), greaterThanOrEqualTo(813));
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 803：房间首开卡顿根治——RTM SDK 初始化必须离开平台线程。
///
/// 背景：`createAgoraRtmClient`（首次含 SDK 冷初始化）若在平台线程执行，
/// Win32 消息泵被堵 → 整个窗口「看得见点不动」（首开房间卡几秒的真因）。
/// 本测试是源码契约：Cmd 侧不允许再把 initialize/release 内联执行。
void main() {
  group('803 Windows RTM 初始化线程化（房间首开不再卡窗口）', () {
    final plugin = File(
      'plugins/himi_windows_rtm/windows/himi_windows_rtm_plugin.cpp',
    ).readAsStringSync();
    final header = File(
      'plugins/himi_windows_rtm/windows/himi_windows_rtm_plugin.h',
    ).readAsStringSync();

    test('initialize 走工作线程 + 任务回投（不再同步阻塞消息泵）', () {
      // 工作线程承载 SDK 调用
      expect(plugin, contains('workers_.emplace_back'));
      expect(header, contains('std::vector<std::thread> workers_'));
      // 结果回投平台线程
      expect(plugin, contains('PostTask('));
      expect(plugin, contains('kRtmTaskMessage'));
      expect(header, contains('kRtmTaskMessage'));
      expect(plugin, contains('DrainTasks()'));
      // 关键：initialize 分支里不再有内联同步调用
      final initStart = plugin.indexOf('if (method == "initialize")');
      expect(initStart, greaterThan(0));
      final initEnd = plugin.indexOf('if (method == "login")', initStart);
      final initBlock = plugin.substring(initStart, initEnd);
      expect(initBlock, contains('workers_.emplace_back'),
          reason: 'initialize 的 SDK 调用必须在工作线程里');
      expect(initBlock, isNot(contains('rtm_->Initialize(appId, userId);\n    result->')),
          reason: 'initialize 不得在平台线程内联执行 SDK 调用');
    });

    test('release 同样线程化', () {
      final relStart = plugin.indexOf('if (method == "release")');
      expect(relStart, greaterThan(0));
      final relEnd = plugin.indexOf('if (method == "getSdkInfo")', relStart);
      final relBlock = plugin.substring(relStart, relEnd);
      expect(relBlock, contains('workers_.emplace_back'));
      expect(relBlock, contains('rtm_->Release()'));
    });

    test('析构先 join 工作线程（防 detached 持悬空 this）', () {
      expect(plugin, contains('~HimiWindowsRtmPlugin'));
      final dtorStart = plugin.indexOf('HimiWindowsRtmPlugin::~HimiWindowsRtmPlugin');
      final dtorBlock = plugin.substring(dtorStart, dtorStart + 900);
      expect(dtorBlock, contains('join()'));
      expect(dtorBlock, contains('worker_mutex_'));
    });

    test('启动期预热（进房 RTM 建连提前完成）', () {
      final main = File('lib/main.dart').readAsStringSync();
      expect(main, contains('WindowsRtmClient.initialize'));
      expect(main, contains('himi_rtm_prewarm'));
    });

    test('分享弹窗先弹后让位（点击即有反馈）', () {
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      final start = screen.indexOf('Future<void> _showShareRoomDialog()');
      expect(start, greaterThan(0));
      final block = screen.substring(start, start + 1600);
      expect(block, contains('suspendedFuture'));
      expect(block, contains('qtSuspendedFuture'));
      expect(block, isNot(contains('final suspended = await _suspendNativeUiForDialog()')));
    });
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/window_controls.dart';

/// 780：房间态关闭按钮语义——点 ✕ → 弹「退出房间」确认框 → 确认后跳
/// Flutter 窗口。
///
/// 三条链路全部收敛到同一个确认框：
/// 1. 自绘 ✕（进房时序竞态下可能仍在渲染）→ [WindowControls.onCloseTap]
///    钩子 → `RoomExitRequest.request()`，**不发 WM_CLOSE**（确定性，
///    不依赖 setPreventClose 的异步时序——赌输 = 整个应用被关掉）；
/// 2. 系统标题栏 ✕ / Alt+F4 → window_manager close 事件 + setPreventClose
///    （既有链路，保留）；
/// 3. Qt 播放窗被关（原生 X/Alt+F4/被杀）→ `onProcessExited` → 同样弹
///    「退出房间」确认（旧行为：静默「回退内置播放器」，房间悬空）。
///
/// 确认后：关 Qt + 退页 + **跳 Flutter 窗口**（`_focusFlutterWindow`）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('himi/window_controls');
  final calls = <String>[];

  setUp(() {
    calls.clear();
    WindowControls.supportedOverride = () => true;
    WindowControls.onCloseTap = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
  });

  tearDown(() {
    WindowControls.supportedOverride = null;
    WindowControls.onCloseTap = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('780 自绘 ✕ 房间态走确认链路', () {
    test('onCloseTap 注册后 close() 只走钩子，不发 WM_CLOSE', () async {
      var hooked = 0;
      WindowControls.onCloseTap = () => hooked++;
      await WindowControls.close();
      expect(hooked, 1, reason: '房间态点 ✕ 应发起退出请求（弹确认框）');
      expect(calls, isEmpty,
          reason: '绝不发 close/WM_CLOSE——否则整个应用被关掉');
    });

    test('清空钩子后恢复普通 WM_CLOSE 语义', () async {
      WindowControls.onCloseTap = () {};
      WindowControls.onCloseTap = null;
      await WindowControls.close();
      expect(calls, contains('close'), reason: '非房间 ✕ 照旧关窗');
    });

    testWidgets('三钮 ✕ 点击端到端：钩子拦截（不落通道）', (tester) async {
      var hooked = 0;
      WindowControls.onCloseTap = () => hooked++;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Stack(children: [
            Positioned(
              top: 0,
              right: 0,
              child: Builder(builder: (context) {
                return IconButton(
                  key: const ValueKey('windowCaptionClose'),
                  onPressed: WindowControls.close,
                  icon: const Icon(Icons.close),
                );
              }),
            ),
          ]),
        ),
      ));
      await tester.tap(find.byKey(const ValueKey('windowCaptionClose')));
      await tester.pump();
      expect(hooked, 1);
      expect(calls, isEmpty);
    });
  });

  group('780 源码守卫（三条链路 + 跳 Flutter 窗口）', () {
    final player = File('lib/screens/player/player_screen.dart').readAsStringSync();
    final ctrl = File('lib/services/window_controls.dart').readAsStringSync();

    test('进房注册钩子 = RoomExitRequest.request', () {
      final seg = player.substring(
          player.indexOf('void _setupRoomCloseInterception'));
      expect(seg, contains('RoomExitRequest.attach()'));
      expect(seg, contains('WindowControls.onCloseTap = RoomExitRequest.request'),
          reason: '自绘 ✕ 必须确定性走退出确认');
      expect(seg, contains('setPreventClose(true)'),
          reason: '系统 ✕ / Alt+F4 的拦截保留');
    });

    test('退房/销毁清空钩子（两处 detach 都要清 + 归属比对）', () {
      final detachCount = RegExp(r'RoomExitRequest\.detach\(\);').allMatches(player).length;
      final clearCount =
          RegExp(r'WindowControls\.onCloseTap = null;').allMatches(player).length;
      expect(clearCount, greaterThanOrEqualTo(2),
          reason: '确认分支与 dispose 都要清（detaches=$detachCount）');
      // 781：清钩必须做归属比对——防旧 State 的 dispose 拆掉新 State
      // 刚注册的拦截（翻转重建真因的第二条腿）。
      final guardCount = RegExp(
              r'WindowControls\.onCloseTap == RoomExitRequest\.request')
          .allMatches(player)
          .length;
      expect(guardCount, greaterThanOrEqualTo(2),
          reason: '确认分支与 dispose 都要只清自己注册的钩子');
    });

    test('Qt 窗被关在房间态弹「退出房间」确认（不再静默回退）', () {
      final seg = player.substring(player.indexOf('void _wireRoomQtAdapter'));
      expect(seg, contains('adapter.onProcessExited'),
          reason: 'Qt 进程退出必须接房间语义');
      expect(seg, contains('RoomExitRequest.hasRoomListener'),
          reason: '确认/解散流程自己关 Qt 时不二次弹框');
      expect(seg, contains('RoomExitRequest.request()'));
    });

    test('确认后跳 Flutter 窗口（两条确认路径都调 _focusFlutterWindow）', () {
      expect(player, contains('_focusFlutterWindow'));
      final uses = RegExp(r'_focusFlutterWindow\(\)').allMatches(player).length;
      expect(uses, greaterThanOrEqualTo(3),
          reason: '定义 + 确认分支 + RequestExit 确认分支');
      final fn = player.substring(player.indexOf('Future<void> _focusFlutterWindow'));
      expect(fn.substring(0, 600), contains('windowManager.focus()'));
      expect(fn.substring(0, 600), contains('restore()'),
          reason: '最小化先还原再前置');
    });

    test('WindowControls.close 钩子短路（不发 WM_CLOSE）', () {
      expect(ctrl, contains('static VoidCallback? onCloseTap;'));
      final fn = ctrl.substring(ctrl.indexOf('static Future<void> close()'));
      expect(fn, contains('onCloseTap'));
      expect(fn, contains('hook()'));
    });
  });
}

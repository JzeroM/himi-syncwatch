import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 808：Windows 首次进房卡顿——进房前预摆位 + 玻璃降级（源码契约）。
///
/// 首开房间 3~4 秒卡、之后正常 = 一次性成本（着色器编译/窗口 surface
/// 重建）落在「用户准备点面板」的时刻。修法：
/// 1. 窗口几何/样式挪到 `push` 之前（`RoomSplitPrewarm`），房间页首帧
///    即最终几何；幂等（frameless 同态不重发、摆位已就绪不重复动窗口）
/// 2. 房间面板玻璃定向降级原生磨砂（`NativeFrostedScope`，零 shader 编译）
/// 3. 进房长帧看门狗（RoomJank）留证据
void main() {
  final roomMenu = File('lib/widgets/room_menu_button.dart').readAsStringSync();
  final player = File('lib/screens/player/player_screen.dart').readAsStringSync();
  final prewarm =
      File('lib/services/player/room_split_prewarm.dart').readAsStringSync();
  final windowControls =
      File('lib/services/window_controls.dart').readAsStringSync();

  group('808 进房前预摆位', () {
    test('开房/加入两个入口都在 push 之前调用 prepare()', () {
      // 开房
      final createIdx = roomMenu.indexOf('static Future<void> showCreateRoom');
      expect(createIdx, greaterThan(0));
      final createBody = roomMenu.substring(createIdx, createIdx + 2600);
      final prepareIdx = createBody.indexOf('RoomSplitPrewarm.prepare()');
      final pushIdx = createBody.indexOf("context.push(");
      expect(prepareIdx, greaterThan(0), reason: '开房入口缺预摆位');
      expect(pushIdx, greaterThan(prepareIdx), reason: '必须在 push 之前');

      // 加入
      final joinIdx = roomMenu.indexOf('static void showJoinRoomDialog');
      expect(joinIdx, greaterThan(0));
      final joinBody = roomMenu.substring(joinIdx, joinIdx + 6000);
      final joinPrepare = joinBody.indexOf('RoomSplitPrewarm.prepare()');
      final joinPush = joinBody.indexOf("context.push(");
      expect(joinPrepare, greaterThan(0), reason: '加入入口缺预摆位');
      expect(joinPush, greaterThan(joinPrepare), reason: '加入也要在 push 之前');
    });

    test('预摆位失败安全：超时/Qt 不可用 → applied=false，进房后原路兜底', () {
      expect(prewarm, contains('onTimeout: () => null'));
      expect(prewarm, contains('Qt 不可用，放弃'));
      expect(prewarm, contains('applied = false'));
      // 恢复点必须在改窗口之前记
      final captureIdx = prewarm.indexOf('restoreBounds = await windowManager.getBounds()');
      final boundsIdx = prewarm.indexOf('windowManager.setBounds(panelRect)');
      expect(captureIdx, greaterThan(0));
      expect(boundsIdx, greaterThan(captureIdx),
          reason: '先记原 bounds 再改窗口（否则退房恢复错）');
    });

    test('PlayerScreen：预摆位就绪则跳过进房后窗口操作，退房复位', () {
      final enterIdx = player.indexOf('Future<void> _enterRoomSplitLayout');
      expect(enterIdx, greaterThan(0));
      final enterBody = player.substring(enterIdx, enterIdx + 1400);
      expect(enterBody, contains('RoomSplitPrewarm.applied'));
      expect(enterBody, contains('_roomRestoreBounds = RoomSplitPrewarm.restoreBounds'),
          reason: '恢复点用预摆位前的 bounds（不能用已变形的当前 bounds）');
      // 幂等：摆位回调里已就绪 → 只补状态不重复动窗口
      final applyIdx = player.indexOf('Future<void> _applyRoomSplitLayout');
      final applyBody = player.substring(applyIdx, applyIdx + 900);
      expect(applyBody, contains('if (RoomSplitPrewarm.applied)'));
      final skipIdx = applyBody.indexOf('RoomSplitPrewarm.applied');
      final setBoundsIdx = applyBody.indexOf('setBounds');
      expect(setBoundsIdx, greaterThan(skipIdx),
          reason: '守卫必须在窗口操作之前');
      // 退房复位（否则下次进房恢复点错位）
      final exitIdx = player.indexOf('Future<void> _exitRoomSplitLayout');
      final exitBody = player.substring(exitIdx, exitIdx + 500);
      expect(exitBody, contains('RoomSplitPrewarm.debugReset()'));
      // 预摆位后未能进房 → 恢复窗口（防资源页卡死在面板宽）
      expect(prewarm, contains('static Future<void> abort()'));
      expect(roomMenu, contains('RoomSplitPrewarm.abort()'));
    });

    test('标题栏切换幂等（同态不重复发 FRAMECHANGED）', () {
      expect(windowControls,
          contains('frameless.value == value && _nativeApplied == value'),
          reason: '状态一致时跳过原生调用（重复 setFrameless = 白付帧重建）');
      expect(windowControls, contains('_nativeApplied = value'));
    });
  });

  group('808 进房长帧看门狗（RoomJank）', () {
    test('房间分支注册 5 秒 timings 回调，超 80ms 落日志，dispose 注销', () {
      expect(player, contains('_startRoomJankWatchdog()'));
      expect(player, contains("Duration(seconds: 5)"));
      expect(player, contains("'RoomJank'"));
      expect(player, contains('build > 80 || raster > 80'));
      expect(player, contains('removeTimingsCallback'));
    });

    test('RTM 各段有 [打点] 耗时（initialize/login/subscribe）', () {
      expect(player, contains('RTM initialize(host)'));
      expect(player, contains('RTM initialize(audience)'));
      expect(player, contains('RTM login'));
      expect(player, contains('RTM subscribe'));
    });
  });

  group('808 房间面板玻璃降级（NativeFrostedScope）', () {
    test('房间面板分支挂作用域（widget 测试见 room_native_frosted_808_test）',
        () {
      final idx = player.indexOf('Widget _buildRoomPanelOnly()');
      expect(idx, greaterThan(0));
      final body = player.substring(idx, idx + 700);
      expect(body, contains('NativeFrostedScope('),
          reason: '房间面板定向降级原生磨砂（非开关）');
    });

    test('作用域只作用于 Windows 且跳过折射管线', () {
      final glass =
          File('lib/widgets/glass/glass_container.dart').readAsStringSync();
      expect(glass, contains('class NativeFrostedScope'));
      expect(glass, contains('defaultTargetPlatform == TargetPlatform.windows'));
      expect(glass, contains('forceNativeFrosted || GlassContainer.useDesktopNativeGlass()'));
    });
  });
}

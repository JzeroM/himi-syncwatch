import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 810：首次开房卡几秒的取证 + Qt 首次显示提前（纯观测 + 只动 Qt 窗）。
///
/// 背景：808 证伪了玻璃假设（详情页开房走完整降级路径仍卡几秒）。
/// 剩余头号嫌疑 = Qt 播放窗首次 `showWindows` 全套（766 已知很贵、
/// 只首次贵——与「首次卡几秒、之后正常」签名吻合）。810：
/// 1. Qt 显示提前到 push 之前（**只动 Qt 窗，零主窗操作**——808 的
///    「缩窗杀 context」教训）
/// 2. RoomJank 长帧看门狗 + RTM 分段打点（纯观测）
void main() {
  final roomMenu = File('lib/widgets/room_menu_button.dart').readAsStringSync();
  final session =
      File('lib/services/player/mpv_session_platform.dart').readAsStringSync();
  final player = File('lib/screens/player/player_screen.dart').readAsStringSync();

  group('810 Qt 首次显示提前（只动 Qt 窗）', () {
    test('开房/加入三处 push 之前都调 showQtWindowForRoom', () {
      final pushes = <String>[
        // 开房
        "/player/_?roomCode=\${Uri.encodeComponent(roomCode)}&isHost=true",
        // 加入-手动
        "/player/_?roomCode=\${Uri.encodeComponent(code)}&isHost=false",
        // 加入-扫码
        "/player/_?roomCode=\${Uri.encodeComponent(result)}&isHost=false",
      ];
      for (final marker in pushes) {
        final pushIdx = roomMenu.indexOf(marker);
        expect(pushIdx, greaterThan(0), reason: '找不到 push: $marker');
        final showIdx =
            roomMenu.lastIndexOf('MpvSessionPlatform.showQtWindowForRoom();', pushIdx);
        expect(showIdx, greaterThan(0),
            reason: 'push 之前必须先发 Qt 显示（$marker）');
      }
    });

    test('showQtWindowForRoom 只动 Qt 窗——零主窗操作（808 教训回归锁）', () {
      final idx = session.indexOf('static void showQtWindowForRoom()');
      expect(idx, greaterThan(0));
      final body = session.substring(idx, idx + 900);
      expect(body, contains('adapter.setWindowVisible(true)'));
      // 主窗几何/样式操作一律禁止（808：缩窗跌破断点 → shell 换树
      // 杀掉调用方 context → 开房失败/卡手机布局）。
      for (final forbidden in [
        'windowManager.',
        'WindowControls.setFrameless',
        'setBounds',
        'setMaximumSize',
        'setMinimumSize',
        'RoomSplitPrewarm',
      ]) {
        expect(body, isNot(contains(forbidden)),
            reason: '预摆位禁止碰主窗：$forbidden');
      }
    });

    test('808 预摆位不得回归（入口零 windowManager/预摆位引用）', () {
      expect(roomMenu, isNot(contains('RoomSplitPrewarm')));
      expect(roomMenu, isNot(contains('windowManager.')));
      expect(File('lib/services/player/room_split_prewarm.dart').existsSync(),
          isFalse, reason: '预摆位文件已随 808 回退删除');
    });
  });

  group('810 取证打点（纯观测）', () {
    test('RoomJank 看门狗：进房 5 秒、build/raster > 80ms、dispose 注销', () {
      expect(player, contains('_startRoomJankWatchdog()'));
      expect(player, contains('Duration(seconds: 5)'));
      expect(player, contains("'RoomJank'"));
      expect(player, contains('build > 80 || raster > 80'));
      expect(player, contains('removeTimingsCallback'));
    });

    test('RTM 分段打点：initialize(host/audience)/login/subscribe', () {
      expect(player, contains('RTM initialize(host)'));
      expect(player, contains('RTM initialize(audience)'));
      expect(player, contains('RTM login'));
      expect(player, contains('RTM subscribe'));
    });

    test('Qt 提前显示有打点（发出时刻）', () {
      expect(session, contains('Qt 提前进房显示已发出'));
    });
  });
}

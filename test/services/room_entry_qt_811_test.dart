import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 811：消除「进房后等几秒才播报」的唯一实锤空洞 + 用户可感知时刻打点。
///
/// 810 日志取证结论：
/// - Flutter 全链路 <1s、RoomJank 零命中 → 不在 build/raster；
/// - RTM init 228 + login 411 + sub 171ms → 不在 RTM 各段；
/// - 唯一几秒空洞 = subscribe(55.960) → whoNow 人数更新(58.962) 的 3 秒尾巴。
/// - 玻璃假设（808 证伪）、Qt 压底（698 已豁免房间模式）均排除。
///
/// 811 修复：
/// 1. subscribe 后**立即** whoNow 校准，1/2/3/5s 降级为 presence 兜底；
/// 2. 三处「用户可感知时刻」打点（面板首帧 / 播报首条 / 人数首次），
///    下次日志直接与体感对表；
/// 3. host 播报文案非空名（fallback「房主」，URL 无 name 也不空）。
void main() {
  final player = File('lib/screens/player/player_screen.dart').readAsStringSync();
  final cpp = File('native/windows_qt_player/src/main.cpp').readAsStringSync();
  final pubspec = File('pubspec.yaml').readAsStringSync();

  group('811 消除 whoNow 3 秒尾巴', () {
    test('subscribe 后立即 _refreshOnlineCount + 重启兜底调度', () {
      expect(player, contains('_refreshOnlineCount(rtmService);'));
      expect(player, contains('_countRetryScheduler.restart();'));
      // 紧邻出现（立即校准 + 兜底重启），而非旧「延迟刷新」注释。
      final idx = player.indexOf('_refreshOnlineCount(rtmService);\n    _countRetryScheduler.restart();');
      expect(idx, greaterThan(0), reason: 'subscribe 后须立即校准并重启兜底');
      expect(player, isNot(contains('// 延迟刷新在线人数')));
    });

    test('旧的 3s Future.delayed whoNow 校准已移除', () {
      final idx = player.indexOf('Future.delayed(const Duration(seconds: 3), () {');
      if (idx >= 0) {
        // 若文件里仍存在其它 3s 延迟，须确认不与 _refreshOnlineCount 同块。
        final block = player.substring(idx, idx + 160);
        expect(block, isNot(contains('_refreshOnlineCount')),
            reason: '禁止再用 3s 延迟触发 whoNow 校准');
      }
    });

    test('CountRetryScheduler 1/2/3/5s 兜底序列保留', () {
      expect(player, contains('delaysSec: const [1, 2, 3, 5]'));
    });
  });

  group('811 用户可感知时刻打点', () {
    test('进房起点基准存在', () {
      expect(player, contains('DateTime? _roomEntryStart;'));
      expect(player, contains('_roomEntryStart = DateTime.now();'));
    });

    test('三处打点 label 齐全（面板首帧/播报首条/人数首次）', () {
      for (final label in [
        "'房间面板首帧可见'",
        "'播报板首条呈现'",
        "'在线人数首次呈现'",
      ]) {
        expect(player, contains(label), reason: '缺打点: $label');
      }
    });

    test('_markRoomPerceived 打点方法存在且落 Room 日志', () {
      expect(player, contains('void _markRoomPerceived(String label)'));
      expect(player, contains("'[可感知] \$label +\${ms}ms'"));
    });

    test('打点只打一次（三个 bool 门闩）', () {
      for (final flag in [
        '_roomPanelFrameMarked',
        '_roomBroadcastMarked',
        '_roomOnlineCountMarked',
      ]) {
        expect(player, contains('bool $flag = false'));
      }
    });
  });

  group('811 回归锁（已修问题不得回退）', () {
    test('host 播报文案非空名：audienceName 有房主/观众 fallback', () {
      expect(player, contains("_isHost ? '房主' : '观众'"));
      // 进房播报用 _audienceName（已 fallback），不再直接拼可能为空的字段。
      expect(player, contains("_addBroadcastMessage('\${_audienceName} 加入了房间')"));
    });

    test('Qt 房间模式压底豁免仍在（698 已修，不得回退）', () {
      expect(cpp, contains('!mpv.isRoomLinkageMode()'));
      expect(cpp, contains('房间模式不压底'));
    });

    test('810 Qt 提前显示 + RoomJank 看门狗仍在', () {
      expect(player, contains('_startRoomJankWatchdog()'));
      expect(player, contains("'RoomJank'"));
      final menu = File('lib/widgets/room_menu_button.dart').readAsStringSync();
      expect(menu, contains('MpvSessionPlatform.showQtWindowForRoom();'));
    });
  });

  test('版本构建号单调递增（≥811）', () {
    final m = RegExp(r'version: 1\.7\.(\d+)\+(\d+)').firstMatch(pubspec);
    expect(m, isNotNull);
    expect(int.parse(m!.group(2)!), greaterThanOrEqualTo(811));
  });
}

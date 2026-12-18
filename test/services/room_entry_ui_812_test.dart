import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 812：帧饿死根治——初值即正确 + 帧守卫/唤醒 + 帧心跳取证 + whoNow 降噪。
///
/// 812 日志实锤（himi_logs_20261218_132319）：
/// - join 播报/人数数据 00.688 就绪（setState 已发），UI 却 08.849 才画
///   （[可感知] 打点 +8958ms）——0.7s→8.8s 之间**零帧产出**，用户滚动才
///   恢复；不是数据迟到，是画面「忘了刷新」。
/// - 「xx 加入了房间」「1 人在线」两项本机就能确定，不该等 RTM。
///
/// 812 修法（机制无关 + 取证）：
/// 1. 初值即正确：join 播报 + 人数=1 提前到 initState（首帧即呈现）；
/// 2. 帧守卫：数据更新后 500ms 未出帧 = 帧饿死 → scheduleForcedFrame +
///    同值 setSize 敲窗唤醒（自愈）；
/// 3. 帧心跳：进房 12 秒每秒打点（距上帧/请求出帧/framesEnabled/面板态），
///    `hasScheduledFrame=true 却 1s 无帧` 精确判据，下轮日志定死机制；
/// 4. whoNow 查询失败返回 null（与「成功但空列表」区分），不再刷假日志。
void main() {
  final player = File('lib/screens/player/player_screen.dart').readAsStringSync();
  final service = File('lib/services/rtm_service.dart').readAsStringSync();
  final winBackend =
      File('lib/services/rtm/windows_rtm_backend.dart').readAsStringSync();
  final pubspec = File('pubspec.yaml').readAsStringSync();

  group('812 初值即正确（不等 RTM）', () {
    test('join 播报 + 人数=1 在 initState 同步段（_setupRoomSync 之前）', () {
      final initIdx = player.indexOf("_addBroadcastMessage('\${_audienceName} 加入了房间')");
      expect(initIdx, greaterThan(0), reason: 'join 播报必须存在');
      final syncIdx = player.indexOf('      _setupRoomSync();');
      expect(syncIdx, greaterThan(0));
      expect(initIdx, lessThan(syncIdx),
          reason: 'join 播报须在 _setupRoomSync() 调用之前（首帧即呈现）');

      final countIdx = player.indexOf('_onlineUserCount = _onlineUserIds.isEmpty ? 1 : _onlineUserIds.length;');
      expect(countIdx, greaterThan(0));
      expect(countIdx, lessThan(syncIdx),
          reason: '人数初值须在 _setupRoomSync() 之前');
    });

    test('join 播报全文件只出现一次（_setupRoomSync 不再重复播报）', () {
      final needle = "_addBroadcastMessage('\${_audienceName} 加入了房间')";
      expect(needle.allMatches(player).length, 1);
    });

    test('「在线人数首次呈现」mark 由 initState 注册', () {
      final markIdx = player.indexOf("_schedulePerceivedMark('在线人数首次呈现')");
      expect(markIdx, greaterThan(0));
      final syncIdx = player.indexOf('      _setupRoomSync();');
      expect(markIdx, lessThan(syncIdx));
    });
  });

  group('812 帧守卫与唤醒（自愈）', () {
    test('帧守卫：500ms 未出帧判饿死并唤醒', () {
      expect(player, contains('void _armRoomFrameGuard(String reason)'));
      expect(player, contains("[帧饿死] \$reason 数据更新后 500ms 未出帧——主动唤醒"));
    });

    test('唤醒手段：scheduleForcedFrame + 同值 setSize 敲窗', () {
      expect(player, contains('SchedulerBinding.instance.scheduleForcedFrame()'));
      expect(player, contains('windowManager.setSize(size)'));
      expect(player, contains('_pokeMainWindow'));
    });

    test('呈现打点与帧守卫合一（postFrame + 500ms 超时补记）', () {
      expect(player, contains('void _schedulePerceivedMark(String label)'));
      expect(player, contains("[帧饿死] \$label 超时 500ms 未出帧——主动唤醒"));
      expect(player, contains("（唤醒后）"));
    });

    test('播报/人数更新后布防帧守卫', () {
      expect(player, contains("_armRoomFrameGuard('播报更新')"));
      expect(player, contains("_armRoomFrameGuard('在线人数更新')"));
      expect(player, contains("_armRoomFrameGuard('进房初值')"));
    });
  });

  group('812 帧心跳（机制取证）', () {
    test('进房 12 秒每秒打点，含精确判据字段', () {
      expect(player, contains('void _startRoomFrameHeartbeat()'));
      expect(player, contains('[帧心跳#\$ticks]'));
      expect(player, contains('hasScheduledFrame'));
      expect(player, contains('framesEnabled'));
      expect(player, contains('ticks > 12'));
    });

    test('心跳判据：已请求出帧却 1s+ 无帧 → 强制唤醒', () {
      expect(player, contains('scheduled && gap > 1000'));
      expect(player, contains("[帧饿死] 心跳检出"));
    });

    test('timings 回调持续刷新 _lastRoomFrameAt，dispose 取消心跳', () {
      expect(player, contains('_lastRoomFrameAt = DateTime.now();'));
      expect(player, contains('_roomFrameHeartbeat?.cancel();'));
    });
  });

  group('812 whoNow 查询失败降噪', () {
    test('getOnlineUserIds 返回 nullable（null=查询失败）', () {
      expect(service, contains('Future<List<String>?> getOnlineUserIds'));
    });

    test('windows 后台失败返回 null（不再回退缓存冒充成功）', () {
      expect(winBackend, contains('Future<List<String>?> getOnlineIds'));
      expect(winBackend, contains('查询在线用户失败'));
      // 失败分支必须 return null
      final failIdx = winBackend.indexOf('查询在线用户失败');
      final tail = winBackend.substring(failIdx, failIdx + 120);
      expect(tail, contains('return null;'));
    });

    test('_refreshOnlineCount 对 null 跳过校准且不刷假日志', () {
      expect(player, contains('if (ids == null)'));
      expect(player, contains('whoNow 查询失败'));
    });
  });

  test('版本构建号单调递增（≥812）', () {
    final m = RegExp(r'version: 1\.7\.(\d+)\+(\d+)').firstMatch(pubspec);
    expect(m, isNotNull);
    expect(int.parse(m!.group(2)!), greaterThanOrEqualTo(812));
  });
}

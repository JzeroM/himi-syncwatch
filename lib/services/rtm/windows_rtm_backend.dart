import 'dart:async';

import 'package:agora_rtm/agora_rtm.dart';
import 'package:himi_syncwatch/core/app_close_gate.dart';
import 'package:himi_syncwatch/services/log_service.dart';
import 'package:himi_syncwatch/services/rtm/rtm_backend.dart';
import 'package:himi_windows_rtm/himi_windows_rtm.dart';

/// Windows 后端：桥接 himi_windows_rtm 插件（Agora RTM C++ SDK 2.2.5）。
///
/// presence 的 type 在 C++ 侧为 int（RTM_PRESENCE_EVENT_TYPE），
/// 与 RtmPresenceEventType 枚举索引一一对应（@JsonValue 同序）。
///
/// 713（H2）：所有出站调用过 [AppCloseGate] 闸——关闭开始后不再发起
/// 任何 RTM 通道调用（应答会撞上引擎拆除 → flutter_windows.dll 崩溃），
/// dispose 只做本地收尾、不发 release 通道。
class WindowsRtmBackend implements RtmBackend {
  bool _ready = false;
  // 查询失败时保留上次成功值，避免一次失败把正确人数清成 0
  int _lastOnlineCount = 0;
  List<String> _lastOnlineIds = const [];

  final StreamController<Map<String, dynamic>> _messageController =
      StreamController.broadcast();
  final StreamController<Map<String, dynamic>> _presenceController =
      StreamController.broadcast();
  StreamSubscription<Map<String, dynamic>>? _eventSubscription;

  @override
  bool get isSupported => true;

  @override
  bool get isReady => _ready;

  @override
  Stream<Map<String, dynamic>> get messageStream => _messageController.stream;

  @override
  Stream<Map<String, dynamic>> get presenceStream => _presenceController.stream;

  void _ensureListening() {
    if (_eventSubscription != null) return;
    _eventSubscription = WindowsRtmClient.events.listen(
      (event) {
        switch (event['event']) {
          case 'message':
            _messageController.add({
              'publisher': '${event['publisher'] ?? ''}',
              'message': '${event['message'] ?? ''}',
            });
          case 'presence':
            final typeIndex = event['type'];
            if (typeIndex is int &&
                typeIndex >= 0 &&
                typeIndex < RtmPresenceEventType.values.length) {
              _presenceController.add({
                'type': RtmPresenceEventType.values[typeIndex],
                'publisher': '${event['publisher'] ?? ''}',
              });
            }
          case 'connection':
            LogService().log('RTM', '连接状态: ${event['state']}');
          case 'result':
            // 结果事件由 WindowsRtmClient.invokeForResult 按 requestId 消费
            break;
        }
      },
      onError: (Object error) {
        LogService().log('RTM', 'Windows 事件流错误: $error');
      },
    );
  }

  @override
  Future<void> initialize({required String appId, required String userId}) async {
    if (AppCloseGate.isSealed) return;
    _ensureListening();
    final ok = await WindowsRtmClient.initialize(appId: appId, userId: userId);
    _ready = ok;
    if (ok) {
      LogService().log('RTM', 'Windows 初始化成功, userId: $userId');
    } else {
      LogService().log('RTM', 'Windows 初始化失败');
    }
  }

  @override
  Future<bool> login(String appId, {String? token}) async {
    if (!_ready || AppCloseGate.isSealed) return false;
    final result =
        await WindowsRtmClient.invokeForResult('login', {'token': token ?? ''});
    final ok = result['ok'] == true;
    LogService().log('RTM', ok ? '登录成功' : '登录失败: ${result['reason']}');
    return ok;
  }

  @override
  Future<void> logout() async {
    if (!_ready || AppCloseGate.isSealed) return;
    await WindowsRtmClient.logout();
    LogService().log('RTM', '登出完成');
  }

  @override
  Future<bool> subscribe(String channel) async {
    if (!_ready || AppCloseGate.isSealed) return false;
    var result =
        await WindowsRtmClient.invokeForResult('subscribe', {'channel': channel});
    if (result['ok'] != true) {
      // 竞态防御：onLoginResult 与 connection connected 几乎同时到达，
      // 首次订阅可能早于服务真正就绪，500ms 后重试一次
      LogService().log('RTM', '订阅失败: ${result['reason']}，500ms 后重试');
      await Future<void>.delayed(const Duration(milliseconds: 500));
      result =
          await WindowsRtmClient.invokeForResult('subscribe', {'channel': channel});
    }
    final ok = result['ok'] == true;
    if (ok) {
      LogService().log('RTM', '订阅频道: $channel');
    } else {
      LogService().log('RTM', '订阅失败(重试后): ${result['reason']}');
    }
    return ok;
  }

  @override
  Future<void> unsubscribe(String channel) async {
    if (!_ready || AppCloseGate.isSealed) return;
    await WindowsRtmClient.unsubscribe(channel);
    LogService().log('RTM', '取消订阅: $channel');
  }

  @override
  Future<bool> publish(String channel, String message) async {
    if (!_ready || AppCloseGate.isSealed) return false;
    return WindowsRtmClient.publish(channel, message);
  }

  @override
  Future<int> getOnlineCount(String channel) async {
    if (!_ready || AppCloseGate.isSealed) return _lastOnlineCount;
    final result = await WindowsRtmClient.invokeForResult(
        'getOnlineUsers', {'channel': channel});
    if (result['ok'] != true) {
      LogService().log('RTM', '查询在线人数失败: ${result['reason']}');
      return _lastOnlineCount;
    }
    final count = result['count'] is int ? result['count'] as int : 0;
    _lastOnlineCount = count;
    return count;
  }

  @override
  Future<List<String>> getOnlineIds(String channel) async {
    if (!_ready || AppCloseGate.isSealed) return _lastOnlineIds;
    final result = await WindowsRtmClient.invokeForResult(
        'getOnlineUsers', {'channel': channel});
    if (result['ok'] != true) {
      LogService().log('RTM', '查询在线用户失败: ${result['reason']}');
      return _lastOnlineIds;
    }
    final ids = (result['userIds'] as List?)?.cast<String>() ?? const <String>[];
    _lastOnlineIds = ids;
    return ids;
  }

  @override
  Future<String> setChannelMetadata({
    required String channelName,
    required Map<String, String> metadata,
  }) async {
    if (!_ready || AppCloseGate.isSealed) return 'storage_null';
    return WindowsRtmClient.setChannelMetadata(
      channel: channelName,
      metadata: metadata,
    );
  }

  @override
  Future<(Map<String, String>, String)> getChannelMetadata(
      String channelName) async {
    if (!_ready || AppCloseGate.isSealed) {
      return (const <String, String>{}, 'storage_null');
    }
    return WindowsRtmClient.getChannelMetadata(channelName);
  }

  @override
  Future<void> dispose() async {
    _ready = false;
    await _eventSubscription?.cancel();
    _eventSubscription = null;
    // 713（H2）：关闭期不发 release 通道（应答撞引擎拆除即崩），
    // 原生侧资源随进程退出回收；非关闭路径（房间退出）正常释放。
    if (!AppCloseGate.isSealed) {
      try {
        await WindowsRtmClient.release();
      } catch (e) {
        LogService().log('RTM', 'release 失败（容错）: $e');
      }
    }
    await _messageController.close();
    await _presenceController.close();
  }
}

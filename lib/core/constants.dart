class AppConstants {
  // Emby API
  static const String embyApiKeyHeader = 'X-Emby-Authorization';
  static const String embyTokenHeader = 'X-Emby-Token';

  // 声网 RTM
  static const int rtmHeartbeatIntervalMs = 5000;
  static const double syncThresholdMicro = 0.3;
  static const double syncThresholdMedium = 1.0;

  // 消息类型
  static const String msgTypeHeartbeat = 'heartbeat';
  static const String msgTypeCommand = 'command';
  static const String msgTypeJoin = 'join';
  static const String msgTypeLeave = 'leave';
  static const String msgTypePlayInfo = 'playInfo';
  static const String msgTypeTokenRequest = 'tokenRequest';
  static const String msgTypeTokenResponse = 'tokenResponse';
  static const String msgTypeRoomInfo = 'roomInfo';

  // 指令动作
  static const String actionPlay = 'play';
  static const String actionPause = 'pause';
  static const String actionSeek = 'seek';
  static const String actionRate = 'rate';
  static const String actionSwitchEpisode = 'switchEpisode';
  static const String actionRemoveEpisode = 'removeEpisode';
  static const String actionRequestRoomInfo = 'requestRoomInfo';
  static const String actionSyncPlay = 'syncPlay';
  static const String actionRoomDestroyed = 'roomDestroyed';
  static const String actionAddResource = 'addResource';

  /// 700：观众取流失效（链接过期/不可达）→ 请求房主重签新链并回 syncPlay。
  /// 旧版本对端收到未知 action 一律忽略（观众回退原地重载，协议兼容）。
  static const String actionRequestPlayLink = 'requestPlayLink';

  // 时钟校准（NTP-lite 往返握手）
  static const String actionTimePing = 'timePing';
  static const String actionTimePong = 'timePong';

  /// 观众时钟校准探测周期。
  static const int clockSyncIntervalMs = 30000;

  /// 校准失败（短暂无响应）重试间隔。
  static const int clockSyncRetryMs = 3000;
}

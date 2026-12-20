import 'server_route.dart';

/// 服务器类型常量（[EmbyServerConfig.serverType]）。
class ServerTypes {
  ServerTypes._();

  /// Emby 媒体服务器（默认；旧数据无字段按此回落）。
  static const String emby = 'emby';

  /// 飞牛影视（飞牛 NAS fnOS 自带影视管理，FnNas）。
  static const String fnos = 'fnos';

  static const List<String> values = [emby, fnos];

  static bool isValid(String? v) => v == emby || v == fnos;
}

class EmbyServerConfig {
  final String id;

  /// 服务器类型（[ServerTypes]）；旧数据无此字段 → [ServerTypes.emby]。
  final String serverType;

  /// 登录密码（飞牛影视自动重登用，存 secure storage；Emby 不存）。
  final String? password;
  final String serverUrl;
  final String serverName;
  final String serverId;
  final String username;
  final String? accessToken;
  final String? userId;

  /// 备用线路（有序；不含主线路，主线路恒为 [serverUrl]）。
  final List<ServerRoute> routes;

  /// 当前激活线路 URL；null = 使用主线路 [serverUrl]。
  final String? activeRouteUrl;

  /// 自动故障转移：当前线路 API 连续失败时自动切到延迟最低的可达线路。
  final bool autoFailover;

  /// STRM 直链播放：开启后优先使用服务器返回的直链地址（DirectStreamUrl /
  /// .strm 内容 URL）作为播放地址，服务器不兼容时回退代理取流。
  final bool strmDirectPlay;

  /// 824：多线程加速（本地多段代理）——**仅对该服务器生效，默认关**。
  ///
  /// 针对限速的网盘服（天翼/青海 CDN 等）：播放器仍读同一个 URL，但由本机
  /// 代理在后台开 2 条 256MB 长 Range + 1 条备用热连接，避开单连接限速。
  /// 关闭时**完全走原直连路径**（零影响、零额外连接）。
  final bool multiConnEnabled;

  /// 824：块大小（MB）——256 为默认（大 Range 有利于 CDN 逐步爬速），
  /// 128 更保守（风控风险更低）。
  final int multiConnBlockMb;

  /// 699：自定义 User-Agent（可选；空 = 默认 kEmbyUserAgent）。
  ///
  /// 媒体中转/CDN 网关可能按 UA 关键词白名单拦截热链（各家中转规则
  /// 不同），被拦时可在服务器设置里填该网关放行的 UA 自救。
  final String? userAgent;

  EmbyServerConfig({
    required this.id,
    this.serverType = ServerTypes.emby,
    this.password,
    required this.serverUrl,
    required this.serverName,
    required this.serverId,
    required this.username,
    this.accessToken,
    this.userId,
    this.routes = const [],
    this.activeRouteUrl,
    this.autoFailover = true,
    this.strmDirectPlay = false,
    this.multiConnEnabled = false,
    this.multiConnBlockMb = 256,
    this.userAgent,
  });

  EmbyServerConfig copyWith({
    String? serverType,
    String? password,
    bool clearPassword = false,
    String? serverUrl,
    String? serverName,
    String? serverId,
    String? username,
    String? accessToken,
    String? userId,
    List<ServerRoute>? routes,
    String? activeRouteUrl,
    bool clearActiveRoute = false,
    bool? autoFailover,
    bool? strmDirectPlay,
    bool? multiConnEnabled,
    int? multiConnBlockMb,
    String? userAgent,
    bool clearUserAgent = false,
  }) {
    return EmbyServerConfig(
      id: id,
      serverType: serverType ?? this.serverType,
      password: clearPassword ? null : (password ?? this.password),
      serverUrl: serverUrl ?? this.serverUrl,
      serverName: serverName ?? this.serverName,
      serverId: serverId ?? this.serverId,
      username: username ?? this.username,
      accessToken: accessToken ?? this.accessToken,
      userId: userId ?? this.userId,
      routes: routes ?? this.routes,
      activeRouteUrl:
          clearActiveRoute ? null : (activeRouteUrl ?? this.activeRouteUrl),
      autoFailover: autoFailover ?? this.autoFailover,
      strmDirectPlay: strmDirectPlay ?? this.strmDirectPlay,
      multiConnEnabled: multiConnEnabled ?? this.multiConnEnabled,
      multiConnBlockMb: multiConnBlockMb ?? this.multiConnBlockMb,
      userAgent: clearUserAgent ? null : (userAgent ?? this.userAgent),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'serverType': serverType,
        'password': password,
        'serverUrl': serverUrl,
        'serverName': serverName,
        'serverId': serverId,
        'username': username,
        'accessToken': accessToken,
        'userId': userId,
        'routes': routes.map((r) => r.toJson()).toList(),
        'activeRouteUrl': activeRouteUrl,
        'autoFailover': autoFailover,
        'strmDirectPlay': strmDirectPlay,
        'multiConnEnabled': multiConnEnabled,
        'multiConnBlockMb': multiConnBlockMb,
        'userAgent': userAgent,
      };

  factory EmbyServerConfig.fromJson(Map<String, dynamic> json) {
    return EmbyServerConfig(
      id: json['id'] ?? '',
      serverType: ServerTypes.isValid(json['serverType'] as String?)
          ? json['serverType'] as String
          : ServerTypes.emby,
      password: json['password'] as String?,
      serverUrl: json['serverUrl'] ?? '',
      serverName: json['serverName'] ?? '',
      serverId: json['serverId'] ?? '',
      username: json['username'] ?? '',
      accessToken: json['accessToken'],
      userId: json['userId'],
      routes: (json['routes'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(ServerRoute.fromJson)
              .toList() ??
          const [],
      activeRouteUrl: json['activeRouteUrl'] as String?,
      autoFailover: json['autoFailover'] as bool? ?? true,
      strmDirectPlay: json['strmDirectPlay'] as bool? ?? false,
      // 824：旧存档无这两项 → 默认关闭（零影响）。
      multiConnEnabled: json['multiConnEnabled'] as bool? ?? false,
      multiConnBlockMb: (json['multiConnBlockMb'] as num?)?.toInt() ?? 256,
      userAgent: json['userAgent'] as String?,
    );
  }

  bool get isAuthenticated => accessToken != null && userId != null;

  String get label => serverName.isNotEmpty ? serverName : serverUrl;

  /// API 基地址：激活线路 URL，未激活时主线路。
  String get effectiveUrl => activeRouteUrl ?? serverUrl;

  /// 激活的备用线路；未激活/激活的是主线路时 null。
  ServerRoute? get activeRoute {
    final u = activeRouteUrl;
    if (u == null) return null;
    for (final r in routes) {
      if (r.url == u) return r;
    }
    return null;
  }

  /// 媒体基地址（取流/字幕/图片）：激活线路是反代 → 直连主线路
  /// （省反代带宽）；直连线路或主线路 → 与 [effectiveUrl] 相同。
  String get mediaUrl {
    final route = activeRoute;
    if (route != null && route.isReverseProxy) return serverUrl;
    return effectiveUrl;
  }
}

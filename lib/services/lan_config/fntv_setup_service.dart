import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/services/emby_auth_service.dart';
import 'package:himi_syncwatch/services/fntv/fntv_auth.dart';
import 'package:himi_syncwatch/services/fntv/fntv_client.dart';
import 'package:uuid/uuid.dart';

final fnTvSetupServiceProvider = Provider<FnTvSetupService>((ref) {
  return FnTvSetupService(
    authService: ref.read(embyAuthServiceProvider),
    serverListNotifier: ref.read(embyServerListProvider.notifier),
    configNotifier: ref.read(embyConfigProvider.notifier),
    readServers: () => ref.read(embyServerListProvider),
  );
});

/// 700：飞牛影视（FnNas）服务器接入——登录验证 + 落盘 + 激活。
///
/// 与 [EmbySetupService.addAndActivate] 同构（ping/authenticate 换成
/// FnTv `login` 换 token），持久化走同一套 `session_*` secure storage。
///
/// 注意：`serverId` 取 `fnStringToUuid('$url|$username')`（稳定唯一）——
/// session 以 serverId 为键、启动重建按它去重，空串会让多台飞牛互覆盖。
class FnTvSetupService {
  FnTvSetupService({
    required this.authService,
    required this.serverListNotifier,
    required this.configNotifier,
    required this.readServers,
    FnTvClient Function(String baseUrl, String username, String password,
            void Function(String token)? onToken)?
        clientFactory,
  }) : _clientFactory = clientFactory ?? _defaultFactory;

  final EmbyAuthService authService;
  final EmbyServerListNotifier serverListNotifier;
  final EmbyConfigNotifier configNotifier;
  final List<EmbyServerConfig> Function() readServers;
  final FnTvClient Function(String baseUrl, String username, String password,
      void Function(String token)? onToken) _clientFactory;

  static FnTvClient _defaultFactory(String baseUrl, String username,
          String password, void Function(String token)? onToken) =>
      FnTvClient(
        baseUrl: baseUrl,
        username: username,
        password: password,
        onTokenRefresh: onToken,
      );

  /// 登录验证 [serverUrl]，保存会话后加入列表并设为当前激活服务器。
  ///
  /// [serverName] 备注名，为空时用「飞牛影视」。失败抛 [FnTvException]。
  Future<EmbyServerConfig> addAndActivate({
    required String serverUrl,
    required String username,
    required String password,
    String? serverName,
    String? userAgent,
  }) async {
    final url = serverUrl.trim();
    final user = username.trim();
    if (url.isEmpty || user.isEmpty) {
      throw const FnTvException('服务器地址和用户名不能为空');
    }

    final serverId = fnStringToUuid('$url|$user');
    final client = _clientFactory(url, user, password, (t) {});
    String token;
    try {
      token = await client.login();
      // 【D·实测】新库刮削后媒体不进搜索索引（0 命中根因）→ 连接成功后
      // 静默重建一次（幂等维护，网页 UI 亦有此按钮；rebuild 后 385 部电影
      // 立即可搜）。失败不影响添加流程。
      try {
        await client.searchRebuild();
      } on FnTvException {
        // 忽略：旧版服务器无此端点
      }
    } finally {
      client.dispose();
    }

    final displayName = (serverName != null && serverName.trim().isNotEmpty)
        ? serverName.trim()
        : '飞牛影视';
    final configId = 'srv_${const Uuid().v4().substring(0, 8)}';

    // 同地址同用户重复添加 → 删旧（与 Emby 流程的 serverId 去重同语义）。
    final duplicates =
        readServers().where((s) => s.serverId == serverId).toList();
    for (final old in duplicates) {
      await authService.deleteSession(old.serverId);
      serverListNotifier.removeServer(old.id);
    }

    final config = EmbyServerConfig(
      id: configId,
      serverType: ServerTypes.fnos,
      password: password.isEmpty ? null : password,
      serverUrl: url,
      serverName: displayName,
      serverId: serverId,
      username: user,
      accessToken: token,
      userId: user,
      userAgent: userAgent?.trim().isEmpty ?? true ? null : userAgent!.trim(),
    );

    await authService.saveSession(
      serverId: serverId,
      serverUrl: url,
      serverName: displayName,
      userId: user,
      username: user,
      accessToken: token,
      id: config.id,
      serverType: config.serverType,
      password: config.password,
      userAgent: config.userAgent,
    );

    serverListNotifier.addServer(config);
    configNotifier.setConfig(config);
    await authService.saveSelectedServerId(config.id);
    return config;
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/server_route.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/services/danmaku/danmaku_server.dart';
import 'package:himi_syncwatch/services/emby_error.dart';
import 'package:himi_syncwatch/services/lan_config/emby_setup_service.dart';
import 'package:himi_syncwatch/services/lan_config/fntv_setup_service.dart';
import 'package:himi_syncwatch/services/lan_config/lan_config_server.dart';
import 'package:himi_syncwatch/services/server_route_service.dart';

/// 局域网扫码配置状态。
class LanConfigState {
  const LanConfigState({
    this.running = false,
    this.url,
    this.ips = const [],
    this.port,
    this.lastOk,
    this.lastMessage,
  });

  final bool running;
  final String? url;
  final List<String> ips;
  final int? port;

  /// 最近一次手机提交结果：null=尚未提交。
  final bool? lastOk;
  final String? lastMessage;

  LanConfigState copyWith({
    bool? running,
    String? url,
    List<String>? ips,
    int? port,
    bool? lastOk,
    String? lastMessage,
  }) {
    return LanConfigState(
      running: running ?? this.running,
      url: url ?? this.url,
      ips: ips ?? this.ips,
      port: port ?? this.port,
      lastOk: lastOk ?? this.lastOk,
      lastMessage: lastMessage ?? this.lastMessage,
    );
  }
}

/// 扫码配置服务生命周期 + 手机提交结果。
///
/// 构造注入 [embyHandler]/[danmakuHandler]/[routeHandler]/[tmdbHandler]
/// （由 provider 层接真实落库逻辑），内部包装一层记录成功/失败到状态，
/// 供二维码页展示。
class LanConfigNotifier extends StateNotifier<LanConfigState> {
  LanConfigNotifier({
    required Future<String?> Function(Map<String, dynamic> body) embyHandler,
    Future<String?> Function(Map<String, dynamic> body)? fntvHandler,
    Future<String?> Function(Map<String, dynamic> body)? danmakuHandler,
    Future<String?> Function(Map<String, dynamic> body)? routeHandler,
    Future<String?> Function(Map<String, dynamic> body)? tmdbHandler,
    int basePort = 17890,
  }) : super(const LanConfigState()) {
    _server = LanConfigServer(
      basePort: basePort,
      onEmby: (body) =>
          _guard(embyHandler, body, successMessage: '配置成功，已应用到电视'),
      onFntv: fntvHandler == null
          ? null
          : (body) =>
              _guard(fntvHandler, body, successMessage: '飞牛影视已连接并激活'),
      onDanmaku: danmakuHandler == null
          ? null
          : (body) =>
              _guard(danmakuHandler, body, successMessage: '弹幕源已配置'),
      onRoute: routeHandler == null
          ? null
          : (body) => _guard(routeHandler, body, successMessage: '备用线路已添加'),
      onTmdb: tmdbHandler == null
          ? null
          : (body) => _guard(tmdbHandler, body, successMessage: 'TMDB 配置已保存'),
    );
  }

  /// 扫码添加线路的目标服务器本地配置 id（QR 页打开时注入）。
  String? routeTargetServerId;

  late final LanConfigServer _server;

  LanConfigServer get server => _server;

  Future<String?> _guard(
    Future<String?> Function(Map<String, dynamic> body) handler,
    Map<String, dynamic> body, {
    required String successMessage,
  }) async {
    try {
      final error = await handler(body);
      _record(error == null, error ?? successMessage);
      return error;
    } catch (e) {
      _record(false, friendlyEmbyError(e));
      rethrow;
    }
  }

  void _record(bool ok, String message) {
    if (!mounted) return;
    state = state.copyWith(lastOk: ok, lastMessage: message);
  }

  Future<void> start() async {
    if (state.running) return;
    try {
      await _server.start();
      if (!mounted) return;
      state = state.copyWith(
        running: true,
        url: _server.url,
        ips: _server.ips,
        port: _server.port,
      );
    } catch (e) {
      _record(false, '扫码服务启动失败：$e');
    }
  }

  Future<void> stop() async {
    await _server.stop();
    if (mounted) state = const LanConfigState();
  }
}

/// 扫码服务首选端口（测试可 override 为 0 走随机端口）。
final lanConfigBasePortProvider = Provider<int>((_) => 17890);

final lanConfigProvider =
    StateNotifierProvider<LanConfigNotifier, LanConfigState>((ref) {
  String asString(dynamic v) => v is String ? v : '';

  late final LanConfigNotifier notifier;
  notifier = LanConfigNotifier(
    basePort: ref.watch(lanConfigBasePortProvider),
    embyHandler: (body) async {
      await ref.read(embySetupServiceProvider).addAndActivate(
            serverUrl: asString(body['url']),
            username: asString(body['username']),
            password: asString(body['password']),
            serverName: asString(body['name']),
            // 805：与手机端表单一致，支持自定义 UA（网关白名单场景）。
            userAgent: asString(body['userAgent']).trim(),
          );
      return null;
    },
    // 805：飞牛影视（FnNas）——与 Emby 同构（FnTv login 换 token）。
    fntvHandler: (body) async {
      await ref.read(fnTvSetupServiceProvider).addAndActivate(
            serverUrl: asString(body['url']),
            username: asString(body['username']),
            password: asString(body['password']),
            serverName: asString(body['name']),
            userAgent: asString(body['userAgent']).trim(),
          );
      return null;
    },
    danmakuHandler: (body) async {
      // 扫码写入「弹幕源」列表（697 起设置页不再有单独的 API 输入框）：
      // 有源就更新第一条地址，没有就新增一条「扫码」。
      final url = asString(body['url']).trim();
      final servers = ref.read(settingsProvider).danmakuServers;
      final next = servers.isEmpty
          ? <DanmakuServer>[
              DanmakuServer(
                id: 'qr-${DateTime.now().microsecondsSinceEpoch}',
                name: '扫码',
                baseUrl: url,
              ),
            ]
          : <DanmakuServer>[
              servers.first.copyWith(baseUrl: url, enabled: true),
              ...servers.skip(1),
            ];
      ref.read(settingsProvider.notifier).update(
            danmakuServersJson: AppSettings.encodeDanmakuServers(next),
            // 老字段同步（降级兼容 / activeDanmakuServer 兜底）
            danmakuApiUrl: url,
          );
      return null;
    },
    tmdbHandler: (body) async {
      final apiKey = asString(body['apiKey']).trim();
      final omdbKey = asString(body['omdbKey']).trim();
      final current = ref.read(settingsProvider);
      final apiBase = asString(body['apiBase']).trim();
      final imageBase = asString(body['imageBase']).trim();
      final region = asString(body['region']).trim().toUpperCase();
      // TMDB key 必填；但只更新评分 key 时允许留空（TMDB 保持当前）。
      if (apiKey.isEmpty && omdbKey.isEmpty) {
        return '请填写 TMDB API Key 或 Read Token';
      }
      await ref.read(settingsProvider.notifier).update(
            tmdbApiKey: apiKey.isEmpty ? null : apiKey,
            tmdbApiBase: apiBase.isEmpty ? current.tmdbApiBase : apiBase,
            tmdbImageBase:
                imageBase.isEmpty ? current.tmdbImageBase : imageBase,
            tmdbWatchRegion: AppSettings.tmdbWatchRegions.contains(region)
                ? region
                : current.tmdbWatchRegion,
            omdbApiKey: omdbKey.isEmpty ? null : omdbKey,
          );
      return null;
    },
    // 手机提交备用线路：字段分项 → 拼 URL → ServerRouteService.addRoute
    routeHandler: (body) async {
      final targetId = notifier.routeTargetServerId;
      final servers = ref.read(embyServerListProvider);
      EmbyServerConfig? target;
      for (final s in servers) {
        if (s.id == targetId) {
          target = s;
          break;
        }
      }
      if (target == null) return '目标服务器不存在，请重新扫码';

      final rawHost = asString(body['host']).trim();
      final parsed =
          looksLikeFullServerUrl(rawHost) ? parseServerUrl(rawHost) : null;
      final url = buildServerUrl(
        host: parsed?.host ?? rawHost,
        port: parsed?.port ?? asString(body['port']),
        path: parsed?.path ?? asString(body['path']),
        useHttps: parsed?.useHttps ?? body['https'] == true,
      );
      if (url == null) return '服务器地址无效（IP、域名或 [IPv6]）';

      final name = asString(body['name']);
      await ref.read(serverRouteServiceProvider).addRoute(
            target,
            name: name.isEmpty ? ServerRoute.defaultName(target.routes) : name,
            url: url,
            isReverseProxy: body['reverseProxy'] == true,
          );
      return null;
    },
  );
  ref.onDispose(notifier.stop);
  return notifier;
});

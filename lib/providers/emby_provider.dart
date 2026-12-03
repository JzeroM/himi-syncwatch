import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/services/emby_auth_service.dart';
import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/services/fntv/fntv_media_server_service.dart';
import 'package:himi_syncwatch/services/global_search_service.dart';
import 'package:himi_syncwatch/services/media_server_service.dart';
import 'package:himi_syncwatch/services/resume_hide_service.dart';

final embyAuthServiceProvider = Provider<EmbyAuthService>((ref) {
  throw UnimplementedError('必须在 main.dart 中初始化');
});

final embyConfigProvider =
    StateNotifierProvider<EmbyConfigNotifier, EmbyServerConfig?>(
  (ref) => EmbyConfigNotifier(),
);

final embyServerListProvider =
    StateNotifierProvider<EmbyServerListNotifier, List<EmbyServerConfig>>(
  (ref) => EmbyServerListNotifier(),
);

class EmbyConfigNotifier extends StateNotifier<EmbyServerConfig?> {
  EmbyConfigNotifier() : super(null);

  void setConfig(EmbyServerConfig config) {
    state = config;
  }

  void clear() {
    state = null;
  }
}

class EmbyServerListNotifier extends StateNotifier<List<EmbyServerConfig>> {
  EmbyServerListNotifier() : super([]);

  void setList(List<EmbyServerConfig> list) {
    state = list;
  }

  void addServer(EmbyServerConfig config) {
    state = [...state, config];
  }

  void removeServer(String serverId) {
    state = state.where((s) => s.id != serverId).toList();
  }

  void updateServer(EmbyServerConfig config) {
    state = state.map((s) => s.id == config.id ? config : s).toList();
  }

  /// 拖拽/上移重排：把 [oldIndex] 的服务器移到 [newIndex]。
  void reorder(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    final list = [...state];
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);
    state = list;
  }
}

/// Emby 服务实例工厂：按服务器配置构建独立服务（跨服务器搜索/详情/播放用）。
/// 测试可 override 注入 fake。
final embyServiceFactoryProvider =
    Provider<EmbyService Function(EmbyServerConfig server)>((ref) {
  return (server) {
    final service = EmbyService();
    if (server.isAuthenticated) {
      service.configure(
        serverUrl: server.effectiveUrl,
        mediaUrl: server.mediaUrl,
        accessToken: server.accessToken!,
        userId: server.userId!,
        serverId: server.serverId,
        // 699：每服务器自定义 UA（空 = 默认 kEmbyUserAgent）。
        userAgent: server.userAgent,
      );
    }
    return service;
  };
});

/// 700：媒体服务器适配工厂（按 [EmbyServerConfig.serverType] 分发）。
///
/// Emby → 复用 [embyServiceFactoryProvider]（fake 注入兼容）；飞牛影视 →
/// [FnTvMediaServerService]。跨服务器聚合（全局搜索/续播隐藏/库计数）用。
final mediaServerFactoryProvider =
    Provider<MediaServerService Function(EmbyServerConfig server)>((ref) {
  final embyFactory = ref.watch(embyServiceFactoryProvider);
  return (server) {
    if (server.serverType == ServerTypes.fnos) {
      return FnTvMediaServerService(
        baseUrl: server.effectiveUrl,
        username: server.username,
        password: server.password ?? '',
        token: server.accessToken ?? '',
        userAgent: server.userAgent,
      );
    }
    return embyFactory(server);
  };
});

/// 按本地配置 id 解析服务器配置。
/// [serverId] 为 null/空或与当前激活相同 → 当前激活；未命中列表 → 回退当前激活。
final embyConfigForProvider =
    Provider.family<EmbyServerConfig?, String?>((ref, serverId) {
  if (serverId == null || serverId.isEmpty) {
    return ref.watch(embyConfigProvider);
  }
  final current = ref.watch(embyConfigProvider);
  if (current?.id == serverId) return current;
  for (final s in ref.watch(embyServerListProvider)) {
    if (s.id == serverId) return s;
  }
  return current;
});

/// 按来源服务器解析服务实例（跨服务器详情/取流）。
/// null/空或与当前激活相同 → 复用 [embyServiceProvider] 单例；
/// 否则按服务器列表中的配置独立构建。
final embyServiceForProvider = Provider.family<EmbyService, String?>(
  (ref, serverId) {
    if (serverId == null || serverId.isEmpty) {
      return ref.watch(embyServiceProvider);
    }
    final config = ref.watch(embyConfigForProvider(serverId));
    final current = ref.watch(embyConfigProvider);
    // 未命中回退/未认证/与当前激活相同 → 复用当前服务单例
    if (config == null ||
        !config.isAuthenticated ||
        (current != null && config.id == current.id)) {
      return ref.watch(embyServiceProvider);
    }
    return ref.watch(embyServiceFactoryProvider)(config);
  },
);

/// 700：媒体服务器适配层分发（UI 统一入口）。
///
/// 按 [EmbyServerConfig.serverType] 路由：Emby → [EmbyService]（复用
/// [embyServiceForProvider] 实例管理），飞牛影视 → [FnTvMediaServerService]
/// （按配置独立构建 + token 刷新回写 secure storage）。上层 UI 只依赖
/// [MediaServerService] 接口，新增服务器类型只改这里。
final mediaServerForProvider =
    Provider.family<MediaServerService, String?>((ref, serverId) {
  final config = ref.watch(embyConfigForProvider(serverId));
  if (config == null || !config.isAuthenticated) {
    return ref.watch(embyServiceForProvider(serverId));
  }
  if (config.serverType == ServerTypes.fnos) {
    return FnTvMediaServerService(
      baseUrl: config.effectiveUrl,
      username: config.username,
      password: config.password ?? '',
      token: config.accessToken ?? '',
      userAgent: config.userAgent,
      onTokenRefresh: (t) {
        // 401 自动重登拿到的新 token 回写 secure storage（会话级持久）。
        ref.read(embyAuthServiceProvider).saveSession(
              serverId: config.serverId,
              serverUrl: config.serverUrl,
              serverName: config.serverName,
              userId: config.userId ?? config.username,
              username: config.username,
              accessToken: t,
              id: config.id,
              serverType: config.serverType,
              password: config.password,
              userAgent: config.userAgent,
            );
      },
    );
  }
  return ref.watch(embyServiceForProvider(serverId));
});

/// [mediaServerForProvider] 的激活服务器单例别名（首页等无 serverId 场景）。
final mediaServerProvider =
    Provider<MediaServerService>((ref) => ref.watch(mediaServerForProvider(null)));

/// 全局聚合搜索服务：并发搜索全部已认证服务器。
final globalSearchProvider = Provider<GlobalSearchService>((ref) {
  return GlobalSearchService(
    serviceFactory: ref.watch(mediaServerFactoryProvider),
  );
});

final embyServiceProvider = Provider<EmbyService>((ref) {
  final config = ref.watch(embyConfigProvider);
  if (config == null || !config.isAuthenticated) {
    return EmbyService();
  }
  return ref.watch(embyServiceFactoryProvider)(config);
});

final resumeHideServiceProvider = Provider<ResumeHideService>((ref) {
  return ResumeHideService(
    serviceFactory: ref.watch(mediaServerFactoryProvider),
  );
});

/// 未认证 EmbyService 实例（`authenticate` 用：重新登录等场景）。
/// 抽成 provider 便于测试注入 fake。
final embyAuthClientProvider = Provider<EmbyService>((ref) => EmbyService());

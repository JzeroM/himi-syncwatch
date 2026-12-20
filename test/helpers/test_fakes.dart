import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'dart:typed_data';

import 'package:himi_syncwatch/models/agora_config_model.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/category_filter.dart';
import 'package:himi_syncwatch/models/emby_playback_settings.dart';
import 'package:himi_syncwatch/models/library_counts.dart';
import 'package:himi_syncwatch/models/media_counts.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/models/tv_device.dart';
import 'package:himi_syncwatch/services/hero_ratings_service.dart';
import 'package:himi_syncwatch/providers/agora_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/tv_sync_provider.dart';
import 'package:himi_syncwatch/services/emby_auth_service.dart';
import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/services/player/player_adapter.dart';

/// 不触碰平台通道的设置通知器（覆写落盘）。
/// 测试用评分服务（698）：假 HTTP（不打真网）+ 零队列间隔（`Future.delayed`
/// 会在 teardown 触发「Timer still pending」，生产 150ms 间隔不进测试）。
/// 需要验证徽章行为的用例请自建注入式 service（见 hero_ratings_service_test）。
HeroRatingsService fakeHeroRatingsService() => HeroRatingsService(
      httpGet: (url, {headers = const {}}) async => '{}',
      // 698 N14：豆瓣 API 层直接判失败（回落爬页 → httpGet stub 空响应），
      // 防默认 Dio POST 在 FakeAsync 下产生挂起 Timer。
      httpPost: (url, {headers = const {}, required form}) async {
        throw StateError('api down');
      },
    );

class FakeSettingsNotifier extends SettingsNotifier {
  FakeSettingsNotifier([AppSettings initial = const AppSettings()]) {
    state = initial;
  }

  /// persist 调用计数（验证 update 确实触发落盘）。
  int persistCount = 0;

  @override
  Future<void> load() async {}

  @override
  Future<void> persist() async => persistCount++;
}

/// 不触碰平台通道的声网配置通知器。
class FakeAgoraConfigNotifier extends AgoraConfigNotifier {
  FakeAgoraConfigNotifier([AgoraConfigModel? initial]) {
    if (initial != null) {
      state = initial;
    }
  }

  @override
  Future<void> load() async {}

  @override
  Future<void> save(AgoraConfigModel config) async {
    state = config;
  }

  @override
  Future<void> clear() async {
    state = null;
  }
}

/// 内存版 Emby 认证服务（不访问 FlutterSecureStorage）。
class FakeEmbyAuthService extends EmbyAuthService {
  FakeEmbyAuthService({
    List<String> serverIds = const [],
    this.sessions = const {},
  }) : _serverIds = serverIds;

  final List<String> _serverIds;

  /// serverId → 会话 JSON（EmbyServerConfig.fromJson 可解析）。
  final Map<String, Map<String, dynamic>> sessions;

  String? selectedServerId;

  /// 服务器顺序（config.id 有序列表），内存版持久化。
  List<String> serverOrder = const [];

  /// saveServerOrder 收到的调用记录（断言拖拽后确实落盘）。
  List<String>? lastSavedServerOrder;

  /// listServerIds 是否抛异常（测首页 _init 失败不永久转圈）。
  bool failListServerIds = false;

  @override
  Future<List<String>> listServerIds() async {
    if (failListServerIds) {
      throw StateError('secure storage unavailable');
    }
    return _serverIds;
  }

  @override
  Future<void> saveServerOrder(List<String> configIds) async {
    serverOrder = configIds;
    lastSavedServerOrder = configIds;
  }

  @override
  Future<List<String>> loadServerOrder() async => serverOrder;

  @override
  Future<String?> loadSelectedServerId() async => selectedServerId;

  @override
  Future<void> saveSelectedServerId(String configId) async {
    selectedServerId = configId;
  }

  @override
  Future<Map<String, dynamic>?> loadSession(String serverId) async =>
      sessions[serverId];

  @override
  Future<void> saveSession({
    required String serverId,
    required String serverUrl,
    required String serverName,
    required String userId,
    required String username,
    required String id,
    required String accessToken,
    List<Map<String, dynamic>> routes = const [],
    String? activeRouteUrl,
    bool autoFailover = true,
    bool strmDirectPlay = false,
    bool multiConnEnabled = false,
    int multiConnBlockMb = 256,
    String? userAgent,
    String serverType = ServerTypes.emby,
    String? password,
  }) async {
    lastSavedSessionRoutes = routes;
    lastSavedActiveRouteUrl = activeRouteUrl;
    lastSavedStrmDirectPlay = strmDirectPlay;
    // 697：备份还原测试需要断言「实际写入的会话内容」。
    savedSessions.add(<String, dynamic>{
      'id': id,
      'serverType': serverType,
      if (password != null && password.isNotEmpty) 'password': password,
      'serverId': serverId,
      'serverUrl': serverUrl,
      'serverName': serverName,
      'userId': userId,
      'username': username,
      'accessToken': accessToken,
    });
  }

  /// 697：saveSession 收到的会话（按调用顺序）。
  final List<Map<String, dynamic>> savedSessions = [];

  /// 697：deleteAllSessions 调用次数（还原「完全替换」断言）。
  int deleteAllSessionsCalls = 0;

  @override
  Future<void> deleteAllSessions() async {
    deleteAllSessionsCalls++;
    savedSessions.clear();
  }

  /// 最近一次 saveSession 的 routes（编辑保存不丢备用线路回归断言）。
  List<Map<String, dynamic>>? lastSavedSessionRoutes;
  String? lastSavedActiveRouteUrl;
  bool? lastSavedStrmDirectPlay;

  /// 710：deleteSession 删除记录（按类型替换断言）。
  final List<String> deletedSessionIds = [];

  @override
  Future<void> deleteSession(String serverId) async {
    deletedSessionIds.add(serverId);
  }

  /// 最近一次 updateSessionRoutes 参数（多线路落盘断言）。
  List<Map<String, dynamic>>? lastSessionRoutes;
  String? lastActiveRouteUrl;
  bool? lastAutoFailover;
  int updateSessionRoutesCalls = 0;

  @override
  Future<void> updateSessionRoutes({
    required String serverId,
    required List<Map<String, dynamic>> routes,
    String? activeRouteUrl,
    required bool autoFailover,
    bool? strmDirectPlay,
    bool? multiConnEnabled,
    int? multiConnBlockMb,
  }) async {
    updateSessionRoutesCalls++;
    lastSessionRoutes = routes;
    lastActiveRouteUrl = activeRouteUrl;
    lastAutoFailover = autoFailover;
    lastStrmDirectPlay = strmDirectPlay;
  }

  /// 最近一次 updateSessionRoutes 的 strmDirectPlay 参数。
  bool? lastStrmDirectPlay;
}

/// 不发起真实网络请求的 Emby 服务。
class FakeEmbyService extends EmbyService {
  FakeEmbyService({
    this.item,
    this.similar = const [],
    this.libraries = const [],
    this.items = const [],
    this.itemsByParent = const {},
    this.searchResults = const [],
    this.itemCounts,
    this.seasons = const [],
    this.favoriteItems = const [],
    this.resumeItems = const [],
    this.filterOptions = const MediaFilterOptions(),
    this.pingLatencyMs,
  });

  final MediaItem? item;
  final List<MediaItem> similar;
  final List<LibraryFolder> libraries;
  final List<MediaItem> items;

  /// 收藏页数据源（getFavoriteItems）；测试按类型预置。
  final List<MediaItem> favoriteItems;

  /// setFavorite 收到的调用记录（id + 目标收藏态）。
  final List<({String id, bool favorite})> favoriteCalls = [];

  /// setFavorite 返回值（false 模拟失败 → 详情页应回滚）。
  bool favoriteSetResult = true;

  /// setWatched 收到的调用记录（id + 目标已观看态）。
  final List<({String id, bool watched})> watchedCalls = [];

  /// setWatched 返回值（false 模拟失败 → 详情页应回滚）。
  bool watchedSetResult = true;

  /// 「继续观看」数据源（getResumeItems）。
  final List<MediaItem> resumeItems;

  /// 按 parentId 精确返回（用于模拟空媒体库）；未命中的库回退到 [items]。
  final Map<String, List<MediaItem>> itemsByParent;

  /// searchItems 返回结果（聚合搜索测试用）。
  final List<MediaItem> searchResults;

  /// getItemCounts 返回结果；null = 统计失败（首页不渲染底部面板）。
  final MediaCounts? itemCounts;

  /// getLibraryCounts 返回结果；null = 失败（资源统计面板显示空态）。
  LibraryCounts? libraryCounts;

  /// getSeasons 返回结果（剧集详情页分季兜底测试用）。
  final List<MediaItem> seasons;

  /// 最近一次 getItems 收到的 fields（断言 AlternateMediaSources 等
  /// Emby 4.9.x 非管理员多版本字段透传用）。
  String? lastGetItemsFields;

  /// 最近一次 getItems 收到的 sortBy/sortOrder（首页"最近添加"排序断言用）。
  String? lastGetItemsSortBy;
  String? lastGetItemsSortOrder;

  /// 最近一次 getItems 收到的筛选参数（分类页筛选下传断言用）。
  String? lastGetItemsFilters;
  String? lastGetItemsGenres;
  String? lastGetItemsYears;
  String? lastGetItemsOfficialRatings;

  /// 最近一次 getItems 收到的飞牛 tags 筛选（八维单选下传断言用）。
  Map<String, Object?>? lastGetItemsFilterTags;

  /// 最近一次 getFavoriteItems 收到的参数（收藏页筛选/排序下传断言用）。
  String? lastFavoriteIncludeItemTypes;
  String? lastFavoriteSortBy;
  String? lastFavoriteSortOrder;
  String? lastFavoriteFilters;
  String? lastFavoriteGenres;
  String? lastFavoriteYears;
  String? lastFavoriteOfficialRatings;

  /// getFilterOptions 返回结果（默认空 → 面板仅剩播放状态）。
  MediaFilterOptions filterOptions = const MediaFilterOptions();

  /// 最近一次 getFilterOptions 收到的范围参数。
  String? lastFilterOptionsParentId;
  String? lastFilterOptionsIncludeItemTypes;

  @override
  Future<List<MediaItem>> getSeasons(String seriesId) async => seasons;

  @override
  Future<List<MediaItem>> getFavoriteItems({
    String? includeItemTypes,
    String? sortBy,
    String? sortOrder,
    String? filters,
    String? genres,
    String? years,
    String? officialRatings,
  }) async {
    lastFavoriteIncludeItemTypes = includeItemTypes;
    lastFavoriteSortBy = sortBy;
    lastFavoriteSortOrder = sortOrder;
    lastFavoriteFilters = filters;
    lastFavoriteGenres = genres;
    lastFavoriteYears = years;
    lastFavoriteOfficialRatings = officialRatings;
    return favoriteItems;
  }

  @override
  Future<MediaFilterOptions> getFilterOptions({
    String? parentId,
    String? includeItemTypes,
  }) async {
    lastFilterOptionsParentId = parentId;
    lastFilterOptionsIncludeItemTypes = includeItemTypes;
    return filterOptions;
  }

  @override
  Future<List<MediaItem>> getResumeItems({int limit = 12}) async => resumeItems;

  @override
  Future<bool> setFavorite(String itemId, bool favorite) async {
    favoriteCalls.add((id: itemId, favorite: favorite));
    return favoriteSetResult;
  }

  @override
  Future<bool> setWatched(String itemId, bool watched) async {
    watchedCalls.add((id: itemId, watched: watched));
    return watchedSetResult;
  }

  /// removeFromResume 收到的 itemId 记录。
  final List<String> removedResumeCalls = [];

  /// removeFromResume 返回值（false 模拟失败 → 乐观隐藏应回滚）。
  bool removeResumeResult = true;

  @override
  Future<bool> removeFromResume(String itemId) async {
    removedResumeCalls.add(itemId);
    return removeResumeResult;
  }

  /// getLibraryPlaybackSettings 返回结果（按库阈值）；默认空 → 回退全局。
  Map<String, EmbyPlaybackSettings> libraryPlaybackSettings = const {};

  /// getGlobalPlaybackSettings 返回结果；默认 Emby 默认值。
  EmbyPlaybackSettings globalPlaybackSettings = EmbyPlaybackSettings.fallback;

  /// getAncestorIds 返回结果（按 itemId）。
  Map<String, List<String>> ancestorIds = const {};

  @override
  Future<Map<String, EmbyPlaybackSettings>>
      getLibraryPlaybackSettings() async => libraryPlaybackSettings;

  @override
  Future<EmbyPlaybackSettings> getGlobalPlaybackSettings() async =>
      globalPlaybackSettings;

  @override
  Future<List<String>> getAncestorIds(String itemId) async =>
      ancestorIds[itemId] ?? const [];

  @override
  Future<MediaCounts?> getItemCounts() async => itemCounts;

  @override
  Future<LibraryCounts?> getLibraryCounts() async => libraryCounts;

  @override
  Future<List<MediaItem>> searchItems(String query) async => searchResults;

  /// 818：详情加载延迟（模拟慢网下页面已 pop 时返回）——用于验证
  /// `_loadDetails` 的 mounted 守卫（否则 setState 于已销毁 State 抛
  /// `Null check operator used on a null value`）。
  Duration itemDetailsDelay = Duration.zero;

  @override
  Future<MediaItem?> getItemDetails(String id, {bool light = false}) async {
    if (itemDetailsDelay > Duration.zero) {
      await Future<void>.delayed(itemDetailsDelay);
    }
    return item;
  }

  /// getItemSources 返回结果（剧集多版本 UI 测试用；默认空 = 无版本）。
  List<MediaSource> itemSources = const [];

  /// 最近一次 getItemSources 的条目 id。
  String? lastItemSourcesId;

  @override
  Future<List<MediaSource>> getItemSources(String id) async {
    lastItemSourcesId = id;
    return itemSources;
  }

  /// 播放会话信息：测试环境不触网（真实实现会 POST 到服务器）。
  @override
  Future<EmbyPlaybackInfo> getPlaybackInfo({
    required String itemId,
    String? mediaSourceId,
  }) async =>
      const EmbyPlaybackInfo();

  @override
  Future<List<LibraryFolder>> getLibraries() async {
    librariesCalls++;
    // getLibraries 失败注入（v1.2.19 首页失败/重试测试）。
    if (failLibraries || librariesCalls <= librariesFailTimes) {
      throw const EmbyException('无法连接服务器');
    }
    return libraries;
  }

  int librariesCalls = 0;

  /// getLibraries 是否总是抛异常。
  bool failLibraries = false;

  /// getLibraries 前 N 次调用抛异常（测自动重试一次）。
  int librariesFailTimes = 0;

  @override
  Future<List<MediaItem>> getItems({
    String? parentId,
    String? includeItemTypes,
    int? limit,
    int? startIndex,
    String? fields,
    String? sortBy,
    String? sortOrder,
    String? filters,
    String? ids,
    List<String>? anyProviderIds,
    String? genres,
    String? years,
    String? officialRatings,
    Map<String, Object?>? filterTags,
  }) async {
    lastGetItemsFields = fields;
    lastGetItemsSortBy = sortBy;
    lastGetItemsSortOrder = sortOrder;
    lastGetItemsFilters = filters;
    lastGetItemsGenres = genres;
    lastGetItemsYears = years;
    lastGetItemsOfficialRatings = officialRatings;
    lastGetItemsFilterTags = filterTags;
    return (parentId != null && itemsByParent.containsKey(parentId))
        ? itemsByParent[parentId]!
        : items;
  }

  @override
  Future<List<MediaItem>> getSimilarItems(String itemId,
          {int limit = 10}) async =>
      similar;

  // ---- 服务设置（修改密码 / 上传头像）----
  final List<({String current, String next})> passwordCalls = [];
  final List<Uint8List> uploadedImages = [];
  Object? changePasswordError;
  Object? uploadImageError;

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    passwordCalls.add((current: currentPassword, next: newPassword));
    if (changePasswordError != null) throw changePasswordError!;
  }

  @override
  Future<void> uploadUserImage(
    Uint8List bytes, {
    String contentType = 'image/jpeg',
  }) async {
    uploadedImages.add(bytes);
    if (uploadImageError != null) throw uploadImageError!;
  }

  /// getUserImageTag 返回（null = 无头像）。
  String? userImageTag;

  @override
  Future<String?> getUserImageTag() async => userImageTag;

  // ---- 添加服务器流程（pingServer / authenticate）----
  Map<String, dynamic> pingResult = const {
    'ServerName': '测试服务器',
    'Id': 'srv_ping_1',
  };
  Object? pingError;

  /// 模拟 ping 耗时（毫秒）：非 null 时 pingServer 先 await 该延迟再返回，
  /// 供服务器页延迟统计 provider 测试断言 latencyMs 透传。
  int? pingLatencyMs;
  Map<String, dynamic>? authResult;
  Object? authError;
  String? lastAuthUsername;
  String? lastAuthPassword;

  @override
  Future<Map<String, dynamic>> pingServer(String serverUrl,
      {String? userAgent}) async {
    final latency = pingLatencyMs;
    if (latency != null) {
      await Future.delayed(Duration(milliseconds: latency));
    }
    final err = pingError;
    if (err != null) throw err;
    return pingResult;
  }

  @override
  Future<Map<String, dynamic>> authenticate({
    required String serverUrl,
    required String username,
    required String password,
    required String deviceId,
    String? userAgent,
  }) async {
    lastAuthUsername = username;
    lastAuthPassword = password;
    final err = authError;
    if (err != null) throw err;
    return authResult ??
        const {
          'User': {'Id': 'user_1'},
          'AccessToken': 'token_1',
          'ServerId': 'srv_ping_1',
        };
  }
}

/// 播放器适配器测试替身（仅实现被断言用到的成员，其余 noSuchMethod 转发）。
///
/// 复刻真实适配器应满足的契约：**释放后 `setProperty` 不得再写入原生播放器**
/// （mdk/fvp 的 setProperty 是裸 FFI，dispose 后会 use-after-free）。
class FakePlayerAdapter implements PlayerAdapter {
  FakePlayerAdapter({this.disposed = false});

  /// 释放标志；置 true 后所有属性写入应被守卫吞掉。
  bool disposed;

  /// 记录成功写入的属性（name → value）；被守卫拦截的写入不记录。
  final Map<String, String> written = <String, String>{};

  /// 记录所有写入尝试（含被守卫拦截的），用于区分"未写"与"未调用"。
  final List<String> attempts = <String>[];

  @override
  void setProperty(String name, String value) {
    attempts.add(name);
    if (disposed) return;
    written[name] = value;
  }

  @override
  String? getProperty(String name) => disposed ? null : written[name];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 不启动真实 UDP 监听的 TV 发现通知器替身（预置在线设备表）。
class FakeTvDiscoveryNotifier extends TvDiscoveryNotifier {
  FakeTvDiscoveryNotifier([Map<String, TvDeviceInfo> devices = const {}]) {
    state = devices;
  }

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}
}

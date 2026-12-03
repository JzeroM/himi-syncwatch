import 'dart:convert';

import 'package:himi_syncwatch/models/category_filter.dart';
import 'package:himi_syncwatch/models/emby_playback_settings.dart';
import 'package:himi_syncwatch/models/library_counts.dart';
import 'package:himi_syncwatch/models/media_counts.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/services/media_server_service.dart';

import 'fntv_auth.dart';
import 'fntv_client.dart';

/// 700：飞牛影视（fnOS FnNas）→ [MediaServerService] 适配器。
///
/// 映射基座（fnmedia/fntv-electron、AniBox、nexus-media 四源交叉核对）：
/// - 条目 `type`：Movie/Video 可播 → `Movie`；TV → `Series`；Season/Episode
///   同名；Directory → `Folder`；
/// - `duration` 语义为**秒**（fnmedia 真机链路与 Kodi `getTime()` 同单位回传
///   `play/record`），防御兼容毫秒实现（>100000 视为 ms）；
/// - `play_info` 返回 `media_guid`（≠ item guid）+ 断点 `ts`（秒）+ 默认轨
///   `video_guid`/`audio_guid`/`subtitle_guid`，全部缓存供取流/进度回传复用；
/// - 取流 = `media/range/{media_guid}` 直链（`Authorization` + Cookie，
///   与 fnmedia 本地代理转发口径一致）；字幕 = `subtitle/dl/{subtitle_guid}`。
///
/// 平台能力差异（接口语义回退）：无收藏 API（[setFavorite] 恒 false）、
/// 无筛选端点（[getFilterOptions] 空）、无相似推荐、无播放阈值配置
/// （[getGlobalPlaybackSettings] 回 Emby 默认值）、计数统计返回 null。
class FnTvMediaServerService implements MediaServerService {
  FnTvMediaServerService({
    required this.baseUrl,
    required this.username,
    this.password = '',
    this.token = '',
    this.userAgent,
    FnTvClient? client,
    this.onTokenRefresh,
  }) : _client = client ??
            FnTvClient(
              baseUrl: baseUrl,
              username: username,
              password: password,
              token: token,
              onTokenRefresh: onTokenRefresh,
            );

  /// API 基地址（`http://nas:8005`，可含路径前缀）。
  final String baseUrl;
  final String username;
  final String password;
  final String token;
  final String? userAgent;
  final void Function(String token)? onTokenRefresh;
  final FnTvClient _client;

  /// `play_info` 缓存：item guid → 响应（media_guid/断点/默认轨/时长）。
  final Map<String, Map<String, dynamic>> _playInfoCache = {};

  /// `stream/list` 缓存：item guid → 流列表（字幕轨 guid 映射用）。
  final Map<String, Map<String, dynamic>> _streamListCache = {};

  // ── 映射 ─────────────────────────────────────────────────────

  /// fnOS duration（秒，防御兼容毫秒）→ 毫秒。
  static int fnDurationMs(Object? v) {
    final n = _toInt(v);
    if (n <= 0) return 0;
    return n > 100000 ? n : n * 1000;
  }

  static int _toInt(Object? v) => v is num ? v.toInt() : 0;

  static double? _toDouble(Object? v) => v is num ? v.toDouble() : null;

  /// fnOS 条目 → [MediaItem]（列表行与详情共用；详情富字段经 [detail] 并入）。
  MediaItem mapItem(Map<String, dynamic> raw, {Map<String, dynamic>? detail}) {
    final d = detail ?? const <String, dynamic>{};
    final type = (raw['type'] ?? d['type'] ?? '').toString();
    final mappedType = switch (type) {
      'TV' => 'Series',
      'Movie' => 'Movie',
      'Video' => 'Movie',
      'Season' => 'Season',
      'Episode' => 'Episode',
      'Directory' => 'Folder',
      _ => 'Folder',
    };
    final durationMs = fnDurationMs(raw['duration'] ?? d['duration']);
    final dateStr = (d['release_date'] ??
            d['air_date'] ??
            raw['release_date'] ??
            raw['air_date'] ??
            '')
        .toString();
    final poster = _firstPath(raw['poster'] ?? raw['posters'] ?? d['posters']);
    final still = _firstPath(raw['still_path']);
    final backdrop = still.isNotEmpty ? still : _firstPath(d['backdrops']);
    final guid = (raw['guid'] ?? '').toString();
    return MediaItem(
      id: guid,
      name: (raw['title'] ?? raw['label'] ?? '').toString(),
      overview: (raw['overview'] ?? d['overview'] ?? '').toString(),
      posterUrl: poster.isEmpty ? null : _client.imageUrl(poster),
      backdropUrl: backdrop.isEmpty ? null : _client.imageUrl(backdrop, width: 1280),
      logoUrl: _firstPath(d['logos']).isEmpty
          ? null
          : _client.imageUrl(_firstPath(d['logos']), width: 800),
      year: dateStr.length >= 4 ? dateStr.substring(0, 4) : null,
      communityRating: _toDouble(raw['vote_average'] ?? d['vote_average']),
      type: mappedType,
      seriesName: (raw['tv_title'] ?? '').toString().isEmpty
          ? null
          : raw['tv_title'].toString(),
      parentId: (raw['parent_guid'] ?? '').toString().isEmpty
          ? null
          : raw['parent_guid'].toString(),
      indexNumber: _toInt(raw['episode_number']) == 0
          ? null
          : _toInt(raw['episode_number']),
      parentIndexNumber: _toInt(raw['season_number']) == 0
          ? null
          : _toInt(raw['season_number']),
      runTimeTicks: durationMs == 0 ? null : durationMs * 10000,
      childCount: _toInt(raw['local_number_of_episodes'] ??
              raw['number_of_episodes'] ??
              raw['local_number_of_seasons']) ==
          0
          ? null
          : _toInt(raw['local_number_of_episodes'] ??
              raw['number_of_episodes'] ??
              raw['local_number_of_seasons']),
      isWatched: _toInt(raw['watched']) == 1 || _toInt(raw['is_watched']) == 1,
      playbackPositionMs: _toInt(raw['ts']) * 1000,
      playedPercentage: _playedPct(raw, durationMs),
      premiereDate:
          dateStr.isEmpty ? null : DateTime.tryParse(dateStr),
      genres: const [],
    );
  }

  double _playedPct(Map<String, dynamic> raw, int durationMs) {
    final pct = _toDouble(raw['played_percentage'] ?? raw['play_percent']);
    if (pct != null && pct > 0) return pct.clamp(0, 100);
    if (durationMs <= 0) return 0;
    final posMs = _toInt(raw['ts']) * 1000;
    return ((posMs / durationMs) * 100).clamp(0, 100);
  }

  /// 海报字段容错：字符串 / 列表 / 嵌套 `path`。
  static String _firstPath(Object? raw) {
    if (raw == null) return '';
    if (raw is String) return raw;
    if (raw is List) return raw.isEmpty ? '' : _firstPath(raw.first);
    if (raw is Map) return _firstPath(raw['path'] ?? raw['url'] ?? raw['file']);
    return '';
  }

  /// fnOS 流列表 → [MediaStream]（Video/Audio/Subtitle 三类）。
  List<MediaStream> mapStreams(Map<String, dynamic> streamList) {
    final out = <MediaStream>[];
    void add(List<dynamic>? rows, String type) {
      if (rows == null) return;
      for (var i = 0; i < rows.length; i++) {
        final r = rows[i];
        if (r is! Map) continue;
        final m = Map<String, dynamic>.from(r);
        out.add(MediaStream(
          type: type,
          codec: (m['codec'] ?? m['coding'] ?? '').toString(),
          title: m['title']?.toString(),
          language: m['language']?.toString(),
          width: _toInt(m['width']) == 0 ? null : _toInt(m['width']),
          height: _toInt(m['height']) == 0 ? null : _toInt(m['height']),
          channels: _toInt(m['channels']) == 0 ? null : _toInt(m['channels']),
          index: i,
          isExternal: _toInt(m['is_external']) == 1,
          isForced: _toInt(m['forced']) == 1 || _toInt(m['is_forced']) == 1,
          isDefault: _toInt(m['default']) == 1 || _toInt(m['is_default']) == 1,
          displayTitle: m['title']?.toString(),
          displayLanguage: m['language']?.toString(),
          frameRate: _toDouble(m['frame_rate'] ?? m['fps']),
          bitRate: _toInt(m['bit_rate']) == 0 ? null : _toInt(m['bit_rate']),
        ));
      }
    }

    add(streamList['video_streams'] as List?, 'Video');
    add(streamList['audio_streams'] as List?, 'Audio');
    add(streamList['subtitle_streams'] as List?, 'Subtitle');
    return out;
  }

  /// 字幕轨 guid（按 [mapStreams] 的 Subtitle 顺序下标）。
  String _subtitleGuid(String itemGuid, int subtitleIndex) {
    final sl = _streamListCache[itemGuid];
    final subs = (sl?['subtitle_streams'] as List?) ?? const [];
    if (subtitleIndex < 0 || subtitleIndex >= subs.length) return '';
    final row = subs[subtitleIndex];
    return row is Map ? (row['guid'] ?? '').toString() : '';
  }

  // ── 浏览 ─────────────────────────────────────────────────────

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
  }) async {
    final want = (includeItemTypes ?? '').split(',').map((e) => e.trim()).toSet();
    // 剧集集列表：Emby 语义「整季全集」→ fnOS season/list + episode/list 展开。
    if (want.contains('Episode') && (parentId ?? '').isNotEmpty) {
      final seasons = await _client.seasonList(parentId!);
      final out = <MediaItem>[];
      for (final s in seasons) {
        if (s is! Map) continue;
        final sg = (s['guid'] ?? '').toString();
        if (sg.isEmpty) continue;
        final eps = await _client.episodeList(sg);
        out.addAll(eps
            .whereType<Map>()
            .map((e) => mapItem(Map<String, dynamic>.from(e))));
      }
      out.sort((a, b) {
        final s = (a.parentIndexNumber ?? 0).compareTo(b.parentIndexNumber ?? 0);
        return s != 0 ? s : (a.indexNumber ?? 0).compareTo(b.indexNumber ?? 0);
      });
      return out;
    }

    final page = startIndex != null ? (startIndex ~/ (limit ?? 50)) + 1 : 1;
    final result = await _client.itemList(
      parentGuid: parentId ?? '',
      sortColumn: _sortColumn(sortBy),
      sortType: (sortOrder ?? '').toLowerCase().startsWith('desc') ? 'DESC' : 'ASC',
      page: limit != null ? page : null,
      pageSize: limit,
    );
    var items = result.items
        .whereType<Map>()
        .map((e) => mapItem(Map<String, dynamic>.from(e)))
        .toList();
    if (want.isNotEmpty) {
      items = items.where((it) => _typeMatches(it.type, want)).toList();
    }
    return items;
  }

  static String _sortColumn(String? sortBy) {
    switch ((sortBy ?? '').toLowerCase()) {
      case 'datecreated':
      case 'datecreated,sortname':
        return 'create_time';
      case 'premieredate':
        return 'air_date';
      case 'communityrating':
        return 'vote_average';
      default:
        return 'sort_title';
    }
  }

  /// Emby includeItemTypes → 映射后类型匹配。
  static bool _typeMatches(String mapped, Set<String> want) {
    for (final w in want) {
      if (w == mapped) return true;
      // Emby 惯例：Series 兼容旧名 Show；Movie 兼容 Video 映射产物。
      if (w == 'Series' && mapped == 'Series') return true;
    }
    return false;
  }

  @override
  Future<List<MediaItem>> getSeasons(String seriesId) async {
    final seasons = await _client.seasonList(seriesId);
    return seasons
        .whereType<Map>()
        .map((e) => mapItem(Map<String, dynamic>.from(e)))
        .toList();
  }

  @override
  Future<List<MediaItem>> getLatestItems({
    String? parentId,
    int limit = 10,
  }) async {
    final result = await _client.itemList(
      parentGuid: parentId ?? '',
      sortColumn: 'create_time',
      sortType: 'DESC',
      page: 1,
      pageSize: limit,
    );
    return result.items
        .whereType<Map>()
        .map((e) => mapItem(Map<String, dynamic>.from(e)))
        .take(limit)
        .toList();
  }

  @override
  Future<List<MediaItem>> getSimilarItems(String itemId, {int limit = 10}) async {
    // fnOS 无相似推荐端点 → 空（UI 隐藏区块）。
    return const [];
  }

  @override
  Future<List<MediaItem>> searchItems(String query) async {
    final rows = await _client.search(query);
    return rows
        .whereType<Map>()
        .map((e) => mapItem(Map<String, dynamic>.from(e)))
        .toList();
  }

  @override
  Future<List<LibraryFolder>> getLibraries() async {
    final rows = await _client.mediadbList();
    return rows.whereType<Map>().map((m) {
      final poster = _firstPath(m['posters'] ?? m['poster']);
      return LibraryFolder(
        id: (m['guid'] ?? '').toString(),
        name: (m['title'] ?? '未命名库').toString(),
        collectionType: (m['category'] ?? '').toString().toLowerCase(),
        posterUrl: poster.isEmpty ? '' : _client.imageUrl(poster),
      );
    }).toList();
  }

  @override
  Future<MediaItem?> getItemDetails(String id) async {
    final raw = await _client.itemDetail(id);
    if (raw.isEmpty) return null;
    // 取流元数据：play_info（media_guid/断点/默认轨）+ stream/list（三类流，
    // 冷 4K 可能触发服务端预扫描 → 短超时降级空流，不阻塞详情）。
    Map<String, dynamic>? playInfo;
    try {
      playInfo = await _client.playInfo(id);
      if (playInfo.isNotEmpty) _playInfoCache[id] = playInfo;
    } catch (_) {}
    final item = mapItem(raw, detail: raw);
    final mediaGuid = ((playInfo?['media_guid'] ?? '') as String).isEmpty
        ? id
        : playInfo!['media_guid'] as String;
    List<MediaStream> streams = const [];
    try {
      final sl = await _client.streamList(id,
          timeout: const Duration(seconds: 8));
      if (sl.isNotEmpty) {
        _streamListCache[id] = sl;
        streams = mapStreams(sl);
      }
    } catch (_) {}
    final source = MediaSource(
      id: mediaGuid,
      name: item.name,
      runTimeTicks: item.runTimeTicks,
      mediaStreams: streams,
    );
    return MediaItem(
      id: item.id,
      name: item.name,
      overview: item.overview,
      posterUrl: item.posterUrl,
      backdropUrl: item.backdropUrl,
      backdropWideUrl: item.backdropUrl,
      logoUrl: item.logoUrl,
      year: item.year,
      communityRating: item.communityRating,
      type: item.type,
      seriesName: item.seriesName,
      parentId: item.parentId,
      indexNumber: item.indexNumber,
      parentIndexNumber: item.parentIndexNumber,
      runTimeTicks: item.runTimeTicks,
      childCount: item.childCount,
      isWatched: item.isWatched,
      playbackPositionMs: item.playbackPositionMs,
      playedPercentage: item.playedPercentage,
      premiereDate: item.premiereDate,
      mediaSources: [source],
    );
  }

  @override
  Future<MediaCounts?> getItemCounts() async => null;

  @override
  Future<LibraryCounts?> getLibraryCounts() async => null;

  @override
  Future<List<String>> getAncestorIds(String itemId) async => const [];

  // ── 收藏/已看/续播 ──────────────────────────────────────────

  @override
  Future<bool> setFavorite(String itemId, bool favorite) async {
    // fnOS 无收藏端点 → 恒失败（调用方回滚乐观 UI）。
    return false;
  }

  @override
  Future<bool> setWatched(String itemId, bool watched) async {
    if (!watched) return false; // 仅支持标记已看
    try {
      await _client.setWatched(itemId);
      return true;
    } on FnTvException {
      return false;
    }
  }

  @override
  Future<bool> removeFromResume(String itemId) async {
    // 无「隐藏续播」端点：清进度等效（续播条目按进度筛出）。
    return clearPlaybackPosition(itemId);
  }

  @override
  Future<bool> setPlaybackPosition(String itemId, int positionMs) =>
      _record(itemId, positionMs);

  @override
  Future<bool> clearPlaybackPosition(String itemId) => _record(itemId, 0);

  Future<bool> _record(String itemId, int positionMs) async {
    final pi = await _playInfo(itemId);
    final durationMs = fnDurationMs(pi?['item'] is Map
        ? (pi!['item'] as Map)['duration']
        : pi?['duration']);
    try {
      await _client.playRecord(
        itemGuid: itemId,
        mediaGuid: ((pi?['media_guid'] ?? '') as String).isEmpty
            ? itemId
            : pi!['media_guid'] as String,
        videoGuid: ((pi?['video_guid'] ?? '') as String),
        audioGuid: ((pi?['audio_guid'] ?? '') as String),
        subtitleGuid: ((pi?['subtitle_guid'] ?? '') as String),
        playLink: Uri.parse(_client.videoUrl(itemId)).host,
        positionMs: positionMs,
        durationMs: durationMs,
      );
      return true;
    } on FnTvException {
      return false;
    }
  }

  Future<Map<String, dynamic>?> _playInfo(String itemId) async {
    final hit = _playInfoCache[itemId];
    if (hit != null) return hit;
    try {
      final pi = await _client.playInfo(itemId);
      if (pi.isNotEmpty) _playInfoCache[itemId] = pi;
      return pi;
    } on FnTvException {
      return null;
    }
  }

  @override
  Future<List<MediaItem>> getFavoriteItems({
    String? includeItemTypes,
    String? sortBy,
    String? sortOrder,
    String? filters,
    String? genres,
    String? years,
    String? officialRatings,
  }) async =>
      const [];

  @override
  Future<MediaFilterOptions> getFilterOptions({
    String? parentId,
    String? includeItemTypes,
  }) async =>
      const MediaFilterOptions();

  @override
  Future<List<MediaItem>> getResumeItems({int limit = 12}) async {
    final rows = await _client.playList();
    return rows
        .whereType<Map>()
        .map((e) => mapItem(Map<String, dynamic>.from(e)))
        .take(limit)
        .toList();
  }

  // ── 播放阈值（无服务端配置 → Emby 默认）────────────────────

  @override
  Future<Map<String, EmbyPlaybackSettings>> getLibraryPlaybackSettings() async =>
      const {};

  @override
  Future<EmbyPlaybackSettings> getGlobalPlaybackSettings() async =>
      EmbyPlaybackSettings.fallback;

  // ── 取流/播放会话 ───────────────────────────────────────────

  @override
  Future<String?> getPlaySessionId({
    required String itemId,
    String? mediaSourceId,
  }) async {
    final pi = await _playInfo(itemId);
    final mg = ((pi?['media_guid'] ?? '') as String).isEmpty
        ? itemId
        : pi!['media_guid'] as String;
    return 'fn-$mg';
  }

  @override
  Future<EmbyPlaybackInfo> getPlaybackInfo({
    required String itemId,
    String? mediaSourceId,
  }) async {
    final pi = await _playInfo(itemId);
    if (pi == null) return const EmbyPlaybackInfo();
    final item = pi['item'] is Map
        ? Map<String, dynamic>.from(pi['item'] as Map)
        : const <String, dynamic>{};
    final mediaGuid = ((pi['media_guid'] ?? '') as String).isEmpty
        ? itemId
        : pi['media_guid'] as String;
    final durationMs =
        fnDurationMs(item['duration'] ?? pi['duration']);
    // 多版本：stream/list 的 files 即版本；缓存未命中时单源兜底。
    final sources = <MediaSource>[];
    final files = (_streamListCache[itemId]?['files'] as List?) ??
        (pi['files'] as List?) ??
        const [];
    for (final f in files.whereType<Map>()) {
      final g = (f['guid'] ?? '').toString();
      if (g.isEmpty) continue;
      sources.add(MediaSource(
        id: g,
        name: (f['file_name'] ?? f['name'] ?? '').toString(),
        runTimeTicks: durationMs == 0 ? null : durationMs * 10000,
      ));
    }
    if (sources.isEmpty) {
      sources.add(MediaSource(
        id: mediaGuid,
        name: (item['title'] ?? '').toString(),
        runTimeTicks: durationMs == 0 ? null : durationMs * 10000,
      ));
    }
    return EmbyPlaybackInfo(
      playSessionId: 'fn-$mediaGuid',
      sources: sources,
    );
  }

  @override
  Future<bool> reportPlaybackStart({
    required String itemId,
    required String playSessionId,
    String? mediaSourceId,
    int positionMs = 0,
  }) =>
      _recordWithSource(itemId, mediaSourceId, positionMs);

  @override
  Future<bool> reportPlaybackProgress({
    required String itemId,
    required String playSessionId,
    String? mediaSourceId,
    int positionMs = 0,
    bool isPaused = false,
  }) =>
      _recordWithSource(itemId, mediaSourceId, positionMs);

  @override
  Future<bool> reportPlaybackStopped({
    required String itemId,
    required String playSessionId,
    String? mediaSourceId,
    int positionMs = 0,
  }) =>
      _recordWithSource(itemId, mediaSourceId, positionMs);

  Future<bool> _recordWithSource(
      String itemId, String? mediaSourceId, int positionMs) async {
    final pi = await _playInfo(itemId);
    final item = pi?['item'] is Map
        ? Map<String, dynamic>.from(pi!['item'] as Map)
        : const <String, dynamic>{};
    final durationMs = fnDurationMs(item['duration'] ?? pi?['duration']);
    try {
      await _client.playRecord(
        itemGuid: itemId,
        mediaGuid: mediaSourceId ??
            (((pi?['media_guid'] ?? '') as String).isEmpty
                ? itemId
                : pi!['media_guid'] as String),
        videoGuid: ((pi?['video_guid'] ?? '') as String),
        audioGuid: ((pi?['audio_guid'] ?? '') as String),
        subtitleGuid: ((pi?['subtitle_guid'] ?? '') as String),
        playLink: Uri.parse(_client.videoUrl(itemId)).host,
        positionMs: positionMs,
        durationMs: durationMs,
      );
      return true;
    } on FnTvException {
      return false;
    }
  }

  @override
  Future<MediaServerPlayTarget> resolvePlayTarget(String itemId,
      {String? mediaSourceId, int? subtitleStreamIndex}) async {
    String mediaGuid = mediaSourceId ?? '';
    if (mediaGuid.isEmpty) {
      final pi = await _playInfo(itemId);
      mediaGuid = ((pi?['media_guid'] ?? '') as String).isEmpty
          ? itemId
          : pi!['media_guid'] as String;
    }
    final url = _client.videoUrl(mediaGuid);
    return MediaServerPlayTarget(
      url: url,
      headers: streamHeaders,
      mediaSourceId: mediaGuid,
    );
  }

  @override
  Map<String, String> get streamHeaders => {
        'Authorization': token,
        'Cookie': 'mode=relay',
      };

  // ── 字幕 ───────────────────────────────────────────────────

  @override
  String getSubtitleUrl(
    String itemId, {
    required int subtitleIndex,
    required String mediaSourceId,
    String format = 'srt',
    int? startPositionTicks,
  }) {
    final guid = _subtitleGuid(itemId, subtitleIndex);
    if (guid.isEmpty) return '';
    final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
    return '$base/v/api/v1/subtitle/dl/$guid';
  }

  @override
  Future<String> fetchSubtitleText(
    String itemId, {
    required int subtitleIndex,
    required String mediaSourceId,
    String format = 'srt',
  }) async {
    final guid = _subtitleGuid(itemId, subtitleIndex);
    if (guid.isEmpty) return '';
    final bytes = await _client.downloadSubtitle(guid);
    return utf8.decode(bytes, allowMalformed: true);
  }

  // ── 图片 ───────────────────────────────────────────────────

  @override
  String getImageUrl(String itemId, {String type = 'Primary'}) {
    // fnOS 图片按条目内路径取（item poster），此处仅兜底空串；
    // 实际海报 URL 由 [mapItem] 直接产出完整地址。
    return '';
  }

  @override
  Map<String, String> imageHeaders(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return {};
    final path = u.path + (u.hasQuery ? '?${u.query}' : '');
    return {
      'Authx': genFnAuthx(path),
      if (token.isNotEmpty) 'Authorization': token,
    };
  }

  /// 连通性探测：`user/info` 无鉴权可通即算在线（延迟测量用）。
  @override
  Future<Map<String, dynamic>> pingServer(String serverUrl,
      {String? userAgent}) async {
    final probe = FnTvClient(
      baseUrl: serverUrl,
      username: username,
      timeout: const Duration(seconds: 5),
    );
    try {
      await probe.call('get', '/v/api/v1/user/info');
    } finally {
      probe.dispose();
    }
    return const {};
  }

  void dispose() {
    _client.dispose();
  }
}

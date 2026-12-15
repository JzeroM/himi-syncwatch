import 'dart:async';
import 'dart:convert';

import 'package:himi_syncwatch/models/media_segment.dart';
import 'package:himi_syncwatch/models/category_filter.dart';
import 'package:himi_syncwatch/models/emby_playback_settings.dart';
import 'package:himi_syncwatch/models/library_counts.dart';
import 'package:himi_syncwatch/models/media_counts.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/services/emby_user_agent.dart';
import 'package:himi_syncwatch/services/local_media_proxy.dart';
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
/// 筛选为官方八维单选（[getFilterOptions] 走 `tag/list` 实数据）、
/// 无相似推荐、无播放阈值配置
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
              userAgent: userAgent,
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

  /// `stream`（POST /stream）缓存：media_guid → 取流信息 + 云盘直链过期时刻。
  ///
  /// 云盘直链是 AWS 预签名（`X-Amz-Expires` 实测 ≈12540s≈3.5h），过期后
  /// 任何新的 Range 请求都会 403。缓存带过期时刻，[resolvePlayTarget] 在
  /// 过期/临近过期（或收到 forceRefresh）时重新 `POST /stream` 换新链，
  /// 配合播放层「错误→重载」实现长播自愈（方案 C）。
  final Map<String, _FnStreamInfo> _streamCache = {};

  /// 媒体库 guid 集合（[getLibraries] 填充；库级/目录查询分流判定）。
  final Set<String> _libraryGuids = {};

  /// 媒体库 guid → category（`mediadb/list` 实测 `Movie`/`TV`）。
  /// 「库是啥显示啥」的隐藏 `tags.type` 约束按此映射（[fnosHiddenType]）。
  final Map<String, String> _libraryCategories = {};

  /// 搜索空结果自愈锁（每实例至多 rebuild 一次）。
  bool _searchRebuildTried = false;

  /// 注册到本机媒体代理（图片鉴权转发 + 云盘续签 302 用）。
  /// 每次业务调用刷新（token 重登后同步），幂等廉价。
  void _registerProxy() {
    final host = Uri.tryParse(baseUrl)?.host ?? '';
    if (host.isEmpty) return;
    LocalMediaProxy.instance.registerServer(
      host,
      _client.token.isNotEmpty ? _client.token : token,
      renewDirectLink,
    );
  }

  /// 云盘直链（带过期缓存；临近/过期自动重签）——本机代理 `/go` 续签用。
  /// 本地文件返回 null（直接 media/range，无过期问题）。
  Future<String?> renewDirectLink(String mediaGuid) async {
    try {
      final info = await _streamInfo(mediaGuid);
      final direct = (info['direct_link_qualities'] as List?) ?? const [];
      if (info['cloud_storage_info'] == null ||
          direct.isEmpty ||
          direct.first is! Map) {
        return null;
      }
      final url = (direct.first['url'] ?? '').toString();
      return url.isEmpty ? null : url;
    } catch (_) {
      return null;
    }
  }

  // ── 映射 ─────────────────────────────────────────────────────

  /// fnOS duration（秒，防御兼容毫秒）→ 毫秒。
  static int fnDurationMs(Object? v) {
    final n = _toInt(v);
    if (n <= 0) return 0;
    return n > 100000 ? n : n * 1000;
  }

  static int _toInt(Object? v) {
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v) ?? 0;
    return 0;
  }

  /// 数值解析（**字符串容错**：实测 `vote_average: "6.618266318930731"`）。
  static double? _toDouble(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  /// genres ID → 中文名缓存（`tag/genres?lan=zh-CN` 实测 `[{id, value}]`）。
  Map<int, String> _genreNames = const {};
  bool _genresLoaded = false;

  Future<void> _ensureGenres() async {
    if (_genresLoaded) return;
    _genresLoaded = true;
    try {
      final rows = await _client.tagGenres();
      final map = <int, String>{};
      for (final r in rows.whereType<Map>()) {
        final id = _toInt(r['id']);
        final name = (r['value'] ?? '').toString();
        if (id != 0 && name.isNotEmpty) map[id] = name;
      }
      _genreNames = map;
    } catch (_) {
      _genresLoaded = false; // 网络抖动下次再试
    }
  }

  /// ISO3166 国家码 → 中文名缓存（`tag/iso3166?lan=zh-CN` 实测 `[{key, value}]`）。
  Map<String, String> _countryNames = const {};
  bool _countriesLoaded = false;

  Future<void> _ensureCountries() async {
    if (_countriesLoaded) return;
    _countriesLoaded = true;
    try {
      final rows = await _client.tagIso3166();
      final map = <String, String>{};
      for (final r in rows.whereType<Map>()) {
        final key = (r['key'] ?? '').toString();
        final name = (r['value'] ?? '').toString();
        if (key.isNotEmpty && name.isNotEmpty) map[key] = name;
      }
      _countryNames = map;
    } catch (_) {
      _countriesLoaded = false; // 网络抖动下次再试
    }
  }

  /// fnOS 条目 → [MediaItem]（列表行与详情共用；详情富字段经 [detail] 并入）。
  ///
  /// 字段语义（真机实测钉死）：
  /// - `vote_average` **字符串**；`runtime` **分钟**；`duration` 秒（防御毫秒）；
  /// - `watched_ts`/**`ts`** 秒级续播位；`is_favorite` 0/1 → 收藏；
  /// - `poster_width/height` → 宽高比；`genres` **数字 ID 列表**。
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
    // 时长：`duration` 秒优先；缺失用 `runtime` **分钟**换算（实测 runtime: 90）。
    var durationMs = fnDurationMs(raw['duration'] ?? d['duration']);
    if (durationMs == 0) {
      final runtimeMin = _toInt(raw['runtime'] ?? d['runtime']);
      if (runtimeMin > 0) durationMs = runtimeMin * 60 * 1000;
    }
    final dateStr = (d['release_date'] ??
            d['air_date'] ??
            raw['release_date'] ??
            raw['air_date'] ??
            '')
        .toString();
    final poster = _pickImagePath([raw['poster'], raw['posters'], d['posters']]);
    final stillRaw = _firstPath(raw['still_path']);
    final still = _pickImagePath([stillRaw, d['backdrops']]);
    final backdrop = still;
    // 751 P7′：`local_*.jpg` 复核是完整刮削海报（2000×3000/sys/img 200）——
    // 早期「404 占位」结论已过时，不再让 backdrop 顶掉真海报（「取错图」
    // 同源误判）；[_pickImagePath] 同候选集内仍优先 hash 刮削图。
    // 完全无海报才回退剧照/背景图，都没有留空（errorWidget 兜底）。
    final posterFinal =
        poster.isNotEmpty ? poster : (backdrop.isNotEmpty ? backdrop : '');
    final guid = (raw['guid'] ?? '').toString();
    // 宽高比（实测 poster_width/height 整数）。
    final pw = _toInt(raw['poster_width'] ?? d['poster_width']);
    final ph = _toInt(raw['poster_height'] ?? d['poster_height']);
    // 续播位：`ts`/`watched_ts` 二选一取大（秒）。
    final posSec = [
      _toInt(raw['ts'] ?? d['ts']),
      _toInt(raw['watched_ts'] ?? d['watched_ts']),
    ].reduce((a, b) => a > b ? a : b);
    // genres：数字 ID 列表 → 中文名（缓存未就绪时并集详情层字符串兜底）。
    final genreIds = <int>[
      ...?((raw['genres'] ?? d['genres']) as List?)
          ?.map((e) => _toInt(e))
          .where((e) => e != 0),
    ];
    final genreStrs = <String>[
      ...?((d['genres'] as List?)?.whereType<String>()),
    ];
    final genreNames = <String>{
      ...genreIds.map((id) => _genreNames[id]).whereType<String>(),
      ...genreStrs,
    }.toList();
    // 外部 id（评分行三级缓存键用）：`imdb_id` tt…、`trim_id` tm…（TMDB，
    // 去 tm 前缀）、`douban_id` 数字（实测字段族，fntv-electron types 同款）。
    final imdbId = (raw['imdb_id'] ?? d['imdb_id'] ?? '').toString();
    final trimId = (raw['trim_id'] ?? d['trim_id'] ?? '').toString();
    final doubanId = _toInt(raw['douban_id'] ?? d['douban_id']);
    final providerIds = <String, String>{
      if (imdbId.isNotEmpty && imdbId != 'tt') 'Imdb': imdbId,
      if (trimId.startsWith('tm') && trimId.length > 2) 'Tmdb': trimId.substring(2),
      if (doubanId != 0) 'Douban': '$doubanId',
    };
    // 【季/集映射坑·实测】`season/list` 季条目同时带 `season_number`(1/2/3)
    // 与 `episode_number`（=该季集数 30/36/32）。季的 indexNumber 必须是
    // season_number，否则会等于集数；而单集 parentIndexNumber=season_number，
    // 二者不匹配会让详情页「剧集横卡行」按季过滤为空 → 整行空白。
    final isSeasonRow = type == 'Season';
    final seasonNo = _toInt(raw['season_number'] ?? d['season_number']);
    final episodeNo = _toInt(raw['episode_number'] ?? d['episode_number']);
    final originalTitle =
        (d['original_title'] ?? raw['original_title'] ?? '').toString().trim();
    final officialRating =
        (d['content_ratings'] ?? raw['content_ratings'] ?? '').toString().trim();
    final countryCodes = <String>[
      ...?((d['production_countries'] ?? raw['production_countries']) as List?)
          ?.map((e) => e.toString())
          .where((e) => e.isNotEmpty),
    ];
    // 国家码 → 中文（缓存未就绪时原样保留码值）。
    final countries = countryCodes
        .map((c) => _countryNames[c] ?? c)
        .where((c) => c.isNotEmpty)
        .toList();
    return MediaItem(
      id: guid,
      name: (raw['title'] ?? raw['label'] ?? '').toString(),
      overview: (raw['overview'] ?? d['overview'] ?? '').toString(),
      posterUrl: posterFinal.isEmpty ? null : _client.imageUrl(posterFinal),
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
      indexNumber: isSeasonRow
          ? (seasonNo == 0 ? null : seasonNo)
          : (episodeNo == 0 ? null : episodeNo),
      parentIndexNumber:
          isSeasonRow ? null : (seasonNo == 0 ? null : seasonNo),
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
      isFavorite: _toInt(raw['is_favorite'] ?? d['is_favorite']) == 1,
      primaryImageAspectRatio: (pw > 0 && ph > 0) ? pw / ph : null,
      playbackPositionMs: posSec * 1000,
      playedPercentage: _playedPct(posSec, durationMs),
      premiereDate:
          dateStr.isEmpty ? null : DateTime.tryParse(dateStr),
      genres: genreNames,
      providerIds: providerIds,
      officialRating: officialRating.isEmpty ? null : officialRating,
      originalTitle: originalTitle.isEmpty ? null : originalTitle,
      productionCountries: countries,
    );
  }

  double _playedPct(int posSec, int durationMs) {
    if (durationMs <= 0) return 0;
    return ((posSec * 1000 / durationMs) * 100).clamp(0, 100);
  }

  /// 海报字段容错：字符串 / 列表 / 嵌套 `path`。
  static String _firstPath(Object? raw) {
    if (raw == null) return '';
    if (raw is String) return raw;
    if (raw is List) return raw.isEmpty ? '' : _firstPath(raw.first);
    if (raw is Map) return _firstPath(raw['path'] ?? raw['url'] ?? raw['file']);
    return '';
  }

  /// 图片路径"优先级判定"：非空且非 `local_*.jpg`。751 复核 `local_` 是
  /// 完整刮削海报（2000×3000/sys/img 200）**可用**，但同候选集里优先 hash
  /// 刮削图（质量更稳）；`local_` 作兜底候选，不再被丢弃。
  static bool _isUsableImagePath(String p) =>
      p.isNotEmpty && !p.split('/').last.startsWith('local_');

  /// 从多个候选里择优取图：优先非 `local_` 图（跳过空串/空列表），
  /// 无则退回第一个非空（`local_` 兜底）。修复 `poster:''` 遮蔽 `posters`
  /// 的取图问题。
  static String _pickImagePath(List<Object?> candidates) {
    var firstNonEmpty = '';
    for (final c in candidates) {
      final p = _firstPath(c);
      if (p.isEmpty) continue;
      if (firstNonEmpty.isEmpty) firstNonEmpty = p;
      if (_isUsableImagePath(p)) return p;
    }
    return firstNonEmpty;
  }

  /// fnOS 流列表 → [MediaStream]（Video/Audio/Subtitle 三类）。
  ///
  /// [mediaGuid]：多版本归属过滤（流行内 `media_guid` 指向所属文件版本）；
  /// null = 不过滤（全量）。
  List<MediaStream> mapStreams(Map<String, dynamic> streamList,
      {String? mediaGuid}) {
    final out = <MediaStream>[];
    void add(List<dynamic>? rows, String type) {
      if (rows == null) return;
      for (var i = 0; i < rows.length; i++) {
        final r = rows[i];
        if (r is! Map) continue;
        if (mediaGuid != null &&
            r['media_guid'] != null &&
            r['media_guid'].toString() != mediaGuid) {
          continue;
        }
        final m = Map<String, dynamic>.from(r);
        out.add(MediaStream(
          type: type,
          // 实测行字段是 `codec_name`（fntv-electron types 同款）；
          // `codec`/`coding` 是历史兼容（700：修 codec 恒空）。
          codec: (m['codec'] ?? m['coding'] ?? m['codec_name'] ?? '')
              .toString(),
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
          videoRangeType: _mapColorRange(
              (m['color_range_type'] ?? m['color_range'])?.toString()),
        ));
      }
    }

    add(streamList['video_streams'] as List?, 'Video');
    add(streamList['audio_streams'] as List?, 'Audio');
    add(streamList['subtitle_streams'] as List?, 'Subtitle');
    return out;
  }

  /// 飞牛 `color_range_type`（DolbyVision/HDR10/HLG/SDR）→ [MediaStream] 的
  /// `videoRangeType` 归一化词（DV 需 `DOVI` 才命中 [MediaStream.isDolbyVision]）。
  static String? _mapColorRange(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    switch (raw.trim()) {
      case 'DolbyVision':
        return 'DOVI';
      case 'HDR10Plus':
        return 'HDR10PLUS';
      default:
        return raw.trim(); // HDR10 / HLG / SDR 原样
    }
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
    Map<String, Object?>? filterTags,
  }) async {
    // 【根因修复】`''.split(',')` → `['']` 会让 `tags.type:['']` 全灭
    // （「全部」tab 空列表根因）。过滤空串：want 为空 = 不带类型过滤（库是啥显示啥）。
    final want = (includeItemTypes ?? '')
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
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
    // 类型标签映射预热（genres ID→中文；mapItem 消费）。
    await _ensureGenres();
    // 库 guid 缓存未热（getItems 先于 getLibraries 调用）→ 懒加载一次。
    if (_libraryGuids.isEmpty && (parentId ?? '').isNotEmpty) {
      try {
        final rows = await _client.mediadbList();
        for (final m in rows.whereType<Map>()) {
          final g = (m['guid'] ?? '').toString();
          if (g.isEmpty) continue;
          _libraryGuids.add(g);
          _libraryCategories[g] = (m['category'] ?? '').toString();
        }
      } catch (_) {}
    }
    // 【根因修复·真机实测】fnOS `item/list` 两种过滤语义不同：
    // - 库级浏览（parentId = 媒体库 guid，首页/分类页）→ **`ancestor_guid`**
    //   + `tags.type` 服务端过滤——填 `parent_guid` 恒返回空列表（首页为空根因）；
    // - 目录下钻（parentId = Directory 条目 guid）→ `parent_guid`。
    // 库 guid 集合由 [getLibraries]/[mediadbList] 缓存判定。
    final isLibrary = (parentId ?? '').isEmpty ||
        _libraryGuids.contains(parentId) ||
        _libraryGuids.isEmpty; // 缓存两连失败：按库语义兜底（首页主场景）
    // 隐藏 type 约束（拍板：筛选必须带「电影还是剧集」隐藏条件，浏览「库
    // 是啥显示啥」）：调用方显式 includeItemTypes 优先（首页行 Movie,Series）；
    // 否则按库 category 映射（Movie 库→电影、TV 库→剧集、混合/未知→全集）。
    // 目录下钻不带（下层是文件夹/文件，防误藏）。
    final typeFilter = want.isNotEmpty
        ? _fnosTypeFilter(want)
        : (isLibrary
            ? fnosHiddenType(_libraryCategories[parentId])
            : const <String>[]);
    final tags = <String, Object?>{
      if (typeFilter.isNotEmpty) 'type': typeFilter,
      // 官方八维单选筛选（值形态：genres int、其余字符串标量）。
      ...?filterTags,
    };
    final result = isLibrary
        ? await _client.itemList(
            ancestorGuid: parentId ?? '',
            tags: tags.isEmpty ? null : tags,
            sortColumn: _sortColumn(sortBy),
            sortType: (sortOrder ?? '').toLowerCase().startsWith('desc')
                ? 'DESC'
                : 'ASC',
            page: limit != null ? page : null,
            pageSize: limit,
          )
        : await _client.itemList(
            parentGuid: parentId!,
            tags: (filterTags ?? const {}).isEmpty ? null : filterTags,
            sortColumn: _sortColumn(sortBy),
            sortType: (sortOrder ?? '').toLowerCase().startsWith('desc')
                ? 'DESC'
                : 'ASC',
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

  /// Emby sortBy → fnOS sort_column（实测 create_time/release_date/sort_title/
  /// update_time 均可用）。首页 `DateLastContentAdded`（最近入库）→ create_time。
  static String _sortColumn(String? sortBy) {
    switch ((sortBy ?? '').toLowerCase()) {
      case 'datecreated':
      case 'datecreated,sortname':
      case 'datelastcontentadded':
      case 'dateadded':
        return 'create_time';
      case 'premieredate':
        return 'air_date';
      case 'productionyear':
        return 'release_date';
      case 'communityrating':
        return 'vote_average';
      default:
        return 'sort_title';
    }
  }

  /// 库 category（`mediadb/list` 实测 `Movie`/`TV`）→ 隐藏 `tags.type` 约束。
  ///
  /// 拍板语义：浏览「库是啥显示啥」、筛选**必带**「电影还是剧集」隐藏条件
  /// ——统一为始终带按库分类的 type（库内容即该类型，两者等价且更明确）。
  /// 混合/未知 category → 全集（库本身限定内容）。
  static List<String> fnosHiddenType(String? category) {
    switch ((category ?? '').toLowerCase()) {
      case 'movie':
        return const ['Movie', 'Video'];
      case 'tv':
        return const ['TV'];
      default:
        return const ['Movie', 'TV', 'Video'];
    }
  }

  /// Emby includeItemTypes → fnOS `tags.type` 服务端过滤值（实测生效：
  /// `[Movie]` 385 条、`[TV]` 0 条精确）。映射：Series→TV、Movie→Movie+Video。
  static List<String> _fnosTypeFilter(Set<String> want) {
    if (want.isEmpty) return const [];
    final out = <String>{};
    for (final w in want) {
      switch (w) {
        case 'Movie':
          out..add('Movie')..add('Video');
        case 'Series':
          out.add('TV');
        case 'Season':
          out.add('Season');
        case 'Episode':
          out.add('Episode');
        case 'Folder':
          out.add('Directory');
        default:
          out.add(w);
      }
    }
    return out.toList();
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
    await _ensureGenres();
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
    await _ensureGenres();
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
    await _ensureGenres();
    var rows = await _client.search(query);
    // 【D·自愈】索引未建时媒体 0 命中（实测 rebuild 后 385 部立即可搜）：
    // 空结果时静默重建一次（每实例一次；覆盖添加早于本功能的旧服务器），
    // 重建后本次即重查。旧版服务器无此端点时吞掉异常。
    if (rows.isEmpty && !_searchRebuildTried) {
      _searchRebuildTried = true;
      try {
        await _client.searchRebuild();
        rows = await _client.search(query);
      } on FnTvException {
        // 忽略：旧版无 search/rebuild
      }
    }
    // `search/list` 可能混入 Person（演职员）命中——只留媒体类型；
    // Person 由调用方按需另查（`person/search`，本期不做）。
    final maps = <Map<String, dynamic>>[
      for (final e in rows.whereType<Map>())
        if (((e['type'] ?? '').toString() != 'Person') &&
            (e['type'] ?? '').toString().isNotEmpty)
          Map<String, dynamic>.from(e),
    ];
    // 727：`search/list` 行本身不带可用海报字段 → mapItem 得 posterUrl=null
    // → 飞牛搜索结果卡片没海报（真机反复复现）。对**缺图**行并发补详情
    // 取海报（单项 `item/{guid}` 单 GET，带 guid 缓存；有图行零额外请求）。
    await _enrichMissingPosters(maps);
    return maps.map((m) => mapItem(m)).toList();
  }

  /// 727：搜索结果缺海报时按 guid 补详情海报（仅缺图触发，带缓存）。
  /// local_ 行仍补查（择优取 hash 刮削图；[_pickImagePath] 同语义）。
  Future<void> _enrichMissingPosters(List<Map<String, dynamic>> maps) async {
    bool hasPoster(Map m) =>
        _isUsableImagePath(_firstPath(m['poster'])) ||
        _isUsableImagePath(_firstPath(m['posters'])) ||
        _isUsableImagePath(_firstPath(m['still_path']));
    final need = <String>{
      for (final m in maps)
        if (!hasPoster(m) && (m['guid'] ?? '').toString().isNotEmpty)
          (m['guid']).toString(),
    };
    if (need.isEmpty) return;
    final resolved = <String, String>{};
    await Future.wait(need.take(48).map((id) async {
      final cached = _searchPosterCache[id];
      if (cached != null) {
        if (cached.isNotEmpty) resolved[id] = cached;
        return;
      }
      try {
        final detail = await _client.itemDetail(id);
        final p = _pickImagePath(
            [detail['poster'], detail['posters'], detail['still_path']]);
        _searchPosterCache[id] = p;
        if (p.isNotEmpty) resolved[id] = p;
      } catch (_) {
        // 单条失败静默，不阻塞其他；下次搜索再试。
      }
    }));
    if (resolved.isEmpty) return;
    for (final m in maps) {
      final id = (m['guid'] ?? '').toString();
      if (!hasPoster(m) && resolved.containsKey(id)) {
        m['poster'] = resolved[id];
      }
    }
  }

  /// 727：搜索结果 guid → 详情海报路径缓存（避免每次搜索重复补详情）。
  final Map<String, String> _searchPosterCache = {};

  @override
  Future<List<LibraryFolder>> getLibraries() async {
    _registerProxy();
    final rows = await _client.mediadbList();
    // 库 guid 缓存（getItems 库级/目录分流判定用）+ category（隐藏 type 映射）。
    _libraryGuids.clear();
    _libraryCategories.clear();
    for (final m in rows.whereType<Map>()) {
      final g = (m['guid'] ?? '').toString();
      if (g.isEmpty) continue;
      _libraryGuids.add(g);
      _libraryCategories[g] = (m['category'] ?? '').toString();
    }
    // 类型标签映射并行预热（genres ID→中文，hero 体裁行用）。
    unawaited(_ensureGenres());
    return rows.whereType<Map>().map((m) {
      // 751 P7′：库封面对齐官方 Web（fntv-electron 同源）语义——
      // `poster_type` 0=Multiple 拼贴 / 1=Single 单图（官方枚举实证）。
      // Multiple：`posters[]` 非空去重取前 3（官方 `TB()`=dedupe→slice(0,3)），
      // 横条拼贴呈现（每条 1/3 cover 裁切）；只取 posters[0] 会显示成某部
      // 片子的海报（「错图」根因）。Single：`poster` 自定义封面单图铺满。
      // `local_*.jpg` 不过滤——实测是完整刮削海报（2000×3000/sys/img 200）。
      final posterType = _toInt(m['poster_type']);
      final rawPosters = <String>[];
      if (posterType == 1) {
        final single = _firstPath(m['poster']);
        if (single.isNotEmpty) rawPosters.add(single);
      }
      if (rawPosters.isEmpty) {
        final seen = <String>{};
        final list = m['posters'];
        if (list is List) {
          for (final e in list) {
            final p = _firstPath(e);
            if (p.isEmpty || !seen.add(p)) continue;
            rawPosters.add(p);
            if (rawPosters.length >= 3) break;
          }
        }
      }
      if (rawPosters.isEmpty) {
        final single = _firstPath(m['poster']);
        if (single.isNotEmpty) rawPosters.add(single);
      }
      final urls = rawPosters.map((p) => _client.imageUrl(p)).toList();
      return LibraryFolder(
        id: (m['guid'] ?? '').toString(),
        name: (m['title'] ?? '未命名库').toString(),
        collectionType: (m['category'] ?? '').toString().toLowerCase(),
        posterUrl: urls.isNotEmpty ? urls.first : '',
        posterUrls: urls,
      );
    }).toList();
  }

  /// 790：飞牛不做图片信息探测（轮播回退 ImageTags 的 Backdrop/封面）。
  @override
  Future<List<ServerImageInfo>?> getImageInfos(String id) async => null;

  @override
  Future<MediaItem?> getItemDetails(String id, {bool light = false}) async {
    _registerProxy();
    final raw = await _client.itemDetail(id);
    if (raw.isEmpty) return null;
    // genres ID→中文映射预热（详情页体裁行）+ 国家码→中文（详情页地区行）。
    await _ensureGenres();
    await _ensureCountries();
    final item = mapItem(raw, detail: raw);
    // [light]：只要图文（首页 hero 补横图等），跳过 play_info/stream/list/
    // person（后两者可能触发服务端扫描/多一次往返）。
    if (light) return item;
    // 取流元数据：play_info（media_guid/断点/默认轨）+ stream/list（三类流，
    // 冷 4K 可能触发服务端预扫描 → 短超时降级空流，不阻塞详情）。
    Map<String, dynamic>? playInfo;
    try {
      playInfo = await _client.playInfo(id);
      if (playInfo.isNotEmpty) _playInfoCache[id] = playInfo;
    } catch (_) {}
    final mediaGuid = ((playInfo?['media_guid'] ?? '') as String).isEmpty
        ? id
        : playInfo!['media_guid'] as String;
    var files = const <Map<String, dynamic>>[];
    try {
      final sl = await _client.streamList(id,
          timeout: const Duration(seconds: 8));
      if (sl.isNotEmpty) {
        _streamListCache[id] = sl;
        files = [
          for (final f in (sl['files'] as List? ?? const []))
            if (f is Map) Map<String, dynamic>.from(f),
        ];
      }
    } catch (_) {}
    // 【多版本·700】`stream/list.files[]` 即版本（实测同片多压制并存）——
    // 全量映射 mediaSources；每版本带自己的三类流（行内 media_guid 归属）。
    // 旧版无 files 时回退单源（media_guid）。
    final sl = _streamListCache[id] ?? const <String, dynamic>{};
    final sources = _sourcesFromFiles(files, sl,
        runTimeTicks: item.runTimeTicks, fallback: item.name, fallbackId: mediaGuid);
    // 演职员（官方 `POST person/list/:guid`；失败静默不阻塞详情）。
    var people = const <MediaPerson>[];
    try {
      people = await _fetchPeople(id);
    } catch (_) {}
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
      isFavorite: item.isFavorite,
      primaryImageAspectRatio: item.primaryImageAspectRatio,
      playbackPositionMs: item.playbackPositionMs,
      playedPercentage: item.playedPercentage,
      premiereDate: item.premiereDate,
      genres: item.genres,
      providerIds: item.providerIds,
      officialRating: item.officialRating,
      originalTitle: item.originalTitle,
      productionCountries: item.productionCountries,
      people: people,
      mediaSources: sources,
    );
  }

  /// 演职员（`POST person/list/:guid` → `{total, list}`）。
  Future<List<MediaPerson>> _fetchPeople(String itemGuid) async {
    final data = await _client.personList(itemGuid);
    final rows = (data['list'] as List?) ?? const [];
    final out = <MediaPerson>[];
    for (final r in rows.whereType<Map>()) {
      final name = (r['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      final profile = _firstPath(r['profile_path']);
      out.add(MediaPerson(
        name: name,
        originalName: (r['original_name'] ?? '').toString().trim().isEmpty
            ? null
            : r['original_name'].toString().trim(),
        role: (r['role'] ?? '').toString().trim().isEmpty
            ? null
            : r['role'].toString().trim(),
        job: (r['job'] ?? '').toString().trim().isEmpty
            ? null
            : r['job'].toString().trim(),
        profileUrl: profile.isEmpty ? null : _client.imageUrl(profile),
        order: _toInt(r['order']),
      ));
    }
    out.sort((a, b) => a.order.compareTo(b.order));
    return out;
  }

  /// 版本显示名（`正义联盟：战争 (2014) · Bluray · 1080p · AVC · DTS-HD MA 5.1.strm`
  /// → `Bluray · 1080p · AVC · DTS-HD MA 5.1`）：去已知媒体扩展名 + 去
  /// 「 · 」前的标题段；无「 · 」回退文件名主干，空则回退条目名。
  static String fnosVersionName(String fileName, String fallback) {
    var s = fileName.trim();
    if (s.isEmpty) return fallback;
    const exts = {
      '.strm', '.mkv', '.mp4', '.avi', '.ts', '.m2ts', '.mov', '.flv',
      '.wmv', '.webm', '.iso', '.rmvb', '.m4v',
    };
    final dot = s.lastIndexOf('.');
    if (dot > 0 && exts.contains(s.substring(dot).toLowerCase())) {
      s = s.substring(0, dot).trim();
    }
    final sep = s.indexOf(' · ');
    if (sep > 0 && sep + 3 < s.length) s = s.substring(sep + 3).trim();
    return s.isEmpty ? fallback : s;
  }

  /// `stream/list.files[]` → [MediaSource] 列表（每版本带归属流）。
  /// 空 files 回退单源（[fallbackId] + [fallback] 名 + 全量流）。
  List<MediaSource> _sourcesFromFiles(
    List<Map<String, dynamic>> files,
    Map<String, dynamic> sl, {
    int? runTimeTicks,
    required String fallback,
    required String fallbackId,
  }) {
    if (files.isEmpty) {
      return [
        MediaSource(
          id: fallbackId,
          name: fallback,
          runTimeTicks: runTimeTicks,
          mediaStreams: mapStreams(sl),
        ),
      ];
    }
    return [
      for (final f in files)
        MediaSource(
          id: (f['guid'] ?? '').toString(),
          name: fnosVersionName((f['file_name'] ?? '').toString(), fallback),
          runTimeTicks: runTimeTicks,
          mediaStreams: mapStreams(sl, mediaGuid: (f['guid'] ?? '').toString()),
        ),
    ];
  }

  @override
  Future<List<MediaSource>> getItemSources(String id) async {
    // 【700·③】剧集多版本：`stream/list` 单请求轻量取版本（详情页批量补
    // `_episodes[*].mediaSources` 用；旧实现集行无 files → 版本 UI 恒空）。
    _registerProxy();
    try {
      var sl = _streamListCache[id];
      if (sl == null) {
        sl = await _client.streamList(id);
        if (sl.isNotEmpty) _streamListCache[id] = sl;
      }
      final files = [
        for (final f in (sl['files'] as List? ?? const []))
          if (f is Map) Map<String, dynamic>.from(f),
      ];
      if (files.isEmpty) return const [];
      return _sourcesFromFiles(files, sl, fallback: '', fallbackId: '');
    } catch (_) {
      return const [];
    }
  }

  /// 计数（`mediadb/sum` 实测 `{movie: 385, tv: 0, total: 385, favorite: 0}`）。
  @override
  Future<MediaCounts?> getItemCounts() async {
    try {
      return _countsFromSum(await _client.mediadbSum());
    } on FnTvException {
      return null;
    }
  }

  @override
  Future<LibraryCounts?> getLibraryCounts() async {
    // 【U4·700】资源统计面板：服务器页卡片统计走 getLibraryCounts——此前
    // 恒 null 导致飞牛卡片统计面板不显示。`mediadb/sum` 无「含/不含多版本」
    // 双口径（fnOS 不区分），两口径同值下发。
    try {
      final counts = _countsFromSum(await _client.mediadbSum());
      return LibraryCounts(withoutVersions: counts, withVersions: counts);
    } on FnTvException {
      return null;
    }
  }

  MediaCounts _countsFromSum(Map<String, dynamic> sum) {
    final movie = _toInt(sum['movie']);
    final tv = _toInt(sum['tv']);
    final total = _toInt(sum['total']);
    return MediaCounts(
      movies: movie,
      series: tv,
      episodes: total > movie + tv ? total - movie - tv : 0,
    );
  }

  @override
  Future<List<String>> getAncestorIds(String itemId) async => const [];

  // ── 收藏/已看/续播 ──────────────────────────────────────────

  @override
  Future<bool> setFavorite(String itemId, bool favorite) async {
    // 【官方路由表】`PUT|DELETE /item/favorite {guid}`——部分服务器版本
    // 未实现（实测 code=-6）→ 优雅降级 false（调用方回滚乐观 UI）。
    try {
      favorite
          ? await _client.setFavorite(itemId)
          : await _client.deleteFavorite(itemId);
      return true;
    } on FnTvException {
      return false;
    }
  }

  @override
  Future<bool> setWatched(String itemId, bool watched) async {
    try {
      watched
          ? await _client.setWatched(itemId)
          : await _client.deleteWatched(itemId);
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
  }) async {
    // 【700·实测】`POST /favorite/list` 可用（旧注释「无收藏 API」过时）：
    // `{total, list}` 行字段与 item/list 同族 → mapItem 直映射；排序
    // 服务端做（_sortColumn 映射）；类型过滤客户端做（接口仅藏条目本义）。
    _registerProxy();
    await _ensureGenres();
    try {
      final result = await _client.favoriteList(
        sortColumn: _sortColumn(sortBy),
        sortType: (sortOrder ?? '').toLowerCase().startsWith('desc')
            ? 'DESC'
            : 'ASC',
      );
      var items = result.items
          .whereType<Map>()
          .map((e) => mapItem(Map<String, dynamic>.from(e)))
          .toList();
      final want = (includeItemTypes ?? '')
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet();
      if (want.isNotEmpty) {
        items = items.where((it) => _typeMatches(it.type, want)).toList();
      }
      return items;
    } on FnTvException {
      return const [];
    }
  }

  @override
  Future<MediaFilterOptions> getFilterOptions({
    String? parentId,
    String? includeItemTypes,
  }) async {
    // 官方八维实数据（2026-12 实测）：`tag/list`（各维值域）+ `tag/genres`
    // （ID→中文）+ `tag/iso3166`（国家码→中文）；「是否已观看」为固定双选。
    // 维度键名按官方单复数混用（`resolution`/`decade` 单数——实测复数被忽略）。
    // 旧版服务器缺端点时整体降级空（面板隐藏分组）。
    try {
      await _ensureGenres();
      await _ensureCountries();
      final tags = await _client.tagList(ancestorGuid: parentId ?? '');
      List<MediaFilterChoice> choices(
        Object? values,
        String Function(String v) labelOf,
      ) {
        final out = <MediaFilterChoice>[];
        final seen = <String>{};
        for (final v in (values as List?) ?? const []) {
          final s = v.toString();
          if (s.isEmpty || !seen.add(s)) continue;
          out.add(MediaFilterChoice(value: s, label: labelOf(s)));
        }
        return out;
      }

      final groups = <MediaFilterGroup>[
        MediaFilterGroup(
          id: MediaFilterGroup.idGenres,
          label: '类型',
          options: choices(tags['genres'],
              (v) => _genreNames[int.tryParse(v) ?? 0] ?? v),
        ),
        MediaFilterGroup(
          id: 'resolution',
          label: '分辨率',
          options: choices(tags['resolutions'], (v) => v == '4k' ? '4K' : v),
        ),
        MediaFilterGroup(
          id: 'color_range',
          label: '视频动态范围',
          options: choices(tags['color_range'], (v) => switch (v) {
                'DolbyVision' => '杜比视界',
                _ => v,
              }),
        ),
        MediaFilterGroup(
          id: 'audio_type',
          label: '音频规格',
          options: choices(tags['audio_type'], (v) => switch (v) {
                'DolbySurround' => '杜比环绕',
                'DolbyAtmos' => '杜比全景声',
                'Stereo' => '立体声',
                'Others' => '其他',
                _ => v,
              }),
        ),
        MediaFilterGroup(
          id: 'locate',
          label: '国家/地区',
          options: choices(tags['locate'], (v) => _countryNames[v] ?? v),
        ),
        MediaFilterGroup(
          id: 'decade',
          label: '发行年份',
          options: choices(tags['decades'], (v) => switch (v) {
                'Recent' => '今年',
                'Others' => '其他',
                _ => v.endsWith('s') ? '${v.substring(0, v.length - 1)}年代' : v,
              }),
        ),
        MediaFilterGroup(
          id: 'recognition_status',
          label: '匹配状态',
          options: choices(tags['recognition_status'], (v) => switch (v) {
                '1' => '未匹配',
                '2' => '已匹配',
                '3' => '读取NFO',
                _ => v,
              }),
        ),
        const MediaFilterGroup(
          id: 'watched',
          label: '是否已观看',
          options: [
            MediaFilterChoice(value: '0', label: '未观看'),
            MediaFilterChoice(value: '1', label: '已观看'),
          ],
        ),
      ].where((g) => g.options.isNotEmpty).toList();
      return MediaFilterOptions(groups: groups);
    } on FnTvException {
      return const MediaFilterOptions();
    }
  }

  @override
  Future<List<MediaItem>> getResumeItems({int limit = 12}) async {
    await _ensureGenres();
    final rows = await _client.playList();
    return rows
        .whereType<Map>()
        .map((e) => mapItem(Map<String, dynamic>.from(e)))
        .take(limit)
        .toList();
  }

  /// 709：飞牛影视无片头片尾标记 API（接口占位，恒空降级）。
  @override
  Future<List<ServerMediaSegment>> getItemSegments(String itemId) async =>
      const [];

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
      {String? mediaSourceId,
      int? subtitleStreamIndex,
      bool forceRefresh = false}) async {
    _registerProxy();
    final pi = await _playInfo(itemId);
    final piMediaGuid = ((pi?['media_guid'] ?? '') as String);
    final mediaGuid = (mediaSourceId != null && mediaSourceId.isNotEmpty)
        ? mediaSourceId
        : (piMediaGuid.isEmpty ? itemId : piMediaGuid);
    final runTimeMs = _runtimeMsFromPlayInfo(pi);
    // 取流信息（POST /stream）：既是云盘/本地判定依据，也承载云盘直链。
    Map<String, dynamic> streamInfo;
    try {
      streamInfo = await _streamInfo(mediaGuid, forceRefresh: forceRefresh);
    } on FnTvException {
      // 老服务器无 /stream 端点：回退 NAS 本地直连（media/range）。
      return MediaServerPlayTarget(
        url: _client.videoUrl(mediaGuid),
        headers: streamHeaders,
        mediaSourceId: mediaGuid,
        runTimeMs: runTimeMs,
      );
    }
    final direct = (streamInfo['direct_link_qualities'] as List?) ?? const [];
    final hasCloud = streamInfo['cloud_storage_info'] != null;
    final directUrl = direct.isNotEmpty && direct.first is Map
        ? (direct.first['url'] ?? '').toString()
        : '';
    if (hasCloud && directUrl.isNotEmpty) {
      // 【云盘/STRM 直链】CDN URL 自带签名 query → 头只带 Cookie + User-Agent，
      // 不带 Authorization（与官方 fnproxy：云盘直链头口径一致）。
      final headers = <String, String>{};
      final header = streamInfo['header'];
      if (header is Map) {
        final cookies = header['Cookie'];
        if (cookies is List && cookies.isNotEmpty) {
          headers['Cookie'] = cookies.map((e) => e.toString()).join('; ');
        }
        final uas = header['User-Agent'];
        if (uas is List) {
          for (final ua in uas) {
            final s = (ua ?? '').toString().trim();
            if (s.isNotEmpty) {
              headers['User-Agent'] = s;
              break;
            }
          }
        }
      }
      return MediaServerPlayTarget(
        url: directUrl,
        // 700：本机续签 302 地址（过期后 mpv 重连即拿新链）；房间广播仍用
        // [url]（观众设备各自解析）。代理未启动时为 null → 回退直链。
        renewUrl: LocalMediaProxy.instance
            .renewUrl(Uri.parse(baseUrl).host, mediaGuid),
        headers: headers,
        mediaSourceId: mediaGuid,
        runTimeMs: runTimeMs,
      );
    }
    // 【NAS 本地文件】media/range 直连（无服务端扫描开销），Authorization+Cookie。
    return MediaServerPlayTarget(
      url: _client.videoUrl(mediaGuid),
      headers: streamHeaders,
      mediaSourceId: mediaGuid,
      runTimeMs: runTimeMs,
    );
  }

  int? _runtimeMsFromPlayInfo(Map<String, dynamic>? pi) {
    if (pi == null) return null;
    final item = pi['item'];
    final ms = fnDurationMs(item is Map ? item['duration'] : pi['duration']);
    if (ms > 0) return ms;
    final runtimeMin = _toInt(item is Map ? item['runtime'] : pi['runtime']);
    return runtimeMin > 0 ? runtimeMin * 60 * 1000 : null;
  }

  /// 取流信息（`POST /stream`，按 media_guid 缓存）。
  ///
  /// 直链预签名临近/已过期（或 [forceRefresh]）→ 重新 POST 换新链，
  /// 配合播放层「错误→重载」实现长播自愈（方案 C：B 打底）。
  Future<Map<String, dynamic>> _streamInfo(String mediaGuid,
      {bool forceRefresh = false}) async {
    final cached = _streamCache[mediaGuid];
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (!forceRefresh && cached != null && cached.isFresh(nowMs)) {
      return cached.data;
    }
    final data = await _client.stream(mediaGuid, userAgent: userAgent);
    _streamCache[mediaGuid] =
        _FnStreamInfo(data, parseDirectLinkExpiry(data));
    return data;
  }

  /// 解析云盘直链过期时刻（epoch ms）：AWS `X-Amz-Date`+`X-Amz-Expires`
  /// （实测 ≈12540s≈3.5h），或部分云盘 `Expires`（epoch 秒）。
  /// 非云盘/无法解析返回 null（视为不过期，缓存长期有效）。
  static int? parseDirectLinkExpiry(Map<String, dynamic> data) {
    final direct = data['direct_link_qualities'];
    if (direct is! List || direct.isEmpty || direct.first is! Map) return null;
    final url = (direct.first['url'] ?? '').toString();
    if (url.isEmpty) return null;
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final q = uri.queryParameters;
    final date = q['X-Amz-Date'];
    final expires = q['X-Amz-Expires'];
    if (date != null && expires != null) {
      final dt = _parseAmzDate(date);
      final sec = int.tryParse(expires);
      if (dt != null && sec != null) {
        return dt.millisecondsSinceEpoch + sec * 1000;
      }
    }
    final exp = int.tryParse(q['Expires'] ?? '');
    if (exp != null) return exp * 1000;
    return null;
  }

  static DateTime? _parseAmzDate(String s) {
    // 形态：20261203T134619Z
    if (s.length < 16) return DateTime.tryParse(s);
    try {
      final iso = '${s.substring(0, 4)}-${s.substring(4, 6)}-${s.substring(6, 8)}'
          'T${s.substring(9, 11)}:${s.substring(11, 13)}:${s.substring(13, 15)}Z';
      return DateTime.tryParse(iso);
    } catch (_) {
      return null;
    }
  }

  @override
  Map<String, String> get streamHeaders {
    // 实时 token：401 重登后 `_client.token` 会更���，构造时的 token 字段会过期。
    final t = _client.token.isNotEmpty ? _client.token : token;
    return {
      if (t.isNotEmpty) 'Authorization': t,
      'Cookie': 'mode=relay',
      // 700：UA 与图片/播放器口径统一（每服务器自定义优先）。
      'User-Agent': resolveEmbyUserAgent(userAgent),
    };
  }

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
    // 727：探活 `user/info` 需鉴权。同源（服务器页统计固定传配置 url）
    // 直接复用已带 token 的 `_client`（零额外客户端、测试可注入）；
    // 异源（路由测速等）新建带 token 的探针。
    final norm = (String s) => s.replaceAll(RegExp(r'/+$'), '');
    if (norm(serverUrl) == norm(baseUrl)) {
      await _client.call('get', '/v/api/v1/user/info');
      return const {};
    }
    final probe = FnTvClient(
      baseUrl: serverUrl,
      username: username,
      token: token,
      timeout: const Duration(seconds: 5),
    );
    try {
      await probe.call('get', '/v/api/v1/user/info');
    } finally {
      probe.dispose();
    }
    return const {};
  }

  // ── 媒体库封面工作室（752）────────────────────────────────

  /// 是否管理员（`user/info` → `is_admin`；真机实证 0/1）。
  @override
  Future<bool> isAdminUser() async {
    try {
      final data = await _client.call('get', '/v/api/v1/user/info');
      final m = data is Map ? data : const {};
      return (m['is_admin'] ?? 0).toString() == '1';
    } catch (_) {
      return false;
    }
  }

  /// 上传自定义媒体库封面：temp 上传 → `mdb/setPoster`（752 真机链路）。
  @override
  Future<void> uploadLibraryCover(
    String libraryId,
    List<int> bytes, {
    String contentType = 'image/png',
  }) async {
    final ext = contentType == 'image/png' ? 'png' : 'jpg';
    final up = await _client.uploadPosterTemp(bytes, filename: 'cover.$ext');
    final filename = (up['filename'] ?? '').toString();
    if (filename.isEmpty) {
      throw const FnTvException('上传封面失败：服务端未返回文件名');
    }
    // 真机实证：poster 传 filename（hash_path 会报 File Not exist）。
    await _client.setPoster(libraryId, 1, filename);
  }

  /// 恢复默认封面（`mdb/setPoster` poster_type=0 回自动拼贴）。
  @override
  Future<void> restoreLibraryCover(String libraryId) async {
    await _client.setPoster(libraryId, 0, '');
  }

  void dispose() {
    _client.dispose();
  }
}

/// `POST /stream` 取流信息 + 云盘直链过期时刻（方案 C 长播自愈用）。
class _FnStreamInfo {
  const _FnStreamInfo(this.data, this.expiresAtMs);

  final Map<String, dynamic> data;

  /// 直链过期时刻（epoch ms）；null = 本地文件/无过期信息（长期有效）。
  final int? expiresAtMs;

  /// 是否仍新鲜：留 60s 安全余量，避免临界点 403。
  bool isFresh(int nowMs) {
    final exp = expiresAtMs;
    if (exp == null) return true;
    return nowMs < exp - 60 * 1000;
  }
}

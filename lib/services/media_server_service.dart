import 'package:himi_syncwatch/models/media_segment.dart';
import 'package:himi_syncwatch/models/category_filter.dart';
import 'package:himi_syncwatch/models/emby_playback_settings.dart';
import 'package:himi_syncwatch/models/library_counts.dart';
import 'package:himi_syncwatch/models/media_counts.dart';
import 'package:himi_syncwatch/models/media_item.dart';

import 'emby_service.dart';

/// 700：媒体服务器适配层——上层 UI 零感知的统一服务接口。
///
/// 背景：HIMI 原生只对接 Emby（[EmbyService] 全链 REST）；接入飞牛影视
/// （fnOS FnNas，[FnTvMediaServerService]）后，浏览/详情/取流/字幕/进度
/// 各端点语义完全不同。本接口把「媒体库列表 + 计数 + 最近访问、季/集、
/// 详情、海报、取流、字幕、已看/播放记录」收口成一套方法签名，Emby 与
/// 飞牛各自实现，UI 调用方只认接口（`mediaServerForProvider` 分发）。
///
/// 签名与 [EmbyService] 逐字对齐（`class EmbyService implements
/// MediaServerService` 零改动收编），未来 Jellyfin/Plex 同样只加实现。
///
/// 平台差异约定：
/// - 飞牛**无**收藏 API → [setFavorite]/[getFavoriteItems] 空实现；
/// - 筛选：Emby 三组多选（`/Items/Filters`）；飞牛官方八维单选
///   （[MediaFilterOptions.groups]，数据驱动，`tag/list` 等实数据）；
/// - 取流鉴权头不同（Emby `X-Emby-Token` / 飞牛 `Authorization`+Cookie），
///   统一经 [streamHeaders] 暴露，播放器一次性下发；
/// - 飞牛 `play/record` 以**秒**计（服务端语义），毫秒入参由实现换算。
abstract class MediaServerService {
  // ── 浏览 ─────────────────────────────────────────────────────

  /// 条目列表（电影/剧集/单集；筛选、排序、分页）。
  ///
  /// [filterTags]：飞牛 tags 多维筛选（官方八维单选，值形态已按实测编码，
  /// 见 [CategoryFilter.fnosFilterTags]）；Emby 忽略此参数（走
  /// [filters]/[genres]/[years]/[officialRatings]）。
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
  });

  /// 剧集的季列表。
  Future<List<MediaItem>> getSeasons(String seriesId);

  /// 最近添加。
  Future<List<MediaItem>> getLatestItems({
    String? parentId,
    int limit = 10,
  });

  /// 相似推荐。
  Future<List<MediaItem>> getSimilarItems(String itemId, {int limit = 10});

  /// 关键词搜索（电影/剧集）。
  Future<List<MediaItem>> searchItems(String query);

  /// 媒体库列表。
  Future<List<LibraryFolder>> getLibraries();

  /// 条目详情（海报/评分/版本/流信息）。
  ///
  /// [light]：只要图文元数据（首页 hero 补横图等），跳过流解析/演职员等
  /// 重往返——Emby 单 GET 无差别；飞牛可省 play_info/stream/list/person。
  Future<MediaItem?> getItemDetails(String id, {bool light = false});

  /// 790：条目可用图片的**真实信息**（类型/索引/原始分辨率/字节数）。
  ///
  /// Emby：`GET /Items/{id}/Images`；轮播据此按「分辨率 + 压缩质量」挑图，
  /// 跳过低清/旧图。默认 null（飞牛等不支持 → 调用方回退 ImageTags 逻辑）。
  Future<List<ServerImageInfo>?> getImageInfos(String id) async => null;

  /// 条目可用版本（多版本切换 UI 用；单请求轻量）。
  /// 飞牛 = `stream/list` 的 `files[]`（每版本带归属流）；Emby = 详情
  /// MediaSources。失败返回空（UI 回退默认版本）。
  Future<List<MediaSource>> getItemSources(String id);

  /// 电影/剧集/单集总数统计（失败返回 null，不阻塞调用方）。
  Future<MediaCounts?> getItemCounts();

  /// 各类目计数（首页概览）。
  Future<LibraryCounts?> getLibraryCounts();

  /// 祖先 id 链（条目 → 所属库，播放阈值解析用）。
  Future<List<String>> getAncestorIds(String itemId);

  // ── 收藏/已看/续播 ──────────────────────────────────────────

  Future<bool> setFavorite(String itemId, bool favorite);

  Future<bool> setWatched(String itemId, bool watched);

  /// 移出「继续观看」。
  Future<bool> removeFromResume(String itemId);

  /// 写续播位置（毫秒）。
  Future<bool> setPlaybackPosition(String itemId, int positionMs);

  /// 清续播位置（从头播放）。
  Future<bool> clearPlaybackPosition(String itemId);

  /// 全部收藏条目。
  Future<List<MediaItem>> getFavoriteItems({
    String? includeItemTypes,
    String? sortBy,
    String? sortOrder,
    String? filters,
    String? genres,
    String? years,
    String? officialRatings,
  });

  /// 筛选面板可选项（Emby：类型/年份/分级；飞牛：官方八维 [MediaFilterOptions.groups]）。
  Future<MediaFilterOptions> getFilterOptions({
    String? parentId,
    String? includeItemTypes,
  });

  /// 「继续观看」条目。
  Future<List<MediaItem>> getResumeItems({int limit = 12});

  /// 709：服务器官方片头片尾标记（Emby `GET /Items/{id}/Segments`）。
  /// 默认空表——飞牛影视等无此 API 的服务端静默降级（开关打开也无段）。
  Future<List<ServerMediaSegment>> getItemSegments(String itemId) async =>
      const [];

  // ── 媒体库封面工作室（752）────────────────────────────────

  /// 当前用户是否管理员/服主（封面上传等特权操作的显示/执行门）。
  /// Emby `Policy.IsAdministrator` / 飞牛 `user/info.is_admin`；
  /// 默认 false（失败按无特权收敛）。
  Future<bool> isAdminUser() async => false;

  /// 上传自定义媒体库封面（替换服务端该库封面）。
  ///
  /// Emby：`POST /Items/{id}/Images/Primary`；飞牛：temp 上传 +
  /// `mdb/setPoster`。普通用户禁止（服务端也会拒绝，双保险）。
  Future<void> uploadLibraryCover(
    String libraryId,
    List<int> bytes, {
    String contentType = 'image/png',
  }) async =>
      throw UnimplementedError('uploadLibraryCover 未实现');

  /// 恢复媒体库默认封面（清除服务端自定义封面）。
  Future<void> restoreLibraryCover(String libraryId) async =>
      throw UnimplementedError('restoreLibraryCover 未实现');

  // ── 播放阈值（Emby 语义；飞牛返回默认值）──────────────────

  Future<Map<String, EmbyPlaybackSettings>> getLibraryPlaybackSettings();

  Future<EmbyPlaybackSettings> getGlobalPlaybackSettings();

  // ── 取流/播放会话 ───────────────────────────────────────────

  /// 播放会话 id（服务端进度写入凭据）。
  Future<String?> getPlaySessionId({
    required String itemId,
    String? mediaSourceId,
  });

  /// 播放解析：会话 id + 可用版本（[MediaSource.id] 即取流用的媒体源 id）。
  Future<EmbyPlaybackInfo> getPlaybackInfo({
    required String itemId,
    String? mediaSourceId,
  });

  /// 起播上报。
  Future<bool> reportPlaybackStart({
    required String itemId,
    required String playSessionId,
    String? mediaSourceId,
    int positionMs = 0,
  });

  /// 进度上报。
  Future<bool> reportPlaybackProgress({
    required String itemId,
    required String playSessionId,
    String? mediaSourceId,
    int positionMs = 0,
    bool isPaused = false,
  });

  /// 停止上报（带最终位置）。
  Future<bool> reportPlaybackStopped({
    required String itemId,
    required String playSessionId,
    String? mediaSourceId,
    int positionMs = 0,
  });

  /// 解析可播放地址 + 请求头（**异步**：飞牛的 `media/range/{media_guid}` 需
  /// 先经 `play_info`/`stream/list` 把 item guid 解析成 media guid）。
  ///
  /// [forceRefresh]：强制重新解析（飞牛云盘直链是预签名、约 3.5h 过期——
  /// 播放错误重载时置 true，绕过缓存拿新链，实现长播自愈）。Emby 无副作用。
  Future<MediaServerPlayTarget> resolvePlayTarget(String itemId,
      {String? mediaSourceId, int? subtitleStreamIndex, bool forceRefresh = false});

  /// 取流请求头（一次性下发给播放器；含各平台鉴权差异）。
  Map<String, String> get streamHeaders;

  // ── 字幕 ───────────────────────────────────────────────────

  /// 单条字幕轨下载地址。
  String getSubtitleUrl(
    String itemId, {
    required int subtitleIndex,
    required String mediaSourceId,
    String format = 'srt',
    int? startPositionTicks,
  });

  /// 字幕文本（延迟偏移外挂用）。
  Future<String> fetchSubtitleText(
    String itemId, {
    required int subtitleIndex,
    required String mediaSourceId,
    String format = 'srt',
  });

  // ── 图片 ───────────────────────────────────────────────────

  /// 海报/剧照地址。
  String getImageUrl(String itemId, {String type = 'Primary'});

  /// 图片请求头（飞牛图片端点需 Authx 签名；Emby 为空）。
  Map<String, String> imageHeaders(String url) => const {};

  /// 连通性探测（服务器卡片延迟测量；网络失败抛异常，HTTP 响应即算通）。
  Future<Map<String, dynamic>> pingServer(String serverUrl, {String? userAgent});
}

/// [MediaServerService.resolvePlayTarget] 解析结果：可播放地址 + 请求头。
class MediaServerPlayTarget {
  const MediaServerPlayTarget({
    required this.url,
    this.headers = const {},
    this.mediaSourceId,
    this.runTimeMs,
    this.renewUrl,
  });

  /// 交给播放器的地址（Emby 代理流 / 飞牛 `media/range` 直链 / 云盘 CDN 直链）。
  /// 房间分发用本字段（观众设备各自解析/续签）。
  final String url;

  /// 本机续签地址（飞牛云盘直链过期后 mpv 重连此处拿新链——`/go` 302，
  /// 官方 fnproxy 同款语义）；null = 无需续签（Emby/本地文件）。
  final String? renewUrl;

  /// 随流一次性下发的请求头（Emby `X-Emby-Token` / 飞牛 `Authorization` 等）。
  final Map<String, String> headers;

  /// 实际生效的媒体源 id（多版本场景回填）。
  final String? mediaSourceId;

  /// 服务器给出的时长（毫秒；起播回退时长用）。
  final int? runTimeMs;
}


/// 790：服务端图片信息（Emby `ImageInfo`）。
class ServerImageInfo {
  const ServerImageInfo({
    required this.imageType,
    required this.imageIndex,
    required this.width,
    required this.height,
    this.sizeBytes = 0,
  });

  /// 图片类型（Emby 枚举名：`Primary` / `Backdrop` / `Thumb` / `Logo` …）。
  final String imageType;

  /// 同类型多图时的索引（Emby `ImageIndex`）。
  final int imageIndex;

  final int width;
  final int height;

  /// 原图字节数（用于每像素字节 bpp 判断压缩质量/旧图）。
  final int sizeBytes;

  /// 每像素字节数（压缩质量代理；旧图/低质图同分辨率下显著偏小）。
  double get bitsPerPixel {
    final px = width * height;
    if (px <= 0) return 0;
    return sizeBytes / px;
  }

  /// 宽高比（宽/高；横图 >1）。
  double get aspect => height <= 0 ? 0 : width / height;

  factory ServerImageInfo.fromJson(Map<String, dynamic> json) {
    return ServerImageInfo(
      imageType: (json['ImageType'] ?? '').toString(),
      imageIndex: (json['ImageIndex'] as num?)?.toInt() ?? 0,
      width: (json['Width'] as num?)?.toInt() ?? 0,
      height: (json['Height'] as num?)?.toInt() ?? 0,
      sizeBytes: (json['Size'] as num?)?.toInt() ?? 0,
    );
  }
}

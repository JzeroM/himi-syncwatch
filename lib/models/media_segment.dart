/// 播放片段类型（与 Jellyfin MediaSegments / Emby ChapterMarkerType 对齐）。
enum MediaSegmentType {
  intro,
  outro,
  recap,
  preview,
  commercial,
  unknown,
}

/// 片段来源：手动标记优先级永远最高。
enum MediaSegmentSource {
  manual,
  embyChapter,

  /// 709：服务器官方片头片尾标记（Emby `GET /Items/{id}/Segments`，
  /// Type=Intro/Credits）——与同类软件（Emby/Jellyfin/Infuse 官方客户端）
  /// 同源；开关 `useServerSegments` 打开才采用。
  serverSegment,
}

/// Emby `Segments[]`（官方 Intro/Credits 标记）轻量模型。
///
/// 与章节（Chapters）是**不同概念**：Segments 是服务器端专门生成的
/// 片头/片尾标记（检测/插件），语义准确；章节只是任意分段点。
class ServerMediaSegment {
  const ServerMediaSegment({
    required this.type,
    required this.startMs,
    required this.endMs,
  });

  final MediaSegmentType type;
  final int startMs;
  final int endMs;

  /// 解析 `GET /Items/{id}/Segments` 响应（Emby/Jellyfin 同形）。
  ///
  /// 只认 Intro/Credits；EndTicks 缺失时按 Intro 60s / Credits 30s 兜底，
  /// 任何异常返回空表（旧服务器无此 API 静默降级）。
  static List<ServerMediaSegment> listFromJson(Object? json) {
    if (json is! List) return const [];
    final out = <ServerMediaSegment>[];
    for (final raw in json) {
      if (raw is! Map) continue;
      final m = raw.cast<String, dynamic>();
      final typeStr = (m['Type'] ?? m['type'])?.toString().toLowerCase();
      final type = switch (typeStr) {
        'intro' => MediaSegmentType.intro,
        'credits' => MediaSegmentType.outro,
        _ => null,
      };
      if (type == null) continue;
      final startTicks = (m['StartPositionTicks'] as num?)?.toInt() ?? 0;
      final endTicks =
          (m['EndTicks'] as num?)?.toInt() ?? (m['EndTicks'.toLowerCase()] as num?)?.toInt();
      final fallbackMs = type == MediaSegmentType.intro ? 60000 : 30000;
      final startMs = startTicks ~/ 10000;
      final endMs = endTicks != null
          ? endTicks ~/ 10000
          : startMs + fallbackMs;
      if (startMs < 0 || endMs <= startMs) continue;
      out.add(ServerMediaSegment(type: type, startMs: startMs, endMs: endMs));
    }
    return out;
  }
}

/// Emby `Chapters[]` 的轻量模型。
class MediaChapter {
  const MediaChapter({
    required this.startMs,
    this.name = '',
    this.markerType = '',
  });

  final int startMs;
  final String name;
  final String markerType;

  factory MediaChapter.fromJson(Map<String, dynamic> json) {
    final startTicks = json['StartPositionTicks'];
    final startMs = startTicks is num ? startTicks.toInt() ~/ 10000 : 0;
    return MediaChapter(
      startMs: startMs < 0 ? 0 : startMs,
      name: json['Name'] as String? ?? '',
      markerType: json['MarkerType']?.toString() ?? '',
    );
  }
}

/// 一段可跳过的播放区间。
class MediaSegment {
  const MediaSegment({
    required this.type,
    required this.startMs,
    required this.endMs,
    required this.source,
  });

  final MediaSegmentType type;
  final int startMs;
  final int endMs;
  final MediaSegmentSource source;

  String get key => '${type.name}:$startMs:$endMs:${source.name}';

  bool contains(int positionMs) => positionMs >= startMs && positionMs < endMs;

  bool isValid(int durationMs) =>
      startMs >= 0 &&
      endMs > startMs &&
      (durationMs <= 0 || startMs < durationMs);

  MediaSegment clampTo(int durationMs) {
    if (durationMs <= 0) return this;
    return MediaSegment(
      type: type,
      startMs: startMs.clamp(0, durationMs),
      endMs: endMs.clamp(0, durationMs),
      source: source,
    );
  }
}

/// 手动标记的本地记录。剧集按 seriesId 共享，电影按 itemId。
class ManualSegmentRecord {
  const ManualSegmentRecord({
    required this.serverId,
    required this.providerIds,
    this.seriesId,
    this.itemId,
    this.introEndMs,
    this.creditsStartMs,
    required this.updatedAtMs,
  });

  final String serverId;
  final String? seriesId;
  final String? itemId;
  final Map<String, String> providerIds;

  /// 片头结束/正片开始位置；null = 未手动设置。
  final int? introEndMs;

  /// 片尾开始位置；null = 未手动设置。
  final int? creditsStartMs;

  final int updatedAtMs;

  String get key => '$serverId|${seriesId ?? itemId ?? ''}';

  bool get hasMarkers => introEndMs != null || creditsStartMs != null;

  static const Object _unset = Object();

  ManualSegmentRecord copyWith({
    Object? introEndMs = _unset,
    Object? creditsStartMs = _unset,
    int? updatedAtMs,
    String? seriesId,
    String? itemId,
    Map<String, String>? providerIds,
  }) {
    return ManualSegmentRecord(
      serverId: this.serverId,
      seriesId: seriesId ?? this.seriesId,
      itemId: itemId ?? this.itemId,
      providerIds: providerIds ?? this.providerIds,
      introEndMs:
          identical(introEndMs, _unset) ? this.introEndMs : introEndMs as int?,
      creditsStartMs: identical(creditsStartMs, _unset)
          ? this.creditsStartMs
          : creditsStartMs as int?,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'serverId': serverId,
        if (seriesId != null) 'seriesId': seriesId,
        if (itemId != null) 'itemId': itemId,
        'providerIds': providerIds,
        if (introEndMs != null) 'introEndMs': introEndMs,
        if (creditsStartMs != null) 'creditsStartMs': creditsStartMs,
        'updatedAtMs': updatedAtMs,
      };

  factory ManualSegmentRecord.fromJson(Map<String, dynamic> json) {
    return ManualSegmentRecord(
      serverId: json['serverId'] as String? ?? '',
      seriesId: json['seriesId'] as String?,
      itemId: json['itemId'] as String?,
      providerIds: (json['providerIds'] as Map?)
              ?.map((k, v) => MapEntry(k.toString(), v?.toString() ?? '')) ??
          const {},
      introEndMs: (json['introEndMs'] as num?)?.toInt(),
      creditsStartMs: (json['creditsStartMs'] as num?)?.toInt(),
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

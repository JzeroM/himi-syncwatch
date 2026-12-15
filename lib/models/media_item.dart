import 'media_segment.dart';

class MediaStream {
  final String type;
  final String codec;
  final String? title;
  final String? language;
  final int? width;
  final int? height;
  final int? channels;
  final bool? isDefault;
  final int index;
  final bool isForced;
  final bool isExternal;
  final String? displayTitle;
  final String? displayLanguage;
  final String? subtitleLocationType;
  final String? channelLayout;
  final int? bitRate;
  final int? sampleRate;
  final String? videoRange;
  final String? extendedVideoType;
  final String?
      extendedVideoSubType; // DV Profile: DoviProfile50/DoviProfile81 等

  /// Emby `VideoRangeType`（SDR/HDR10/HLG/DOVI）：比 `VideoRange`
  /// 可靠——strm/部分重封装项 `VideoRange` 常错标 SDR（1.1.187）。
  final String? videoRangeType;

  /// 色彩元数据（Emby 流字段）：bt2020+smpte2084 = HDR10，
  /// arib-std-b67 = HLG。VideoRange 缺失时兜底推断。
  final String? colorPrimaries;
  final String? colorSpace;
  final String? transferCharacteristics;

  // ---- 详情页「媒体信息」展示用（Emby 流字段）----
  final String? profile;
  final int? level;
  final int? bitDepth;
  final String? pixelFormat;
  final int? refFrames;
  final double? frameRate;
  final bool? isInterlaced;

  MediaStream({
    required this.type,
    required this.codec,
    this.title,
    this.language,
    this.width,
    this.height,
    this.channels,
    this.isDefault,
    this.index = 0,
    this.isForced = false,
    this.isExternal = false,
    this.displayTitle,
    this.displayLanguage,
    this.subtitleLocationType,
    this.channelLayout,
    this.bitRate,
    this.sampleRate,
    this.videoRange,
    this.extendedVideoType,
    this.extendedVideoSubType,
    this.videoRangeType,
    this.colorPrimaries,
    this.colorSpace,
    this.transferCharacteristics,
    this.profile,
    this.level,
    this.bitDepth,
    this.pixelFormat,
    this.refFrames,
    this.frameRate,
    this.isInterlaced,
  });

  factory MediaStream.fromJson(Map<String, dynamic> json) {
    return MediaStream(
      type: json['Type'] ?? '',
      codec: json['Codec'] ?? '',
      title: json['Title'],
      language: json['Language'],
      width: json['Width'],
      height: json['Height'],
      channels: json['Channels'],
      isDefault: json['IsDefault'],
      index: json['Index'] ?? 0,
      isForced: json['IsForced'] ?? false,
      isExternal: json['IsExternal'] ?? false,
      displayTitle: json['DisplayTitle'],
      displayLanguage: json['DisplayLanguage'],
      subtitleLocationType: json['SubtitleLocationType'],
      channelLayout: json['ChannelLayout'],
      bitRate: json['BitRate'] as int?,
      sampleRate: json['SampleRate'] as int?,
      videoRange: json['VideoRange'],
      extendedVideoType: json['ExtendedVideoType'],
      extendedVideoSubType: json['ExtendedVideoSubType'],
      videoRangeType: json['VideoRangeType'],
      colorPrimaries: json['ColorPrimaries'],
      colorSpace: json['ColorSpace'],
      // Emby 实测色彩传输字段名为 ColorTransfer（smpte2084），非
      // TransferCharacteristics；两者兼容读取（1.1.188）
      transferCharacteristics:
          json['TransferCharacteristics'] ?? json['ColorTransfer'],
      profile: json['Profile'],
      level: json['Level'] as int?,
      bitDepth: json['BitDepth'] as int?,
      pixelFormat: json['PixelFormat'],
      refFrames: json['RefFrames'] as int?,
      frameRate: ((json['RealFrameRate'] ?? json['AverageFrameRate']) as num?)
          ?.toDouble(),
      isInterlaced: json['IsInterlaced'] as bool?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'Type': type,
      'Codec': codec,
      if (title != null) 'Title': title,
      if (language != null) 'Language': language,
      if (width != null) 'Width': width,
      if (height != null) 'Height': height,
      if (channels != null) 'Channels': channels,
      if (isDefault != null) 'IsDefault': isDefault,
      'Index': index,
      'IsForced': isForced,
      'IsExternal': isExternal,
      if (displayTitle != null) 'DisplayTitle': displayTitle,
      if (displayLanguage != null) 'DisplayLanguage': displayLanguage,
      if (subtitleLocationType != null)
        'SubtitleLocationType': subtitleLocationType,
      if (channelLayout != null) 'ChannelLayout': channelLayout,
      if (bitRate != null) 'BitRate': bitRate,
      if (sampleRate != null) 'SampleRate': sampleRate,
      if (videoRange != null) 'VideoRange': videoRange,
      if (extendedVideoType != null) 'ExtendedVideoType': extendedVideoType,
      if (extendedVideoSubType != null)
        'ExtendedVideoSubType': extendedVideoSubType,
      if (videoRangeType != null) 'VideoRangeType': videoRangeType,
      if (colorPrimaries != null) 'ColorPrimaries': colorPrimaries,
      if (colorSpace != null) 'ColorSpace': colorSpace,
      if (transferCharacteristics != null)
        'TransferCharacteristics': transferCharacteristics,
    };
  }

  bool get isTextSubtitle => type == 'Subtitle';
  bool get isInternalStream => subtitleLocationType == 'InternalStream';

  /// 归一化视频范围/类型值：大写并去空格。
  ///
  /// Emby 实测（1.1.188）：`VideoRange` 返回 `"HDR 10"`（带空格+10）、
  /// `ExtendedVideoType` 返回 `"Hdr10"`，原精确匹配 `HDR`/`PQ` 全部落空
  /// → HDR10 误标 SDR。统一归一化后比较。
  String get _videoRangeNorm =>
      videoRange?.toUpperCase().replaceAll(' ', '') ?? '';
  String get _videoRangeTypeNorm =>
      videoRangeType?.toUpperCase().replaceAll(' ', '') ?? '';
  String get _extendedVideoTypeNorm =>
      extendedVideoType?.toUpperCase().replaceAll(' ', '') ?? '';

  /// 杜比视界检测（ExtendedVideoType 或 VideoRangeType=DOVI，归一化）。
  bool get isDolbyVision =>
      _extendedVideoTypeNorm == 'DOLBYVISION' || _videoRangeTypeNorm == 'DOVI';

  /// 传输特性是否 PQ（HDR10 信号）：smpte2084/st2084。
  bool get _transferIsPQ {
    final t = (transferCharacteristics ?? '').toLowerCase();
    return t.contains('smpte2084') || t.contains('st2084');
  }

  /// 传输特性是否 HLG：arib-std-b67。
  bool get _transferIsHLG =>
      (transferCharacteristics ?? '').toLowerCase().contains('arib-std-b67');

  /// 是否 HLG 内容（VideoRangeType / VideoRange / 传输特性归一化匹配）。
  ///
  /// 注意：HLG 不计入 [isHDR]（历史语义：路由只针对 HDR10/DV），但仍属
  /// HDR 输出范畴——非 DV HDR 输出策略按此判定 HLG → `bt2100hlg`。
  bool get isHLG =>
      _videoRangeTypeNorm == 'HLG' ||
      _videoRangeNorm == 'HLG' ||
      _transferIsHLG;

  /// HDR 类型检测（HDR10/Dolby Vision）。
  ///
  /// 分层判定（1.1.187/1.1.188）：DV → VideoRangeType → VideoRange →
  /// ExtendedVideoType → 传输特性；全部归一化匹配（Emby 实测
  /// `VideoRange: "HDR 10"`、`ExtendedVideoType: "Hdr10"`）。
  /// HLG 不计入（历史语义，路由决策只针对 HDR10/DV 直写 wedge）。
  bool get isHDR =>
      isDolbyVision ||
      const {'HDR10', 'HDR10PLUS', 'PQ'}.contains(_videoRangeTypeNorm) ||
      const {'HDR', 'HDR10', 'PQ'}.contains(_videoRangeNorm) ||
      _extendedVideoTypeNorm == 'HDR10' ||
      _transferIsPQ;

  /// HDR 类型标签（含 HLG 展示）。
  String get hdrLabel {
    if (isDolbyVision) {
      if (extendedVideoSubType == 'DoviProfile50') return 'Dolby Vision P5';
      if (extendedVideoSubType == 'DoviProfile76') return 'Dolby Vision P7';
      if (extendedVideoSubType == 'DoviProfile81') return 'Dolby Vision P8';
      if (extendedVideoSubType == 'DoviProfile84') return 'Dolby Vision P8.4';
      return 'Dolby Vision';
    }
    if (_videoRangeTypeNorm == 'HDR10PLUS') return 'HDR10+';
    if (_videoRangeTypeNorm == 'HDR10' || _videoRangeTypeNorm == 'PQ') {
      return 'HDR10';
    }
    if (const {'HDR', 'HDR10', 'PQ'}.contains(_videoRangeNorm)) return 'HDR10';
    if (_extendedVideoTypeNorm == 'HDR10') return 'HDR10';
    if (_transferIsPQ) return 'HDR10';
    if (_videoRangeTypeNorm == 'HLG' ||
        _videoRangeNorm == 'HLG' ||
        _transferIsHLG) {
      return 'HLG';
    }
    return 'SDR';
  }

  /// DV Profile 5 检测（单层，IPT-PQ 色彩空间，需要特殊处理）
  bool get isDolbyVisionProfile5 =>
      isDolbyVision && extendedVideoSubType?.contains('Profile50') == true;

  /// 视频范围缩写（详情页顶部附加信息用，防杜比标签过长）：
  /// `Dolby Vision P5` → `DV P5`，`Dolby Vision` → `DV`；
  /// `SDR/HDR10/HDR10+/HLG` 保持不变。
  String get hdrShortLabel => hdrLabel.replaceFirst('Dolby Vision', 'DV');

  /// 分辨率规格简称（HD/FHD/QHD/4K…）。
  String? get resolutionShortLabel => resolutionShortLabelFor(width, height);

  String get displayInfo {
    if (displayTitle != null && displayTitle!.isNotEmpty) {
      return displayTitle!;
    }
    switch (type) {
      case 'Video':
        if (width != null && height != null) return '$codec ${width}x$height';
        return codec;
      case 'Audio':
        final ch = channelLayout ?? (channels != null ? '$channels ch' : '');
        final lang = language != null && language != 'und' ? ' $language' : '';
        final t = title != null && title!.isNotEmpty ? ' $title' : '';
        return '$codec$lang$t $ch'.trim();
      case 'Subtitle':
        final lang = displayLanguage ?? language ?? '';
        final forced = isForced ? ' (forced)' : '';
        return '$lang (${codec.toUpperCase()})$forced'.trim();
      default:
        return codec;
    }
  }

  String get label {
    final lang = displayLanguage ?? language ?? '';
    if (lang.isEmpty || lang == 'und') return codec.toUpperCase();
    return lang;
  }
}

class MediaSource {
  final String id;
  final String name;
  final String? path;
  final int? width;
  final int? height;
  final String? container;
  final int? size;
  final List<MediaStream> mediaStreams;
  final int? defaultAudioStreamIndex;
  final int? defaultSubtitleStreamIndex;

  /// 总码率（Emby `MediaSourceInfo.Bitrate`，bit/s）；版本偏好排序用。
  final int? bitrate;

  /// 服务器给出的媒体时长（Emby `MediaSourceInfo.RunTimeTicks`，100ns）。
  final int? runTimeTicks;

  /// 服务器返回的直链播放地址（Emby `MediaSourceInfo.DirectStreamUrl`）。
  final String? directStreamUrl;

  /// 转码播放地址（Emby `MediaSourceInfo.TranscodingUrl`）。
  final String? transcodingUrl;

  /// 播放协议（Emby `MediaSourceInfo.Protocol`，如 `Http`/`File`）。
  final String? protocol;

  /// 是否远程源（Emby `MediaSourceInfo.IsRemote`）。
  final bool isRemote;

  MediaSource({
    required this.id,
    required this.name,
    this.path,
    this.width,
    this.height,
    this.container,
    this.size,
    this.mediaStreams = const [],
    this.defaultAudioStreamIndex,
    this.defaultSubtitleStreamIndex,
    this.bitrate,
    this.runTimeTicks,
    this.directStreamUrl,
    this.transcodingUrl,
    this.protocol,
    this.isRemote = false,
  });

  factory MediaSource.fromJson(Map<String, dynamic> json) {
    return MediaSource(
      id: json['Id'] ?? '',
      name: json['Name'] ?? '',
      path: json['Path'],
      width: json['Width'],
      height: json['Height'],
      container: json['Container'],
      size: json['Size'] as int?,
      mediaStreams: (json['MediaStreams'] as List<dynamic>?)
              ?.map((s) => MediaStream.fromJson(s))
              .toList() ??
          [],
      defaultAudioStreamIndex: json['DefaultAudioStreamIndex'] as int?,
      defaultSubtitleStreamIndex: json['DefaultSubtitleStreamIndex'] as int?,
      bitrate: json['Bitrate'] as int?,
      runTimeTicks: json['RunTimeTicks'] as int?,
      directStreamUrl: json['DirectStreamUrl'] as String?,
      transcodingUrl: json['TranscodingUrl'] as String?,
      protocol: json['Protocol'] as String?,
      isRemote: json['IsRemote'] as bool? ?? false,
    );
  }

  List<MediaStream> get audioStreams =>
      mediaStreams.where((s) => s.type == 'Audio').toList();

  List<MediaStream> get subtitleStreams =>
      mediaStreams.where((s) => s.type == 'Subtitle').toList();

  MediaStream? get videoStream =>
      mediaStreams.where((s) => s.type == 'Video').firstOrNull;

  /// 是否 HDR（含杜比视界）：版本偏好排序用。
  bool get isHdr => videoStream?.isHDR ?? false;

  /// 是否杜比视界：版本偏好排序用。
  bool get isDolbyVision => videoStream?.isDolbyVision ?? false;

  /// 版本偏好排序用的码率：优先 `MediaSource.Bitrate`，回退视频流码率，缺失 0。
  int get effectiveBitrate => bitrate ?? videoStream?.bitRate ?? 0;

  MediaStream? get defaultAudioStream {
    if (defaultAudioStreamIndex == null) return audioStreams.firstOrNull;
    return audioStreams
        .where((s) => s.index == defaultAudioStreamIndex)
        .firstOrNull;
  }

  MediaStream? get defaultSubtitleStream {
    if (defaultSubtitleStreamIndex == null) return null;
    return subtitleStreams
        .where((s) => s.index == defaultSubtitleStreamIndex)
        .firstOrNull;
  }

  String get displayLabel {
    final parts = <String>[name];
    if (width != null) {
      if (width! >= 3840) {
        parts.add('4K');
      } else if (width! >= 1920) {
        parts.add('1080p');
      } else if (width! >= 1280) {
        parts.add('720p');
      } else {
        parts.add('${width}p');
      }
    }
    if (container != null) parts.add(container!);
    if (size != null) {
      final gb = size! / (1024 * 1024 * 1024);
      parts.add('${gb.toStringAsFixed(1)} GB');
    }
    return parts.join(' · ');
  }
}

/// 外部链接（IMDb/TMDb/TVDB…）。
class ExternalUrl {
  const ExternalUrl({required this.name, required this.url});

  final String name;
  final String url;
}

/// 演职员条目（飞牛 `POST person/list/:guid` 实测字段族）。
class MediaPerson {
  const MediaPerson({
    required this.name,
    this.originalName,
    this.role,
    this.job,
    this.profileUrl,
    this.order = 0,
  });

  final String name;

  /// 原始外文名（`original_name`；与 [name] 相同时 UI 不重复展示）。
  final String? originalName;

  /// 饰演角色（Actor 行的 `role`，如 "Kamijou Touma (voice)"）。
  final String? role;

  /// 职务（`Actor`/`Director`/…）。
  final String? job;

  /// 头像图 URL（`profile_path` 经服务图片端点产出；无图 null）。
  final String? profileUrl;

  /// 服务端排序（`order`，1 起；导演/主演在前）。
  final int order;
}

class MediaItem {
  final String id;
  final String name;
  final String? overview;
  final String? posterUrl;
  final String? backdropUrl;

  /// 缩略图（`ImageTags.Thumb`，通常 16:9 宽图，如 2666×1500）——789：
  /// 轮播（Win/TV）与详情 hero 的首选宽图源；无则为 null。
  final String? thumbUrl;

  /// 首页轮播用宽幅背景（`Backdrop` 高分辨率，`maxWidth=1600&quality=90`）；
  /// 无 Backdrop 资源为 null（回退 [posterUrl]）。
  final String? backdropWideUrl;

  /// 790：服务端各张 Backdrop 的缓存 tag（`BackdropImageTags[]`，与索引
  /// 一一对应）。轮播探测挑出第 N 张后，用 `backdropTags[N]` 对齐取图
  /// tag——服务端换图即换 tag → 客户端旧缓存自动失效。
  final List<String> backdropTags;

  /// 服务端刮削的烂番茄影评分（Emby `CriticRating`，0–100）；
  /// 无刮削数据为 null（698 字段挖掘）。
  final double? criticRating;

  /// 服务端刮削的自定义评分（Emby `CustomRating`，豆瓣刮削插件常写豆瓣分）。
  /// 原样保存，豆瓣分解析见 [doubanRating]（698 字段挖掘）。
  final String? customRating;

  /// 标题艺术字图（`ImageTags.Logo`，透明宽幅 PNG）；无 Logo 资源为 null。
  final String? logoUrl;
  final String? year;
  final String? officialRating;
  final double? communityRating;
  final String type;
  final String? seriesName;

  /// 所属剧集 id（Emby `SeriesId`，仅 Episode 类型有值）。
  /// 继续观看/收藏的集条目点击时，用此 id 跳转到剧详情页。
  final String? seriesId;

  /// 所属父条目 id（Emby `ParentId`）：用于把条目映射到其所属媒体库，
  /// 从而套用该库的播放阈值（`Min/MaxResumePct` 等）。
  final String? parentId;
  final int? indexNumber;
  final int? parentIndexNumber;
  final List<String> genres;
  final int? runTimeTicks;
  final List<MediaChapter> chapters;
  final List<MediaStream> mediaStreams;
  final int? childCount;
  final double? primaryImageAspectRatio;
  final List<MediaSource> mediaSources;

  /// 首播/上映日期（`PremiereDate` ISO 字符串），剧集卡展示「2022年3月31日」用。
  final DateTime? premiereDate;

  /// 当前用户是否已收藏（Emby `UserData.IsFavorite`；收藏功能用）。
  final bool isFavorite;

  /// 当前用户是否已观看（Emby `UserData.Played`；标记已观看功能用）。
  final bool isWatched;

  /// 续播位置（毫秒；`UserData.PlaybackPositionTicks ÷ 10000`，缺省 0）。
  final int playbackPositionMs;

  /// 已观看百分比（0~100；`UserData.PlayedPercentage`，缺省 0）。
  final double playedPercentage;

  /// 外部链接（Emby `ExternalUrls`：Name/Url，如 IMDb/TMDb/TVDB）。
  final List<ExternalUrl> externalUrls;

  /// 外部 id（Emby `ProviderIds`：Imdb/Tmdb/Tvdb…）。
  final Map<String, String> providerIds;

  /// 工作室（Emby `Studios[].Name`）。
  final List<String> studios;

  /// 原始标题（飞牛 `original_title`；详情页展示原名）。
  final String? originalTitle;

  /// 制片国家/地区（飞牛 `production_countries`，已映射本地化中文名）。
  final List<String> productionCountries;

  /// 演职员（飞牛 `POST person/list/:guid`；Emby 暂无 → 恒空）。
  final List<MediaPerson> people;

  /// 文件路径（Emby `Path`；详情页媒体信息展示）。
  final String? path;

  /// 入库时间（Emby `DateCreated`）。
  final DateTime? dateCreated;

  /// 最近一次入库/更新内容的时间（Emby `DateLastContentAdded`）。
  /// 仅 `getItems`/`getFavoriteItems` 显式请求时可用，用于「最近添加」排序。
  final DateTime? dateLastContentAdded;

  /// 最近一次播放时间（Emby `UserData.LastPlayedDate`）。
  /// 跨服务器「继续观看」聚合按此降序排列。
  final DateTime? lastPlayedDate;

  MediaItem({
    required this.id,
    required this.name,
    this.overview,
    this.posterUrl,
    this.thumbUrl,
    this.backdropUrl,
    this.backdropWideUrl,
    this.backdropTags = const [],
    this.logoUrl,
    this.year,
    this.officialRating,
    this.communityRating,
    this.criticRating,
    this.customRating,
    required this.type,
    this.seriesName,
    this.seriesId,
    this.parentId,
    this.indexNumber,
    this.parentIndexNumber,
    this.genres = const [],
    this.runTimeTicks,
    this.chapters = const [],
    this.mediaStreams = const [],
    this.childCount,
    this.primaryImageAspectRatio,
    this.mediaSources = const [],
    this.premiereDate,
    this.isFavorite = false,
    this.isWatched = false,
    this.playbackPositionMs = 0,
    this.playedPercentage = 0,
    this.externalUrls = const [],
    this.providerIds = const {},
    this.studios = const [],
    this.originalTitle,
    this.productionCountries = const [],
    this.people = const [],
    this.path,
    this.dateCreated,
    this.dateLastContentAdded,
    this.lastPlayedDate,
  });

  /// 703e T4/704：观看百分比——服务端缺 `UserData.PlayedPercentage` 时自算。
  /// 时长三源取值：`RunTimeTicks` → `MediaSources[0].RunTimeTicks`（部分
  /// 续看接口缺根级时长，导致进度条整体不显示的根因）。
  static double _playedPercentageOf(
    Map<String, dynamic> json,
    Map<String, dynamic>? userData,
  ) {
    final p = (userData?['PlayedPercentage'] as num?)?.toDouble();
    if (p != null && p > 0) return p.clamp(0.0, 100.0);
    final posMs =
        ((userData?['PlaybackPositionTicks'] as num?)?.toInt() ?? 0) ~/ 10000;
    final durTicks = _runTimeTicksOf(json);
    if (posMs > 0 && durTicks > 0) {
      return (posMs / (durTicks / 10000) * 100).clamp(0.0, 100.0);
    }
    return 0;
  }

  /// 时长（ticks）：根级 `RunTimeTicks` → `MediaSources[0].RunTimeTicks`。
  static int _runTimeTicksOf(Map<String, dynamic> json) {
    final root = (json['RunTimeTicks'] as num?)?.toInt() ?? 0;
    if (root > 0) return root;
    final sources = json['MediaSources'] as List<dynamic>?;
    if (sources != null && sources.isNotEmpty) {
      return ((sources.first as Map)['RunTimeTicks'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  factory MediaItem.fromJson(Map<String, dynamic> json, {String? serverUrl}) {
    final baseUrl = serverUrl ?? '';

    String? buildUrl(String path) {
      if (baseUrl.isEmpty) return null;
      return '$baseUrl$path';
    }

    final imageTags = json['ImageTags'] as Map<String, dynamic>?;
    final backdropTags = json['BackdropImageTags'] as List<dynamic>?;

    final userData = json['UserData'] as Map<String, dynamic>?;
    return MediaItem(
      id: json['Id'] ?? '',
      name: json['Name'] ?? '',
      overview: json['Overview'],
      posterUrl: imageTags?['Primary'] != null
          ? buildUrl(
              '/Items/${json["Id"]}/Images/Primary?maxHeight=400&tag=${imageTags!['Primary']}')
          : null,
      thumbUrl: imageTags?['Thumb'] != null
          ? buildUrl(
              '/Items/${json["Id"]}/Images/Thumb?tag=${imageTags!['Thumb']}')
          : null,
      backdropUrl: backdropTags != null && backdropTags.isNotEmpty
          ? buildUrl(
              '/Items/${json["Id"]}/Images/Backdrop?maxHeight=400&quality=100&tag=${backdropTags[0]}')
          : null,
      backdropWideUrl: backdropTags != null && backdropTags.isNotEmpty
          ? buildUrl(
              '/Items/${json["Id"]}/Images/Backdrop?maxWidth=1600&quality=100&tag=${backdropTags[0]}')
          : null,
      backdropTags: backdropTags == null
          ? const []
          : [for (final t in backdropTags) t.toString()],
      logoUrl: imageTags?['Logo'] != null
          ? buildUrl(
              '/Items/${json["Id"]}/Images/Logo?tag=${imageTags!['Logo']}')
          : null,
      year: json['ProductionYear']?.toString(),
      officialRating: json['OfficialRating'],
      communityRating: (json['CommunityRating'] as num?)?.toDouble(),
      criticRating: (json['CriticRating'] as num?)?.toDouble(),
      customRating: json['CustomRating'] as String?,
      type: json['Type'] ?? 'Movie',
      seriesName: json['SeriesName'],
      seriesId: json['SeriesId'],
      parentId: json['ParentId'],
      indexNumber: json['IndexNumber'],
      parentIndexNumber: json['ParentIndexNumber'],
      genres: (json['Genres'] as List<dynamic>?)?.cast<String>() ?? [],
      runTimeTicks: json['RunTimeTicks'] as int?,
      chapters: (json['Chapters'] as List<dynamic>?)
              ?.whereType<Map>()
              .map((c) => MediaChapter.fromJson(Map<String, dynamic>.from(c)))
              .toList() ??
          const [],
      mediaStreams: (json['MediaStreams'] as List<dynamic>?)
              ?.map((s) => MediaStream.fromJson(s))
              .toList() ??
          [],
      childCount: json['ChildCount'] as int?,
      primaryImageAspectRatio:
          (json['PrimaryImageAspectRatio'] as num?)?.toDouble(),
      mediaSources: (json['MediaSources'] as List<dynamic>?)
              ?.map((s) => MediaSource.fromJson(s))
              .toList() ??
          [],
      premiereDate: DateTime.tryParse(json['PremiereDate'] as String? ?? ''),
      isFavorite: userData?['IsFavorite'] == true,
      isWatched: userData?['Played'] == true,
      playbackPositionMs:
          ((userData?['PlaybackPositionTicks'] as num?)?.toInt() ?? 0) ~/ 10000,
      playedPercentage: _playedPercentageOf(json, userData),
      externalUrls: (json['ExternalUrls'] as List<dynamic>?)
              ?.map((e) => ExternalUrl(
                    name: (e as Map)['Name'] as String? ?? '',
                    url: e['Url'] as String? ?? '',
                  ))
              .where((e) => e.url.isNotEmpty)
              .toList() ??
          const [],
      providerIds: (json['ProviderIds'] as Map<String, dynamic>?)?.map(
            (k, v) => MapEntry(k, v?.toString() ?? ''),
          ) ??
          const {},
      studios: (json['Studios'] as List<dynamic>?)
              ?.map((e) => (e as Map)['Name'] as String? ?? '')
              .where((n) => n.isNotEmpty)
              .toList() ??
          const [],
      path: json['Path'] as String?,
      dateCreated: DateTime.tryParse(json['DateCreated'] as String? ?? ''),
      dateLastContentAdded:
          DateTime.tryParse(json['DateLastContentAdded'] as String? ?? ''),
      lastPlayedDate:
          DateTime.tryParse(userData?['LastPlayedDate'] as String? ?? ''),
    );
  }

  bool get isMovie => type == 'Movie';
  bool get isSeries => type == 'Series';
  bool get isEpisode => type == 'Episode';
  bool get hasMultipleVersions => mediaSources.length > 1;

  /// 读取 ProviderIds（键名忽略大小写，Emby 实际返回 `Tmdb`/`Imdb`）。
  String? providerId(String name) {
    final target = name.toLowerCase();
    for (final entry in providerIds.entries) {
      if (entry.key.toLowerCase() == target && entry.value.isNotEmpty) {
        return entry.value;
      }
    }
    return null;
  }

  /// TMDB id（无则 null）。
  String? get tmdbId => providerId('tmdb');

  /// 豆瓣 id（无则 null，中文刮削插件常写 `ProviderIds.Douban`）。
  String? get doubanId => providerId('douban');

  /// 豆瓣分（698 字段挖掘）：从 [customRating] 解析（豆瓣刮削插件常写
  /// `豆瓣 8.9` / `8.9` / `8.9/10` 等形态），解析不出返回 null。
  /// 取值钳 0–10，防脏数据。
  double? get doubanRating {
    final raw = customRating?.trim();
    if (raw == null || raw.isEmpty) return null;
    final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(raw);
    final v = double.tryParse(match?.group(1) ?? '');
    if (v == null || v <= 0 || v > 10) return null;
    return v;
  }

  String? get runtimeText {
    if (runTimeTicks == null || runTimeTicks! <= 0) return null;
    final h = runTimeTicks! ~/ 36000000000;
    final m = (runTimeTicks! % 36000000000) ~/ 600000000;
    if (h > 0) return '$h h ${m}m';
    return '$m min';
  }
}

/// 分辨率规格简称（详情页顶部附加信息用）：
/// 宽度 ≥7680→`8K`、≥3840→`4K`、≥2560→`QHD`、≥1920→`FHD`、
/// ≥1280→`HD`，其余 `SD`；宽度缺失时用高度兜底；两者都缺失返回 null。
String? resolutionShortLabelFor(int? width, int? height) {
  final w = width ?? 0;
  if (w >= 7680) return '8K';
  if (w >= 3840) return '4K';
  if (w >= 2560) return 'QHD';
  if (w >= 1920) return 'FHD';
  if (w >= 1280) return 'HD';
  if (w > 0) return 'SD';
  final h = height ?? 0;
  if (h >= 4320) return '8K';
  if (h >= 2160) return '4K';
  if (h >= 1440) return 'QHD';
  if (h >= 1080) return 'FHD';
  if (h >= 720) return 'HD';
  if (h > 0) return 'SD';
  return null;
}

import 'package:flutter/foundation.dart' show listEquals;

/// 原生播放器（Surface 模式）的字幕样式快照。
class NativeSubtitleStyle {
  const NativeSubtitleStyle({
    this.fontSize = 16.0,
    this.opacity = 1.0,
    this.textColor = '#FFFFFF',
    this.backgroundColor = '#80000000',
  });

  final double fontSize;
  final double opacity;
  final String textColor;
  final String backgroundColor;

  factory NativeSubtitleStyle.fromJson(Map<Object?, Object?> json) {
    return NativeSubtitleStyle(
      fontSize: (json['fontSize'] as num?)?.toDouble() ?? 16.0,
      opacity: (json['opacity'] as num?)?.toDouble() ?? 1.0,
      textColor: json['textColor'] as String? ?? '#FFFFFF',
      backgroundColor: json['backgroundColor'] as String? ?? '#80000000',
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'fontSize': fontSize,
        'opacity': opacity,
        'textColor': textColor,
        'backgroundColor': backgroundColor,
      };

  NativeSubtitleStyle copyWith({
    double? fontSize,
    double? opacity,
    String? textColor,
    String? backgroundColor,
  }) =>
      NativeSubtitleStyle(
        fontSize: fontSize ?? this.fontSize,
        opacity: opacity ?? this.opacity,
        textColor: textColor ?? this.textColor,
        backgroundColor: backgroundColor ?? this.backgroundColor,
      );

  @override
  bool operator ==(Object other) =>
      other is NativeSubtitleStyle &&
      other.fontSize == fontSize &&
      other.opacity == opacity &&
      other.textColor == textColor &&
      other.backgroundColor == backgroundColor;

  @override
  int get hashCode =>
      Object.hash(fontSize, opacity, textColor, backgroundColor);
}

/// 音轨/字幕轨快照（来自 mpv `track-list`）。
class NativeTrack {
  const NativeTrack({
    required this.id,
    required this.type,
    this.title,
    this.lang,
    this.label,
    this.selected = false,
  });

  /// mpv 轨道 id（aid/sid）。
  final int id;

  /// audio / sub / video。
  final String type;
  final String? title;
  final String? lang;

  /// Emby 元数据显示名（`MediaStream.displayInfo`，如「简体中文 (SRT)」）。
  /// null/空 = 原生回退 title/lang 命名。面板展示与 Emby 一致（真机回归：
  /// 旧实现只用 mpv title/lang，显示 `chi`/`轨 2` 与 Emby 不一致）。
  final String? label;
  final bool selected;

  factory NativeTrack.fromJson(Map<Object?, Object?> json) => NativeTrack(
        id: (json['id'] as num?)?.toInt() ?? 0,
        type: json['type'] as String? ?? 'audio',
        title: json['title'] as String?,
        lang: json['lang'] as String?,
        label: json['label'] as String?,
        selected: json['selected'] == true,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'type': type,
        'title': title,
        'lang': lang,
        'label': label,
        'selected': selected,
      };

  /// 挂 Emby 显示名（不可变对象，返回新实例）。
  NativeTrack withLabel(String value) => NativeTrack(
        id: id,
        type: type,
        title: title,
        lang: lang,
        label: value,
        selected: selected,
      );

  @override
  bool operator ==(Object other) =>
      other is NativeTrack &&
      other.id == id &&
      other.type == type &&
      other.title == title &&
      other.lang == lang &&
      other.label == label &&
      other.selected == selected;

  @override
  int get hashCode => Object.hash(id, type, title, lang, label, selected);
}

/// 选集快照。
class NativeEpisode {
  const NativeEpisode({
    required this.index,
    required this.title,
    this.poster = '',
    this.number = 0,
  });

  final int index;
  final String title;

  /// 剧集封面图 URL（空串 = 无图，原生侧画占位底色）。
  final String poster;

  /// 集号（>0 时卡片标题格式 `1.集名`，与 Flutter EpisodeSelectPanel 一致）。
  final int number;

  factory NativeEpisode.fromJson(Map<Object?, Object?> json) => NativeEpisode(
        index: (json['index'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? '',
        poster: json['poster'] as String? ?? '',
        number: (json['number'] as num?)?.toInt() ?? 0,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'index': index,
        'title': title,
        'poster': poster,
        'number': number,
      };

  /// 卡片标题：`1.集名`（number>0），否则原名（与 Flutter cardTitle 一致）。
  String get cardTitle => number > 0 ? '$number.$title' : title;

  @override
  bool operator ==(Object other) =>
      other is NativeEpisode &&
      other.index == index &&
      other.title == title &&
      other.poster == poster &&
      other.number == number;

  @override
  int get hashCode => Object.hash(index, title, poster, number);
}

/// 版本（线路）快照。
class NativeVersion {
  const NativeVersion({required this.index, required this.title});

  final int index;
  final String title;

  factory NativeVersion.fromJson(Map<Object?, Object?> json) => NativeVersion(
        index: (json['index'] as num?)?.toInt() ?? 0,
        title: json['title'] as String? ?? '',
      );

  Map<String, Object?> toJson() =>
      <String, Object?>{'index': index, 'title': title};

  @override
  bool operator ==(Object other) =>
      other is NativeVersion && other.index == index && other.title == title;

  @override
  int get hashCode => Object.hash(index, title);
}

/// 播放内核选项（内核面板数据，由 Dart 按平台能力推送）。
class NativeEngineOption {
  const NativeEngineOption({
    required this.id,
    required this.label,
    this.description = '',
  });

  /// PlayerEngine.id：mdk / erika / mpv。
  final String id;
  final String label;
  final String description;

  factory NativeEngineOption.fromJson(Map<Object?, Object?> json) =>
      NativeEngineOption(
        id: json['id'] as String? ?? '',
        label: json['label'] as String? ?? '',
        description: json['description'] as String? ?? '',
      );

  Map<String, Object?> toJson() =>
      <String, Object?>{'id': id, 'label': label, 'description': description};

  @override
  bool operator ==(Object other) =>
      other is NativeEngineOption &&
      other.id == id &&
      other.label == label &&
      other.description == description;

  @override
  int get hashCode => Object.hash(id, label, description);
}

/// 弹幕条目（时间轴分片推送，原生按 positionMs 本地调度）。
class NativeDanmakuItem {
  const NativeDanmakuItem({
    required this.timeMs,
    required this.text,
    this.mode = 'scroll',
    this.color = '#FFFFFF',
  });

  final int timeMs;
  final String text;

  /// scroll / top / bottom。
  final String mode;
  final String color;

  factory NativeDanmakuItem.fromJson(Map<Object?, Object?> json) =>
      NativeDanmakuItem(
        timeMs: (json['timeMs'] as num?)?.toInt() ?? 0,
        text: json['text'] as String? ?? '',
        mode: json['mode'] as String? ?? 'scroll',
        color: json['color'] as String? ?? '#FFFFFF',
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'timeMs': timeMs,
        'text': text,
        'mode': mode,
        'color': color,
      };

  @override
  bool operator ==(Object other) =>
      other is NativeDanmakuItem &&
      other.timeMs == timeMs &&
      other.text == text &&
      other.mode == mode &&
      other.color == color;

  @override
  int get hashCode => Object.hash(timeMs, text, mode, color);
}

/// 694 M3：弹幕搜索结果条目（弹幕弹窗「搜索/换绑」用，四端同构）。
class NativeDanmakuSearchResult {
  const NativeDanmakuSearchResult({
    required this.episodeId,
    this.animeTitle = '',
    this.episodeTitle = '',
  });

  final int episodeId;
  final String animeTitle;
  final String episodeTitle;

  factory NativeDanmakuSearchResult.fromJson(Map<Object?, Object?> json) =>
      NativeDanmakuSearchResult(
        episodeId: (json['episodeId'] as num?)?.toInt() ?? 0,
        animeTitle: json['animeTitle'] as String? ?? '',
        episodeTitle: json['episodeTitle'] as String? ?? '',
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'episodeId': episodeId,
        'animeTitle': animeTitle,
        'episodeTitle': episodeTitle,
      };

  @override
  bool operator ==(Object other) =>
      other is NativeDanmakuSearchResult &&
      other.episodeId == episodeId &&
      other.animeTitle == animeTitle &&
      other.episodeTitle == episodeTitle;

  @override
  int get hashCode => Object.hash(episodeId, animeTitle, episodeTitle);
}

/// 房间成员快照。
class NativeRoomMember {
  const NativeRoomMember({
    required this.name,
    this.isHost = false,
    this.online = true,
  });

  final String name;
  final bool isHost;
  final bool online;

  factory NativeRoomMember.fromJson(Map<Object?, Object?> json) =>
      NativeRoomMember(
        name: json['name'] as String? ?? '',
        isHost: json['isHost'] == true,
        online: json['online'] != false,
      );

  Map<String, Object?> toJson() =>
      <String, Object?>{'name': name, 'isHost': isHost, 'online': online};

  @override
  bool operator ==(Object other) =>
      other is NativeRoomMember &&
      other.name == name &&
      other.isHost == isHost &&
      other.online == online;

  @override
  int get hashCode => Object.hash(name, isHost, online);
}

/// 房间聊天快照。
class NativeRoomChat {
  const NativeRoomChat({required this.name, required this.text, this.timeMs = 0});

  final String name;
  final String text;
  final int timeMs;

  factory NativeRoomChat.fromJson(Map<Object?, Object?> json) => NativeRoomChat(
        name: json['name'] as String? ?? '',
        text: json['text'] as String? ?? '',
        timeMs: (json['timeMs'] as num?)?.toInt() ?? 0,
      );

  Map<String, Object?> toJson() =>
      <String, Object?>{'name': name, 'text': text, 'timeMs': timeMs};

  @override
  bool operator ==(Object other) =>
      other is NativeRoomChat &&
      other.name == name &&
      other.text == text &&
      other.timeMs == timeMs;

  @override
  int get hashCode => Object.hash(name, text, timeMs);
}

/// 推送给原生 UI 的完整播放器状态快照。
///
/// Dart 是唯一权威状态源：原生每次收到快照后覆盖本地状态，并对
/// `positionMs` 做本地插值（播放中按 speed 外推，暂停保持不变）。
class NativePlayerState {
  const NativePlayerState({
    this.engine = 'mpv',
    this.videoOutputRequested = 'surface',
    this.videoOutputActual = 'surface',
    this.nativeSurface = true,
    this.textureId = 0,
    this.hdrOutput = false,
    this.displayHdr = false,
    this.targetTrc = 'auto',
    this.voConfigured,
    this.currentVo,
    this.hwdecCurrent,
    // 697：HDR/DV 调试指标（播放调试面板用）
    this.videoParamsPrimaries = '',
    this.videoParamsGamma = '',
    this.videoParamsSigPeak = 0,
    this.videoParamsBitDepth = 0,
    this.videoParamsPixelFormat = '',
    this.doviProfile = 0,
    this.doviLevel = 0,
    this.dvContent = false,
    this.targetPrim = '',
    this.toneMapping = '',
    this.toneMappingMode = '',
    this.hdrComputePeak = '',
    this.gpuApi = '',
    this.gpuContext = '',
    // 697：mpv 的 `current-gpu-context`（实际生效的后端名）。
    // `gpu-api` / `gpu-context` 读回来是**配置列表**（如 `androidvk,android`），
    // 无法据此判断实际选了哪个；这里单独携带实际值。
    this.gpuContextActual = '',
    this.estimatedVfFps = 0,
    this.frameDropCount = 0,
    this.decoderFrameDropCount = 0,
    this.videoFormat = '',
    this.surfaceAttached = false,
    this.surfaceId,
    this.surfaceError,
    this.surfaceWidth = 0,
    this.surfaceHeight = 0,
    this.positionMs = 0,
    this.durationMs = 0,
    this.bufferedMs = 0,
    this.paused = true,
    this.buffering = false,
    this.showLoading = false,
    this.playerReady = true,
    this.ended = false,
    this.volume = 1.0,
    this.speed = 1.0,
    this.brightness = 0.5,
    this.title,
    this.mediaTitle,
    this.videoParams,
    this.videoWidth = 0,
    this.videoHeight = 0,
    this.audioParams,
    // ── Phase 2.5 控制层布局/样式 ──
    this.logoUrl,
    this.networkSpeedText,
    this.mediaInfoJson,
    this.clockFormat = 'off',
    this.glassUi = true,
    this.engineLabel = 'MPV',
    this.engineOptions = const <NativeEngineOption>[],
    this.videoFit = 'contain',
    // 640：与 AppSettings 默认值保持一致（默认硬解）。
    this.decodeMode = 'hw',
    this.subtitleScale = 1.0,
    this.subtitleMarginY = 22,
    this.subtitleDelayEnabled = false,
    this.subtitleStyleDisabled = false,
    this.segmentEnabled = false,
    this.showDebug = false,
    this.isRoom = false,
    this.canScreenshot = false,
    this.audioStreamCount = 0,
    this.subtitleStreamCount = 0,
    this.tracks = const <NativeTrack>[],
    this.selectedAudioId = 0,
    this.selectedSubtitleId = 0,
    this.subtitleDelayMs = 0,
    this.subtitleStyle = const NativeSubtitleStyle(),
    this.episodes = const <NativeEpisode>[],
    this.currentEpisodeIndex = 0,
    this.versions = const <NativeVersion>[],
    this.currentVersionIndex = 0,
    this.danmakuEnabled = false,
    this.danmakuOpacity = 1.0,
    this.danmakuColorMode = 'color',
    this.danmakuCustomColor = 0xFFFFFFFF,
    this.danmakuOutlineWidth = 1.0,
    this.danmakuOutlineColor = 0xFF000000,
    this.danmakuFontSize = 16.0,
    this.danmakuSpeed = 0.7,
    this.danmakuArea = 'scroll',
    this.danmakuBlockWords = const <String>[],
    this.danmakuItems = const <NativeDanmakuItem>[],
    this.danmakuScrollRows = 30,
    this.danmakuTopRows = 4,
    this.danmakuBottomRows = 4,
    this.danmakuBinding = '',
    this.danmakuSearchResults = const <NativeDanmakuSearchResult>[],
    this.danmakuSearching = false,
    this.danmakuSearchError = '',
    this.danmakuSearchKeyword = '',
    this.anime4kStatus = '关',
    this.anime4kEnabled = false,
    // 700：AI 翻译字幕（字幕面板行）。
    this.aiTranslateEnabled = false,
    this.aiCaptionPaletteId = 'ink',
    this.aiCaptionStatus = '',
    this.sdrToHdrStatus = '关',
    this.dynamicBrightnessStatus = '关',
    this.dvFelStatus = '— 非 P7',
    this.danmakuTotal = 0,
    this.danmakuBlocked = 0,
    this.danmakuSampled = 0,
    this.danmakuOnscreen = 0,
    this.roomCode,
    this.isHost = false,
    this.roomMembers = const <NativeRoomMember>[],
    this.roomChat = const <NativeRoomChat>[],
    this.roomSyncState = 'idle',
    this.onlineUserCount = 0,
    this.audienceName,
    this.resourceGroups = const <NativeResourceGroup>[],
    this.broadcasts = const <String>[],
    this.resourcePanelOpen = true,
    this.segmentIntroEndMs,
    this.segmentOutroStartMs,
    this.skipPrompt = '',
    this.locked = false,
    this.tvMode = false,
    this.canControl = true,
    this.debugLines = const <String>[],
  });

  // ── 输出与 HDR ──
  final String engine;
  final String videoOutputRequested;
  final String videoOutputActual;
  final bool nativeSurface;
  final int textureId;
  final bool hdrOutput;
  final bool displayHdr;
  final String targetTrc;
  final String? voConfigured;
  final String? currentVo;
  final String? hwdecCurrent;

  // ── 697：HDR/DV 调试指标 ──
  //
  // 排查 HDR/DV 问题的关键三元组：
  //   输入（videoParams*）→ 决策（dvContent）→ 输出（targetPrim/Trc/toneMapping）
  final String videoParamsPrimaries;
  final String videoParamsGamma;
  final double videoParamsSigPeak;
  final int videoParamsBitDepth;
  final String videoParamsPixelFormat;
  final int doviProfile;
  final int doviLevel;
  final bool dvContent;
  final String targetPrim;
  final String toneMapping;
  final String toneMappingMode;
  final String hdrComputePeak;
  final String gpuApi;
  final String gpuContext;

  /// 实际生效的 GPU 上下文名（mpv `current-gpu-context`）。
  ///
  /// 空串 = 还没起来（vo 未初始化）。典型值：`androidvk`（安卓 Vulkan）、
  /// `android`（安卓 OpenGL）、`ohosvk`、`d3d11`。
  final String gpuContextActual;
  final double estimatedVfFps;
  final int frameDropCount;
  final int decoderFrameDropCount;
  final String videoFormat;

  // ── Surface 诊断 ──
  final bool surfaceAttached;
  final String? surfaceId;
  final String? surfaceError;
  final int surfaceWidth;
  final int surfaceHeight;

  // ── 播放 ──
  final int positionMs;
  final int durationMs;
  final int bufferedMs;
  final bool paused;
  final bool buffering;

  /// 加载指示器是否显示（586 三端统一，587 起改为**每次推送现算**）。
  ///
  /// 判定规则见 `MpvPlayerAdapter._buildNativePlayerState`（首帧未出 **或**
  /// 缓冲中），原生宿主直接读这一位决定转圈显隐——安卓/鸿蒙不再各自拼
  /// `state.buffering` 条件，避免「同一时刻两端一个转一个不转」。
  ///
  /// ⚠️ 586 的坑：该字段曾随 `NativePlayerUiExtras` 一起下发，而 extras
  /// 只在设置变更/切集等低频时机重建 → 起播前算出的 `true` 被一直送下去，
  /// 鸿蒙/安卓出现「视频都在播了还一直转圈」。不要再从 extras 读取它。
  final bool showLoading;

  /// 是否有可播放内容（607）。
  ///
  /// 【真机回归：删除正在播放的资源后画面停在最后一帧】Flutter 侧删除当前
  /// 集时置 `_isPlayerReady = false` → `_buildVideoArea` 走占位分支
  /// （`▶ + 请从资源面板选择要播放的内容`）。原生侧此前**完全没有**这个
  /// 占位 UI，删除后停在最后一帧（看起来像「没删掉」）。
  ///
  /// `false` 时原生渲染同样的占位提示。
  final bool playerReady;

  final bool ended;
  final double volume;
  final double speed;
  final double brightness;

  // ── 媒体 ──
  final String? title;
  final String? mediaTitle;
  final String? videoParams;

  /// 视频**显示**宽高（px，已含旋转翻转）；0 = 未就绪。
  ///
  /// 625：鸿蒙原生 UI 用它算 XComponent 的 letterbox 尺寸——鸿蒙的
  /// `ohosvk`（Vulkan）不响应运行时 `ohos-surface-size` 重配 swapchain，
  /// 靠改属性无法消除拉伸。改为让**画布本身**就是视频比例，mpv 往里
  /// 合成时无需缩放 → 结构上不可能拉伸。
  final int videoWidth;
  final int videoHeight;
  final String? audioParams;

  // ── Phase 2.5 控制层布局/样式 ──
  /// 左下角 Logo（Emby 剧集 logo；房间模式/无图时 null）。
  final String? logoUrl;

  /// 顶栏网速文本（如 `2.09 MB/s`）；设置关闭或未采样时 null。
  final String? networkSpeedText;

  /// 695：媒体徽章 + 视频详细信息（预格式化 JSON，四壳解析渲染，仅非房间）。
  final String? mediaInfoJson;

  /// TV 时钟格式：off / 12h / 24h。
  final String clockFormat;

  /// 液态玻璃开关（false 时面板/胶囊/滑杆降级纯色）。
  final bool glassUi;

  /// 顶栏内核胶囊短名（MPV/MDK/Erika/libmpv）。
  final String engineLabel;

  /// 内核面板可选引擎。
  final List<NativeEngineOption> engineOptions;

  /// 画面比例：contain / cover / fill / none。
  final String videoFit;

  /// 解码模式：auto / hw / sw。
  final String decodeMode;

  /// 字幕缩放（1.0 = 100%）。
  final double subtitleScale;

  /// 字幕底部边距 px。
  final int subtitleMarginY;

  /// 当前是否有激活字幕轨（延迟滑杆可用）。
  final bool subtitleDelayEnabled;

  /// 位图字幕（PGS 等）不支持样式调节。
  final bool subtitleStyleDisabled;

  /// 片头片尾功能开关（TV 长按进度条入口）。
  final bool segmentEnabled;

  /// 是否显示播放调试面板（设置→实验性→播放调试面板）。
  final bool showDebug;

  /// 房间模式（隐藏选集/线路/画面比例等单人入口）。
  final bool isRoom;

  /// 截图入口可用（Android 因 native crash 风险关闭）。
  final bool canScreenshot;

  /// 服务端音轨/字幕流数量（角标）。
  final int audioStreamCount;
  final int subtitleStreamCount;

  final List<NativeTrack> tracks;
  final int selectedAudioId;
  final int selectedSubtitleId;
  final double subtitleDelayMs;
  final NativeSubtitleStyle subtitleStyle;

  // ── 选集 / 版本 ──
  final List<NativeEpisode> episodes;
  final int currentEpisodeIndex;
  final List<NativeVersion> versions;
  final int currentVersionIndex;

  // ── 弹幕 ──
  final bool danmakuEnabled;
  final double danmakuOpacity;

  /// 弹幕颜色模式：color / white / custom。
  final String danmakuColorMode;

  /// 自定义弹幕颜色（0xAARRGGBB）。
  final int danmakuCustomColor;

  /// 描边宽度（0~4）。
  final double danmakuOutlineWidth;

  /// 描边颜色（0xAARRGGBB）。
  final int danmakuOutlineColor;
  final double danmakuFontSize;
  final double danmakuSpeed;
  final String danmakuArea;
  final List<String> danmakuBlockWords;
  final List<NativeDanmakuItem> danmakuItems;

  /// 弹幕行数设置（滚动 = 上限、按屏高自适应铺满；顶/底 = 行数）。
  /// 原生渲染层据此排布（真机回归：旧实现硬编码行数，设置页改动失效）。
  final int danmakuScrollRows;
  final int danmakuTopRows;
  final int danmakuBottomRows;

  /// 694 M3：弹幕弹窗状态（绑定文案 / 搜索结果 / 搜索中 / 错误提示）。
  final String danmakuBinding;
  final List<NativeDanmakuSearchResult> danmakuSearchResults;
  final bool danmakuSearching;
  final String danmakuSearchError;

  /// 搜索关键词预填（cleanTitle 产物；原生壳输入框用）。
  final String danmakuSearchKeyword;

  /// 694：Anime4K 状态行（调试面板显示，如「✓ C+ / 均衡（4 链）」）
  /// 与开关态（隐藏开关显示用）。
  final String anime4kStatus;
  final bool anime4kEnabled;

  /// 【700】AI 实时翻译总开关（字幕面板行）。
  final bool aiTranslateEnabled;

  /// 【700】字幕配色方案 id（AiCaptionPalette.presets）。
  final String aiCaptionPaletteId;

  /// 【700】AI 字幕状态行（如「字幕轨翻译 · 就绪」/「翻译中…」）。
  final String aiCaptionStatus;

  /// 698/699：SDR→HDR 增强状态行（调试面板两行：直出 / 动态亮度增强）。
  final String sdrToHdrStatus;
  final String dynamicBrightnessStatus;

  /// 699：DV P7 FEL 增强层合成状态行（调试面板）。
  final String dvFelStatus;

  /// 弹幕数量上限（698 起已不使用，恒 null；字段保留兼容旧快照）。

  /// P4 统计：总条数 / 屏蔽数 / 当前在屏数（698 起无采样）。
  final int danmakuTotal;
  final int danmakuBlocked;
  final int danmakuSampled;
  final int danmakuOnscreen;

  // ── 房间 ──
  final String? roomCode;
  final bool isHost;
  final List<NativeRoomMember> roomMembers;
  final List<NativeRoomChat> roomChat;
  final String roomSyncState;

  // ── 房间资源面板（595）──
  //
  // 【真机「资源面板永远空白、开关没反应」根因】这 5 个字段此前只存在于
  // `NativePlayerUiExtras`，**从未进入 NativePlayerState**——构造时没传、
  // toJson 没序列化、fromJson 没解析。原生 `optJSONArray("resourceGroups")`
  // 永远 null、`optBoolean("resourcePanelOpen", true)` 永远默认 true，
  // 所以面板永远空、开关点了也没变化。
  final int onlineUserCount;
  final String? audienceName;
  final List<NativeResourceGroup> resourceGroups;
  final List<String> broadcasts;
  final bool resourcePanelOpen;

  // ── 其他 ──
  final int? segmentIntroEndMs;
  final int? segmentOutroStartMs;

  /// 跳过片头/片尾提示（'' = 隐藏，'intro' / 'outro'）。
  /// 由 `_skipPromptSegment` 驱动，原生底栏据此显示跳过胶囊。
  final String skipPrompt;
  final bool locked;
  final bool tvMode;
  final bool canControl;
  final List<String> debugLines;

  static const empty = NativePlayerState();

  factory NativePlayerState.fromJson(Map<Object?, Object?> json) {
    return NativePlayerState(
      engine: json['engine'] as String? ?? 'mpv',
      videoOutputRequested: json['videoOutputRequested'] as String? ?? 'surface',
      videoOutputActual: json['videoOutputActual'] as String? ?? 'surface',
      nativeSurface: json['nativeSurface'] == true,
      textureId: (json['textureId'] as num?)?.toInt() ?? 0,
      hdrOutput: json['hdrOutput'] == true,
      displayHdr: json['displayHdr'] == true,
      targetTrc: json['targetTrc'] as String? ?? 'auto',
      voConfigured: json['voConfigured'] as String?,
      currentVo: json['currentVo'] as String?,
      hwdecCurrent: json['hwdecCurrent'] as String?,
      // 697：HDR/DV 调试指标
      videoParamsPrimaries: json['videoParamsPrimaries'] as String? ?? '',
      videoParamsGamma: json['videoParamsGamma'] as String? ?? '',
      videoParamsSigPeak:
          (json['videoParamsSigPeak'] as num?)?.toDouble() ?? 0,
      videoParamsBitDepth:
          (json['videoParamsBitDepth'] as num?)?.toInt() ?? 0,
      videoParamsPixelFormat:
          json['videoParamsPixelFormat'] as String? ?? '',
      doviProfile: (json['doviProfile'] as num?)?.toInt() ?? 0,
      doviLevel: (json['doviLevel'] as num?)?.toInt() ?? 0,
      dvContent: json['dvContent'] == true,
      targetPrim: json['targetPrim'] as String? ?? '',
      toneMapping: json['toneMapping'] as String? ?? '',
      toneMappingMode: json['toneMappingMode'] as String? ?? '',
      hdrComputePeak: json['hdrComputePeak'] as String? ?? '',
      gpuApi: json['gpuApi'] as String? ?? '',
      gpuContext: json['gpuContext'] as String? ?? '',
      gpuContextActual: json['gpuContextActual'] as String? ?? '',
      estimatedVfFps: (json['estimatedVfFps'] as num?)?.toDouble() ?? 0,
      frameDropCount: (json['frameDropCount'] as num?)?.toInt() ?? 0,
      decoderFrameDropCount:
          (json['decoderFrameDropCount'] as num?)?.toInt() ?? 0,
      videoFormat: json['videoFormat'] as String? ?? '',
      surfaceAttached: json['surfaceAttached'] == true,
      surfaceId: json['surfaceId'] as String?,
      surfaceError: json['surfaceError'] as String?,
      surfaceWidth: (json['surfaceWidth'] as num?)?.toInt() ?? 0,
      surfaceHeight: (json['surfaceHeight'] as num?)?.toInt() ?? 0,
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      bufferedMs: (json['bufferedMs'] as num?)?.toInt() ?? 0,
      paused: json['paused'] != false,
      buffering: json['buffering'] == true,
      showLoading: json['showLoading'] == true,
      playerReady: json['playerReady'] != false,
      ended: json['ended'] == true,
      volume: (json['volume'] as num?)?.toDouble() ?? 1.0,
      speed: (json['speed'] as num?)?.toDouble() ?? 1.0,
      brightness: (json['brightness'] as num?)?.toDouble() ?? 0.5,
      title: json['title'] as String?,
      mediaTitle: json['mediaTitle'] as String?,
      videoParams: json['videoParams'] as String?,
      videoWidth: (json['videoWidth'] as num?)?.toInt() ?? 0,
      videoHeight: (json['videoHeight'] as num?)?.toInt() ?? 0,
      audioParams: json['audioParams'] as String?,
      logoUrl: json['logoUrl'] as String?,
      networkSpeedText: json['networkSpeedText'] as String?,
      mediaInfoJson: json['mediaInfoJson'] as String?,
      clockFormat: json['clockFormat'] as String? ?? 'off',
      glassUi: json['glassUi'] != false,
      engineLabel: json['engineLabel'] as String? ?? 'MPV',
      engineOptions:
          ((json['engineOptions'] as List<Object?>?) ?? const <Object?>[])
              .whereType<Map<Object?, Object?>>()
              .map(NativeEngineOption.fromJson)
              .toList(growable: false),
      videoFit: json['videoFit'] as String? ?? 'contain',
      decodeMode: json['decodeMode'] as String? ?? 'auto',
      subtitleScale: (json['subtitleScale'] as num?)?.toDouble() ?? 1.0,
      subtitleMarginY: (json['subtitleMarginY'] as num?)?.toInt() ?? 22,
      subtitleDelayEnabled: json['subtitleDelayEnabled'] == true,
      subtitleStyleDisabled: json['subtitleStyleDisabled'] == true,
      segmentEnabled: json['segmentEnabled'] == true,
      showDebug: json['showDebug'] == true,
      isRoom: json['isRoom'] == true,
      canScreenshot: json['canScreenshot'] == true,
      audioStreamCount: (json['audioStreamCount'] as num?)?.toInt() ?? 0,
      subtitleStreamCount: (json['subtitleStreamCount'] as num?)?.toInt() ?? 0,
      tracks: ((json['tracks'] as List<Object?>?) ?? const <Object?>[])
          .whereType<Map<Object?, Object?>>()
          .map(NativeTrack.fromJson)
          .toList(growable: false),
      selectedAudioId: (json['selectedAudioId'] as num?)?.toInt() ?? 0,
      selectedSubtitleId: (json['selectedSubtitleId'] as num?)?.toInt() ?? 0,
      subtitleDelayMs: (json['subtitleDelayMs'] as num?)?.toDouble() ?? 0.0,
      subtitleStyle: json['subtitleStyle'] is Map<Object?, Object?>
          ? NativeSubtitleStyle.fromJson(
              json['subtitleStyle']! as Map<Object?, Object?>)
          : const NativeSubtitleStyle(),
      episodes: ((json['episodes'] as List<Object?>?) ?? const <Object?>[])
          .whereType<Map<Object?, Object?>>()
          .map(NativeEpisode.fromJson)
          .toList(growable: false),
      currentEpisodeIndex:
          (json['currentEpisodeIndex'] as num?)?.toInt() ?? 0,
      versions: ((json['versions'] as List<Object?>?) ?? const <Object?>[])
          .whereType<Map<Object?, Object?>>()
          .map(NativeVersion.fromJson)
          .toList(growable: false),
      currentVersionIndex: (json['currentVersionIndex'] as num?)?.toInt() ?? 0,
      danmakuEnabled: json['danmakuEnabled'] == true,
      danmakuOpacity: (json['danmakuOpacity'] as num?)?.toDouble() ?? 1.0,
      danmakuTotal: (json['danmakuTotal'] as num?)?.toInt() ?? 0,
      danmakuBlocked: (json['danmakuBlocked'] as num?)?.toInt() ?? 0,
      danmakuSampled: (json['danmakuSampled'] as num?)?.toInt() ?? 0,
      danmakuOnscreen: (json['danmakuOnscreen'] as num?)?.toInt() ?? 0,
      danmakuColorMode: json['danmakuColorMode'] as String? ?? 'color',
      danmakuCustomColor:
          (json['danmakuCustomColor'] as num?)?.toInt() ?? 0xFFFFFFFF,
      danmakuOutlineWidth:
          (json['danmakuOutlineWidth'] as num?)?.toDouble() ?? 1.0,
      danmakuOutlineColor:
          (json['danmakuOutlineColor'] as num?)?.toInt() ?? 0xFF000000,
      danmakuFontSize: (json['danmakuFontSize'] as num?)?.toDouble() ?? 16.0,
      danmakuSpeed: (json['danmakuSpeed'] as num?)?.toDouble() ?? 0.7,
      danmakuArea: json['danmakuArea'] as String? ?? 'scroll',
      danmakuBlockWords:
          ((json['danmakuBlockWords'] as List<Object?>?) ?? const <Object?>[])
              .whereType<String>()
              .toList(growable: false),
      danmakuItems: ((json['danmakuItems'] as List<Object?>?) ?? const <Object?>[])
          .whereType<Map<Object?, Object?>>()
          .map(NativeDanmakuItem.fromJson)
          .toList(growable: false),
      danmakuScrollRows: (json['danmakuScrollRows'] as num?)?.toInt() ?? 30,
      danmakuTopRows: (json['danmakuTopRows'] as num?)?.toInt() ?? 4,
      danmakuBottomRows: (json['danmakuBottomRows'] as num?)?.toInt() ?? 4,
      danmakuBinding: json['danmakuBinding'] as String? ?? '',
      danmakuSearchResults:
          ((json['danmakuSearchResults'] as List<Object?>?) ?? const <Object?>[])
              .whereType<Map<Object?, Object?>>()
              .map(NativeDanmakuSearchResult.fromJson)
              .toList(growable: false),
      danmakuSearching: json['danmakuSearching'] == true,
      danmakuSearchError: json['danmakuSearchError'] as String? ?? '',
      danmakuSearchKeyword: json['danmakuSearchKeyword'] as String? ?? '',
      anime4kStatus: json['anime4kStatus'] as String? ?? '关',
      anime4kEnabled: json['anime4kEnabled'] == true,
      aiTranslateEnabled: json['aiTranslateEnabled'] == true,
      aiCaptionPaletteId: json['aiCaptionPaletteId'] as String? ?? 'ink',
      aiCaptionStatus: json['aiCaptionStatus'] as String? ?? '',
      sdrToHdrStatus: json['sdrToHdrStatus'] as String? ?? '关',
      dynamicBrightnessStatus:
          json['dynamicBrightnessStatus'] as String? ?? '关',
      dvFelStatus: json['dvFelStatus'] as String? ?? '— 非 P7',
      roomCode: json['roomCode'] as String?,
      isHost: json['isHost'] == true,
      roomMembers: ((json['roomMembers'] as List<Object?>?) ?? const <Object?>[])
          .whereType<Map<Object?, Object?>>()
          .map(NativeRoomMember.fromJson)
          .toList(growable: false),
      roomChat: ((json['roomChat'] as List<Object?>?) ?? const <Object?>[])
          .whereType<Map<Object?, Object?>>()
          .map(NativeRoomChat.fromJson)
          .toList(growable: false),
      roomSyncState: json['roomSyncState'] as String? ?? 'idle',
      onlineUserCount: (json['onlineUserCount'] as num?)?.toInt() ?? 0,
      audienceName: json['audienceName'] as String?,
      resourceGroups:
          ((json['resourceGroups'] as List<Object?>?) ?? const <Object?>[])
              .whereType<Map<Object?, Object?>>()
              .map(NativeResourceGroup.fromJson)
              .toList(growable: false),
      broadcasts: ((json['broadcasts'] as List<Object?>?) ?? const <Object?>[])
          .whereType<String>()
          .toList(growable: false),
      resourcePanelOpen: json['resourcePanelOpen'] != false,
      segmentIntroEndMs: (json['segmentIntroEndMs'] as num?)?.toInt(),
      segmentOutroStartMs: (json['segmentOutroStartMs'] as num?)?.toInt(),
      skipPrompt: json['skipPrompt'] as String? ?? '',
      locked: json['locked'] == true,
      tvMode: json['tvMode'] == true,
      canControl: json['canControl'] != false,
      debugLines: ((json['debugLines'] as List<Object?>?) ?? const <Object?>[])
          .whereType<String>()
          .toList(growable: false),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'engine': engine,
        'videoOutputRequested': videoOutputRequested,
        'videoOutputActual': videoOutputActual,
        'nativeSurface': nativeSurface,
        'textureId': textureId,
        'hdrOutput': hdrOutput,
        'displayHdr': displayHdr,
        'targetTrc': targetTrc,
        'voConfigured': voConfigured,
        'currentVo': currentVo,
        'hwdecCurrent': hwdecCurrent,
        // 697：HDR/DV 调试指标
        'videoParamsPrimaries': videoParamsPrimaries,
        'videoParamsGamma': videoParamsGamma,
        'videoParamsSigPeak': videoParamsSigPeak,
        'videoParamsBitDepth': videoParamsBitDepth,
        'videoParamsPixelFormat': videoParamsPixelFormat,
        'doviProfile': doviProfile,
        'doviLevel': doviLevel,
        'dvContent': dvContent,
        'targetPrim': targetPrim,
        'toneMapping': toneMapping,
        'toneMappingMode': toneMappingMode,
        'hdrComputePeak': hdrComputePeak,
        'gpuApi': gpuApi,
        'gpuContext': gpuContext,
        'gpuContextActual': gpuContextActual,
        'estimatedVfFps': estimatedVfFps,
        'frameDropCount': frameDropCount,
        'decoderFrameDropCount': decoderFrameDropCount,
        'videoFormat': videoFormat,
        'surfaceAttached': surfaceAttached,
        'surfaceId': surfaceId,
        'surfaceError': surfaceError,
        'surfaceWidth': surfaceWidth,
        'surfaceHeight': surfaceHeight,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'bufferedMs': bufferedMs,
        'paused': paused,
        'buffering': buffering,
        'showLoading': showLoading,
        'playerReady': playerReady,
        'ended': ended,
        'volume': volume,
        'speed': speed,
        'brightness': brightness,
        'title': title,
        'mediaTitle': mediaTitle,
        'videoParams': videoParams,
        'videoWidth': videoWidth,
        'videoHeight': videoHeight,
        'audioParams': audioParams,
        'logoUrl': logoUrl,
        'networkSpeedText': networkSpeedText,
        'mediaInfoJson': mediaInfoJson,
        'clockFormat': clockFormat,
        'glassUi': glassUi,
        'engineLabel': engineLabel,
        'engineOptions':
            engineOptions.map((e) => e.toJson()).toList(growable: false),
        'videoFit': videoFit,
        'decodeMode': decodeMode,
        'subtitleScale': subtitleScale,
        'subtitleMarginY': subtitleMarginY,
        'subtitleDelayEnabled': subtitleDelayEnabled,
        'subtitleStyleDisabled': subtitleStyleDisabled,
        'segmentEnabled': segmentEnabled,
        'showDebug': showDebug,
        'isRoom': isRoom,
        'canScreenshot': canScreenshot,
        'audioStreamCount': audioStreamCount,
        'subtitleStreamCount': subtitleStreamCount,
        'tracks': tracks.map((t) => t.toJson()).toList(growable: false),
        'selectedAudioId': selectedAudioId,
        'selectedSubtitleId': selectedSubtitleId,
        'subtitleDelayMs': subtitleDelayMs,
        'subtitleStyle': subtitleStyle.toJson(),
        'episodes': episodes.map((e) => e.toJson()).toList(growable: false),
        'currentEpisodeIndex': currentEpisodeIndex,
        'versions': versions.map((v) => v.toJson()).toList(growable: false),
        'currentVersionIndex': currentVersionIndex,
        'danmakuEnabled': danmakuEnabled,
        'danmakuOpacity': danmakuOpacity,
        'danmakuTotal': danmakuTotal,
        'danmakuBlocked': danmakuBlocked,
        'danmakuSampled': danmakuSampled,
        'danmakuOnscreen': danmakuOnscreen,
        'danmakuColorMode': danmakuColorMode,
        'danmakuCustomColor': danmakuCustomColor,
        'danmakuOutlineWidth': danmakuOutlineWidth,
        'danmakuOutlineColor': danmakuOutlineColor,
        'danmakuFontSize': danmakuFontSize,
        'danmakuSpeed': danmakuSpeed,
        'danmakuArea': danmakuArea,
        'danmakuBlockWords': danmakuBlockWords,
        'danmakuItems':
            danmakuItems.map((d) => d.toJson()).toList(growable: false),
        'danmakuScrollRows': danmakuScrollRows,
        'danmakuTopRows': danmakuTopRows,
        'danmakuBottomRows': danmakuBottomRows,
        'danmakuBinding': danmakuBinding,
        'danmakuSearchResults':
            danmakuSearchResults.map((e) => e.toJson()).toList(growable: false),
        'danmakuSearching': danmakuSearching,
        'danmakuSearchError': danmakuSearchError,
        'danmakuSearchKeyword': danmakuSearchKeyword,
        'anime4kStatus': anime4kStatus,
        'anime4kEnabled': anime4kEnabled,
        'aiTranslateEnabled': aiTranslateEnabled,
        'aiCaptionPaletteId': aiCaptionPaletteId,
        'aiCaptionStatus': aiCaptionStatus,
        'sdrToHdrStatus': sdrToHdrStatus,
        'dynamicBrightnessStatus': dynamicBrightnessStatus,
        'dvFelStatus': dvFelStatus,
        'roomCode': roomCode,
        'isHost': isHost,
        'roomMembers':
            roomMembers.map((m) => m.toJson()).toList(growable: false),
        'roomChat': roomChat.map((c) => c.toJson()).toList(growable: false),
        'roomSyncState': roomSyncState,
        'onlineUserCount': onlineUserCount,
        'audienceName': audienceName,
        'resourceGroups':
            resourceGroups.map((g) => g.toJson()).toList(growable: false),
        'broadcasts': broadcasts,
        'resourcePanelOpen': resourcePanelOpen,
        'segmentIntroEndMs': segmentIntroEndMs,
        'segmentOutroStartMs': segmentOutroStartMs,
        'skipPrompt': skipPrompt,
        'locked': locked,
        'tvMode': tvMode,
        'canControl': canControl,
        'debugLines': debugLines,
      };

  NativePlayerState copyWith({
    String? engine,
    String? videoOutputRequested,
    String? videoOutputActual,
    bool? nativeSurface,
    int? textureId,
    bool? hdrOutput,
    bool? displayHdr,
    String? targetTrc,
    String? voConfigured,
    String? currentVo,
    String? hwdecCurrent,
    // 697：HDR/DV 调试指标
    String? videoParamsPrimaries,
    String? videoParamsGamma,
    double? videoParamsSigPeak,
    int? videoParamsBitDepth,
    String? videoParamsPixelFormat,
    int? doviProfile,
    int? doviLevel,
    bool? dvContent,
    String? targetPrim,
    String? toneMapping,
    String? toneMappingMode,
    String? hdrComputePeak,
    String? gpuApi,
    String? gpuContext,
    String? gpuContextActual,
    double? estimatedVfFps,
    int? frameDropCount,
    int? decoderFrameDropCount,
    String? videoFormat,
    bool? surfaceAttached,
    String? surfaceId,
    String? surfaceError,
    int? surfaceWidth,
    int? surfaceHeight,
    int? positionMs,
    int? durationMs,
    int? bufferedMs,
    bool? paused,
    bool? buffering,
    bool? showLoading,
    bool? playerReady,
    bool? ended,
    double? volume,
    double? speed,
    double? brightness,
    String? title,
    String? mediaTitle,
    String? videoParams,
    int? videoWidth,
    int? videoHeight,
    String? audioParams,
    String? logoUrl,
    String? networkSpeedText,
    String? mediaInfoJson,
    String? clockFormat,
    bool? glassUi,
    String? engineLabel,
    List<NativeEngineOption>? engineOptions,
    String? videoFit,
    String? decodeMode,
    double? subtitleScale,
    int? subtitleMarginY,
    bool? subtitleDelayEnabled,
    bool? subtitleStyleDisabled,
    bool? segmentEnabled,
    bool? showDebug,
    bool? isRoom,
    bool? canScreenshot,
    int? audioStreamCount,
    int? subtitleStreamCount,
    List<NativeTrack>? tracks,
    int? selectedAudioId,
    int? selectedSubtitleId,
    double? subtitleDelayMs,
    NativeSubtitleStyle? subtitleStyle,
    List<NativeEpisode>? episodes,
    int? currentEpisodeIndex,
    List<NativeVersion>? versions,
    int? currentVersionIndex,
    bool? danmakuEnabled,
    bool? aiTranslateEnabled,
    String? aiCaptionPaletteId,
    String? aiCaptionStatus,
    double? danmakuOpacity,
    int? danmakuTotal,
    int? danmakuBlocked,
    int? danmakuSampled,
    int? danmakuOnscreen,
    String? danmakuColorMode,
    int? danmakuCustomColor,
    double? danmakuOutlineWidth,
    int? danmakuOutlineColor,
    double? danmakuFontSize,
    double? danmakuSpeed,
    String? danmakuArea,
    List<String>? danmakuBlockWords,
    List<NativeDanmakuItem>? danmakuItems,
    int? danmakuScrollRows,
    int? danmakuTopRows,
    int? danmakuBottomRows,
    String? roomCode,
    bool? isHost,
    List<NativeRoomMember>? roomMembers,
    List<NativeRoomChat>? roomChat,
    String? roomSyncState,
    int? onlineUserCount,
    String? audienceName,
    List<NativeResourceGroup>? resourceGroups,
    List<String>? broadcasts,
    bool? resourcePanelOpen,
    int? segmentIntroEndMs,
    int? segmentOutroStartMs,
    String? skipPrompt,
    bool? locked,
    bool? tvMode,
    bool? canControl,
    List<String>? debugLines,
  }) =>
      NativePlayerState(
        engine: engine ?? this.engine,
        videoOutputRequested: videoOutputRequested ?? this.videoOutputRequested,
        videoOutputActual: videoOutputActual ?? this.videoOutputActual,
        nativeSurface: nativeSurface ?? this.nativeSurface,
        textureId: textureId ?? this.textureId,
        hdrOutput: hdrOutput ?? this.hdrOutput,
        displayHdr: displayHdr ?? this.displayHdr,
        targetTrc: targetTrc ?? this.targetTrc,
        voConfigured: voConfigured ?? this.voConfigured,
        currentVo: currentVo ?? this.currentVo,
        hwdecCurrent: hwdecCurrent ?? this.hwdecCurrent,
        videoParamsPrimaries:
            videoParamsPrimaries ?? this.videoParamsPrimaries,
        videoParamsGamma: videoParamsGamma ?? this.videoParamsGamma,
        videoParamsSigPeak: videoParamsSigPeak ?? this.videoParamsSigPeak,
        videoParamsBitDepth: videoParamsBitDepth ?? this.videoParamsBitDepth,
        videoParamsPixelFormat:
            videoParamsPixelFormat ?? this.videoParamsPixelFormat,
        doviProfile: doviProfile ?? this.doviProfile,
        doviLevel: doviLevel ?? this.doviLevel,
        dvContent: dvContent ?? this.dvContent,
        targetPrim: targetPrim ?? this.targetPrim,
        toneMapping: toneMapping ?? this.toneMapping,
        toneMappingMode: toneMappingMode ?? this.toneMappingMode,
        hdrComputePeak: hdrComputePeak ?? this.hdrComputePeak,
        gpuApi: gpuApi ?? this.gpuApi,
        gpuContext: gpuContext ?? this.gpuContext,
        gpuContextActual: gpuContextActual ?? this.gpuContextActual,
        estimatedVfFps: estimatedVfFps ?? this.estimatedVfFps,
        frameDropCount: frameDropCount ?? this.frameDropCount,
        decoderFrameDropCount:
            decoderFrameDropCount ?? this.decoderFrameDropCount,
        videoFormat: videoFormat ?? this.videoFormat,
        surfaceAttached: surfaceAttached ?? this.surfaceAttached,
        surfaceId: surfaceId ?? this.surfaceId,
        surfaceError: surfaceError ?? this.surfaceError,
        surfaceWidth: surfaceWidth ?? this.surfaceWidth,
        surfaceHeight: surfaceHeight ?? this.surfaceHeight,
        positionMs: positionMs ?? this.positionMs,
        durationMs: durationMs ?? this.durationMs,
        bufferedMs: bufferedMs ?? this.bufferedMs,
        paused: paused ?? this.paused,
        buffering: buffering ?? this.buffering,
        showLoading: showLoading ?? this.showLoading,
        playerReady: playerReady ?? this.playerReady,
        ended: ended ?? this.ended,
        volume: volume ?? this.volume,
        speed: speed ?? this.speed,
        brightness: brightness ?? this.brightness,
        title: title ?? this.title,
        mediaTitle: mediaTitle ?? this.mediaTitle,
        videoParams: videoParams ?? this.videoParams,
        videoWidth: videoWidth ?? this.videoWidth,
        videoHeight: videoHeight ?? this.videoHeight,
        audioParams: audioParams ?? this.audioParams,
        logoUrl: logoUrl ?? this.logoUrl,
        networkSpeedText: networkSpeedText ?? this.networkSpeedText,
        mediaInfoJson: mediaInfoJson ?? this.mediaInfoJson,
        clockFormat: clockFormat ?? this.clockFormat,
        glassUi: glassUi ?? this.glassUi,
        engineLabel: engineLabel ?? this.engineLabel,
        engineOptions: engineOptions ?? this.engineOptions,
        videoFit: videoFit ?? this.videoFit,
        decodeMode: decodeMode ?? this.decodeMode,
        subtitleScale: subtitleScale ?? this.subtitleScale,
        subtitleMarginY: subtitleMarginY ?? this.subtitleMarginY,
        subtitleDelayEnabled:
            subtitleDelayEnabled ?? this.subtitleDelayEnabled,
        subtitleStyleDisabled:
            subtitleStyleDisabled ?? this.subtitleStyleDisabled,
        segmentEnabled: segmentEnabled ?? this.segmentEnabled,
        showDebug: showDebug ?? this.showDebug,
        isRoom: isRoom ?? this.isRoom,
        canScreenshot: canScreenshot ?? this.canScreenshot,
        audioStreamCount: audioStreamCount ?? this.audioStreamCount,
        subtitleStreamCount: subtitleStreamCount ?? this.subtitleStreamCount,
        tracks: tracks ?? this.tracks,
        selectedAudioId: selectedAudioId ?? this.selectedAudioId,
        selectedSubtitleId: selectedSubtitleId ?? this.selectedSubtitleId,
        subtitleDelayMs: subtitleDelayMs ?? this.subtitleDelayMs,
        subtitleStyle: subtitleStyle ?? this.subtitleStyle,
        episodes: episodes ?? this.episodes,
        currentEpisodeIndex: currentEpisodeIndex ?? this.currentEpisodeIndex,
        versions: versions ?? this.versions,
        currentVersionIndex: currentVersionIndex ?? this.currentVersionIndex,
        danmakuEnabled: danmakuEnabled ?? this.danmakuEnabled,
        aiTranslateEnabled: aiTranslateEnabled ?? this.aiTranslateEnabled,
        aiCaptionPaletteId: aiCaptionPaletteId ?? this.aiCaptionPaletteId,
        aiCaptionStatus: aiCaptionStatus ?? this.aiCaptionStatus,
        danmakuOpacity: danmakuOpacity ?? this.danmakuOpacity,
        danmakuTotal: danmakuTotal ?? this.danmakuTotal,
        danmakuBlocked: danmakuBlocked ?? this.danmakuBlocked,
        danmakuSampled: danmakuSampled ?? this.danmakuSampled,
        danmakuOnscreen: danmakuOnscreen ?? this.danmakuOnscreen,
        danmakuColorMode: danmakuColorMode ?? this.danmakuColorMode,
        danmakuCustomColor: danmakuCustomColor ?? this.danmakuCustomColor,
        danmakuOutlineWidth:
            danmakuOutlineWidth ?? this.danmakuOutlineWidth,
        danmakuOutlineColor:
            danmakuOutlineColor ?? this.danmakuOutlineColor,
        danmakuFontSize: danmakuFontSize ?? this.danmakuFontSize,
        danmakuSpeed: danmakuSpeed ?? this.danmakuSpeed,
        danmakuArea: danmakuArea ?? this.danmakuArea,
        danmakuBlockWords: danmakuBlockWords ?? this.danmakuBlockWords,
        danmakuItems: danmakuItems ?? this.danmakuItems,
        danmakuScrollRows: danmakuScrollRows ?? this.danmakuScrollRows,
        danmakuTopRows: danmakuTopRows ?? this.danmakuTopRows,
        danmakuBottomRows: danmakuBottomRows ?? this.danmakuBottomRows,
        roomCode: roomCode ?? this.roomCode,
        isHost: isHost ?? this.isHost,
        roomMembers: roomMembers ?? this.roomMembers,
        roomChat: roomChat ?? this.roomChat,
        roomSyncState: roomSyncState ?? this.roomSyncState,
        onlineUserCount: onlineUserCount ?? this.onlineUserCount,
        audienceName: audienceName ?? this.audienceName,
        resourceGroups: resourceGroups ?? this.resourceGroups,
        broadcasts: broadcasts ?? this.broadcasts,
        resourcePanelOpen: resourcePanelOpen ?? this.resourcePanelOpen,
        segmentIntroEndMs: segmentIntroEndMs ?? this.segmentIntroEndMs,
        segmentOutroStartMs: segmentOutroStartMs ?? this.segmentOutroStartMs,
        skipPrompt: skipPrompt ?? this.skipPrompt,
        locked: locked ?? this.locked,
        tvMode: tvMode ?? this.tvMode,
        canControl: canControl ?? this.canControl,
        debugLines: debugLines ?? this.debugLines,
      );

  /// 原生侧本地插值：播放中按 `(now - snapshotAt) * speed` 外推进度。
  ///
  /// [nowMs] 为当前时钟毫秒；[snapshotAtMs] 为快照生成时刻。
  /// 暂停/缓冲/结束时保持 positionMs 不变；外推不超过 durationMs。
  int interpolatedPositionMs(int nowMs, int snapshotAtMs) {
    if (paused || buffering || ended || speed <= 0) return positionMs;
    final delta = ((nowMs - snapshotAtMs) * speed).round();
    final projected = positionMs + delta;
    if (durationMs > 0 && projected > durationMs) return durationMs;
    return projected < 0 ? 0 : projected;
  }

  @override
  bool operator ==(Object other) =>
      other is NativePlayerState &&
      other.engine == engine &&
      other.videoOutputRequested == videoOutputRequested &&
      other.videoOutputActual == videoOutputActual &&
      other.nativeSurface == nativeSurface &&
      other.textureId == textureId &&
      other.hdrOutput == hdrOutput &&
      other.displayHdr == displayHdr &&
      other.targetTrc == targetTrc &&
      other.voConfigured == voConfigured &&
      other.currentVo == currentVo &&
      other.hwdecCurrent == hwdecCurrent &&
      other.surfaceAttached == surfaceAttached &&
      other.surfaceId == surfaceId &&
      other.surfaceError == surfaceError &&
      other.surfaceWidth == surfaceWidth &&
      other.surfaceHeight == surfaceHeight &&
      other.positionMs == positionMs &&
      other.durationMs == durationMs &&
      other.bufferedMs == bufferedMs &&
      other.paused == paused &&
      other.buffering == buffering &&
      other.showLoading == showLoading &&
      other.playerReady == playerReady &&
      other.ended == ended &&
      other.volume == volume &&
      other.speed == speed &&
      other.title == title &&
      other.mediaTitle == mediaTitle &&
      other.videoParams == videoParams &&
      other.videoWidth == videoWidth &&
      other.videoHeight == videoHeight &&
      other.audioParams == audioParams &&
      other.logoUrl == logoUrl &&
      other.networkSpeedText == networkSpeedText &&
      other.mediaInfoJson == mediaInfoJson &&
      other.clockFormat == clockFormat &&
      other.glassUi == glassUi &&
      other.engineLabel == engineLabel &&
      listEquals(other.engineOptions, engineOptions) &&
      other.videoFit == videoFit &&
      other.decodeMode == decodeMode &&
      other.subtitleScale == subtitleScale &&
      other.subtitleMarginY == subtitleMarginY &&
      other.subtitleDelayEnabled == subtitleDelayEnabled &&
      other.subtitleStyleDisabled == subtitleStyleDisabled &&
      other.segmentEnabled == segmentEnabled &&
      other.showDebug == showDebug &&
      other.isRoom == isRoom &&
      other.canScreenshot == canScreenshot &&
      other.audioStreamCount == audioStreamCount &&
      other.subtitleStreamCount == subtitleStreamCount &&
      listEquals(other.tracks, tracks) &&
      other.selectedAudioId == selectedAudioId &&
      other.selectedSubtitleId == selectedSubtitleId &&
      other.subtitleDelayMs == subtitleDelayMs &&
      other.subtitleStyle == subtitleStyle &&
      listEquals(other.episodes, episodes) &&
      other.currentEpisodeIndex == currentEpisodeIndex &&
      listEquals(other.versions, versions) &&
      other.currentVersionIndex == currentVersionIndex &&
      other.danmakuEnabled == danmakuEnabled &&
      other.danmakuOpacity == danmakuOpacity &&
      other.danmakuTotal == danmakuTotal &&
      other.danmakuBlocked == danmakuBlocked &&
      other.danmakuSampled == danmakuSampled &&
      other.danmakuOnscreen == danmakuOnscreen &&
      other.danmakuColorMode == danmakuColorMode &&
      other.danmakuCustomColor == danmakuCustomColor &&
      other.danmakuOutlineWidth == danmakuOutlineWidth &&
      other.danmakuOutlineColor == danmakuOutlineColor &&
      other.danmakuFontSize == danmakuFontSize &&
      other.danmakuSpeed == danmakuSpeed &&
      other.danmakuArea == danmakuArea &&
      listEquals(other.danmakuBlockWords, danmakuBlockWords) &&
      listEquals(other.danmakuItems, danmakuItems) &&
      other.danmakuScrollRows == danmakuScrollRows &&
      other.danmakuTopRows == danmakuTopRows &&
      other.danmakuBottomRows == danmakuBottomRows &&
      other.roomCode == roomCode &&
      other.isHost == isHost &&
      listEquals(other.roomMembers, roomMembers) &&
      listEquals(other.roomChat, roomChat) &&
      other.roomSyncState == roomSyncState &&
      other.onlineUserCount == onlineUserCount &&
      other.audienceName == audienceName &&
      listEquals(other.resourceGroups, resourceGroups) &&
      listEquals(other.broadcasts, broadcasts) &&
      other.resourcePanelOpen == resourcePanelOpen &&
      other.segmentIntroEndMs == segmentIntroEndMs &&
      other.segmentOutroStartMs == segmentOutroStartMs &&
      other.skipPrompt == skipPrompt &&
      other.locked == locked &&
      other.tvMode == tvMode &&
      other.canControl == canControl &&
      listEquals(other.debugLines, debugLines);

  @override
  int get hashCode => Object.hashAll(<Object?>[
        engine,
        videoOutputRequested,
        videoOutputActual,
        nativeSurface,
        textureId,
        hdrOutput,
        displayHdr,
        targetTrc,
        voConfigured,
        currentVo,
        hwdecCurrent,
        surfaceAttached,
        surfaceId,
        surfaceError,
        surfaceWidth,
        surfaceHeight,
        positionMs,
        durationMs,
        bufferedMs,
        paused,
        buffering,
        showLoading,
        playerReady,
        ended,
        volume,
        speed,
        title,
        mediaTitle,
        videoParams,
        videoWidth,
        videoHeight,
        audioParams,
        logoUrl,
        networkSpeedText,
        mediaInfoJson,
        clockFormat,
        glassUi,
        engineLabel,
        ...engineOptions,
        videoFit,
        decodeMode,
        subtitleScale,
        subtitleMarginY,
        subtitleDelayEnabled,
        subtitleStyleDisabled,
        segmentEnabled,
        showDebug,
        isRoom,
        canScreenshot,
        audioStreamCount,
        subtitleStreamCount,
        ...tracks,
        selectedAudioId,
        selectedSubtitleId,
        subtitleDelayMs,
        subtitleStyle,
        ...episodes,
        currentEpisodeIndex,
        ...versions,
        currentVersionIndex,
        danmakuEnabled,
        danmakuOpacity,
        danmakuTotal,
        danmakuBlocked,
        danmakuSampled,
        danmakuOnscreen,
        danmakuColorMode,
        danmakuCustomColor,
        danmakuOutlineWidth,
        danmakuOutlineColor,
        danmakuFontSize,
        danmakuSpeed,
        danmakuArea,
        ...danmakuBlockWords,
        ...danmakuItems,
        danmakuScrollRows,
        danmakuTopRows,
        danmakuBottomRows,
        roomCode,
        isHost,
        ...roomMembers,
        ...roomChat,
        roomSyncState,
        onlineUserCount,
        audienceName,
        Object.hashAll(resourceGroups),
        Object.hashAll(broadcasts),
        resourcePanelOpen,
        segmentIntroEndMs,
        segmentOutroStartMs,
        skipPrompt,
        locked,
        tvMode,
        canControl,
        ...debugLines,
      ]);
}

/// 原生控制层 UI 附加快照（Dart → adapter → 原生）。
///
/// 与播放状态分开维护：设置/布局类字段变化频率低，PlayerScreen 在
/// 设置变更、锁定、网速采样、切集等时机整体重建一次即可。
/// 房间资源面板：一条可播放资源（590）。
///
/// 对应 Flutter `_ResourceItem`：电影 season/number 均为 0 且 seriesName 为空。
class NativeResourceItem {
  const NativeResourceItem({
    required this.index,
    required this.name,
    this.season = 0,
    this.number = 0,
    this.poster = '',
    this.isPlaying = false,
  });

  /// 在 `episodes` 扁平列表里的下标（点它切集）。
  final int index;
  final String name;
  final int season;
  final int number;
  final String poster;

  /// 当前正在播放的集（原生侧高亮 accent 左缘 + 20% 底）。
  final bool isPlaying;

  bool get isMovie => season == 0 && number == 0;

  /// 集码（`S01E03`；电影返回空串）。
  String get episodeCode {
    if (isMovie) return '';
    final s = season > 0 ? season.toString().padLeft(2, '0') : '01';
    final e = number > 0 ? number.toString().padLeft(2, '0') : '01';
    return 'S${s}E$e';
  }

  factory NativeResourceItem.fromJson(Map<Object?, Object?> json) =>
      NativeResourceItem(
        index: (json['index'] as num?)?.toInt() ?? 0,
        name: json['name'] as String? ?? '',
        season: (json['season'] as num?)?.toInt() ?? 0,
        number: (json['number'] as num?)?.toInt() ?? 0,
        poster: json['poster'] as String? ?? '',
        isPlaying: json['isPlaying'] == true,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'index': index,
        'name': name,
        'season': season,
        'number': number,
        'poster': poster,
        'isPlaying': isPlaying,
      };
}

/// 房间资源面板：一个季分组（剧集类资源）。
class NativeSeasonGroup {
  const NativeSeasonGroup({
    required this.seasonNumber,
    this.collapsed = true,
    this.episodes = const <NativeResourceItem>[],
  });

  final int seasonNumber;
  final bool collapsed;
  final List<NativeResourceItem> episodes;

  factory NativeSeasonGroup.fromJson(Map<Object?, Object?> json) =>
      NativeSeasonGroup(
        seasonNumber: (json['seasonNumber'] as num?)?.toInt() ?? 0,
        collapsed: json['collapsed'] != false,
        episodes: ((json['episodes'] as List<Object?>?) ?? const <Object?>[])
            .whereType<Map<Object?, Object?>>()
            .map(NativeSeasonGroup._item)
            .toList(growable: false),
      );

  static NativeResourceItem _item(Map<Object?, Object?> json) =>
      NativeResourceItem.fromJson(json);

  Map<String, Object?> toJson() => <String, Object?>{
        'seasonNumber': seasonNumber,
        'collapsed': collapsed,
        'episodes': episodes.map((e) => e.toJson()).toList(growable: false),
      };
}

/// 房间资源面板：一个资源分组（电影单条 / 剧集多季）。
class NativeResourceGroup {
  const NativeResourceGroup({
    required this.name,
    required this.isMovie,
    this.collapsed = true,
    this.seasons = const <NativeSeasonGroup>[],
  });

  final String name;
  final bool isMovie;
  final bool collapsed;
  final List<NativeSeasonGroup> seasons;

  int get totalCount =>
      seasons.fold(0, (sum, s) => sum + s.episodes.length);

  /// 分组标题右侧计数（电影 `(N)`、剧集 `(N集)`）。
  String get countLabel => isMovie ? '($totalCount)' : '($totalCount集)';

  factory NativeResourceGroup.fromJson(Map<Object?, Object?> json) =>
      NativeResourceGroup(
        name: json['name'] as String? ?? '',
        isMovie: json['isMovie'] == true,
        collapsed: json['collapsed'] != false,
        seasons: ((json['seasons'] as List<Object?>?) ?? const <Object?>[])
            .whereType<Map<Object?, Object?>>()
            .map(NativeResourceGroup._season)
            .toList(growable: false),
      );

  static NativeSeasonGroup _season(Map<Object?, Object?> json) =>
      NativeSeasonGroup.fromJson(json);

  Map<String, Object?> toJson() => <String, Object?>{
        'name': name,
        'isMovie': isMovie,
        'collapsed': collapsed,
        'seasons': seasons.map((s) => s.toJson()).toList(growable: false),
      };
}

class NativePlayerUiExtras {
  const NativePlayerUiExtras({
    this.title,
    this.logoUrl,
    this.networkSpeedText,
    this.mediaInfoJson,
    this.clockFormat = 'off',
    this.glassUi = true,
    this.engineLabel = 'MPV',
    this.engineOptions = const <NativeEngineOption>[],
    this.videoFit = 'contain',
    // 640：与 AppSettings 默认值保持一致（默认硬解）。
    this.decodeMode = 'hw',
    this.subtitleScale = 1.0,
    this.subtitleMarginY = 22,
    this.subtitleDelayEnabled = false,
    this.subtitleStyleDisabled = false,
    this.danmakuEnabled = false,
    this.danmakuSpeed = 0.7,
    this.danmakuFontSize = 0.5,
    this.danmakuOpacity = 0.6,
    this.danmakuColorMode = 'color',
    this.danmakuCustomColor = 0xFFFFFFFF,
    this.danmakuOutlineWidth = 1.0,
    this.danmakuOutlineColor = 0xFF000000,
    this.danmakuScrollRows = 30,
    this.danmakuTopRows = 4,
    this.danmakuBottomRows = 4,
    this.danmakuBinding = '',
    this.danmakuSearchResults = const <NativeDanmakuSearchResult>[],
    this.danmakuSearching = false,
    this.danmakuSearchError = '',
    this.danmakuSearchKeyword = '',
    this.anime4kStatus = '关',
    this.anime4kEnabled = false,
    // 700：AI 翻译字幕（字幕面板行）。
    this.aiTranslateEnabled = false,
    this.aiCaptionPaletteId = 'ink',
    this.aiCaptionStatus = '',
    this.sdrToHdrStatus = '关',
    this.dynamicBrightnessStatus = '关',
    this.dvFelStatus = '— 非 P7',
    this.danmakuBlockTop = false,
    this.danmakuBlockBottom = false,
    this.danmakuBlockWords = const <String>[],
    this.roomCode,
    this.isHost = false,
    this.onlineUserCount = 0,
    this.audienceName,
    this.resourceGroups = const <NativeResourceGroup>[],
    this.broadcasts = const <String>[],
    this.resourcePanelOpen = true,
    this.segmentEnabled = false,
    this.segmentIntroEndMs,
    this.segmentOutroStartMs,
    this.skipPrompt = '',
    this.showDebug = false,
    this.isRoom = false,
    this.canScreenshot = false,
    this.locked = false,
    this.canControl = true,
    this.tvMode = false,
    this.audioStreamCount = 0,
    this.subtitleStreamCount = 0,
  });

  final String? title;
  final String? logoUrl;
  final String? networkSpeedText;

  /// 695：媒体徽章 + 视频详细信息（预格式化 JSON，四壳解析渲染，仅非房间）。
  final String? mediaInfoJson;
  final String clockFormat;
  final bool glassUi;
  final String engineLabel;
  final List<NativeEngineOption> engineOptions;
  final String videoFit;
  final String decodeMode;
  final double subtitleScale;
  final int subtitleMarginY;
  final bool subtitleDelayEnabled;
  final bool subtitleStyleDisabled;
  final bool danmakuEnabled;
  final double danmakuSpeed;
  final double danmakuFontSize;
  final double danmakuOpacity;

  /// 弹幕样式（P3）：颜色模式 / 自定义色 / 描边。
  final String danmakuColorMode;
  final int danmakuCustomColor;
  final double danmakuOutlineWidth;
  final int danmakuOutlineColor;

  /// 弹幕行数（弹幕设置页）：滚动 = 上限按屏高自适应。
  final int danmakuScrollRows;
  final int danmakuTopRows;
  final int danmakuBottomRows;

  /// 694 M3：弹幕弹窗状态（Dart 侧写入，原生壳只读渲染）。
  final String danmakuBinding;
  final List<NativeDanmakuSearchResult> danmakuSearchResults;
  final bool danmakuSearching;
  final String danmakuSearchError;
  final String danmakuSearchKeyword;

  /// 694：Anime4K 状态行与开关态（调试面板用）。
  final String anime4kStatus;
  final bool anime4kEnabled;

  /// 【700】AI 实时翻译总开关（字幕面板行）。
  final bool aiTranslateEnabled;

  /// 【700】字幕配色方案 id（AiCaptionPalette.presets）。
  final String aiCaptionPaletteId;

  /// 【700】AI 字幕状态行（如「字幕轨翻译 · 就绪」/「翻译中…」）。
  final String aiCaptionStatus;

  /// 698/699：SDR→HDR 增强状态行（调试面板两行：直出 / 动态亮度增强）。
  final String sdrToHdrStatus;
  final String dynamicBrightnessStatus;

  /// 699：DV P7 FEL 增强层合成状态行（调试面板）。
  final String dvFelStatus;

  /// 弹幕屏蔽（588 补齐）：原生 UI 下 Flutter 弹幕层退场，屏蔽链必须由
  /// Dart 侧在切窗时先过滤（与 `DanmakuTimeline._filter` 同序）。
  final bool danmakuBlockTop;
  final bool danmakuBlockBottom;
  final List<String> danmakuBlockWords;

  // ── 房间资源面板（590）──
  //
  // 原生 UI 是全屏 Dialog，会盖住 Flutter 的资源面板，且原生侧此前只把
  // `ToggleResourcePanel` 打日志（真机「房间模式一播放就全屏、资源面板展
  // 不开」）。数据经本快照下发，原生自己画面板。
  final String? roomCode;
  final bool isHost;
  final int onlineUserCount;
  final String? audienceName;
  final List<NativeResourceGroup> resourceGroups;

  /// 播报板消息（`[09:07] 房主 加入了房间` 这类已格式化文本）。
  final List<String> broadcasts;

  /// 资源面板是否展开（原生 Dialog 内右侧 320dp）。
  final bool resourcePanelOpen;

  final bool segmentEnabled;
  final int? segmentIntroEndMs;
  final int? segmentOutroStartMs;
  final String skipPrompt;
  final bool showDebug;

  final bool isRoom;
  final bool canScreenshot;
  final bool locked;
  final bool canControl;
  final bool tvMode;
  final int audioStreamCount;
  final int subtitleStreamCount;
}

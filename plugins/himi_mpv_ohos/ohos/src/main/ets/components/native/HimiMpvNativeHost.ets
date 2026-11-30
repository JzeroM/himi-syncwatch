/**
 * 原生播放器宿主（全屏子窗口模式）。
 *
 * 单例桥：持有权威状态快照、surface 绑定转发、命令回传与视图刷新回调。
 *
 * 状态所有权（计划书 §3.2）：Dart 是唯一权威状态源。本宿主每次收到
 * `pushNativeState` 的 JSON 快照后整体覆盖本地状态，并记录快照落地时刻，
 * 视图按 `position + (now - snapshotAt) * speed` 做本地插值（暂停保持不变）。
 * 原生命令先由视图乐观更新显示，再经 [NativeHostBridge.forwardCommand]
 * 回传 Dart；Dart 应用后推回权威快照。
 */

import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';

const TAG = 'HimiMpvNativeHost';
const DOMAIN = 0x0001;

/** 视图刷新回调（宿主状态变化时通知 ArkUI 视图重绘）。 */
export interface NativePlayerViewListener {
  onNativeStateChanged(): void;
}

/**
 * Phase 2 二级面板类型（计划书 §5.2 面板清单）。
 * 每个面板一个模态，打开时遮住视频、点外/返回关闭。
 */
/** 695：视频详细信息数据类（Dart 预格式化 JSON 的结构化镜像）。 */
export class MediaInfoRowG {
  label: string = '';
  value: string = '';
}

export class MediaInfoGroupG {
  title: string = '';
  rows: MediaInfoRowG[] = [];
}

export class MediaInfoPayloadG {
  badges: string[] = [];
  groups: MediaInfoGroupG[] = [];
}

export class NativePlayerPanelType {
  static readonly speed: string = 'speed';
  static readonly audio: string = 'audio';
  static readonly subtitle: string = 'subtitle';
  static readonly episode: string = 'episode';
  static readonly version: string = 'version';
  static readonly settings: string = 'settings';
  static readonly lock: string = 'lock';
  /** 播放内核选择（顶栏胶囊）。 */
  static readonly kernel: string = 'kernel';
  /** 显示调节（字幕/弹幕滑杆）。 */
  static readonly display: string = 'display';
  /** 解码模式（手机顶栏胶囊）。 */
  static readonly decode: string = 'decode';
  /** 694 M3：弹幕弹窗（开关/绑定/搜索）。 */
  static readonly danmaku: string = 'danmaku';
  /** 695：视频详细信息（分组玻璃卡片 + 每条一行）。 */
  static readonly mediaInfo: string = 'mediaInfo';
  /** 片头片尾标记（居中玻璃卡）。 */
  static readonly segment: string = 'segment';
}

/** 宿主 → 插件的转发桥（surface 生命周期与命令回传）。 */
export interface NativeHostBridge {
  forwardSurfaceCreated(surfaceId: string): void;
  forwardSurfaceChanged(surfaceId: string, width: number, height: number): void;
  forwardSurfaceDestroyed(surfaceId: string): void;
  forwardCommand(command: Map<string, Object>): void;
}

function jsonStr(v: ESObject, def: string): string {
  return typeof v === 'string' ? v as string : def;
}

function jsonNum(v: ESObject, def: number): number {
  return typeof v === 'number' ? v as number : def;
}

function jsonBool(v: ESObject, def: boolean): boolean {
  return typeof v === 'boolean' ? v as boolean : def;
}

function jsonStrList(v: ESObject): string[] {
  const out: string[] = [];
  if (Array.isArray(v)) {
    const arr = v as string[];
    for (let i = 0; i < arr.length; i++) {
      out.push(arr[i]);
    }
  }
  return out;
}

/** 面板轨道项（与 Dart `NativeTrack.toJson` 字段一致）。 */
export class NativeTrackUi {
  id: number = 0;
  type: string = 'audio'; // audio / sub / video
  title: string = '';
  lang: string = '';
  /** Emby 显示名（displayInfo）；空 = 回退 title/lang。 */
  label: string = '';
  selected: boolean = false;
}

/** 面板选集项（与 Dart `NativeEpisode.toJson` 一致）。 */
export class NativeEpisodeUi {
  index: number = 0;
  title: string = '';
  /** 剧集封面图 URL（选集卡片 16:9 缩略图；空 = 占位底色）。 */
  poster: string = '';
  /** 集号（>0 时卡片标题 `1.集名`，与 Flutter cardTitle 一致）。 */
  number: number = 0;

  /** 卡片标题：`1.集名`（number>0），否则原名。 */
  cardTitle(): string {
    return this.number > 0 ? `${this.number}.${this.title}` : this.title;
  }
}

/** 原生弹幕项（与 Dart `NativeDanmakuItem.toJson` 字段一致）。 */
export class NativeDanmakuUi {
  timeMs: number = 0;
  text: string = '';
  /** scroll / top / bottom。 */
  mode: string = 'scroll';
  color: string = '#FFFFFF';
}

/** 694 M3：弹幕搜索结果条目（与 Dart NativeDanmakuSearchResult 同构）。 */
export class NativeDanmakuSearchHitUi {
  episodeId: number = 0;
  animeTitle: string = '';
  episodeTitle: string = '';
}

/** 房间资源项（590，与 Dart `NativeResourceItem.toJson` 一致）。 */
export class NativeResourceItemUi {
  index: number = 0;
  name: string = '';
  season: number = 0;
  number: number = 0;
  poster: string = '';
  isPlaying: boolean = false;

  isMovie(): boolean {
    return this.season === 0 && this.number === 0;
  }

  /** 集码 `S01E03`；电影返回空串。 */
  episodeCode(): string {
    if (this.isMovie()) {
      return '';
    }
    const s = this.season > 0 ? `${this.season}`.padStart(2, '0') : '01';
    const e = this.number > 0 ? `${this.number}`.padStart(2, '0') : '01';
    return `S${s}E${e}`;
  }
}

/** 房间资源季分组（590）。 */
export class NativeSeasonGroupUi {
  seasonNumber: number = 0;
  collapsed: boolean = true;
  episodes: NativeResourceItemUi[] = [];
}

/** 房间资源分组（590）。 */
export class NativeResourceGroupUi {
  name: string = '';
  isMovie: boolean = false;
  collapsed: boolean = true;
  seasons: NativeSeasonGroupUi[] = [];

  totalCount(): number {
    let n = 0;
    for (const s of this.seasons) {
      n += s.episodes.length;
    }
    return n;
  }

  countLabel(): string {
    return this.isMovie ? `(${this.totalCount()})` : `(${this.totalCount()}集)`;
  }
}

/** 面板版本项（与 Dart `NativeVersion.toJson` 一致）。 */
export class NativeVersionUi {
  index: number = 0;
  title: string = '';
}

/** 内核面板选项（与 Dart `NativeEngineOption.toJson` 一致）。 */
export class NativeEngineOptionUi {
  id: string = '';
  label: string = '';
  description: string = '';
}

function parseEngineOptions(v: ESObject): NativeEngineOptionUi[] {
  const out: NativeEngineOptionUi[] = [];
  if (Array.isArray(v)) {
    const arr = v as Object[];
    for (let i = 0; i < arr.length; i++) {
      const item = new NativeEngineOptionUi();
      const src = arr[i] as Record<string, Object>;
      item.id = jsonStr(src['id'], '');
      item.label = jsonStr(src['label'], '');
      item.description = jsonStr(src['description'], '');
      out.push(item);
    }
  }
  return out;
}

function jsonNullableInt(v: ESObject): number | null {
  if (v === undefined || v === null) {
    return null;
  }
  if (typeof v === 'number') {
    return v as number;
  }
  return null;
}

function parseTracks(v: ESObject): NativeTrackUi[] {
  const out: NativeTrackUi[] = [];
  if (Array.isArray(v)) {
    const arr = v as Object[];
    for (let i = 0; i < arr.length; i++) {
      const item = new NativeTrackUi();
      const src = arr[i] as Record<string, Object>;
      item.id = jsonNum(src['id'], 0);
      item.type = jsonStr(src['type'], 'audio');
      item.title = jsonStr(src['title'], '');
      item.lang = jsonStr(src['lang'], '');
      item.label = jsonStr(src['label'], '');
      item.selected = jsonBool(src['selected'], false);
      out.push(item);
    }
  }
  return out;
}

function parseEpisodes(v: ESObject): NativeEpisodeUi[] {
  const out: NativeEpisodeUi[] = [];
  if (Array.isArray(v)) {
    const arr = v as Object[];
    for (let i = 0; i < arr.length; i++) {
      const item = new NativeEpisodeUi();
      const src = arr[i] as Record<string, Object>;
      item.index = jsonNum(src['index'], 0);
      item.title = jsonStr(src['title'], '');
      item.poster = jsonStr(src['poster'], '');
      item.number = jsonNum(src['number'], 0);
      out.push(item);
    }
  }
  return out;
}

/** 解析资源项列表（590）。 */
function parseResourceItems(v: ESObject): NativeResourceItemUi[] {
  const out: NativeResourceItemUi[] = [];
  if (Array.isArray(v)) {
    const arr = v as Object[];
    for (let i = 0; i < arr.length; i++) {
      const item = new NativeResourceItemUi();
      const src = arr[i] as Record<string, Object>;
      item.index = jsonNum(src['index'], 0);
      item.name = jsonStr(src['name'], '');
      item.season = jsonNum(src['season'], 0);
      item.number = jsonNum(src['number'], 0);
      item.poster = jsonStr(src['poster'], '');
      item.isPlaying = jsonBool(src['isPlaying'], false);
      out.push(item);
    }
  }
  return out;
}

/** 解析季分组列表（590）。 */
function parseSeasonGroups(v: ESObject): NativeSeasonGroupUi[] {
  const out: NativeSeasonGroupUi[] = [];
  if (Array.isArray(v)) {
    const arr = v as Object[];
    for (let i = 0; i < arr.length; i++) {
      const item = new NativeSeasonGroupUi();
      const src = arr[i] as Record<string, Object>;
      item.seasonNumber = jsonNum(src['seasonNumber'], 0);
      item.collapsed = jsonBool(src['collapsed'], true);
      item.episodes = parseResourceItems(src['episodes']);
      out.push(item);
    }
  }
  return out;
}

/** 解析资源分组列表（590）。 */
function parseResourceGroups(v: ESObject): NativeResourceGroupUi[] {
  const out: NativeResourceGroupUi[] = [];
  if (Array.isArray(v)) {
    const arr = v as Object[];
    for (let i = 0; i < arr.length; i++) {
      const item = new NativeResourceGroupUi();
      const src = arr[i] as Record<string, Object>;
      item.name = jsonStr(src['name'], '');
      item.isMovie = jsonBool(src['isMovie'], false);
      item.collapsed = jsonBool(src['collapsed'], true);
      item.seasons = parseSeasonGroups(src['seasons']);
      out.push(item);
    }
  }
  return out;
}

function parseDanmakuSearchResults(v: ESObject): NativeDanmakuSearchHitUi[] {
  const out: NativeDanmakuSearchHitUi[] = [];
  if (Array.isArray(v)) {
    const arr = v as Object[];
    for (let i = 0; i < arr.length; i++) {
      const item = new NativeDanmakuSearchHitUi();
      const src = arr[i] as Record<string, Object>;
      item.episodeId = jsonNum(src['episodeId'], 0);
      item.animeTitle = jsonStr(src['animeTitle'], '');
      item.episodeTitle = jsonStr(src['episodeTitle'], '');
      out.push(item);
    }
  }
  return out;
}

function parseDanmakuItems(v: ESObject): NativeDanmakuUi[] {
  const out: NativeDanmakuUi[] = [];
  if (Array.isArray(v)) {
    const arr = v as Object[];
    for (let i = 0; i < arr.length; i++) {
      const item = new NativeDanmakuUi();
      const src = arr[i] as Record<string, Object>;
      item.timeMs = jsonNum(src['timeMs'], 0);
      item.text = jsonStr(src['text'], '');
      item.mode = jsonStr(src['mode'], 'scroll');
      item.color = jsonStr(src['color'], '#FFFFFF');
      out.push(item);
    }
  }
  return out;
}

function parseVersions(v: ESObject): NativeVersionUi[] {
  const out: NativeVersionUi[] = [];
  if (Array.isArray(v)) {
    const arr = v as Object[];
    for (let i = 0; i < arr.length; i++) {
      const item = new NativeVersionUi();
      const src = arr[i] as Record<string, Object>;
      item.index = jsonNum(src['index'], 0);
      item.title = jsonStr(src['title'], '');
      out.push(item);
    }
  }
  return out;
}

/** Dart 推送的权威状态快照（Phase 1 最小字段集；Phase 2 起按需扩展）。 */
export class NativePlayerUiState {
  title: string = '';
  mediaTitle: string = '';
  positionMs: number = 0;
  durationMs: number = 0;
  bufferedMs: number = 0;
  paused: boolean = true;
  buffering: boolean = false;
  ended: boolean = false;
  volume: number = 1.0;
  speed: number = 1.0;

  // 输出与 HDR 诊断
  engine: string = 'mpv';
  videoOutputRequested: string = 'surface';
  videoOutputActual: string = 'surface';
  nativeSurface: boolean = true;
  textureId: number = 0;
  hdrOutput: boolean = false;
  displayHdr: boolean = false;
  targetTrc: string = 'auto';
  voConfigured: string = '';
  currentVo: string = '';
  hwdecCurrent: string = '';
  // ── 697：HDR/DV 调试指标（播放调试面板用）──
  // 排查三元组：输入（videoParams*）→ 决策（dvContent）→ 输出（target*）。
  videoParamsPrimaries: string = '';
  videoParamsGamma: string = '';
  videoParamsSigPeak: number = 0;
  videoParamsBitDepth: number = 0;
  videoParamsPixelFormat: string = '';
  doviProfile: number = 0;
  doviLevel: number = 0;
  dvContent: boolean = false;
  targetPrim: string = '';
  toneMapping: string = '';
  toneMappingMode: string = '';
  hdrComputePeak: string = '';
  gpuApi: string = '';
  gpuContext: string = '';

  /**
   * 实际生效的 GPU 上下文（mpv `current-gpu-context`）。
   *
   * 【697 真机回归（安卓）】`gpu-context` 读回来是**配置列表**
   * （如 `androidvk,android`），不能据此判断实际后端。判 DV 能力
   * 必须用这个字段。
   */
  gpuContextActual: string = '';
  estimatedVfFps: number = 0;
  frameDropCount: number = 0;
  decoderFrameDropCount: number = 0;
  videoFormat: string = '';

  // Surface 诊断
  surfaceAttached: boolean = false;
  surfaceId: string = '';
  surfaceError: string = '';
  surfaceWidth: number = 0;

  surfaceHeight: number = 0;

  /**
   * 视频**显示**宽高（px，已含旋转翻转）；0 = 未就绪（625）。
   *
   * 鸿蒙原生 UI 用它算 XComponent 的 letterbox 尺寸：鸿蒙 `ohosvk`
   * （Vulkan）不响应运行时 `ohos-surface-size` 重配 swapchain，靠改属性
   * 无法消除拉伸。改为让**画布本身**就是视频比例 → mpv 往里合成时无需
   * 缩放，结构上不可能拉伸。
   */
  videoWidth: number = 0;
  videoHeight: number = 0;

  /** 加载指示器是否显示（586，三端统一；首帧未出 **或** 缓冲中）。 */
  showLoading: boolean = false;

  /**
   * 是否有可播放内容（607）。
   *
   * 【真机回归：删除正在播放的资源后画面停在最后一帧】Flutter 删除当前集
   * 时置 `_isPlayerReady = false` → 视频区走「请从资源面板选择要播放的
   * 内容」占位分支。原生侧此前完全没有这个占位 UI。
   */
  playerReady: boolean = true;

  canControl: boolean = true;
  locked: boolean = false;
  /** TV 模式（遥控器排布：时钟/倍速在底栏、无锁钮与转屏等）。 */
  tvMode: boolean = false;
  debugLines: string[] = [];

  // ── Phase 2 面板数据 ──
  /** 全部轨道（audio/sub/video），面板按 type 过滤展示。 */
  tracks: NativeTrackUi[] = [];
  episodes: NativeEpisodeUi[] = [];
  versions: NativeVersionUi[] = [];
  selectedAudioId: number = 0;
  selectedSubtitleId: number = 0;
  subtitleDelayMs: number = 0;
  currentEpisodeIndex: number = 0;
  currentVersionIndex: number = 0;
  /** 音量（0-1），音量面板/滑杆用。 */
  volumeDisplay: number = 1.0;

  // ── Phase 2.5 控制层布局/样式 ──
  /** 左下角 Logo（Emby 剧集 logo；房间模式/无图时为空串）。 */
  logoUrl: string = '';
  /** 顶栏网速文本（如 `2.09 MB/s`）；设置关闭或未采样时为空串。 */
  networkSpeedText: string = '';
  /** 695：媒体徽章 + 视频详细信息（Dart 预格式化 JSON，View 解析渲染，仅非房间）。 */
  mediaInfoJson: string = '';
  /** TV 时钟格式：off / 12h / 24h。 */
  clockFormat: string = 'off';
  /** 液态玻璃开关（false 时面板/胶囊/滑杆降级纯色）。 */
  glassUi: boolean = true;
  /** 顶栏内核胶囊短名（MPV/MDK/Erika/libmpv）。 */
  engineLabel: string = 'MPV';
  /** 内核面板可选引擎。 */
  engineOptions: NativeEngineOptionUi[] = [];
  /** 画面比例：contain / cover / fill / none。 */
  videoFit: string = 'contain';
  /** 解码模式：auto / hw / sw。 */
  decodeMode: string = 'auto';
  /** 字幕缩放（1.0 = 100%）。 */
  subtitleScale: number = 1.0;
  /** 字幕底部边距 vp。 */
  subtitleMarginY: number = 22;
  /** 当前是否有激活字幕轨（延迟滑杆可用）。 */
  subtitleDelayEnabled: boolean = false;
  /** 位图字幕（PGS 等）不支持样式调节。 */
  subtitleStyleDisabled: boolean = false;
  /** 弹幕开关/速度/字号/透明度（面板显示调节用）。 */
  danmakuEnabled: boolean = false;
  danmakuSpeed: number = 1.0;
  danmakuFontSize: number = 0.5;
  danmakuOpacity: number = 0.6;
  /** P4 统计：总条数 / 屏蔽 / 在屏（698 起无采样）。 */
  danmakuTotal: number = 0;
  danmakuBlocked: number = 0;
  danmakuSampled: number = 0;
  danmakuOnscreen: number = 0;
  /** 弹幕颜色模式：color / white / custom（P3）。 */
  danmakuColorMode: string = 'color';
  /** 自定义弹幕颜色（0xAARRGGBB）。 */
  danmakuCustomColor: number = 0xFFFFFFFF;
  /** 描边宽度（0~4，0 = 无描边）。 */
  danmakuOutlineWidth: number = 1;
  /** 描边颜色（0xAARRGGBB）。 */
  danmakuOutlineColor: number = 0xFF000000;
  /** 弹幕时间窗（原生渲染；Dart 按 [当前位置-2s,+30s] 切窗推送）。 */
  danmakuItems: NativeDanmakuUi[] = [];
  /** 694 M3：弹幕弹窗状态（绑定文案 / 搜索结果 / 搜索中 / 错误）。 */
  danmakuBinding: string = '未匹配';
  danmakuSearchResults: NativeDanmakuSearchHitUi[] = [];
  danmakuSearching: boolean = false;
  danmakuSearchError: string = '';
  /** 搜索关键词预填（cleanTitle 产物；输入框用）。 */
  danmakuSearchKeyword: string = '';
  /** 694：Anime4K 状态行与开关态（调试面板隐藏开关用）。 */
  anime4kStatus: string = '';
  anime4kEnabled: boolean = false;
  /** 698/699：SDR→HDR 增强状态行（直出 / 动态亮度增强）。 */
  sdrToHdrStatus: string = '';
  dynamicBrightnessStatus: string = '';
  /** 699：DV P7 FEL 增强层合成状态行（调试面板）。 */
  dvFelStatus: string = '— 非 P7';
  /** 片头片尾功能开关与已存标记（毫秒；无标记为 null）。 */
  segmentEnabled: boolean = false;
  segmentIntroEndMs: number | null = null;
  segmentOutroStartMs: number | null = null;
  /** 跳过片头/片尾提示（'' = 隐藏，'intro' / 'outro'；Dart `_skipPromptSegment` 驱动）。 */
  skipPrompt: string = '';
  /** 弹幕行数（滚动 = 上限按屏高自适应；顶/底 = 行数）与数量上限（0 = 不限）。 */
  danmakuScrollRows: number = 30;
  danmakuTopRows: number = 4;
  danmakuBottomRows: number = 4;
  /** 是否显示播放调试面板（设置→实验性→播放调试面板）。 */
  showDebug: boolean = false;
  /** 房间模式（隐藏选集/线路/画面比例等单人入口）。 */
  isRoom: boolean = false;
  /** 截图入口可用（Android 因 native crash 风险关闭）。 */
  canScreenshot: boolean = false;
  /** 服务端音轨/字幕流数量（角标）。 */
  audioStreamCount: number = 0;
  subtitleStreamCount: number = 0;
  /** HDR 徽标（沿用既有字段，此处显式声明便于视图读取）。 */
  hdr: boolean = false;

  // ── 房间资源面板（590）──
  roomCode: string = '';
  isHost: boolean = false;
  onlineUserCount: number = 0;
  audienceName: string = '';
  resourceGroups: NativeResourceGroupUi[] = [];
  broadcasts: string[] = [];
  resourcePanelOpen: boolean = true;

  /** 用 JSON 快照整体覆盖（缺失字段保持旧值，容忍字段增减）。 */
  update(obj: ESObject): void {
    this.title = jsonStr(obj.title, this.title);
    this.mediaTitle = jsonStr(obj.mediaTitle, this.mediaTitle);
    this.positionMs = jsonNum(obj.positionMs, this.positionMs);
    this.durationMs = jsonNum(obj.durationMs, this.durationMs);
    this.bufferedMs = jsonNum(obj.bufferedMs, this.bufferedMs);
    this.paused = jsonBool(obj.paused, this.paused);
    this.buffering = jsonBool(obj.buffering, this.buffering);
    this.showLoading = jsonBool(obj.showLoading, this.showLoading);
    this.playerReady = jsonBool(obj.playerReady, this.playerReady);
    // 房间资源面板（590）
    this.roomCode = jsonStr(obj.roomCode, this.roomCode);
    this.isHost = jsonBool(obj.isHost, this.isHost);
    this.onlineUserCount = jsonNum(obj.onlineUserCount, this.onlineUserCount);
    this.audienceName = jsonStr(obj.audienceName, this.audienceName);
    this.resourcePanelOpen = jsonBool(obj.resourcePanelOpen, this.resourcePanelOpen);
    if (obj.resourceGroups !== undefined) {
      this.resourceGroups = parseResourceGroups(obj.resourceGroups);
    }
    if (obj.broadcasts !== undefined) {
      this.broadcasts = jsonStrList(obj.broadcasts);
    }
    this.ended = jsonBool(obj.ended, this.ended);
    this.volume = jsonNum(obj.volume, this.volume);
    this.speed = jsonNum(obj.speed, this.speed);
    this.engine = jsonStr(obj.engine, this.engine);
    this.videoOutputRequested = jsonStr(obj.videoOutputRequested, this.videoOutputRequested);
    this.videoOutputActual = jsonStr(obj.videoOutputActual, this.videoOutputActual);
    this.nativeSurface = jsonBool(obj.nativeSurface, this.nativeSurface);
    this.textureId = jsonNum(obj.textureId, this.textureId);
    this.hdrOutput = jsonBool(obj.hdrOutput, this.hdrOutput);
    this.displayHdr = jsonBool(obj.displayHdr, this.displayHdr);
    this.targetTrc = jsonStr(obj.targetTrc, this.targetTrc);
    this.voConfigured = jsonStr(obj.voConfigured, this.voConfigured);
    this.currentVo = jsonStr(obj.currentVo, this.currentVo);
    this.hwdecCurrent = jsonStr(obj.hwdecCurrent, this.hwdecCurrent);
    // 697：HDR/DV 调试指标
    this.videoParamsPrimaries =
      jsonStr(obj.videoParamsPrimaries, this.videoParamsPrimaries);
    this.videoParamsGamma = jsonStr(obj.videoParamsGamma, this.videoParamsGamma);
    this.videoParamsSigPeak = jsonNum(obj.videoParamsSigPeak, this.videoParamsSigPeak);
    this.videoParamsBitDepth =
      jsonNum(obj.videoParamsBitDepth, this.videoParamsBitDepth);
    this.videoParamsPixelFormat =
      jsonStr(obj.videoParamsPixelFormat, this.videoParamsPixelFormat);
    this.doviProfile = jsonNum(obj.doviProfile, this.doviProfile);
    this.doviLevel = jsonNum(obj.doviLevel, this.doviLevel);
    this.dvContent = jsonBool(obj.dvContent, this.dvContent);
    this.targetPrim = jsonStr(obj.targetPrim, this.targetPrim);
    this.toneMapping = jsonStr(obj.toneMapping, this.toneMapping);
    this.toneMappingMode = jsonStr(obj.toneMappingMode, this.toneMappingMode);
    this.hdrComputePeak = jsonStr(obj.hdrComputePeak, this.hdrComputePeak);
    this.gpuApi = jsonStr(obj.gpuApi, this.gpuApi);
    this.gpuContext = jsonStr(obj.gpuContext, this.gpuContext);
    this.gpuContextActual =
      jsonStr(obj.gpuContextActual, this.gpuContextActual);
    this.estimatedVfFps = jsonNum(obj.estimatedVfFps, this.estimatedVfFps);
    this.frameDropCount = jsonNum(obj.frameDropCount, this.frameDropCount);
    this.decoderFrameDropCount =
      jsonNum(obj.decoderFrameDropCount, this.decoderFrameDropCount);
    this.videoFormat = jsonStr(obj.videoFormat, this.videoFormat);
    this.surfaceAttached = jsonBool(obj.surfaceAttached, this.surfaceAttached);
    this.surfaceId = jsonStr(obj.surfaceId, this.surfaceId);
    this.surfaceError = jsonStr(obj.surfaceError, this.surfaceError);
    this.surfaceWidth = jsonNum(obj.surfaceWidth, this.surfaceWidth);
    this.videoWidth = jsonNum(obj.videoWidth, this.videoWidth);
    this.videoHeight = jsonNum(obj.videoHeight, this.videoHeight);
    this.surfaceHeight = jsonNum(obj.surfaceHeight, this.surfaceHeight);
    this.canControl = jsonBool(obj.canControl, this.canControl);
    this.locked = jsonBool(obj.locked, this.locked);
    this.tvMode = jsonBool(obj.tvMode, this.tvMode);
    this.debugLines = jsonStrList(obj.debugLines);
    // ── Phase 2 面板数据 ──
    if (obj.tracks !== undefined) {
      this.tracks = parseTracks(obj.tracks);
    }
    if (obj.episodes !== undefined) {
      this.episodes = parseEpisodes(obj.episodes);
    }
    if (obj.versions !== undefined) {
      this.versions = parseVersions(obj.versions);
    }
    this.selectedAudioId = jsonNum(obj.selectedAudioId, this.selectedAudioId);
    this.selectedSubtitleId = jsonNum(obj.selectedSubtitleId, this.selectedSubtitleId);
    this.subtitleDelayMs = jsonNum(obj.subtitleDelayMs, this.subtitleDelayMs);
    this.currentEpisodeIndex = jsonNum(obj.currentEpisodeIndex, this.currentEpisodeIndex);
    this.currentVersionIndex = jsonNum(obj.currentVersionIndex, this.currentVersionIndex);
    this.volumeDisplay = jsonNum(obj.volume, this.volumeDisplay);
    // ── Phase 2.5 控制层布局/样式 ──
    this.logoUrl = jsonStr(obj.logoUrl, this.logoUrl);
    this.networkSpeedText = jsonStr(obj.networkSpeedText, this.networkSpeedText);
    this.mediaInfoJson = jsonStr(obj.mediaInfoJson, this.mediaInfoJson);
    this.clockFormat = jsonStr(obj.clockFormat, this.clockFormat);
    this.glassUi = jsonBool(obj.glassUi, this.glassUi);
    this.engineLabel = jsonStr(obj.engineLabel, this.engineLabel);
    if (obj.engineOptions !== undefined) {
      this.engineOptions = parseEngineOptions(obj.engineOptions);
    }
    this.videoFit = jsonStr(obj.videoFit, this.videoFit);
    this.decodeMode = jsonStr(obj.decodeMode, this.decodeMode);
    this.subtitleScale = jsonNum(obj.subtitleScale, this.subtitleScale);
    this.subtitleMarginY = jsonNum(obj.subtitleMarginY, this.subtitleMarginY);
    this.subtitleDelayEnabled = jsonBool(obj.subtitleDelayEnabled, this.subtitleDelayEnabled);
    this.subtitleStyleDisabled = jsonBool(obj.subtitleStyleDisabled, this.subtitleStyleDisabled);
    this.danmakuEnabled = jsonBool(obj.danmakuEnabled, this.danmakuEnabled);
    this.danmakuSpeed = jsonNum(obj.danmakuSpeed, this.danmakuSpeed);
    this.danmakuFontSize = jsonNum(obj.danmakuFontSize, this.danmakuFontSize);
    this.danmakuOpacity = jsonNum(obj.danmakuOpacity, this.danmakuOpacity);
    this.danmakuTotal = jsonNum(obj.danmakuTotal, this.danmakuTotal);
    this.danmakuBlocked = jsonNum(obj.danmakuBlocked, this.danmakuBlocked);
    this.danmakuSampled = jsonNum(obj.danmakuSampled, this.danmakuSampled);
    this.danmakuOnscreen = jsonNum(obj.danmakuOnscreen, this.danmakuOnscreen);
    this.danmakuColorMode = jsonStr(obj.danmakuColorMode, this.danmakuColorMode);
    this.danmakuCustomColor =
      jsonNum(obj.danmakuCustomColor, this.danmakuCustomColor);
    this.danmakuOutlineWidth =
      jsonNum(obj.danmakuOutlineWidth, this.danmakuOutlineWidth);
    this.danmakuOutlineColor =
      jsonNum(obj.danmakuOutlineColor, this.danmakuOutlineColor);
    if (obj.danmakuItems !== undefined) {
      this.danmakuItems = parseDanmakuItems(obj.danmakuItems);
    }
    this.danmakuBinding = jsonStr(obj.danmakuBinding, this.danmakuBinding);
    if (obj.danmakuSearchResults !== undefined) {
      this.danmakuSearchResults = parseDanmakuSearchResults(obj.danmakuSearchResults);
    }
    this.danmakuSearching = jsonBool(obj.danmakuSearching, this.danmakuSearching);
    this.danmakuSearchError = jsonStr(obj.danmakuSearchError, this.danmakuSearchError);
    this.danmakuSearchKeyword = jsonStr(obj.danmakuSearchKeyword, this.danmakuSearchKeyword);
    this.anime4kStatus = jsonStr(obj.anime4kStatus, this.anime4kStatus);
    this.anime4kEnabled = jsonBool(obj.anime4kEnabled, this.anime4kEnabled);
    this.sdrToHdrStatus = jsonStr(obj.sdrToHdrStatus, this.sdrToHdrStatus);
    this.dynamicBrightnessStatus = jsonStr(obj.dynamicBrightnessStatus, this.dynamicBrightnessStatus);
    this.dvFelStatus = jsonStr(obj.dvFelStatus, this.dvFelStatus);
    this.segmentEnabled = jsonBool(obj.segmentEnabled, this.segmentEnabled);
    this.segmentIntroEndMs = jsonNullableInt(obj.segmentIntroEndMs);
    this.segmentOutroStartMs = jsonNullableInt(obj.segmentOutroStartMs);
    this.skipPrompt = jsonStr(obj.skipPrompt, this.skipPrompt);
    this.danmakuScrollRows = jsonNum(obj.danmakuScrollRows, this.danmakuScrollRows);
    this.danmakuTopRows = jsonNum(obj.danmakuTopRows, this.danmakuTopRows);
    this.danmakuBottomRows = jsonNum(obj.danmakuBottomRows, this.danmakuBottomRows);
    this.showDebug = jsonBool(obj.showDebug, this.showDebug);
    this.isRoom = jsonBool(obj.isRoom, this.isRoom);
    this.canScreenshot = jsonBool(obj.canScreenshot, this.canScreenshot);
    this.audioStreamCount = jsonNum(obj.audioStreamCount, this.audioStreamCount);
    this.subtitleStreamCount = jsonNum(obj.subtitleStreamCount, this.subtitleStreamCount);
    this.hdr = this.hdrOutput;
  }

  /** 显示标题：显式标题 > 媒体标题 > 空串。 */
  displayTitle(): string {
    if (this.title.length > 0) {
      return this.title;
    }
    return this.mediaTitle;
  }

  /** 时长未知（直播 / 转码 HLS / 仍在解析）。 */
  isLiveLike(): boolean {
    return this.durationMs <= 0;
  }
}

/** 调试面板单行（Phase 1 最小诊断集）。 */
export function nativeDiagSummary(s: NativePlayerUiState): string {
  return `req:${s.videoOutputRequested} act:${s.videoOutputActual} ` +
    `ns:${s.nativeSurface} tx:${s.textureId} att:${s.surfaceAttached} ` +
    `vo:${s.voConfigured.length > 0 ? s.voConfigured : '-'} ` +
    `cur:${s.currentVo.length > 0 ? s.currentVo : '-'} ` +
    `hw:${s.hwdecCurrent.length > 0 ? s.hwdecCurrent : '-'} ` +
    `trc:${s.targetTrc} hdr:${s.hdrOutput} dsp:${s.displayHdr}` +
    (s.surfaceError.length > 0 ? ` err:${s.surfaceError}` : '');
}

export class HimiMpvNativeHost {
  private static instance: HimiMpvNativeHost | null = null;

  static getInstance(): HimiMpvNativeHost {
    if (HimiMpvNativeHost.instance === null) {
      HimiMpvNativeHost.instance = new HimiMpvNativeHost();
    }
    return HimiMpvNativeHost.instance;
  }

  readonly state: NativePlayerUiState = new NativePlayerUiState();

  /**
   * mpv 实际合成画布尺寸（px），由 [surfaceChanged] 本地记录。
   *
   * 与 `state.surfaceWidth/Height`（Dart 侧上报）不同：这里是**宿主亲自
   * 收到**的 XComponent 尺寸，用于调试面板核验「画布 = 屏幕物理像素」——
   * 真机「画面变糊」根因就是画布被按 vp 误当 px 写成了 1/3 尺寸。
   */
  canvasWidth: number = 0;
  canvasHeight: number = 0;

  /** 最近一次快照落地时刻（本地插值基准）。 */
  lastStateAtMs: number = Date.now();

  // ── 弹幕专用时钟（P1）────────────────────────────────────────
  //
  // 与进度条 `positionNowMs()` **分离**：进度条要「跟手」（seek 立即响应），
  // 弹幕要「平滑」（不跳）。共用一份会让两边都做不好。
  //
  // 规则与 Dart `DanmakuClock` / 安卓 `DanmakuLayerView` 同构：
  //   锚点 + 时钟投影 × 速率；误差 ≤40ms 不修正；40~400ms 只改速率缓慢
  //   收敛；>400ms 视为 seek/卡顿恢复才允许瞬移。
  dmAnchorPosMs: number = 0;
  dmAnchorAtMs: number = Date.now();
  dmBaseSpeed: number = 1;
  dmEffSpeed: number = 1;
  dmPaused: boolean = true;
  dmDurationMs: number = 0;
  dmErrorMs: number = 0;
  dmHardResyncs: number = 0;

  private readonly DM_DEADBAND_MS: number = 40;
  private readonly DM_HARD_RESYNC_MS: number = 400;
  private readonly DM_CONVERGE_MS: number = 600;
  private readonly DM_MAX_ADJUST: number = 0.05;

  /** 控件层显隐（点屏切换 / 自动隐藏 / 返回键第一段）。 */
  controlsVisible: boolean = true;

  /**
   * 安全区（刘海 / 挖孔 / 手势条）高度，单位 vp。
   *
   * 子窗口开了 `setWindowLayoutFullScreen(true)`，内容会延伸进刘海区——
   * 不避让时顶栏被挖孔压住、底栏被手势条盖住（Flutter 靠
   * `MediaQuery.padding` 避让）。插件在窗口 show 后读 avoid area 喂进来。
   */
  safeAreaTop: number = 0;
  safeAreaBottom: number = 0;

  /** 喂入安全区（插件在窗口显示后 / 转屏时调用）。 */
  setSafeArea(top: number, bottom: number): void {
    const t = top >= 0 ? top : 0;
    const b = bottom >= 0 ? bottom : 0;
    if (t === this.safeAreaTop && b === this.safeAreaBottom) return;
    this.safeAreaTop = t;
    this.safeAreaBottom = b;
    this.notify();
  }

  /**
   * 681：持有原生子窗口引用，供转屏后重新隐藏系统栏。
   *
   * 【为什么放 Host】`HimiNativePlayerView` 拿不到插件实例（插件不是
   * 单例），而 Host 是单例。插件在 `openNativeUi` 时把窗口注册进来，
   * View 在方向变化时调 [refreshSystemBarsHidden]。
   */
  private nativeWindow: window.Window | null = null;

  registerNativeWindow(win: window.Window | null): void {
    this.nativeWindow = win;
  }

  /**
   * 681：重新隐藏系统栏（转屏 / 竖屏进入房间后调用）。
   *
   * 部分 HarmonyOS 设备转屏会把状态栏恢复（尤其竖屏），必须重调。
   * 双 API 兜底（与插件侧 `hideSystemBars` 同逻辑）。
   */
  refreshSystemBarsHidden(): void {
    const win = this.nativeWindow;
    if (win === null) return;
    win.setWindowSystemBarEnable([]).catch((e: BusinessError): void => {
      hilog.warn(DOMAIN, TAG, '转屏后隐藏系统栏失败: %{public}s', String(e));
    });
    win.setSpecificSystemBarEnabled('status', false)
      .catch((e: BusinessError): void => {
        hilog.warn(DOMAIN, TAG, '转屏后隐藏状态栏失败: %{public}s', String(e));
      });
    win.setSpecificSystemBarEnabled('navigationIndicator', false)
      .catch((e: BusinessError): void => {
        hilog.warn(DOMAIN, TAG, '转屏后隐藏导航条失败: %{public}s', String(e));
      });
  }

  /** 当前打开的二级面板（null = 无）。见 [NativePlayerPanelType]。 */
  activePanel: string | null = null;

  /**
   * 长按手势标记已有旧标记时，预设进片头片尾卡的二次确认 kind
   * （'' = 无，'intro' / 'outro'）。面板 aboutToAppear 经
   * [consumeSegmentConfirmKind] 取走。
   */
  segmentConfirmKind: string = '';

  private bridge: NativeHostBridge | null = null;
  private listener: NativePlayerViewListener | null = null;

  /**
   * bridge 未就绪期间的待发命令队列。
   *
   * 原生播放 UI 是独立子窗口，视图可能先于插件 setBridge 构建；此前
   * sendCommand 在 bridge===null 时只打 warn 就丢弃 → 真机表现为「点了
   * 没反应」。改为缓存，setBridge 就绪后按序补发。
   */
  private pendingCommands: Map<string, Object>[] = [];

  setBridge(bridge: NativeHostBridge | null): void {
    this.bridge = bridge;
    if (bridge === null) {
      return;
    }
    // 就绪：补发积压命令（按序，清空队列）。
    const queued = this.pendingCommands;
    this.pendingCommands = [];
    for (const cmd of queued) {
      try {
        bridge.forwardCommand(cmd);
      } catch (e) {
        hilog.warn(DOMAIN, TAG, '补发积压命令失败: %{public}s', String(e));
      }
    }
    if (queued.length > 0) {
      hilog.info(DOMAIN, TAG, '补发积压命令 %{public}d 条', queued.length);
    }
  }

  registerListener(listener: NativePlayerViewListener): void {
    this.listener = listener;
  }

  unregisterListener(listener: NativePlayerViewListener): void {
    if (this.listener === listener) {
      this.listener = null;
    }
  }

  /** Dart → 原生：整体覆盖权威状态并刷新视图。 */
  applyStateJson(json: string): void {
    try {
      const obj: ESObject = JSON.parse(json);
      this.state.update(obj);
      this.lastStateAtMs = Date.now();
      this.danmakuClockSync();
      this.notify();
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'applyStateJson 失败: %{public}s', String(e));
    }
  }

  /**
   * 本地进度插值（计划书 §3.2）：
   * 播放中 `position + (now - snapshotAt) * speed`；暂停/缓冲/结束保持不变；
   * 外推夹紧到 [0, durationMs]。
   */
  positionNowMs(): number {
    const s = this.state;
    if (s.paused || s.buffering || s.ended || s.speed <= 0) {
      return s.positionMs;
    }
    // 【600 真机回归：起播加载时进度条跑到最末端、正常播放后回到开头】
    //
    // 起播前几秒 `durationMs` 还没解析出来（仍为 0），而 `paused` /
    // `buffering` 都可能是 false（首帧未出但未标缓冲）→ 走到下面的
    // **无上限外推**。此时 `GlassSlider` 的 `max` 是兜底值 1
    //（`durationMs > 0 ? durationMs : 1`），而 `value` 已被外推到几千
    // → `toRatio` 算出 (v-0)/(1-0) 再钳到 1 → **进度条顶到最右端**；
    // 等时长就绪、`max` 变成真实毫秒数，`value` 回到正常位置 → 又跳回
    // 开头（用户看到「先跑末端、再回开头」）。
    //
    // 时长未知时不能外推：直接返回上报位置（通常是 0）。
    if (s.durationMs <= 0) {
      return s.positionMs;
    }
    const elapsed = Date.now() - this.lastStateAtMs;
    const projected = s.positionMs + elapsed * s.speed;
    if (s.durationMs > 0 && projected > s.durationMs) {
      return s.durationMs;
    }
    return projected < 0 ? 0 : Math.round(projected);
  }

  // ── 弹幕时钟（P1）────────────────────────────────────────────

  /** 弹幕层当前的播放位置（带死区与平滑收敛，不跳）。 */
  danmakuPositionNowMs(): number {
    if (this.dmPaused || this.dmEffSpeed <= 0) return this.dmAnchorPosMs;
    if (this.dmDurationMs <= 0) return this.dmAnchorPosMs;
    const now = Date.now();
    // 墙钟回拨（NTP 校时）：把锚点时刻拉到 now，保证增量非负。
    if (now < this.dmAnchorAtMs) this.dmAnchorAtMs = now;
    const projected = this.dmAnchorPosMs +
      (now - this.dmAnchorAtMs) * this.dmEffSpeed;
    const capped = this.dmDurationMs > 0 && projected > this.dmDurationMs
      ? this.dmDurationMs : projected;
    return capped < 0 ? 0 : capped;
  }

  /** 收到权威位置：死区内不动、中等误差缓慢收敛、大误差硬对齐。 */
  danmakuClockSync(): void {
    const s = this.state;
    const paused: boolean = s.paused || s.buffering || s.ended || s.speed <= 0;
    const rate: number = s.speed > 0 ? s.speed : 1;
    if (s.durationMs > 0) this.dmDurationMs = s.durationMs;

    // 语义变化（暂停/恢复、倍速）：直接重锚。
    if (paused || paused !== this.dmPaused || rate !== this.dmBaseSpeed) {
      this.danmakuClockHardResync(paused, rate);
      return;
    }

    const err: number = s.positionMs - this.danmakuPositionNowMs();
    this.dmErrorMs = err;
    if (Math.abs(err) > this.DM_HARD_RESYNC_MS) {
      this.danmakuClockHardResync(false, rate);
      return;
    }

    // 换速率前先重锚：投影是 anchor + elapsed×rate，直接改 rate 会把
    // 整段 elapsed 重缩放 → 位置瞬移（抽搐）。
    this.dmAnchorPosMs = this.danmakuPositionNowMs();
    this.dmAnchorAtMs = Date.now();
    this.dmBaseSpeed = rate;
    if (Math.abs(err) > this.DM_DEADBAND_MS) {
      const adj: number = Math.min(
        Math.max(err / this.DM_CONVERGE_MS, -this.DM_MAX_ADJUST),
        this.DM_MAX_ADJUST,
      );
      this.dmEffSpeed = rate + adj;
    } else {
      this.dmEffSpeed = rate;
    }
  }

  /** 立即对齐到当前状态（seek / 暂停切换 / 倍速变化后调用）。 */
  danmakuClockHardResync(paused: boolean, rate: number): void {
    const pos: number = this.state.positionMs;
    this.dmAnchorPosMs = pos < 0 ? 0 : pos;
    this.dmAnchorAtMs = Date.now();
    this.dmPaused = paused;
    this.dmBaseSpeed = rate;
    this.dmEffSpeed = paused ? 0 : rate;
    if (this.state.durationMs > 0) this.dmDurationMs = this.state.durationMs;
    this.dmErrorMs = 0;
    this.dmHardResyncs++;
  }

  setControlsVisible(visible: boolean): void {
    if (this.controlsVisible === visible) return;
    this.controlsVisible = visible;
    this.notify();
  }

  toggleControls(): void {
    this.setControlsVisible(!this.controlsVisible);
  }

  /** 打开二级面板（同类型重开为 no-op；打开时保持控件可见）。 */
  openPanel(type: string): void {
    if (this.activePanel === type) return;
    this.activePanel = type;
    this.setControlsVisible(true);
    // setControlsVisible 在控件已可见时 early-return 不 notify —— 这里必须
    // 显式刷新一次，否则控件可见时点面板按钮（选集/字幕/音轨/倍速/内核…）
    // 毫无反应，要等 Dart 下一次状态推送才弹出（真机回归）。
    this.notify();
  }

  /** 关闭当前面板（无面板时 no-op）。 */
  closePanel(): void {
    if (this.activePanel === null) return;
    this.activePanel = null;
    this.notify();
  }

  /** 切换面板（点同一按钮再点关闭）。 */
  togglePanel(type: string): void {
    if (this.activePanel === type) {
      this.closePanel();
    } else {
      this.openPanel(type);
    }
  }

  /**
   * 长按标记遇旧标记：直开片头片尾卡的二次确认（更新/清除/取消），
   * 对齐 Flutter `_onSegmentMarkSelected` 的 dialog 流（Flutter dialog 在
   * 原生双窗上不可见，必须走原生确认卡）。
   */
  openSegmentConfirm(kind: string): void {
    this.segmentConfirmKind = kind;
    if (this.activePanel !== NativePlayerPanelType.segment) {
      this.togglePanel(NativePlayerPanelType.segment);
    } else {
      this.notify();
    }
  }

  /** 取走并清空待确认 kind（'' = 无）。面板 aboutToAppear 调用。 */
  consumeSegmentConfirmKind(): string {
    const kind = this.segmentConfirmKind;
    this.segmentConfirmKind = '';
    return kind;
  }

  /**
   * 返回键语义（计划书 §5.6）：先关面板 → 再隐藏控件 → 再请求退出。
   * 恒返回 true（本页面消费 back，避免子窗口被系统直接销毁）。
   */
  handleBack(): boolean {
    if (this.activePanel !== null) {
      this.closePanel();
      return true;
    }
    if (this.controlsVisible) {
      this.setControlsVisible(false);
      return true;
    }
    this.sendCommand('requestBack', null);
    return true;
  }

  /**
   * 697：关闭播放调试面板（等价于在设置里关掉「播放调试面板」）。
   *
   * 复用已有的 `toggleDebug` 命令（Dart 侧转成设置项变更）。
   */
  requestCloseDebugPanel(): void {
    this.sendCommand('toggleDebug', null);
  }

  /** 原生命令回传 Dart（经插件的 himi_mpv/native_ui EventChannel）。 */
  sendCommand(type: string, fields: Map<string, Object> | null): void {
    const cmd: Map<string, Object> = new Map<string, Object>();
    cmd.set('type', type);
    if (fields !== null) {
      fields.forEach((value: Object, key: string): void => {
        cmd.set(key, value);
      });
    }
    const bridge = this.bridge;
    if (bridge === null) {
      // bridge 未就绪：入队待补发（不丢弃——丢弃会让点击「毫无反应」）。
      this.pendingCommands.push(cmd);
      hilog.warn(DOMAIN, TAG, 'sendCommand 暂存待发（bridge 未就绪）: %{public}s', type);
      return;
    }
    bridge.forwardCommand(cmd);
  }

  // ── surface 转发（视图 XComponent → 插件 mpv 会话）──────────

  attachSurface(surfaceId: string): void {
    const bridge = this.bridge;
    if (bridge !== null) {
      bridge.forwardSurfaceCreated(surfaceId);
    }
  }

  /**
   * 同步 surface 画布尺寸给 mpv。
   *
   * 【入参单位：px（物理像素）】——`ohos-surface-size` 只认 px。调用方
   * 若从 ArkUI `Area`（单位 vp）取值，**必须**先 `getUIContext().vp2px()`
   * 换算；直接把 vp 当 px 传会让 mpv 在 1/density 分辨率的小画布上合成，
   * 再被合成器放大铺满 → 观感「不变形，但变糊」（586 真机回归根因）。
   *
   * [surfaceId] 传空串表示来自 `onAreaChange` 兜底（不是 XComponent
   * 官方回调），插件侧按「当前 surface」处理。
   */
  surfaceChanged(surfaceId: string, width: number, height: number): void {
    // 防御：vp/px 误传或首帧 0 尺寸都会让 mpv 画布退化（宁可不设）。
    if (width <= 0 || height <= 0) {
      return;
    }
    this.canvasWidth = Math.trunc(width);
    this.canvasHeight = Math.trunc(height);
    const bridge = this.bridge;
    if (bridge !== null) {
      bridge.forwardSurfaceChanged(surfaceId, width, height);
    }
  }

  detachSurface(surfaceId: string): void {
    const bridge = this.bridge;
    if (bridge !== null) {
      bridge.forwardSurfaceDestroyed(surfaceId);
    }
  }

  /**
   * 原生命令先乐观更新本地状态再回传 Dart（计划书 §3.2）：
   * 播放/暂停立即翻转，seek 立即定位；Dart 应用后推回权威快照覆盖。
   */
  optimisticTogglePaused(): void {
    this.state.paused = !this.state.paused;
    this.lastStateAtMs = Date.now();
    this.danmakuClockHardResync(
      this.state.paused || this.state.buffering || this.state.ended ||
        this.state.speed <= 0,
      this.state.speed > 0 ? this.state.speed : 1,
    );
    this.sendCommand('togglePlay', null);
    this.notify();
  }

  optimisticSeek(positionMs: number): void {
    const clamped = this.state.durationMs > 0
      ? Math.min(Math.max(positionMs, 0), this.state.durationMs)
      : Math.max(positionMs, 0);
    this.state.positionMs = clamped;
    this.lastStateAtMs = Date.now();
    this.danmakuClockHardResync(
      this.state.paused || this.state.buffering || this.state.ended ||
        this.state.speed <= 0,
      this.state.speed > 0 ? this.state.speed : 1,
    );
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('positionMs', clamped);
    this.sendCommand('seekTo', fields);
    this.notify();
  }

  // ── Phase 2 面板命令（乐观更新 + 回传 Dart）────────────────

  /** 倍速：乐观改本地 speed，回传 setSpeed。 */
  optimisticSetSpeed(speed: number): void {
    this.state.speed = speed;
    this.lastStateAtMs = Date.now();
    this.danmakuClockHardResync(
      this.state.paused || this.state.buffering || this.state.ended ||
        this.state.speed <= 0,
      this.state.speed > 0 ? this.state.speed : 1,
    );
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('speed', speed);
    this.sendCommand('setSpeed', fields);
    this.notify();
  }

  /** 音量：乐观改本地 volume，回传 setVolume。 */
  optimisticSetVolume(volume: number): void {
    const clamped = Math.min(Math.max(volume, 0), 1);
    this.state.volume = clamped;
    this.state.volumeDisplay = clamped;
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('volume', clamped);
    this.sendCommand('setVolume', fields);
    this.notify();
  }

  /** 选音轨：乐观标 selected，回传 selectAudio（id = mpv track id）。 */
  optimisticSelectAudio(trackId: number): void {
    this.state.selectedAudioId = trackId;
    for (let i = 0; i < this.state.tracks.length; i++) {
      const t = this.state.tracks[i];
      if (t.type === 'audio') {
        t.selected = t.id === trackId;
      }
    }
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('id', trackId);
    this.sendCommand('selectAudio', fields);
    this.notify();
  }

  /** 选字幕轨：id=0 表示关闭，回传 selectSubtitle。 */
  optimisticSelectSubtitle(trackId: number): void {
    this.state.selectedSubtitleId = trackId;
    for (let i = 0; i < this.state.tracks.length; i++) {
      const t = this.state.tracks[i];
      if (t.type === 'sub') {
        t.selected = t.id === trackId;
      }
    }
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('id', trackId);
    this.sendCommand('selectSubtitle', fields);
    this.notify();
  }

  /** 选集：回传 selectEpisode。 */
  optimisticSelectEpisode(index: number): void {
    this.state.currentEpisodeIndex = index;
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('index', index);
    this.sendCommand('selectEpisode', fields);
    this.notify();
  }

  /** 选版本/线路：回传 selectVersion。 */
  optimisticSelectVersion(index: number): void {
    this.state.currentVersionIndex = index;
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('index', index);
    this.sendCommand('selectVersion', fields);
    this.notify();
  }

  // ── Phase 2.5 控制层命令 ───────────────────────────────────────

  /** 锁定/解锁屏幕。 */
  optimisticToggleLock(): void {
    this.state.locked = !this.state.locked;
    this.sendCommand('toggleLock', null);
    this.notify();
  }

  /** 房间分享（顶栏分享按钮；对齐 Flutter onShare → _showShareRoomDialog）。 */
  shareRoom(): void {
    this.sendCommand('shareRoom', null);
  }

  /** 画面比例循环切换（自适应→裁剪→铺满→原始）。 */
  optimisticCycleVideoFit(): void {
    let next: string = 'contain';
    if (this.state.videoFit === 'contain') {
      next = 'cover';
    } else if (this.state.videoFit === 'cover') {
      next = 'fill';
    } else if (this.state.videoFit === 'fill') {
      next = 'none';
    }
    this.state.videoFit = next;
    this.sendCommand('cycleVideoFit', null);
    this.notify();
  }

  /** 手动转屏（命令回 Flutter 的 `_toggleOrientation`）。 */
  optimisticToggleOrientation(): void {
    this.sendCommand('toggleOrientation', null);
  }

  /** 弹幕开关（本地乐观翻转）。 */
  optimisticToggleDanmaku(): void {
    this.state.danmakuEnabled = !this.state.danmakuEnabled;
    this.sendCommand('toggleDanmaku', null);
    this.notify();
  }

  /** 694：A4K 开关（本地乐观翻转，与弹幕开关同模式——否则点击等回程、
   *  真机表现「没反应」）。回程由 Dart `_applyAnime4K` 落 glsl-shaders +
   *  推送权威状态。 */
  optimisticToggleAnime4K(): void {
    this.state.anime4kEnabled = !this.state.anime4kEnabled;
    hilog.info(DOMAIN, TAG, 'A4K toggle clicked -> %{public}s',
      this.state.anime4kEnabled ? 'on' : 'off');
    this.sendCommand('toggleAnime4K', null);
    this.notify();
  }

  /** 694 M3：弹幕弹窗搜索（空关键词 = Dart 用预填标题，TV 无输入法可直搜）。 */
  searchDanmaku(keyword: string): void {
    this.state.danmakuSearching = true;
    this.state.danmakuSearchError = '';
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('keyword', keyword);
    this.sendCommand('searchDanmaku', fields);
    this.notify();
  }

  /** 694 M3：弹幕弹窗绑定候选（manual 记忆 + Dart 立即重载）。 */
  bindDanmaku(episodeId: number): void {
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('episodeId', episodeId);
    this.sendCommand('bindDanmaku', fields);
    this.notify();
  }

  /** 694 M3：弹幕弹窗解除绑定（回自动匹配）。 */
  unbindDanmaku(): void {
    this.sendCommand('unbindDanmaku', null);
    this.notify();
  }

  /** 解码模式选择（乐观更新）。 */
  optimisticSetDecodeMode(mode: string): void {
    this.state.decodeMode = mode;
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('mode', mode);
    this.sendCommand('setDecodeMode', fields);
    this.notify();
  }

  /** 694：解码模式循环（鸿蒙 MPV 三档 SW→HW→HW+→SW）。 */
  cycleDecodeMode(): void {
    const modes: string[] = ['sw', 'hw', 'hwplus'];
    const idx: number = modes.indexOf(this.state.decodeMode);
    const next: string = modes[(idx < 0 ? 0 : idx + 1) % modes.length];
    this.optimisticSetDecodeMode(next);
  }

  /** 播放内核切换。 */
  optimisticSwitchEngine(engineId: string): void {
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('engine', engineId);
    this.sendCommand('switchEngine', fields);
  }

  /** 显示调节（字幕/弹幕滑杆）。 */
  adjustDisplay(key: string, value: number): void {
    if (key === 'subtitleScale') {
      this.state.subtitleScale = Math.min(Math.max(value, 0.5), 3.0);
    } else if (key === 'subtitleMarginY') {
      this.state.subtitleMarginY = Math.round(Math.min(Math.max(value, 0), 200));
    } else if (key === 'subtitleDelayMs') {
      this.state.subtitleDelayMs = Math.round(Math.min(Math.max(value, -5000), 5000));
    } else if (key === 'danmakuSpeed') {
      this.state.danmakuSpeed = Math.min(Math.max(value, 0.5), 2.0);
    } else if (key === 'danmakuFontSize') {
      this.state.danmakuFontSize = Math.min(Math.max(value, 0.5), 2.0);
    } else if (key === 'danmakuOpacity') {
      this.state.danmakuOpacity = Math.min(Math.max(value, 0.1), 1.0);
    }
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('key', key);
    fields.set('value', value);
    this.sendCommand('adjustDisplay', fields);
    this.notify();
  }

  /** 以当前位置标记片头/片尾。 */
  optimisticSetSegmentMark(kind: string): void {
    const pos: number = this.positionNowMs();
    if (kind === 'intro') {
      this.state.segmentIntroEndMs = pos;
    } else {
      this.state.segmentOutroStartMs = pos;
    }
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('kind', kind);
    fields.set('positionMs', pos);
    this.sendCommand('setSegmentMark', fields);
    this.notify();
  }

  /** 清除片头/片尾标记。 */
  optimisticClearSegmentMark(kind: string): void {
    if (kind === 'intro') {
      this.state.segmentIntroEndMs = null;
    } else {
      this.state.segmentOutroStartMs = null;
    }
    const fields: Map<string, Object> = new Map<string, Object>();
    fields.set('kind', kind);
    this.sendCommand('clearSegmentMark', fields);
    this.notify();
  }

  private notify(): void {
    const listener = this.listener;
    if (listener !== null) {
      listener.onNativeStateChanged();
    }
  }
}

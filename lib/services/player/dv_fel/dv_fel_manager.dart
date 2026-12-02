/// 699：杜比视界 **P7 FEL 增强层合成**——开关下发与生效判定。
///
/// 【机制（mpv 0.42，`gpu-next`）】P7 NALU 交织流（EL 位流以
/// `HEVC_NAL_UNSPEC63` 交织在 BL 里）经 mpv `mp_dovi_split` 自动拆出
/// **虚拟 EL dependent 轨**（`track-list/N/dependent == true` 的 video
/// 轨），gpu-next 把 BL+EL 合成完整 P7 画面。
///
/// 【开关 = EL 轨选择】mpv 无现成 FEL 选项；控制面是 track 选择：
/// `track-list/N/selected` 置 yes/no（标量子属性，各端 getProperty 均可
/// 读）。取消选中 → EL 不进解码链 → 只播基础层（省 GPU）。
///
/// 【默认关】FEL 逐帧合成有 GPU 开销（低端设备保守）。
///
/// 【旧内核】mpv <0.42（无 dovi_split）不会出现 dependent 视频轨 →
/// 状态报「引擎不支持」。
library;

/// DV P7 FEL 状态（调试面板状态行直接消费）。
enum DvFelState {
  on('✓ 已合成（P7 FEL）'),
  off('✗ 开关关'),
  voUnsupported('✗ 未合成（vo 非 gpu-next）'),
  engineUnsupported('⚠ 未检测到增强层轨（合成默认开，开关未生效）'),
  // 【700 诊断去盲区】开关开、EL 轨也在，但 EL 解码器没跑起来——
  // 「已合成」不再盲信（track-list/N/decoder 非空才算真合成）。
  elIdle('⚠ EL 未在解码（合成未生效）'),
  notP7('— 非 P7');

  const DvFelState(this.label);
  final String label;
}

/// P7 判定来源（兜底命中时标注——排查「资源是 P7 却显示非 P7」）。
///
/// 【为什么要兜底】697 真机教训：部分平台 `dolby-vision-profile` 恒读
/// 不到（鸿蒙 0）；转码/代理流会剥掉 RPU。Emby 元数据与 EL 轨存在性
/// 是两条独立判据。
enum DvFelP7Source {
  /// mpv `dolby-vision-profile` 实测（权威，不标注）。
  mpv(''),

  /// EL dependent 轨实测（dovi_split 产物——流里真有增强层）。
  elTrack('· 检出增强层'),

  /// Emby 元数据声明（mpv 读不到时的兜底）。
  emby('· Emby 元数据');

  const DvFelP7Source(this.suffix);
  final String suffix;
}

/// track-list 标量投影（避开 NODE 属性——鸿蒙 MpvLib 不支持 NODE）。
class DvFelTrack {
  const DvFelTrack({
    required this.index,
    required this.dependent,
    required this.selected,
    this.dolbyVisionProfile = 0,
    this.image = false,
    this.albumart = false,
    this.title = '',
    this.isCurrent = false,
    this.decoder = '',
  });

  final int index;
  final bool dependent;
  final bool selected;

  /// 轨级 DV Profile（`track-list/N/dolby-vision-profile`；0 = 无）。
  /// P7 元数据可能挂 EL 虚拟轨（`current-tracks` 读 BL 恒 0）——
  /// 轨级扫描是最可靠的 mpv 实测源。
  final int dolbyVisionProfile;

  /// 封面/图片轨（`track-list/N/image` / `albumart`）——**不是**视频轨，
  /// 识别 EL 时必须排除（多图轨会干扰 BL/EL 判定，真机 tracks=3 案例）。
  final bool image;
  final bool albumart;

  /// 轨标题（`track-list/N/title`）——双轨 P7 的 EL 常带 Enhancement/EL
  /// 字样（dovi_split 虚拟轨固定叫 "Dolby Vision enhancement layer"）。
  final String title;

  /// 解码器短名（`track-list/N/decoder`）——非空 = 该轨**真在解码**。
  /// 【700 合成态取证】EL 轨此字段非空才是真合成（decoder 在解码器创建
  /// 时写入 sh_stream codec；配对滤镜的 EL 解码器不跑 = 恒空）。
  final String decoder;

  /// 是否当前播放轨（= `current-tracks/video` 指向的 BL）。
  ///
  /// 【不能用 selected 判 BL】mpv 会把 EL 与 BL **连带自动选中**
  /// （selected=true）——旧判据 `!selected` 把真 EL 排除（三端「未合成」
  /// 真因）。「非当前轨」才是 EL 与多版本轨的正确区分。
  final bool isCurrent;

  /// 真实视频轨（非封面/图片轨）。
  bool get isRealVideo => !image && !albumart;
}

/// 699 DV P7 FEL 守卫与判定（纯函数，可单测）。
class DvFelGuard {
  DvFelGuard._();

  /// 扫描上限（track-list 长度上限防御；正常片源轨数 <20）。
  static const int maxScanTracks = 32;

  /// EL 轨识别（多级，按序）：
  ///
  /// ① `dependent` 轨——NALU 交织（dovi_split 虚拟轨）或**分组成功**的
  ///   双轨 P7（demux_mkv 给分组 EL 标 dependent_track=true）；
  /// ② **双轨 P7 启发**——分组被 mpv 保守放弃的场景（BL 候选多于一条 /
  ///   轨道配置记录缺失，`demux_mkv.c` `if (bl_track) return;`）：真实
  ///   视频轨中 `dolby-vision-profile == 7` 且**非当前播放轨**者即 EL；
  /// ③ **title 启发**——轨级 profile 也读不到时（属性 flaky）：标题含
  ///   enhancement/el/fel 字样且非当前播放轨者即 EL（dovi_split 虚拟轨
  ///   固定叫 "Dolby Vision enhancement layer"）。
  ///
  /// 【判 BL 用 isCurrent 不用 selected】mpv 会把 EL 与 BL 连带自动
  /// 选中（三端「未合成」真因）。
  /// 封面/图片轨（image/albumart）一律排除。找不到返回 null。
  static int? findElTrackIndex(List<DvFelTrack> videoTracks) {
    final real = videoTracks.where((t) => t.isRealVideo).toList();
    for (final t in real) {
      if (t.dependent) return t.index;
    }
    for (final t in real) {
      if (t.dolbyVisionProfile == 7 && !t.isCurrent) return t.index;
    }
    for (final t in real) {
      if (!t.isCurrent && _titleLooksLikeEl(t.title)) return t.index;
    }
    return null;
  }

  /// 布尔属性串解析（兼容 'yes'/'true'——MpvLib/各端字符串格式差异免疫）。
  static bool parseFlag(String? v) {
    final t = v?.trim().toLowerCase() ?? '';
    return t == 'yes' || t == 'true' || t == '1';
  }

  /// title 启发判据（不区分大小写）。
  static bool _titleLooksLikeEl(String title) {
    final t = title.toLowerCase();
    return t.contains('enhancement') || t.contains('fel') ||
        RegExp(r'(^|[^a-z])el([^a-z]|$)').hasMatch(t);
  }

  /// 「双管齐下」的 vf 侧：`vf=format=enhancement-layer=<yes|no>`。
  ///
  /// mpv 0.42 `vf=format` 的官方 FEL 控制面（`enhancement-layer=no` 时
  /// 配对的增强层帧被丢弃，不进合成）；与 EL 轨 `selected`（管解码/拉流）
  /// 成对下发——一个管「混不混」、一个管「干不干活」。
  /// 注意：mpv 引擎的 `vf` 槽位无其它滤镜占用（视频滤镜走 mdk 的
  /// `video.avfilter`，仅非 mpv 引擎）。
  static String enhancementVf(bool enabled) =>
      'format=enhancement-layer=${enabled ? 'yes' : 'no'}';

  /// 三源 P7 判定（699）：mpv 实测 > EL 轨实测 > Emby 元数据声明。
  ///
  /// - mpv profile 读到有效值（>0）→ 以它为准（5/8 就是非 P7，即使
  ///   Emby 声明 7 也不信——声明可能错）；
  /// - 读不到（0/空）→ EL 轨存在即交织 P7（dovi_split 产物，最本质）；
  /// - 再兜 Emby 声明。
  static ({bool isP7, DvFelP7Source source}) judgeP7({
    required String? mpvProfileStr,
    required int embyProfile,
    required bool elTrackPresent,
    bool anyTrackProfile7 = false,
  }) {
    final mpvProfile = int.tryParse(mpvProfileStr?.trim() ?? '') ?? 0;
    if (mpvProfile > 0) {
      return (isP7: mpvProfile == 7, source: DvFelP7Source.mpv);
    }
    // 轨级 profile（P7 元数据挂 EL 虚拟轨时 current-tracks 读不到）
    if (anyTrackProfile7) {
      return (isP7: true, source: DvFelP7Source.mpv);
    }
    if (elTrackPresent) {
      return (isP7: true, source: DvFelP7Source.elTrack);
    }
    if (embyProfile == 7) {
      return (isP7: true, source: DvFelP7Source.emby);
    }
    return (isP7: false, source: DvFelP7Source.mpv);
  }

  /// 三源诊断串（判非 P7 时附在状态行——真机一眼定案）。
  static String diagnose({
    required String? mpvProfileStr,
    required int embyProfile,
    required bool elTrackPresent,
  }) {
    final mpvProfile = int.tryParse(mpvProfileStr?.trim() ?? '') ?? 0;
    return 'mpv:$mpvProfile 轨:${elTrackPresent ? '有' : '无'} '
        'Emby:$embyProfile';
  }

  /// 状态串 + 来源标注（非 P7 不标注）。
  static String statusLabel(
    DvFelState state, [
    DvFelP7Source source = DvFelP7Source.mpv,
  ]) {
    if (state == DvFelState.notP7) return state.label;
    return '${state.label}${source.suffix}';
  }

  /// 生效判定（下发后的显示状态）。
  ///
  /// 【700】[elDecoding] = EL 轨 `track-list/N/decoder` 非空（解码器真在
  /// 跑）——「✓ 已合成」的唯一硬证据；开关开但 EL 没解码 → [DvFelState.elIdle]
  /// （诊断去盲区：合成态 = 真出帧才算）。
  static DvFelState resolve({
    required bool enabled,
    required bool isP7,
    required bool gpuNext,
    required int? elTrackIndex,
    bool elDecoding = false,
  }) {
    if (!isP7) return DvFelState.notP7;
    if (elTrackIndex == null) return DvFelState.engineUnsupported;
    if (!enabled) return DvFelState.off;
    if (!gpuNext) return DvFelState.voUnsupported;
    if (!elDecoding) return DvFelState.elIdle;
    return DvFelState.on;
  }
}

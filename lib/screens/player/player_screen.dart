import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data' show Uint8List;
import 'dart:ui' show FrameTiming;
import 'package:flutter/scheduler.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fvp/mdk.dart' as mdk;
import 'package:himi_syncwatch/player_core/player_core_bridge.dart';
import 'package:himi_syncwatch/player_core/abstract_player.dart'
    show DetailedMediaInfoPlayer;
import 'package:himi_syncwatch/services/emby_user_agent.dart';
import 'package:himi_syncwatch/services/cache/himi_image_cache_manager.dart';
import 'package:himi_syncwatch/services/player/playback_recovery.dart';
import 'package:himi_syncwatch/services/player/player_adapter.dart';
import 'package:himi_syncwatch/services/player/player_engine.dart';
import 'package:himi_syncwatch/services/player/player_hotkey_bridge.dart';
import 'package:himi_syncwatch/services/player/mdk_player_adapter.dart';
import 'package:himi_syncwatch/services/player/mpv_player_adapter.dart';
import 'package:himi_syncwatch/services/player/mpv_session_platform.dart';
import 'package:himi_syncwatch/services/player/room_panel_layout.dart';
import 'package:himi_syncwatch/services/room/room_exit_request.dart';
import 'package:himi_syncwatch/services/platform/windows_window_style.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/services/player/qt_player_adapter.dart';
import 'package:himi_syncwatch/services/player/qt_player_session.dart';
import 'package:himi_mpv_android/himi_mpv_android.dart'
    show HimiMpvAndroidSurfaceView;
import 'package:himi_mpv_ohos/himi_mpv_ohos.dart' show HimiMpvSurfaceView;
import 'package:himi_mpv_windows/himi_mpv_windows.dart'
    show HimiMpvWindowsSurfaceView;
import 'package:himi_syncwatch/services/player/stream_reload_scheduler.dart';
import 'package:himi_syncwatch/services/player/clock_offset_estimator.dart';
import 'package:himi_syncwatch/services/player/stream_stall_guard.dart';
import 'package:erika_flutter/erika_flutter.dart'
    show ErikaVideoView, ErikaOutputMode;
import 'package:himi_syncwatch/services/player/erika_player_adapter.dart';
import 'package:agora_token_generator/agora_token_generator.dart';
import 'package:himi_syncwatch/core/constants.dart';
import 'package:himi_syncwatch/models/episode_info.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/models/media_segment.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/agora_provider.dart';
import 'package:himi_syncwatch/providers/device_profile_provider.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/media_state_override_provider.dart';
import 'package:himi_syncwatch/providers/native_player_provider.dart';
import 'package:himi_syncwatch/providers/playback_report_provider.dart';
import 'package:himi_syncwatch/providers/room_provider.dart';
import 'package:himi_syncwatch/providers/rtm_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/track_provider.dart';
import 'package:himi_syncwatch/providers/trakt_provider.dart';
import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/services/media_auth_headers.dart';
import 'package:himi_syncwatch/services/local_media_proxy.dart';
import 'package:himi_syncwatch/services/media_server_service.dart';
import 'package:himi_syncwatch/services/track_migration.dart';
import 'package:himi_syncwatch/services/server_route_service.dart';
import 'package:uuid/uuid.dart';
import 'package:agora_rtm/agora_rtm.dart';
import 'package:himi_syncwatch/services/decode_mode_service.dart';
import 'package:himi_syncwatch/services/device_profile.dart';
import 'package:himi_syncwatch/services/display_info_service.dart';
import 'package:himi_syncwatch/services/hdr_output_policy.dart';
import 'package:himi_syncwatch/services/render_target_clamp.dart';

import 'package:himi_syncwatch/services/audio_filter_policy.dart';
import 'package:himi_syncwatch/services/audio_fade.dart';
import 'package:himi_syncwatch/services/snapshot_probe.dart';
import 'package:himi_syncwatch/services/orientation_sensor_gate.dart';
import 'package:himi_syncwatch/services/decoder_report.dart';
import 'package:himi_syncwatch/services/diagnostic_export.dart';
import 'package:himi_syncwatch/services/egl_fault_detector.dart';
import 'package:himi_syncwatch/services/codec_mime_map.dart';
import 'package:himi_syncwatch/services/dolby_vision_service.dart';
import 'package:himi_syncwatch/services/rtm_service.dart';
import 'package:himi_syncwatch/services/network_speed_meter.dart';
import 'package:himi_syncwatch/services/danmaku/danmaku_caches.dart';
import 'package:himi_syncwatch/services/danmaku/danmaku_candidate.dart';
import 'package:himi_syncwatch/services/danmaku/danmaku_comment.dart';
import 'package:himi_syncwatch/screens/player/danmaku_control_sheet.dart';
import 'package:himi_syncwatch/screens/settings/danmaku_config_screen.dart';
import 'package:himi_syncwatch/services/danmaku/danmaku_match_memory.dart';
import 'package:himi_syncwatch/services/player/anime4k/anime4k_catalog.dart';
import 'package:himi_syncwatch/services/player/anime4k/erika_upscaler_mapping.dart';
import 'package:himi_syncwatch/services/player/anime4k/anime4k_manager.dart';
import 'package:himi_syncwatch/services/player/brightness_curve.dart';
import 'package:himi_syncwatch/services/player/dynamic_brightness/dynamic_brightness_manager.dart';
import 'package:himi_syncwatch/services/player/dv_fel/dv_fel_manager.dart';
import 'package:himi_syncwatch/services/danmaku/danmaku_search_controller.dart';
import 'package:himi_syncwatch/services/danmaku/danmaku_server_pool.dart';
import 'package:himi_syncwatch/services/danmaku/danmaku_matcher.dart';
import 'package:himi_syncwatch/services/danmaku/danmaku_timeline.dart';
import 'package:himi_syncwatch/services/danmaku/dandanplay_client.dart';
import 'package:himi_syncwatch/utils/playback_gesture.dart';
import 'package:himi_syncwatch/utils/room_code.dart';
import 'package:himi_syncwatch/utils/segment_mark_rules.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';
import 'package:himi_syncwatch/core/transitions/crt_transition.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/room/room_share_dialog.dart';
import 'package:himi_syncwatch/widgets/tv/tv_back_confirm.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/screens/player/room_resource_search.dart';
import 'package:himi_syncwatch/screens/player/player_hotkey.dart';
import 'package:himi_syncwatch/screens/player/player_orientation.dart';
import 'package:himi_syncwatch/screens/player/player_platform.dart';
import 'package:himi_syncwatch/screens/player/track_initial_selection.dart';
import 'package:himi_syncwatch/screens/player/widgets/display_adjust_panel.dart';
import 'package:himi_syncwatch/screens/player/widgets/danmaku_overlay.dart';
import 'package:himi_syncwatch/screens/player/widgets/episode_select_panel.dart';
import 'package:himi_syncwatch/screens/player/widgets/glass_slider_theme.dart';
import 'package:himi_syncwatch/screens/player/widgets/subtitle_menu_panel.dart';
import 'package:himi_syncwatch/screens/player/widgets/audio_track_menu_panel.dart';
import 'package:himi_syncwatch/screens/player/widgets/version_menu_panel.dart';
import 'package:himi_syncwatch/services/debug/debug_metrics_collector.dart';
import 'package:himi_syncwatch/services/debug/debug_metrics_source.dart';
import 'package:himi_syncwatch/services/debug/erika_debug_source.dart';
import 'package:himi_syncwatch/widgets/debug/playback_debug_panel.dart';
import 'package:himi_syncwatch/screens/player/widgets/fvp_surface_view.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_kernel_panel.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_top_bar.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_bottom_row.dart';
import 'package:himi_syncwatch/screens/player/player_lifecycle_policy.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_clock.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_lock_button.dart';
import 'package:himi_syncwatch/screens/player/widgets/speed_menu_panel.dart';
import 'package:himi_syncwatch/screens/player/widgets/segment_mark_panel.dart';
import 'package:himi_syncwatch/screens/player/controls_auto_hide.dart';
import 'package:himi_syncwatch/screens/player/widgets/selector_side_panel.dart';
import 'package:himi_syncwatch/screens/player/widgets/seek_time_labels.dart';
import 'package:himi_syncwatch/screens/player/widgets/subtitle_style_panel.dart';
import 'package:himi_syncwatch/screens/player/widgets/video_gesture_layer.dart';
import 'package:himi_syncwatch/screens/player/widgets/letterbox_bars_cover.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_control_curtain.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_entrance_transition.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_glass_tiers.dart';
import 'package:himi_syncwatch/screens/player/widgets/player_seek_bar_fx.dart';
import 'package:himi_syncwatch/screens/player/player_lock_controller.dart';
import 'package:himi_syncwatch/services/subtitle_delay_file.dart';
import 'package:himi_syncwatch/services/subtitle_style_store.dart';
import 'package:himi_syncwatch/services/manual_segment_store.dart';
import 'package:himi_syncwatch/services/media_segment_resolver.dart';
import 'package:himi_syncwatch/services/segment_skip_controller.dart';
import 'package:path_provider/path_provider.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:himi_syncwatch/services/count_retry.dart';
import 'package:himi_syncwatch/services/log_service.dart';
import 'package:himi_syncwatch/services/mdk_log_parser.dart';
import 'package:himi_syncwatch/services/playback_diagnostics.dart';
import 'package:himi_syncwatch/services/player/native/native_player_command.dart';
import 'package:himi_syncwatch/services/player/native/native_player_state.dart';
import 'package:himi_syncwatch/services/player/native/native_player_theme.dart';
import 'package:himi_syncwatch/services/qr_export_service.dart';
import 'package:himi_syncwatch/services/render_storm_detector.dart';
import 'package:himi_syncwatch/services/rtm/room_info_codec.dart';
import 'package:himi_syncwatch/services/switch_volume_guard.dart';
import 'package:himi_syncwatch/services/video_avfilter_policy.dart';
import 'package:himi_syncwatch/services/window_fullscreen_service.dart';
import 'package:himi_syncwatch/screens/shell/shell_side_drawer.dart'
    show kShellDesktopBreakpoint;
import 'package:window_manager/window_manager.dart';
import 'package:himi_syncwatch/widgets/app_toast.dart';
import 'package:himi_syncwatch/widgets/media_badge_row.dart';
import 'package:himi_syncwatch/widgets/video_info_sheet.dart';
import 'package:himi_syncwatch/services/player/media_info_summary.dart';
import '../../core/ui_tokens.dart';

/// 兼容 re-export：既有测试/调用方从 player_screen 导入 [EpisodeInfo]。
export 'package:himi_syncwatch/models/episode_info.dart' show EpisodeInfo;

/// 播放器默认音量（0-1）：进入播放器即为 80%。
const kPlayerDefaultVolume = 0.8;

/// 播放器默认亮度（0-1）：进入播放器即为 80%。
const kPlayerDefaultBrightness = 0.8;

class PlayerScreen extends ConsumerStatefulWidget {
  final String itemId;
  final String? roomCode;
  final String? mediaSourceId;
  final bool isHost;
  final String audienceName;

  /// 来源服务器本地配置 id（跨服务器播放）；null = 当前激活服务器。
  final String? serverId;

  /// 标题艺术字图 URL（详情页传入的 Logo 图）；null/房间模式不显示。
  final String? logoUrl;

  /// 起播位置（毫秒；详情页「继续观看」传入，首次加载 seek 到此）。
  final int startMs;

  /// 弹幕错源排除线索：作品年份（Emby ProductionYear）；null = 未知，年份降权。
  final int? year;

  /// 弹幕错源排除线索：内容类型（'movie' / 'series'）；null = 未知，不按类型排除。
  final String? kind;

  /// 弹幕错源排除线索：是否为动画（Emby 类型含「动画」）；用于排除真人剧类候选。
  final bool isAnimation;

  /// 手动片头/片尾仓库（测试注入）。null = 使用本地文件存储。
  final ManualSegmentRepository? manualSegmentRepository;

  const PlayerScreen({
    super.key,
    required this.itemId,
    this.roomCode,
    this.mediaSourceId,
    this.isHost = false,
    this.audienceName = '',
    this.serverId,
    this.logoUrl,
    this.startMs = 0,
    this.year,
    this.kind,
    this.isAnimation = false,
    this.manualSegmentRepository,
  });

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();

  /// 焦点 [candidate] 是否位于 [root] 子树内（含 root 自身）。
  /// 控制条卸载前据此判断是否回落热键层，防止焦点悬空（方向键"选不到"）。
  @visibleForTesting
  static bool focusWithin(FocusNode root, FocusNode? candidate) =>
      candidate != null &&
      (candidate == root || candidate.ancestors.contains(root));

  /// 控制条自动隐藏时长（5 秒无操作后隐藏全部控件，含选择器面板）。
  static const Duration controlsAutoHideAfter = Duration(seconds: 5);

  /// 播完自动下一集位置兜底的 seek 冷却：seek 完成后此窗口内忽略
  /// 结尾位置判定（防拖进度条/seek 后 position 短暂停在结尾被误判）。
  static const Duration autoNextSeekCooldown = Duration(seconds: 3);

  /// 右侧选择器面板宽度：随屏宽自适应（0.42×屏宽，钳在 260~320），
  /// 保证滑杆有足够横向行程（字幕样式/弹幕调节等共用）。
  @visibleForTesting
  static double selectorPanelWidth(double screenWidth) =>
      (screenWidth * 0.42).clamp(260.0, 320.0);

  /// 选择器面板几何（top/bottom/right）：常规面板避开顶栏与底部控制条；
  /// 选集面板（[fullBleed]）上下右三边贴边铺满（v1.1.175）。
  @visibleForTesting
  static ({double top, double bottom, double right}) selectorPanelBox({
    required bool fullBleed,
    required double safeTop,
    required double safeBottom,
  }) =>
      fullBleed
          ? (top: 0.0, bottom: 0.0, right: 0.0)
          : (
              top: safeTop + 48,
              // 116 = 桌面/TV 控制条高度（110）+ 6px 余量；叠加安全区
              //（手机手势条会抬高控制条，控制条高 110+inset）
              bottom: 116 + safeBottom,
              right: 12,
            );

  /// 设置 → 弹幕时间轴配置（纯映射，供测试）。
  @visibleForTesting
  static DanmakuTimelineConfig danmakuTimelineConfig(AppSettings s) =>
      DanmakuTimelineConfig(
        scrollRows: s.danmakuScrollRows,
        topRows: s.danmakuTopRows,
        bottomRows: s.danmakuBottomRows,
        blockTop: s.danmakuBlockTop,
        blockBottom: s.danmakuBlockBottom,
        blockWords: s.danmakuBlockWords
            .split(',')
            .map((w) => w.trim())
            .where((w) => w.isNotEmpty)
            .toList(),
      );

  /// Emby 播放进度上报间隔（3 秒）。
  static const Duration playbackReportInterval = Duration(seconds: 3);

  /// 弹幕候选尝试上限（619）。
  ///
  /// `search/episodes` 可能返回**上百个**候选（实测某番剧 105 个），
  /// `_tryDanmakuCandidates` 是**串行**逐个 fetch——不设上限时最坏
  /// 105 × 1s ≈ 105 秒才出弹幕。`DanmakuCandidateSelector.ordered` 已按
  /// 「集号命中优先 + 同年优先 + match 组优先」排序，前 12 个覆盖绝大
  /// 多数命中场景；超出即放弃（宁可不显示也不无限等待）。
  static const int maxDanmakuCandidates = 12;

  /// 字幕样式属性写入门控（纯逻辑，可单测）：
  /// - 未挂载（页面已销毁）
  /// - 引擎热切换/内容路由重建中（`_player` 可能仍指向已释放的旧引擎）
  /// 以上任一成立即禁止写入原生播放器（Windows 拖字幕滑杆闪退根因）。
  @visibleForTesting
  static bool canWriteSubtitleStyle({
    required bool mounted,
    required bool switchingEngine,
  }) =>
      mounted && !switchingEngine;

  /// 700：选集面板只显示**当前集所在季**（飞牛/Emby 通用·拍板）——
  /// 返回面板显示用的全量下标列表（切换语义不变；未开播 → 全量）。
  @visibleForTesting
  static List<int> panelEpisodeIndexes(
      List<EpisodeInfo> episodes, int currentIndex) {
    if (currentIndex < 0 || currentIndex >= episodes.length) {
      return [for (var i = 0; i < episodes.length; i++) i];
    }
    final season = episodes[currentIndex].season;
    return [
      for (var i = 0; i < episodes.length; i++)
        if (episodes[i].season == season) i,
    ];
  }

  /// 字幕样式属性写入序列（纯逻辑，可单测）。
  ///
  /// MDK 的 `subtitle.margin.y` 在字幕垂直居中时无效；PGS 等位图字幕
  /// 部分资源会被按居中处理，导致只能缩放不能移动。位图且走 MDK 时先
  /// 强制底部对齐，再写位置/缩放，使位置滑杆生效。
  @visibleForTesting
  static List<({String name, String value})> subtitleStyleWrites({
    required bool forceBitmapBottom,
    required double scale,
    required int marginY,
  }) =>
      [
        if (forceBitmapBottom) (name: 'subtitle.alignment.y', value: '1'),
        (name: 'subtitle.scale', value: scale.toStringAsFixed(2)),
        (name: 'subtitle.margin.y', value: '$marginY'),
      ];

  /// 字幕延迟是否走「重写文件」慢路径（纯逻辑，可单测）。
  ///
  /// 766：引擎级延迟已全覆盖——MPV `sub-delay`（620）/ MDK
  /// `subtitle.delay`（694）/ Erika `setSubtitleDelay`（0.3.9），
  /// 三者皆「立即生效、位图字幕有效、零网络、不动 ASS 相对时序」。
  /// 重写文件（SubtitleShifter + sub-add）仅作**未来无等价属性引擎**的兜底；
  /// 返回 false 时 [_maybeApplySubtitleDelay] / [_restoreActiveSubtitleSource]
  /// 直接短路。
  ///
  /// 【766 顺带修复】该判据之前缺失：`_maybeApplySubtitleDelay` 在
  /// `_autoSelectDefaultTracks` / `_restoreSubtitleStyleForContent` /
  /// `_loadLocalSubtitle` 三个调用点没做引擎分流，MPV/MDK 存延迟 ≠0
  /// 进内容/切轨时会「原生属性 + 重写轨」**双重偏移**（延迟翻倍）。
  @visibleForTesting
  static bool subtitleDelayViaFileRewrite(PlayerEngine engine) =>
      engine != PlayerEngine.mpv &&
      engine != PlayerEngine.mdk &&
      engine != PlayerEngine.erika;

  /// 轮询等待 [ready] 为 true（超时返回 false）。
  @visibleForTesting
  static Future<bool> waitUntil(
    bool Function() ready, {
    Duration timeout = const Duration(seconds: 2),
    Duration pollMs = const Duration(milliseconds: 50),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (ready()) return true;
      await Future<void>.delayed(pollMs);
    }
    return ready();
  }

  /// 视频尺寸解析（与 fvp _setVideoSize 同规则）：
  /// 宽高无效（<=0，如 probesize 未解析出）→ null；
  /// par 归一化高度；rotation 90/270 时交换宽高。
  @visibleForTesting
  static Size? resolveVideoSize({
    required int width,
    required int height,
    double par = 1.0,
    int rotation = 0,
  }) {
    if (width <= 0 || height <= 0) return null;
    final h = (height / (par > 0 ? par : 1.0)).round();
    if (rotation % 180 == 90) {
      return Size(h.toDouble(), width.toDouble());
    }
    return Size(width.toDouble(), h.toDouble());
  }

  /// SurfaceView 是否需要两阶段重建（见 [_remountSurfaceView]）：
  /// 仅分辨率变化时 true。
  ///
  /// 同尺寸切集恒 false（v1.1.82 根修）：切集拆建 view 会让 mdk
  /// renderer 在重建的 EGL 上下文上渲 1 帧后永久丢帧，画面定格、
  /// 音频进度正常。texture/tunnel 档与首播（oldSize 为 null）不涉及
  /// platform view 拆建，同样 false。
  @visibleForTesting
  static bool surfaceViewNeedsRemount({
    required String output,
    required Size? oldSize,
    required Size? newSize,
  }) =>
      AppSettings.isSurfaceViewMode(output) &&
      oldSize != null &&
      newSize != null &&
      oldSize != newSize;

  /// SurfaceView 视图是否以直写（解码器直写 ANativeWindow）参数构建：
  /// - 手动选择直写档（surfaceViewDirect）恒 true；
  /// - EGL 故障设备（[eglFault]，eglChooseConfig 3004）恒直写绕开坏 GL。
  ///
  /// v1.2.14：视图构建（`tunnel` 参数）与渲染兜底（定时 renderVideo()
  /// 补充推进）共用本判定，单一来源防漂移——v1.2.11 新增 surfaceViewDirect
  /// 档时曾漏改兜底条件（写死 `output == 'surfaceView'`），10-bit 内容
  /// 走该档后失去兜底，起播竞态下 mdk renderer 永久丢帧、画面定格。
  @visibleForTesting
  static bool surfaceViewDirectWrite({
    required bool usesSurfaceView,
    required bool surfaceViewDirect,
    required bool eglFault,
  }) =>
      usesSurfaceView && (surfaceViewDirect || eglFault);

  /// 会话级 EGL 自愈触发判定（v1.2.14）：仅「进入本次播放会话后新出现」
  /// 的故障才触发自愈。
  ///
  /// 会话开始前已置位（[faultAtSessionStart]，持久标记设备）说明视图已按
  /// 直写参数构建，无需自愈；旧行为会在首条 mdk 日志（任意级别）到达时
  /// 误触发一次两阶段重建，制造「迟到 surface + 上下文重建 → mdk renderer
  /// 永久丢帧」竞态（偶发起播画面定格根因）。
  @visibleForTesting
  static bool shouldTriggerEglHeal({
    required bool fault,
    required bool handled,
    required bool faultAtSessionStart,
  }) =>
      fault && !handled && !faultAtSessionStart;

  /// 进入播放器的初始控制条设置：
  /// - 全模式启动自动隐藏计时（此前初进无人调 `_resetHideTimer`，控件
  ///   永不自动隐藏——非 TV 模式同样需要"播放中 5 秒隐藏"）；
  /// - TV 且控件可见：postFrame 落焦 seek 滑杆。热键层 autofocus 会先把
  ///   焦点抢到无描边的裸 Focus 节点（屏幕无焦点环），而 `_showControlsForTv`
  ///   的落焦只挂在"隐藏→显示"翻转分支、初进不经过——故此处补落焦，
  ///   落点与"调出控件"完全一致。
  /// - 守卫重试：控制条仅在 `_isPlayerReady` 后构建（首帧滑杆未挂树、
  ///   seekNode.context 为 null），未附着时逐帧重试直到控件出现；
  ///   [shouldRetry] 返回 false（页面已销毁/控件已隐藏）或达到
  ///   [maxAttempts] 上限即放弃。
  @visibleForTesting
  static void scheduleInitialControlsSetup({
    required bool tvMode,
    required bool controlsVisible,
    required FocusNode seekNode,
    required VoidCallback onStartHideTimer,
    bool Function()? shouldRetry,
    int maxAttempts = 600,
  }) {
    onStartHideTimer();
    if (!tvMode || !controlsVisible) return;
    var attempts = 0;
    void attempt() {
      if (seekNode.context != null) {
        seekNode.requestFocus();
        return;
      }
      attempts++;
      if (attempts >= maxAttempts) return;
      if (shouldRetry != null && !shouldRetry()) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => attempt());
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => attempt());
  }

  /// 控制条横竖屏切换按钮是否显示：移动端需要，TV 全程横屏无需旋转控制。
  @visibleForTesting
  static bool showRotateButton({
    required bool tvMode,
    required bool mobilePlatform,
  }) =>
      mobilePlatform && !tvMode;

  /// 旋转按钮图标：语义直白的「旋转屏幕」（原 screen_lock_* 是「锁定」
  /// 语义，用户看不懂），保持无底纯图标与字幕/音轨按钮一致。
  @visibleForTesting
  static IconData get rotateButtonIcon => Icons.screen_rotation_alt;

  /// 控制条顶部标题艺术字（Logo 图）是否显示：仅单人播放且有 logo，
  /// 房间联播不显示（房间模式不加 logo）。
  @visibleForTesting
  static bool showLogoInControls({
    required String? logoUrl,
    required bool isRoom,
  }) =>
      !isRoom && logoUrl != null && logoUrl.isNotEmpty;

  /// 合并解码器列表中的 image=N 属性（1.1.190 官方 setDecoders 方式）。
  ///
  /// mdk 官方方式：`setDecoders(["AMediaCodec:image=0"])` 属性内嵌在
  /// 解码器名中，创建时读取，不受 mdk 内部 `video.decoder=scale=WxH`
  /// 覆写影响（1.1.189 setProperty 方式被覆写导致实验无效）。
  @visibleForTesting
  static List<String> mergeDecoderListImage(
    List<String> decoders,
    String imageVal,
  ) =>
      DecodeModeService.withDecoderImage(decoders, imageVal);

  /// 合并解码器列表中的 low_latency=1 属性（1.1.192 实验）。
  ///
  /// AMediaCodec low_latency 改变硬解器内部 buffer 管理路径，
  /// A/B 验证 10-bit P010 4K60 簇状丢帧是否为 Qualcomm 硬解 bug。
  @visibleForTesting
  static List<String> mergeDecoderLowLatency(List<String> decoders) =>
      DecodeModeService.withDecoderLowLatency(decoders);

  /// 输出色彩空间（1.1.191，1.1.194 限 Android，1.1.198 归入 hdrGlWorkaround）：
  /// 恒 BT709（SDR）。
  ///
  /// Android + hdrGlWorkaround 开关（默认开启）时调用：Flutter 纹理恒
  /// SDR（fvp 文档），mdk 默认 auto 会为 HDR10 内容建 bt2020_pq 表面，
  /// 导致 SDR 面板发白 + HDR10 管线簇状丢帧 + 纹理黑屏（mdk-sdk#361，
  /// fvp#379 workaround）。关闭仅用于 A/B 实验。
  ///
  /// iOS：不调用 setColorSpace。Metal 上与 videoout.hdr=0 冲突导致
  /// HDR10 黑屏（1.1.194 修复），iOS 依赖 videoout.hdr=0 全局选项。
  @visibleForTesting
  static AdapterColorSpace outputColorSpace() => AdapterColorSpace.bt709;

  /// 非 DV HDR 的内容/设备状态 → 输出色彩空间（纯函数，便于单测映射）。
  ///
  /// 把播放器运行期状态（HDR/HLG/DV 判定、载体）映射到 [HdrOutputPolicy]；
  /// [dv] 为真时返回 null（DV 由 [dvOutputColorSpace] 单独处理）。
  /// 该策略默认生效，不受 `hdrGlWorkaround` 实验开关门控。
  @visibleForTesting
  static AdapterColorSpace? resolveHdrOutputColorSpace({
    required TargetPlatform platform,
    required bool dv,
    required bool hdr,
    required bool hlg,
    required bool surfaceView,
    required DisplayCapabilities display,
  }) {
    if (dv) return null;
    return HdrOutputPolicy.resolve(
      platform: platform,
      isHdr10: hdr && !hlg,
      isHlg: hlg,
      display: display,
      channelCanCarryHdr: surfaceView,
    );
  }

  /// Dolby Vision 内容输出色彩空间策略（纯函数，便于单测）。
  ///
  /// 【697 修正过时描述】原文写「DV 内容恒走 mdk」——那是 681 引擎收敛
  /// 前的路由逻辑，现已不存在：安卓手机 / 鸿蒙 / Windows 都只有 MPV。
  /// 本方法现在只被 **MDK 适配器**（安卓 TV 可选内核）调用；
  /// MPV 引擎的 DV 走 `mpv_player_adapter` 的 `dvContent` 分支
  /// （`gpu-next` 内置 libplacebo 消费 DV 元数据做动态映射）。
  ///
  /// 输出目标由 `Player.set(ColorSpace)` 决定；全局 `videoout.hdr` 恒 0
  /// （=0 时不覆盖 set），故本策略生效。
  ///
  /// - Android：显示支持 HDR10 → HDR10 直通（BT2100_PQ）；否则 SDR
  ///   tone map（BT709，避免 SDR 面板发白）。
  /// - Windows：写死 d3d11 HDR10（BT2100_PQ）。
  /// - iOS：返回 null（不调用 setColorSpace）——Metal 上与 videoout.hdr=0
  ///   冲突会 HDR10 黑屏（1.1.194），依赖全局选项恒 SDR tone map。
  /// - web / 其余：SDR（BT709）。
  static AdapterColorSpace? dvOutputColorSpace({
    required TargetPlatform platform,
    required DisplayCapabilities display,
  }) {
    switch (platform) {
      case TargetPlatform.android:
        return display.supportsHdr10
            ? AdapterColorSpace.bt2100PQ
            : AdapterColorSpace.bt709;
      case TargetPlatform.windows:
        return AdapterColorSpace.bt2100PQ;
      case TargetPlatform.iOS:
        return null;
      default:
        return AdapterColorSpace.bt709;
    }
  }

  /// 顶栏解码模式胶囊是否显示：仅非 TV（TV 的解码胶囊在底栏引擎控件左侧）。
  @visibleForTesting
  /// 解码胶囊显隐：仅 MPV（694：MDK 硬编码硬解无档位；Erika 无直写档）。
  /// TV 挂底栏、手机挂顶栏，两侧同此判据。
  static bool showDecodeButton(
          {required bool tvMode, required PlayerEngine engine}) =>
      !tvMode && engine == PlayerEngine.mpv;

  /// 位图字幕编码判定（Emby codec 名，大小写不敏感）：PGS/VobSub/DVB。
  /// 位图字幕无法像文本字幕那样被重设样式/缩放/位置。
  @visibleForTesting
  static bool isBitmapSubtitleCodec(String codec) {
    final c = codec.toLowerCase();
    return c.contains('pgs') ||
        c.contains('hdmv') ||
        c.contains('dvdsub') ||
        c.contains('dvbsub') ||
        c.contains('vobsub') ||
        c.contains('dvd_sub') ||
        c.contains('dvb_sub');
  }

  /// 弹幕列表 → Erika 原生弹幕 JSON：`[{time, content, type, color}]`。
  @visibleForTesting
  static String danmakuJsonFor(List<DanmakuComment> comments) {
    return jsonEncode(<Map<String, Object>>[
      for (final c in comments)
        {
          'time': c.time,
          'content': c.text,
          'type': switch (c.mode) {
            DanmakuMode.scroll => 'scroll',
            DanmakuMode.top => 'top',
            DanmakuMode.bottom => 'bottom',
          },
          'color': '#${(c.color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
        }
    ]);
  }

  /// 「显示调节」入口位置：TV 在底部控制条（弹幕与字幕之间），非 TV 在顶栏。
  @visibleForTesting
  static bool showTopSubtitleStyleButton({required bool tvMode}) => !tvMode;

  /// 顶栏左上角返回按钮是否显示（642）。
  ///
  /// TV 模式隐藏：遥控返回键已完整覆盖退出语义（`TvBackConfirm` 首按提示、
  /// 2 秒内二按确认 → `_confirmLeaveRoom`），顶栏左侧让给系统时钟/标题，
  /// 观感更沉浸。手机/桌面保持显示（触摸设备无硬件返回键）。
  ///
  /// 安卓原生控制层（MPV + surface 时接管全屏 UI）在
  /// `NativePlayerScreenView.applyLayoutMode` 里同条件隐藏。
  @visibleForTesting
  static bool showTopBarBackButton({required bool tvMode}) => !tvMode;

  /// 顶栏内是否渲染网速文字（642）。
  ///
  /// TV 为 false：网速移到**最右侧**（原系统时钟的位置），由播放页单独
  /// 定位渲染。非 TV 仍在顶栏 Row 尾部（网速 → 倍速 → 内核 …）。
  @visibleForTesting
  static bool showTopBarNetworkSpeed({required bool tvMode}) => !tvMode;

  /// 顶栏标题是否显示（589）。
  ///
  /// 手机竖屏**一律不显示**：竖屏可用宽窄，标题会被右侧尾簇（网速/倍速/
  /// 内核/字幕样式/解码/画面比例/转屏）压成「…」，极端情况把尾簇挤出屏外。
  /// 横屏手机有足够宽度、TV/桌面全宽，均保留标题。
  ///
  /// 安卓/鸿蒙原生控制层早已按「竖屏隐藏标题」实现（`portrait` 判定），
  /// 此处补齐 Flutter（MDK / Erika / MPV 三个播放器共用本页）。
  @visibleForTesting
  static bool showTopBarTitle({
    required bool portrait,
    required bool mobilePlatform,
  }) =>
      !(portrait && mobilePlatform);

  /// 在线人数解析（591，纯函数供测试）。
  ///
  /// RTM presence 尚未同步时会返回 0，直接采用会覆盖「自己至少占 1 个」的
  /// 初始值（真机回归「资源面板在线人数显示 0」）。规则：
  /// - [rtmCount] > 0 → 采用 RTM 权威值；
  /// - [rtmCount] <= 0 → 保留 [current]，且至少为 1（房间里至少有自己）。
  @visibleForTesting
  static int resolveOnlineCount({required int current, required int rtmCount}) {
    if (rtmCount > 0) return rtmCount;
    return current > 0 ? current : 1;
  }

  @visibleForTesting
  static bool showBottomDisplayAdjustButton({required bool tvMode}) => tvMode;

  /// 播完自动下一集的位置兜底判定（纯函数，供测试）。
  ///
  /// 766：三引擎现均自会上报 end 位（mdk `MediaStatus.end` / mpv
  /// `eof-reached` / Erika 0.3.1+ `ended` 事件）→ 兜底默认恒不触发，
  /// 仅作**未来不上报 end 的引擎**的后备；走兜底会把「拖进度条到结尾
  /// 窗口」误判为播完直接切集（v1.1.238 回归）。
  /// - [engineEmitsEnd]：引擎自身会上报 end → 兜底恒不触发；
  /// - [seekCooldownActive]：seek 完成后冷却期内不触发；
  /// - 正在播放且位置进入结尾窗口（距时长 ≤500ms）才触发。
  @visibleForTesting
  static bool shouldAutoNextEpisode({
    required int positionMs,
    required int durationMs,
    required bool playing,
    bool engineEmitsEnd = false,
    bool seekCooldownActive = false,
  }) {
    if (engineEmitsEnd || seekCooldownActive) return false;
    if (!playing || durationMs <= 0) return false;
    // 698 N62 三重防误判（「播到中途自动跳下一集」根治）：
    // ① duration 合理（>5s——元数据 0/1s 异常不触发）
    if (durationMs < 5000) return false;
    // ② 尾部窗口判定（≥ duration-500）
    if (positionMs < durationMs - 500) return false;
    // ③ 位置突变过滤：从 <80% 直接跳 ≥99% 视为 seek/异常不触发
    //（由调用方传 prevPositionMs 时校验——见 _autoNextTick）。
    return true;
  }

  /// 710：eof 判「自然播完可跳集」的硬判据（纯函数，供测试）。
  ///
  /// 背景（真机 12:04:23 现场）：暂停在片尾附近 + 长时间断流，mpv
  /// `eof-reached` 翻真 → [EofPolicy] 只看位置就判 finish → 自动跳
  /// 下一集（用户主诉「突然自动跳下一集」）。三道判据：
  ///
  /// 1. **必须正在播放**——暂停中的 eof 一律不采信（断流/挂起假 EOF，
  ///    不跳集也不动画面）；
  /// 2. **时长已知时位置必须真到片尾**（≥ duration-2s）——在播但位置
  ///    远离片尾的 finish = 中途断流假 EOF → 转恢复重载，不跳集；
  /// 3. 时长未知（duration≤0）且在播 → 无法验位置，按播完处理（否则
  ///    真播完会永远定格不前进）。
  @visibleForTesting
  static bool shouldAdvanceOnEof({
    required int positionMs,
    required int durationMs,
    required bool playing,
  }) {
    if (!playing) return false;
    if (durationMs <= 0) return true;
    return positionMs >= durationMs - 2000;
  }

  /// 698 N62：位置突变检测（<80% → ≥99% 突跳 = seek/异常，不跳集）。
  static bool isPositionJumpSuspect(int prevMs, int curMs, int durationMs) {
    if (durationMs <= 0 || prevMs <= 0) return false;
    return prevMs < durationMs * 0.8 && curMs >= durationMs * 0.99;
  }

  /// 700（补充 B#4）：临近片尾是否预取下一集（纯函数，供测试）。
  ///
  /// 距时长 ≤30s 且确有下一集时提前解析下一集取流——点「下一集」/自动续播
  /// 零等待（尤其飞牛云盘直链需 `play_info` 网络解析，预取收益最大）。
  @visibleForTesting
  static bool shouldPrefetchNextEpisode({
    required int positionMs,
    required int durationMs,
    required bool hasNextEpisode,
  }) {
    if (!hasNextEpisode || durationMs <= 0) return false;
    return positionMs >= durationMs - 30000 && positionMs < durationMs;
  }

  /// 跳过片尾后是否直接进入下一集（纯函数，供测试）。
  @visibleForTesting
  static bool shouldAdvanceAfterOutroSkip({
    required bool hasEpisodeList,
    required int currentEpisodeIndex,
    required int episodeCount,
  }) =>
      hasEpisodeList &&
      currentEpisodeIndex >= 0 &&
      currentEpisodeIndex + 1 < episodeCount;

  /// 跳过片尾并退出时是否提示“所有剧集播放完毕”（剧集最后一集才提示）。
  @visibleForTesting
  static bool shouldShowSeriesFinishedAfterOutroSkip({
    required bool isSeries,
    required bool hasNextEpisode,
  }) =>
      isSeries && !hasNextEpisode;

  /// 前 3 秒不可设置片头（按视频播放位置判定）。
  @visibleForTesting
  static bool canSetIntroAt(int positionMs) =>
      positionMs >= SegmentSkipController.introGateMs;

  /// 片头提示是否仍需等待本次起播满 3 秒。
  @visibleForTesting
  static bool shouldDelayIntroPrompt({
    required int playbackElapsedMs,
    required bool insideIntro,
  }) =>
      insideIntro && playbackElapsedMs < SegmentSkipController.introGateMs;

  /// 切集/换源窗口内禁止片段提示：旧位置 + 新片段会误判片尾。
  @visibleForTesting
  static bool canEvaluateSkipPrompt({
    required bool suppressed,
    required bool switchingMedia,
  }) =>
      !suppressed && !switchingMedia;

  /// 已显示的跳过提示是否仍然有效：当前位置必须还在该片段内。
  ///
  /// 588：旧实现只在「命中新片段」时设置提示，**从不校验现有提示是否
  /// 还有效**——自然播过片尾、seek 离开片段、切集后旧胶囊仍然挂着，要等
  /// 8 秒计时器才消失（真机回归「已经跳下一集还显示跳过片尾」）。
  /// 现在每 tick 校验一次，离开片段立刻收起。
  @visibleForTesting
  static bool shouldKeepSkipPrompt(MediaSegment? segment, int positionMs) =>
      segment != null && segment.contains(positionMs);

  /// 是否自动执行片头/片尾跳过（总开关与自动开关同时开启且可控制播放）。
  @visibleForTesting
  static bool shouldAutoSkipSegment({
    required bool canControlPlayback,
    required bool skipEnabled,
    required bool autoSkipEnabled,
  }) =>
      canControlPlayback && skipEnabled && autoSkipEnabled;

  /// 已有手动标记时，手机长按也需要进入更新/清除确认。
  @visibleForTesting
  static bool hasExistingSegmentMark(int? existingMs) => existingMs != null;

  /// 引擎 end 事件是否可信（纯函数，供测试）：mdk keyframe seek 窗口
  /// 会误报 `MediaStatus.end` 位（v1.1.239 修复不彻底，拖进度条仍切
  /// 集）——真实播完时 position≈duration，误报时位置仍远离结尾。
  /// - [seekInProgress]：seek/拖动进行中 position 未回读，忽略；
  /// - 时长未就绪无法校验 → 视作误报；
  /// - 距结尾 >1s 的 end → 引擎误报。
  @visibleForTesting
  static bool shouldHandleEngineEnd({
    required bool seekInProgress,
    required int positionMs,
    required int durationMs,
  }) {
    if (seekInProgress) return false;
    if (durationMs <= 0) return false;
    return positionMs >= durationMs - 1000;
  }

  /// 观众收到携带 playUrl 的同步消息时是否应触发起播（纯函数，供测试）。
  ///
  /// 房主 `join` 处理会先发带 playUrl 的 roomInfo、再发同 URL 的 syncPlay，
  /// 流为空时 `requestRoomInfo` 响应还会再带一次；这些消息都会命中观众侧
  /// 起播入口。同一 URL 若被并发/连续触发，会各自执行
  /// `media=`/`prepare()`/`_ensureTexture()`（HDR 时还双重重建引擎）→ 竞态
  /// 黑屏。因此：
  /// - 空 URL → 否；
  /// - 与当前播放 URL 相同 → 否（去重）；
  /// - 与在飞 URL 相同 → 否（并发单飞）；
  /// - 否则 → 是。
  @visibleForTesting
  static bool shouldStartAudiencePlay({
    required String playUrl,
    required String currentPlayUrl,
    required String? inFlightPlayUrl,
  }) {
    if (playUrl.isEmpty) return false;
    if (playUrl == currentPlayUrl) return false;
    if (inFlightPlayUrl != null && playUrl == inFlightPlayUrl) return false;
    return true;
  }

  /// 加载转圈遮罩可见性（纯函数，供测试）：切源中恒显；播放器已就绪
  /// 但 `duration==0` 仅在**首次起播前**强制显（首帧未出）。加载期间强制
  /// 显示顶栏与底栏控件——黑屏转圈时用户仍可点返回退出。
  /// v1.2.24：首播后重载偶发「loaded 但 duration 暂报 0」，旧条件会把
  /// 控件再强留屏上且叠着刚重建的视频层，用户感知为「控件自己冒出来且
  /// 显示不完整」；重载期间本来就有 switchingMedia 兜底。
  @visibleForTesting
  static bool isLoadingMaskVisible({
    required bool switchingMedia,
    required int durationMs,
    required bool playerReady,
    required bool startedOnce,
  }) =>
      switchingMedia || (durationMs == 0 && playerReady && !startedOnce);

  /// 首帧加载转圈是否显示（纯函数，供测试）。
  ///
  /// 仅限「播放器就绪、时长未知、尚未起播、位置为 0、且未处于播放态」。
  /// 转码/直播流可能永远报不出 duration；一旦位置推进或进入 playing，
  /// 必须隐藏转圈，否则视频在播但遮罩永久停留。
  @visibleForTesting
  static bool shouldShowInitialLoadingSpinner({
    required int durationMs,
    required int positionMs,
    required bool playerReady,
    required bool startedOnce,
    required bool playing,
  }) =>
      playerReady &&
      durationMs == 0 &&
      !startedOnce &&
      positionMs == 0 &&
      !playing;

  /// 加载指示器统一规则（586，三端共用语义）。
  ///
  /// 首帧未出 **或** 正在缓冲 → 显示。Flutter 自绘转圈直接调本谓词；
  /// 安卓/鸿蒙读快照的 `showLoading`，该字段由
  /// `MpvPlayerAdapter._buildNativePlayerState` 按同一语义**每次推送现算**
  /// （587 修复：它曾随低频 extras 下发 → 视频在播还一直转圈）。
  static bool shouldShowLoadingSpinner({
    required int durationMs,
    required int positionMs,
    required bool playerReady,
    required bool startedOnce,
    required bool playing,
    required bool buffering,
  }) =>
      buffering ||
      shouldShowInitialLoadingSpinner(
        durationMs: durationMs,
        positionMs: positionMs,
        playerReady: playerReady,
        startedOnce: startedOnce,
        playing: playing,
      );

  /// 700（补充 B#5）：加载状态文案——区分「起播中」（首次起流、数据未到）
  /// 与「缓冲中」（播放中掉速），减少「假卡」观感。null = 不显示文案。
  @visibleForTesting
  static String? loadingLabel({
    required bool startedOnce,
    required bool buffering,
  }) {
    if (buffering && startedOnce) return '缓冲中…';
    if (!startedOnce) return '起播中…';
    return null;
  }

  /// 有效时长：播放器优先，拿不到时回退 Emby 元数据。
  @visibleForTesting
  static int effectiveDurationMs({
    required int playerMs,
    required int fallbackMs,
  }) {
    if (playerMs > 0) return playerMs;
    return fallbackMs > 0 ? fallbackMs : 0;
  }

  /// 手机版判定：移动端平台且非 TV（控制条布局分支）。
  @visibleForTesting
  static bool isMobilePhoneControls({
    required bool tvMode,
    required bool mobilePlatform,
  }) =>
      mobilePlatform && !tvMode;

  /// 该命令是否属于「播放控制」（房间观众一律拒绝）。
  ///
  /// 622：房间模式下非房主不得控制播放/暂停、切集、换资源、拖进度、换内核、
  /// 改倍速、分享房间。**本地设备类**命令（音量/退出/面板开关/折叠浏览/
  /// 搜索/调试）不受限——它们不影响房间同步。
  ///
  /// 这是**最后一道防线**：即使原生按钮层漏了 `canControl` 守卫，命令到
  /// 这里也会被拦下。
  @visibleForTesting
  static bool isPlaybackControlCommand(NativePlayerCommand command) =>
      switch (command) {
        TogglePlay() => true,
        SeekTo() => true,
        SeekRelative() => true,
        SelectEpisode() => true,
        SelectVersion() => true,
        RemoveResourceEpisode() => true,
        SetSpeed() => true,
        SwitchEngine() => true,
        ShareRoom() => true,
        _ => false,
      };

  /// 顶栏倍速键是否显示：仅手机本地单人（房间模式由房主节奏接管，
  /// 转屏键见 [showRotateButton] 复用同一手机判定）。
  @visibleForTesting
  static bool showTopSpeedButton({
    required bool tvMode,
    required bool mobilePlatform,
    required bool isRoom,
  }) =>
      !isRoom &&
      isMobilePhoneControls(tvMode: tvMode, mobilePlatform: mobilePlatform);

  /// 底栏倍速键是否显示：TV / 桌面本地单人（手机已移至顶栏）。
  @visibleForTesting
  static bool showBottomSpeedButton({
    required bool tvMode,
    required bool mobilePlatform,
    required bool isRoom,
  }) =>
      !isRoom &&
      !isMobilePhoneControls(tvMode: tvMode, mobilePlatform: mobilePlatform);

  /// 长按视频区临时倍速倍率（手机版）。
  static const double speedBoostMultiplier = 2.0;

  /// 左缘锁按钮是否显示：TV 模式无锁（遥控器语义下不提供锁定）。
  @visibleForTesting
  static bool showLockButton({required bool tvMode}) => !tvMode;

  /// 顶栏左上角影视信息：电影 = 片名；剧集 = `剧名 – S01E02`
  ///（剧名为空回退片名，直链播放等无元数据场景由调用方判空不渲染）。
  @visibleForTesting
  static String formatMediaTitle(EpisodeInfo info) {
    if (info.isMovie || info.seriesName.isEmpty) return info.name;
    return '${info.seriesName} – ${episodeCode(info.season, info.number)}';
  }

  /// 637：解析观众从 roomInfo 起播时应使用的集索引。
  ///
  /// 优先用房主显式下发的 `episodeIndex`；旧版房主不带该字段时，按
  /// `itemId` / `mediaItemId` 在已构建的列表里反查兜底。
  /// 都找不到返回 null（`_playFromUrl` 会保持 `_currentEpisodeIndex`
  /// 不变，标题可能为空，但不至于错位）。
  @visibleForTesting
  static int? resolveRoomInfoEpisodeIndex({
    required int? explicitIndex,
    required String? itemId,
    required String? mediaItemId,
    required List<EpisodeInfo> episodes,
  }) {
    if (explicitIndex != null &&
        explicitIndex >= 0 &&
        explicitIndex < episodes.length) {
      return explicitIndex;
    }
    final target = itemId ?? mediaItemId;
    if (target == null || target.isEmpty) return null;
    final idx = episodes.indexWhere((e) => e.id == target);
    return idx >= 0 ? idx : null;
  }

  /// 按下标取影视信息标题：[index] 为负（初进未选定集）或越界时返回
  /// 空串。详情页开房 host 初进时 `_episodes` 已有数据而
  /// `_currentEpisodeIndex` 仍为 -1，直取 `_episodes[index]` 会
  /// RangeError 令整页白屏（v1.1.97 顶栏影视信息引入的回归）。
  @visibleForTesting
  static String mediaTitleAt(List<EpisodeInfo> episodes, int index) {
    if (index < 0 || index >= episodes.length) return '';
    return formatMediaTitle(episodes[index]);
  }

  /// S01E02 风格集编号（电影 season/number 为 0，不走此格式）。
  @visibleForTesting
  static String episodeCode(int season, int number) =>
      'S${season.toString().padLeft(2, '0')}'
      'E${number.toString().padLeft(2, '0')}';
}

enum _OrientationMode { portraitUp, landscapeLeft, landscapeRight }

class _ResourceItem {
  final String id;
  final String name;
  final int season;
  final int number;
  final String poster;
  final String seriesName;

  const _ResourceItem({
    required this.id,
    required this.name,
    this.season = 0,
    this.number = 0,
    this.poster = '',
    this.seriesName = '',
  });

  bool get isMovie => season == 0 && number == 0 && seriesName.isEmpty;
}

class _SeasonGroup {
  final int seasonNumber;
  final List<_ResourceItem> episodes;
  bool collapsed = true;

  _SeasonGroup({
    required this.seasonNumber,
    required this.episodes,
  });
}

class _ResourceGroup {
  final String name;
  final bool isMovie;
  final List<_SeasonGroup> seasons;
  bool collapsed = true;

  _ResourceGroup({
    required this.name,
    required this.isMovie,
    required this.seasons,
  });

  int get totalCount => seasons.fold(0, (sum, s) => sum + s.episodes.length);
}

class _PlayerScreenState extends ConsumerState<PlayerScreen>
    with WidgetsBindingObserver {
  static const _videoFitModes = [
    BoxFit.contain,
    BoxFit.cover,
    BoxFit.fill,
    BoxFit.none,
  ];
  static const _videoFitIcons = [
    Icons.fit_screen,
    Icons.fullscreen,
    Icons.zoom_out_map,
    Icons.aspect_ratio,
  ];
  static const _videoFitLabels = ['自适应', '裁剪', '铺满', '原始'];

  /// 播放器适配器（Phase 4 引擎热切换后重新赋值，非 final）。
  late PlayerAdapter _player;

  /// 当前播放引擎（内容路由重建后更新；起播恒 mdk）。
  PlayerEngine _currentEngine = PlayerEngine.mdk;

  Timer? _heartbeatTimer;
  Timer? _rateRestoreTimer;
  StreamSubscription? _rtmSubscription;
  bool _isHost = false;
  bool _showControls = true;

  /// 屏幕锁定状态机（会话态）：锁后屏蔽手势/热键，左缘锁钮两形态切换
  final PlayerLockController _lockController = PlayerLockController();

  /// 真实下载速度计（整机下行流量，播放时 ≈ 视频流速度）；
  /// 平台不支持/读取失败时保持 null，顶栏不渲染网速。
  NetworkSpeedMeter? _speedMeter;
  double? _networkSpeedBps;

  /// 上一次推送给原生顶栏的网速文本（变化才重推，避免每秒全量快照）。
  String? _lastNativeNetworkText;

  /// 695：媒体徽章 + 详情条目（进度条上方胶囊行 / 详情面板，仅非房间）。
  List<String> _mediaBadges = const [];

  /// 695：当前集 Emby 详情（徽章/详情面板主数据源——详情页同源字段）。
  MediaItem? _currentMediaItem;
  List<MediaInfoGroup> _mediaInfoGroups = const [];
  DateTime _lastBadgeRefresh = DateTime.fromMillisecondsSinceEpoch(0);

  /// 热键层焦点（PlayerHotkey 外部节点）：控制条隐藏后焦点回落于此，
  /// 遥控器方向键恢复 seek/唤出控制条语义
  final FocusNode _hotkeyFocusNode = FocusNode(debugLabel: 'PlayerHotkey');

  /// 控制条进度滑杆焦点：TV 唤出控制条后焦点落位点
  final FocusNode _controlsFocusNode =
      FocusNode(debugLabel: 'PlayerSeekSlider');

  /// 播放/暂停按钮焦点：滑杆按落键的定向落点（按钮行左侧组无法被
  /// 几何方向导航直达，由 PlayerHotkey 拦截滑杆 Down 转投此节点）
  final FocusNode _playPauseFocusNode =
      FocusNode(debugLabel: 'PlayerPlayPause');

  /// 下一集按钮焦点：左组尾——Right 跨满宽 Spacer 时由 PlayerHotkey
  /// 定向到字幕（几何导航会跳回上方滑杆）
  final FocusNode _nextEpisodeFocusNode =
      FocusNode(debugLabel: 'PlayerNextEpisode');

  /// 字幕按钮焦点：右组头——Left 跨回左组的定向落点
  final FocusNode _subtitleButtonFocusNode =
      FocusNode(debugLabel: 'PlayerSubtitleButton');

  /// 音轨/倍速按钮焦点（TV 打开选择器面板后原路返回的落点）
  final FocusNode _audioButtonFocusNode =
      FocusNode(debugLabel: 'PlayerAudioButton');
  final FocusNode _speedButtonFocusNode =
      FocusNode(debugLabel: 'PlayerSpeedButton');

  /// 选集按钮焦点（TV 打开选集面板后原路返回的落点）
  final FocusNode _episodeButtonFocusNode =
      FocusNode(debugLabel: 'PlayerEpisodeButton');

  /// 多版本切换按钮焦点（TV 打开版本面板后原路返回的落点）
  final FocusNode _versionButtonFocusNode =
      FocusNode(debugLabel: 'PlayerVersionButton');

  /// 选择器面板落焦节点：打开面板后显式 requestFocus 精确落到选中行
  /// （autofocus 在同级按钮已持焦时不抢占——这是"焦点进不了面板"的根因）
  final FocusNode _selectorFirstFocusNode =
      FocusNode(debugLabel: 'SelectorPanelFirstRow');

  /// 选择器面板根锚点（skipTraversal 不参与遍历）：控制条自动隐藏判定
  /// "焦点在菜单面板内"的依据（面板在 Stack 平级、不在控制条子树内）
  final FocusNode _selectorPanelRootFocusNode =
      FocusNode(debugLabel: 'SelectorPanelRoot');

  /// 打开选择器面板的按钮节点：面板关闭后焦点原路返回该按钮
  FocusNode? _selectorOpenerNode;

  /// 控制条根焦点（skipTraversal 不参与遍历）：自动隐藏判定"焦点是否
  /// 停留在控制条内"的依据
  final FocusNode _controlsRootFocusNode =
      FocusNode(debugLabel: 'PlayerControlsRoot');

  /// 顶栏根焦点（skipTraversal）：自动隐藏焦点判定根之一
  final FocusNode _topBarRootFocusNode =
      FocusNode(debugLabel: 'PlayerTopBarRoot');
  Duration _position = Duration.zero;
  final ValueNotifier<Duration> _positionNotifier =
      ValueNotifier(Duration.zero);
  Duration _duration = Duration.zero;
  final ValueNotifier<Duration> _durationNotifier =
      ValueNotifier(Duration.zero);

  /// Emby 元数据时长（播放器不报 duration 时的兜底）。
  int _fallbackDurationMs = 0;
  String? _myUserId;
  String? _rtmChannel;
  String? _rtmAppId;
  String? _hostUserId;

  /// 633：房主离线**延迟复核**定时器。
  ///
  /// RTM 网络抖动会短暂上报 `remoteTimeout`（房主其实还在），旧实现直接
  /// 弹「房间已解散」并在 1.5s 后 `popUntil` 弹回首页 → 真机「鸿蒙加入
  /// 房间几秒后自动退出」。三端（安卓/Windows/鸿蒙）共用同一判定逻辑。
  Timer? _hostOfflineTimer;

  double _volume = kPlayerDefaultVolume * 100;
  double _brightness = kPlayerDefaultBrightness;
  final ValueNotifier<double> _brightnessNotifier =
      ValueNotifier(kPlayerDefaultBrightness);
  final ValueNotifier<double> _volumeNotifier =
      ValueNotifier(kPlayerDefaultVolume * 100);
  bool _syncPaused = false;
  bool _isSyncing = false;
  int _playRequestId = 0;

  /// 观众播放单飞标记：当前正在执行的 [_playFromUrl] 的 URL。
  ///
  /// 观众可能对**同一 URL**并发收到多条触发消息（房主 join 路径先 roomInfo
  /// 后 syncPlay、流为空时 requestRoomInfo 响应等）。两条 `_playFromUrl`
  /// 并发会各自执行 `media=`/`prepare()`/`_ensureTexture()`，并在 HDR 场景
  /// 双重重建引擎 → EGL/纹理竞态黑屏。同 URL 在飞时丢弃后续调用。
  String? _inFlightPlayUrl;

  /// 跨设备时钟偏移估计（观众用）：消除房主/观众系统时钟差导致的
  /// 恒定进度偏差。房主不用（其 ts 即本机时钟）。
  final ClockOffsetEstimator _clockOffset = ClockOffsetEstimator();
  Timer? _clockPingTimer;

  /// 换源音量渐变（切集爆音修复）。
  final AudioFader _fader = AudioFader();

  /// 换源音量守卫（切集静音回归修复）：渐出前记录目标音量、
  /// 换源窗口内拒绝 player.volume 回写污染 UI 音量。
  final SwitchVolumeGuard _volGuard = SwitchVolumeGuard();

  /// 纹理通道实际创建时的档位（'texture'/'tunnel'）；
  /// 设置切换后据此决定是否重建纹理。
  String? _textureOutputApplied;

  /// 显示器真实输出分辨率（物理像素，Android 原生探测，播中不变）。
  /// 渲染尺寸夹紧目标：TV/盒子 UI 层常只报 1080p，须用 Display 真实
  /// 尺寸才能保住 4K 输出模式下的全分辨率扫描输出。
  /// null = 未取得/非 Android（回退 MediaQuery×dpr）。
  Size? _displayPhysical;

  /// 截帧取证结果（面板展示，null = 未截过）。
  String? _snapshotInfo;
  DateTime? _lastSnapshotAt;

  /// EGL 故障已处理（自动切 tunnel 自愈只做一次，防重入/防环）。
  bool _eglFaultHandled = false;

  /// 进入本次播放会话前 EGL 故障检测器是否已置位（v1.2.14 会话级守卫）：
  /// 持久标记设备上首条 mdk 日志（任意级别）即命中已置位检测器，旧逻辑
  /// 误触发一次自愈重建（迟到 surface + 上下文重建竞态 → renderer 永久
  /// 丢帧、起播偶发定格）。[_loadStream]/[_playFromUrl] 开播时快照。
  bool _eglFaultAtSessionStart = false;
  DateTime? _lastSeekTime;
  bool _showPanel = true;
  String _currentPlayUrl = '';
  String _currentToken = '';

  /// 控件自动隐藏：长时间无真实输入（焦点变更/按键/指针）后收起全部控件
  late final ControlsAutoHideController _autoHide;
  Timer? _positionTimer;
  Timer? _diagnosticTimer;
  Timer? _reportTimer;
  bool _isDraggingSlider = false;

  /// 13b：拖动进度条时的时间气泡是否在显示（放大跟随手指/鼠标，松开淡出）。
  bool _seekDragBubbleVisible = false;

  /// 13b：拖动中的目标值（毫秒；气泡位置/数值跟随手指）。
  double _seekDragValueMs = 0;

  /// seek 进行中守卫（v1.1.222）：MDK 关键帧 seek 窗口内原生 position
  /// 可能报 0/负值，_positionTimer 若此时写入会把进度条拉回开头，
  /// 后续遥控器 ±N 秒又以被污染的 _position 为基准 → 真实 seek(0)。
  /// seek 前置真，await adapter seek Future 完成（2s 超时兜底）后清零
  /// 并回读 position 同步一次 UI。
  bool _isSeekingPlayback = false;

  // ---- 跳过片头/片尾（手动标记 + Emby 章节）----
  late final ManualSegmentRepository _manualSegments;
  final SegmentSkipController _skipController = SegmentSkipController();
  final FocusNode _skipPromptFocusNode =
      FocusNode(debugLabel: 'SegmentSkipPrompt');
  final FocusNode _segmentMarkFirstFocusNode =
      FocusNode(debugLabel: 'SegmentMarkFirst');
  final FocusScopeNode _segmentMarkScopeNode = FocusScopeNode(
    debugLabel: 'SegmentMarkScope',
    directionalTraversalEdgeBehavior: TraversalEdgeBehavior.stop,
  );
  final Stopwatch _skipPromptPlaybackWatch = Stopwatch();

  List<MediaSegment> _skipSegments = const [];
  MediaSegment? _skipPromptSegmentRaw;

  /// 当前待跳过段（驱动原生底栏跳过胶囊显隐）。setter 自动同步原生面板
  /// 数据——保证胶囊与 Dart 提示同帧（8 秒自动消失/抑制/跳转即清都走这里）。
  MediaSegment? get _skipPromptSegment => _skipPromptSegmentRaw;
  set _skipPromptSegment(MediaSegment? value) {
    if (_skipPromptSegmentRaw == value) return;
    _skipPromptSegmentRaw = value;
    _syncNativePanelData();
  }
  Timer? _skipPromptTimer;
  MediaItem? _segmentMediaItem;
  ManualSegmentRecord? _manualSegmentRecord;
  String _segmentServerId = '';
  int _segmentDurationMs = 0;
  int _skipLoadSeq = 0;
  bool _skipPromptSuppressed = false;
  bool _showSegmentMarkPanel = false;

  // ---- Emby 播放会话上报（续播/自动已观看）----
  /// 本次播放会话 id（切集重生成）。
  String _playSessionId = const Uuid().v4();
  MediaServerService? _reportService;
  String? _reportItemId;
  String? _reportServerConfigId;
  String? _reportMediaSourceId;
  bool _reportStarted = false;

  /// 进度上报触发续播栏刷新的节流时刻（≤1 次/2s）。
  DateTime? _lastProgressBump;

  // ---- 播放中线路故障转移（v1.1.242）----
  /// 当前播放会话连续上报失败计数（成功清零）。
  int _reportFailCount = 0;

  /// 本次播放是否已自动切过线路（单次播放只切 1 次，换集重置）。
  bool _failoverAttempted = false;

  /// failover 进行中守卫（防并发重入）。
  bool _failoverInFlight = false;

  // ---- 视频流同线路自动重载（v1.1.245）----
  /// 流中断（invalid/取流失败/缓冲超时）时的退避重载调度。
  final StreamReloadScheduler _streamReload = StreamReloadScheduler();

  /// 699：EOF 恢复策略（真播完/假 EOF 分流 + 快败链，见 [EofRecoveryPolicy]）。
  final EofRecoveryPolicy _eofPolicy = EofRecoveryPolicy();

  /// 699：EOF 边沿防抖定时器（seek/转码流瞬时假 eof 不采信）。
  Timer? _eofDebounceTimer;

  /// 699：EOF 边沿到达时的位置（防抖后仍在推进 = 假尖峰）。
  int _eofEdgePosMs = 0;

  /// 缓冲 watchdog：持续 buffering/stalled 超过阈值触发同线路重载。
  /// 仅当期间播放位置停滞（无推进）才判为真卡死；position 持续推进说明
  /// 只是高码率/弱网下的降速播放，不得重载（否则反复清缓冲加剧卡顿）。
  Timer? _stallWatchdogTimer;

  /// 698 N62：STRM 直链回退代理（一次性降级）。
  bool _strmDirectActive = false;
  bool _strmProxyRetried = false;

  /// 飞牛云盘直链自愈（方案 C）：流错误触发的「错误→重载」时置 true，
  /// 让下一次 `resolvePlayTarget` 绕过取流缓存、重新 `POST /stream` 换新链
  /// （直链预签名 ≈3.5h 过期，过期后 Range 请求 403 → 靠此恢复）。
  bool _playTargetForceRefresh = false;

  /// 700（补充 B#4）：下一集取流预解析缓存 + 去重（同一集只预取一次）。
  final Map<int, dynamic> _prefetchedPlayTargets = {};
  final Set<int> _prefetchedEpisodeIdx = {};

  /// 698 N62：playing 静默检测（位置不动超时 → 重载）。
  int _silentWatchPosMs = -1;
  DateTime? _silentSince;
  int _lastTickPosMs = 0;

  /// 700（补充 A#1）：位置节拍计数——apply 系列（Anime4K/SDR2HDR/DV FEL/
  /// 音频直通）效果不会 500ms 变化，每 4 拍（2s）跑一次即可，省逐拍开销。
  int _posTickCount = 0;

  /// watchdog 武装时的播放位置（ms）；用于采样时判断是否仍有推进。
  int? _stallWatchdogStartPosMs;

  bool _showSubtitleMenu = false;
  bool _showAudioMenu = false;
  bool _showKernelMenu = false;
  bool _switchingKernel = false;
  bool _showDecodeModeMenu = false;
  bool _showSpeedMenu = false;
  bool _showSubtitleStyleMenu = false;

  /// 选集面板（右侧剧集卡片浮层；仅单人模式多集时可开）。
  bool _showEpisodeMenu = false;

  /// 多版本切换面板（右侧浮层；仅非房间模式多版本时可开）。
  bool _showVersionMenu = false;

  /// 当前条目的全部可用版本（Emby MediaSources；加载流时刷新）。
  List<MediaSource> _currentMediaSources = const [];

  /// 当前生效版本 id（加载流时刷新；切换版本后更新）。
  String? _activeMediaSourceId;

  // ── 弹幕（v1.1.134，自定义 danmu_api 源）──

  /// 弹幕开关：initState 取设置默认；API 地址未配置时强制关
  ///（配置后下次起播自动生效，点击时给出配置提示）。
  bool _danmakuOn = false;

  /// match/comment 进行中（防重入；进行中再点开关只翻转显示态）。
  bool _danmakuLoading = false;

  /// 加载代次：换集时自增，丢弃仍在飞行的上一集结果。
  int _danmakuLoadSeq = 0;

  /// 已加载弹幕（关弹幕后保留，重开免请求；换集清空重载）。
  /// 弹幕列表更新时同步到原生 UI 渲染数据源（原生 UI 下弹幕由原生层渲染）。
  set _danmakuComments(List<DanmakuComment> value) {
    __danmakuComments = value;
    final mpv = _player;
    if (mpv is MpvPlayerAdapter && !_disposed) {
      mpv.nativeDanmakuComments = value;
    }
    // 671：弹幕到达**立即推送** Qt（此前推送入口纯事件驱动、弹幕到达
    // 不触发 → Qt 永远收不到弹幕）。
    if (!_disposed) _syncNativePanelData();
  }

  List<DanmakuComment> get _danmakuComments => __danmakuComments;
  List<DanmakuComment> __danmakuComments = const [];

  /// 当前已加载弹幕对应的集索引（-1 = 无）；避免起播/恢复时重复加载。
  int _danmakuLoadedIndex = -1;

  /// 静默重试计时器与已重试次数（瞬时失败时保留上次弹幕、后台再试）。
  Timer? _danmakuRetryTimer;
  int _danmakuRetryAttempt = 0;

  /// 静默重试退避序列（秒）：首延迟缩短到 2s，其后 5s/10s（共 3 次）。
  static const List<int> _danmakuRetryDelaysSec = [2, 5, 10];

  /// 底栏「弹幕」开关焦点（TV 跨组导航锚点：右组头）。
  final FocusNode _danmakuButtonFocusNode = FocusNode();

  /// 当前弹幕客户端（API 地址变化时重建）。
  DandanplayClient? _danmakuClient;
  String? _danmakuClientKey;

  /// 字幕样式（大小/位置/延迟）：本播放会话内存态；按内容 id 落盘
  ///（[SubtitleStyleStore]），退出后重进同内容恢复。
  double _subtitleScale = SubtitleStylePanel.defaultScale;
  int _subtitleMarginY = SubtitleStylePanel.defaultMarginY;
  int _subtitleDelayMs = SubtitleStylePanel.defaultDelayMs;

  /// 当前激活的本地字幕文件路径（`_activeSubtitleIndex == -1` 时有效，
  /// 延迟偏移重载的原素材）。
  String? _activeLocalSubtitlePath;

  /// 延迟变更 → 重载偏移字幕的去抖（拖动连续触发只重载最后一次）。
  Timer? _subtitleDelayReloadTimer;

  /// 切音轨后的滤镜延后写入（避免与 aid 重建窗口叠加卡顿，见 _selectEmbyAudio）。
  Timer? _audioFilterDeferTimer;

  /// 切轨窗口标志（618）：mpv 切换 `aid`/`sid` 会重建解码链 + demuxer
  /// 重对齐；此窗口内若再写属性（字幕样式、音频滤镜等）会**再触发一次
  /// 重建** → 两次叠加 = 明显卡顿（真机「切轨后画面卡住好久」）。
  /// 置位期间 [_applySubtitleStyle] 直接跳过，窗口结束后补写一次。
  bool _trackSwitchInFlight = false;

  /// 切轨窗口定时器（复位 [_trackSwitchInFlight] 并补写样式）。
  Timer? _trackSwitchTimer;

  /// 样式变更 → 落盘的去抖。
  Timer? _subtitleStyleSaveTimer;

  /// 样式属性写入原生播放器的去抖（~100ms）：滑杆连续拖动只写最后一次，
  /// 降低高频同步 FFI 与引擎重建窗口叠加导致的原生崩溃风险。
  Timer? _subtitleStyleApplyTimer;

  final SubtitleStyleStore _subtitleStyleStore = SubtitleStyleStore();

  /// 顶栏「字幕样式」按钮焦点（面板打开来源，关闭时归还）。
  final FocusNode _subtitleStyleButtonFocusNode =
      FocusNode(debugLabel: 'subtitleStyleButton');

  /// 顶栏「播放内核」胶囊焦点。
  final FocusNode _kernelButtonFocusNode =
      FocusNode(debugLabel: 'playerKernelButton');

  /// 当前播放倍速（单人模式；初始取设置持久值，换集/重载后恢复）。
  double _speed = 1.0;

  /// 697：调试面板指标采集器。
  ///
  /// 【为什么按需创建】引擎切换时 `_player` 会换成新实例，采集器持有
  /// 旧实例会导致指标永远停在切换前。这里每次 `_player` 变化时重建。
  DebugMetricsCollector? _debugCollector;
  Object? _debugCollectorOwner;

  /// 取（或按当前引擎重建）调试采集器。
  ///
  /// 766：MPV 与 Erika 都出面板——Erika（iOS）经 [ErikaDebugSource] 把
  /// `getDetailedMediaInfoAsync()` 合成属性面（Metal/EDR/PQ 输出实况）；
  /// 其余引擎（MDK）无对应数据源，返回 null（面板隐藏）。
  DebugMetricsCollector? get _debugMetricsCollector {
    final p = _player;
    if (identical(_debugCollectorOwner, p)) return _debugCollector;
    final DebugMetricsSource source;
    if (p is MpvPlayerAdapter) {
      source = p;
    } else {
      final DetailedMediaInfoPlayer? info;
      if (p is PlayerCoreBridge && p.core is DetailedMediaInfoPlayer) {
        info = p.core as DetailedMediaInfoPlayer;
      } else if (p is DetailedMediaInfoPlayer) {
        info = p as DetailedMediaInfoPlayer;
      } else {
        info = null;
      }
      if (info == null) return null;
      source = ErikaDebugSource(
        debugInfo: info.getDetailedMediaInfoAsync,
        isDvContent: () => _isDvContent,
        embyDoviProfile: () => _embyDoviProfileFrom(_embyVideoStream),
        danmakuTotal: () => _danmakuComments.length,
      );
    }
    _debugCollectorOwner = p;
    _debugCollector = DebugMetricsCollector(adapter: source);
    return _debugCollector;
  }

  /// 手机版长按临时 2× 倍速：按住生效、松手恢复 [_speed]（不落盘）。
  bool _speedBoostActive = false;

  // 手势控制
  bool _showGestureOverlay = false;
  String _gestureHintText = '';
  Timer? _gestureHintTimer;
  IconData? _gestureOverlayIcon;
  bool _isLeftSide = false;
  final ValueNotifier<bool> _showBrightnessBarNotifier = ValueNotifier(false);
  final ValueNotifier<bool> _showVolumeBarNotifier = ValueNotifier(false);
  Timer? _gestureBarTimer;

  // fvp: 轨道信息通过 Emby API 获取，不需要 SubtitleTrack/AudioTrack
  StreamSubscription? _tracksSubscription;

  /// mdk 播放状态/媒体状态/运行时事件监听（dispose 与引擎重建时取消）。
  StreamSubscription? _stateSub;
  StreamSubscription? _statusSub;
  // onEvent 曾为匿名订阅（从不取消）：每次引擎重建都会在旧播放器的
  // _eventCb 上多挂一个永久监听 → 订阅/闭包泄漏，且使上游 hasListener
  // 恒真。改为存字段并随重建/dispose 取消（v1.2.6）。
  StreamSubscription? _eventSub;
  bool _subtitleAutoSelected = false;

  List<MediaStream> _embySubtitleStreams = [];
  List<MediaStream> _embyAudioStreams = [];
  MediaStream? _embyVideoStream; // 视频流信息（用于 DV 检测）
  int? _embyDefaultAudioIndex;
  int? _activeSubtitleIndex;
  bool _useServerSubtitleBurnIn = false;
  _OrientationMode _orientationMode = _OrientationMode.portraitUp;
  BoxFit _videoFit = BoxFit.contain;
  Size? _videoNativeSize;

  /// 黑帧取证用纹理尺寸文本：textureSize 未 resolve 时显示 '-'。
  String get _textureSizeText => _videoNativeSize == null
      ? '-'
      : '${_videoNativeSize!.width.toInt()}x${_videoNativeSize!.height.toInt()}';

  // 窗口全屏（桌面）
  bool _isWindowFullscreen = false;
  final WindowFullscreenService _windowFullscreenService =
      WindowFullscreenService();

  // 传感器
  StreamSubscription? _accelSub;

  Map<String, dynamic>? _roomData;

  // 房间解散检测
  bool _hasReceivedRoomInfo = false;
  Timer? _roomInfoTimeout;

  // 632：观众进房后主动拉 roomInfo 的退避重试。
  //
  // 旧实现只有 `_streamRequestTimer`，而它只在 `_applyStreamsFromRoomInfo`
  // 末尾启动——即「必须先收到 roomInfo 才会重请求」→ 首次丢失就永久等待
  // → 10 秒后误判房间已解散、资源列表永远为空。
  Timer? _roomInfoRequestTimer;
  int _roomInfoRequestAttempts = 0;

  // 观众侧流为空时的退避重试（修「菜单全空」）：流晚到时主动再要 roomInfo
  Timer? _streamRequestTimer;
  int _streamRequestAttempts = 0;

  // 播报板 + 在线用户
  final List<String> _broadcastMessages = [];
  final ValueNotifier<int> _broadcastVersion = ValueNotifier(0);
  int _onlineUserCount = 0;

  /// 639：在线成员 ID 集合（事件驱动，`whoNow` 只做校准）。
  ///
  /// 真机回归「观众退房，房主在线人数未减」（两个方向都失败，含安卓房主）：
  /// 旧实现只依赖 `whoNow` 的结果，而
  /// - `resolveOnlineCount` 在查询返回 0 时**保留旧值**（人数永不下降）；
  /// - 观众 `unsubscribe` 有 300ms 延迟，重查时序不稳；
  /// - presence 未同步时查询结果不可靠。
  /// 改为事件驱动：join / 心跳 / presence-join → 加入，
  /// leave / presence-leave → 移除，`whoNow` 成功且有结果时覆盖校准。
  final Set<String> _onlineUserIds = <String>{};
  StreamSubscription? _presenceSubscription;
  final ScrollController _broadcastScrollController = ScrollController();
  String? _audienceName;

  // 剧集资源列表
  List<EpisodeInfo> _episodes = [];
  String _seriesName = '';
  int _currentEpisodeIndex = -1;
  bool _isSwitchingMedia = false;

  /// 本集「播完」是否已处理（自动下一集/完播提示只触发一次）。
  /// mdk end 事件与位置兜底可能同时命中，靠此门去重；换集重置。
  bool _endHandled = false;

  /// 最近一次 seek 完成时刻：冷却期内忽略位置兜底的自动下一集
  /// （防 seek 后 position 短暂停在结尾窗口被误判播完）。
  DateTime? _lastSeekCompletedAt;

  /// 黑屏加载转圈遮罩是否在显示（切集遮罩 / 首帧进度为 0 的转圈）。
  /// 加载期间强制显示顶栏与底栏控件（否则黑屏无返回入口）。
  bool get _isLoadingMaskVisible => PlayerScreen.isLoadingMaskVisible(
        switchingMedia: _isSwitchingMedia,
        durationMs: _duration.inMilliseconds,
        playerReady: _isPlayerReady,
        startedOnce: _hasStartedPlayback,
      );

  /// 视频尺寸同步重试（见 _syncVideoNativeSize）：计数防风暴、
  /// pending 防多入口并发调度重复链
  int _videoSizeRetry = 0;
  bool _videoSizeRetryPending = false;

  /// SurfaceView platform view 世代：**必要重建**（分辨率/档位/tunnel
  /// 变化）时由 [_remountSurfaceView] 在 attach 阶段 +1。同分辨率切集
  /// 恒不递增——view/surface/EGL 上下文全程复用（v1.1.82 根修：
  /// 切集拆建 view 让 mdk renderer 在新上下文上永久丢帧，画面定格
  /// 首帧、音频进度正常，himi_logs_5 实证）。
  int _videoSurfaceEpoch = 0;

  /// SurfaceView 两阶段重建的 detach 门：true 时 build 卸下 platform
  /// view（触发 surfaceDestroyed/nativeSetSurface 解绑），settle 后由
  /// [_remountSurfaceView] attach 复位。
  bool _surfaceDetached = false;

  /// 渲染风暴计数（log handler 喂入；见 [RenderStormDetector]）。
  final RenderStormDetector _renderStorm = RenderStormDetector();

  /// 新 surface 是否已完成 surfaceCreated 绑定（nativeSetSurface 绑定）。
  /// 起播前等待此标志，避免 state=playing 抢在绑定之前。
  bool _surfaceViewCreated = false;
  bool _hasEpisodeList = false;
  bool _isPlayerReady = false;

  /// 页面已进入销毁流程：异步加载续体据此停止一切原生调用。
  bool _disposed = false;

  /// 延迟释放只允许启动一次（防止引擎切换/异常路径重复释放）。
  bool _playerDisposeStarted = false;

  /// 视频层是否已主动退场（643）。
  ///
  /// 【真机根因】退出播放页时，`dispose()` 先 `unawaited` 启动异步释放，
  /// 再 `super.dispose()` 卸载 widget 树 → `Texture` widget 随树移除；
  /// 而适配器的 `updateTexture(width: -1)` 注销纹理要等 150ms（MDK）或
  /// 立即（MPV）才执行 → **Flutter 引擎已释放纹理，随后又被注销** →
  /// `flutter_windows.dll` 访问违例（0xc0000005 @ 0x1551f）。
  ///
  /// 三个引擎崩溃偏移完全一致即因崩溃点在引擎纹理清理路径。
  /// 修法：退出前先把视频层移出 widget 树（置本标志），等纹理真正
  /// 释放落定，再执行 `Navigator.pop`。
  bool _videoLayerDetached = false;

  /// 694：视频层几何签名（[video-layer] 诊断日志去重用）。
  String _lastVideoLayerSig = '';

  /// 是否已成功起播过（首次获知非零时长置位）：`duration==0` 强制显
  /// 控件的加载兜底只在首次起播前生效，避免播放中重载的 duration 抖动
  /// 把控件反复强留屏上（见 [isLoadingMaskVisible]）。
  bool _hasStartedPlayback = false;

  /// 观众侧最近一次应用的远端流签名（字幕/音轨条数+默认音轨）。
  /// 用于流晚到时触发重新选轨（修「观众菜单全空」）。
  String _remoteStreamSignature = '';

  /// 引擎热切换/内容路由重建进行中：暂时卸载旧视频视图（渲染黑底），
  /// 避免旧 widget 在旧引擎释放后仍访问其原生对象（崩溃/错误）。
  bool _switchingEngine = false;

  /// 646：视频区锚点（用于把屏幕几何同步给原生顶层窗口）。
  ///
  /// Windows HDR 直出走独立 `WS_POPUP` 顶层窗口，不在 Flutter 布局树里，
  /// 必须靠这个 key 拿到视频区的实际屏幕位置/尺寸再驱动原生窗口。
  final GlobalKey _videoAreaKey = GlobalKey();

  /// 应用已进入后台/熄屏（收到 paused/inactive/hidden）：回前台（resumed）
  /// 时据此触发一次视频输出恢复（纹理重建 / SurfaceView 补帧）。
  bool _appBackgrounded = false;

  /// 熄屏/切后台前是否处于播放态；恢复后据此还原播放状态。
  bool _wasPlayingBeforeBackground = false;

  /// 视频输出恢复进行中（防 resumed 重入叠加）。
  bool _recoveringVideo = false;

  /// 回前台重载后恢复到暂停态：管线刚重建，直接 `state=playing` 可能不接回；
  /// 置位后下一次「暂停→播放」先对当前进度 seek 一次再起播（见 [_togglePlayPause]）。
  bool _pendingResumeSeek = false;

  final ValueNotifier<bool> _isPlayingNotifier = ValueNotifier(false);

  // 分组缓存（由 _rebuildGroups 从扁平数组计算）
  List<_ResourceGroup> _resourceGroups = [];

  void _rebuildGroups() {
    final groups = <String, _ResourceGroup>{};

    for (int i = 0; i < _episodes.length; i++) {
      final ep = _episodes[i];

      final groupName = ep.isMovie ? '电影' : ep.seriesName;

      final item = _ResourceItem(
        id: ep.id,
        name: ep.name,
        season: ep.season,
        number: ep.number,
        poster: ep.poster,
        seriesName: ep.seriesName,
      );

      groups.putIfAbsent(
          groupName,
          () => _ResourceGroup(
                name: groupName,
                isMovie: ep.isMovie,
                seasons: [],
              ));

      final group = groups[groupName]!;
      _SeasonGroup seasonGroup = group.seasons.cast<_SeasonGroup?>().firstWhere(
            (s) => s!.seasonNumber == ep.season,
            orElse: () => _SeasonGroup(seasonNumber: ep.season, episodes: []),
          )!;

      if (!group.seasons.any((s) => s.seasonNumber == ep.season)) {
        group.seasons.add(seasonGroup);
        group.seasons.sort((a, b) => a.seasonNumber.compareTo(b.seasonNumber));
      }

      seasonGroup.episodes.add(item);
    }

    _resourceGroups = groups.values.toList();
    // 电影组排在前面
    _resourceGroups.sort((a, b) {
      if (a.isMovie && !b.isMovie) return -1;
      if (!a.isMovie && b.isMovie) return 1;
      return a.name.compareTo(b.name);
    });

    // 恢复折叠状态：当前播放的集所在组自动展开
    if (_currentEpisodeIndex >= 0 && _currentEpisodeIndex < _episodes.length) {
      final curEp = _episodes[_currentEpisodeIndex];
      final curGroupName = curEp.isMovie ? '电影' : curEp.seriesName;
      for (final g in _resourceGroups) {
        if (g.name == curGroupName) {
          g.collapsed = false;
          for (final s in g.seasons) {
            if (s.seasonNumber == curEp.season) {
              s.collapsed = false;
            }
          }
        }
      }
    }
  }

  bool _roomSyncInitializing = false;

  // 697：播放调试面板
  String _videoResolution = '-'; // 视频分辨率
  String _hdrType = 'SDR'; // HDR 类型标签
  /// 内容是否为 HDR（闩锁，一旦判定不回退）：用于 HDR 输出与诊断
  /// （mdk#361：直写 surface 在 HDR 上会 wedge/卡顿 → 降级为同载体 GL）。
  /// 由 Emby 元数据 + 运行期 mediaInfo **色彩信息**共同判定（bt2100
  /// PQ/HLG 或 doviProfile>0）；像素格式不再参与（10-bit SDR ≠ HDR）。
  bool _hdrContent = false;

  /// 内容是否为 HLG（闩锁）：Emby 元数据或运行期 mediaInfo `bt2100HLG`。
  /// 用于非 DV HDR 输出策略（见 [HdrOutputPolicy]）：HLG 屏上输出
  /// `bt2100hlg` 而不是被 tone map 成 SDR。
  bool _hlgContent = false;

  /// 内容是否为 Dolby Vision（**仅** Emby 标）：用于引擎路由（恒 mdk）
  /// 与输出色彩策略（见 [dvOutputColorSpace]）。
  bool get _isDvContent => _embyVideoStream?.isDolbyVision == true;

  /// 内容是否 HLG（Emby 元数据 或 运行期闩锁）。
  bool get _isHlgContent => _hlgContent || _embyVideoStream?.isHLG == true;

  /// 内容是否 10-bit 以上（闩锁）：**不是 HDR 判定**——bt709 的
  /// p010/yuv420p10le 同样命中。用于输出决策：设备 GL 10-bit 纹理
  /// 实测不可用时强制直写（绕开 GL 渲染 10-bit 帧）。
  bool _is10BitContent = false;
  DvProbeResult _dvProbe = DvProbeResult.unknown; // 设备 DV 解码能力（仅展示）
  bool _isSwitchingDecode = false; // 并发保护：防止快速切换模式导致状态错乱
  List<String> _syncEvents = [];

  // 播放诊断数据
  int _bufferedMs = 0;
  int _mediaBitrate = 0;
  double _videoFps = 0;
  int _audioSampleRate = 0;
  int _audioChannels = 0;
  String _mediaFormat = '';
  // 新增诊断字段
  String _playbackState = 'stopped';
  String _mediaStatusStr = '-';
  int _positionMs = 0;
  int _durationMs = 0;
  String _videoCodecName = '-';
  int _videoBitrate = 0;
  String _pixelFormat = '-';
  int _doviProfile = 0;
  String _audioCodecName = '-';
  int _audioBitrate = 0;
  String _stereoDownmix = '关';

  /// mdk `video.decoder` 属性原值，字段名与内容不符，如实单列展示
  String _mdkRawDecoder = '-';

  /// 上次写入 mdk 的 `audio.avfilter` 值，用于去重（诊断每秒回调）。
  String? _lastAudioFilter;

  /// 判定 [_lastAudioFilter] 时用的音轨编码，进诊断面板取证。
  String _lastAudioFilterCodec = '';

  /// 滤镜取证文案：面板/导出用，区分「滤镜没写入」vs「写入了仍无声」。
  String get _audioFilterText {
    final f = _lastAudioFilter;
    if (f == null) return '(未写入)';
    final codec = _lastAudioFilterCodec.isEmpty ? '未知' : _lastAudioFilterCodec;
    return '${f.isEmpty ? '(无)' : f} | codec=$codec';
  }

  /// 实际生效的解码器（框架名由 mdk 事件给出，底层 codec 名由平台预选推断）
  DecoderReport _decoderReport = DecoderReport.empty;
  String _codecProbeKey = '';
  // 卡顿诊断
  final PlaybackDiagnostics _diag = PlaybackDiagnostics();
  String _diagSummary = '';
  String _diagTimeline = '';
  String _diagStalls = '';
  String _diagNotes = '';
  int _bufProgress = -1; // 缓冲进度 0-100，-1 表示未知

  /// mdk 状态行解析出的视频缓存秒数。深度诊断未开或未收到状态行时为 null。
  double? _latestCacheSeconds;

  /// 产物身份自证（版本 + DV 通道是否进包），读取一次后缓存。
  String _buildSummary = '产物身份: 读取中...';
  bool _buildIdentityLoaded = false;

  Timer? _sampleTimer;
  bool _deepLogActive = false;

  /// 普通态（深度诊断关）的「EGL 检测」handler 是否已挂。播放器的
  /// mdk 日志入口必须常驻：只靠 main 全局 handler 时 3004 会被它
  /// 消费（`feed` 一次性语义），本页面的自愈与落盘永不触发。
  bool _resumeLogHandlerInstalled = false;
  DateTime _deepWindowStart = DateTime.now();
  int _deepPerSecond = 0;

  /// 深度诊断安全阀：仅对"保留行"计数。过滤掉 `buffering progress`
  /// 刷屏后，状态行约 4 行/秒，不会再被误触发。
  static const int _deepLinesPerSecondLimit = 50;
  static const int _deepStatusLineCap = 240; // 状态行保留 240 条 ≈ 60s
  static const int _deepNoteLineCap = 120;

  /// mdk 状态行（fps / cache），按时间顺序保留最近若干条
  final List<String> _deepLogLines = <String>[];

  /// 解码器选择 / 丢帧 / 错误等关键行
  final List<String> _deepNoteLines = <String>[];
  bool _shareDialogOpen = false;

  // 调试面板拖拽位置
  double _debugPanelX = 20;
  double _debugPanelY = 100;
  final ValueNotifier<int> _syncEventsVersion = ValueNotifier(0);

  void _logSyncEvent(String event) {
    LogService().log('Sync', event);
    final now = DateTime.now();
    final time =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    _syncEvents.add('[$time] $event');
    if (_syncEvents.length > 15) _syncEvents.removeAt(0);
    _syncEventsVersion.value++;
  }

  Future<void> _queryHwdecStatus() async {
    try {
      if (mounted) {
        setState(() {
        });
      }
    } catch (_) {}
  }

  /// 定时采集播放诊断数据（缓冲区、码率、帧率等）
  void _queryDiagnostics() {
    if (!mounted) return;
    try {
      // 深度诊断开关可在播放中实时切换
      _syncDeepDiagnostics();
      final mi = _player.mediaInfo;
      final buffered = _player.buffered();
      final pos = _player.position;
      final st = _player.state;
      final ms = _player.mediaStatus;

      // 播放状态
      String playState = st == AdapterPlaybackState.playing
          ? 'playing'
          : st == AdapterPlaybackState.paused
              ? 'paused'
              : 'stopped';
      String mediaSt = _describeMediaStatus(ms);

      // 视频信息
      int vBitrate = 0;
      double fps = 0;
      String vCodec = '-';
      String pixFmt = '-';
      int dovi = 0;
      int vWidth = 0;
      int vHeight = 0;
      if (mi.video.isNotEmpty) {
        final vc = mi.video[0];
        vCodec = vc.codec;
        vBitrate = vc.bitRate;
        fps = 0;
        pixFmt = vc.formatName;
        dovi = vc.doviProfile;
        vWidth = vc.width;
        vHeight = vc.height;
      }

      // 音频信息
      int aBitrate = 0;
      int sampleRate = 0;
      int channels = 0;
      String aCodec = '-';
      if (mi.audio.isNotEmpty) {
        final ac = mi.audio[0];
        aCodec = ac.codec;
        aBitrate = ac.bitRate;
        sampleRate = ac.sampleRate;
        channels = ac.channels;
      }

      // mdk 上报的 video.decoder 不可靠（实测返回 `scale=3840x1608`
      // 这类与解码器无关的值）。配置项以 videoDecoders 为准；mdk 原值
      // 单独一行如实展示，它与实际解码器的偏差本身就是有用的证据。
      final mdkRawDecoder = _player.getProperty('video.decoder') ?? '-';

      // 降混设置
      final dm = ref.read(settingsProvider).stereoDownmix ? '开' : '关';

      // 平台预选解码器：签名未变则跳过，避免每个采样周期跨 MethodChannel
      _maybeProbeCodecs(vCodec, vWidth, vHeight, dovi, aCodec);

      // 音轨编码随 mediaInfo 就绪后才可判定，每采样周期兜底刷新一次
      // （内部按值去重，值不变不写 mdk 属性）
      _applyAudioFilterPolicy();

      setState(() {
        _bufferedMs = buffered;
        _mediaBitrate = vBitrate > 0 ? (vBitrate / 1000).round() : 0;
        _videoFps = fps;
        _audioSampleRate = sampleRate;
        _audioChannels = channels;
        _mediaFormat = mi.format ?? '';
        _playbackState = playState;
        _mediaStatusStr = mediaSt;
        _positionMs = pos;
        _durationMs = mi.duration;
        _videoCodecName = vCodec;
        _videoResolution =
            vWidth > 0 && vHeight > 0 ? '${vWidth}x$vHeight' : '-';
        _videoBitrate = vBitrate > 0 ? (vBitrate / 1000).round() : 0;
        _pixelFormat = pixFmt;
        _doviProfile = dovi;
        _audioCodecName = aCodec;
        _audioBitrate = aBitrate > 0 ? (aBitrate / 1000).round() : 0;
        _stereoDownmix = dm;
        _mdkRawDecoder = mdkRawDecoder;
        _diagSummary = _diag.summary();
      });
    } catch (e) {
      LogService().log('Diag', '诊断采集失败: $e');
    }
  }

  /// 按格式签名去重地探测平台预选解码器。
  ///
  /// mdk 事件只给出解码框架名（`AMediaCodec` / `FFmpeg`），无法区分
  /// 框架内落到硬件还是软件实现；这里补上底层 codec 名。
  ///
  /// 结果是「Android 会为该格式选谁」的**推断**，展示时须标注置信度。
  /// 签名不变直接返回，防止每个采样周期都跨一次 MethodChannel。
  Future<void> _maybeProbeCodecs(
    String videoCodec,
    int width,
    int height,
    int doviProfile,
    String audioCodec,
  ) async {
    final key = '$videoCodec|${width}x$height|$doviProfile|$audioCodec';
    if (key == _codecProbeKey) return;
    _codecProbeKey = key;

    final vMime = CodecMimeMap.video(videoCodec);
    final aMime = CodecMimeMap.audio(audioCodec);
    final isDv = doviProfile > 0;

    // mime 映射未命中时保持空值，由 verdict 判为未知，绝不猜。
    final video = vMime == null
        ? null
        : await DolbyVisionService.selectDecoder(
            mime: vMime,
            width: width > 0 ? width : null,
            height: height > 0 ? height : null,
            dolbyVision: isDv,
          );
    final audio = aMime == null
        ? null
        : await DolbyVisionService.selectDecoder(mime: aMime);

    if (!mounted) return;
    setState(() {
      var report = _decoderReport;
      if (video != null) {
        report = report.withVideo(
          report.video.copyWith(
            codec: video.picked ?? '',
            codecIsSoftware: video.isSoftware,
          ),
        );
      }
      if (audio != null) {
        report = report.withAudio(
          report.audio.copyWith(
            codec: audio.picked ?? '',
            codecIsSoftware: audio.isSoftware,
          ),
        );
      }
      _decoderReport = report;
    });
  }

  /// 记录 mdk 上报的实际解码框架。
  ///
  /// mdk 每尝试一个解码器就发一次事件（含失败回退），因此取**最新值**，
  /// 回退过程在面板上直接可见。error 字段一并保留，成功为 0。
  /// 成功事件同样落盘：Windows 硬解是否生效、iOS 视频走没走硬解，
  /// 全靠这行取证（此前仅 error 落盘，正常路径无日志可查）。
  void _noteDecoderEvent(AdapterMediaEvent event) {
    final isVideo = event.category == 'decoder.video';
    LogService()
        .log('Diag', '${event.category}: ${event.detail} code ${event.error}');
    final current = isVideo ? _decoderReport.video : _decoderReport.audio;
    final next = current.copyWith(framework: event.detail, error: event.error);
    setState(() {
      _decoderReport = isVideo
          ? _decoderReport.withVideo(next)
          : _decoderReport.withAudio(next);
    });
  }

  /// 记录 mdk 日志里**实际创建**的底层解码器名。
  ///
  /// 这是唯一可信的真值来源：DV 能力探测返回的 `picked` 只是预测，
  /// 真机上视频预测 `c2.dolby.decoder.hevc` 而实际创建 `c2.qti.hevc.decoder`，
  /// 混进「实际解码」会直接把诊断带偏。该行属 FINE 级日志，
  /// 仅在深度诊断开启时输出，故 [DecoderTrack.actualCodec] 可能长期为 null。
  void _noteActualCodec(String line) {
    final v = MdkLogParser.parseSelectedCodec(line, video: true);
    final a = MdkLogParser.parseSelectedCodec(line, video: false);
    if (v == null && a == null) return;
    setState(() {
      var r = _decoderReport;
      if (v != null) r = r.withVideo(r.video.copyWith(actualCodec: v));
      if (a != null) r = r.withAudio(r.audio.copyWith(actualCodec: a));
      _decoderReport = r;
    });
  }

  /// 把 mdk MediaStatus 位标志映射为可读文本。
  /// buffered / stalled / buffering 均反映卡顿，必须显式呈现而非落到 '-'。
  static String _describeMediaStatus(AdapterMediaStatus ms) {
    if (ms.test(AdapterMediaStatus.invalid)) return 'invalid';
    if (ms.test(AdapterMediaStatus.end)) return 'end';
    if (ms.test(AdapterMediaStatus.buffering)) return 'buffering';
    if (ms.test(AdapterMediaStatus.stalled)) return 'stalled';
    if (ms.test(AdapterMediaStatus.seeking)) return 'seeking';
    if (ms.test(AdapterMediaStatus.buffered)) return 'buffered';
    if (ms.test(AdapterMediaStatus.loaded)) return 'loaded';
    if (ms.test(AdapterMediaStatus.loading)) return 'loading';
    if (ms.test(AdapterMediaStatus.unloaded)) return 'unloaded';
    if (ms.test(AdapterMediaStatus.prepared)) return 'prepared';
    return '-';
  }

  /// 250ms 轻量采样：只取 3 个廉价取值写入时间线，不触发 setState。
  /// 目的是捕捉亚秒级缓冲波动，1 秒的重查询捕捉不到。
  void _samplePlayback() {
    if (!mounted) return;
    try {
      final ms = _player.mediaStatus;
      final st = _player.state;
      // 兜底：状态位未翻转导致卡顿计时悬挂时强制结算
      _diag.reapStaleStall();
      // 播放稳定兜底复位（v1.1.245）：无 pending/inFlight 且状态健康时
      // 复位重试预算（网络自愈 / 瞬断恢复场景，避免旧预算误耗尽）。
      if (!_streamReload.hasPending &&
          !_streamReload.inFlight &&
          st == AdapterPlaybackState.playing &&
          !ms.test(AdapterMediaStatus.invalid) &&
          !ms.test(AdapterMediaStatus.buffering) &&
          !ms.test(AdapterMediaStatus.stalled)) {
        _streamReload.reset();
      }
      // 缓冲 watchdog 进度感知：武装期间 position 持续推进说明是「慢但在播」
      // （高码率 4K + 弱网下降速播放），并非真卡死 → 取消 watchdog 不重载。
      final stallStartPos = _stallWatchdogStartPosMs;
      if (_stallWatchdogTimer != null && stallStartPos != null) {
        if (StreamStallGuard.progressed(stallStartPos, _player.position)) {
          LogService().log('Diag', '缓冲期间进度仍推进 → 取消缓冲超时watchdog');
          _diag.onStallEnd();
          _cancelStallWatchdog();
        }
      }
      _diag.addSample(
        pos: _player.position,
        buffered: _player.buffered(),
        state: st == AdapterPlaybackState.playing
            ? 'playing'
            : st == AdapterPlaybackState.paused
                ? 'paused'
                : 'stopped',
        status: _describeMediaStatus(ms),
        reloading: ms.test(AdapterMediaStatus.unloaded) ||
            ms.test(AdapterMediaStatus.loading),
        cacheSeconds: _latestCacheSeconds,
        bufProgress: _bufProgress,
      );
    } catch (e) {
      LogService().log('Diag', '采样失败: $e');
    }
  }

  /// 读取产物身份并缓存。
  ///
  /// 通道能应答即证明原生插件随包发布；应答不了就说明这份日志来自缺插件的
  /// 构建（CI 曾整体覆盖 android/ 造成过这种情况），报告首行直接写明，
  /// 免得把打包事故误当成代码 bug 反复排查。
  Future<void> _loadBuildIdentity() async {
    if (_buildIdentityLoaded) return;
    _buildIdentityLoaded = true;
    final identity = await DolbyVisionService.buildIdentity();
    if (!mounted) return;
    setState(() => _buildSummary = '产物身份: ${identity.summary}');
    if (identity.channelMissing) {
      LogService().log('Diag', 'DV 通道未注册，产物缺原生插件: ${identity.error}');
    }
  }

  /// 探测设备 DV 解码能力，仅用于日志与调试面板展示。
  ///
  /// 不再据此覆盖解码器列表：解码模式（auto/hw/sw）由 [DecodeModeService]
  /// 统一决定。旧实现在能力探测假阴性时强制 `['FFmpeg']`，会把具备硬解
  /// 的设备（骁龙平台 DV 常声明在 video/hevc 而非 video/dolby-vision）
  /// 错误降级为软件解码，4K 10bit 下解码不及导致卡顿。
  /// mdk 的 AMediaCodec 本身在失败时会自动回退到 FFmpeg。
  Future<void> _probeDvCapability() async {
    if (!Platform.isAndroid) return;
    if (_embyVideoStream == null || !_embyVideoStream!.isDolbyVision) {
      _dvProbe = DvProbeResult.unknown;
      return;
    }
    final probe = await DolbyVisionService.probe();
    if (!mounted) return;
    setState(() => _dvProbe = probe);
    LogService().log('Player', 'DV 能力: ${probe.summary}');
    LogService().log(
      'Player',
      'DV 解码器配置: ${_player.videoDecoders.join(',')}',
    );
  }

  /// 检测杜比视界内容并更新 HDR 标签
  Future<void> _detectDolbyVision() async {
    try {
      bool isDV = false;
      String hdrType = 'SDR';

      if (_embyVideoStream != null) {
        isDV = _embyVideoStream!.isDolbyVision;
        hdrType = _embyVideoStream!.hdrLabel;
        LogService()
            .log('Player', 'DV 检测(Emby API): isDV=$isDV, hdrType=$hdrType');
      }

      if (!mounted) return;

      setState(() {
        _hdrType = hdrType;
      });
      // Emby 元数据就绪 → 复核 HDR（自动路由依据）
      _refreshHdrContent();
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    // 695：Windows 全局键（Space/ESC）桥——注册本页回调供 app 根部的
    // WindowsGlobalHotkeys 消费（Space=暂停/播放含权限/同步；全屏检测+退全屏）。
    PlayerHotkeyBridge.togglePlayPause = _handleHotkeyTogglePlayPause;
    PlayerHotkeyBridge.isWindowFullscreen = () => _isWindowFullscreen;
    PlayerHotkeyBridge.exitWindowFullscreen = _exitWindowFullscreen;
    // 698 N12-A：TV 遥控全局兜底——焦点悬空（重载/面板重建拆掉焦点节点）
    // 时 PlayerHotkey 收不到按键 →「卡住时调不出任何控件」。硬件键盘层
    // 直接兜底：控件隐藏时 OK/上/下 必达唤出（与焦点无关），并按键留痕
    //（N12-E：闪退取证看 himi_runtime.log 的最后按键序列）。
    HardwareKeyboard.instance.addHandler(_tvGlobalKeyGuard);
    // 695：媒体信息预热——等播放器实例就绪（`_player` 在 initState 后段
    // 创建）再刷徽章/条目，避免 early access。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshMediaInfo(force: true));
    });
    // 697：**进播放器立刻隐藏系统栏**（横屏/竖屏都要）。
    //
    // 此前只有 `_switchToLandscape()` 里设 `immersiveSticky`——竖屏进入
    // 播放器（鸿蒙手机默认竖屏）时系统栏仍是 `edgeToEdge`，状态栏浮在
    // 画面上压住顶栏控件。这里在 initState 立即设一次，再在首帧后补一次
    // （部分平台在首个 frame 前设置会被后续 window 属性重置）。
    _enterImmersive();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _enterImmersive();
    });
    _manualSegments =
        widget.manualSegmentRepository ?? LocalManualSegmentStore();
    WidgetsBinding.instance.addObserver(this);
    // 679：房间模式下拦截主窗关闭（点 X → 弹「退出房间」确认，不直接杀窗）
    _setupRoomCloseInterception();
    // 669 B1/B3：Qt 模式（非房间）起播**不露 Flutter 播放页**——首帧即
    // 隐藏本页 UI（详情页在下方透出），并立即预启动 Qt 进程：窗口直接
    // 弹出、加载在 Qt 窗口内完成。任何失败路径走 [_abandonQtTakeover]
    // 恢复本页 UI（646 回退链路不变）。
    if (defaultTargetPlatform == TargetPlatform.windows &&
        // 685：Windows 恒启用 Qt（设置页已移除开关）
        MpvSessionPlatform.qtPlayerEnabled &&
        _qtPlayerExePath() != null) {
      // 677：房间模式也预启动 Qt（否则进房后要等 Qt 冷启动）。
      // 但**不隐身**——房间模式本页要显示房间面板（`_roomPanelMode`）。
      if (widget.roomCode == null) {
        _qtUiHidden = true;
      }
      unawaited(_ensureQtPlayerProcess());
    }
    // Android：预取显示器真实输出分辨率（渲染尺寸夹紧目标）。TV/盒子
    // 的 UI 层常只报 1080p，须用 Display 真实尺寸才能保住 4K 输出模式
    // 下的全分辨率扫描输出；失败/null 由 _clampDisplayPhysical 回退
    // MediaQuery×dpr。异步不阻塞起播，通常在首帧前就绪。
    if (Platform.isAndroid) {
      unawaited(const DisplayInfoService().realDisplaySize().then((s) {
        if (mounted && s != null) setState(() => _displayPhysical = s);
      }));
    }
    // 锁状态机变化 → 重建顶栏锁图标 / 解锁浮钮
    _lockController.addListener(_onLockStateChanged);
    // 自动隐藏：焦点变更（落在控件根内）顺延 5 秒；焦点静置不顺延
    _autoHide = ControlsAutoHideController(
      after: PlayerScreen.controlsAutoHideAfter,
      onHide: _onControlsIdleHide,
      focusRoots: () => [
        _controlsRootFocusNode,
        _selectorPanelRootFocusNode,
        _topBarRootFocusNode,
        _segmentMarkScopeNode,
      ],
      enabled: () => _showControls && mounted,
    );
    FocusManager.instance.addListener(_onPrimaryFocusChanged);
    // 播放内核：每次进入播放器都从**默认引擎**开始（694：设置可改，写
    // playerKernel；不被当前平台支持时回退平台默认）。顶栏切换仅当前
    // 播放会话生效，不写回默认设置。剧集切集沿用当前内核。
    final initSettings = ref.read(settingsProvider);
    _currentEngine = PlayerEngineFactory.resolveSelectedEngine(
        initSettings.playerKernel,
        tvMode: initSettings.tvMode);
    _player = PlayerEngineFactory.create(
      _currentEngine,
      erikaOutputMode: ErikaOutputMode.auto,
      erikaBackgroundPlayback: initSettings.erikaBackgroundPlayback,
      // 823：iOS 网络缓冲（默认 32/64 MB；原生默认仅 2 MiB 会「续播失败」）。
      erikaReadAheadMb: initSettings.erikaReadAheadMb,
      erikaBackBufferMb: initSettings.erikaBackBufferMb,
    );
    _attachNativeUiBridge(_player);
    // 强制输出 SDR（BT709）：仅 Android + hdrGlWorkaround 开关（默认开启）。
    // Flutter 纹理恒 SDR（fvp 文档），mdk 默认 auto 会为 HDR10 内容建
    // bt2020_pq 表面，导致 Android SDR 面板发白 + HDR10 管线簇状丢帧
    // + 纹理黑屏（mdk-sdk#361，fvp#379 workaround：HDR 内容回退 GL +
    // tone map 到 SDR）。iOS Metal 上 setColorSpace(bt709) 与
    // videoout.hdr=0 冲突导致 HDR10 黑屏（1.1.194 修复）。
    // 1.1.198 归入 hdrGlWorkaround 单开关，关闭仅用于 A/B 实验。
    // 本次修正：Dolby Vision 内容按平台策略输出（Android HDR10/SDR、
    // Windows 恒 HDR、iOS 不设置）；其余维持 hdrGlWorkaround 的 SDR 强制。
    _applyOutputColorSpace();
    // 字幕属性配置（大小/位置随会话状态，initState 后异步恢复落盘值）
    if (_currentEngine != PlayerEngine.mpv) {
      _player.setProperty('subtitle', '1');
      _player.setProperty('subtitle.font.size', '40');
      _player.setProperty('subtitle.border', '2');
      _player.setProperty('subtitle.shadow', '1');
    }
    _applySubtitleStyle();
    // 音频滤镜（立体声降混 / iOS TrueHD 无声规避）统一走策略，
    // 初始化时音轨编码未知，先按开关落一次；选轨/诊断再按编码刷新
    final settings = ref.read(settingsProvider);
    _speed = settings.playbackSpeed;
    ref.listenManual<bool>(
      settingsProvider.select((s) => s.skipIntroOutroEnabled),
      (previous, enabled) {
        if (!mounted || previous == enabled) return;
        if (!enabled) {
          _skipLoadSeq++;
          _skipPromptTimer?.cancel();
          _skipPromptTimer = null;
          _skipPromptPlaybackWatch.reset();
          _skipController.reset();
          setState(() {
            _skipPromptSegment = null;
            _skipSegments = const [];
            _manualSegmentRecord = null;
            _showSegmentMarkPanel = false;
          });
        } else {
          final item = _segmentMediaItem;
          if (item != null) unawaited(_loadSkipSegments(item));
        }
      },
    );
    // 弹幕：默认开关跟随设置；未配置 API 地址时强制关（静默，
    // 不在起播时打扰；用户点击弹幕钮才提示去配置）。
    // 实际拉取推迟到当前集就绪后（见 _loadEpisodeStream 完成 / 起播），
    // 避免集索引未就绪时误报「无法获取当前影片名称」。
    _danmakuOn = settings.danmakuDefaultOn &&
        DandanplayClient.normalizeBaseUrl(
              settings.activeDanmakuServer?.baseUrl ?? '',
            ) !=
            null;
    _applyAudioFilterPolicy();
    // 音频后端：OpenSL 时钟精度更高，可改善高复杂度音频的播放流畅度。
    // AAudio/OpenSL/AudioTrack 为 Android 专属（其余平台自动归一为 auto），
    // 生效值落盘取证：iOS 曾因默认 AudioTrack 无效导致无声
    final renderer = AppSettings.effectiveAudioRenderer(settings.audioRenderer);
    LogService()
        .log('Player', '音频后端: 设置=${settings.audioRenderer} 生效=$renderer');
    if (renderer != 'auto') {
      _player.audioBackends = [renderer];
    }
    // 音量默认 80%
    _player.volume = kPlayerDefaultVolume;
    _startSpeedMeter();
    _myUserId = 'user_${DateTime.now().millisecondsSinceEpoch}';

    _isHost = widget.isHost;
    _audienceName = widget.audienceName.isNotEmpty
        ? widget.audienceName
        : (_isHost ? '房主' : '观众');

    // 主持人：优先从 Riverpod provider 读取 episodes/movie；观众通过 RTM 接收
    if (_isHost) {
      final pendingEpisodes = ref.read(pendingRoomEpisodesProvider);
      final pendingMovie = ref.read(pendingRoomMovieProvider);
      if (pendingEpisodes != null && pendingEpisodes.isNotEmpty) {
        // 电视剧：从完整数据提取所有字段
        _episodes = pendingEpisodes
            .map((e) => EpisodeInfo(
                  id: e['id'] as String? ?? '',
                  name: e['name'] as String? ?? '',
                  season: e['season'] as int? ?? 0,
                  number: e['number'] as int? ?? 0,
                  poster: e['poster'] as String? ?? '',
                  seriesName: e['seriesName'] as String? ?? '',
                  // 建房选集面板逐集单选的版本（缺省 = 服务端默认）
                  mediaSourceId: e['mediaSourceId'] as String?,
                  serverId: (e['serverId'] as String?) ?? widget.serverId,
                ))
            .toList();
        _seriesName = pendingEpisodes.first['seriesName'] as String? ?? '';
        _hasEpisodeList = true;
        _clearPendingAfterFrame(() {
          ref.read(pendingRoomEpisodesProvider.notifier).state = null;
        });
      } else if (pendingMovie != null) {
        _episodes = [
          EpisodeInfo(
            id: pendingMovie['id'] as String? ?? '',
            name: pendingMovie['name'] as String? ?? '电影',
            poster: pendingMovie['poster'] as String? ?? '',
            mediaSourceId: widget.mediaSourceId,
            serverId: (pendingMovie['serverId'] as String?) ?? widget.serverId,
          )
        ];
        _seriesName = '';
        _hasEpisodeList = true;
        _clearPendingAfterFrame(() {
          ref.read(pendingRoomMovieProvider.notifier).state = null;
        });
      }
      _rebuildGroups();
      // 剧集数据就绪后同步给原生选集面板（Phase 2）。
      _syncNativePanelData();
    }

    _setupPlayerListeners();
    // 初进控制条设置：全模式启动 5 秒自动隐藏；TV 模式补落焦 seek 滑杆
    //（热键层 autofocus 抢走焦点且无焦点环，翻转分支初进不经过）
    PlayerScreen.scheduleInitialControlsSetup(
      tvMode: ref.read(settingsProvider.select((s) => s.tvMode)),
      controlsVisible: _showControls,
      seekNode: _controlsFocusNode,
      onStartHideTimer: _resetHideTimer,
      // 控件未就绪时逐帧重试；页面销毁/控件被隐藏即放弃
      shouldRetry: () => mounted && _showControls,
    );
    // 防御：EGL 故障若在播放器创建前已被全局检测（bootstrap handler），
    // 进入页面即触发自愈，不必等下一次日志喂入。
    if (eglFaultDetector.fault) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onEglFault());
    }
    _startOrientationSensor();

    if (widget.roomCode != null) {
      // 811：进房起点——各元素「用户可感知时刻」的 wall-clock 基准。
      _roomEntryStart = DateTime.now();
      // 766 取证打点：push→首帧→转场→摆位时间线（残余「卡一会儿」定位）。
      LogService().log('Room', '[打点] 进房页面 initState（push→此处即路由构建耗时）');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_disposed) {
          LogService().log('Room', '[打点] 进房首帧完成');
          // 811/812：房间面板首帧可见（用户真正看到房间面板的时刻）。
          if (!_roomPanelFrameMarked) {
            _roomPanelFrameMarked = true;
            _schedulePerceivedMark('房间面板首帧可见');
          }
        }
      });
      // 【613 真机回归：空房间/初始未播放时房间头部三控件不显示】
      // `_roomData` 原在 async 的 `_setupRoomSync()` 里才赋值，而 Flutter
      // 头部条件依赖它 → 初始为 null → 三控件不显示。
      // `RoomCode.decode` 是**纯同步解码**，提前到 initState 即可。
      _roomData = RoomCode.decode(widget.roomCode!);
      // 812：进房初值即正确——「xx 加入了房间」与「1 人在线」不等 RTM：
      // 这两项本机就能确定（812 日志实锤：数据 00.7s 就绪但 UI 8.9s 才画，
      // 首帧直接呈现才是用户体感的「即时播报」）。
      final me0 = _myUserId;
      if (me0 != null && me0.isNotEmpty) _onlineUserIds.add(me0);
      _onlineUserCount = _onlineUserIds.isEmpty ? 1 : _onlineUserIds.length;
      _addBroadcastMessage('${_audienceName} 加入了房间');
      if (!_roomOnlineCountMarked) {
        _roomOnlineCountMarked = true;
        _schedulePerceivedMark('在线人数首次呈现');
      }
      _armRoomFrameGuard('进房初值');
      _setupRoomSync();
      // 810：进房长帧看门狗（首次开房卡几秒的取证——卡在 build 还是
      // raster 一眼可辨；玻璃假设已被 808 证伪，需要实测数据）。
      _startRoomJankWatchdog();
      // 812：房间帧心跳（帧饿死机制取证 + 自愈）。
      _startRoomFrameHeartbeat();
      // 房间 UI 的渲染层跟随「引擎 + 输出路径设置」：原生内核开原生房
      // （不等 prepare() 有媒体才开），非原生内核走 Flutter 房。
      // 614：提前打开原生窗口**只在鸿蒙生效**——安卓的 surface 尺寸同步
      // 依赖 `applyVideoInsetRight`（displayMetrics 反推），提前打开会在
      // 窗口尺寸未就绪时合成 → 画面拉伸/贴左上角（真机回归）。
      final roomPlayer = _player;
      if (MpvSessionPlatform.isOhos &&
          roomPlayer is MpvPlayerAdapter &&
          roomPlayer.prefersNativeRoomUi) {
        unawaited(roomPlayer.reopenNativeUi());
      }
    }

    _switchToLandscape(_OrientationMode.landscapeLeft);

    // 先完成硬件解码设置，再启动播放，避免竞态
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // 并行执行：亮度初始化 + 播放器属性初始化
      await Future.wait([
        Future(() async {
          if (!mounted) return;
          // Windows 亮度默认跟随系统（仅读取展示，不覆盖系统亮度）；
          // 其他平台维持原行为：强制设为默认 0.8
          if (PlayerPlatform.brightnessFollowsSystem) {
            double current = kPlayerDefaultBrightness;
            try {
              current = await ScreenBrightness().application;
            } catch (_) {}
            // 803：屏幕读回的是**已应用值**（经感知曲线），滑杆显示要走
            // 反解，否则「起点 = 当前真实亮度」会偏暗。
            _brightness = PlayerPlatform.initialBrightness(
              current: PlayerBrightness.sliderFromApplied(current),
              followSystem: true,
              fallback: kPlayerDefaultBrightness,
            );
            _brightnessNotifier.value = _brightness;
          } else {
            _brightness = kPlayerDefaultBrightness;
            _brightnessNotifier.value = kPlayerDefaultBrightness;
            try {
              await ScreenBrightness().setApplicationScreenBrightness(
                PlayerBrightness.curve(kPlayerDefaultBrightness),
              );
            } catch (_) {}
          }
        }),
        _initPlayerProperties(),
      ]);
      if (!mounted) return;
      if (_isHost &&
          _hasEpisodeList &&
          _episodes.isNotEmpty &&
          widget.roomCode == null) {
        final targetIndex = _episodes.indexWhere((e) => e.id == widget.itemId);
        try {
          await _loadEpisodeStream(targetIndex >= 0 ? targetIndex : 0,
              startMs: widget.startMs);
        } catch (_) {
          LogService()
              .log('Player', '_loadEpisodeStream 异常，强制设置 _isPlayerReady');
          _abandonQtTakeover();
          if (mounted) {
            setState(() {
              _isPlayerReady = true;
            });
          }
        }
      }
    });
  }

  /// 帧末清理 pending provider（房主进入播放器时消费的暂存数据）。
  ///
  /// initState 处于构建期，debug 下 Riverpod 会断言「构建期不得修改
  /// provider」并中断 initState（播放器空白）；release 无守卫，但统一
  /// 延到帧末时序一致、风险更低。页面已卸载则跳过。
  void _clearPendingAfterFrame(void Function() clear) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      clear();
    });
  }

  /// 迁移期取底层内核 adapter（factory 默认返回 PlayerCoreBridge）。
  T? _wrappedAdapter<T extends PlayerAdapter>() {
    final p = _player;
    if (p is PlayerCoreBridge) return p.wrappedAs<T>();
    return p is T ? p : null;
  }

  Future<void> _initPlayerProperties() async {
    if (!mounted) return;
    final settings = ref.read(settingsProvider);

    // 656：Windows 独立 Qt 播放器窗口开关。
    //
    // 这里只做「参数注入」——真正的进程拉起点在 [_startQtPlayer]，
    // 由起播流程调用（那时才知道 URL 与 HDR 决策）。
    if (defaultTargetPlatform == TargetPlatform.windows) {
      // 685：Windows 恒启用 Qt 播放器（设置页已移除开关，见
      // `MpvSessionPlatform.qtPlayerEnabled` 的 getter 兜底）。
      MpvSessionPlatform.qtPlayerEnabled = true;
      MpvSessionPlatform.qtPlayerExePath = _qtPlayerExePath();
      LogService().log('Player',
          'Qt 播放器已启用（Windows 固定）exe=${MpvSessionPlatform.qtPlayerExePath}');
    }

    // 配置解码器
    // 锁屏保持
    try {
      await WakelockPlus.enable();
    } catch (_) {}

    // Erika 引擎：无 mdk 属性可写，直接返回（Erika 设置经其 adapter/构造生效）
    if (_player is ErikaPlayerProvider) {
      return;
    }

    if (_player is MpvPlayerAdapter) {
      final decoders = DecodeModeService.resolveDecoders(settings.decodeMode);
      _player.videoDecoders = decoders;
      final mpv = _player as MpvPlayerAdapter;
      mpv.mpvVideoOutput = settings.mpvVideoOutput;
      mpv.mpvVideoOutputUserSet = settings.mpvVideoOutputUserSet;
      mpv.mpvRenderer = settings.mpvRenderer;
      LogService().log(
        'Player',
        'MPV 解码配置: ${settings.decodeMode} → $decoders '
            '| 视频路径=${AppSettings.effectiveMpvVideoOutput(settings.mpvVideoOutput, userSet: settings.mpvVideoOutputUserSet)}'
            '| 渲染器=${settings.mpvRenderer}',
      );
      return;
    }

    // 音频硬解接线（1.1.186）：Android 不接线时 mdk 音频默认直接
    // FFmpeg 软解（真机日志确证），EAC3 软解音频钟抖动会让视频按
    // avsync 成簇判迟到丢帧；auto/hw 档优先 AMediaCodec，FFmpeg 兜底。
    // 694：MDK 硬编码硬解（忽略解码档，用户拍板）。
    final decoders =
        DecodeModeService.resolveDecoders(_effectiveDecodeMode(settings.decodeMode));
    _player.videoDecoders = decoders;
    // 695：缓冲双滑杆（设置→播放器配置→MPV）——
    // load 前写入（demuxer 选项在媒体打开时生效），覆盖各端 native 硬编码。
    // 698 N12-D：TV 模式保护上限 200MB/30s——TV 盒低内存，卡住时缓存涨满
    // 是「遥控闪退」（LMK 低内存杀进程）头号嫌疑；桌面/手机按设置值。
    final isTvBuf = ref.read(settingsProvider.select((s) => s.tvMode));
    final bufMb =
        isTvBuf && settings.mpvMaxBufferMb > 200 ? 200 : settings.mpvMaxBufferMb;
    final bufSecs = isTvBuf && settings.mpvMaxBufferSecs > 30
        ? 30
        : settings.mpvMaxBufferSecs;
    _player.setProperty('demuxer-max-bytes', '${bufMb * 1024 * 1024}');
    _player.setProperty(
        'demuxer-max-back-bytes', '${(bufMb ~/ 2) * 1024 * 1024}');
    _player.setProperty('cache-secs', '$bufSecs');
    if (bufMb != settings.mpvMaxBufferMb || bufSecs != settings.mpvMaxBufferSecs) {
      // TV 保护上限实际生效值取证（用户配置 500 但 TV 上限 200 时看这里）。
      LogService().log(
          'Player', 'TV 缓冲保护上限: ${bufMb}MB/${bufSecs}s（设置值已钳制）');
    }
    final audioDecoders =
        DecodeModeService.resolveAudioDecoders(settings.decodeMode);
    _player.audioDecoders = audioDecoders;
    // 落盘配置值取证：Windows「硬解没生效」类问题先核对配置与
    // decoder.video 事件（实际生效框架）是否一致
    LogService().log('Player',
        '解码配置: ${settings.decodeMode} → video=$decoders audio=$audioDecoders');

    // avformat 起播配置（v1.1.222 lowLatency 等效；v1.2.4 去 nobuffer）：
    // +fastseek 加速 seek，不再叠加 +nobuffer（其丢首个关键帧包会让起播
    // 瞬间卡顿，全平台 MDK 复现）；analyzeduration 100ms（原 500ms）保留
    // 起播加速。probesize 保持 1MB（fvp lowLatency 不动 probesize）。
    _player.setProperty('avformat.probesize', '1048576'); // 1MB
    MdkPlayerAdapter.lowLatencyProperties.forEach(_player.setProperty);

    // mdk 缓冲/包缓存（网络流抗抖动，v1.2.29 起改由设置控制，下次起播生效）：
    // - buffer（setBufferRange）：min = 队列排空后需再攒够的时长（越大越
    //   不易"一顿一顿"、起播越慢）；max = 缓冲上限（越大越扛网络抖动，
    //   官方称不影响延迟，代价是内存；0 = 无限）。默认 3000/10000（v1.2.64
    //   起；旧版曾硬编码 min=300）。归一 max>=min 见 AppSettings.
    //   normalizeBufferMax。
    // - demux.buffer.ranges：demuxer 段缓存区间数（默认 8，0 = 关闭），
    //   网络流"只下一次"、加速后退 seek（纯内存 LRU）。依据 fvp #98 /
    //   mdk wiki Player-APIs；`demux.buffer.protocols` 默认已含 http,https。
    final mdkBuffer = AppSettings.normalizeBufferMax(
      minMs: settings.mdkBufferMinMs,
      maxMs: settings.mdkBufferMaxMs,
    );
    _player.setBufferRange(min: settings.mdkBufferMinMs, max: mdkBuffer);
    _player.setProperty(
      MdkPlayerAdapter.demuxBufferRangesKey,
      MdkPlayerAdapter.demuxBufferRangesValue(settings.mdkDemuxCacheRanges),
    );

    // FFmpeg 解码线程数：0 = 逻辑核心数 + 1（仅软解回退时生效，硬解忽略）
    _player.setProperty('avcodec.threads', '0');
  }

  void _applyMpvContentHints() {
    if (_currentEngine != PlayerEngine.mpv) return;
    final player = _player;
    if (player is! MpvPlayerAdapter) return;
    final stream = _embyVideoStream;
    // 697：DV 单独标记——tone-mapping 策略与普通 HDR10 不同
    //（DV 动态元数据需要 bt.2390 + hybrid，见 mpv_player_adapter 注释）。
    final isDv = stream?.isDolbyVision == true;
    player.hdrContent = _hdrContent || stream?.isHDR == true || isDv;
    player.hlgContent = _isHlgContent;
    player.dvContent = isDv;
    // 697：Emby 的 DV Profile 兜底——鸿蒙/安卓的 mpv 读不到
    // `current-tracks/video/dolby-vision-profile`，此时用 Emby 的静态
    // 声明，否则面板会把 P5 显示成「非 DV 内容」（真机回归）。
    player.embyDoviProfile = _embyDoviProfileFrom(stream);
  }

  /// 从 Emby 的 `ExtendedVideoSubType` 解析 DV Profile 数字。
  ///
  /// 取值来自 Emby 实际返回：`DoviProfile50` / `DoviProfile76` /
  /// `DoviProfile81` / `DoviProfile84`（与 `hdrLabel` 同一套映射）。
  static int _embyDoviProfileFrom(MediaStream? stream) {
    final sub = stream?.extendedVideoSubType ?? '';
    if (sub.contains('Profile50')) return 5;
    if (sub.contains('Profile76')) return 7;
    if (sub.contains('Profile81')) return 8;
    if (sub.contains('Profile84')) return 8;
    return 0;
  }

  /// 当前活跃音轨的编码名（小写），取不到返回 ''。
  ///
  /// 优先取 mdk 实测（mediaInfo 活跃轨），回退 Emby 元数据。
  String _currentAudioCodec() {
    try {
      final audio = _player.mediaInfo.audio;
      if (audio.isNotEmpty) {
        final act = _player.activeAudioTracks;
        final idx =
            (act.isNotEmpty && act.first >= 0 && act.first < audio.length)
                ? act.first
                : 0;
        final c = audio[idx].codec;
        if (c.isNotEmpty) return c;
      }
    } catch (_) {}
    final act = _player.activeAudioTracks;
    if (act.isNotEmpty &&
        act.first >= 0 &&
        act.first < _embyAudioStreams.length) {
      return _embyAudioStreams[act.first].codec;
    }
    return '';
  }

  /// 按 [AudioFilterPolicy] 刷新 `audio.avfilter`（音轨切换 / 诊断采样 /
  /// 设置变化时调用；值未变化则跳过，避免每秒重复写属性）。
  ///
  /// iOS 上 TrueHD/MLP 经 FFmpeg 解出的 s32/多声道 PCM 在 AudioQueue
  /// 后端无声（上游 mdk-sdk#364 未修），仅 iOS 需要规避滤镜。
  void _applyAudioFilterPolicy({String? codec}) {
    final settings = ref.read(settingsProvider);
    final effectiveCodec = codec ?? _currentAudioCodec();
    final filter = AudioFilterPolicy.resolve(
      codec: effectiveCodec,
      stereoDownmix: settings.stereoDownmix,
      isIOS: Platform.isIOS,
    );
    if (filter == _lastAudioFilter) return;
    _lastAudioFilter = filter;
    _lastAudioFilterCodec = effectiveCodec;
    if (_currentEngine == PlayerEngine.mpv) {
      _player.setProperty('af', filter);
    } else {
      _player.setProperty('audio.avfilter', filter);
    }
    LogService().log(
      'Player',
      '音频滤镜: ${filter.isEmpty ? "(无)" : filter} '
          '| codec=${effectiveCodec.isEmpty ? "未知" : effectiveCodec} '
          '| 降混=${settings.stereoDownmix ? "开" : "关"} 平台=${Platform.isIOS ? "iOS" : "其他"}',
    );
  }

  /// 700（补充 B#4）：预解析下一集取流（临近片尾触发，续播零等待）。
  ///
  /// 只暖 `resolvePlayTarget` 缓存、不切集不改状态；同一集只预取一次。
  /// 飞牛云盘直链需 `play_info` 网络解析，预取收益最大；失败静默（下次
  /// 切集仍走正常解析，不受影响）。
  Future<void> _prefetchNextEpisodeTarget() async {
    if (!_hasEpisodeList || _isSwitchingMedia) return;
    final nextIndex = _currentEpisodeIndex + 1;
    if (nextIndex < 0 || nextIndex >= _episodes.length) return;
    if (!_prefetchedEpisodeIdx.add(nextIndex)) return; // 已预取过
    try {
      final ep = _episodes[nextIndex];
      final embyService =
          ref.read(mediaServerForProvider(widget.serverId));
      final target = await embyService.resolvePlayTarget(
        ep.id,
        mediaSourceId: ep.mediaSourceId,
      );
      _prefetchedPlayTargets[nextIndex] = target;
    } catch (_) {
      // 静默：下次切集走正常解析
    }
  }

  Future<void> _loadEpisodeStream(
    int episodeIndex, {
    int startMs = 0,
    bool resetBudget = true,
  }) async {
    if (episodeIndex < 0 || episodeIndex >= _episodes.length) return;
    final ep = _episodes[episodeIndex];
    final itemId = ep.id;
    final epMediaSourceId = ep.mediaSourceId;
    _beginSkipPromptSuppression();

    // 立即标记就绪，显示视频区域（带黑色遮罩），避免卡在 placeholder
    if (mounted) {
      setState(() {
        _isPlayerReady = true;
      });
    }

    // 先设置 _currentEpisodeIndex，这样 publishPlayInfo 能拿到正确的值
    if (!mounted) return;
    setState(() {
      _currentEpisodeIndex = episodeIndex;
      // 新集开播：解除上一集的播完门，允许本集再触发自动下一集
      _endHandled = false;
      // 新集允许一次新的自动故障转移
      _failoverAttempted = false;
      _reportFailCount = 0;
      // 新集复位同线路重载预算（v1.1.245）；同线路重载复用本路径时
      // 不得复位（否则每轮重载清零退避预算 → 无限循环）。
      if (resetBudget) _streamReload.reset();
      _cancelStallWatchdog();
      // 换集：清空上一集的片头片尾状态，详情到达后重新解析
      _skipLoadSeq++;
      _skipPromptTimer?.cancel();
      _skipPromptTimer = null;
      _skipPromptSegment = null;
      _skipSegments = const [];
      _segmentMediaItem = null;
      _manualSegmentRecord = null;
      _segmentDurationMs = 0;
      _duration = Duration.zero;
      _durationNotifier.value = _duration;
      _position = Duration(milliseconds: startMs > 0 ? startMs : 0);
      _positionNotifier.value = _position;
      _lastSeekCompletedAt = null;
      _showSegmentMarkPanel = false;
      _skipPromptPlaybackWatch.reset();
      _skipController.reset();
    });
    // 弹幕与媒体并行：集索引就绪即拉取（不等整流加载完成，缩短出弹幕时间）
    if (mounted && _danmakuOn) unawaited(_loadDanmaku());
    // 切集后同步原生选集面板高亮（Phase 2）。
    _syncNativePanelData();

    int? fallbackDurationMs;
    try {
      // 来源服务器（集可能来自其他服务器）
      final epServerId = ep.serverId ?? widget.serverId;
      final embyService = ref.read(mediaServerForProvider(epServerId));
      final config = ref.read(embyConfigForProvider(epServerId));

      // 第一步：先获取 Emby 详情（获取 DV 信息，用于解码器选择）
      try {
        final details = (config != null && config.isAuthenticated)
            ? await embyService.getItemDetails(itemId).catchError((e) {
                LogService().log('Player', '获取 Emby 详情失败: $e');
                return null;
              })
            : null;
        if (details != null && mounted) {
          final source = details.mediaSources.firstWhere(
            (s) => s.id == epMediaSourceId,
            orElse: () =>
                details.mediaSources.firstOrNull ??
                MediaSource(id: '', name: ''),
          );
          final detailRunTimeMs =
              details.runTimeTicks != null && details.runTimeTicks! > 0
                  ? details.runTimeTicks! ~/ 10000
                  : 0;
          final sourceRunTimeMs =
              source.runTimeTicks != null && source.runTimeTicks! > 0
                  ? source.runTimeTicks! ~/ 10000
                  : 0;
          if (detailRunTimeMs > 0) {
            fallbackDurationMs = detailRunTimeMs;
          } else if (sourceRunTimeMs > 0) {
            fallbackDurationMs = sourceRunTimeMs;
          }
          final configuredServerId = config?.serverId ?? '';
          _segmentServerId = configuredServerId.isNotEmpty
              ? configuredServerId
              : (epServerId ?? '');
          setState(() {
            _embyAudioStreams = source.audioStreams;
            _embySubtitleStreams = source.subtitleStreams;
            _embyVideoStream = source.videoStream;
            _embyDefaultAudioIndex = source.defaultAudioStreamIndex;
            // 多版本切换数据源：全部版本 + 当前生效版本
            _currentMediaSources = details.mediaSources;
            _activeMediaSourceId = source.id.isEmpty ? null : source.id;
            // 695：徽章/详情面板主数据源（Emby 详情页同源）。
            _currentMediaItem = details;
          });
          // 695：预热——详情一到立刻刷徽章/条目（不等 5s 节流节拍）
          unawaited(_refreshMediaInfo(force: true));
          // 多版本源就绪后同步原生线路面板（Phase 2）。
          _syncNativePanelData();
          await _loadSkipSegments(details);
          if (!mounted) return;
          // iOS TrueHD 无声规避：Emby 元数据已知默认音轨编码，load 前
          // 预写滤镜，不必等 mediaInfo 就绪后的诊断回调（首个缓冲段无声）
          _applyAudioFilterPolicy(codec: source.defaultAudioStream?.codec);
          // 房主换集/加载后流信息更新 → 重广播，观众据此刷新字幕/音轨菜单
          unawaited(_broadcastRoomInfo());
        }
      } catch (_) {}

      // 第二步：探测 DV 解码能力（不覆盖解码器配置）
      await _probeDvCapability();
      await _loadBuildIdentity();

      // 换集：清空上一集的卡顿诊断，避免时间线跨集污染
      _diag.reset();
      _decoderReport = DecoderReport.empty;
      _codecProbeKey = '';

      // 第三步：加载流（prepare 会使用已配置好的解码器）
      if (!mounted) return;
      await _loadStream(
          itemId: itemId,
          mediaSourceId: epMediaSourceId,
          serverId: epServerId,
          startMs: startMs,
          fallbackDurationMs: fallbackDurationMs);

      // 详情缺 RunTimeTicks 时，等播放器时长就绪后再补解析片尾区间
      if (mounted &&
          _segmentMediaItem != null &&
          _segmentDurationMs <= 0 &&
          _duration.inMilliseconds > 0) {
        await _loadSkipSegments(_segmentMediaItem!, resetController: false);
      }

      // _loadStream 已在 updateTexture() 后设置播放状态，此处仅同步 UI
      if (mounted) {
        _syncPlayState();
      }
    } catch (e) {
      LogService().log('Player', '_loadEpisodeStream 异常: $e');
    }

    // 无论成功或失败，都标记播放器已就绪，避免卡在 placeholder
    if (mounted) {
      setState(() {
        _isPlayerReady = true;
      });
    }

    if (!mounted) return;
    _rebuildGroups();

    // 不做 setNext 预加载（gapless）：MediaStatus.end → _switchToEpisode
    // 是自动连播的既定路径（v1.0.92 曾因 gapless 导致切集自动播放丢失
    // 而回退），setNext 与之并存会造成双重换源——mdk 先 gapless 过渡、
    // end 处理器又硬切 media，既爆音又重复加载。
  }

  /// 同步视频原生尺寸：**mediaInfo 直读优先**，textureSize 兜底。
  ///
  /// 换序动机（v1.1.82，himi_logs_5 实测）：textureSize 依赖 fvp 的
  /// loaded/decoder.video 事件填 completer，SurfaceView 档切集时可能
  /// 整 3 秒超时才回退 mediaInfo——期间帧已就绪、view 未挂，surface
  /// 迟到是 renderer 定格根因之一。mediaInfo 在 prepare 返回后即可用，
  /// 与 textureSize 同源（均读 mediaInfo.video + par/rotation），即时
  /// resolve 消除固定 3 秒卡顿。mediaInfo 未就绪时才等 textureSize
  /// （3 秒兜底），二者皆空走 1 秒重试链。
  ///
  /// 尺寸变化时：texture/tunnel 档普通 setState；SurfaceView 档且旧
  /// view 在场则走 [_remountSurfaceView] 两阶段重建（同尺寸不拆）。
  Future<void> _syncVideoNativeSize() async {
    final sw = Stopwatch()..start();
    Size? size = _readMediaInfoVideoSize();
    var source = 'mediaInfo';
    if (size == null) {
      try {
        size = await _player.textureSize.timeout(const Duration(seconds: 3));
        source = size != null ? 'textureSize' : 'timeout';
      } catch (_) {
        source = 'timeout';
      }
      if (!mounted || _disposed) return;
      size ??= _readMediaInfoVideoSize();
      if (size != null) source = 'mediaInfo(兜底)';
    }
    if (!mounted || _disposed) return;
    if (size == null) {
      _scheduleVideoSizeRetry();
      LogService().log('Diag',
          '尺寸同步: 未就绪 (${sw.elapsedMilliseconds}ms) → 1s 后重试 #$_videoSizeRetry');
      return;
    }
    _videoSizeRetry = 0;
    final old = _videoNativeSize;
    if (old == size) {
      LogService()
          .log('Diag', '尺寸同步: $source $size 无变化 (${sw.elapsedMilliseconds}ms)');
      return;
    }
    final remount = PlayerScreen.surfaceViewNeedsRemount(
      output: _effectiveVideoOutput(),
      oldSize: old,
      newSize: size,
    );
    LogService().log(
        'Diag',
        '尺寸同步: $source ${old ?? '(首播)'} → $size '
            '(${sw.elapsedMilliseconds}ms) remount=$remount');
    if (remount) {
      await _remountSurfaceView(applySize: size);
      return;
    }
    setState(() {
      _videoNativeSize = size;
    });
    _applyVideoAvfilter(size);
    // 694：尺寸就绪 → 4K 守卫可判定，重放 Anime4K（签名不变化时跳过）。
    unawaited(_applyAnime4K());
    unawaited(_applySdrToHdr());
    unawaited(_applyDvFel());
    unawaited(_applyAudioPassthrough());
    // 尺寸/媒体信息就绪 → 运行期复核 HDR（自动路由依据）
    _refreshHdrContent();
    _nudgeOverlayRepaint('尺寸变更 ${size.width.toInt()}x${size.height.toInt()}');
  }

  /// SurfaceView 附着/尺寸变更后补一帧空 setState（postFrame）。
  ///
  /// hybrid composition 下平台视图重挂或改尺寸时，Flutter 浮层可能停在
  /// 上一次合成（控制条被视频层盖住半截的"旧帧残留"，Android TV 盒子
  /// 起播卡顿恢复窗口实测）；补一帧让引擎重新合成浮层。日志留证便于
  /// 真机核对时间线。
  void _nudgeOverlayRepaint(String reason) {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      LogService().log('Diag', '补帧刷新浮层: $reason');
      setState(() {});
    });
  }

  /// 尺寸未就绪时 1 秒后重试（最多 10 次）：覆盖 decoder.video /
  /// mediaInfo 晚于起播到达的场景；单链防抖避免多入口叠加定时器。
  void _scheduleVideoSizeRetry() {
    if (_videoSizeRetryPending || _videoSizeRetry >= 10) return;
    _videoSizeRetryPending = true;
    _videoSizeRetry++;
    Future.delayed(const Duration(seconds: 1), () {
      _videoSizeRetryPending = false;
      if (mounted) _syncVideoNativeSize();
    });
  }

  /// 等待 SurfaceView 完成 surfaceCreated 绑定（tunnel 档
  /// setDecoders(surface) 在此重开解码器）后再起播。
  /// 非 SurfaceView 档立即返回 true。
  Future<bool> _waitSurfaceCreated() async {
    if (_usesMpvNativeSurface) return true;
    if (!_usesSurfaceView) return true;
    return PlayerScreen.waitUntil(() => _surfaceViewCreated || !mounted);
  }

  /// SurfaceView 必要重建（分辨率变化 / EGL tunnel 翻转）的两阶段收口：
  ///
  /// 1. **detach**：卸下 platform view → surfaceDestroyed 异步到达 →
  ///    native `updateNativeSurface(nullptr)` 解绑落定；
  /// 2. **settle 300ms**：确保 destroy 不会晚到打掉即将创建的新 view；
  /// 3. **attach**：epoch+1（key 变化）挂新 view，[applySize] 生效后
  ///    等 surfaceCreated 绑定。
  ///
  /// 同分辨率切集**不走这里**——view 全程复用（v1.1.82 根修：迟到
  /// surface + EGL 上下文重建会让 mdk renderer 永久丢帧、画面定格）。
  Future<bool> _remountSurfaceView({Size? applySize}) async {
    if (!mounted || !_usesSurfaceView) return true;
    LogService()
        .log('Diag', 'surface 两阶段重建: detach (epoch=$_videoSurfaceEpoch)');
    setState(() {
      _surfaceDetached = true;
      _surfaceViewCreated = false;
    });
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return false;
    setState(() {
      _videoSurfaceEpoch++;
      _surfaceDetached = false;
      if (applySize != null) {
        _videoNativeSize = applySize;
        _applyVideoAvfilter(applySize);
        // 694：同上，重建后按新尺寸重放 Anime4K。
        unawaited(_applyAnime4K());
        unawaited(_applySdrToHdr());
        unawaited(_applyDvFel());
        unawaited(_applyAudioPassthrough());
      }
    });
    LogService().log('Diag',
        'surface 两阶段重建: attach (epoch=$_videoSurfaceEpoch, size=$applySize)');
    _nudgeOverlayRepaint('surface attach (epoch=$_videoSurfaceEpoch)');
    final ok = await _waitSurfaceCreated();
    if (ok)
      _nudgeOverlayRepaint('surfaceCreated 后 (epoch=$_videoSurfaceEpoch)');
    return ok;
  }

  /// mediaInfo 直读视频尺寸（textureSize 超时后的回退源）。
  /// 取最宽流，[resolveVideoSize] 统一 par/rotation 规则；无效 → null。
  Size? _readMediaInfoVideoSize() {
    try {
      final videos = _player.mediaInfo.video;
      if (videos.isEmpty) return null;
      var v = videos.first;
      for (final i in videos) {
        if (i.width > v.width) v = i;
      }
      return PlayerScreen.resolveVideoSize(
        width: v.width,
        height: v.height,
        par: v.par,
        rotation: v.rotation,
      );
    } catch (_) {
      return null;
    }
  }

  /// 上次写入 mdk 的 `video.avfilter` 值，用于去重（尺寸同步可多次触发）。
  String? _lastVideoFilter;

  /// 非标尺寸规范化滤镜（v1.1.70 实验）：任一维非 8 对齐时在解码后
  /// scale 补到 16 对齐（3840x1598 黑屏 vs 3840x2160/1080p 正常的
  /// 根因验证 + 规避一体；8 对齐触发条件放过全部正常片源）。
  /// 触发值变化时显式写入，对齐时显式清空（换片尺寸变小路径）。
  void _applyVideoAvfilter(Size size) {
    if (_currentEngine == PlayerEngine.mpv) return;
    final filter = VideoAvfilterPolicy.resolve(
      size.width.toInt(),
      size.height.toInt(),
    );
    if (filter == _lastVideoFilter) return;
    _lastVideoFilter = filter;
    _player.setProperty('video.avfilter', filter ?? '');
    LogService().log(
      'Player',
      '视频滤镜: ${filter ?? "(无)"} '
          '| 尺寸=${size.width.toInt()}x${size.height.toInt()}',
    );
  }

  /// 滤镜取证文案：面板/导出用，区分「没触发过」vs「对齐已清」vs 实际串。
  String get _videoFilterText {
    final f = _lastVideoFilter;
    if (f == null) return '(未写入)';
    return f.isEmpty ? '(无)' : f;
  }

  /// 当前生效的视频输出通道（见 [AppSettings.eglAwareVideoOutput]）。
  /// EGL 故障进程级持久：故障后默认进片直写 SurfaceView（不再先建
  /// texture GL，避免每次进片重复触发 3004 + 自愈 race 闪退）；
  /// 用户手动改过输出则尊重手动选择（texture 档对照实验逃生口）。
  ///
  /// 再经 [AppSettings.routeVideoOutput] 按内容自动路由：HDR/10-bit 内容
  /// 直写会 wedge/卡顿（mdk#361），故降级为同载体 GL 路径。
  /// 1.1.198 起受 hdrGlWorkaround 开关控制（关 = 不降级，A/B 基线）。
  String _effectiveVideoOutput() {
    // Erika / MPV 档：固定 texture（引擎自管理渲染，无 tunnel/surfaceView）
    if (_currentEngine == PlayerEngine.erika ||
        _currentEngine == PlayerEngine.mpv) {
      return 'texture';
    }
    final settings = ref.read(settingsProvider);
    final base = AppSettings.eglAwareVideoOutput(
      settings.videoOutput,
      eglFault: eglFaultDetector.fault,
      userSet: settings.videoOutputUserSet,
    );
    final routed = AppSettings.routeVideoOutput(base,
        isHdr: _hdrContent, enabled: settings.hdrGlWorkaround);
    // 10-bit 内容兜底（启动能力评估）：设备实测 GL 10-bit 纹理不可用
    // （EGL 正常但 R16/16F/RGB10A2 上传全失败）时强制直写，绕开 GL
    // 渲染器；未探测/未实测不介入（respect 历史行为与用户手动档）。
    final profile = ref.read(deviceProfileProvider);
    return AppSettings.tenBitAwareVideoOutput(
      routed,
      tenBit: _is10BitContent,
      gl10BitOk: !profile.tenBitGlBroken,
      userSet: settings.videoOutputUserSet,
    );
  }

  /// DV 内容的目标输出色彩空间（非 DV 返回 null，交由
  /// [_shouldForceSdrToneMap] 常规路径处理）。
  ///
  /// Android 按显示 HDR10 能力、Windows 恒 d3d11 HDR、iOS 不设置
  /// （见 [dvOutputColorSpace]）。
  AdapterColorSpace? _dvOutputColorSpace() {
    if (!_isDvContent) return null;
    return PlayerScreen.dvOutputColorSpace(
      platform: defaultTargetPlatform,
      display: ref.read(deviceProfileProvider).display,
    );
  }

  /// 是否强制 SDR tone map（`setColorSpace(bt709)`）。
  ///
  /// 仅 Android + hdrGlWorkaround 开关开启时强制（mdk-sdk#361 /
  /// fvp#379 workaround）：Flutter 纹理恒 SDR，mdk 默认 auto 会为 HDR10
  /// 内容建 bt2020_pq 表面，导致 SDR 面板发白 + 丢帧 + 纹理黑屏。此法
  /// 仅在显示不具备 HDR 能力时强制，避免误伤 HDR 屏（videoout.hdr 恒 0）。
  bool _shouldForceSdrToneMap() {
    if (!Platform.isAndroid) return false;
    final settings = ref.read(settingsProvider);
    if (!settings.hdrGlWorkaround) return false;
    return !ref.read(deviceProfileProvider).mdkHdrPassthroughCapable;
  }

  /// 按内容应用输出色彩空间（`Player.set(ColorSpace)`）。
  ///
  /// - DV 内容：走 [dvOutputColorSpace]（Android 按显示 HDR10 能力 /
  ///   Windows 恒 HDR / iOS 返回 null 不设置）。
  /// - 非 DV HDR（HDR10/HLG）：走 [HdrOutputPolicy]——显示 + 载体均支持
  ///   时真 HDR 输出（`bt2100PQ`/`bt2100hlg`），否则 `bt709` tone map。
  ///   该分支**默认生效**，不受 `hdrGlWorkaround` 实验开关门控。
  /// - 非 HDR：仅 [._shouldForceSdrToneMap] 时强制 SDR（保持既有行为）。
  void _applyOutputColorSpace() {
    final dv = _dvOutputColorSpace();
    if (dv != null) {
      _player.setColorSpace(dv);
      LogService().log('Player', 'DV 输出色彩空间: ${dv.name}');
      return;
    }
    final profile = ref.read(deviceProfileProvider);
    final hdr = PlayerScreen.resolveHdrOutputColorSpace(
      platform: defaultTargetPlatform,
      dv: _isDvContent,
      hdr: _hdrContent,
      hlg: _isHlgContent,
      surfaceView: _usesSurfaceView,
      display: profile.display,
    );
    if (hdr != null) {
      _player.setColorSpace(hdr);
      LogService().log(
        'Player',
        'HDR 输出色彩空间: ${hdr.name}'
            '（内容=${_isHlgContent ? "HLG" : "HDR10"}'
            ' 显示=${profile.display.display} 载体=${_usesSurfaceView ? "SurfaceView" : "纹理"}）',
      );
      return;
    }
    if (_shouldForceSdrToneMap()) {
      _player.setColorSpace(PlayerScreen.outputColorSpace());
      LogService().log('Player', '输出色彩空间: bt709（SDR tone map）');
    }
  }

  /// 显示器物理尺寸（渲染夹紧目标）：Android 优先原生探测（TV UI 层
  /// 常只报 1080p，须取真实输出模式）；未取得/iOS 回退 MediaQuery×dpr。
  Size? _clampDisplayPhysical() {
    final physical = _displayPhysical;
    if (physical != null && physical.width > 0 && physical.height > 0) {
      return physical;
    }
    final mq = MediaQuery.maybeOf(context);
    if (mq == null) return null;
    final s = mq.size * mq.devicePixelRatio;
    return s.width > 0 && s.height > 0 ? s : null;
  }

  /// 渲染尺寸夹紧：把 [videoSize] contain-fit 到显示器物理尺寸。
  ///
  /// 仅 HDR 内容 + hdrGlWorkaround 开关开启时生效（fvp#379 size clamp）。
  /// 高分辨率内容（4K60 等）在弱 GPU 设备上以原生尺寸过 GL 会丢帧；
  /// 夹到显示器物理尺寸后像素量最多降 4 倍，画质无感（显示器物理
  /// 像素就那么多）。视频未超过显示尺寸返回 null（保持原生）。
  /// 仅 SurfaceView 档使用（纹理档恒原生尺寸）。
  Size? _clampedRenderSize(Size videoSize) {
    if (!_hdrContent) return null;
    if (!ref.read(settingsProvider).hdrGlWorkaround) return null;
    final display = _clampDisplayPhysical();
    if (display == null) return null;
    return RenderTargetClamp.compute(
      displayPhysical: display,
      videoSize: videoSize,
    );
  }

  /// 判定并闩锁 [HDR 内容][_hdrContent]（Emby 元数据 + 运行期 mediaInfo）。
  ///
  /// 运行期优先于元数据（Emby 常把 HDR 片标成 SDR）。一旦判定为 HDR 保持
  /// 不回退；判定翻转时刷新视频输出（可能切换载体：直写→同载体 GL）。
  /// 判定为 HDR 时回写面板 `_hdrType`（1.1.187）：Emby 误标 SDR 的
  /// strm/重封装项以运行期 colorSpace 为准，保证面板取证与路由一致。
  void _refreshHdrContent() {
    // 699：Emby DV 标志补设（赋值时机断链修复——详情数据到达后才有
    // _embyVideoStream，此处统一刷新；_applyDvFel 另有现算双保险）。
    // dvContent 同补：调试面板「非 DV 内容」误报的根因（只在 _loadStream
    // 设一次，_embyVideoStream 未就绪时赋 false 后永不补）。
    final p0 = _player;
    if (p0 is MpvPlayerAdapter) {
      p0.embyDoviProfile = _embyDoviProfileFrom(_embyVideoStream);
      p0.dvContent = _embyVideoStream?.isDolbyVision == true;
    }
    if (_hdrContent) return;
    var hdr = _embyVideoStream?.isHDR == true ||
        _embyVideoStream?.isDolbyVision == true;
    var runtimeLabel = '';
    if (!hdr) {
      try {
        final videos = _player.mediaInfo.video;
        if (videos.isNotEmpty) {
          final c = videos.first;
          final cs = c.colorSpace;
          // HDR 只认色彩信息（误判修复）：10-bit 像素格式（p010/
          // yuv420p10le）在 bt709 下是 10-bit SDR，不是 HDR——旧实现
          // 把它当 HDR 导致盒子 64 位 APK 误路由/误降级黑屏。
          hdr = cs == AdapterColorSpace.bt2100PQ ||
              cs == AdapterColorSpace.bt2100hlg ||
              c.doviProfile > 0;
          if (hdr) {
            if (c.doviProfile > 0) {
              runtimeLabel = 'Dolby Vision';
            } else if (cs == AdapterColorSpace.bt2100PQ) {
              runtimeLabel = 'HDR10';
            } else if (cs == AdapterColorSpace.bt2100hlg) {
              runtimeLabel = 'HLG';
              // HLG 闩锁（HLG 不计入 isHDR，但需驱动非 DV HDR 输出策略）
              _hlgContent = true;
            } else {
              runtimeLabel = 'HDR10';
            }
          } else if (!_is10BitContent &&
              AppSettings.is10BitPixelFormat(c.formatName)) {
            // 10-bit SDR（bt709+p010 等）闩锁：非 HDR，但输出决策需
            // 参考设备 GL 10-bit 纹理能力（`_effectiveVideoOutput`）。
            _is10BitContent = true;
            LogService().log('Player',
                '10-bit SDR 内容判定: ${c.formatName}（非 HDR，按 GL 10-bit 纹理能力兜底输出）');
            if (mounted) {
              setState(() {});
              unawaited(_applyVideoOutputMode());
            }
          }
        }
      } catch (_) {}
    }
    if (!hdr || !mounted) return;
    // Emby 标签非 SDR 时保留（含 DV Profile 等更精确信息）；
    // Emby 误标 SDR 时以运行期判定回写面板。
    final embyLabel = _embyVideoStream?.hdrLabel ?? 'SDR';
    final panelLabel = embyLabel != 'SDR'
        ? embyLabel
        : (runtimeLabel.isNotEmpty ? runtimeLabel : embyLabel);
    LogService().log('Player',
        'HDR 内容判定: true（元数据=$embyLabel 运行期=${runtimeLabel.isEmpty ? "-" : runtimeLabel}）');
    setState(() {
      _hdrContent = true;
      _hdrType = panelLabel;
    });
    _applyMpvContentHints();
    // HDR image=0 实验（1.1.190 官方 setDecoders 方式）：运行期判定
    // HDR（Emby 误标 SDR 的 strm/重封装项）兜底注入。属性内嵌在解码
    // 器名中，不受 mdk 内部 video.decoder=scale=WxH 覆写影响。
    // low_latency=1 实验（1.1.192）：同样兜底注入。
    if (Platform.isAndroid) {
      final s = ref.read(settingsProvider);
      final expNoImage = s.videoDecoderNoImage;
      final expLowLatency = s.videoDecoderLowLatency;
      if (expNoImage || expLowLatency) {
        // 694：MDK 硬编码硬解（忽略解码档，用户拍板）。
        var decoders = DecodeModeService.resolveDecoders(
            _effectiveDecodeMode(s.decodeMode));
        if (expNoImage) {
          decoders = PlayerScreen.mergeDecoderListImage(decoders, '0');
          LogService().log('Player',
              'HDR image=0 实验: 运行期判定 HDR → videoDecoders $decoders（下次起播生效）');
        }
        if (expLowLatency) {
          decoders = PlayerScreen.mergeDecoderLowLatency(decoders);
          LogService().log('Player',
              'low_latency=1 实验: 运行期判定 HDR → videoDecoders $decoders（下次起播生效）');
        }
        _player.videoDecoders = decoders;
      }
    }
    // 路由可能改变实际输出档位（如 surfaceViewDirect→surfaceView）→ 重应用
    unawaited(_applyVideoOutputMode());
    // 运行期才判定 HDR/HLG（Emby 误标 SDR）→ 补设输出色彩空间
    // （非 DV HDR：HDR10→PQ / HLG→HLG / 否则 tone map）。
    _applyOutputColorSpace();
  }

  /// 当前 MPV 输出是否走原生 Surface（平台视图）。
  bool get _usesMpvNativeSurface =>
      _currentEngine == PlayerEngine.mpv &&
      _player is MpvPlayerAdapter &&
      (_player as MpvPlayerAdapter).usesNativeSurface;

  /// MPV 实际视频路径（用于诊断和切换判断）。
  String get _mpvActualVideoPath {
    if (_currentEngine == PlayerEngine.mpv && _player is MpvPlayerAdapter) {
      return (_player as MpvPlayerAdapter).mpvActualVideoOutput;
    }
    return _effectiveVideoOutput();
  }

  /// 当前档位是否走 SurfaceView 平台视图通道（普通档或直写档）。
  bool get _usesSurfaceView =>
      AppSettings.isSurfaceViewMode(_effectiveVideoOutput());

  /// SurfaceView 直写档：解码器直写 SurfaceView 的 ANativeWindow，绕开
  /// mdk GL 渲染器与 Flutter 纹理合成（4K HDR 高负载下最省的路径）。
  bool get _surfaceViewDirect => _effectiveVideoOutput() == 'surfaceViewDirect';

  /// 当前 SurfaceView 视图是否以直写参数构建（与视图 `tunnel` 参数、
  /// 渲染兜底共用 [PlayerScreen.surfaceViewDirectWrite] 单一来源防漂移）。
  bool get _surfaceViewDirectWrite => PlayerScreen.surfaceViewDirectWrite(
        usesSurfaceView: _usesSurfaceView,
        surfaceViewDirect: _surfaceViewDirect,
        eglFault: eglFaultDetector.fault,
      );

  /// 视频输出是否就绪：纹理通道看 textureId；SurfaceView 通道无纹理，
  /// 媒体信息拿到视频尺寸即就绪。
  bool _videoOutputReady() {
    if (_currentEngine == PlayerEngine.erika) {
      // Erika 使用原生 view，不注册 Flutter texture；页面/媒体就绪即可起播。
      return _isPlayerReady;
    }
    if (_currentEngine == PlayerEngine.mpv) {
      return _player.textureId.value != null;
    }
    if (_usesSurfaceView) {
      // textureSize 可能仍在超时等待中：mediaInfo 已有有效尺寸即视为
      // 可起播（观众路径据此决定 state=playing，不能卡到尺寸 future）
      return _videoNativeSize != null || _readMediaInfoVideoSize() != null;
    }
    return _player.textureId.value != null;
  }

  /// EGL 故障自愈（真机黑屏根因）：设备 EGL 无法满足 mdk 的 config
  /// attrib（`EGL ERROR (3004)`/`No EGL config found`）→ GL presenter
  /// 无效 → 解码 buffer 全部 not rendered → 黑屏。
  ///
  /// 自愈目标是 **SurfaceView 直写**（himi_logs_2 实测纹理档直写
  /// SurfaceTexture 也黑——帧未消费 29 秒后 decode error）：SurfaceView
  /// 的 buffer queue 由窗口系统合成，既不经 mdk EGL 也不经 Flutter
  /// 纹理/合成，是该故障下唯一完全隔离的通路。切档后 build 里
  /// `tunnel: eglFaultDetector.fault` 使 key 变化强制 platform view
  /// 按直写参数重建。
  ///
  /// 幂等：`_eglFaultHandled` 防重入；已在 SurfaceView 档则仅强制
  /// rebuild（surface 可能已按 tunnel=false 建立）。
  /// v1.1.75：播放中自愈静音——不再弹 SnackBar（3 条提示全删），
  /// 提示只留诊断面板 `_diag.note` 与日志，切档/落盘行为不变。
  void _onEglFault() {
    if (_eglFaultHandled || !mounted) return;
    _eglFaultHandled = true;
    LogService().log('Player', '检测到 EGL 初始化失败（设备 GL 驱动不兼容）');
    // 跨重启持久化：本次为冷启动首次故障（texture GL 已创建 → 可能已
    // 触发 stop race），落盘后下次启动直接直写，此后不再有自愈流程。
    unawaited(ref.read(settingsProvider.notifier).update(eglFaultSeen: true));
    final settings = ref.read(settingsProvider);
    // 尊重手动选择（v1.1.72）：用户改过输出档位则不写回 surfaceView，
    // 保留 texture 档对照实验逃生口；未手动才执行老自愈自动切档。
    final writeBack = AppSettings.eglFaultWriteBack(settings.videoOutput,
        userSet: settings.videoOutputUserSet);
    if (writeBack != null) {
      ref.read(settingsProvider.notifier).update(videoOutput: writeBack);
      _diag.note('EGL 初始化失败 → 切换 SurfaceView 直写（重启后完全生效）');
    } else {
      final manual = settings.videoOutputUserSet;
      _diag.note(manual
          ? 'EGL 初始化失败 → 保持手动档位（若画面异常请切 SurfaceView）'
          : 'EGL 初始化失败 → 保持当前档位');
    }
    if (mounted) setState(() {});
    // 冷启动首次故障不做 stop/重建自愈（v1.1.69 定案）：himi_logs_4 中
    // stop 与 native EGL 创建流程并发是偶发 native crash 主嫌（卡
    // 00:00 后闪退回桌面）。故障已落盘 eglFaultSeen → 本次仅记日志+
    // 按需切档，下次启动按 eglFaultSeen/userSet 决定档位。
    //
    // tunnel 参数变化（tunnel: eglFaultDetector.fault 进 surfaceKey）
    // 会让 view key 失配：两阶段重建让 destroy 先落定再挂直写参数，
    // 防同帧拆建竞态（EGL 翻转是播放中唯一会改 key 的路径）。
    if (_usesSurfaceView && _videoNativeSize != null && !_surfaceDetached) {
      unawaited(_remountSurfaceView());
    }
    if (mounted) setState(() {});
  }

  /// 喂渲染风暴检测器；命中（1s 内丢帧达阈值）写诊断日志与时间线。
  /// 只记日志不动作（v1.1.82 定案：主动重挂 view 可能触发同一 mdk
  /// renderer 缺陷）。log handler 可能来自 mdk 内部线程，LogService/
  /// _diag 均为纯 Dart 集合，可直接调用。
  void _feedRenderStorm(String message) {
    final line = _renderStorm.feed(message);
    if (line == null) return;
    _diag.note(line);
    LogService().log('Diag', line);
  }

  /// 喂 EGL 检测器；检测器已置位而本页面尚未自愈时补一次自愈
  /// （log handler 可能来自 mdk 内部线程回调，widget 操作须回到
  /// Dart 事件循环）。
  ///
  /// 不能只看 [EglFaultDetector.feed] 的返回值：一次性命中语义下，
  /// 首个故障签名可能已被 main 全局 handler 或本页面此前实例消费
  /// （feed 返回 false），而 view 仍按 tunnel=false（GL）建过——不
  /// 自愈会停在 GL 路径黑屏（「有时一直黑」根因之一）。触发时
  /// `_onEglFault` 自带 `_eglFaultHandled` 防重入 / `mounted` 守卫。
  ///
  /// v1.2.14 会话级守卫（[PlayerScreen.shouldTriggerEglHeal]）：会话开始
  /// 前已置位的故障不触发——持久标记设备 view 已按直写参数构建，误自愈
  /// 只会做无谓重建并制造起播 renderer 丢帧竞态；仅会话内新故障触发。
  void _feedEglDetector(String message) {
    eglFaultDetector.feed(message);
    if (PlayerScreen.shouldTriggerEglHeal(
      fault: eglFaultDetector.fault,
      handled: _eglFaultHandled,
      faultAtSessionStart: _eglFaultAtSessionStart,
    )) {
      Future.microtask(_onEglFault);
    }
  }

  /// 设置切换视频输出档位后的即时应用（由 build 里的 ref.listen 触发）。
  ///
  /// - 切到 SurfaceView：释放纹理（platform view 通道不经 Flutter 合成），
  ///   widget 分支随后重建出 fvp/video-view；
  /// - 切到纹理/直通：platform view 由 widget 分支卸载（surfaceDestroyed
  ///   自动释放原生 surface），随后按新档位重建纹理。
  Future<void> _applyVideoOutputMode() async {
    if (!mounted) return;
    final mode = _effectiveVideoOutput();
    final loggedMode =
        _currentEngine == PlayerEngine.mpv ? 'mpv:$_mpvActualVideoPath' : mode;
    final rawOutput = ref.read(settingsProvider).videoOutput;
    final tvMode = ref.read(settingsProvider).tvMode;
    // 694 诊断：TV 模式会强制 videoOutput=surfaceView（_applyTvDefaults），
    // 档位切换连带 _surfaceViewCreated 复位——黑屏排查需看清这条触发链。
    LogService().log('Player',
        '视频输出档位切换 → $loggedMode (raw=$rawOutput tvMode=$tvMode surfaceCreated 复位)',
        sync: true);
    // 档位切换销毁/重建 platform view：绑定标志复位，下次起播重新等待
    _surfaceViewCreated = false;
    if (_usesSurfaceView) {
      if (_player.textureId.value != null) {
        try {
          await _player
              .updateTexture(width: -1)
              .timeout(const Duration(seconds: 3));
        } catch (e) {
          LogService().log('Player', '释放纹理失败: $e');
        }
        _textureOutputApplied = null;
      }
    } else {
      // 档位变化需要按 tunnel 参数重建；_ensureTexture 内部比对
      // _textureOutputApplied 决定是否释放重建。
      await _ensureTexture();
    }
    if (mounted) setState(() {});
  }

  /// 确保纹理存在：首次播放时创建，后续复用现有纹理避免黑屏
  ///
  /// 按设置档位区分：
  /// - 'texture' / 'tunnel'：创建（或在 tunnel 档位变化时重建）纹理，
  ///   tunnel 档位走 updateTexture(tunnel: true)——解码器直写
  ///   SurfaceTexture，绕过 mdk GL 渲染器；
  /// - 'surfaceView' / 'surfaceViewDirect'：不创建纹理，反向释放已存在
  ///   的纹理（platform view 通道由 _buildVideoArea 构建 fvp/video-view）。
  ///
  /// 落盘 updateTexture 返回值/textureId/textureSize/视频流数：
  /// iOS 曾出现「无画面」，纹理链路是否走通全靠这行取证——
  /// 返回 -1 表示 fvp 内部 _videoSize 未就绪（媒体未 loaded 或
  /// 视频流为空），此时纹理恒为 null，UI 永远转圈。
  Future<void> _ensureTexture() async {
    if (!mounted || _disposed) return;
    // MPV 原生 Surface 由 MpvSession 自己管理，不走 Flutter 纹理。
    if (_usesMpvNativeSurface) return;
    final mode = _effectiveVideoOutput();

    if (_usesSurfaceView) {
      if (_player.textureId.value != null) {
        try {
          await _player
              .updateTexture(width: -1)
              .timeout(const Duration(seconds: 3));
        } catch (_) {}
        _textureOutputApplied = null;
        if (!mounted || _disposed) return;
        LogService().log('Player', 'SurfaceView 通道：已释放纹理');
      }
      return;
    }

    final tunnel = mode == 'tunnel';
    if (_player.textureId.value != null) {
      if (_textureOutputApplied == mode) return;
      // 档位（tunnel 开关）变化：释放旧纹理后按新参数重建
      LogService().log('Player', '纹理档位 $_textureOutputApplied → $mode，重建纹理');
      try {
        await _player
            .updateTexture(width: -1)
            .timeout(const Duration(seconds: 3));
      } catch (_) {}
      _textureOutputApplied = null;
    }
    if (!mounted || _disposed) return;
    // 播中尺寸变化不重建纹理（_textureOutputApplied 按档位去重），
    // 规避「释放+重建」黑屏族问题（958fcb7/6f2fb5b 教训）。
    // 渲染尺寸夹紧仅在 SurfaceView 档生效（fvp#379 size clamp），
    // 纹理档恒传 null 让 mdk 使用原生尺寸。
    try {
      final texId = await _player
          .updateTexture(
            width: null,
            height: null,
            tunnel: tunnel,
          )
          .timeout(const Duration(seconds: 5));
      if (!mounted || _disposed) return;
      // 返回 -1 说明 _videoSize 未 resolve：短暂等待 loaded 事件后重试一次
      if (texId < 0) {
        LogService().log('Player', 'updateTexture 返回 $texId，200ms 后重试');
        await Future.delayed(const Duration(milliseconds: 200));
        if (!mounted || _disposed) return;
        if (_player.textureId.value == null) {
          await _player
              .updateTexture(
                width: null,
                height: null,
                tunnel: tunnel,
              )
              .timeout(const Duration(seconds: 5));
          if (!mounted || _disposed) return;
        }
      }
      if (_player.textureId.value != null) _textureOutputApplied = mode;
      String videoStreams = '?';
      try {
        videoStreams = '${_player.mediaInfo.video.length} 路';
      } catch (_) {}
      LogService().log(
          'Player',
          '纹理: 返回 $texId, textureId ${_player.textureId.value}, '
              '视频流 $videoStreams, tunnel $tunnel');
    } catch (e) {
      LogService().log('Player', 'updateTexture 失败: $e');
    }
  }

  /// 换源渐出：仅在有声音播放时渐出到 0，避免首播/暂停态做无意义延迟。
  /// 返回是否真的执行了渐出（调用方据此决定是否渐入）。
  Future<bool> _fadeOutForSwitch() async {
    if (_player.state != AdapterPlaybackState.playing) return false;
    final from = _player.volume;
    if (from <= 0) return false;
    // 渐出前记录用户目标音量：窗口内 _volume 若被污染，渐入仍收敛到此值
    _volGuard.markFadeOutStart(_volume / 100);
    await _fader.fadeTo((v) {
      if (mounted) _player.volume = v;
    }, from, 0);
    return true;
  }

  /// 起播渐入：从当前音量（渐出后为 0）线性恢复到用户音量。
  /// 目标以 [SwitchVolumeGuard] 记录值优先（防换源窗口回写污染）；
  /// 已在目标音量时直接跳过（首播、未渐出的换源均走此短路）。
  Future<void> _fadeInForSwitch() async {
    if (!mounted) return;
    final target = _volGuard.fadeInTarget(_volume / 100);
    final from = _player.volume;
    if ((from - target).abs() >= 0.001) {
      await _fader.fadeTo((v) {
        if (mounted) _player.volume = v;
      }, from, target);
    }
    // 渐入结束（含短路）即换源音量窗口关闭；期间 _volume 可能已被
    // 污染为 0，此处对齐回目标（其后 switching 尚未清除时回写仍被挡），
    // 残留的 switching 期回写会写入 player.volume(=target) 自洽值。
    _volGuard.endSwitch();
    if (mounted && (_volume / 100 - target).abs() >= 0.001) {
      _volume = target * 100;
      _volumeNotifier.value = _volume;
    }
  }

  /// 截帧取证（面板相机按钮）：mdk snapshot 双调用后取平均亮度。
  ///
  /// mdk wiki：首调常因无已渲染帧返回 null，须连调两次。判读：
  /// - 亮度非黑 → mdk 已渲染出帧，黑屏在 Flutter 合成侧（SurfaceView 档可解）；
  /// - null/全黑 → mdk 渲染输出即黑（tunnel/解码侧问题）。
  /// tunnel 档无 GL 渲染器不支持回读，直接标注。
  Future<void> _probeSnapshot() async {
    if (!mounted) return;
    final now = DateTime.now();
    if (_lastSnapshotAt != null &&
        now.difference(_lastSnapshotAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastSnapshotAt = now;
    setState(() => _snapshotInfo = '取帧中…');
    try {
      if (_effectiveVideoOutput() == 'tunnel' || _surfaceViewDirect) {
        setState(() => _snapshotInfo = '直写档无渲染器，不支持回读');
        return;
      }
      // wiki：首调往往无帧；3s 超时防黑屏设备 readback 挂死（实测
      // 该机型纹理档 snapshot 触发 native crash，按钮已在 Android 隐藏）
      await _player.snapshot().timeout(const Duration(seconds: 3));
      if (!mounted) return;
      final data = await _player.snapshot().timeout(const Duration(seconds: 3));
      if (!mounted) return;
      if (data == null || data.isEmpty) {
        setState(() => _snapshotInfo = 'null（无已渲染帧）');
      } else {
        final lum = SnapshotProbe.avgLuminancePercent(data);
        setState(() =>
            _snapshotInfo = '${data.length}B · 亮度 ${lum.toStringAsFixed(1)}%');
      }
    } catch (e) {
      if (mounted) setState(() => _snapshotInfo = '失败: $e');
    }
    if (mounted) LogService().log('Diag', '截帧: $_snapshotInfo');
  }

  /// 原生播放器 UI 接线：状态监听（翻转时重建视频区）+ 退出/命令回调。
  /// 引擎创建/切换后调用；对应拆除见 [_detachNativeUiBridge]。
  void _attachNativeUiBridge(PlayerAdapter player) {
    if (player is! MpvPlayerAdapter) return;
    player.nativeUiActive.addListener(_onNativeUiActiveChanged);
    player.onNativeUiExit = _exitFromNativeUi;
    player.onNativeUiCommand = _handleNativeUiCommand;
    // 655：不再接 `onSurfaceRenderFailed`。
    //
    // 640 曾在这里「surface 渲染失败 → 持久化 mpvVideoOutput=texture」，
    // 已删除：判据太宽会误伤正常设备，且 `settings_provider.update()`
    // 把任何写入都标成 `userSet=true`，导致一次误判就永久锁定纹理。
    // 视频路径现在只由设置页决定（用户手动选择）。
  }

  void _detachNativeUiBridge(PlayerAdapter player) {
    if (player is! MpvPlayerAdapter) return;
    player.nativeUiActive.removeListener(_onNativeUiActiveChanged);
    player.onNativeUiExit = null;
    player.onNativeUiCommand = null;
  }

  /// 656：Qt 播放器 exe 的绝对路径（670 起解析逻辑共享到
  /// [MpvSessionPlatform.resolveQtPlayerExePath]，预热/起播同一真相源）。
  String? _qtPlayerExePath() => MpvSessionPlatform.resolveQtPlayerExePath();

  /// 669 B3：Qt 接管进行中——本页 UI 隐藏（起播不露 Flutter 播放页）。
  /// initState 按「Windows + 非房间 + exe 存在」置 true（685 起 Qt 恒启用）；
  /// 任何失败路径经 [_abandonQtTakeover] 清除并恢复 UI。
  bool _qtUiHidden = false;

  /// 669 B4：Qt 已交接（会话已接管）——此后进程归 QtPlayerSession 管，
  /// 页面退出/错误路径不得再关 Qt 窗。
  bool _qtHandedOver = false;

  /// 671 B3：本页持有的会话（被新会话顶替时本页退场的判定依据）。
  QtPlayerSession? _mySession;

  /// 679/680：房间模式的「点 X 关窗 → 弹退出确认」接线。
  ///
  /// 【链路（已按插件源码核实）】用户点 Flutter 主窗的关闭
  ///   → `window_manager` 收到 `WM_CLOSE`，**先发 `close` 事件**、
  ///     再检查 `IsPreventClose()`（插件源码 `window_manager_plugin.cpp`）
  ///   → 所以 `onWindowClose` **拦截态也会触发**（早期实现误判它不触发，
  ///     导致「点 X 直接关掉 Qt 窗、房间悬空」——真机回归「退出房间没生效」）
  ///   → `main.dart` 检查 [RoomExitRequest.hasRoomListener]：
  ///     房间态 → 只发退出请求（不关 Qt）；单人 → 直接关 Qt
  ///   → 本页监听 [RoomExitRequest.seq] → 弹确认框
  ///
  /// 【`setPreventClose(true)` 仍需要】它负责「别让窗口真的关掉」，
  /// 与「事件分发」是两件独立的事。
  void _setupRoomCloseInterception() {
    if (widget.roomCode == null) return;
    if (defaultTargetPlatform != TargetPlatform.windows) return;
    // 680：注册「房间监听者」标记——main.dart 的 onWindowClose 据此决定
    // 是「发退出请求弹确认」还是「直接关 Qt」。
    // 【真机回归】旧实现只 setPreventClose(true) 不注册标记，且误以为
    // onWindowClose 不会触发 → 点 X 直接关掉 Qt 窗、房间悬空。
    RoomExitRequest.attach();
    // 780：自绘 ✕（进房时序竞态下可能仍在渲染）不发 WM_CLOSE——确定性
    // 走「退出房间」确认框，不依赖 setPreventClose 的异步时序。
    WindowControls.onCloseTap = RoomExitRequest.request;
    unawaited(_enablePreventClose());
    RoomExitRequest.seq.addListener(_onRoomExitRequested);
  }

  Future<void> _enablePreventClose() async {
    try {
      await windowManager.setPreventClose(true);
      LogService().log('Room', '已拦截主窗关闭（点 X 弹退出确认）');
    } catch (e) {
      LogService().log('Room', '拦截主窗关闭失败: $e');
    }
  }

  /// 679：收到「退出房间」请求 → 弹确认框。
  void _onRoomExitRequested() {
    if (!mounted || _disposed) return;
    unawaited(_handleRoomExitRequest());
  }

  Future<void> _handleRoomExitRequest() async {
    if (_roomExitDialogOpen) return;  // 防重复弹窗
    _roomExitDialogOpen = true;
    // 813：点击即醒（帧饿死时确认框也立刻弹出）。
    _wakeOnTap('退出确认');
    try {
      final shouldExit = await _confirmLeaveRoom();
      if (!mounted || _disposed) return;
      if (!shouldExit) {
        // 取消：Qt 播放窗保持不动，主窗也不关（setPreventClose 继续拦截）
        MpvSessionPlatform.activeQtAdapter?.focus();
        return;
      }
      // 确认：先释放关闭拦截（否则主窗永远关不掉），再关 Qt + 退页
      await _releasePreventClose();
      RoomExitRequest.detach();
      if (WindowControls.onCloseTap == RoomExitRequest.request) {
        WindowControls.onCloseTap = null;
      }
      await MpvSessionPlatform.closeQtPlayer();
      if (!mounted || _disposed) return;
      await _safePopPlayerPage();
      // 780：确认后跳 Flutter 窗口（Qt 窗已关——把主窗拉回前台/正常态）。
      unawaited(_focusFlutterWindow());
    } finally {
      _roomExitDialogOpen = false;
    }
  }

  /// 679：释放关闭拦截（退房成功 / 页面销毁时调用，防应用永远关不掉）。
  Future<void> _releasePreventClose() async {
    if (widget.roomCode == null) return;
    if (defaultTargetPlatform != TargetPlatform.windows) return;
    try {
      await windowManager.setPreventClose(false);
    } catch (_) {}
  }

  /// 780：「确认后跳 Flutter 窗口」——Qt 窗关闭后把主窗拉回前台/正常态
  /// （用户语义：点关闭 → 退出房间确认 → 确认后跳 Flutter 窗口）。
  Future<void> _focusFlutterWindow() async {
    if (defaultTargetPlatform != TargetPlatform.windows) return;
    try {
      if (await windowManager.isMinimized()) {
        await windowManager.restore();
      }
      await windowManager.show();
      await windowManager.focus();
    } catch (e) {
      LogService().log('Room', '聚焦主窗失败: $e');
    }
  }

  /// 679：房间并排——主窗进入并排前的 bounds（退房恢复）。
  Rect? _roomRestoreBounds;

  /// 677：是否已请求并排布局（收到 `splitLayout` 帧时才应用）。
  bool _roomSplitRequested = false;

  /// 810：进房长帧看门狗（纯观测，仅房间、进房后 5 秒）。
  void Function(List<FrameTiming>)? _roomJankTimings;
  DateTime? _roomJankUntil;

  /// 811：进房起点 + 「用户可感知时刻」打点。
  ///
  /// 810 日志实测 Flutter 侧全链路 <1s、RoomJank 零命中，说明残余「等几秒」
  /// 不在 build/raster，也不在 RTM 各段（init 228 + login 411 + sub 171ms）。
  /// 唯一几秒空洞 = subscribe 后固定 3s 的 whoNow 校准（55.960→58.962）。
  /// 这些打点记录用户真正看到各元素的 wall-clock，下次日志直接与体感对表。
  DateTime? _roomEntryStart;
  bool _roomPanelFrameMarked = false;
  bool _roomBroadcastMarked = false;
  bool _roomOnlineCountMarked = false;

  void _markRoomPerceived(String label) {
    final start = _roomEntryStart;
    if (start == null) return;
    final ms = DateTime.now().difference(start).inMilliseconds;
    LogService().log('Room', '[可感知] $label +${ms}ms');
    _lastRoomFrameAt = DateTime.now();
  }

  /// 812：房间帧心跳的最近出帧时刻（timings 回调持续刷新）。
  DateTime? _lastRoomFrameAt;

  /// 812：帧守卫是否已布防（同一时间只挂一个 500ms 探针）。
  bool _roomFrameGuardArmed = false;

  /// 812：房间帧心跳定时器（进房 12 秒，每秒一拍）。
  Timer? _roomFrameHeartbeat;

  /// 812：呈现打点 + 帧守卫合一——postFrame 记录「用户看到」时刻；
  /// 500ms 仍未出帧即判「帧被饿死」（812 日志实锤：数据 setState 后
  /// 8.2 秒零帧产出，机制无关兜底），主动敲窗唤醒后再补记。
  void _schedulePerceivedMark(String label) {
    var fired = false;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (fired) return;
      fired = true;
      if (mounted && !_disposed) _markRoomPerceived(label);
    });
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      if (fired || !mounted || _disposed) return;
      fired = true;
      LogService().log(
          'Room', '[帧饿死] $label 超时 500ms 未出帧——主动唤醒');
      unawaited(_pokeMainWindow(label));
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_disposed) _markRoomPerceived('$label（唤醒后）');
      });
    });
  }

  /// 812：数据更新后的帧守卫——500ms 内出帧即解除；未出帧 = 引擎饿死
  /// （`hasScheduledFrame` 仍为 true 却画不出来），主动敲醒。
  void _armRoomFrameGuard(String reason) {
    if (_roomFrameGuardArmed) return;
    _roomFrameGuardArmed = true;
    var gotFrame = false;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      gotFrame = true;
      _roomFrameGuardArmed = false;
    });
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      if (gotFrame || !mounted || _disposed) {
        _roomFrameGuardArmed = false;
        return;
      }
      _roomFrameGuardArmed = false;
      LogService().log(
          'Room', '[帧饿死] $reason 数据更新后 500ms 未出帧——主动唤醒');
      unawaited(_pokeMainWindow(reason));
    });
  }

  /// 812：帧唤醒——「Dart 已请求出帧但引擎不出帧」时主动敲醒。
  ///
  /// 双管：`scheduleForcedFrame` 无视 framesEnabled/lifecycle 限制直接
  /// 向引擎要帧；Windows 再补同值 setSize（触发 WM_SIZE 逼引擎恢复
  /// 出帧，不改变外观）。机制待 812 帧心跳取证定死，这里先自愈。
  Future<void> _pokeMainWindow(String reason) async {
    try {
      SchedulerBinding.instance.scheduleForcedFrame();
    } catch (e) {
      LogService().log('Room', '[帧唤醒] scheduleForcedFrame 失败: $e');
    }
    if (defaultTargetPlatform != TargetPlatform.windows) return;
    try {
      final size = await windowManager.getSize();
      await windowManager.setSize(size);
      LogService().log(
          'Room',
          '[帧唤醒] 已敲窗: $reason'
          '（${size.width.toInt()}x${size.height.toInt()}）');
    } catch (e) {
      LogService().log('Room', '[帧唤醒] 敲窗失败: $e');
    }
  }

  /// 812：房间帧心跳——进房 12 秒每秒打点「距上帧 / 是否已请求出帧 /
  /// framesEnabled / 窗口可见性 / 面板态」，下轮日志一眼定死帧饿死机制。
  ///
  /// 精确判据：`hasScheduledFrame == true`（Dart 要了帧）但 1s+ 没画
  /// 出来 = 引擎饿死 → 顺手强制唤醒（自愈）。
  void _startRoomFrameHeartbeat() {
    _lastRoomFrameAt = DateTime.now();
    var ticks = 0;
    _roomFrameHeartbeat = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _disposed) {
        _roomFrameHeartbeat?.cancel();
        _roomFrameHeartbeat = null;
        return;
      }
      ticks++;
      if (ticks > 12) {
        _roomFrameHeartbeat?.cancel();
        _roomFrameHeartbeat = null;
        return;
      }
      final last = _lastRoomFrameAt;
      final gap =
          last == null ? -1 : DateTime.now().difference(last).inMilliseconds;
      final scheduled = SchedulerBinding.instance.hasScheduledFrame;
      final framesOn = SchedulerBinding.instance.framesEnabled;
      LogService().log(
          'Room',
          '[帧心跳#$ticks] 距上帧=${gap}ms 请求出帧=$scheduled '
          'framesEnabled=$framesOn 面板态=$_roomPanelMode');
      if (scheduled && gap > 1000) {
        LogService().log('Room',
            '[帧饿死] 心跳检出（距上帧 ${gap}ms 已请求出帧）——强制唤醒');
        unawaited(_pokeMainWindow('心跳#$ticks'));
      }
    });
  }

  /// 813：点击即醒——弹窗/路由 push 前强制出帧。
  ///
  /// 812 实锤引擎可能数秒不出帧（帧饿死）；点击后新界面也要等出帧才画。
  /// 用户刚点过窗口（必然可见），只需 `scheduleForcedFrame` 强制要一帧，
  /// 不敲窗（同值 setSize 与弹窗布局同时进行会抖）。
  void _wakeOnTap(String reason) {
    try {
      SchedulerBinding.instance.scheduleForcedFrame();
    } catch (e) {
      LogService().log('Room', '[帧唤醒] 点击唤醒失败: $e');
    }
  }

  /// 813：「点击→界面出现」打点——量化搜索/分享响应（下轮日志直接对表）。
  void _logClickToShow(String what) {
    final t0 = DateTime.now();
    LogService().log('Room', '[可感知] 点击$what');
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final ms = DateTime.now().difference(t0).inMilliseconds;
      LogService().log('Room', '[可感知] ${what}界面首帧 +${ms}ms');
    });
  }

  void _startRoomJankWatchdog() {
    _roomJankUntil = DateTime.now().add(const Duration(seconds: 5));
    _roomJankTimings = (timings) {
      _lastRoomFrameAt = DateTime.now();
      final until = _roomJankUntil;
      if (until == null || DateTime.now().isAfter(until)) return;
      for (final t in timings) {
        final build = t.buildDuration.inMilliseconds;
        final raster = t.rasterDuration.inMilliseconds;
        if (build > 80 || raster > 80) {
          final view = WidgetsBinding.instance.platformDispatcher.views.first;
          final px = view.physicalSize;
          LogService().log(
            'RoomJank',
            '进房长帧 build=${build}ms raster=${raster}ms '
            '${px.width.toInt()}x${px.height.toInt()}@${view.devicePixelRatio}',
          );
        }
      }
    };
    WidgetsBinding.instance.addTimingsCallback(_roomJankTimings!);
  }

  /// 679：退出房间确认框是否已打开（防重复弹窗）。
  bool _roomExitDialogOpen = false;

  /// 680：房间解散流程进行中（保持面板态，避免关闭 Qt 后页面跳回播放页布局）。
  bool _roomDestroying = false;

  /// 681：程序性移动面板中（防双向跟随回环）。
  ///
  /// `_followQtWindow` 里 `setBounds` 前后置位；WindowListener 的
  /// move/resize 回调检测到它就跳过（那是响应 Qt 拖动引起的，不该反过来
  /// 再驱动 Qt）。
  bool _applyingFollowBounds = false;

  /// 682：上一次跟随的时间戳（16ms 节流，合并拖动抖动）。
  DateTime? _lastFollowAt;

  /// 681：Qt 窗当前宽度（驱动 Qt 跟随时保持该宽度不变）。
  double _lastQtWidth = 0;

  /// 681：面板窗 move/resize 监听（用户拖面板 → 驱动 Qt 跟随）。
  _RoomSplitWindowListener? _splitWindowListener;

  /// 677：房间 Qt 适配器是否已接线（预启动与起播都会触发，防重复摆位）。
  bool _roomQtWired = false;

  /// 669 B1：Qt 进程拉起**单飞**（670 提升为 [MpvSessionPlatform.ensureQtPlayer]
  /// 全局单飞：启动预热与起播共用一次，防并发互杀）。
  Future<QtPlayerAdapter?> _qtLaunchSingleFlight() =>
      MpvSessionPlatform.ensureQtPlayer();

  /// 669 B1：预启动引导（initState 触发）——失败即回退。
  Future<void> _ensureQtPlayerProcess() async {
    final adapter = await _qtLaunchSingleFlight();
    if (adapter == null) {
      LogService().log('Player', 'Qt 预启动失败，回退内置播放器');
      _abandonQtTakeover();
      return;
    }
    // 交接前进程意外退出 → 清死适配器（防 _startQtPlayer 误复用）+ 回退。
    // 交接后 QtPlayerSession.attach 覆盖此回调（回详情页语义）。
    adapter.onProcessExited = () {
      LogService().log('Player', 'Qt 预启动后进程退出，回退内置播放器');
      unawaited(MpvSessionPlatform.closeQtPlayer());
      _abandonQtTakeover();
    };
    // 677：**房间模式进房即接线并摆位**。
    //
    // 【真机回归】旧实现只在 `_startQtPlayer`（有媒体起播）里接线，
    // 进房间还没选片时两窗根本没摆好——Qt 以默认 1280×720 出现在左上，
    // Flutter 面板窗仍是原尺寸（截图：两窗错位/堆叠）。
    // 现在预启动成功后立刻摆位，进房第一帧就是「左视频 + 右面板」。
    if (widget.roomCode != null && mounted && !_disposed) {
      // 796：房间模式**不启用自绘标题栏**（frameless=false → 系统标题栏，
      // 与 766 完全一致；用户红线「重做时不要动房间模式的标题栏」）。
      unawaited(WindowControls.setFrameless(false));
      _wireRoomQtAdapter(adapter);
      setState(() {});  // 让 _roomPanelMode 立即生效
    }
    LogService().log('Player', 'Qt 播放器已预启动（窗口直接弹出，加载在窗内）');
  }

  /// 669 B4：Qt 接管落空（失败/回退）——恢复 Flutter 播放页 UI。
  ///
  /// 未交接就落空时顺手关掉 Qt 窗（防「等待连接」孤儿窗口）；
  /// 已交接的进程归 QtPlayerSession 管，这里不碰。
  void _abandonQtTakeover() {
    if (!_qtUiHidden) return;
    _qtUiHidden = false;
    if (!_qtHandedOver) {
      unawaited(MpvSessionPlatform.closeQtPlayer());
    }
    if (mounted && !_disposed) setState(() {});
  }

  /// 656：拉起 Qt 播放器窗口。
  ///
  /// 返回 true 表示已接管（调用方应跳过 Flutter 侧的播放流程）；
  /// false 表示未启用或启动失败（回退到现有 646 路径）。
  Future<bool> _startQtPlayer({
    required String url,
    required bool hdr,
    required bool hlg,
    /// 697：杜比视界内容（Qt 侧 tone-mapping 用 bt.2390 + hybrid）。
    bool dv = false,
    required Map<String, String> headers,
    int startMs = 0,
    Future<QtMediaTarget?> Function(int episodeIndex)? resolveEpisode,
    Future<QtMediaTarget?> Function(int versionIndex)? resolveVersion,
  }) async {
    if (!MpvSessionPlatform.qtPlayerEnabled) {
      _abandonQtTakeover();
      return false;
    }
    // 669 B1：进程已在 initState 预启动（起播直接弹窗）；单飞复用，
    // 房间/直链等未预启动的路径在此现拉（时序与旧行为一致）。
    final adapter = await _qtLaunchSingleFlight();
    if (adapter == null) {
      LogService().log('Player', 'Qt 播放器启动失败，回退内置窗口');
      _abandonQtTakeover();
      return false;
    }
    LogService().log('Player', 'Qt 播放器已接管播放');
    // 669 B2：HDR 晚绑定——先切档再 load（mpv 首帧前应用与启动参数等效）。
    adapter.setHdrMode(hdr: hdr, hlg: hlg, dv: dv);
    // 播放地址与鉴权头通过 IPC 下发（不放命令行：URL 会在任务管理器
    // 可见，且 Emby URL 可能超过命令行长度限制）
    adapter.media = url;
    adapter.setHttpHeaders(headers);
    await adapter.prepare(startMs: startMs);
    // 669 B4：已交接——此后进程归 QtPlayerSession 管。
    _qtHandedOver = true;

    // 677：**房间模式不 attach QtPlayerSession**。
    //
    // 【为什么】Session 接管 `onNativeUiCommand` 后会自己消化
    // `SelectEpisode/SelectVersion`（走 `_load` 纯数据闭包）——它**不
    // 知道房间的存在**，因此房主在 Qt 窗口里切集不会广播 `syncPlay` /
    // `roomInfo`，观众的画面永远停在旧集（这是房间模式的核心断点之一）。
    //
    // 房间模式改为：命令全部留在本页 `_handleNativeUiCommand`（那里已有
    // 完整的房间广播链路），状态推送继续走 `_syncNativePanelData`（页面
    // 存活，不需要 Session 的模板快照）。
    if (widget.roomCode != null) {
      _wireRoomQtAdapter(adapter);
      return true;
    }

    // 691：**单人模式也要接「播完自动下一集」**。
    //
    // 房间分支在 `_wireRoomQtAdapter` 里接；单人走 Session 接管，需在这里
    // 补上——否则 Windows 单人播完一集就停住（安卓靠 `MediaStatus.end`）。
    adapter.onPlaybackEnded = _handleQtPlaybackEnded;
    // 803：单人模式同样接亮度滑杆（本地 UI，不依赖页面存活）。
    _wireQtBrightness(adapter);

    // 664：Qt 窗口已出现 → **会话常驻接管 + 主窗口立即回详情页**
    // （用户要求：Qt 窗口一出现，另一个窗口就是详情页）。
    //
    // 播放页 State 随 pop 销毁，原先挂在其上的状态推送/命令桥移交
    // QtPlayerSession（快照 + 纯数据解析闭包，不碰已销毁的 State）。
    // 播放态（位置/暂停）由 Qt 侧 mpv 事件本地补丁，不依赖本页存活。
    final mpv = _player;
    final template = mpv is MpvPlayerAdapter
        ? mpv.buildNativePlayerState().toJson()
        : <String, Object?>{};
    // 803：亮度由 Qt 本地持有（mpv 视频亮度），模板不覆盖（否则新会话
    // 会把用户调好的滑杆拽回 50%）。
    template.remove('brightness');
    final session = QtPlayerSession.attach(
      adapter: adapter,
      template: template,
      onProcessExited: () {
        if (!mounted || _disposed) return;
        unawaited(_safePopPlayerPage());
      },
    );
    // 697：调试数据由 Qt 侧自己读 mpv（`MpvWindow::debugText`）。
    // Qt 模式下 mpv 在独立进程，Dart 的 `_player` 是空闲引擎——
    // 从这里读属性恒为空（真机截图：色彩/位深/gpu-api 全空）。
    session.resolveEpisode = resolveEpisode;
    session.resolveVersion = resolveVersion;
    // 671：页面存活期的富处理兜底（设置持久化等）——页面隐身存活后
    // **始终有效**（不再随 pop 失效），显示调节/恢复默认/面板选中反馈
    // 都经这条链回推状态。
    session.fallback = _handleNativeUiCommand;
    // 671：切集后轻量驱动页面管线（弹幕重拉 + 状态推送）——
    // 弹幕数据此前在 pop 后断供（Qt 永远收不到弹幕的根因）。
    session.onEpisodeSwitched = (index) async {
      if (!mounted || _disposed) return;
      _currentEpisodeIndex = index;
      if (_danmakuOn) unawaited(_loadDanmaku());
      _syncNativePanelData();
    };
    // 【671 B3】不再立即 pop——播放页**隐身存活**（build 门禁
    // SizedBox.shrink + 路由 opaque:false，详情页照常透出，视觉与
    // pop 完全相同、664「另一窗=详情页」不变），弹幕装载/状态推送/
    // 进度上报持续工作；Qt 进程退出才回详情页（onProcessExited）。
    // 被新会话顶替时本页退场（微任务判定防自替换误杀）。
    final owned = session;
    _mySession = owned;
    session.onReplaced = () {
      scheduleMicrotask(() {
        if (!mounted || _disposed) return;
        if (!identical(_mySession, QtPlayerSession.active)) {
          unawaited(_safePopPlayerPage());
        }
      });
    };
    return true;
  }

  /// 803：Qt 亮度滑杆 → Dart 状态同步。
  ///
  /// 机制在 Qt 进程内（mpv 视频亮度直写），这里只把值同步回
  /// `_brightnessNotifier`（面板/兼容路径显示一致）——**不写系统亮度**，
  /// 也**不做失败回退**（mpv 属性恒可用）。
  void _wireQtBrightness(QtPlayerAdapter adapter) {
    adapter.onBrightnessChanged = (v) {
      if (_disposed) return;
      _brightness = v.clamp(0.0, 1.0);
      _brightnessNotifier.value = _brightness;
    };
  }

  // ── 677：房间模式的 Qt 适配器接线 ──────────────────────────

  /// 房间模式下把 Qt 适配器接进本页（**不建 QtPlayerSession**）。
  ///
  /// 职责三件：
  ///   1. 命令全部留在本页 `_handleNativeUiCommand`（房间广播链路完整）
  ///   2. 播放控制**意图**转成房间命令（房主广播 / 观众丢弃）
  ///   3. 权限 + 摆位 + 跟随注入
  void _wireRoomQtAdapter(QtPlayerAdapter adapter) {
    // 677：预启动与起播都会调用（进房未选片时也要先摆好），幂等。
    if (_roomQtWired) return;
    _roomQtWired = true;
    adapter.onNativeUiCommand = _handleNativeUiCommand;
    _wireQtBrightness(adapter);
    // 677：观众权限注入（适配器侧最后一道防线）
    adapter.canControlPlayback = _canControlPlayback;
    adapter.onTransportIntent = _handleQtTransportIntent;
    adapter.onSplitLayout = (layout) {
      unawaited(_applyRoomSplitLayout(layout));
    };
    // 683：Qt 窗被抬到前面 → 面板也抬上来（两窗同层，不置顶）
    adapter.onRaised = () => unawaited(_raisePanelWithQt());
    // 691：Qt 自然播完 → 自动切下一集（对齐安卓 `MediaStatus.end` 链路）
    adapter.onPlaybackEnded = _handleQtPlaybackEnded;
    // 780：Qt 窗被关（原生 X / Alt+F4 / 进程被杀）在房间态 = 「退出房间」
    // 语义——弹「退出房间」确认框，确认后退房并跳回 Flutter 窗口。
    // （旧行为：静默走「回退内置播放器」，房间悬空且无任何提示。）
    // 确认/解散流程自己关 Qt 时已 detach——hasRoomListener=false 不二次弹框。
    adapter.onProcessExited = () {
      if (!mounted || _disposed) return;
      if (RoomExitRequest.hasRoomListener) {
        RoomExitRequest.request();
      }
    };
    // 679：双向跟随——用户拖/缩 Qt 窗 → 面板窗贴到它右侧、等高
    // 681：记录 Qt 当前宽度（驱动 Qt 跟随时保持不变），并把面板平移过去
    adapter.onWindowMoved = (rect) {
      final w = (rect['w'] as num?)?.toDouble();
      if (w != null && w > 0) _lastQtWidth = w;
      unawaited(_followQtWindow(rect));
    };
    // 681：注册面板窗 move/resize 监听（用户拖面板 → 驱动 Qt 跟随）
    _attachSplitWindowListener();
    adapter.onFullscreenChanged = (fullscreen) {
      if (!mounted || _disposed) return;
      // 全屏期间暂停跟随（Qt 侧已自行跳过，这里只记账）
      LogService().log('Room', 'Qt 全屏: $fullscreen');
      // 682：全屏是「两窗同层」的**唯一例外**——Qt 独占屏幕时面板
      // 不再置顶（否则面板会飘在全屏视频之上）。
      unawaited(_applyRoomTopmost(!fullscreen));
    };
    // 房间并排：Qt 算矩形（它有 QScreen，多屏/DPI 都准），Dart 应用面板侧
    unawaited(_enterRoomSplitLayout());
    // 766：**空房视频窗显示**——Qt 预热是隐藏待命（670 收到 load 才弹出），
    // 空房永远没有 load → 播放窗不显示（真机回归：只剩面板窗、hostVisible
    // 恒 false）。进房接线即显示；幂等，且 Qt 侧首次显示走 showWindows
    // 全套（任务栏条目/overlay），有媒体时与 load 弹出不冲突。
    adapter.setWindowVisible(true);
  }

  /// 677：Qt 播放窗的用户播放控制意图 → 房间命令。
  ///
  /// 【为什么不是直接执行】Qt 的 QML 已经本地直驱 mpv（`mpvWindow.*`），
  /// 到这里时动作**已经发生**。这里只做两件事：
  ///   - 房主：把动作广播给观众（`play`/`pause`/`seek`/`rate`）
  ///   - 观众：适配器层已丢弃，到不了这里
  void _handleQtTransportIntent(QtTransportIntent intent) {
    if (!mounted || _disposed) return;
    if (!_canControlPlayback) return;  // 兜底（适配器已拦一次）
    if (widget.roomCode == null) return;  // 单人：Qt 本地执行即可
    switch (intent) {
      case QtPlayPauseIntent(:final playing, :final positionMs):
        _sendCommand(
          playing ? AppConstants.actionPlay : AppConstants.actionPause,
          position: playing ? positionMs / 1000.0 : null,
        );
      case QtSeekIntent(:final positionMs):
        _sendCommand(AppConstants.actionSeek, position: positionMs / 1000.0);
      case QtRateIntent(:final speed):
        // 房间协议里 `rate` 此前是「只收不发」的死代码——房主改倍速
        // 观众永远不知道（两端原生层都没发）。这里补上广播。
        _sendCommand(AppConstants.actionRate, rate: speed);
    }
    _syncPlayState();
  }

  /// 677：进入房间并排（Flutter 面板右、Qt 视频左）。
  ///
  /// 【为什么让 Qt 算】`window_manager` 不暴露屏幕工作区（多屏 + DPI
  /// 全靠猜）；Qt 侧 `QScreen::availableGeometry()` 是权威值。所以：
  ///   Qt 算 → 回 `splitLayout` 帧 → Dart 应用面板侧 + 卡最大尺寸。
  ///
  /// 【为什么还要一次性摆位】Qt 的 `setFollowParent` 只在**用户拖动/缩放**
  /// 时跟随；进房这一刻需要先把两个窗口放到正确位置，否则第一帧会重叠。
  Future<void> _enterRoomSplitLayout() async {
    final qt = MpvSessionPlatform.activeQtAdapter;
    if (qt == null || !qt.isAlive) return;
    _roomSplitRequested = true;
    // 原 bounds 在收到 splitLayout 时记（那时才拿到 Qt 算的恢复点）
    try {
      _roomRestoreBounds = await windowManager.getBounds();
    } catch (_) {}
    qt.requestSplitLayout(
      panelWidth: RoomPanelLayout.panelWidth.round(),
      minVideoWidth: RoomPanelLayout.minVideoWidth.round(),
    );
  }

  /// 683：房间并排两窗**联动抬升**（同一层，但**不置顶**）。
  ///
  /// 【需求澄清】用户要的是「两窗在 z-order 里始终相邻、不被拆散」，
  /// **不是**「压在所有软件之上」。682 误实现成了 `HWND_TOPMOST`，
  /// 房间开着时把别的软件全盖住 → 用户明确否掉（「要灵活，我只要求了
  /// 两窗口同一层，没说固定最上层」）。
  ///
  /// 【现在的行为】
  ///   - 点 Qt 视频窗 → Qt 抬到非置顶层最前 + 发 `raised` 帧 →
  ///     面板也抬上来（两窗相邻）
  ///   - 点面板窗 → 面板本来就到最前 → Dart 主动让 Qt 也抬一次
  ///   - 切到别的软件 → 两窗一起被正常盖住（没有任何置顶属性）
  ///
  /// 结构上仍保证「要么都在上面、要么都被盖住」，因为两窗永远一起动。
  ///
  /// 【全屏例外】Qt 全屏时独占屏幕，面板不参与联动。
  Future<void> _applyRoomTopmost(bool enabled) async {
    if (defaultTargetPlatform != TargetPlatform.windows) return;
    if (widget.roomCode == null) return;
    final qt = MpvSessionPlatform.activeQtAdapter;
    final qtAlive = qt != null && qt.isAlive;
    // 只开/关「联动模式」，**绝不改窗口置顶属性**。
    if (qtAlive) qt.setTopmost(enabled);
    // 保险：确保面板没有被历史的 setAlwaysOnTop(true) 残留置顶。
    try {
      await windowManager.setAlwaysOnTop(false);
    } catch (_) {
      // 非 Windows / 插件不支持：忽略（本来也不该置顶）。
    }
    LogService().log('Room',
        '并排联动: ${enabled ? "on" : "off"}'
        '${qtAlive ? "" : "（Qt 未存活，面板独立）"}');
  }

  /// 683：把 Flutter 面板窗抬到前面（与 Qt 窗保持同层，不置顶）。
  ///
  /// 由 Qt 的 `raised` 帧触发——用户点了 Qt 视频窗，面板也要跟上来，
  /// 否则会出现「视频在前面、面板在后面」的割裂观感。
  ///
  /// 【实际行为注意】`window_manager 0.5.2` 的 Windows 实现**忽略
  /// `inactive`**：`Show()` 恒 `ShowWindowAsync + SetForegroundWindow`，
  /// 因此本方法会把焦点抢到面板（`inactive` 参数不生效）。
  /// 房间并排时两窗相邻，抢焦点可接受；单人模式不再走本方法
  /// （见 `_safePopPlayerPage`：pop 后显式抬主窗）。
  Future<void> _raisePanelWithQt() async {
    if (!mounted || _disposed) return;
    if (defaultTargetPlatform != TargetPlatform.windows) return;
    // 698 N76：Qt 侧联动信号仅在联动开关（topmost_）开启时发出，单人模式
    // 不启用该开关且不注册 onRaised——本方法实际只服务房间并排。
    try {
      await windowManager.show(inactive: true);
    } catch (e) {
      LogService().log('Room', '面板联动抬升失败: $e');
    }
  }

  /// 677：应用 Qt 算好的并排布局（`splitLayout` 帧回调）。
  Future<void> _applyRoomSplitLayout(Map<String, Object?> data) async {
    if (!mounted || _disposed) return;
    if (!_roomSplitRequested) return;  // 非房间/未请求
    final qt = MpvSessionPlatform.activeQtAdapter;
    if (qt == null || !qt.isAlive) return;
    // 766：**摆位延后到首帧+转场之后**——setBounds/FRAMECHANGED 会重建
    // 窗口渲染 surface，若叠进进场淡入（150ms）与首帧合成，进房会「卡
    // 一会儿」（真机取证：首帧前 4.4s 空洞）。等首帧落定 + 转场余量再动
    // 窗口几何。取证打点（push→首帧→摆位）供残余卡顿定位。
    LogService().log('Room', '[打点] 摆位请求收到，排队等首帧+转场');
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _disposed) return;
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted || _disposed) return;
    LogService().log('Room', '[打点] 摆位开始（首帧+转场后）');
    try {
      if (data['ok'] != true) {
        LogService().log('Room', '工作区放不下双窗并排，退回单窗');
        return;
      }
      final panel = (data['panel'] as Map?)?.cast<String, Object?>();
      final video = (data['video'] as Map?)?.cast<String, Object?>();
      if (panel == null || video == null) return;
      final panelRect = Rect.fromLTWH(
        (panel['x'] as num).toDouble(),
        (panel['y'] as num).toDouble(),
        (panel['w'] as num).toDouble(),
        (panel['h'] as num).toDouble(),
      );
      final maxW = (data['maxPanelW'] as num?)?.toDouble();
      final maxH = (data['maxPanelH'] as num?)?.toDouble();
      if (maxW != null && maxH != null && maxW > 0 && maxH > 0) {
        // 总宽不超屏：主窗最大宽度被卡死，连最大化按钮也受限
        // （`WM_GETMINMAXINFO.ptMaxTrackSize`），Qt 永远有位置。
        //
        // 681：高度**留余量**（+200）——旧实现 maxH 直接等于工作区高，
        // 而面板初始高度也是工作区高 → 用户根本没法把面板调高
        //（真机回归「面板调不了高」）。
        await windowManager.setMaximumSize(Size(maxW, maxH + 200));
      }
      // 677/681：主窗最小尺寸——面板不能拖到 Qt 侧宽度不足（会堆叠）。
      // 高度下限降到 360（与 Qt 侧 kMinHeight 一致），让用户能自由压扁。
      await windowManager.setMinimumSize(
        const Size(RoomPanelLayout.minPanelWidth, RoomPanelLayout.minPanelHeight),
      );
      await windowManager.setBounds(panelRect);
      // 681：**记录 Qt 宽度**——进房首次摆位就必须记住，否则用户一进房
      // 拖面板时 `_lastQtWidth` 还是 0，`_pushPanelRectToQt` 直接 return
      // → Qt 窗纹丝不动 → 两窗堆叠（真机截图）。
      final vw = (video['w'] as num?)?.toDouble();
      if (vw != null && vw > 0) _lastQtWidth = vw;
      // 677：房间模式去掉最大化/最小化按钮（最大化会挤掉 Qt 窗，
      // 最小化会让用户以为房间没了）。关闭 + 拖边缩放保留。
      await WindowsWindowStyle.setRoomChrome(true);
      // 682：两窗同层——面板与 Qt 视频要么都在上层，要么一起被盖。
      unawaited(_applyRoomTopmost(true));
      // 687：房间模式去掉 Qt 窗的原生标题栏三钮
      //（退出统一走右侧面板窗的关闭确认，避免误点 X 杀掉播放窗）。
      qt.setRoomChrome(true);
      qt.setWindowRect(
        x: (video['x'] as num).round(),
        y: (video['y'] as num).round(),
        w: (video['w'] as num).round(),
        h: (video['h'] as num).round(),
      );
      // 681：**不再启用** 50ms 自动托管（`setFollowParent`）——
      // 它会每 50ms 把 Qt 窗拽回屏幕左缘，用户拖走后立刻弹回。
      // 双向跟随改为事件驱动：拖 Qt → `windowMoved` 帧 → Dart 移面板；
      // 拖面板 → Dart 的 WindowListener → `setWindowRect` 驱动 Qt。
      LogService().log('Room', '房间并排已应用: panel=$panelRect');
    } catch (e) {
      LogService().log('Room', '房间并排失败: $e');
    }
  }

  /// 679/680：Qt 窗被用户拖动/缩放 → Flutter 面板窗跟随（贴其右侧、等高）。
  ///
  /// 【规则（双向跟随的一半）】
  /// - 位置：面板窗左边缘 = Qt 窗右边缘
  /// - 高度：与 Qt 窗**完全等高**（纵向对齐 top/height）
  /// - 宽度：贴到屏幕右边缘；不足最小宽时保持当前宽度（不压成缝）
  ///
  /// 【680 真机回归：拖 Qt 窗后面板不跟随】
  /// 旧实现只在「Qt 停手 400ms」时回传一次，且恢复回调错调
  /// `followParentOnce()`（让 Qt 跟随 Flutter，方向相反 → 用户拖走后
  /// 立刻被拽回）。现在：
  /// 1. 拖动**过程中**几何每次变化都回传（Qt 侧已节流 80ms）
  /// 2. 停手后补发一次最终矩形
  /// 3. 本方法只改 Flutter 窗，不回发 Qt 摆位命令（无回环）
  /// 681：注册面板窗 move/resize 监听（用户拖面板 → 驱动 Qt 跟随）。
  void _attachSplitWindowListener() {
    if (_splitWindowListener != null) return;
    if (defaultTargetPlatform != TargetPlatform.windows) return;
    _splitWindowListener = _RoomSplitWindowListener(_onPanelWindowChanged);
    try {
      windowManager.addListener(_splitWindowListener!);
    } catch (e) {
      LogService().log('Room', '面板窗监听注册失败: $e');
    }
  }

  /// 681：注销面板窗监听（dispose 时调用）。
  void _detachSplitWindowListener() {
    final l = _splitWindowListener;
    _splitWindowListener = null;
    if (l == null) return;
    try {
      windowManager.removeListener(l);
    } catch (_) {}
  }

  /// 681：Qt 窗被用户拖动/缩放 → Flutter 面板**平移 + 等高**跟随。
  ///
  /// 【语义】面板保持**自身宽度**跟着平移（用户选「保持宽度平移」）：
  /// - `x = Qt.right`（贴 Qt 右侧）
  /// - `y = Qt.y`、`h = Qt.h`（严格等高）
  /// - `w` 保持当前宽度，仅当超出屏幕右缘时夹紧
  ///
  /// 【为什么不再用「贴屏幕右缘」】旧实现 `panelW = screenW - panelLeft`
  /// 会让面板在拖动时不断变宽变窄，观感是「面板在抽动」；而且拖动中
  /// 每次都要 `setMaximumSize` 放开/收紧，容易被 `ptMaxTrackSize` 截断
  ///（真机回归「拖了没跟随」的直接原因之一）。
  ///
  /// 【防回环】`setBounds` 前后置 `_applyingFollowBounds`，
  /// WindowListener 里检测到该标志就跳过（那是程序自己移的）。
  ///
  /// 【682 真机回归：移动窗口时无响应（Application Hang）】
  /// 标志只覆盖 `await setBounds` 期间，但 Windows 的
  /// `WM_MOVE`/`WM_SIZE` 是**异步投递**的——`setBounds` 返回后标志已
  /// 复位，迟到的事件被当成「用户拖动」→ 再触发一次跟随 → 再移窗口
  /// → 无限回环。拖动时每秒几十轮，主线程被 IPC + setBounds 打满，
  /// 最终被系统判定挂起。
  ///
  /// 现在加两道闸：
  ///   1. **目标矩形去重**：与上次程序设置的矩形相同就完全跳过
  ///   2. **节流**：距上次跟随 <16ms 直接丢弃（合并同一帧内的抖动）
  Future<void> _followQtWindow(Map<String, Object?> rect) async {
    if (!mounted || _disposed) return;
    if (!_roomSplitRequested) return;
    final x = (rect['x'] as num?)?.toDouble();
    final y = (rect['y'] as num?)?.toDouble();
    final w = (rect['w'] as num?)?.toDouble();
    final h = (rect['h'] as num?)?.toDouble();
    if (x == null || y == null || w == null || h == null) return;
    if (w <= 0 || h <= 0) return;
    try {
      final view = WidgetsBinding.instance.platformDispatcher.views.first;
      final dpr = view.devicePixelRatio;
      final screenW = view.physicalSize.width / (dpr > 0 ? dpr : 1.0);
      final cur = await windowManager.getBounds();
      if (!mounted || _disposed) return;
      final panelLeft = x + w;
      // 保持自身宽度；只夹紧到屏幕右缘（不压成缝）
      var panelW = cur.width;
      if (panelW < RoomPanelLayout.minPanelWidth) {
        panelW = RoomPanelLayout.minPanelWidth;
      }
      if (panelLeft + panelW > screenW) {
        panelW = (screenW - panelLeft).clamp(0.0, panelW);
        if (panelW < RoomPanelLayout.minPanelWidth) {
          // 右边放不下面板：贴到屏幕右缘、保持最小宽（允许轻微重叠）
          panelW = RoomPanelLayout.minPanelWidth;
        }
      }
      final target = Rect.fromLTWH(panelLeft, y, panelW, h);
      // 闸 1：目标与当前一致 → 已经在位，无需再移（防迟到事件回环）。
      if ((target.left - cur.left).abs() < 1 &&
          (target.top - cur.top).abs() < 1 &&
          (target.width - cur.width).abs() < 1 &&
          (target.height - cur.height).abs() < 1) {
        return;
      }
      // 闸 2：16ms 内只跟随一次（合并抖动，防 IPC/IO 风暴）。
      final now = DateTime.now();
      final last = _lastFollowAt;
      if (last != null && now.difference(last).inMilliseconds < 16) return;
      _lastFollowAt = now;
      _applyingFollowBounds = true;
      try {
        await windowManager.setBounds(target);
      } finally {
        _applyingFollowBounds = false;
      }
    } catch (e) {
      LogService().log('Room', '面板跟随 Qt 失败: $e');
    }
  }

  /// 681：用户拖动/缩放 **Flutter 面板窗** → 驱动 Qt 窗平移 + 等高。
  ///
  /// 【为什么需要】删掉 50ms 轮询后，「拖面板让 Qt 跟随」必须由事件驱动。
  /// `window_manager` 的 `onWindowMove/onWindowResized` 提供该事件。
  ///
  /// 【防回环】`_applyingFollowBounds` 为 true 时说明是本页在程序性移动
  /// 面板（响应 Qt 拖动），此时**不能**再反过来驱动 Qt（否则两窗互相推）。
  void _onPanelWindowChanged() {
    if (!mounted || _disposed) return;
    if (!_roomSplitRequested) return;
    if (_applyingFollowBounds) return;  // 程序性移动，跳过
    final qt = MpvSessionPlatform.activeQtAdapter;
    if (qt == null || !qt.isAlive) return;
    unawaited(_pushPanelRectToQt(qt));
  }

  Future<void> _pushPanelRectToQt(QtPlayerAdapter qt) async {
    try {
      final b = await windowManager.getBounds();
      // 读取 Qt 当前宽度（保持它不变，只跟随位置与高度）
      final qtW = _lastQtWidth;
      if (qtW <= 0) return;
      final qtX = b.left - qtW;
      // 682：去重——目标矩形没变就不发命令（防迟到窗口事件回环）。
      final target = Rect.fromLTWH(
        qtX.roundToDouble(),
        b.top.roundToDouble(),
        qtW.roundToDouble(),
        b.height.roundToDouble(),
      );
      final last = _lastQtRect;
      if (last != null &&
          (target.left - last.left).abs() < 1 &&
          (target.top - last.top).abs() < 1 &&
          (target.width - last.width).abs() < 1 &&
          (target.height - last.height).abs() < 1) {
        return;
      }
      _lastQtRect = target;
      // Qt 与面板等高、同 y
      qt.setWindowRect(
        x: qtX.round(),
        y: b.top.round(),
        w: qtW.round(),
        h: b.height.round(),
      );
    } catch (e) {
      LogService().log('Room', '驱动 Qt 跟随失败: $e');
    }
  }

  /// 682：上一次下发给 Qt 的矩形（去重，防回环）。
  Rect? _lastQtRect;


  /// 677：退出房间并排（恢复主窗尺寸/位置 + 关闭跟随）。
  Future<void> _exitRoomSplitLayout() async {
    _roomSplitRequested = false;
    _roomQtWired = false;
    // 796：退房 → 恢复自绘无边框标题栏（非房间）。
    unawaited(WindowControls.setFrameless(true));
    final qt = MpvSessionPlatform.activeQtAdapter;
    qt?.setFollowParent(false);
    // 687：退房 → 恢复 Qt 窗的原生标题栏三钮（单人播放需要）。
    qt?.setRoomChrome(false);
    // 682：退房 → 关闭两窗同层（回归普通应用窗口层级）。
    unawaited(_applyRoomTopmost(false));
    // 677：恢复标题栏按钮（退房后面板窗回归普通应用窗口）
    unawaited(WindowsWindowStyle.setRoomChrome(false));
    final restore = _roomRestoreBounds;
    _roomRestoreBounds = null;
    try {
      // 放开最大/最小尺寸限制（退房后回归普通应用窗口）
      await windowManager.setMaximumSize(const Size(16384, 16384));
      await windowManager.setMinimumSize(Size.zero);
      if (restore != null) {
        // 桌面断点保护：恢复值过窄会触发手机布局（658 同款坑）
        final w = restore.width < kShellDesktopBreakpoint + 100
            ? kShellDesktopBreakpoint + 100.0
            : restore.width;
        await windowManager.setBounds(
          Rect.fromLTWH(restore.left, restore.top, w, restore.height),
        );
      }
    } catch (e) {
      LogService().log('Room', '恢复主窗失败: $e');
    }
  }

  void _onNativeUiActiveChanged() {
    if (!mounted || _disposed) return;
    setState(() {});    // 【612 真机回归：初始未播放时房间头部不显示搜索/人数/房主徽章】
    //
    // `_syncNativePanelData()` 开头有守卫：
    //   `if (mpv is! MpvPlayerAdapter || _disposed) return;`
    // 初始进房间时 `_player` **还不是 MpvPlayerAdapter**（播放器尚未创建）
    // → 首次推送被静默拦截 → `_nativeUiExtras` 从未赋值、保持默认
    // `isHost: false`。原生 UI 打开时 `_buildNativePlayerState()` 读到的
    // 就是 false → `roomIsHost=false` → 头部三个控件不渲染（真机图1）。
    // 播放后（起播/切集路径）再次调用时 `_player` 已是适配器 → 推送成功
    // → 头部才显示（真机图2）。
    //
    // 修法：原生 UI **真正打开后**补推一次完整快照——那时 `_player` 必定
    // 已创建、守卫不会拦截，不依赖 `initState` 的调用时机。
    if (_nativeUiActive) _syncNativePanelData();
    // 648：订阅原生窗口事件（独立窗口独占焦点，Flutter 收不到输入）。
    _attachHostWindowEvents();
    // 649：同步全局状态——详情页据此判断「已开则聚焦」而非重复 push。
    _syncNativePlayerActiveFlag();
  }

  /// 649：把原生窗口激活状态同步到全局 provider。
  void _syncNativePlayerActiveFlag() {
    if (!mounted) return;
    final active = _nativeUiActive;
    final notifier = ref.read(nativePlayerActiveProvider.notifier);
    if (notifier.state != active) notifier.state = active;
  }

  /// 648：订阅原生独立窗口的事件（关闭/按键/点击）。
  ///
  /// 独立窗口拥有焦点后 Flutter 收不到键盘/鼠标，必须由原生转发。
  StreamSubscription<Map<Object?, Object?>>? _hostEventSub;

  void _attachHostWindowEvents() {
    final mpv = _player;
    if (mpv is! MpvPlayerAdapter) return;
    _hostEventSub?.cancel();
    _hostEventSub = mpv.hostEvents.listen((event) {
      if (!mounted || _disposed) return;
      final type = event['type'];
      if (type is! String) return;
      switch (type) {
        case 'window-close':
          unawaited(_safePopPlayerPage());
        case 'toggle-play':
          _togglePlayPause();
        case 'seek-backward':
          _seekRelative(-5000);
        case 'seek-forward':
          _seekRelative(5000);
        case 'toggle-fullscreen':
          unawaited(_toggleNativeWindowFullscreen());
        case 'tap':
          setState(() => _showControls = !_showControls);
      }
    });
  }

  /// 648：切换原生窗口全屏（独立窗口模式下由原生窗口自己管）。
  Future<void> _toggleNativeWindowFullscreen() async {
    final mpv = _player;
    if (mpv is! MpvPlayerAdapter) return;
    // 播放页已退场，全屏由原生窗口处理；这里仅记录日志便于诊断。
    LogService().log('mpv', '[native-ui] 请求切换全屏');
  }

  /// 原生 UI 请求退出（back/exit 命令）：先关原生宿主，再走与顶栏
  /// 返回一致的离房确认 + pop 路径（播放页销毁时适配器释放会兜底
  /// 再关一次，幂等）。
  Future<void> _exitFromNativeUi() async {
    if (!mounted || _disposed) return;
    final mpv = _player;
    // 【603 真机回归：点「取消」后播任何视频都白屏】
    //
    // 旧实现先 `closeNativeUi()`（销毁宿主）再弹确认框：取消分支不 pop，
    // 于是原生窗口已关、nativeUiActive 为 false → Flutter 视频层重建，
    // 但 mpv surface 仍绑在已销毁的原生窗口上 → 白屏（且没有任何路径
    // 恢复）。
    //
    // 改为三段式：**先 suspend（只隐藏、不销毁）** → 弹框 → 取消则
    // resume（session/surface 原封不动，零白屏）；确认才真正 close 退出。
    if (mpv is MpvPlayerAdapter) {
      try {
        await mpv.suspendNativeUi();
      } catch (_) {}
    }
    if (!mounted || _disposed) return;
    final shouldPop = await _confirmLeaveRoom();
    if (!mounted || _disposed) return;
    if (!shouldPop) {
      // 取消：恢复原生窗口（零白屏）。
      if (mpv is MpvPlayerAdapter) {
        try {
          await mpv.resumeNativeUi();
        } catch (e) {
          LogService().log('mpv', '取消离房后恢复原生 UI 失败: $e');
        }
      }
      return;
    }
    // 确认：真正关闭原生宿主并退出播放页。
    if (mpv is MpvPlayerAdapter) {
      try {
        await mpv.closeNativeUi();
      } catch (_) {}
    }
    if (!mounted || _disposed) return;
    // 643：走安全退出（先卸视频层 → 等纹理释放 → 再 pop）。
    await _safePopPlayerPage();
  }

  /// 选集/版本面板数据同步（Phase 2）：把 PlayerScreen 的 Emby 元数据映射成
  /// 原生协议类型并注入 adapter，随权威状态推给选集/线路面板展示。
  ///
  /// episodes 有多集、versions 有多源时面板才有意义；数据变化点（剧集加载 /
  /// 切集 / 多版本源加载）调用。
  /// 上次推给原生的**非空**资源分组（594）。
  ///
  /// 【真机回归：一播放资源面板就空】观众端起播路径
  /// `_playFromUrl` → `_loadEpisodeStream` 会先重置 `_episodes` 再重建，
  /// 中间存在「重置后、重建前」窗口：此时 `_resourceGroups` 为空，推送下去
  /// 原生就收到空列表；而原生签名已记为「空」，之后即使数据回来也要等签名
  /// 再变一次才重建 → 面板长时间空白。
  ///
  /// 修法：Dart 侧保留上次非空值，窗口期返回旧数据（面板保持可见）；
  /// 只有明确换片/退出房间才清空（[clearNativeResourceCache]）。
  List<NativeResourceGroup> _lastNonEmptyResourceGroups =
      const <NativeResourceGroup>[];

  /// 用户主动删空资源后允许推送**空列表**（604）。
  ///
  /// 【真机回归：删不掉列表最后一个资源】594 的「保留非空值」逻辑在
  /// `_resourceGroups` 为空时返回上次快照——删到最后一个时原生收到的仍是
  /// 删除前的旧列表。
  ///
  /// 该标记只由「用户主动删除」置位：起播瞬态的瞬时清空仍被 594 的
  /// 保护逻辑兜住（那是它原本要解决的问题）。
  bool _resourceGroupsCleared = false;

  /// 明确清空资源缓存（换片/退出房间时调用，避免旧剧资源残留）。
  @visibleForTesting
  void clearNativeResourceCache() {
    _lastNonEmptyResourceGroups = const <NativeResourceGroup>[];
  }

  /// Flutter `_resourceGroups` → 原生资源面板数据（590）。
  ///
  /// 只带原生渲染需要的字段；折叠态照传（原生自己维护展开/收起，Dart 侧
  /// 的 `collapsed` 仅作初始值）。
  ///
  /// 594：`_resourceGroups` 为空时返回上次非空值（见
  /// [_lastNonEmptyResourceGroups] 注释）。
  ///
  /// 700：选集面板只显示**当前集所在季**（飞牛/Emby 通用·拍板）——
  /// 仅过滤含当前集的资源组，其他资源组不动；`_episodes` 全量索引语义不变。
  List<NativeResourceGroup> _nativeResourceGroups() {
    final curIdx = _currentEpisodeIndex;
    final curId = (curIdx >= 0 && curIdx < _episodes.length)
        ? _episodes[curIdx].id
        : null;
    final curSeason =
        curId != null ? _episodes[curIdx].season : null;
    final groups = _resourceGroups
        .map((g) {
          final groupHasCur = curId != null &&
              g.seasons.any((s) => s.episodes.any((e) => e.id == curId));
          return NativeResourceGroup(
              name: g.name,
              isMovie: g.isMovie,
              collapsed: g.collapsed,
              seasons: g.seasons
                  .where((s) =>
                      !groupHasCur || s.seasonNumber == curSeason)
                  .map((s) => NativeSeasonGroup(
                        seasonNumber: s.seasonNumber,
                        collapsed: s.collapsed,
                        episodes: s.episodes
                            .map((e) {
                              final flatIndex = _findFlatIndex(e.id);
                              return NativeResourceItem(
                                index: flatIndex,
                                name: e.name,
                                season: e.season,
                                number: e.number,
                                // 700：海报走本机图片代理（原生加载器零鉴权）。
                                poster: e.poster.isEmpty
                                    ? ''
                                    : LocalMediaProxy.instance.image(e.poster),
                                isPlaying: flatIndex == _currentEpisodeIndex,
                              );
                            })
                            .toList(growable: false),
                      ))
                  .toList(growable: false),
            );
        })
        .toList(growable: false);
    if (_resourceGroupsCleared) {
      // 用户主动删空：真清空（否则原生永远显示删除前的旧列表）。
      _resourceGroupsCleared = false;
      _lastNonEmptyResourceGroups = groups;
      return groups;
    }
    if (groups.isNotEmpty) {
      _lastNonEmptyResourceGroups = groups;
      return groups;
    }
    return _lastNonEmptyResourceGroups;
  }

  void _syncNativePanelData() {
    final mpv = _player;
    if (mpv is! MpvPlayerAdapter || _disposed) return;
    final activeId = _activeMediaSourceId;
    final activeIdx = activeId == null
        ? -1
        : _currentMediaSources.indexWhere((s) => s.id == activeId);

    // ── Phase 2.5 控制层布局/样式：整体重建附加快照 ──
    final settings = ref.read(settingsProvider);
    final isRoom = widget.roomCode != null;
    final networkText = settings.showNetworkSpeed && _networkSpeedBps != null
        ? NetworkSpeedMeter.formatMBs(_networkSpeedBps!)
        : null;
    final engines = PlayerEngineFactory.supportedEngines(
      tvMode: settings.tvMode,
    );
    mpv.nativeDanmakuComments = _danmakuComments;
    mpv.applyNativePanelData(
      // 700：选集面板只显示**当前集所在季**（飞牛/Emby 通用·拍板）；
      // index 保持 `_episodes` 全量下标（切换语义不变）。
      episodes: [
        for (final i in _panelEpisodeIndexes())
          NativeEpisode(
            index: i,
            title: _episodes[i].name,
            // 700（U2·④）：海报走**本机图片代理**（URL 自带通行）——原生
            // 加载器无法带鉴权头，旧「方案 A」URL 拼 api_key 对飞牛 Authx
            // 签名有害且服务器不认；代理注入鉴权头转发，三端统一稳定。
            poster: _episodes[i].poster.isNotEmpty
                ? LocalMediaProxy.instance.image(_episodes[i].poster)
                : '',
            number: _episodes[i].number,
          ),
      ],
      versions: List<NativeVersion>.generate(
        _currentMediaSources.length,
        (i) => NativeVersion(index: i, title: _currentMediaSources[i].name),
        growable: false,
      ),
      currentEpisodeIndex: _currentEpisodeIndex,
      currentVersionIndex: activeIdx < 0 ? 0 : activeIdx,
      extras: NativePlayerUiExtras(
        title: _currentEpisodeTitle,
        logoUrl: isRoom ? null : widget.logoUrl,
        networkSpeedText: networkText,
        mediaInfoJson: _mediaInfoJson,
        clockFormat: settings.topBarClockFormat.storageValue,
        glassUi: settings.glassUi,
        engineLabel: _currentEngine.shortLabel,
        engineOptions: <NativeEngineOption>[
          for (final engine in engines)
            NativeEngineOption(
              id: engine.id,
              label: engine.shortLabel,
              description: PlayerKernelPanel.descriptionOf(engine),
            ),
        ],
        videoFit: _videoFit.name,
        decodeMode: settings.decodeMode,
        subtitleScale: _subtitleScale,
        subtitleMarginY: _subtitleMarginY,
        subtitleDelayEnabled: _activeSubtitleIndex != null,
        subtitleStyleDisabled: _erikaActiveSubtitleIsBitmap(),
        danmakuEnabled: _danmakuOn,
        danmakuBinding: _dmBindingLabel,
        danmakuSearchResults: _dmSearchResults,
        danmakuSearching: _dmSearching,
        danmakuSearchError: _dmSearchError,
        danmakuSearchKeyword: _danmakuSearchKeyword() ?? '',
        anime4kStatus: _anime4kStatus,
        anime4kEnabled: ref.read(settingsProvider).anime4kEnabled,
        sdrToHdrStatus: _sdrToHdrStatus,
        dynamicBrightnessStatus: _dynamicBrightnessStatus,
        dvFelStatus: _dvFelStatus,
        danmakuSpeed: settings.danmakuSpeed,
        danmakuFontSize: settings.danmakuFontSize,
        danmakuColorMode: settings.danmakuColorMode,
        danmakuCustomColor: settings.danmakuCustomColor,
        danmakuOutlineWidth: settings.danmakuOutlineWidth,
        danmakuOutlineColor: settings.danmakuOutlineColor,
        danmakuOpacity: settings.danmakuOpacity,
        danmakuScrollRows: settings.danmakuScrollRows,
        danmakuTopRows: settings.danmakuTopRows,
        danmakuBottomRows: settings.danmakuBottomRows,
        // 屏蔽链（588）：原生 UI 下 Flutter 弹幕层退场，屏蔽必须在这里生效。
        danmakuBlockTop: settings.danmakuBlockTop,
        danmakuBlockBottom: settings.danmakuBlockBottom,
        danmakuBlockWords: settings.danmakuBlockWords
            .split(',')
            .map((w) => w.trim())
            .where((w) => w.isNotEmpty)
            .toList(growable: false),
        // 房间资源面板（590）：原生全屏 Dialog 会盖住 Flutter 面板，
        // 数据下发后由原生自己画（否则真机「面板展不开」）。
        roomCode: widget.roomCode,
        isHost: _isHost,
        onlineUserCount: _onlineUserCount,
        audienceName: _audienceName,
        resourceGroups: _nativeResourceGroups(),
        broadcasts: List<String>.from(_broadcastMessages),
        resourcePanelOpen: _showPanel,
        segmentEnabled: _segmentFeatureEnabled,
        segmentIntroEndMs: _segmentIntroEndMs,
        segmentOutroStartMs: _segmentCreditsStartMs,
        skipPrompt: _skipPromptSegment == null
            ? ''
            : (_skipPromptSegment!.type == MediaSegmentType.intro
                ? 'intro'
                : 'outro'),
        showDebug: settings.showSyncDebug,
        isRoom: isRoom,
        canScreenshot: !Platform.isAndroid,
        locked: _lockController.locked,
        canControl: _canControlPlayback,
        tvMode: settings.tvMode,
        audioStreamCount: _embyAudioStreams.length,
        subtitleStreamCount: _embySubtitleStreams.length,
      ),
      // Emby 轨显示名（displayInfo，与 Flutter 字幕/音轨菜单同源同名）。
      audioLabels:
          _embyAudioStreams.map((s) => s.displayInfo).toList(growable: false),
      subtitleLabels: _embySubtitleStreams
          .map((s) => s.displayInfo)
          .toList(growable: false),
    );

    // 656：同步推送给 Qt 播放器窗口（若已接管播放）。
    //
    // Qt 侧消费的是同一份 `NativePlayerState`（87 字段），与安卓/鸿蒙
    // 原生 UI 一致。这里额外附带 `playUrl`，Qt 据此决定是否需要 loadfile。
    final qt = MpvSessionPlatform.activeQtAdapter;
    if (qt != null && !qt.isDisposed) {
      // 【窗口 697 回归：Windows 弹幕一直是 0 个】
      // Qt 模式下 mpv 跑在 Qt 进程里，Dart 的 `mpv` 是**空闲引擎**：
      // `positionMs` 恒 0 → 弹幕切窗只覆盖前 30s、`在屏` 恒 0、QML 一条
      // 也画不出来；`paused` 也可能是旧值 → QML 的帧定时器根本不跑。
      // 这里统一用 Qt 的真实播放态覆盖（位置同时作为切窗基准传进去）。
      final stateJson =
          mpv.buildNativePlayerState(positionMsOverride: qt.position).toJson();
      stateJson['durationMs'] = qt.duration;
      stateJson['paused'] = qt.state != AdapterPlaybackState.playing;
      stateJson['speed'] = qt.playbackRate;
      // 803：亮度是 **Qt 本地状态**（mpv 视频亮度，用户拖滑杆/QML 滚轮
      // 改的就是它）。空闲引擎快照里的 brightness 恒为默认 0.5，不剔掉会
      // 在每次状态推送时把滑杆拽回 50%（与音量/位置同类的「镜像拽回」坑）。
      stateJson.remove('brightness');
      // 681：Qt 接管时 `_player` 是**空闲引擎**（`_prepared` 恒 false），
      // 直接用会让 Qt 的占位层「请从资源面板选择要播放的内容」永远显示
      // ——即使 mpv 正在播。改用 Qt 的真实播放态判断。
      //
      // 682：判据收敛到 `hasMedia`——旧实现用
      // `position >= 0 && (duration > 0 || state != stopped)` 推断，而
      // `stopPlayback()` 回传的 `paused:true` 会把状态翻成 `paused`
      // → 删空资源后仍判「有内容」→ 占位文字不显示（真机回归）。
      stateJson['playerReady'] = qt.isAlive && qt.hasMedia;
      // 700：图片鉴权 token（QML 图片拦截器注入请求头；选集面板封面）。
      stateJson['imageToken'] = MpvSessionPlatform.imageAuthToken;
      qt.pushNativeState(
        stateJson,
        playUrl: _currentPlayUrl,
      );
    }
  }

  /// 699：上一次轻量弹幕推送的内容签名（去重，避免 500ms 白推）。
  String _lastQtDanmakuSig = '';

  /// 696：Qt 弹幕增量推送状态——只发没见过的条目（key = timeMs:text），
  /// 换源/屏蔽规则/大跨度 seek 时清空重发（reset）。
  final Set<String> _qtDanmakuPushedKeys = <String>{};
  int _qtDanmakuGen = -1;
  String _qtDanmakuFilterSig = '';
  int _qtDanmakuLastPosMs = 0;

  /// 694 M3：弹幕弹窗共用控制器（Flutter sheet / QML / Android 面板）。
  DanmakuSearchController? _dmPanelController;
  String _dmPanelSignature = '';

  /// 694：Anime4K 状态行（调试面板显示）与应用签名（变化才重放）。
  String _anime4kStatus = '关';

  // ── 698/699：SDR→HDR 增强状态（调试面板两行：直出 / 动态亮度增强）──
  String _sdrToHdrStatus = '关';
  String _dynamicBrightnessStatus = '关';

  /// 699：DV P7 FEL 增强层合成状态（调试面板行）。
  String _dvFelStatus = '— 非 P7';

  /// 699：P7 判定重放（属性/轨晚到时补判）。
  Timer? _dvFelRetryTimer;
  int _dvFelRetryCount = 0;

  /// 699：**活干完**（EL 轨识别 + 双下发完成）→ 停止补扫/短路 tick。
  bool _dvFelResolved = false;

  /// 699：已下发的开关态（tick 短路判据）。
  bool? _dvFelAppliedSwitch;

  /// 698：应用 SDR→HDR 增强（① 直出 mpv 属性 + ② 上映射着色器）。
  /// 调用时机同 [_applyAnime4K]（初始化 / 尺寸就绪 / 设置变更）。
  /// 699：杜比视界 P7 FEL 增强层合成——开关下发（EL dependent 轨选中/取消）
  /// + 生效状态（调试面板）。
  ///
  /// 机制见 [DvFelGuard]：mpv 0.42 `dovi_split` 拆出虚拟 EL dependent 轨，
  /// 开关 = `track-list/N/selected`。字段名均走标量子属性（鸿蒙 MpvLib 不
  /// 支持 NODE）。
  ///
  /// 【判据优先级（源码实证定案）】
  /// 1. **EL dependent 轨**（码流层提取，恒有值——dovi_split BSF 产物，
  ///    本身就是交织 P7 铁证）；
  /// 2. **轨级 profile**（`track-list/N/dolby-vision-profile`——BL 的
  ///    值来自 MKV dvcC/dvvC box，封装缺失时 `unavailable` 读空，
  ///    EL 轨恒有；故扫**所有**轨）；
  /// 3. **Emby 元数据现算**（`ExtendedVideoSubType=DoviProfile76` 等——
  ///    不读适配器缓存，直接 `_embyVideoStream` 现取，免疫赋值时机断链）。
  ///
  /// 【EL 轨可见性】`show-dependent-tracks=no`（默认）时 dependent 轨
  /// 被 `track_is_visible` 过滤出 track-list——扫描前必须先开（699 修
  /// 「资源是 P7 却显示非 P7」的主犯）。
  Future<void> _applyDvFel() async {
    final settings = ref.read(settingsProvider);
    // 699 tick 减耗：**活干完**（EL 识别 + 双下发）且开关态一致 → 短路
    // （500ms tick 会配对调用本函数；短路后零 IPC）。注意终止条件是
    // 「resolved」不是「P7 判定命中」——emby 兜底会早于 mpv 轨就绪命中，
    // 以判定为终止会把补扫掐死在 tracks=0 的窗口（真机回归）。
    if (_dvFelResolved && _dvFelAppliedSwitch == settings.dvFel) return;
    // EL dependent 轨默认隐藏（track_is_visible 过滤）——先显形再扫描。
    await _setMpvProperty('show-dependent-tracks', 'yes');
    // 当前播放轨 id（= BL；判 EL 用「非当前轨」——mpv 会把 EL 连带自动
    // 选中，旧 `!selected` 判据把真 EL 排除（三端「未合成」真因））。
    final curIdStr = await _readMpvProperty('current-tracks/video/id');
    final curId = int.tryParse(curIdStr?.trim() ?? '') ?? -1;
    // 轨扫描（EL dependent 轨 = dovi_split 产物；也是开关下发目标）。
    final tracks = <DvFelTrack>[];
    for (var n = 0; n < DvFelGuard.maxScanTracks; n++) {
      final type = await _readMpvProperty('track-list/$n/type');
      if (type == null || type.isEmpty) break;
      if (type != 'video') continue;
      final dep = await _readMpvProperty('track-list/$n/dependent');
      final sel = await _readMpvProperty('track-list/$n/selected');
      final prof =
          await _readMpvProperty('track-list/$n/dolby-vision-profile');
      final img = await _readMpvProperty('track-list/$n/image');
      final art = await _readMpvProperty('track-list/$n/albumart');
      final title = await _readMpvProperty('track-list/$n/title');
      final idStr = await _readMpvProperty('track-list/$n/id');
      final id = int.tryParse(idStr?.trim() ?? '') ?? -2;
      // 700 合成态取证：decoder 非空 = 该轨真在解码（EL 轨 = 真合成证据）。
      final dec = await _readMpvProperty('track-list/$n/decoder');
      tracks.add(DvFelTrack(
        index: n,
        dependent: DvFelGuard.parseFlag(dep),
        selected: DvFelGuard.parseFlag(sel),
        dolbyVisionProfile: int.tryParse(prof?.trim() ?? '') ?? 0,
        image: DvFelGuard.parseFlag(img),
        albumart: DvFelGuard.parseFlag(art),
        title: title ?? '',
        isCurrent: id == curId && curId >= 0,
        decoder: dec ?? '',
      ));
    }
    final elIndex = DvFelGuard.findElTrackIndex(tracks);
    final anyTrackProfile7 =
        tracks.any((t) => t.dolbyVisionProfile == 7);
    // Emby 兜底**现算**（699：embyDoviProfile 适配器缓存受赋值时机断链，
    // 实测 PlaybackInfo 带 ExtendedVideoSubType 但缓存恒 0——现取免疫）。
    final embyProfile = _embyDoviProfileFrom(_embyVideoStream);
    final profileStr =
        await _readMpvProperty('current-tracks/video/dolby-vision-profile');
    final judged = DvFelGuard.judgeP7(
      mpvProfileStr: profileStr,
      embyProfile: embyProfile,
      elTrackPresent: elIndex != null,
      anyTrackProfile7: anyTrackProfile7,
    );
    String status;
    if (!judged.isP7) {
      // 附三源诊断值（真机一眼定案：mpv:0 轨:无 Emby:0 之类）。
      status = '${DvFelGuard.statusLabel(DvFelState.notP7)}'
          '（${DvFelGuard.diagnose(mpvProfileStr: profileStr, embyProfile: embyProfile, elTrackPresent: elIndex != null)}）';
    } else if (MpvSessionPlatform.isOhos) {
      // 【700 拍板】鸿蒙 EL 链路撤下等上游——内核默认不编 dovi_split
      //（build_ohos.sh OHOS_ENABLE_DV_EL=1 才编），EL 轨/EL 解码器一律
      // 不建、不下发 vf/selected，只播基础层（天然不冻结）。
      status = '— 鸿蒙 EL 等上游（现播基础层）';
      _dvFelResolved = true;
    } else if (elIndex == null) {
      // 声明/实测 P7 但流里无增强层（转码剥掉 / 旧内核不拆 / BSF 缺失）。
      status = DvFelGuard.statusLabel(
          DvFelState.engineUnsupported, judged.source);
    } else {
      // 【双管齐下（699）】一个管「混不混」、一个管「干不干活」：
      // - vf=format=enhancement-layer：合成层丢弃增强层帧（开关关时
      //   画面确定只用基础层）；
      // - track-list/N/selected：EL 轨踢出解码/拉流（开关关时
      //   码率与解码负载减半——弱网卡顿主因之一）。
      await _setMpvProperty(
          'vf', DvFelGuard.enhancementVf(settings.dvFel));
      await _setMpvProperty(
          'track-list/$elIndex/selected', settings.dvFel ? 'yes' : 'no');
      var vo = await _readMpvProperty('current-vo') ?? '';
      // 699：vo 读空兜底——Android surface 档/鸿蒙/Win Qt 均为 gpu-next
      //（texture 档为 gpu）。读空不再误报「vo 非 gpu-next」。
      if (vo.isEmpty) {
        vo = (defaultTargetPlatform == TargetPlatform.windows ||
                defaultTargetPlatform == TargetPlatform.android)
            ? 'gpu-next(兜底)'
            : 'gpu-next(兜底)';
      }
      // 【700 合成态取证】EL 轨 decoder 非空才算真合成——resolve 的
      // elDecoding 输入；「✓ 已合成」不再盲信（开而 EL 没解码 → elIdle）。
      //（本分支 elIndex 已判非空。）
      final elDecoding = tracks
          .where((t) => t.index == elIndex)
          .firstOrNull
          ?.decoder
          .isNotEmpty ??
          false;
      status = DvFelGuard.statusLabel(
        DvFelGuard.resolve(
          enabled: settings.dvFel,
          isP7: true,
          gpuNext: vo.contains('gpu-next'),
          elTrackIndex: elIndex,
          elDecoding: elDecoding,
        ),
        judged.source,
      );
      // 「活干完」= EL 轨识别 + 双下发完成（这才终止补扫——P7 判定命中
      // 不等于完成，emby 兜底会早于 mpv 轨就绪命中，见 12:59 日志回归）。
      // 【700】开关开还要 EL 解码器真跑起来才算完（elIdle 继续补扫——
      // 解码器创建晚于轨就绪，起播头几秒 elIdle 是正常的）；开关关 =
      // 双下发完成即完。
      _dvFelResolved = !settings.dvFel || elDecoding;
    }
    if (_dvFelStatus != status) {
      _dvFelStatus = status;
      if (mounted && !_disposed) _syncNativePanelData();
    }
    // 699 诊断增强：每轨明细 + 显形开关读回 + vo 原文（异常一次定案）。
    final showDep = await _readMpvProperty('show-dependent-tracks');
    final voRaw = await _readMpvProperty('current-vo') ?? '';
    final trackDump = tracks
        .map((t) =>
            '${t.index}{dep=${t.dependent ? 1 : 0} sel=${t.selected ? 1 : 0} '
            'prof=${t.dolbyVisionProfile} img=${t.image ? 1 : 0} '
            'cur=${t.isCurrent ? 1 : 0} dec=${t.decoder.isEmpty ? 0 : 1} '
            '"${t.title}"}')
        .join(' ');
    // WARN 捕获：mpv 侧 'dovi_split' BSF not available / Profile 7 splitter
    // 等关键警告是 EL 轨不创建的一锤定音证据（699 安卓真因即此类）——
    // 适配器 ring 里捞出来拼进本行，免翻全量日志。
    final mpvWarn = (_player is MpvPlayerAdapter)
        ? (_player as MpvPlayerAdapter)
            .recentMpvErrors()
            .where((e) =>
                e.contains('dovi') ||
                e.contains('Dolby') ||
                e.contains('BSF') ||
                e.contains('enhancement'))
            .join(' | ')
        : '';
    LogService().log('DV-FEL',
        'status=$status (dvFel=${settings.dvFel}, profile=${profileStr ?? '-'}, tracks=${tracks.length}, el=$elIndex, emby=$embyProfile, showDep=${showDep == null ? '读取失败' : (showDep.isEmpty ? '空(疑bool串化失败)' : showDep)}, vo=$voRaw) tracks=[$trackDump]${mpvWarn.isEmpty ? '' : ' mpvWarn=[$mpvWarn]'}');
    _dvFelAppliedSwitch = settings.dvFel;
    _armDvFelRetry();
  }

  /// 699：补扫重放（属性/轨起播后才就绪）——未 resolved 前每 2s 重判，
  /// EL 识别+下发完成或超限（约 30s）即停；换媒由 [_loadStream] 清零重启。
  void _armDvFelRetry() {
    if (_dvFelResolved) return;
    if (_dvFelRetryCount >= 15) return;
    _dvFelRetryTimer?.cancel();
    _dvFelRetryTimer = Timer(const Duration(seconds: 2), () {
      _dvFelRetryTimer = null;
      if (!mounted || _disposed) return;
      _dvFelRetryCount++;
      unawaited(_applyDvFel());
    });
  }

  /// 已下发的音频直通组合（签名短路）。
  String? _audioPassthroughSig;

  /// 【700 鸿蒙直通喂法·验证期开关】ao_ohaudio 的 `ohaudio-passthrough-mode`：
  /// 2 = 裸 E-AC-3 帧（剥 IEC61937 burst 头；Android ENCODING_E_AC3 同款
  /// 语义，**默认/首选**）；1 = IEC61937 封装原样喂。
  /// 全 GitHub 无 OH Audio E_AC3 公开用例，两种喂法需真机点灯验证——
  /// 构建时 `--dart-define=OHOS_PT_MODE=1` 切换（验过即定稿，届时删开关）。
  static const int kOhosPtFeedMode =
      int.fromEnvironment('OHOS_PT_MODE', defaultValue: 2);

  /// 音频直通下发（bitstream passthrough）。
  ///
  /// 【机制】mpv `audio-spdif`：列出走 IEC61937 直通的编码（不解码直发
  /// 功放）；`af=lavcac3enc`：多声道 PCM 转 AC3 640k 透传（兜底开关）。
  /// mpv 自带回落：直通建不出音频输出 → 自动退回 PCM 不哑。
  /// 【鸿蒙】系统仅 E_AC3 接口（API 19+）：只列 eac3；AC3 内容经
  /// E-AC3 兼容通路（Kodi 技巧，ao 侧处理）。
  /// 【iOS】Erika 引擎无 mpv 通路 → 静默跳过。
  Future<void> _applyAudioPassthrough() async {
    final settings = ref.read(settingsProvider);
    final on = settings.audioPassthrough;
    final fallback = on && settings.audioPassthroughFallback;
    final ohos = MpvSessionPlatform.isOhos;
    final sig = '$on/$fallback/$ohos';
    if (_audioPassthroughSig == sig) return;
    // iOS（Erika）无 mpv → 标记后跳过（不算未完成）。
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      _audioPassthroughSig = sig;
      return;
    }
    _audioPassthroughSig = sig;
    // 直通编码清单：鸿蒙限 eac3（系统唯一压缩接口）；其余端全格式。
    final spdif = on ? (ohos ? 'ac3,eac3' : 'ac3,eac3,dts,dts-hd,truehd') : '';
    await _setMpvProperty('audio-spdif', spdif);
    // 兜底：多声道 PCM（≥3 声道）转码透传。鸿蒙转 eac3（系统接口）。
    final af = fallback
        ? (ohos ? 'lavcac3enc=encoder=eac3' : 'lavcac3enc')
        : '';
    await _setMpvProperty('af', af);
    // 【700 鸿蒙】喂法开关（ao init 时读取；换媒/重进生效）。
    if (ohos) {
      await _setMpvProperty('ohaudio-passthrough-mode', '$kOhosPtFeedMode');
    }
    LogService().log('Audio',
        '直通: on=$on 兜底=$fallback spdif=${spdif.isEmpty ? '(关)' : spdif} af=${af.isEmpty ? '(无)' : af}${ohos ? ' 喂法=$kOhosPtFeedMode' : ''}');
  }

  /// 699 卡顿归因：开始缓冲时记录「码率 vs 网速」（网络不足明示）。
  Future<void> _logStallAttribution() async {
    final rateBps = await _readVideoStreamRate();
    final kbps = _mediaBitrate > 0 ? _mediaBitrate : _videoBitrate;
    LogService().log('Diag',
        stallAttribution(kbps: kbps, rateKbps: rateBps == null ? null : (rateBps * 8 / 1000).round()));
  }

  Future<void> _applySdrToHdr() async {
    final settings = ref.read(settingsProvider);
    final mpv = _player;
    final isHdrContent = mpv is MpvPlayerAdapter ? mpv.isHdrContent : false;
    // iOS（Erika，非 mpv）无 mpv 通路 → 静默跳过。
    final isIos = defaultTargetPlatform == TargetPlatform.iOS;
    // 显示 HDR 能力：mpv 适配器回读；未知时保守按「不支持」（静默跳过）。
    bool displayHdr = false;
    if (mpv is MpvPlayerAdapter) {
      displayHdr = mpv.mpvDisplayHdr ?? false;
    }
    final directOn = settings.sdrToHdr;

    // ① 直出：写 mpv target-trc=pq + target-peak（守卫：非 HDR 屏 / 片源 HDR / iOS）。
    final directSkip = SdrToHdrDirectGuard.check(
      directOn: directOn,
      displayHdr: displayHdr,
      isHdrContent: isHdrContent,
    );
    String directStatus;
    if (isIos) {
      directStatus = '跳过：iOS 无 mpv';
    } else if (directSkip != SdrToHdrDirectSkipReason.none) {
      directStatus = directSkip.label;
    } else {
      directStatus = '✓ 直出 ${settings.sdrToHdrTargetNits}nits';
      final mpvAdapter = mpv;
      if (mpvAdapter is MpvPlayerAdapter) {
        mpvAdapter.setSdrToHdr(
          enabled: true,
          targetNits: settings.sdrToHdrTargetNits,
        );
      }
    }
    // 关闭直出时回退 SDR 输出。
    if (!directOn && !isIos && mpv is MpvPlayerAdapter) {
      mpv.setSdrToHdr(enabled: false);
    }

    // ② 动态亮度增强（单选，与 Anime4K 互斥；699 起与开关①解耦）。
    //
    // 【生效判定（699 定稿）】跟随「输出是否 HDR」：HDR 片源（自动直出）
    // 或开开关①（SDR 转 HDR 直出）→ 生效；SDR 输出**不应用**（抬升的
    // 高光装不下、裁切发白，不是增强）。
    final hdrOutput = isHdrContent || directOn;
    String dynStatus;
    if (!settings.dynamicBrightness) {
      // 未选中：glsl-shaders 槽位归 Anime4K/off 管，这里**绝不碰**链
      //（旧实现在 `off` 时也清链，会误删 Anime4K 的链——竞态）。
      dynStatus = '关';
    } else if (isIos) {
      dynStatus = '跳过：iOS 无 mpv';
      await _setMpvProperty('glsl-shaders', '');
    } else {
      final skip = DynamicBrightnessGuard.check(
        enabled: true,
        displayHdr: displayHdr,
        hdrOutput: hdrOutput,
      );
      if (skip != DynamicBrightnessSkipReason.none) {
        dynStatus = skip.label;
        // 选了但守卫拦截 → 清空链（避免残留；Anime4K 已因单选跳过）。
        await _setMpvProperty('glsl-shaders', '');
      } else {
        final result = await DynamicBrightnessPipeline.apply(
          enabled: true,
          displayHdr: displayHdr,
          hdrOutput: hdrOutput,
          setProperty: _setMpvProperty,
          readProperty: _readMpvProperty,
          recentErrors: _recentMpvErrors,
        );
        dynStatus = result.statusLabel;
        if (!result.applied) {
          await _setMpvProperty('glsl-shaders', '');
        }
      }
    }

    if (_sdrToHdrStatus != directStatus) {
      _sdrToHdrStatus = directStatus;
      if (mounted && !_disposed) _syncNativePanelData();
    }
    if (_dynamicBrightnessStatus != dynStatus) {
      _dynamicBrightnessStatus = dynStatus;
      if (mounted && !_disposed) _syncNativePanelData();
    }
    LogService().log('SDR→HDR',
        '直出=$directStatus | 动态亮度增强=$dynStatus (display=$displayHdr)');
  }
  String _anime4kSig = '';

  /// 弹幕弹窗状态镜像（进 NativePlayerUiExtras 快照，原生壳只读渲染）。
  String _dmBindingLabel = '未匹配';
  bool _dmSearching = false;
  String _dmSearchError = '';
  final List<NativeDanmakuSearchResult> _dmSearchResults = [];

  /// 699：500ms 节拍里的**轻量**弹幕推送（只重算弹幕窗口，不动面板数据）。
  ///
  /// Qt 模式下 mpv 在 Qt 进程，Dart 侧没有安卓/鸿蒙那条 200ms 原生 UI
  /// 轮询；弹幕时间窗必须自己跟着播放位置推进，否则窗口冻结在首次推送的
  /// 位置 → 「在屏 0」、画面一条不显示（真机回归）。
  ///
  /// 与 [_syncNativePanelData] 的区别：这里**不重建**剧集/版本/轨道列表，
  /// 只把当前弹幕窗口 + 统计塞进一份最小快照，成本与播放位置成正比而非
  /// 与剧集数量成正比。
  ///
  /// 696：**增量推送**——只发没见过的条目（key = timeMs:text 去重），不再
  /// 整窗每 500ms 全量重推（QVariantList 全量重建 + QML 全量 reindex =
  /// 「一顿一顿」的 2Hz GC 节律源）。换集/屏蔽规则变化 → reset 全量重发
  /// + QML 清缓存（旧集弹幕不串场）；回跳 seek → 只清已推集合并重发
  /// （QML 飞行缓存保留，行号不跳）。
  void _pushQtDanmakuTick() {
    // 698 N62：弹幕开关门控——关闭时不推（Windows「关了弹幕还在显示」
    // 根因：tick 无门控，QML 收到推送就渲染）。
    if (!_danmakuOn) return;
    final mpv = _player;
    final qt = MpvSessionPlatform.activeQtAdapter;
    if (mpv is! MpvPlayerAdapter || qt == null || qt.isDisposed || _disposed) {
      return;
    }
    final posMs = qt.position;
    final window = mpv.buildDanmakuWindowFor(posMs);
    final stats = mpv.danmakuStats;
    final filterSig = mpv.danmakuFilterSig;
    // reset（换源/换屏蔽规则）→ Qt 侧清缓存；回跳 seek → 只重发（行号稳定）。
    final reset = mpv.danmakuGeneration != _qtDanmakuGen ||
        filterSig != _qtDanmakuFilterSig;
    if (reset || posMs + 1000 < _qtDanmakuLastPosMs) {
      _qtDanmakuPushedKeys.clear();
    }
    _qtDanmakuGen = mpv.danmakuGeneration;
    _qtDanmakuFilterSig = filterSig;
    _qtDanmakuLastPosMs = posMs;
    // 集合粗上限：清空无害（重复条目 QML reindex 去重、过期条目
    // syncFlying 自然淘汰）。
    if (_qtDanmakuPushedKeys.length > 4000) _qtDanmakuPushedKeys.clear();
    final fresh = <NativeDanmakuItem>[];
    for (final e in window) {
      if (!_qtDanmakuPushedKeys.add('${e.timeMs}:${e.text}')) continue;
      // 710：首推/reset 过滤已飞太久的过期条目——弹幕加载晚（真机：开播
      // 67s 才 loaded）或 reset 重推时，窗口里含 timeMs < pos-1s 的在飞
      // 条目，Qt 侧按 elapsed 算 x → 直接落在屏幕中段「凭空蹦出」。
      // 丢掉这些条目（只丢 >1s 的，1s 内的仍在右边缘附近，从右进自然）。
      if (reset && e.timeMs < posMs - 1000) continue;
      fresh.add(e);
    }
    if (fresh.isEmpty && !reset) {
      // 条目无新增：只推统计（「在屏」等仍要跟手），全都没变才跳过。
      final sig = '${stats.total}|${stats.onscreen}|${stats.blocked}';
      if (sig == _lastQtDanmakuSig) return;
      _lastQtDanmakuSig = sig;
      qt.pushStatePatch(
        <String, Object?>{
          'danmakuTotal': stats.total,
          'danmakuBlocked': stats.blocked,
          'danmakuOnscreen': stats.onscreen,
        },
      );
      return;
    }
    _lastQtDanmakuSig = '${stats.total}|${stats.onscreen}|${stats.blocked}';
    qt.pushNativeState(
      <String, Object?>{
        if (reset) 'danmakuReset': true,
        'danmakuItems': fresh.map((e) => e.toJson()).toList(growable: false),
        'danmakuTotal': stats.total,
        'danmakuBlocked': stats.blocked,
        'danmakuOnscreen': stats.onscreen,
      },
    );
  }

  /// 原生命令通用路由（Phase 2）：把 adapter 转发来的命令接到现成 handler。
  ///
  /// 路由矩阵见 docs/native_player_command_routing.md。adapter 自处理
  /// 播放/seek/音量/倍速/退出，这里只收其余类。未接入的（Phase 4/5/6）
  /// 打日志忽略，不崩。
  Future<void> _handleNativeUiCommand(NativePlayerCommand command) async {
    if (!mounted || _disposed) return;
    // 622：房间观众拒绝播放控制类命令（兜底，不依赖原生按钮是否守卫）。
    if (!_canControlPlayback &&
        PlayerScreen.isPlaybackControlCommand(command)) {
      LogService().log('Player', '观众无权执行: ${command.runtimeType}');
      return;
    }
    // 677：Qt 房间模式下「退出」要先弹「解散/离开房间」确认，
    // 不能像单人那样直接退页（房主离开会解散房间，必须确认）。
    //
    // 687：单人模式补上退出分支——此前 `RequestExit` **没有 case**
    // （落到 switch 的 default 被静默丢弃），导致单人点 Qt 窗口的
    // 原生 X 或左上角返回按钮**毫无反应**。
    if (command is RequestExit) {
      if (widget.roomCode != null && _roomQtActive) {
        final shouldPop = await _confirmLeaveRoom();
        if (!mounted) return;
        if (shouldPop) {
          await _safePopPlayerPage();
          await MpvSessionPlatform.closeQtPlayer();
          // 780：确认后跳 Flutter 窗口（Qt 窗已关——主窗拉回前台）。
          unawaited(_focusFlutterWindow());
        } else {
          // 取消：把 Qt 播放窗拉回最前（否则焦点还在面板上）
          MpvSessionPlatform.activeQtAdapter?.focus();
        }
      } else {
        // 单人：直接退出（用户选定「点 X 直接退出」语义）——
        // 关 Qt 播放窗 + 回详情页，主窗保留。
        await _safePopPlayerPage();
        await MpvSessionPlatform.closeQtPlayer();
      }
      return;
    }
    switch (command) {
      case SelectAudio(:final id):
        // id = Emby 索引 + 1（与 SelectSubtitle 同约定；旧实现不减 1 →
        // 面板点选项永远错位一条（真机回归「面板没对接选项」））。
        if (id > 0) _selectEmbyAudio(id - 1);
      case SelectSubtitle(:final id):
        // id<=0 = 关闭字幕（与 Flutter 面板 null 分支一致）。
        if (id <= 0) {
          _player.activeSubtitleTracks = [];
          _useServerSubtitleBurnIn = false;
          _activeSubtitleIndex = null;
          _activeLocalSubtitlePath = null;
          _subtitleDelayReloadTimer?.cancel();
        } else {
          _selectEmbySubtitle(id - 1);
        }
      case AddSubtitle():
        unawaited(_loadLocalSubtitle());
      case SelectEpisode(:final index):
        await _switchToEpisode(index);
      case SelectVersion(:final index):
        final sources = _currentMediaSources;
        if (index >= 0 && index < sources.length) {
          await _switchMediaSource(sources[index]);
        }
      case ToggleDanmaku():
        _toggleDanmaku();
      case ToggleAnime4K():
        // 694：调试面板隐藏开关（真机验证入口；设置页开关是正式入口）。
        final cur = ref.read(settingsProvider).anime4kEnabled;
        LogService().log('Anime4K', 'toggle cmd received, cur=$cur -> ${!cur}');
        unawaited(ref
            .read(settingsProvider.notifier)
            .update(anime4kEnabled: !cur));
        unawaited(_applyAnime4K(force: true));
        unawaited(_applySdrToHdr());
        unawaited(_applyDvFel());
      case SearchDanmaku(:final keyword):
        unawaited(_searchDanmakuFromPanel(keyword));
      case BindDanmaku(:final episodeId):
        unawaited(_bindDanmakuFromPanel(episodeId));
      case UnbindDanmaku():
        unawaited(_unbindDanmakuFromPanel());
      case SetSubtitleStyle(:final style):
        _applyNativeSubtitleStyle(style);
      case SetSubtitleDelay(:final delayMs):
        _applyNativeSubtitleDelay(delayMs);
      case SetDecodeMode(:final mode):
        _applyNativeDecodeMode(mode);
      case AdjustDisplay(:final key, :final value):
        _applyNativeAdjustDisplay(key, value);
      case ResetDisplay(:final scope):
        // 显示调节面板「恢复默认」：字幕段/弹幕段独立重置（对齐 Flutter
        // DisplayAdjustPanel 的两个 onReset）。
        if (scope == 'subtitle') {
          _onSubtitleStyleReset();
        } else if (scope == 'danmaku') {
          ref.read(settingsProvider.notifier).update(
                danmakuSpeed: 0.7,
                danmakuFontSize: 0.5,
                danmakuOpacity: 0.8,
              );
          unawaited(_applyErikaDanmakuConfig());
          _syncNativePanelData();
        }
      case SetSegmentMark(:final kind, :final positionMs):
        _applyNativeSegmentMark(kind, positionMs);
      case ClearSegmentMark(:final kind):
        _applyNativeSegmentClear(kind);
      case SkipSegment():
        // 原生底栏跳过胶囊 → 复用 Dart 跳转语义（片头跳段末；片尾进下一集/
        // 结局退出），与安卓提示按钮完全一致。
        _performSkipSegment();
      case ToggleLock():
        _toggleScreenLock();
      case CycleVideoFit():
        _cycleVideoFit();
      case ToggleOrientation():
        _toggleOrientation();
      case ShareRoom():
        _showShareRoomDialog();
      case ToggleResourcePanel():
        // 房间模式资源面板（590）：原生全屏窗口内自带 320dp 面板，
        // 切换 `_showPanel` 并立即重推快照（原生据此显隐 + 收窄 surface）。
        setState(() => _showPanel = !_showPanel);
        _syncNativePanelData();
      case ToggleDebug():
        // 697：原生调试面板的关闭按钮 → 关设置项（等价于设置页开关）。
        // 此前 `ToggleDebug` 命令已定义但**没有 case 分支**，被静默丢弃。
        ref.read(settingsProvider.notifier).update(showSyncDebug: false);
        _syncNativePanelData();
      case ToggleRoomSync():
        // 591：该命令此前**无 case 分支**（解析后静默丢弃）。房间同步
        // 重连（房主/观众手动触发），复用既有 `_setupRoomSync`。
        LogService().log('mpv', '原生请求重连房间同步');
        _setupRoomSync();
      case ToggleResourceGroup(:final index):
        // 折叠态由 Dart 持有（与 Flutter 面板同一份数据源），原生只发意图。
        if (index >= 0 && index < _resourceGroups.length) {
          setState(() => _resourceGroups[index].collapsed =
              !_resourceGroups[index].collapsed);
          _syncNativePanelData();
        }
      case ToggleResourceSeason(:final groupIndex, :final seasonIndex):
        if (groupIndex >= 0 && groupIndex < _resourceGroups.length) {
          final seasons = _resourceGroups[groupIndex].seasons;
          if (seasonIndex >= 0 && seasonIndex < seasons.length) {
            setState(() => seasons[seasonIndex].collapsed =
                !seasons[seasonIndex].collapsed);
            _syncNativePanelData();
          }
        }
      case RemoveResourceEpisode(:final index):
        _removeEpisode(index);
        _syncNativePanelData();
      case OpenResourceSearch():
        // 原生窗口内无法直接调 Flutter 路由：回到 Flutter 执行既有
        // `pushRoomResourceSearch` 流程（选完资源再回播放页）。
        unawaited(_openRoomResourceSearchFromNative());
      case SwitchEngine(:final engine):
        final target = PlayerEngine.values.firstWhere(
          (e) => e.id == engine,
          orElse: () => _currentEngine,
        );
        await _switchPlayerKernel(target);
      case TakeScreenshot():
        unawaited(_probeSnapshot());
      default:
        // Phase 4/5/6 才接的命令（弹幕设置/房间/调试/引擎）：忽略。
        LogService().log('mpv',
            '原生命令暂不支持（后续 Phase）: ${command.toMap()['type']}');
    }
  }

  // ── 原生命令 → 现成机制的最小适配（Phase 2 协议层）──────────

  /// 字幕样式：原生给 fontSize/opacity/色，映射到 Flutter 的 scale 机制
  /// （scale = fontSize / 16 基准），再走既有的 apply+save。
  void _applyNativeSubtitleStyle(NativeSubtitleStyle style) {
    final scale = (style.fontSize / 16.0).clamp(0.5, 3.0);
    _onSubtitleScaleChanged(scale);
  }

  /// 字幕延迟：直接复用既有 setter（含归零恢复原素材的分支）。
  void _applyNativeSubtitleDelay(double delayMs) {
    _onSubtitleDelayChanged(delayMs.round());
  }

  /// 解码模式：复用既有 `_switchDecodeMode`（含暂停/切解码/seek 刷新/持久化）。
  Future<void> _applyNativeDecodeMode(String mode) =>
      _switchDecodeMode(mode);

  /// 显示调节：原生面板 6 个滑杆 key → 既有 setter（含持久化/应用）。
  void _applyNativeAdjustDisplay(String key, double value) {
    switch (key) {
      case 'subtitleScale':
        _onSubtitleScaleChanged(value.clamp(0.5, 3.0));
      case 'subtitleMarginY':
        _onSubtitleMarginYChanged(value.round().clamp(0, 200));
      case 'subtitleDelayMs':
        _onSubtitleDelayChanged(value.round().clamp(-5000, 5000));
      case 'danmakuSpeed':
        _onDanmakuSpeedChanged(value.clamp(0.5, 2.0));
      case 'danmakuFontSize':
        _onDanmakuFontSizeChanged(value.clamp(0.5, 2.0));
      case 'danmakuOpacity':
        _onDanmakuOpacityChanged(value.clamp(0.1, 1.0));
      default:
        LogService().log('Player', '未知原生显示调节 key: $key=$value');
    }
  }

  /// 片头片尾标记：原生面板已做二次确认，这里直接按命令位置落库。
  void _applyNativeSegmentMark(String kind, int positionMs) {
    final type =
        kind == 'outro' ? MediaSegmentType.outro : MediaSegmentType.intro;
    unawaited(_markSegmentAt(type, positionMs: positionMs));
  }

  /// 清除片头/片尾标记（原生二次确认里的「清除」）。
  void _applyNativeSegmentClear(String kind) {
    final type =
        kind == 'outro' ? MediaSegmentType.outro : MediaSegmentType.intro;
    unawaited(_clearSegmentAt(type));
  }

  /// 切换/重建前释放旧引擎：可 await 的 await（Erika），
  /// fvp(mdk) 为 `void async` → settle 等待其原生 teardown 落定。
  ///
  /// 目的：避免新引擎在旧引擎**异步释放窗口**内创建 —— 否则音频输出争用
  /// （TrueHD 卡顿）、原生状态回调劣化（播放/暂停图标不动）。
  Future<void> _disposeOldEngine() async {
    final old = _player;
    // 原生 UI 桥先拆除：监听器随旧适配器销毁（在其 dispose 释放
    // ValueNotifier 之前 removeListener，避免对已释放对象操作）。
    _detachNativeUiBridge(old);
    LogService().log('Player', '[dispose-old] 开始 type=${old.runtimeType}', sync: true);
    if (old is AsyncDisposablePlayer) {
      final disposable = old as AsyncDisposablePlayer;
      try {
        // 631：2s → 4s。Windows 的 MPV 销毁要依次释放 libmpv ctx、等
        // mpv SHUTDOWN 事件、再 destroySurface（HWND）；2s 在慢机器上
        // 容易超时，超时后本方法继续返回、新引擎立刻创建，旧 session 仍在
        // 后台销毁 → 与新建的 gpu-next 渲染上下文抢同一 HWND/驱动资源。
        await disposable.disposeAsync().timeout(const Duration(seconds: 4));
      } catch (e) {
        LogService().log('Player', '[dispose-old] disposeAsync 异常: $e', sync: true);
      }
      LogService().log('Player', '[dispose-old] disposeAsync 完成', sync: true);
      await Future<void>.delayed(const Duration(milliseconds: 150));
    } else {
      try {
        old.dispose();
      } catch (e) {
        LogService().log('Player', '[dispose-old] dispose 异常: $e', sync: true);
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    LogService().log('Player', '[dispose-old] 结束', sync: true);
    // 复位 per-player 去重态：确保新引擎一定重写 audio.avfilter/后端
    _lastAudioFilter = null;
    _lastAudioFilterCodec = '';
  }

  /// 开播前按内容重建引擎/适配器（此时尚未 open，无"播放中拆台"）。
  Future<void> _recreateEngineForLoad(
      PlayerEngine engine, ErikaOutputMode outputMode) async {
    if (!mounted) return;
    LogService().log('Player',
        '内容路由重建引擎: ${_currentEngine.label} → ${engine.label} (erikaMode=$outputMode)');
    // 645：分步日志。上次崩溃前只有「内容路由重建引擎」一行，无法判断
    // 崩在哪一步。这里每步都落盘（同步写），崩溃现场可精确到行。
    LogService().log('Player', '[rebuild] 1/7 停旧引擎', sync: true);
    // 先停旧引擎（原生视图还在渲染时摘掉会访问已分离 surface → 卡顿/崩溃）
    try {
      _player.state = AdapterPlaybackState.stopped;
    } catch (_) {}
    LogService().log('Player', '[rebuild] 2/7 取消订阅', sync: true);
    _stateSub?.cancel();
    _statusSub?.cancel();
    _eventSub?.cancel();
    _tracksSubscription?.cancel();
    _positionTimer?.cancel();
    _skipPromptTimer?.cancel();
    _diagnosticTimer?.cancel();
    _sampleTimer?.cancel();
    // 换内核后位置会重新落点，清掉旧引擎的片段判定基线。
    _skipPromptSuppressed = true;
    _skipController.reset();
    _skipPromptPlaybackWatch.reset();
    _skipPromptTimer?.cancel();
    _skipPromptTimer = null;
    _skipPromptSegment = null;
    // 694 三段式释放（真机「MDK→MPV 仍闪退」定稿）：先**静止**渲染线程
    //（stop 发出即走，waitFor 真等停转）→ 再卸视频视图（渲染已静止，
    // surface 销毁安全）→ 最后删除（await disposeAsync：纹理→delete→
    // settle，无视图、无并发）。旧「先删后卸」与「先卸后删」各有 UAF
    // 相撞面（两种顺序真机都崩过），三段式把两个面同时消除。
    LogService().log('Player', '[rebuild] 3/8 静止旧引擎', sync: true);
    final oldEngine = _player;
    if (oldEngine is PlayerQuiesceable) {
      await (oldEngine as PlayerQuiesceable).quiesce();
    }
    if (!mounted || _disposed) return;
    LogService().log('Player', '[rebuild] 4/8 隐藏视频层', sync: true);
    setState(() => _switchingEngine = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _disposed) return;
    LogService().log('Player', '[rebuild] 5/8 释放旧引擎', sync: true);
    await _disposeOldEngine();
    if (!mounted || _disposed) return;
    LogService().log('Player', '[rebuild] 6/8 创建新引擎', sync: true);
    // 原子赋值：_currentEngine 与 _player 紧邻同步更新（中间无 await），避免帧内错配。
    _currentEngine = engine;
    _player = PlayerEngineFactory.create(
      engine,
      erikaOutputMode: outputMode,
      erikaBackgroundPlayback:
          ref.read(settingsProvider).erikaBackgroundPlayback,
      erikaReadAheadMb: ref.read(settingsProvider).erikaReadAheadMb,
      erikaBackBufferMb: ref.read(settingsProvider).erikaBackBufferMb,
    );
    _attachNativeUiBridge(_player);
    _switchingEngine = false;
    LogService().log('Player', '[rebuild] 7/8 初始化属性', sync: true);
    await _initPlayerProperties();
    if (!mounted || _disposed) return;
    LogService().log('Player', '[rebuild] 8/8 完成', sync: true);
    // _initPlayerProperties 不覆盖的三项（initState 单独写、重建后会丢）：
    // 字幕属性 / 音频后端 / 音频滤镜策略（_disposeOldEngine 已复位去重态，
    // 此处重写保证新引擎与起播一致）。
    if (_currentEngine != PlayerEngine.mpv) {
      _player.setProperty('subtitle', '1');
      _player.setProperty('subtitle.font.size', '40');
      _player.setProperty('subtitle.border', '2');
      _player.setProperty('subtitle.shadow', '1');
    }
    _applySubtitleStyle();
    // 694 S2：引擎属性就绪后应用 Anime4K（初值；尺寸就绪后会签名重放）。
    unawaited(_applyAnime4K());
    unawaited(_applySdrToHdr());
    unawaited(_applyDvFel());
    unawaited(_applyAudioPassthrough());
    final renderer = AppSettings.effectiveAudioRenderer(
        ref.read(settingsProvider).audioRenderer);
    if (renderer != 'auto') {
      _player.audioBackends = [renderer];
    }
    _applyAudioFilterPolicy(codec: _currentAudioCodec());
    _setupPlayerListeners();
    if (engine == PlayerEngine.erika) {
      _applyErikaDanmaku();
      // 766：Erika 档推 Now Playing（锁屏/控制中心元数据 + 上/下集按钮）。
      unawaited(_pushNowPlayingInfo());
    }
  }

  /// 加载流并返回 texture 是否就绪
  ///
  /// 加载中返回（dispose）会与本协程竞争：每个 native 调用与 `await` 续体
  /// 前都必须查 `mounted`，否则会对已销毁的 mdk 对象发起调用导致原生崩溃。
  Future<bool> _loadStream({
    String? itemId,
    int? subtitleStreamIndex,
    String? mediaSourceId,
    String? serverId,
    int startMs = 0,
    int? fallbackDurationMs,
  }) async {
    _fallbackDurationMs = fallbackDurationMs ?? 0;
    // 699：换媒/手动加载清 EOF 快败链（重载恢复链**不**重置——
    // 由 _streamReload.inFlight 区分：恢复重载走 beginFlight 后才进来）。
    if (!_streamReload.inFlight) _eofPolicy.reset();
    // 700 面包屑：重载路径进 _loadStream 同步落盘（崩溃链定位）。
    if (_streamReload.inFlight) {
      LogService().log('Player', '重载进 _loadStream', sync: true);
    }
    // 699：换媒重启 P7 判定重放。
    _dvFelRetryCount = 0;
    _dvFelResolved = false;
    _dvFelAppliedSwitch = null;
    _audioPassthroughSig = null;
    _dvFelRetryTimer?.cancel();
    _dvFelRetryTimer = null;
    if (!mounted) return false;
    _beginSkipPromptSuppression();
    // 会话级 EGL 守卫基准（v1.2.14）：本次流加载前的检测器状态快照。
    _eglFaultAtSessionStart = eglFaultDetector.fault;
    final targetItemId = itemId ?? widget.itemId;
    final effectiveMediaSourceId = mediaSourceId ??
        (targetItemId == widget.itemId ? widget.mediaSourceId : null);

    final effectiveServerId = serverId ?? widget.serverId;
    // 换内容：按内容 id 恢复字幕样式（无记录沿用当前内存值）
    unawaited(_restoreSubtitleStyleForContent());
    try {
      if (!mounted) return false;
      final embyService = ref.read(mediaServerForProvider(effectiveServerId));
      final config = ref.read(embyConfigForProvider(effectiveServerId));
      final token = config?.accessToken ?? '';

      // 700：适配层取流解析（Emby 同步拼 URL；飞牛需 play_info 解析
      // media_guid）→ URL + 鉴权头一次性拿到，后续各注入点复用。
      // 飞牛云盘直链过期自愈：流错误重载时 _playTargetForceRefresh=true →
      // 强制重签直链（Emby 忽略该参数）。
      final forcePlayTargetRefresh = _playTargetForceRefresh;
      _playTargetForceRefresh = false;
      final playTarget = await embyService.resolvePlayTarget(
        targetItemId,
        mediaSourceId: effectiveMediaSourceId,
        subtitleStreamIndex: subtitleStreamIndex,
        forceRefresh: forcePlayTargetRefresh,
      );
      final proxyUrl = playTarget.url;
      final streamHeaders = playTarget.headers;

      // 播放会话上报上下文（切集重生成 sessionId、重置 start 标记）
      _reportService = embyService;
      _reportItemId = targetItemId;
      _reportServerConfigId = config?.id;
      _reportMediaSourceId = effectiveMediaSourceId;
      _reportStarted = false;
      _stopReportTimer();
      // 官方 PlaySessionId（Emby 据此把进度写入 UserData）+ 媒体源
      // （STRM 直链播放解析 DirectStreamUrl 用）；失败回退本地生成
      final playbackInfo = await embyService.getPlaybackInfo(
        itemId: targetItemId,
        mediaSourceId: effectiveMediaSourceId,
      );
      _playSessionId = playbackInfo.playSessionId ?? const Uuid().v4();

      // STRM 直链播放：开启且未请求内嵌字幕时，优先服务器返回的绝对直链
      // （DirectStreamUrl / .strm 内容 URL），服务器不兼容则回退代理。
      final strmEnabled =
          subtitleStreamIndex == null && (config?.strmDirectPlay ?? false);
      final source = playbackInfo.sourceById(effectiveMediaSourceId);
      final sourceRuntimeMs =
          source?.runTimeTicks != null && source!.runTimeTicks! > 0
              ? source.runTimeTicks! ~/ 10000
              : 0;
      if (sourceRuntimeMs > 0) {
        _fallbackDurationMs = sourceRuntimeMs;
      }
      // 698 N62：回退重试时跳过直链（_strmProxyRetried → 强制代理）。
      final streamUrl = (strmEnabled && !_strmProxyRetried)
          ? resolveStrmDirectUrl(source: source, proxyUrl: proxyUrl)
          : proxyUrl;
      _strmDirectActive = strmEnabled && streamUrl != proxyUrl;
      if (strmEnabled && streamUrl != proxyUrl) {
        LogService().log('Player', 'STRM 直链播放: $streamUrl');
      }

      // 700：本机播放地址 = 云盘续签 302（`/go`，过期后 mpv 重连自动换链）
      // 优先；房间广播仍用 [streamUrl] 原始直链（观众设备各自解析/续签）。
      //
      // 824：多线程加速——仅对开启该开关的服务器改写为本地代理 URL，
      // 后台 2+1 条长连接并发拉取（避开单连接限速）。开关关闭时完全不变。
      var localPlayUrl = playTarget.renewUrl ?? streamUrl;
      if (config?.multiConnEnabled == true) {
        final base = LocalMediaProxy.instance.baseUrl;
        final mcStatus = LocalMediaProxy.instance.multiConnStatus;
        // 824：403 风控降级后自动回退直连（下次起播不再走代理）。
        final mcDegraded = mcStatus.contains('降级');
        if (base != null && !mcDegraded) {
          localPlayUrl = '$base/stream'
              '?u=${Uri.encodeQueryComponent(streamUrl)}'
              '&t=${Uri.encodeQueryComponent(token)}'
              '&blockMb=${config?.multiConnBlockMb ?? 256}';
          LogService().log(
            'Player',
            '多线程加速：走本地代理（${config?.multiConnBlockMb ?? 256}MB 块）',
          );
        } else if (mcDegraded) {
          LogService().log(
            'Player',
            '多线程加速已降级（403 风控），本次走直连',
          );
        }
      }

      // 826：切集/换源前释放上一份多线程流（关闭其 3 条长连接，防泄漏）。
      if (_currentPlayUrl.isNotEmpty && _currentPlayUrl != streamUrl) {
        LocalMediaProxy.instance.releaseMultiConnection(_currentPlayUrl);
      }
      _currentPlayUrl = streamUrl;
      _currentToken = token;
      // 700：原生面板图片鉴权 token（选集封面请求头注入；随状态帧下发）
      // + 本机代理 token（图片鉴权转发/房间观众兜底）。
      MpvSessionPlatform.imageAuthToken = token;
      LocalMediaProxy.instance.setRoomToken(token);
      // 698 N72：当前播放资源 id 写入（详情页同资源按钮禁用消费）。
      ref.read(currentPlayingItemIdProvider.notifier).state = targetItemId;

      // 重置进度（与首次播放状态一致）；续播目标先占位，避免 UI 跳 0。
      _position = Duration(milliseconds: startMs > 0 ? startMs : 0);
      _positionNotifier.value = _position;
      _duration = Duration.zero;
      _durationNotifier.value = _duration;
      _endHandled = false;
      // 切集零重建（v1.1.82 根修）：不拆 FvpSurfaceView、不置空尺寸、
      // 不动 epoch——旧 view/surface/EGL 上下文在遮罩下全程复用。
      // 此前 epoch+1 拆建会让 mdk renderer 在重建上下文上渲 1 帧后
      // 永久丢帧（himi_logs_5：切集后画面定格首帧、音频进度正常）。
      // 分辨率变化由 _syncVideoNativeSize 探测后走 _remountSurfaceView
      // 两阶段重建；textureSize/重试计数照常复位。
      _videoSizeRetry = 0;
      _videoSizeRetryPending = false;
      _renderStorm.reset();

      // 设置媒体并准备播放（native 调用前必须 mounted）
      if (!mounted) return false;
      if (streamHeaders.isNotEmpty) {
        _player.setHttpHeaders(streamHeaders);
      }
      // 698 N62：STRM 直链补 UA/referer（网盘 CDN 拒非浏览器 UA 的 403
      // 根治）——直链与代理链都带（代理忽略无害）。
      if (strmEnabled && streamUrl != proxyUrl) {
        _player.setHttpHeaders({
          ...streamHeaders,
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/120.0 Safari/537.36',
          'Referer': Uri.parse(streamUrl).origin,
        });
      }
      // 698 N62：字幕互斥提示（开关开但本次内嵌字幕请求禁用了直链）。
      if ((config?.strmDirectPlay ?? false) &&
          subtitleStreamIndex != null &&
          mounted) {
        showAppToast(context, '内嵌字幕播放走服务器代理（直链不支持内嵌字幕）');
      }

      // HDR image=0 实验（1.1.190 官方 setDecoders 方式）：Emby 元数据
      // 判定 HDR/DV 时，起播前注入 image=0 到解码器列表，禁用
      // AImageReader/AHardwareBuffer 路径，回退旧 Surface/BufferQueue
      // 输出。A/B 验证「AImageReader P010 慢路径」假设。SDR 内容显式
      // 恢复 image=1 防残留。运行期判定由 _refreshHdrContent 兜底注入。
      // 属性内嵌在解码器名中（AMediaCodec:image=0），不受 mdk 内部
      // video.decoder=scale=WxH 覆写影响。
      //
      // low_latency=1 实验（1.1.192）：AMediaCodec 解码器属性，改变
      // 硬解器内部 buffer 管理路径，A/B 验证 10-bit P010 簇状丢帧。
      if (Platform.isAndroid) {
        final s = ref.read(settingsProvider);
        final expNoImage = s.videoDecoderNoImage;
        final expLowLatency = s.videoDecoderLowLatency;
        if (expNoImage || expLowLatency) {
          final embyHdr = _embyVideoStream?.isHDR == true ||
              _embyVideoStream?.isDolbyVision == true;
          var decoders = DecodeModeService.resolveDecoders(s.decodeMode);
          if (expNoImage) {
            final target = embyHdr ? '0' : '1';
            decoders = PlayerScreen.mergeDecoderListImage(decoders, target);
            LogService().log(
                'Player',
                'HDR image=0 实验: ${embyHdr ? "HDR/DV" : "SDR"} → '
                    'videoDecoders $decoders');
          }
          if (expLowLatency) {
            decoders = PlayerScreen.mergeDecoderLowLatency(decoders);
            LogService()
                .log('Player', 'low_latency=1 实验: videoDecoders $decoders');
          }
          _player.videoDecoders = decoders;
        }
      }

      // 换源前渐出：同 player 硬切 media 时新旧音频波形不连续会爆音
      // （Windows XAudio2 已复现），渐出→换源→起播渐入消除爆音。
      await _fadeOutForSwitch();
      if (!mounted || _disposed) return false;

      // 输出色彩空间：防 player 状态重置丢失 initState 的设置。
      // DV 内容按平台策略（Android HDR10/SDR、Windows 恒 HDR、iOS 不设置）；
      // 其余仅 Android + hdrGlWorkaround 且显示无 HDR 能力时强制 bt709。
      if (!mounted || _disposed) return false;
      _applyOutputColorSpace();
      _isSwitchingMedia = true;
      _applyMpvContentHints();

      // 656：Windows 独立 Qt 播放器窗口（带完整控件）。
      //
      // 【为什么放在这里】单人播放走 _loadStream，房间观众走 _playFromUrl。
      // 656 首版只接了 _playFromUrl，导致单人点「开始播放」时 Qt 从不启动
      // （真机现象：任务管理器里只有 HIMI / HIMI Player，没有
      // himi_qt_player.exe，窗口仍是 646 的原生窗口）。
      //
      // 启动失败则继续走下面的 646 路径，不影响正常播放。
      if (defaultTargetPlatform == TargetPlatform.windows &&
          MpvSessionPlatform.qtPlayerEnabled) {
        final mpv = _player is MpvPlayerAdapter ? _player as MpvPlayerAdapter : null;
        final tookOver = await _startQtPlayer(
          url: localPlayUrl,
          hdr: mpv?.isHdrContent ?? false,
          hlg: mpv?.isHlgContent ?? false,
          dv: mpv?.isDvContent ?? false,
          headers: {
            ...streamHeaders,
            // 699：UA 白名单网关拦截（每服务器自定义 UA）。
            'User-Agent': resolveEmbyUserAgent(
                ref.read(embyConfigForProvider(serverId))?.userAgent),
          },
          startMs: startMs,
          // 664：会话阶段的切集/切版本解析（纯数据闭包：捕获服务实例
          // 与字段读取，pop 后 State 销毁也能安全执行）。
          resolveEpisode: (i) async {
            if (i < 0 || i >= _episodes.length) return null;
            final item = _episodes[i];
            final t = await embyService.resolvePlayTarget(item.id);
            return QtMediaTarget(
              // 700：云盘续签 302 优先（过期自动换链）。
              url: t.renewUrl ?? t.url,
              headers: t.headers,
              title: item.name,
            );
          },
          resolveVersion: (i) async {
            if (i < 0 || i >= _currentMediaSources.length) return null;
            final src = _currentMediaSources[i];
            final t = await embyService.resolvePlayTarget(
              targetItemId,
              mediaSourceId: src.id,
            );
            return QtMediaTarget(
              // 700：云盘续签 302 优先（过期自动换链）。
              url: t.renewUrl ?? t.url,
              headers: t.headers,
              title: _currentEpisodeTitle,
            );
          },
        );
        if (tookOver) {
          _isSwitchingMedia = false;
          LogService().log('Player', 'Qt 播放器接管，跳过内置播放器起播');
          // 689：**Qt 接管分支必须补上会话上报**。
          //
          // 【真机根因】此处 `return true` 直接跳过了下面所有逻辑，包括
          // `_reportStart()`——于是 Windows 单人播放**从未向 Emby 上报
          // 会话开始/进度**（真机反馈「Win 版播放没向 Emby 上传进度」）。
          //
          // 上报链路内部读 `_reportEngine`（已改为 Qt 真实引擎），
          // 所以这里只要启动即可，位置/暂停态都取 Qt 的值。
          unawaited(_reportStart());
          // 690：**必须解除片段提示抑制**。
          //
          // `_beginSkipPromptSuppression()` 在 `_loadStream` 开头调用，而
          // 解除只在下面内置播放器的起播分支——Qt 接管提前 return 会让
          // 抑制**永久生效** → 跳过片头/片尾胶囊从不显示（真机反馈）。
          //
          // 同时 `_skipController.reset()` 已在抑制时清空基线，这里用
          // `beginEpisode` 重新起算：**所有片尾段标记为已处理**，避免
          // 切集后立刻冒出「跳过片尾」（真机反馈，对齐安卓/鸿蒙行为）。
          _skipPromptSuppressed = false;
          _skipController.beginEpisode(
            positionMs: startMs,
            segments: _skipSegments,
          );
          return true;
        }
      }

      // 699：UA 白名单网关拦截（每服务器自定义 UA，load 前生效）。
      _applyPlaybackUserAgent(resolveEmbyUserAgent(
          ref.read(embyConfigForProvider(serverId))?.userAgent));
      _player.media = localPlayUrl;
      await _player.prepare(startMs: startMs);
      // prepare 期间可能已 dispose：必须先复查再触碰 player。
      if (!mounted || _disposed) return false;
      // 播放器不报 duration 时，用 Emby RunTimeTicks 兜底显示总进度。
      _syncDurationFromPlayer();
      // 媒体重载不携带倍速：恢复用户所选档（fvp 侧为 Dart 状态）
      _player.playbackRate = _speed;

      // 确保纹理存在（首次创建，后续复用，避免切集黑屏）
      await _ensureTexture();
      if (!mounted) return false;

      // 同步设置视频原生尺寸（从 mediaInfo 读取）
      await _syncVideoNativeSize();
      if (!mounted) return false;

      // SurfaceView：等 surfaceCreated 完成 nativeSetSurface 绑定后再
      // 起播（tunnel 档 setDecoders(surface) 在此重开新集解码器）；
      // 非 SurfaceView 档立即通过，超时兜底不阻塞起播
      await _waitSurfaceCreated();
      if (!mounted) return false;

      // 继续观看：prepare 已尝试定位；这里等待媒体就绪并校验/兜底。
      await _ensureInitialPosition(startMs);
      if (!mounted) return false;

      // 启动播放（无条件，首播和切集都需要）
      if (mounted) {
        _player.state = AdapterPlaybackState.playing;
        _skipPromptSuppressed = false;
        // 690：与 Qt 接管分支一致——切集后所有片尾段标记为已处理，
        // 避免落点靠近片尾时立刻冒出「跳过片尾」。
        _skipController.beginEpisode(
          positionMs: startMs,
          segments: _skipSegments,
        );
        _syncPlayState();
        // 起播成功重新起算自动隐藏：慢流首开可能远超 5s，进入页时的
        // 计时器已到点（当时 state!=playing 被跳过），不重开则控件常驻。
        _resetHideTimer();
        setState(() {});
      }
      // 起播渐入恢复用户音量（未渐出/已在目标音量时内部直接跳过）
      await _fadeInForSwitch();
      // 818：打开失败兜底——某些服务器（如强制校验 MediaSourceId 的公益服）
      // 会让 mpv 报 `HTTP error 400 / Failed to open`，Dart 侧 prepare 仍会
      // 返回成功，表现为「一直转圈后退出播放器」。这里用「一段时间内既没
      // 时长也没画面尺寸」作为打开失败判据，明确提示并退出，避免无限转圈。
      _scheduleStreamOpenWatchdog(localPlayUrl);
      // Emby 播放会话开始上报（单人/房主）
      unawaited(_reportStart());
      Future.delayed(const Duration(seconds: 2), () async {
        if (!mounted) return;
        await _detectDolbyVision();
      });

      // 延迟清除切换锁，确保旧媒体的 MediaStatus.end 事件被完全过滤
      Future.delayed(const Duration(milliseconds: 500), () {
        if (!mounted) return;
        _isSwitchingMedia = false;
      });

      // 加载成功：复位同线路重载预算（v1.1.245）
      _streamReload.reset();
      _strmProxyRetried = false;

      // 700：换链自愈成功 → 广播新链（房间观众此前拿到的旧链已失效；
      // 房主重签后 syncPlay 带新 URL，观众 shouldStartAudiencePlay 换播）。
      if (forcePlayTargetRefresh && widget.roomCode != null && _isHost) {
        unawaited(_renewAndBroadcastPlayLink());
      }

      return _videoOutputReady();
    } catch (e) {
      LogService().log('Player', '加载流失败: $e');
      // 698 N62：STRM 直链失败自动回退代理（403/超时无感降级重试一次
      // ——递归重载：_strmProxyRetried 标记让取流强制走代理）。
      if (_strmDirectActive && !_strmProxyRetried) {
        _strmProxyRetried = true;
        LogService().log('Player', 'STRM 直链失败 → 回退代理重试');
        _isSwitchingMedia = false;
        _abandonQtTakeover();
        return _loadStream(
          itemId: itemId,
          subtitleStreamIndex: subtitleStreamIndex,
          mediaSourceId: mediaSourceId,
          serverId: serverId,
          startMs: startMs,
        );
      }
      // 669 B4：Qt 接管落空（未走到交接）——恢复 Flutter 播放页 UI。
      _abandonQtTakeover();
      _isSwitchingMedia = false;
      // 换源途中失败：把渐出到 0 的音量恢复，避免整场静音
      _fader.cancel();
      final restore = _volGuard.fadeInTarget(_volume / 100);
      _volGuard.endSwitch();
      if (mounted) {
        _player.volume = restore;
        if ((_volume / 100 - restore).abs() >= 0.001) {
          _volume = restore * 100;
          _volumeNotifier.value = _volume;
        }
        // 视频流同线路自动重载（v1.1.245）：取流失败按退避重载当前流
        final willSchedule = _streamReload.canSchedule;
        _maybeStreamReload('取流失败');
        if (!willSchedule && _streamReload.exhausted) {
          // 已耗尽且本次未能调度：明确提示中断
          showAppToast(context, '网络异常，播放已中断');
        } else if (willSchedule) {
          // 首次进入重载流程：提示一次（后续退避重试静默）
          showAppToast(context, '播放失败，正在重试...');
        }
      }
      return false;
    }
  }

  /// 观众播放：从 syncPlay 消息中的 playUrl 直接播放
  void _playFromUrl({
    required String playUrl,
    required String token,
    double position = 0.0,
    int? epIndex,
  }) async {
    if (!mounted) return;

    // 700：URL 形态防御——非 http(s) 的 playUrl 一律拒进 native（空串/脏
    // 数据直接喂 mpv 有崩溃风险，真机「观众播放闪退」防御面之一）。
    if (!playUrl.startsWith('http://') && !playUrl.startsWith('https://')) {
      LogService().log('Sync', '忽略非法 playUrl（非 http(s)）: "$playUrl"');
      return;
    }

    // 同 URL 单飞：丢弃并发重复调用（roomInfo+syncPlay+requestRoomInfo 响应
    // 可能对同一 URL 先后/并发触发），避免并发 media=/prepare/纹理/引擎重建。
    if (playUrl == _inFlightPlayUrl) {
      LogService().log('Sync', '忽略重复 _playFromUrl（同 URL 在飞）');
      return;
    }

    final requestId = ++_playRequestId;
    _inFlightPlayUrl = playUrl;
    // 会话级 EGL 守卫基准（v1.2.14）：本次流加载前的检测器状态快照。
    _eglFaultAtSessionStart = eglFaultDetector.fault;
    // 同步写入当前播放地址（原先在 media= 之后写，多个 await 前守卫失效）：
    // 使 roomInfo 的 `playUrl != _currentPlayUrl` 去重立即生效。
    _currentPlayUrl = playUrl;
    _currentToken = token;
    // 700：原生面板图片鉴权 token（随状态帧下发）+ 本机代理 token 入池
    // （观众链路：roomInfo 的 token 即鉴权来源，先于任何面板推送就绪）。
    MpvSessionPlatform.imageAuthToken = token;
    LocalMediaProxy.instance.setRoomToken(token);
    _isSyncing = true;
    // 弹幕与媒体并行（对齐 Flutter perf「提前并行拉取弹幕」2e82103）：集索引
    // 就绪即拉取，不等 _isPlayerReady——旧实现等媒体加载完成才拉，慢流下
    // 弹幕要迟好几秒才出现（真机回归：弹幕太久才出现）。
    if (epIndex != null) {
      _currentEpisodeIndex = epIndex;
      if (_danmakuOn) unawaited(_loadDanmaku());
    }
    try {
      _addBroadcastMessage('同步主持人播放');

      // fvp 原生处理重定向，直接使用 playUrl
      LogService().log('Sync', '直接使用 playUrl: ${playUrl.length}字符');

      // 检查是否已被更新的请求抢占
      if (requestId != _playRequestId || !mounted) return;

      // 699：UA 白名单网关拦截（房间观众取流同链路）。
      _applyPlaybackUserAgent(
          resolveEmbyUserAgent(ref.read(embyConfigProvider)?.userAgent));
      // 切换视频前重置进度（与首次播放状态一致）
      _position = Duration.zero;
      _positionNotifier.value = Duration.zero;
      _duration = Duration.zero;
      _durationNotifier.value = _duration;
      _endHandled = false;
      // 切集零重建（v1.1.82 根修，同 _loadStream）：view/surface/
      // EGL 上下文全程复用，尺寸变化才走 _remountSurfaceView。
      _videoSizeRetry = 0;
      _videoSizeRetryPending = false;
      _renderStorm.reset();
      _diag.reset();
      _decoderReport = DecoderReport.empty;
      _codecProbeKey = '';
      _bufProgress = -1;

      // 设置媒体并准备播放
      if (token.isNotEmpty) {
        _player.setHttpHeaders(mediaAuthHeaders(playUrl, token));
      }

      // 656：Windows 独立 Qt 播放器窗口（带完整控件）。
      //
      // 开启后由 Qt 进程接管播放与控件，Flutter 播放页退场（与原生 UI
      // 同语义）。启动失败则继续走下面的 646 路径，不影响正常播放。
      if (defaultTargetPlatform == TargetPlatform.windows) {
        final mpv = _player is MpvPlayerAdapter ? _player as MpvPlayerAdapter : null;
        final tookOver = await _startQtPlayer(
          url: playUrl,
          hdr: mpv?.isHdrContent ?? false,
          hlg: mpv?.isHlgContent ?? false,
          dv: mpv?.isDvContent ?? false,
          headers: mediaAuthHeaders(playUrl, token),
          startMs: (position * 1000).round(),
        );
        if (tookOver) {
          _isSyncing = false;
          _inFlightPlayUrl = null;
          if (mounted) setState(() {});
          return;
        }
      }

      // prepare 前探测 DV 解码能力
      await _probeDvCapability();
      await _loadBuildIdentity();
      if (!mounted || _disposed) return;

      // 换源前渐出（同 player 硬切 media 的爆音修复），渐出后复查抢占：
      // 被新请求抢占时恢复音量并交给赢家流程接管。
      await _fadeOutForSwitch();
      if (requestId != _playRequestId || !mounted || _disposed) {
        final restore = _volGuard.fadeInTarget(_volume / 100);
        _volGuard.endSwitch();
        if (mounted) {
          _fader.cancel();
          _player.volume = restore;
        }
        return;
      }

      // 抢占复查（关闭 2850→2891 之间的守卫空洞）：被更新请求抢占则不再触碰
      // media/prepare/纹理，避免落败调用在赢家流程上叠加渲染操作。
      if (requestId != _playRequestId || !mounted || _disposed) return;

      if (requestId != _playRequestId || !mounted || _disposed) return;
      _isSwitchingMedia = true;
      _applyOutputColorSpace();
      _applyMpvContentHints();
      // _currentPlayUrl/_currentToken 已在入口同步写入。
      _player.media = playUrl;
      await _player.prepare();
      if (requestId != _playRequestId || !mounted || _disposed) return;
      _player.playbackRate = _speed;

      // 确保纹理存在（首次创建，后续复用，避免切集黑屏）
      await _ensureTexture();
      if (!mounted) return;
      // 同步设置视频原生尺寸（从 mediaInfo 读取）
      await _syncVideoNativeSize();
      if (!mounted) return;

      // SurfaceView：等 surfaceCreated 绑定完成后再起播（超时兜底）
      await _waitSurfaceCreated();
      if (!mounted) return;

      // 单人模式自动横屏
      if (widget.roomCode == null && mounted) {
        _switchToLandscape(_OrientationMode.landscapeLeft);
      }

      // 缓冲完成，再次检查是否已被抢占
      if (requestId != _playRequestId || !mounted) return;

      setState(() {
        if (epIndex != null) _currentEpisodeIndex = epIndex;
        _isPlayerReady = true;
      });
      // 集就绪后拉取弹幕（覆盖房间/同步起播路径）
      if (_danmakuOn && _currentEpisodeIndex >= 0) _loadDanmaku();

      // 仅在视频输出就绪时启动播放，避免有声无画
      if (_videoOutputReady()) {
        if (position > 0) {
          await _seekGuarded((position * 1000).toInt());
        }

        _player.state = AdapterPlaybackState.playing;
        _syncPlayState();
        // 起播成功重新起算自动隐藏（慢流首开超 5s 时首计时已空转跳过）
        _resetHideTimer();
        // 起播渐入恢复用户音量（无渐出时内部直接跳过）
        await _fadeInForSwitch();
      } else if (mounted) {
        // 输出未就绪不启动播放：把可能的渐出音量恢复，避免误判为静音故障
        _fader.cancel();
        final restore = _volGuard.fadeInTarget(_volume / 100);
        _volGuard.endSwitch();
        _player.volume = restore;
        if ((_volume / 100 - restore).abs() >= 0.001) {
          _volume = restore * 100;
          _volumeNotifier.value = _volume;
        }
      }
      _rebuildGroups();
      _logSyncEvent('播放器打开成功');
      Future.delayed(const Duration(seconds: 2), () {
        if (!mounted) return;
        _queryHwdecStatus();
      });
      LogService().log('Sync', '播放器打开成功');

      // 延迟清除切换锁，确保旧媒体的 MediaStatus.end 事件被完全过滤
      Future.delayed(const Duration(milliseconds: 500), () {
        if (!mounted) return;
        _isSwitchingMedia = false;
      });
    } catch (e) {
      _isSwitchingMedia = false;
      // 渐出后异常退出：恢复音量，避免整场静音
      _fader.cancel();
      final restore = _volGuard.fadeInTarget(_volume / 100);
      _volGuard.endSwitch();
      if (mounted) {
        _player.volume = restore;
        if ((_volume / 100 - restore).abs() >= 0.001) {
          _volume = restore * 100;
          _volumeNotifier.value = _volume;
        }
      }
      _logSyncEvent('播放器打开失败: $e');
      LogService().log('Sync', '播放器打开失败: $e');
      _addBroadcastMessage('同步播放失败: $e');
    } finally {
      if (requestId == _playRequestId) {
        _isSyncing = false;
        _inFlightPlayUrl = null;
      }
    }
  }

  /// 首次确认已经真正起播：时长可读、位置推进或进入 playing。
  ///
  /// 转码/直播流可能永远报不出时长，不能只靠 duration 判断起播；
  /// 置位后刷新一次，让初始转圈和加载期控件强显立即结束。
  void _markPlaybackStarted() {
    if (_hasStartedPlayback) return;
    _hasStartedPlayback = true;
    if (mounted) {
      setState(() {});
    }
  }

  /// 818：流打开失败看门狗（见调用点说明）。
  ///
  /// 判据：起播后 15s 内**既无时长也无画面尺寸**（`_hasStartedPlayback`
  /// 仍 false 且 `_videoNativeSize == null`）→ 判定该 URL 打不开。
  /// 提示后回详情页（与用户手动返回一致），不做无限转圈。
  ///
  /// 【为什么用 Timer 而非 Future.delayed】测试里页面销毁后未取消的延时
  /// 会让 `AutomatedTestWidgetsFlutterBinding` 报「A Timer is still pending」；
  /// Timer 可在 dispose 里 cancel，且能避免销毁后回调。
  Timer? _streamOpenWatchdogTimer;

  void _scheduleStreamOpenWatchdog(String url) {
    _streamOpenWatchdogTimer?.cancel();
    final expectedUrl = url;
    // 826：多线程代理模式下首片要等 256MB 长连接读到 4MB（弱网 10s+），
    // 15s 会误判「打不开」。放宽到 45s；代理自身失败会回 502 提前暴露。
    _streamOpenWatchdogTimer = Timer(const Duration(seconds: 45), () async {
      _streamOpenWatchdogTimer = null;
      if (!mounted || _disposed) return;
      // 已切到别的源/集：本次看门狗作废。
      if (_currentPlayUrl != expectedUrl && _currentPlayUrl.isNotEmpty) return;
      if (_hasStartedPlayback || _videoNativeSize != null) return;
      LogService().log(
        'Player',
        '打开失败兜底：15s 内无画面/时长，判定该源打不开 url=$expectedUrl',
        sync: true,
      );
      showAppToast(context, '该服务器未返回可播放的媒体流（请检查媒体源/线路）',
          duration: const Duration(seconds: 4));
      await _safePopPlayerPage();
    });
  }

  void _syncDurationFromPlayer() {
    final next = Duration(
      milliseconds: PlayerScreen.effectiveDurationMs(
        // 689：读真实引擎（Windows Qt 接管时 `_player.duration` 恒 0，
        // 只能靠 fallback；读 Qt 才能拿到真实时长）。
        playerMs: _reportEngine.duration,
        fallbackMs: _fallbackDurationMs,
      ),
    );
    if (next.inMilliseconds <= 0) return;
    _markPlaybackStarted();
    if (next.inMilliseconds == _duration.inMilliseconds) return;
    _duration = next;
    _durationNotifier.value = _duration;
    _refreshTracks();
    final segmentItem = _segmentMediaItem;
    if (segmentItem != null && _segmentDurationMs <= 0 && !_isSwitchingMedia) {
      unawaited(_loadSkipSegments(segmentItem, resetController: false));
    }
  }

  Future<void> _ensureInitialPosition(int startMs) async {
    if (startMs <= 0 || !mounted) return;
    final player = _player;
    if (player is MediaLoadWaitPlayer) {
      try {
        await (player as MediaLoadWaitPlayer)
            .waitUntilMediaReady(timeout: const Duration(seconds: 10));
      } catch (_) {}
    }
    if (!mounted) return;

    _isSeekingPlayback = true;
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        final current = _player.position;
        if ((current - startMs).abs() <= 1500) break;
        try {
          await _player
              .seek(positionMs: startMs)
              .timeout(const Duration(seconds: 2));
        } catch (error) {
          LogService().log('Player', '初始续播 seek 失败: $error');
        }
        if (!mounted) return;
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          if (!mounted) return;
        }
      }
    } finally {
      _isSeekingPlayback = false;
      _lastSeekCompletedAt = DateTime.now();
    }
    if (!mounted) return;
    final actual = _player.position;
    _position = Duration(
      milliseconds: actual > 0 ? actual : startMs,
    );
    _positionNotifier.value = _position;
    if ((actual - startMs).abs() > 1500) {
      LogService().log(
        'Player',
        '初始续播未落到目标: target=${startMs}ms actual=${actual}ms',
      );
    }
  }

  void _setupPlayerListeners() {
    // 使用 onStateChanged 监听播放状态变化
    _stateSub = _player.onStateChanged.listen((event) {
      if (!mounted) return;
      // 更新音量（换源渐变期间跳过：渐变把 player.volume 压到 0，
      // 回写会让音量条跟着跳 0 且目标音量丢失；换源窗口同理——渐出
      // 完成→渐入开始之间回写 0 会污染渐入目标导致永久静音）
      if (_volGuard.canWriteBack(
          fading: _fader.active, switching: _isSwitchingMedia)) {
        _volume = _player.volume * 100;
        _volumeNotifier.value = _volume;
      }
      if (event.newValue == AdapterPlaybackState.playing) {
        _syncDurationFromPlayer();
      }
      _syncPlayState();
    });

    // 使用 onMediaStatus 监听媒体状态变化
    _statusSub = _player.onMediaStatus.listen((event) {
      if (!mounted) return;

      // duration 可能晚于 loaded/buffering 事件到达；任意状态事件都补读一次。
      _syncDurationFromPlayer();

      // 检查是否播放结束
      if (event.newValue.test(AdapterMediaStatus.end)) {
        // 699：mpv `eof-reached` → 统一走恢复策略（真播完/假 EOF 分流 +
        // 自动重载恢复，见 [EofRecoveryPolicy]）。
        //
        // 【为什么单独分 mpv】旧实现「时长未知/位置远离结尾一律忽略」
        // 把**假 EOF（流中断）也吞了** → 画面永久定格（真机日志
        // 16:37:44 现场，「重新播放才可以」）。mdk 保持原判据——它的
        // keyframe seek 窗口会误报 end 位，且流中断走 invalid/stalled
        // 重载链（_maybeStreamReload），不走 eof。
        if (_currentEngine == PlayerEngine.mpv) {
          _onEngineEofEdge('mpv');
        } else {
          // mdk keyframe seek 窗口会误报 end 位（拖进度条误切集）：
          // seek/拖动中或位置远离结尾的 end 一律忽略。
          final seekAt = _lastSeekCompletedAt;
          final seekInProgress = _isSeekingPlayback ||
              _isDraggingSlider ||
              (seekAt != null &&
                  DateTime.now().difference(seekAt) <
                      PlayerScreen.autoNextSeekCooldown);
          if (PlayerScreen.shouldHandleEngineEnd(
            seekInProgress: seekInProgress,
            // 694：读真实引擎位置（Windows Qt 接管时 `_player.position`
            // 恒 0，会把「远离结尾」判定带偏）。
            positionMs: _reportPosition,
            durationMs: _duration.inMilliseconds,
          )) {
            unawaited(_handleEpisodeFinished(
              completedAtMs: _duration.inMilliseconds > 0
                  ? _duration.inMilliseconds
                  : null,
            ));
          }
        }
      }

      // 播放错误处理
      if (event.newValue.test(AdapterMediaStatus.invalid)) {
        // 700 面包屑：流失败→重载→teardown 是闪退嫌疑链，每步 sync 落盘
        //（native 崩溃不等异步 flush——最后一行即崩溃前最后动作）。
        LogService().log('Player', '播放错误: ${event.newValue}', sync: true);
        _addBroadcastMessage('播放出错');
        // 视频流同线路自动重载（v1.1.245）：invalid 按退避重载当前流
        final willSchedule = _streamReload.canSchedule;
        _maybeStreamReload('播放错误');
        if (!willSchedule && _streamReload.exhausted) {
          // 已耗尽且本次未能调度：明确提示中断
          showAppToast(context, '网络异常，播放已中断');
        } else if (willSchedule) {
          // 首次进入重载流程：提示一次（后续退避重试静默）
          showAppToast(context, '播放出错，正在重试...');
        }
      }

      // 卡顿边沿检测：buffering 进入 / buffered 或 stalled 退出
      final wasBuffering = event.oldValue.test(AdapterMediaStatus.buffering);
      final isBuffering = event.newValue.test(AdapterMediaStatus.buffering);
      if (!wasBuffering && isBuffering) {
        _diag.onStallStart('buffering');
        // 699 卡顿归因：缓冲时顺带比对「片源码率 vs 视频流实测网速」——
        // 网速 < 码率 1.2 倍即明示网络不足（软件补不了带宽；单轨交织 P7
        // 的 86Mbps 是全量双层码流，踢 EL 只省解码不省流量）。
        unawaited(_logStallAttribution());
        _startStallWatchdog();
      }
      final isRecovered = !event.newValue.test(AdapterMediaStatus.buffering) &&
          !event.newValue.test(AdapterMediaStatus.stalled);
      if (wasBuffering && isRecovered) {
        _diag.onStallEnd();
        LogService().log('Diag', '缓冲结束');
        _cancelStallWatchdog();
      }
      if (event.newValue.test(AdapterMediaStatus.stalled)) {
        _diag.onStallStart('underflow');
        _diag.note('underflow(数据供给中断)');
        _startStallWatchdog();
      }
    });

    // 采集 mdk 运行时事件：缓冲进度、解码线程启停、解码错误、首帧
    // 事件 category/detail 的具体取值官方未完整文档化，因此原样记录 detail，
    // 便于拿到真机数据后确认语义。
    _eventSub = _player.onEvent.listen((event) {
      if (!mounted) return;
      switch (event.category) {
        case 'reader.buffering':
          // error 即缓冲进度 0-100，可区分网络慢与解码慢
          _bufProgress = event.error;
        case 'thread.video':
        case 'thread.audio':
        case 'render.video':
          _diag.addEvent(event.category, event.detail, event.error);
          if (event.detail.contains('error')) {
            LogService().log('Diag',
                '${event.category} 错误: ${event.detail} (${event.error})');
          }
        case 'decoder.video':
        case 'decoder.audio':
          // 拆出来单独处理：实际生效的解码框架即来自这两个事件
          _noteDecoderEvent(event);
          _diag.addEvent(event.category, event.detail, event.error);
          if (event.detail.contains('error')) {
            LogService().log('Diag',
                '${event.category} 错误: ${event.detail} (${event.error})');
          }
        case 'erika.systemMediaNavigation':
          // 766：锁屏/控制中心上一集/下一集按钮（detail = previous/next）。
          _onSystemMediaNavigation(event.detail);
      }
    });

    // 定时更新播放位置（fvp 没有直接的 position stream）
    _positionTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      // 694：Anime4K 签名检查（设置/尺寸/HDR 变化才重放，纯字符串比较）。
      // 700（补充 A#1）：apply 系列每 4 拍（2s）跑一次——效果不会 500ms 变化，
      // 各函数内部虽有签名短路，仍省逐拍调用/字符串比较开销（4 倍降频）。
      if (_posTickCount++ % 4 == 0) {
        unawaited(_applyAnime4K());
        unawaited(_applySdrToHdr());
        unawaited(_applyDvFel());
        unawaited(_applyAudioPassthrough());
        // 695：媒体徽章 + 详情条目刷新（内部 5s 节流；仅非房间）。
        unawaited(_refreshMediaInfo());
      }
      // 冻结兜底（v1.1.69 F-h；v1.2.14 修条件漏洞）：直写档（故障直写 /
      // 手动 surfaceViewDirect）下 fvp 未装 render callback，mdk renderer
      // 可能在等外部驱动（himi_logs_4：帧被内部 renderer 持续 not rendered
      // 丢弃、进度由音频时钟推进但画面冻结）。手动 renderVideo() 补充推进；
      // 无效时无副作用（空渲染一次）。旧条件写死 `output == 'surfaceView'`，
      // v1.2.11 新增 surfaceViewDirect 档后 10-bit 内容失去兜底 → 起播
      // 竞态下永久定格；现与视图 tunnel 参数共用 [surfaceViewDirectWrite]。
      if (_surfaceViewDirectWrite &&
          _player.state == AdapterPlaybackState.playing) {
        try {
          _player.renderVideo();
        } catch (_) {}
      }
      if (_isDraggingSlider || _isSeekingPlayback) {
        return; // 拖动/seek 中不更新，避免进度条回弹/跳回开头
      }
      // 689：读真实引擎——Windows Qt 接管时 `_player.position` 恒 0，
      // 会导致 `_evaluateSkipPrompt(0)` 永不满足 → 跳过片头/片尾提示
      // 在 Qt 播放窗里**从不出现**（真机反馈）。
      final pos = _reportEngine.position;
      // 原生负值防御：seek 窗口/异常时 mdk position 可能返回 -1 等，
      // 不写入（跳过本 tick，等 seek 完成后回读同步）。
      if (pos < 0) return;
      // 699：Qt 接管时无引擎事件驱动时长同步（`_setupPlayerListeners`
      // 挂在空闲引擎上永不触发），`_duration` 恒 0 → 自动下一集与假 EOF
      // 分流全部失效（「时长未知」恒真，真机日志 16:37:44 现场）。
      // 按 tick 补同步（`_syncDurationFromPlayer` 取到即停，代价可忽略）。
      if (_duration.inMilliseconds <= 0) _syncDurationFromPlayer();
      if (pos > 0) _markPlaybackStarted();
      if (pos != _positionNotifier.value.inMilliseconds) {
        _position = Duration(milliseconds: pos);
        _positionNotifier.value = _position;
      }
      _evaluateSkipPrompt(pos);
      // 700（补充 B#4）：临近片尾（≤30s）预取下一集取流——续播零等待
      //（飞牛云盘直链需 `play_info` 解析，预取收益最大）。
      if (PlayerScreen.shouldPrefetchNextEpisode(
        positionMs: pos,
        durationMs: _duration.inMilliseconds,
        hasNextEpisode: _hasEpisodeList &&
            _currentEpisodeIndex + 1 < _episodes.length,
      )) {
        unawaited(_prefetchNextEpisodeTarget());
      }
      // 【699 真机：Windows 弹幕「在屏 0」】
      //
      // Qt 模式下 mpv 在 Qt 进程里，Dart 侧**没有** 200ms 的原生 UI 轮询
      // （那条链路 `_pushNativeUiState` 只服务安卓/鸿蒙的同进程原生宿主）。
      // `_syncNativePanelData()` 此前只在事件（起播/切集/改设置/弹幕到达）
      // 时调用 → 弹幕时间窗冻结在**首次推送的位置** → 播放推进后窗口里
      // 没有任何条目落在生命周期内 → 面板「在屏 0」、画面一条不显示。
      //
      // 这里跟随 500ms 位置节拍重推。**只推弹幕窗口**（轻量路径）：
      // 完整的 `_syncNativePanelData()` 会重建整份剧集列表
      // （`List.generate`，长剧集上千对象）+ 全部面板数据，500ms 一次
      // 是纯粹的 GC 压力。Qt 侧 `setDanmakuItems` 还有内容相等短路。
      if (defaultTargetPlatform == TargetPlatform.windows &&
          MpvSessionPlatform.activeQtAdapter != null) {
        _pushQtDanmakuTick();
      }
      // 播完自动下一集兜底：仅服务不上报 end 位的引擎。
      // 766：Erika 0.3.1+ 明确上报 `ended`（自然播完信号）→ 与 mdk/mpv
      // 同款收口，位置猜测兜底不再启用（防拖进度条到结尾误判切集）。
      // mdk 有 MediaStatus.end；mpv 有 eof-reached 链（_onEngineEofEdge）。
      final seekAt = _lastSeekCompletedAt;
      // 698 N62：位置突变过滤（<80% → ≥99% 突跳 = seek/异常，不跳集）。
      final jumpSuspect = PlayerScreen.isPositionJumpSuspect(
          _lastTickPosMs, pos, _duration.inMilliseconds);
      _lastTickPosMs = pos;
      // 699：健康推进即重置 EOF 快败链（覆盖「手动回拖后播了一段又在
      // 同一位置断」——仅靠 eof 位置差会误累计快败）。
      _eofPolicy.noteProgress(pos);
      if (PlayerScreen.shouldAutoNextEpisode(
        positionMs: pos,
        durationMs: _duration.inMilliseconds,
        // 689：读真实引擎（Windows Qt 接管时 `_player` 恒 stopped）。
        playing: _reportEngine.state == AdapterPlaybackState.playing,
        engineEmitsEnd: _currentEngine == PlayerEngine.mdk ||
            _currentEngine == PlayerEngine.mpv ||
            _currentEngine == PlayerEngine.erika,
        seekCooldownActive: jumpSuspect ||
            (seekAt != null &&
                DateTime.now().difference(seekAt) <
                    PlayerScreen.autoNextSeekCooldown),
      )) {
        unawaited(_handleEpisodeFinished(
          completedAtMs:
              _duration.inMilliseconds > 0 ? _duration.inMilliseconds : null,
        ));
      }
      // 698 N62：playing 静默检测（watchdog 盲区——state=playing 但位置
      // 15s 不动 → 同线路重载；「卡住不动也不重试」根治）。
      final enginePlaying =
          _reportEngine.state == AdapterPlaybackState.playing;
      if (enginePlaying) {
        if (_silentWatchPosMs == pos && pos > 0) {
          if (_silentSince == null) _silentSince = DateTime.now();
          if (DateTime.now().difference(_silentSince!) >
              const Duration(seconds: 15)) {
            _silentSince = null;
            LogService().log('Player', 'playing 但位置 15s 静默 → 重载');
            _maybeStreamReload('播放静默');
          }
        } else {
          _silentWatchPosMs = pos;
          _silentSince = null;
        }
      } else {
        _silentSince = null;
      }
    });

    // 定时采集播放诊断数据（700 补充 A#2：按需启动——仅调试面板开启
    // `showSyncDebug` 时跑，平时零开销省电省帧）。
    _diagnosticTimer?.cancel();
    if (ref.read(settingsProvider).showSyncDebug) {
      _diagnosticTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        _queryDiagnostics();
      });
    }

    // 250ms 轻量采样（时间线），捕捉亚秒级缓冲波动。
    // 【不能按需关】本采样同时驱动**播放健壮性**：网络自愈预算复位
    //（`_streamReload.reset`）与卡顿 watchdog 进度感知，非纯调试，
    // 700 A#2 仅门控上方诊断 timer，此采样保持常驻。
    _sampleTimer?.cancel();
    _sampleTimer = Timer.periodic(const Duration(milliseconds: 250), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _samplePlayback();
    });

    _syncDeepDiagnostics();
  }

  /// 深度诊断：开启 mdk log.status 以获取实测 fps / 缓存占用。
  ///
  /// mdk 未暴露任何统计回调，这是唯一途径。但 log.status 的行格式官方未文档化，
  /// 因此这里**原样保留**最近若干行原始文本，同时做防御式 fps 解析。
  /// 拿到真机数据后可据此精确化解析规则。
  ///
  /// 安全阀：单秒内保留行数超限则自动关闭，避免日志风暴影响播放。
  void _syncDeepDiagnostics() {
    // Erika / MPV 档：mdk 深度诊断不可用（依赖 mdk.setGlobalOption/logHandler）
    if (_currentEngine == PlayerEngine.erika ||
        _currentEngine == PlayerEngine.mpv) {
      if (_deepLogActive) {
        _deepLogActive = false;
        _deepLogLines.clear();
        _deepNoteLines.clear();
        _stopDeepDiagnostics();
      }
      return;
    }
    final enabled = ref.read(settingsProvider).deepDiagnostics;
    if (enabled == _deepLogActive) {
      // 普通态常驻「EGL 检测」handler（幂等）：否则 3004 只会被
      // main 全局 handler 消费，本页面永不自愈（见 _resumeLogHandlerInstalled）。
      if (!enabled && !_resumeLogHandlerInstalled) {
        _installResumeLogHandler();
      }
      return;
    }
    if (enabled) {
      _startDeepDiagnostics();
    } else {
      _deepLogActive = false;
      _deepLogLines.clear();
      _deepNoteLines.clear();
      _stopDeepDiagnostics();
    }
  }

  void _startDeepDiagnostics() {
    try {
      _deepLogLines.clear();
      _deepNoteLines.clear();
      // 2 = 启用（不依赖 log level）
      mdk.setGlobalOption('log.status', 2);
      mdk.setLogHandler((level, message) {
        // EGL 故障检测与渲染风暴计数不受深诊开关影响（但丢帧行本身为
        // FINE 级，仍依赖 log.status=2 才产出）
        _feedEglDetector(message);
        _feedRenderStorm(message);
        if (!_deepLogActive) return;
        final line = message.trim();
        if (line.isEmpty) return;

        // 只保留两类行：mdk 状态行（含 fps/cache）与值得关注的关键行
        // （解码器选择、丢帧、错误等）。`buffering progress` 这类每数十毫秒
        // 一条的进度刷屏直接丢弃——它既无诊断价值，又无谓占用缓冲。
        final isStatus = _isStatusLine(line);
        if (!isStatus && !_isNotableLine(line)) return;

        if (isStatus) {
          // 速率安全阀只统计状态行。关键行在 prepare 阶段会突发上千行
          // （解码器初始化），若一并统计会在开启后 0.04 秒内误触发，
          // 导致深度诊断立刻关闭、一条数据都留不下。
          final now = DateTime.now();
          if (now.difference(_deepWindowStart) >=
              const Duration(milliseconds: 1000)) {
            _deepWindowStart = now;
            _deepPerSecond = 0;
          }
          _deepPerSecond++;
          if (_deepPerSecond > _deepLinesPerSecondLimit) {
            _deepLogActive = false;
            _stopDeepDiagnostics();
            _diag.note('状态行过密(>$_deepLinesPerSecondLimit 行/秒)，已自动关闭');
            LogService().log('Diag', '深度诊断日志过密，已自动关闭');
            return;
          }

          _deepLogLines.add(line);
          while (_deepLogLines.length > _deepStatusLineCap) {
            _deepLogLines.removeAt(0);
          }
          final fps = _parseFps(line);
          if (fps != null) _diag.updateFps(fps);

          // 视频缓存秒数：卡顿时是否归零是区分「网络喂不进」与
          // 「解码跟不上」的直接证据，一并进时间线。
          final cache = MdkLogParser.parseCacheSeconds(line);
          if (cache != null) _latestCacheSeconds = cache;
        } else {
          _deepNoteLines.add(line);
          while (_deepNoteLines.length > _deepNoteLineCap) {
            _deepNoteLines.removeAt(0);
          }
          // 关键行里可能带 mdk 实际创建的解码器名（真值），一并采集。
          _noteActualCodec(line);
          // 关键行同时转发到 LogService：面板「日志」区与 adb logcat
          // 都能实时看到（原实现只进内存导出，RenderAPI/Surface 这类
          // 黑屏定案证据无法从 logcat 观察）。
          LogService().log('mdk', line);
        }
      });
      _deepLogActive = true;
      // 深诊 handler 已接管，普通态标记作废（关深诊时会重挂）
      _resumeLogHandlerInstalled = false;
      _deepWindowStart = DateTime.now();
      _deepPerSecond = 0;
      LogService().log('Diag', '深度诊断已开启(log.status=2)');
    } catch (e) {
      LogService().log('Diag', '深度诊断开启失败: $e');
    }
  }

  /// 关闭 log.status 并恢复普通态的「EGL 检测」handler。
  /// 不用 setLogHandler(null)：fvp 启动时已注册自己的 handler，
  /// 置空会永久关闭 mdk 内部日志。
  void _stopDeepDiagnostics() {
    try {
      mdk.setGlobalOption('log.status', 0);
      _installResumeLogHandler();
    } catch (e) {
      LogService().log('Diag', '关闭深度诊断失败: $e');
    }
  }

  /// 挂普通态 handler（EGL 检测 + 渲染风暴计数 + error 转发）。
  /// 幂等；由 [_stopDeepDiagnostics] 与普通态 [_syncDeepDiagnostics] 共用。
  void _installResumeLogHandler() {
    try {
      mdk.setLogHandler((level, message) {
        _feedEglDetector(message);
        _feedRenderStorm(message);
        if (level == mdk.LogLevel.error) {
          LogService().log('mdk', message.trim());
        }
      });
      _resumeLogHandlerInstalled = true;
    } catch (e) {
      LogService().log('Diag', 'EGL 检测 handler 安装失败: $e');
    }
  }

  /// mdk 状态行解析委托给 [MdkLogParser]（纯 Dart，可单测）。
  ///
  /// 关键：媒体信息行也含 `fps: 24`，那是**声明帧率**，不随卡顿变化。
  /// 旧版正则不区分二者，导致面板永远显示 24fps，掩盖了真实的掉帧。
  static bool _isStatusLine(String line) => MdkLogParser.isStatusLine(line);

  static bool _isNotableLine(String line) => MdkLogParser.isNotableLine(line);

  static double? _parseFps(String line) => MdkLogParser.parseFps(line);

  /// 组装完整的诊断导出文本（时间线 + 卡顿 + 事件 + 媒体信息）。
  String _exportFullDiagnostics() {
    _diagTimeline = _diag.exportTimeline();
    _diagStalls = _diag.exportStalls();
    _diagNotes = _diag.exportNotes();
    final raw =
        _deepLogLines.isEmpty ? '(深度诊断未开启或无数据)' : _deepLogLines.join('\n');
    final notable = _deepNoteLines.isEmpty ? '(无)' : _deepNoteLines.join('\n');
    return DiagnosticExport.build(
      buildSummary: _buildSummary,
      diagSummary: _diagSummary,
      // 完整报告此前没有播放状态/帧率/码率段，补同一份快照，
      // 帧率/码率 0 时统一输出 `-`（与面板复制诊断一致）
      quickSnapshot: DiagnosticExport.buildQuick(
        playbackState: _playbackState,
        mediaStatus: _mediaStatusStr,
        position: DiagnosticExport.formatClock(_positionMs),
        duration: DiagnosticExport.formatClock(_durationMs),
        bufferedMs: _bufferedMs,
        mediaBitrate: _mediaBitrate,
        mediaFormat: _mediaFormat,
        videoCodec: _videoCodecName,
        videoResolution: _videoResolution,
        videoFps: _videoFps,
        videoBitrate: _videoBitrate,
        pixelFormat: _pixelFormat,
        doviProfile: _doviProfile,
        hdrType: _hdrType,
        audioCodec: _audioCodecName,
        audioSampleRate: _audioSampleRate,
        audioChannels: _audioChannels,
        audioBitrate: _audioBitrate,
        stereoDownmix: _stereoDownmix,
        audioFilter: _audioFilterText,
        textureId: _player.textureId.value,
        textureSize: _textureSizeText,
        videoFilter: _videoFilterText,
      ),
      decodeMode:
          AppSettings.decodeModeLabels[ref.read(settingsProvider).decodeMode] ??
              '-',
      videoOutput: _effectiveVideoOutput(),
      videoDecoders: _player.videoDecoders.join(','),
      isDolbyVisionContent: _embyVideoStream?.isDolbyVision == true,
      dvCapability: _dvProbe.summary,
      decoderReport: _decoderReport,
      mdkRawDecoder: _mdkRawDecoder,
      bufProgress: _bufProgress,
      timeline: _diagTimeline,
      stalls: _diagStalls,
      events: _diag.exportEvents(),
      notes: _snapshotInfo == null
          ? _diagNotes
          : '$_diagNotes\n截帧: $_snapshotInfo',
      statusLines: raw,
      notableLines: notable,
    );
  }

  void _autoSelectDefaultTracks() {
    // 详情页预选（字幕/音轨选择器）优先：消费后清空，下次切集回退默认
    final pending = ref.read(pendingTrackSelectionProvider);
    if (pending != null) {
      ref.read(pendingTrackSelectionProvider.notifier).state = null;
      final resolved = resolveInitialTracks(
        pending: pending,
        audioStreams: _embyAudioStreams,
        subtitleStreams: _embySubtitleStreams,
      );
      if (resolved != null) {
        if (resolved.applySubtitle) {
          final pos = resolved.subtitlePosition;
          if (pos == null) {
            // 预选「关闭字幕」
            _player.activeSubtitleTracks = [];
            _activeSubtitleIndex = null;
            _activeLocalSubtitlePath = null;
            _subtitleDelayReloadTimer?.cancel();
          } else {
            // 复用面板选择逻辑（含外挂轨 setMedia 分支）
            _selectEmbySubtitle(pos);
          }
        } else {
          // 字幕预选未匹配到轨 → 回退现状默认
          _selectDefaultEmbeddedSubtitle();
        }

        if (resolved.applyAudio && resolved.audioPosition != null) {
          _player.activeAudioTracks = [resolved.audioPosition!];
          _applyAudioFilterPolicy();
        } else if (_embyDefaultAudioIndex != null) {
          final embyIdx = _embyAudioStreams.indexWhere(
            (s) => s.index == _embyDefaultAudioIndex!,
          );
          if (embyIdx >= 0) {
            _player.activeAudioTracks = [embyIdx];
            _applyAudioFilterPolicy();
          }
        }
        // 字幕轨已定型：延迟 ≠0 时立即套用（偏移重载）
        _maybeApplySubtitleDelay(immediate: true);
        return;
      }
      // resolved == null：预选全部未匹配，落回下方默认逻辑
    }

    // fvp: 自动选择第一个字幕轨道
    _selectDefaultEmbeddedSubtitle();

    if (_embyDefaultAudioIndex != null) {
      final embyIdx = _embyAudioStreams.indexWhere(
        (s) => s.index == _embyDefaultAudioIndex!,
      );
      if (embyIdx >= 0) {
        _player.activeAudioTracks = [embyIdx];
      }
    }
    // 音轨编码此时才随 mediaInfo 可得，按策略刷新滤镜
    _applyAudioFilterPolicy();
    _maybeApplySubtitleDelay(immediate: true);
  }

  /// 默认激活第一条字幕轨并同步面板选中态：
  /// `_activeSubtitleIndex` 记 Emby 流 index（面板高亮与延迟重载取源用）。
  /// 若首条为外挂字幕，走 `_selectEmbySubtitle`（需 setMedia 加载外部文件），
  /// 否则用内嵌轨 0。
  void _selectDefaultEmbeddedSubtitle() {
    if (_embySubtitleStreams.isNotEmpty) {
      final first = _embySubtitleStreams.first;
      if (first.isExternal || first.subtitleLocationType == 'ExternalStream') {
        _selectEmbySubtitle(0);
        return;
      }
    }
    _player.activeSubtitleTracks = [0];
    _activeSubtitleIndex =
        _embySubtitleStreams.isNotEmpty ? _embySubtitleStreams[0].index : null;
    _activeLocalSubtitlePath = null;
    _applySubtitleStyle();
  }

  void _refreshTracks() {
    Future.delayed(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      if (!_subtitleAutoSelected) {
        _subtitleAutoSelected = true;
        _autoSelectDefaultTracks();
      }
    });
  }

  void _setupRoomSync() async {
    if (_roomSyncInitializing) return;
    _roomSyncInitializing = true;

    // 平台能力检查：macOS/Linux 无 agora_rtm 原生实现，Windows 走
    // himi_windows_rtm；不支持时明确提示，避免静默卡死
    final rtmService = ref.read(rtmServiceProvider);
    if (!rtmService.isSupported) {
      _roomSyncInitializing = false;
      if (!mounted) return;
      LogService().log('Room', 'RTM 不支持此平台');
      _logSyncEvent('当前平台不支持房间同步信令');
      showAppToast(context, '当前平台暂不支持房间同步');
      return;
    }

    // 仅主持人需要检查声网配置
    if (_isHost) {
      final agoraConfig = ref.read(agoraConfigProvider);
      if (agoraConfig == null || !agoraConfig.isConfigured) {
        _roomSyncInitializing = false;
        if (mounted) {
          showAppToast(context, '声网未配置');
        }
        return;
      }
    }

    _roomData ??= RoomCode.decode(widget.roomCode!);
    if (_roomData == null) {
      _roomSyncInitializing = false;
      if (mounted) {
        showAppToast(context, '房间码无效');
      }
      return;
    }

    _rtmChannel = _roomData!['channel'] as String?;
    _rtmAppId = _roomData!['appId'] as String?;

    if (_rtmChannel == null || _rtmAppId == null) {
      _roomSyncInitializing = false;
      if (mounted) {
        showAppToast(context, '房间数据不完整');
      }
      return;
    }

    // Host: 使用自己的 userId 初始化; Audience: 从 token 中获取 tokenId
    String? loginToken;
    String rtmUserId;

    if (_isHost) {
      rtmUserId = _myUserId!;
      final rtmInitSw = Stopwatch()..start();
      await rtmService.initialize(
        appId: _rtmAppId!,
        userId: rtmUserId,
      );
      LogService().log('Room',
          '[打点] RTM initialize(host) ${rtmInitSw.elapsedMilliseconds}ms');
      final agoraConfig = ref.read(agoraConfigProvider)!;
      loginToken = RtmTokenBuilder.buildToken(
        appId: _rtmAppId!,
        appCertificate: agoraConfig.appCertificate,
        userId: rtmUserId,
        tokenExpireSeconds: 86400,
      );
    } else {
      final tokenData = RoomCode.consumeToken(_roomData!);
      if (tokenData == null) {
        _roomSyncInitializing = false;
        if (mounted) {
          showAppToast(context, '无可用水_token');
        }
        return;
      }
      rtmUserId = tokenData['tokenId'] as String;
      loginToken = tokenData['token'] as String;
      // 640：观众端 `_myUserId` **必须**与 RTM 实际 userId（tokenId）一致。
      //
      // 真机回归「观众端显示 3 人，实际 2 人」：
      // - `_myUserId` 原为自造的 `user_<timestamp>`；
      // - RTM 实际用的是房间码里的 `tokenId`（如 "1"）；
      // - 成员集合先加入自造 id，`whoNow` 又返回真实 tokenId
      //   → 集合里同时有两个「自己」→ 人数多 1。
      _myUserId = rtmUserId;

      final rtmInitSw = Stopwatch()..start();
      await rtmService.initialize(
        appId: _rtmAppId!,
        userId: rtmUserId,
      );
      LogService().log('Room',
          '[打点] RTM initialize(audience) ${rtmInitSw.elapsedMilliseconds}ms');
    }

    final rtmLoginSw = Stopwatch()..start();
    final loginOk = await rtmService.login(_rtmAppId!, token: loginToken);
    LogService().log('Room',
        '[打点] RTM login ${rtmLoginSw.elapsedMilliseconds}ms ok=$loginOk');
    if (!loginOk) {
      _roomSyncInitializing = false;
      if (!mounted) return;
      LogService().log('Room', 'RTM 登录失败');
      _logSyncEvent('RTM 登录失败');
      if (mounted) {
        showAppToast(context, 'RTM 登录失败，请检查声网配置');
      }
      return;
    }
    final rtmSubSw = Stopwatch()..start();
    final subscribeOk = await rtmService.subscribe(_rtmChannel!);
    LogService().log('Room',
        '[打点] RTM subscribe ${rtmSubSw.elapsedMilliseconds}ms ok=$subscribeOk');
    if (!subscribeOk) {
      _roomSyncInitializing = false;
      if (!mounted) return;
      LogService().log('Room', 'RTM 订阅失败');
      _logSyncEvent('RTM 订阅失败');
      if (mounted) {
        showAppToast(context, 'RTM 频道订阅失败，请检查网络');
      }
      return;
    }

    if (!mounted) return;
    setState(() {
      LogService().log('Room', 'RTM 已连接');
    });
    _logSyncEvent('RTM 已连接, 频道: $_rtmChannel');

    // 观众：检测频道内是否有人（房主是否在线）
    if (!_isHost) {
      final onlineCount = await rtmService.getOnlineUserCount(_rtmChannel!);
      // 632：**不能**用 whoNow 返回 0 判定房间已解散。
      //
      // 刚 subscribe 时 presence 尚未同步，whoNow 返回 0 是常态
      // （鸿蒙 NAPI 直连订阅返回极快，更容易踩中）。旧实现在这里直接
      // `_showRoomDestroyedDialog()` → 真机「中途进房立刻弹房间已解散」。
      // 解散判定统一交给 roomInfo 超时（且有主动重请求兜底）。
      _logSyncEvent('频道在线人数: $onlineCount（presence 可能未同步，仅参考）');

      // 632：主动请求 roomInfo，不依赖房主是否收到 join。
      _startRoomInfoRequestRetry();

      // roomInfo 等待超时（632：10s → 20s，覆盖 1+2+4+8=15s 的退避周期）
      _roomInfoTimeout?.cancel();
      _roomInfoTimeout = Timer(const Duration(seconds: 20), () {
        if (mounted && !_hasReceivedRoomInfo) {
          _logSyncEvent('等待 roomInfo 超时（已重试 $_roomInfoRequestAttempts 次），房间可能已解散');
          _showRoomDestroyedDialog();
        }
      });
    }

    // 元数据自检（延迟 1 秒等 channel 稳定）
    Future.delayed(const Duration(seconds: 1), () async {
      if (!mounted || _rtmChannel == null) return;
      final rtmService = ref.read(rtmServiceProvider);
      final result = await rtmService.testMetadata(_rtmChannel!);
      if (mounted) {
        _logSyncEvent('元数据自检: $result');
      }
    });

    // 1. 设置消息监听器（subscribe 之后立即设置，确保不丢消息）
    LogService().log('Room',
        '${_isHost ? "主持人" : "观众"} 设置消息监听器, userId=$_myUserId, channel=$_rtmChannel, episodes=${_episodes.length}');
    _rtmSubscription = rtmService.messageStream.listen((message) async {
      if (!mounted) return;
      final senderId = message['userId'];
      if (senderId == _myUserId) return;

      final type = message['type'];
      LogService().log('Room', '收到消息 type=$type, sender=$senderId');
      if (type == AppConstants.msgTypeHeartbeat) {
        // 639：收到心跳说明发送方在线 → 兜底加入集合
        //（join 消息丢失时靠它恢复人数）。
        _onUserJoined(message['userId'] as String?);
        _handleHeartbeat(message);
      } else if (type == AppConstants.msgTypeRoomInfo) {
        LogService().log('Room',
            '收到 roomInfo, episodeIds=${message['episodeIds']?.length ?? 0}');
        _logSyncEvent('收到 roomInfo (${message['episodeIds']?.length ?? 0}集)');
        _handleRoomInfo(message);
      } else if (type == AppConstants.msgTypeCommand) {
        final action = message['action'] as String?;
        LogService().log('Room', '收到命令 action=$action');
        if (action == 'join') {
          final name = message['userName'] as String? ?? '观众';
          _addBroadcastMessage('$name 加入了房间');
          _logSyncEvent('$name 加入房间');
          // 639：事件驱动加入成员集合（不等 whoNow）。
          _onUserJoined(message['userId'] as String?);
          _countRetryScheduler.restart();
          // 主持人发送房间信息（含媒体数据 + 剧集列表 + playUrl）
          if (_isHost) {
            LogService().log(
                'Room', '主持人发送 roomInfo, episodeCount=${_episodes.length}');
            await _broadcastRoomInfo();
            // 主持人发送当前播放状态（同步播放进度）
            if (_isPlayerReady &&
                _currentEpisodeIndex >= 0 &&
                _currentEpisodeIndex < _episodes.length) {
              // 677：读真实引擎（Qt 接管时 `_player` 从未起播）
              final position = _roomEngine.position / 1000.0;
              LogService().log('Room',
                  '主持人发送 syncPlay: episode=$_currentEpisodeIndex, pos=$position');
              await rtmService.sendCommand(
                action: AppConstants.actionSyncPlay,
                episodeIndex: _currentEpisodeIndex,
                itemId: _episodes[_currentEpisodeIndex].id,
                position: position,
                playUrl: _currentPlayUrl,
                token: _currentToken,
                subtitleStreams:
                    _embySubtitleStreams.map((s) => s.toJson()).toList(),
                audioStreams:
                    _embyAudioStreams.map((s) => s.toJson()).toList(),
                videoStream: _embyVideoStream?.toJson(),
                defaultAudioStreamIndex: _embyDefaultAudioIndex,
                // 632：把房主当前播放/暂停状态一起下发，
                // 避免「房主暂停时中途进房的观众自顾自开始播放」。
                // 677：读真实引擎。
                paused: _roomEngine.state != AdapterPlaybackState.playing,
              );
            }
          }
        } else if (action == 'leave') {
          final name = message['userName'] as String? ?? '观众';
          _addBroadcastMessage('$name 离开了房间');
          // 639：事件驱动移除成员（立即生效，不等 whoNow 时序）。
          _onUserLeft(message['userId'] as String?);
          _countRetryScheduler.restart();
        } else if (action == AppConstants.actionRequestRoomInfo) {
          if (_isHost) {
            _broadcastRoomInfo();
          }
        } else if (action == AppConstants.actionRequestPlayLink) {
          // 700：观众取流失效（链过期/不可达）→ 重签新链并回 syncPlay。
          if (_isHost) {
            LogService().log('Room', '观众请求重签播放链', sync: true);
            unawaited(_renewAndBroadcastPlayLink());
          }
        } else if (action == AppConstants.actionTimePing) {
          // 观众时钟校准探测：房主回显 t1 并附本机发送时刻 t2
          if (_isHost) {
            final t1 = message['t1'];
            if (t1 is int) {
              rtmService.sendTimePong(
                  t1, DateTime.now().millisecondsSinceEpoch);
            }
          }
        } else if (action == AppConstants.actionTimePong) {
          // 观众收到 pong：t1(本机发出)/t2(房主发出)/t4(本机收到)
          if (!_isHost) {
            final t1 = message['t1'];
            final t2 = message['t2'];
            if (t1 is int && t2 is int) {
              final wasCalibrated = _clockOffset.isCalibrated;
              _clockOffset.addSample(
                t1: t1,
                t2: t2,
                t4: DateTime.now().millisecondsSinceEpoch,
              );
              if (mounted) setState(() {});
              if (!wasCalibrated && _clockOffset.isCalibrated) {
                _logSyncEvent('时钟校准完成: 偏移='
                    '${_clockOffset.offsetMs!.toStringAsFixed(0)}ms, '
                    'RTT=${_clockOffset.bestRttMs}ms');
              }
            }
          }
        } else {
          _handleCommand(message);
        }
      }
    });

    // 2. 监听 Presence 事件（在线人数变化）
    _presenceSubscription = rtmService.presenceStream.listen((event) async {
      if (mounted && !_isHost && _hostUserId != null) {
        final type = event['type'];
        final publisher = event['publisher'] as String?;
        if (publisher == _hostUserId) {
          if (type == RtmPresenceEventType.remoteLeaveChannel ||
              type == RtmPresenceEventType.remoteTimeout) {
            // 633：**不立即判解散**。RTM 网络抖动会短暂报 timeout/leave
            //（房主其实还在线），旧实现直接弹框 + 1.5s 后 popUntil →
            // 真机「加入房间几秒后自动退出」。改为延迟复核，见
            // [_scheduleHostOfflineCheck]。
            _scheduleHostOfflineCheck();
            return;
          }
          if (type == RtmPresenceEventType.remoteJoinChannel) {
            // 房主回来了：取消待执行的退出。
            _cancelHostOfflineCheck();
          }
        }
      }
      // 639：presence 事件同样驱动成员集合（跨端更可靠）。
      if (mounted) {
        final type = event['type'];
        final publisher = event['publisher'] as String?;
        if (type == RtmPresenceEventType.remoteJoinChannel) {
          _onUserJoined(publisher);
        } else if (type == RtmPresenceEventType.remoteLeaveChannel ||
            type == RtmPresenceEventType.remoteTimeout) {
          _onUserLeft(publisher);
        }
        _countRetryScheduler.restart();
      }
    });

    // 3. 发送 join 命令（通知已在频道的人）
    // 812：本地播报与人数初值已提前到 initState 首帧呈现（进房即时，
    // 不再依赖 RTM 时序），这里只发 RTM join 广播。
    rtmService.sendJoinLeave(
      action: 'join',
      userName: _audienceName!,
    );

    // 811：subscribe 成功后**立即**校准一次在线人数——消除固定 3 秒尾巴
    // （810 日志实测 55.960 join → 58.962 人数才更新，正好 3 秒，即用户
    // 「进房后等几秒才播报」的唯一实锤空洞）。presence 同步延迟由 1/2/3/5s
    // 兜底序列覆盖，立即查不留空窗：whoNow 为空时保留事件驱动的集合。
    _refreshOnlineCount(rtmService);
    _countRetryScheduler.restart();

    // 主持人开始心跳
    if (_isHost) {
      _startHeartbeat();
    } else {
      // 观众启动时钟校准（消除跨设备系统时钟差导致的进度恒定偏差）
      _startClockSync();
    }
  }

  /// 639：用 `whoNow` 的结果**校准**成员集合（不是唯一数据源）。
  ///
  /// 只在拿到非空列表时覆盖——查询失败/为空时保留事件驱动的结果，
  /// 避免一次抖动把人数清空。
  void _applyOnlineUsers(Iterable<String> ids) {
    final next = <String>{
      for (final id in ids)
        if (id.isNotEmpty) id,
    };
    // 自己始终在集合里（房间里至少有自己）。
    final me = _myUserId;
    if (me != null && me.isNotEmpty) next.add(me);
    if (next.length == _onlineUserIds.length &&
        next.every(_onlineUserIds.contains)) {
      return;
    }
    _onlineUserIds
      ..clear()
      ..addAll(next);
    setState(() => _onlineUserCount = _onlineUserIds.length);
    _syncNativePanelData();
    _armRoomFrameGuard('在线人数更新');
  }

  /// 639：成员加入（join 消息 / 心跳 / presence-join）。
  void _onUserJoined(String? userId) {
    if (userId == null || userId.isEmpty) return;
    if (_onlineUserIds.add(userId)) {
      setState(() => _onlineUserCount = _onlineUserIds.length);
      _syncNativePanelData();
      LogService().log(
          'Room', '成员加入: $userId → ${_onlineUserIds.length} 人');
    }
  }

  /// 639：成员离开（leave 消息 / presence-leave/timeout）。
  ///
  /// 自己不会被移除——否则房主把自己算掉会出现「0 人」。
  void _onUserLeft(String? userId) {
    if (userId == null || userId.isEmpty) return;
    if (userId == _myUserId) return;
    if (_onlineUserIds.remove(userId)) {
      setState(() => _onlineUserCount = _onlineUserIds.length);
      _syncNativePanelData();
      LogService().log(
          'Room', '成员离开: $userId → ${_onlineUserIds.length} 人');
    }
  }

  void _refreshOnlineCount(RtmService rtmService) async {
    if (_rtmChannel == null) return;
    // 639：用 `whoNow` 的**用户列表**校准集合（不再只看 count）。
    //
    // 旧实现只取 count 并交给 `resolveOnlineCount`——它在查询返回 0 时
    // 保留旧值，导致「观众退房人数永不下降」。改为：
    // - 有非空列表 → 覆盖集合（以服务端为准）；
    // - 空/失败 → **保留**事件驱动的集合（不清空）。
    final ids = await rtmService.getOnlineUserIds(_rtmChannel!);
    if (!mounted) return;
    if (ids == null) {
      // 812：whoNow 查询失败（后台已各有一条失败日志）——保留事件驱动
      // 集合，不再刷「在线人数更新」假日志。
      _logSyncEvent('在线人数校准跳过（whoNow 查询失败，保留事件驱动集合）');
      return;
    }
    if (ids.isNotEmpty) {
      _applyOnlineUsers(ids);
    }
    _logSyncEvent('在线人数更新: ${_onlineUserIds.length}（rtm=${ids.length}）');
    LogService().log('Room',
        '在线人数更新: ${_onlineUserIds.length} (rtm=${ids.length}), channel: $_rtmChannel');
    _syncNativePanelData();
  }

  /// 成员变化（join/leave/presence）后的重查序列：
  /// presence 同步延迟由 1s/2s/3s/5s 兜底重查覆盖，新事件重排序列。
  late final CountRetryScheduler _countRetryScheduler = CountRetryScheduler(
    delaysSec: const [1, 2, 3, 5],
    onTick: () {
      if (mounted) {
        _refreshOnlineCount(ref.read(rtmServiceProvider));
      }
    },
  );

  void _handleHeartbeat(Map<String, dynamic> message) {
    if (_isHost) return;

    final position = (message['position'] as num?)?.toDouble() ?? 0.0;
    final playing = message['playing'] as bool? ?? false;
    final rate = (message['rate'] as num?)?.toDouble() ?? 1.0;
    final timestamp = message['ts'] as int? ?? 0;

    // 677：房间纠偏必须作用在**真实播放引擎**上——Qt 接管时 `_player`
    // 是从未起播的空闲引擎，写它等于什么都没做（观众画面纹丝不动）。
    final engine = _roomEngine;

    // 632：播放/暂停状态**必须始终应用**。
    //
    // 旧实现把 `if (_syncPaused) return;` 放在最前面，导致刚收到 pause
    // 命令的 3 秒窗口内，心跳里的 `playing: false` 被整体丢弃；若 pause
    // 命令本身丢失，观众就永远停在播放态。状态同步优先级高于位置校正，
    // 因此提到所有守卫之前。
    if (playing && engine.state != AdapterPlaybackState.playing) {
      engine.state = AdapterPlaybackState.playing;
      _syncPlayState();
    } else if (!playing && engine.state == AdapterPlaybackState.playing) {
      engine.state = AdapterPlaybackState.paused;
      _syncPlayState();
    }

    // 以下位置校正仍受保护：刚收到命令、正在同步、缓冲中、seek 中。
    if (_syncPaused) return;
    if (_isSyncing) return;
    // fvp: 检查是否在缓冲中
    if (engine.mediaStatus.test(AdapterMediaStatus.buffering)) return;
    if (engine.mediaStatus.test(AdapterMediaStatus.seeking)) return;

    // 用时钟校准把房主时间戳换算到本机时钟，再算流逝时间；未校准时
    // 回退旧行为（两机假设同钟，等效 offset=0）。
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final elapsedMs = nowMs + (_clockOffset.offsetMs ?? 0) - timestamp;
    final elapsed = elapsedMs / 1000.0;
    final expectedPos = position + (elapsed * rate);

    final currentPos = engine.position / 1000.0;
    final diff = (expectedPos - currentPos).abs();

    if (diff < AppConstants.syncThresholdMicro) {
      // 差值 < 0.3s，不做操作
    } else if (diff < AppConstants.syncThresholdMedium) {
      _rateRestoreTimer?.cancel();
      engine.playbackRate = 1.02;
      _rateRestoreTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) _roomEngine.playbackRate = rate;
      });
    } else {
      // seek 防抖：距上次 seek 不足 2 秒则跳过
      if (_lastSeekTime != null &&
          DateTime.now().difference(_lastSeekTime!).inMilliseconds < 2000) {
        return;
      }
      _lastSeekTime = DateTime.now();
      try {
        engine.seek(positionMs: (expectedPos * 1000).toInt());
      } catch (_) {}
    }
  }

  void _handleCommand(Map<String, dynamic> message) {
    final action = message['action'] as String?;
    if (action == null) return;

    _syncPaused = true;
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) _syncPaused = false;
    });

    // 677：房间命令必须作用在**真实播放引擎**（Qt 接管时是 Qt 的 mpv）。
    final engine = _roomEngine;

    switch (action) {
      case AppConstants.actionPlay:
        // 637：若房主带了进度，先 seek 对齐再起播——避免观众从暂停点
        // 继续、随后被心跳硬拉回（观感「恢复很慢」）。
        final playPos = (message['position'] as num?)?.toDouble();
        if (playPos != null && playPos > 0) {
          try {
            engine.seek(positionMs: (playPos * 1000).toInt());
          } catch (_) {}
        }
        engine.state = AdapterPlaybackState.playing;
        _syncPlayState();
        break;
      case AppConstants.actionPause:
        engine.state = AdapterPlaybackState.paused;
        _syncPlayState();
        break;
      case AppConstants.actionSeek:
        final pos = (message['position'] as num?)?.toDouble() ?? 0.0;
        try {
          engine.seek(positionMs: (pos * 1000).toInt());
        } catch (_) {}
        break;
      case AppConstants.actionRate:
        final r = (message['rate'] as num?)?.toDouble() ?? 1.0;
        engine.playbackRate = r;
        break;
      case AppConstants.actionSyncPlay:
        final position = (message['position'] as num?)?.toDouble() ?? 0.0;
        final playUrl = message['playUrl'] as String?;
        final token = message['token'] as String?;
        final epIndex = message['episodeIndex'] as int?;
        _logSyncEvent(
            '收到 syncPlay, pos=${position.toStringAsFixed(1)}s, urlLen=${playUrl?.length ?? 0}');
        // 流随 syncPlay 下发（C3）：roomInfo 丢失/晚到时仍能拿到字幕音轨
        _applyStreamsFromRoomInfo(message);
        // 与 roomInfo 路径同款去重（v1.2.7 修 HDR 观众黑屏）：房主 join 时
        // 先 roomInfo(带 URL) 后 syncPlay(同 URL)，两条都会触发起播 → 并发
        // media=/prepare/引擎重建 → 竞态黑屏。_playFromUrl 入口已同步写入
        // _currentPlayUrl，故同 URL 的后续消息在此被拦截。
        if (playUrl != null &&
            PlayerScreen.shouldStartAudiencePlay(
              playUrl: playUrl,
              currentPlayUrl: _currentPlayUrl,
              inFlightPlayUrl: _inFlightPlayUrl,
            )) {
          _playFromUrl(
              playUrl: playUrl,
              token: token ?? '',
              position: position,
              epIndex: epIndex);
          // 632：房主暂停时中途进房 → 起播后立即回到暂停态，
          // 否则观众会自顾自播放（与房主状态不一致）。
          if (message['paused'] == true) {
            _pauseAfterAudienceStart();
          }
        } else if (playUrl != null && playUrl.isNotEmpty) {
          _logSyncEvent('syncPlay 同 URL 已就绪，跳过重复起播');
          // 632：同 URL 不重复起播，但暂停状态仍需对齐。
          if (message['paused'] == true) {
            _pauseAfterAudienceStart();
          }
        }
        break;
      case AppConstants.actionRemoveEpisode:
        final epIndex = message['episodeIndex'] as int?;
        if (epIndex != null) {
          _removeEpisode(epIndex, sendRtm: false);
        }
        break;
      case AppConstants.actionAddResource:
        _handleAddResource(message);
        break;
      case AppConstants.actionRoomDestroyed:
        _showRoomDestroyedDialog();
        break;
    }
  }

  /// 房主向房间广播完整 roomInfo（媒体数据 + 剧集列表 + playUrl + 流）。
  /// 起播/切集/收到请求时调用；流晚于列表就绪时靠它补齐观众侧字幕音轨。
  Future<void> _broadcastRoomInfo() async {
    if (!_isHost || _rtmChannel == null) return;
    try {
      await ref.read(rtmServiceProvider).sendRoomInfo(
            channelName: _rtmChannel!,
            serverId: widget.serverId,
            mediaItemId: RoomInfoCodec.normalizeMediaItemId(widget.itemId),
            mediaSourceId: widget.mediaSourceId,
            mediaItemName: _episodes.isNotEmpty ? _episodes.first.name : null,
            seriesName: _seriesName,
            episodeIds: _episodes.map((e) => e.id).toList(),
            episodeNames: _episodes.map((e) => e.name).toList(),
            episodeSeasons: _episodes.map((e) => e.season).toList(),
            episodeNumbers: _episodes.map((e) => e.number).toList(),
            episodePosters: _episodes.map((e) => e.poster).toList(),
            episodeSeriesNames: _episodes.map((e) => e.seriesName).toList(),
            // 逐集版本：观众按索引对齐应用
            episodeMediaSourceIds:
                _episodes.map((e) => e.mediaSourceId).toList(),
            playUrl: _currentPlayUrl,
            token: _currentToken,
            subtitleStreams:
                _embySubtitleStreams.map((s) => s.toJson()).toList(),
            audioStreams: _embyAudioStreams.map((s) => s.toJson()).toList(),
            videoStream: _embyVideoStream?.toJson(),
            defaultAudioStreamIndex: _embyDefaultAudioIndex,
            // 632：带上房主当前播放/暂停状态，观众起播后据此对齐。
            // 677：必须读真实引擎——Qt 接管时 `_player` 从未起播。
            paused: _roomEngine.state != AdapterPlaybackState.playing,
            // 637：带上当前集索引——roomInfo 也可能单独触发起播，
            // 不带则观众 `_currentEpisodeIndex` 保持 -1 → 标题空白/错位。
            episodeIndex:
                _currentEpisodeIndex >= 0 ? _currentEpisodeIndex : null,
          );
    } catch (e) {
      LogService().log('Room', '_broadcastRoomInfo 失败: $e');
    }
    LogService().log('Room',
        '_broadcastRoomInfo 已发: 集=${_episodes.length}, 字幕=${_embySubtitleStreams.length}, 音轨=${_embyAudioStreams.length}, urlLen=${_currentPlayUrl.length}');
  }

  void _handleRoomInfo(Map<String, dynamic> message) {
    if (_isHost) return;

    // 收到 roomInfo，取消超时与主动重请求
    _hasReceivedRoomInfo = true;
    _roomInfoTimeout?.cancel();
    // 632：roomInfo 已到，停止主动重请求（否则会一直发到 6 次上限）。
    _stopRoomInfoRequestRetry();

    // 记录房主 userId（用于 Presence 检测房主离线）
    //
    // 633：排除「空串」与「自己」——roomInfo 的 `userId` 是发送方 id，
    // 若异常拿到自己的 id，会导致 Presence 把自己的 leave 当成房主离线，
    // 进而误判解散。
    final hostId = message['userId'] as String?;
    if (hostId != null && hostId.isNotEmpty && hostId != _myUserId) {
      _hostUserId = hostId;
    }

    LogService().log('Room', '_handleRoomInfo: keys=${message.keys.toList()}');

    // 1. 剧集/单集列表：仅首次构建。房主起播后可能再次广播 roomInfo，
    //    此时列表已存在，不应重建（否则会打断正在播放的选集状态）。
    if (!_hasEpisodeList) {
      _buildEpisodeListFromRoomInfo(message);
    }

    // 2. 字幕/音轨/视频流：每次都刷新。修核心 bug——观众早于房主起播
    //    进入时，首条 roomInfo 流字段为空；房主随后重广播才带流，必须
    //    在列表已建的情况下仍应用流。
    _applyStreamsFromRoomInfo(message);

    // 3. playUrl：仅当与当前播放地址不同才起播（避免重复 roomInfo 重启）
    final playUrl = message['playUrl'] as String?;
    final token = message['token'] as String?;
    if (playUrl != null &&
        PlayerScreen.shouldStartAudiencePlay(
          playUrl: playUrl,
          currentPlayUrl: _currentPlayUrl,
          inFlightPlayUrl: _inFlightPlayUrl,
        )) {
      // 637：roomInfo 起播必须带集索引，否则 `_currentEpisodeIndex`
      // 保持 -1 → 原生标题栏空白（安卓）/ 错位（鸿蒙）。
      // 优先用显式 `episodeIndex`，缺失时按 `itemId` 反查列表兜底。
      _playFromUrl(
        playUrl: playUrl,
        token: token ?? '',
        epIndex: PlayerScreen.resolveRoomInfoEpisodeIndex(
          explicitIndex: message['episodeIndex'] as int?,
          itemId: message['itemId'] as String?,
          mediaItemId: message['mediaItemId'] as String?,
          episodes: _episodes,
        ),
      );
      // 632：房主暂停时中途进房 → 起播后立即回到暂停态。
      if (message['paused'] == true) {
        _pauseAfterAudienceStart();
      }
    } else if (playUrl != null && playUrl.isNotEmpty) {
      // 632：同 URL 不重复起播，但暂停状态仍需对齐。
      if (message['paused'] == true) {
        _pauseAfterAudienceStart();
      }
    }
  }

  /// 用 roomInfo 构建剧集/单集列表（仅首次调用生效）。
  void _buildEpisodeListFromRoomInfo(Map<String, dynamic> message) {
    final epIds = message['episodeIds'];
    final roomServerId = message['serverId'] as String?;
    LogService().log('Room',
        '_handleRoomInfo: epIds type=${epIds.runtimeType}, len=${epIds is List ? epIds.length : "N/A"}');
    if (epIds is List && epIds.isNotEmpty) {
      // 电视剧：接收完整剧集列表
      final names = List<String>.from(message['episodeNames'] ?? []);
      final seasons = List<int>.from(message['episodeSeasons'] ?? []);
      final numbers = List<int>.from(message['episodeNumbers'] ?? []);
      final posters = List<String>.from(message['episodePosters'] ?? []);
      final seriesNames =
          List<String>.from(message['episodeSeriesNames'] ?? []);
      // 逐集版本（与 episodeIds 索引对齐，缺省 null = 默认版本）
      final sourceIdsRaw = message['episodeMediaSourceIds'];
      final sourceIds = sourceIdsRaw is List
          ? List<dynamic>.from(sourceIdsRaw)
          : const <dynamic>[];
      setState(() {
        _episodes = List.generate(
            epIds.length,
            (i) => EpisodeInfo(
                  id: epIds[i] as String? ?? '',
                  name: i < names.length ? names[i] : '',
                  season: i < seasons.length ? seasons[i] : 0,
                  number: i < numbers.length ? numbers[i] : 0,
                  poster: i < posters.length ? posters[i] : '',
                  seriesName: i < seriesNames.length ? seriesNames[i] : '',
                  mediaSourceId:
                      i < sourceIds.length ? sourceIds[i] as String? : null,
                  serverId: roomServerId,
                ));
        _seriesName = message['seriesName'] ?? '';
        _hasEpisodeList = true;
      });
    } else {
      // 电影：用 mediaItemId 构建单集（过滤占位符 `_`，防空房间凭空建条目）
      final mediaItemId =
          RoomInfoCodec.normalizeMediaItemId(message['mediaItemId'] as String?);
      final mediaItemName = message['mediaItemName'] as String?;
      if (mediaItemId != null) {
        setState(() {
          _episodes = [
            EpisodeInfo(
              id: mediaItemId,
              name: mediaItemName ?? '电影',
              serverId: roomServerId,
            )
          ];
          _seriesName = '';
          _hasEpisodeList = true;
        });
      }
    }
    if (_hasEpisodeList) {
      _rebuildGroups();
      _addBroadcastMessage('已同步房间资源列表');
    }
    // 591：无论是否有剧集列表，资源/房间数据变化后都要推原生——原生 UI
    // 下 Flutter 面板不可见，推送缺失会让原生面板永远空白。
    _syncNativePanelData();
    // 766：剧集列表（可能晚于引擎初始化到达）变化后刷新系统 Now Playing。
    unawaited(_pushNowPlayingInfo());
  }

  /// 应用 roomInfo 中的流信息（每次调用都生效，流变化时重新选轨）。
  void _applyStreamsFromRoomInfo(Map<String, dynamic> message) {
    final subtitleStreamsRaw = message['subtitleStreams'];
    final audioStreamsRaw = message['audioStreams'];
    if (subtitleStreamsRaw is List) {
      _embySubtitleStreams = subtitleStreamsRaw
          .whereType<Map<String, dynamic>>()
          .map((s) => MediaStream.fromJson(s))
          .toList();
    }
    if (audioStreamsRaw is List) {
      _embyAudioStreams = audioStreamsRaw
          .whereType<Map<String, dynamic>>()
          .map((s) => MediaStream.fromJson(s))
          .toList();
    }
    // 接收视频流信息（用于 DV 检测）
    final videoStreamRaw = message['videoStream'];
    if (videoStreamRaw is Map<String, dynamic>) {
      _embyVideoStream = MediaStream.fromJson(videoStreamRaw);
      // 房间观众：元数据到达 → 复核 HDR（自动路由依据）
      _refreshHdrContent();
    }
    _embyDefaultAudioIndex = message['defaultAudioStreamIndex'] as int?;
    LogService().log('Room',
        '字幕=${_embySubtitleStreams.length}条, 音轨=${_embyAudioStreams.length}条, 视频=${_embyVideoStream?.codec ?? "无"}');

    // 流晚到/变更：允许重新自动选轨（修「观众菜单全空」）
    final signature = '${_embySubtitleStreams.length}/'
        '${_embyAudioStreams.length}/${_embyDefaultAudioIndex ?? "x"}';
    if (signature != _remoteStreamSignature) {
      _remoteStreamSignature = signature;
      _subtitleAutoSelected = false;
      _refreshTracks();
    }

    // 观众：流仍为空则退避重试请求 roomInfo（房主可能还没起播）
    _scheduleStreamRetry();
  }

  /// 632：观众进房后**主动**拉 roomInfo，指数退避直到收到。
  ///
  /// 旧实现只有 [_scheduleStreamRetry]，而它挂在 `_applyStreamsFromRoomInfo`
  /// 末尾——即「必须先收到 roomInfo 才会重请求」，首次丢失就永久等待，
  /// 10 秒后误判房间解散、资源列表永远为空。
  ///
  /// 退避节奏 1/2/4/8/16 秒（最多 6 次，共约 31 秒），收到即停。
  void _startRoomInfoRequestRetry() {
    _roomInfoRequestTimer?.cancel();
    _roomInfoRequestAttempts = 0;
    void tick() {
      if (!mounted || _hasReceivedRoomInfo) return;
      if (_roomInfoRequestAttempts >= 6) return;
      final delaySec = 1 << _roomInfoRequestAttempts.clamp(0, 4);
      _roomInfoRequestAttempts++;
      _roomInfoRequestTimer = Timer(Duration(seconds: delaySec), () {
        if (!mounted || _hasReceivedRoomInfo) return;
        _logSyncEvent('主动请求 roomInfo (#$_roomInfoRequestAttempts)');
        ref.read(rtmServiceProvider).sendRequestRoomInfo();
        tick();
      });
    }

    tick();
  }

  void _stopRoomInfoRequestRetry() {
    _roomInfoRequestTimer?.cancel();
    _roomInfoRequestTimer = null;
    _roomInfoRequestAttempts = 0;
  }

  /// 632：房主处于暂停态时，观众起播后立即回到暂停。
  ///
  /// 为什么延迟 300ms：`_playFromUrl` 内部要 await `prepare()` + 纹理就绪，
  /// 期间会把 state 置为 playing；等它落定后再改，否则会被覆盖回去。
  void _pauseAfterAudienceStart() {
    Future.delayed(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      if (_player.state != AdapterPlaybackState.playing) return;
      _player.state = AdapterPlaybackState.paused;
      _syncPlayState();
      _logSyncEvent('房主处于暂停态，观众已同步暂停');
    });
  }

  /// 观众侧字幕/音轨都为空时，按退避（2/4/8/16s，最多 6 次）重请求 roomInfo。
  void _scheduleStreamRetry() {
    if (_isHost) return;
    if (_embySubtitleStreams.isNotEmpty || _embyAudioStreams.isNotEmpty) {
      _stopStreamRetry();
      return;
    }
    if (_streamRequestAttempts >= 6) return;
    final delaySec = 2 << _streamRequestAttempts.clamp(0, 4);
    _streamRequestAttempts++;
    _streamRequestTimer?.cancel();
    _streamRequestTimer = Timer(Duration(seconds: delaySec), () {
      if (!mounted) return;
      _logSyncEvent('观众流为空，重请求 roomInfo (#$_streamRequestAttempts)');
      ref.read(rtmServiceProvider).sendRequestRoomInfo();
      _scheduleStreamRetry();
    });
  }

  void _stopStreamRetry() {
    _streamRequestTimer?.cancel();
    _streamRequestTimer = null;
    _streamRequestAttempts = 0;
  }

  /// 633：房主离线**延迟复核**，避免 RTM 网络抖动误判解散。
  ///
  /// 真机回归：鸿蒙观众进房后几秒被弹回首页（播报已显示进房成功）。
  /// 根因是 632 修好消息层后 `_hostUserId` 首次被真正赋值，Presence 的
  /// leave/timeout 判定随之生效，而网络抖动会短暂误报。
  ///
  /// 复核策略：3 秒后查 `whoNow`，能查到 ≥2 人（房主 + 自己）即视为抖动，
  /// 忽略本次事件；否则确认离线才弹解散框。
  ///
  /// 注意：该逻辑位于**共享 Dart 层**，安卓 / Windows / 鸿蒙三端同时生效
  ///（三者的 `withPresence` 均为 true，判定链路完全同构）。
  void _scheduleHostOfflineCheck({bool isSecondRound = false}) {
    _hostOfflineTimer?.cancel();
    _hostOfflineTimer = Timer(const Duration(seconds: 3), () async {
      _hostOfflineTimer = null;
      if (!mounted || _rtmChannel == null) return;
      final count = await ref
          .read(rtmServiceProvider)
          .getOnlineUserCount(_rtmChannel!);
      if (!mounted) return;
      if (count >= 2) {
        _logSyncEvent('房主离线事件为抖动（在线 $count 人），忽略');
        return;
      }
      // 637：**二次复核**。
      //
      // 真机回归：鸿蒙观众在「房主尚未起播」时进房会被判解散退出，而房主
      // 播放中进房正常。原因是房主未起播时 presence 可能尚未同步，whoNow
      // 只返回观众自己（count=1）→ 单次判定即误判离线。
      // 改为连续两轮（3s + 3s）都 < 2 才确认解散。
      if (!isSecondRound) {
        _logSyncEvent('首轮复核在线 $count 人，3 秒后再确认一次');
        _scheduleHostOfflineCheck(isSecondRound: true);
        return;
      }
      _logSyncEvent('房主确认离线（连续两轮在线 $count 人），房间解散');
      _showRoomDestroyedDialog();
    });
  }

  void _cancelHostOfflineCheck() {
    if (_hostOfflineTimer == null) return;
    _hostOfflineTimer!.cancel();
    _hostOfflineTimer = null;
    _logSyncEvent('房主已重新上线，取消解散判定');
  }

  /// 静默取消（进入解散流程 / dispose 时用，不打印「房主重新上线」）。
  void _clearHostOfflineCheck() {
    _hostOfflineTimer?.cancel();
    _hostOfflineTimer = null;
  }

  void _showRoomDestroyedDialog() {
    _heartbeatTimer?.cancel();
    _stopClockSync();
    // 633：进入解散流程后取消待复核，避免重复触发。
    _clearHostOfflineCheck();
    _player.state = AdapterPlaybackState.stopped;
    _syncPlayState();
    // 680：置「解散中」——保持房间面板态直到退页，避免关闭 Qt 后
    // `_roomPanelMode` 变 false 导致页面瞬间跳回播放页布局（视觉闪跳）。
    if (mounted && !_roomDestroying) {
      setState(() => _roomDestroying = true);
    }
    if (_rtmChannel != null) {
      try {
        final rtmService = ref.read(rtmServiceProvider);
        rtmService.unsubscribe(_rtmChannel!);
      } catch (_) {}
    }
    // 604：先隐藏原生窗口，否则「房间已解散」对话框被它盖住
    //（观众端收到通知时原生 UI 通常还开着）。
    unawaited(_suspendNativeUiForDialog());
    // 680：Windows Qt 播放窗是**独立顶层窗口**，不解散就会一直挂在桌面上
    //（真机回归「房主解散后，观众的 Qt 播放窗不关」）。
    //
    // 【为什么不用 `_roomQtActive` 判断】它要求 `qt.isAlive`——若进程在
    // 解散前刚好断开/退出，该判定为 false，但残留窗口仍在桌面上。
    // `closeQtPlayer()` 本身幂等（无 adapter 直接返回），无条件调用最稳。
    if (widget.roomCode != null) {
      unawaited(MpvSessionPlatform.closeQtPlayer());
    }
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('房间已解散'),
        content: const Text('房主已离开，房间已解散'),
      ),
    );
    Future.delayed(const Duration(milliseconds: 1500), () {
      // 643：走安全退出（先卸视频层 → 等纹理释放 → 再 popUntil 根路由）。
      // 680：观众端被解散 → 回首页（`popUntilFirst: true` 已经做到，
      // 这里补一句注释明确语义）。
      if (mounted) unawaited(_safePopPlayerPage(popUntilFirst: true));
    });
  }

  Future<bool> _confirmLeaveRoom() async {
    if (widget.roomCode == null) return true;
    // 679：**观众也要弹确认框**（旧实现 `if (!_isHost ...) return true`
    // 让观众点关闭直接退房，没有任何提示）。
    final isHost = _isHost;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isHost ? '解散房间' : '离开房间'),
        content: Text(isHost
            ? '离开将解散当前房间，所有观众将被退出。确定离开吗？'
            : '确定离开当前房间吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            // TV 模式：打开即聚焦确认键，遥控器 OK 一步完成确认
            autofocus: ref.read(settingsProvider.select((s) => s.tvMode)),
            child: Text(isHost ? '确定解散' : '确定离开'),
          ),
        ],
      ),
    );
    if (result != true) return false;
    // 679：广播只发**一次**（旧实现连续发了两次 actionRoomDestroyed，
    // 观众会收到两条解散消息）。
    if (_rtmChannel != null) {
      final rtmService = ref.read(rtmServiceProvider);
      if (isHost) {
        await rtmService.sendJoinLeave(
          action: AppConstants.actionRoomDestroyed,
          userName: _audienceName ?? '房主',
        );
      } else {
        await rtmService.sendJoinLeave(
          action: 'leave',
          userName: _audienceName ?? '观众',
        );
      }
      await Future.delayed(const Duration(milliseconds: 300));
    }
    return true;
  }

  void _addBroadcastMessage(String msg) {
    final now = DateTime.now();
    final time =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    // 811：播报板首条呈现（用户看到「XX 加入了房间」的时刻）。
    final firstBroadcast = _broadcastMessages.isEmpty;
    _broadcastMessages.add('[$time] $msg');
    _broadcastVersion.value++;
    if (firstBroadcast && !_roomBroadcastMarked) {
      _roomBroadcastMarked = true;
      _schedulePerceivedMark('播报板首条呈现');
    }
    // 812：数据更新后布防帧守卫（500ms 未出帧主动敲醒）。
    _armRoomFrameGuard('播报更新');
    // 591：必须同步推原生——原生 UI 下 Flutter 播报板不可见，推送缺失时
    // 原生永远显示「播报 (0)」（真机回归「资源面板全空、播报 0」）。
    _syncNativePanelData();
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_broadcastScrollController.hasClients) {
        _broadcastScrollController.animateTo(
          _broadcastScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  int get _totalEpisodeCount => _episodes.length;

  void _startHeartbeat() {
    _heartbeatTimer = Timer.periodic(
      const Duration(milliseconds: AppConstants.rtmHeartbeatIntervalMs),
      (_) {
        if (!mounted) return;
        // 632：暂停也要发心跳。
        //
        // 旧实现 `if (_player.state != AdapterPlaybackState.playing) return;`
        // 让房主一暂停就彻底停发心跳 → 观众再也收不到 `playing: false`
        // → 永远不知道房主已暂停（真机回归「房主暂停，鸿蒙观众没暂停」）。
        // 暂停时 position 不再推进，心跳用真实 playing 字段携带状态即可。
        //
        // 677：必须读**真实引擎**——Qt 接管时 `_player` 是从未起播的
        // 空闲引擎，心跳会恒定发 position=0/playing=false（观众永远
        // 停在开头，这是房间模式最大的断点）。
        final engine = _roomEngine;
        final playing = engine.state == AdapterPlaybackState.playing;
        final rtmService = ref.read(rtmServiceProvider);
        rtmService.sendHeartbeat(
          position: engine.position / 1000.0,
          playing: playing,
          // 暂停时倍速无意义，传 1.0 避免观众按暂停前的倍速外推位置。
          rate: playing ? engine.playbackRate : 1.0,
        );
      },
    );
  }

  /// 观众启动时钟校准：连上即探一次，未校准前每 3s 重试，校准后每 30s 复核。
  void _startClockSync() {
    _stopClockSync();
    _sendClockPing();
    _scheduleClockSync();
  }

  void _sendClockPing() {
    if (!mounted) return;
    ref
        .read(rtmServiceProvider)
        .sendTimePing(DateTime.now().millisecondsSinceEpoch);
  }

  void _scheduleClockSync() {
    final period = _clockOffset.isCalibrated
        ? AppConstants.clockSyncIntervalMs
        : AppConstants.clockSyncRetryMs;
    _clockPingTimer = Timer(Duration(milliseconds: period), () {
      if (!mounted) return;
      _sendClockPing();
      _scheduleClockSync();
    });
  }

  void _stopClockSync() {
    _clockPingTimer?.cancel();
    _clockPingTimer = null;
    _clockOffset.reset();
  }

  void _sendCommand(String action, {double? position, double? rate}) {
    final rtmService = ref.read(rtmServiceProvider);
    rtmService.sendCommand(
      action: action,
      position: position,
      rate: rate,
    );
  }

  void _togglePlayPause() {
    // 698 N12-C：同线路重载进行中忽略播放/暂停（操作打在半初始化的流上
    // 易出错；重载落定后状态自会还原）。
    if (_streamReload.inFlight) {
      LogService().log('Player', '重载进行中，忽略播放/暂停');
      return;
    }
    // 689：统一走 `_reportEngine`（含 Windows + Qt 存活判定）。
    // 旧写法只在房间模式用真实引擎，单人模式操作空闲 `_player` →
    // Windows Qt 接管时「播放/暂停」点了没反应。
    final engine = _reportEngine;
    if (engine.state == AdapterPlaybackState.playing) {
      engine.state = AdapterPlaybackState.paused;
      if (widget.roomCode != null) {
        _sendCommand(AppConstants.actionPause);
      }
    } else {
      engine.state = AdapterPlaybackState.playing;
      // 回前台重载后恢复到暂停态的管线：恢复播放前对当前进度 seek 一次，
      // 强制重新驱动解码（否则可能「有图标无画面/无响应」）。
      if (_pendingResumeSeek) {
        _pendingResumeSeek = false;
        final pos = engine.position;
        if (pos > 0) unawaited(_reengageAfterResume(pos));
      }
      if (widget.roomCode != null) {
        // 637：带上当前进度——观众据此立即 seek 对齐，不必等 5s 心跳
        // 纠正（真机回归「房主暂停后再播放，观众恢复很慢」）。
        _sendCommand(
          AppConstants.actionPlay,
          position: engine.position / 1000.0,
        );
      }
    }
    _syncPlayState();
    unawaited(_reportProgress());
  }

  /// 回前台重载后恢复播放的兜底：对 [pos] 做一次 keyFrame seek，
  /// 让 mdk 重新从当前位置驱动解码出帧。
  Future<void> _reengageAfterResume(int pos) async {
    if (!mounted) return;
    try {
      await _player.seek(positionMs: pos);
    } catch (_) {}
  }

  /// 空格键播放/暂停（仅房主/本地可控制）
  void _handleHotkeyTogglePlayPause() {
    if (_lockController.locked) return;
    if (!_canControlPlayback) return;
    _resetHideTimer();
    _togglePlayPause();
  }

  /// 切换窗口全屏（桌面），读回真实状态刷新图标
  Future<void> _toggleWindowFullscreen() async {
    await _windowFullscreenService.setFullScreen(!_isWindowFullscreen);
    final now = await _windowFullscreenService.isFullScreen();
    if (mounted) setState(() => _isWindowFullscreen = now);
  }

  /// 退出窗口全屏（ESC 热键入口；非全屏时为空操作）
  Future<void> _exitWindowFullscreen() async {
    if (!_isWindowFullscreen) return;
    await _windowFullscreenService.setFullScreen(false);
    if (mounted) setState(() => _isWindowFullscreen = false);
  }

  /// 音量键：±5% 应用内音量，并显示左侧音量柱 1 秒
  void _handleHotkeyVolumeDelta(double deltaPercent) {
    if (_lockController.locked) return;
    _resetHideTimer();
    final newVol = (_volume + deltaPercent).clamp(0.0, 100.0);
    _volume = newVol;
    _player.volume = newVol / 100.0;
    _volumeNotifier.value = newVol;
    _showVolumeBarNotifier.value = true;
    _showBrightnessBarNotifier.value = false;
    _startGestureBarTimer();
  }

  void _syncPlayState() {
    // 689：统一走 `_reportEngine`（Windows Qt 接管时读 Qt 真实状态）。
    final engine = _reportEngine;
    final playing = engine.state == AdapterPlaybackState.playing;
    if (playing) _markPlaybackStarted();
    if (_isPlayingNotifier.value != playing) {
      _isPlayingNotifier.value = playing;
      // 开播边沿重启自动隐藏计时：初进计时若在加载期（非 playing）烧掉，
      // 此后无人续期 → 控件常显；此处保证"播放中 5 秒隐藏"始终成立。
      if (playing) _resetHideTimer();
    }
  }

  // ---- Emby 播放会话上报（续播/自动已观看，仅单人/房主）----

  bool get _shouldReportPlayback => widget.roomCode == null;

  /// 689：**上报链路要读的真实播放引擎**。
  ///
  /// 【为什么不能直接用 `_player`】Windows 单人播放走 Qt 独立窗口，真正的
  /// mpv 在 Qt 进程里，本页的 `_player` 是一台**从未起播的空闲引擎**：
  ///   - `_player.position` 恒 0 → 上报进度永远写 0，Emby 里看不到续播
  ///   - `_player.state` 恒 stopped → `isPaused` 判定错误
  ///
  /// 房间模式早已用 `_roomEngine` 处理了这个问题，但单人模式漏了
  ///（真机反馈「Win 版播放没向 Emby 上传进度」）。
  ///
  /// 语义与 `_roomEngine` 一致：Windows 且 Qt 存活用 Qt，否则回退本页引擎
  ///（Android / 鸿蒙 / iOS 行为完全不变）。
  PlayerAdapter get _reportEngine {
    if (defaultTargetPlatform == TargetPlatform.windows) {
      final qt = MpvSessionPlatform.activeQtAdapter;
      if (qt != null && qt.isAlive) return qt;
    }
    return _player;
  }

  /// 初始终点尚未被引擎确认时，避免把 0 写回服务器清掉续播。
  int get _reportPosition {
    final enginePosition = _reportEngine.position;
    if (enginePosition > 0) return enginePosition;
    return _position.inMilliseconds > 0 ? _position.inMilliseconds : 0;
  }

  Future<void> _reportStart() async {
    final svc = _reportService;
    final id = _reportItemId;
    if (!_shouldReportPlayback || svc == null || id == null) return;
    _reportStarted = true;
    await svc.reportPlaybackStart(
      itemId: id,
      playSessionId: _playSessionId,
      mediaSourceId: _reportMediaSourceId,
      positionMs: _reportPosition,
    );
    _startReportTimer();
  }

  Future<void> _reportProgress() async {
    final svc = _reportService;
    final id = _reportItemId;
    if (!_shouldReportPlayback ||
        !_reportStarted ||
        svc == null ||
        id == null) {
      return;
    }
    final ok = await svc.reportPlaybackProgress(
      itemId: id,
      playSessionId: _playSessionId,
      mediaSourceId: _reportMediaSourceId,
      positionMs: _reportPosition,
      // 689：读真实引擎（Windows Qt 接管时 `_player` 恒 stopped）
      isPaused: _reportEngine.state == AdapterPlaybackState.paused,
    );
    // 进度变化即刷新续播栏（节流 ≤1 次/2s）
    if (ok && mounted) {
      _reportFailCount = 0;
      // 首个成功上报后解除「重播乐观隐藏」，交回服务器真相（自动回填新进度）
      _clearResumeHidden(id);
      _bumpResumeThrottled();
    } else if (!ok) {
      _reportFailCount++;
      if (_reportFailCount >= 2) {
        unawaited(_maybeFailover('进度上报'));
      }
    }
  }

  /// 播放中故障转移（v1.1.242）：API 报错/取流失败/流无效时
  /// 若当前线路不可达则切到延迟最低可达线路并复播。
  /// 单次播放只自动切 1 次（`_failoverAttempted`，换集重置）。
  Future<void> _maybeFailover(String reason) async {
    if (!mounted || _failoverAttempted || _failoverInFlight) return;
    // 仅房主/单人模式处理；观众跟随房主
    if (!_isHost && widget.roomCode != null) return;
    final config = ref.read(embyConfigForProvider(widget.serverId));
    if (config == null || !config.autoFailover || config.routes.isEmpty) {
      return;
    }
    _failoverInFlight = true;
    try {
      final switched =
          await ref.read(serverRouteServiceProvider).failoverIfNeeded(config);
      if (!mounted || switched == null) return;
      _failoverAttempted = true;
      _reportFailCount = 0;
      LogService()
          .log('Player', '$reason失败，已自动切换到线路: ${switched.effectiveUrl}');
      showAppToast(context, '当前线路不可达，已自动切换');
      // 用切换后的 service 复播（显式重跑，不走 _switchToEpisode）
      final startMs = _player.position;
      await _loadStream(
        serverId: widget.serverId,
        startMs: startMs,
      );
    } finally {
      _failoverInFlight = false;
    }
  }

  // ---- 视频流同线路自动重载（v1.1.245）----

  /// 视频流中断（invalid / 取流失败 / 缓冲超时）时按退避序列调度同线路重载。
  ///
  /// 与 [_maybeFailover]（线路切换，API 层）互补：本方法不切线路，
  /// 仅用当前位置 seek 复播当前流；观众同样处理（重载后由心跳纠偏）。
  void _maybeStreamReload(String reason) {
    if (!mounted || !_streamReload.canSchedule) return;
    // 流错误/卡死触发的重载：请求重载时强制重解析取流地址（飞牛云盘直链
    // 过期 403 后需换新链，Emby 无副作用）。正常换集/切档不走此路径。
    _playTargetForceRefresh = true;
    // 700：房间观众——同 URL 重载多半再失败（链过期/不可达），先向房主
    // 请求重签新链（房主回 syncPlay 带新 URL 直接换播）；原地重载保留兜底。
    if (widget.roomCode != null && !_isHost) {
      _requestAudiencePlayLink();
    }
    _streamReload.schedule(() {
      LogService().log('Player', '$reason → 调度同线路重载', sync: true);
      unawaited(_reloadSameLine());
    });
  }

  /// 700：观众请求房主重签播放链（云盘直链预签名过期/不可达自愈）。
  /// 15s 节流防风暴；旧房主收到未知 action 忽略（自动回退原地重载）。
  DateTime? _lastPlayLinkRequestAt;

  void _requestAudiencePlayLink() {
    final now = DateTime.now();
    final last = _lastPlayLinkRequestAt;
    if (last != null &&
        now.difference(last) < const Duration(seconds: 15)) {
      return;
    }
    _lastPlayLinkRequestAt = now;
    LogService().log('Sync', '取流失效 → 请求房主重签播放链', sync: true);
    unawaited(ref
        .read(rtmServiceProvider)
        .sendCommand(
          action: AppConstants.actionRequestPlayLink,
          position: _reportPosition / 1000.0,
        )
        .catchError((_) {}));
  }

  /// 700：重签当前播放链并广播 syncPlay——观众取流失效求链、房主自身云盘
  /// 直链过期自愈换链后都走此路径（forceRefresh 绕过取流缓存拿新链）。
  Future<void> _renewAndBroadcastPlayLink() async {
    if (!mounted) return;
    final idx = _currentEpisodeIndex;
    if (idx < 0 || idx >= _episodes.length) return;
    final item = _episodes[idx];
    try {
      final service =
          ref.read(mediaServerForProvider(item.serverId ?? widget.serverId));
      final t = await service.resolvePlayTarget(item.id, forceRefresh: true);
      if (!mounted) return;
      _currentPlayUrl = t.url;
      await ref.read(rtmServiceProvider).sendCommand(
            action: AppConstants.actionSyncPlay,
            episodeIndex: idx,
            itemId: item.id,
            position: _roomEngine.position / 1000.0,
            playUrl: t.url,
            // 房间分发的 token 用服务器令牌（观众 media/range 取流 + 原生
            // 面板图片鉴权都靠它；云盘直链的 CDN 鉴权在 URL query 里）。
            token: _currentToken,
            paused: _roomEngine.state != AdapterPlaybackState.playing,
          );
      LogService().log('Sync', '已广播新播放链（${t.url.length}字符）');
    } catch (e) {
      LogService().log('Sync', '重签播放链失败: $e');
    }
  }

  /// 同线路重载：捕获当前位置，复用已验证的加载路径 seek 复播。
  ///
  /// 分发对齐 [_recoverVideoAfterResume]：
  /// - 观众：[_playFromUrl]（重载后心跳纠偏回房主进度）
  /// - 有剧集：[_loadEpisodeStream]（带 startMs，不复位退避预算）
  /// - 单集：[_loadStream]（带 startMs，不复位退避预算）
  Future<void> _reloadSameLine({int? resumeMs}) async {
    if (!mounted || !_streamReload.beginFlight()) return;
    LogService().log('Player', '同线路重载 begin', sync: true);
    _cancelStallWatchdog();
    // resumeMs：调用方已捕获的进度（切解码档前），优先用它——切档前先改
    // videoDecoders 可能已重置 position，内部捕获会丢进度。
    // 699：位置/状态读真实引擎（Windows Qt 接管时 `_player` 是空闲引擎，
    // position 恒 0 → 重载会从头播，把续播进度打丢）。重载后引擎实例
    // 可能已重建（Qt 会话重建），故**每次现读** `_reportEngine` 不缓存。
    final posMs = resumeMs ?? _reportPosition;
    final wasPlaying = _reportEngine.state == AdapterPlaybackState.playing;
    LogService().log('Player', '同线路自动重载 pos=${posMs}ms playing=$wasPlaying');
    try {
      if (!_isPlayerReady) return;
      // 房间观众：走同步播放重载（内部自行起播/seek）
      if (widget.roomCode != null && !_isHost) {
        if (_currentPlayUrl.isEmpty) return;
        _playFromUrl(
          playUrl: _currentPlayUrl,
          token: _currentToken,
          position: posMs / 1000.0,
          epIndex: _currentEpisodeIndex >= 0 ? _currentEpisodeIndex : null,
        );
        return;
      }
      // 单人 / 房主：走已验证的加载路径（重载会重新起播）
      if (_hasEpisodeList && _currentEpisodeIndex >= 0) {
        await _loadEpisodeStream(_currentEpisodeIndex,
            startMs: posMs, resetBudget: false);
      } else {
        // 不复位退避预算：重载成功 ≠ 播放恢复健康。健康复位交给
        // _samplePlayback 的稳定兜底（playing 且非卡顿），否则重置预算
        // 会让退避上限失效形成无界重载环。
        await _loadStream(startMs: posMs);
      }
      if (!mounted) return;
      // 暂停态还原：重载默认起播，需恢复暂停（同 resume 路径）
      if (!wasPlaying) {
        _reportEngine.state = AdapterPlaybackState.paused;
        _position = Duration(milliseconds: posMs);
        _positionNotifier.value = _position;
        _syncPlayState();
      }
    } finally {
      _streamReload.endFlight();
    }
    // 重载结束（endFlight 后）：按健康度决定下一步。
    // inFlight 期间 _loadStream 内部 catch 的 _maybeStreamReload 会被
    // canSchedule 吞掉，需在此补处理，否则重试链断裂。
    if (!mounted) return;
    final ms = _reportEngine.mediaStatus;
    final st = _reportEngine.state;
    final broken = ms.test(AdapterMediaStatus.invalid) ||
        ms.test(AdapterMediaStatus.stalled);
    final healthy = st == AdapterPlaybackState.playing &&
        !broken &&
        !ms.test(AdapterMediaStatus.buffering);
    if (!healthy) {
      if (broken) {
        // 明确损坏：立即按退避调度下一次重载。
        _maybeStreamReload('重载后仍异常');
      } else {
        // 仅 buffering 位未落（高码率/弱网常见）：不立即重载（会清缓冲
        // 加剧卡顿成环），改交「进度感知 watchdog」判定——位置持续推进
        // 即视为慢但在播，不重载；真停滞才在 10s 后重载。
        _startStallWatchdog();
      }
    }
  }

  /// 缓冲 watchdog：持续 buffering/stalled 且**播放位置停滞**超过 10s
  /// 才触发同线路重载。
  ///
  /// 网络波动断连常表现为流挂起不报 invalid，仅停在 buffering/stalled；
  /// 状态位可能永不翻转（diag.reapStaleStall 兜底同理），需独立计时兜底。
  /// 但高码率 4K + 弱网下降速播放也会长期置位 buffering 而位置持续推进，
  /// 此时不得重载（清缓冲只会加剧卡顿），故以「位置推进」区分真卡死。
  void _startStallWatchdog() {
    // 已有重载调度/进行中：不重复武装
    if (_streamReload.hasPending || _streamReload.inFlight) return;
    _stallWatchdogTimer?.cancel();
    // 记录武装时位置：采样时据此判断是否仍有推进（真卡死才重载）。
    _stallWatchdogStartPosMs = _player.position;
    _stallWatchdogTimer = Timer(StreamReloadScheduler.stallTimeout, () {
      if (!mounted) return;
      // 触发前再确认一次：位置有推进则说明慢但在播，不重载。
      final startPos = _stallWatchdogStartPosMs;
      if (startPos != null &&
          StreamStallGuard.progressed(startPos, _player.position)) {
        LogService().log('Diag', '缓冲超时但进度已推进 → 不重载');
        _diag.onStallEnd();
        _cancelStallWatchdog();
        return;
      }
      LogService().log('Player', '缓冲超时 → 调度同线路重载');
      _maybeStreamReload('缓冲超时');
    });
  }

  /// 取消缓冲 watchdog（缓冲恢复 / 重载开始 / dispose）。
  void _cancelStallWatchdog() {
    _stallWatchdogTimer?.cancel();
    _stallWatchdogTimer = null;
    _stallWatchdogStartPosMs = null;
  }

  /// 从「重播乐观隐藏」集合移除当前条目（服务器真相已回来）。
  void _clearResumeHidden(String id) {
    final notifier = ref.read(resumeOptimisticHiddenProvider.notifier);
    if (notifier.state.contains(id)) {
      notifier.state = {...notifier.state}..remove(id);
      ref.read(resumeRevisionProvider.notifier).state++;
    }
  }

  /// 节流 bump 续播修订号（≤1 次/2s，避免 3s 上报导致首页每 3s 重取）。
  void _bumpResumeThrottled() {
    final now = DateTime.now();
    if (_lastProgressBump != null &&
        now.difference(_lastProgressBump!).inMilliseconds < 2000) {
      return;
    }
    _lastProgressBump = now;
    ref.read(resumeRevisionProvider.notifier).state++;
  }

  /// 停止上报并（成功时）bump 续播修订号 → 首页「继续观看」即时刷新。
  /// [positionMs] 可指定最终位置：跳过片尾时用总时长，避免把片尾起点
  /// 写回续播。
  Future<void> _reportStopped({int? positionMs}) async {
    _stopReportTimer();
    final svc = _reportService;
    final id = _reportItemId;
    if (!_shouldReportPlayback ||
        !_reportStarted ||
        svc == null ||
        id == null) {
      return;
    }
    final finalPosition = positionMs ?? _reportPosition;
    final ok = await svc.reportPlaybackStopped(
      itemId: id,
      playSessionId: _playSessionId,
      mediaSourceId: _reportMediaSourceId,
      positionMs: finalPosition,
    );
    if (!ok) return;
    _reportStarted = false;
    if (!mounted) return;
    _lastProgressBump = null;
    _clearResumeHidden(id);
    ref.read(resumeRevisionProvider.notifier).state++;
    _reportTraktProgress(id, finalPosition);
  }

  void _reportTraktProgress(String itemId, int positionMs) {
    final serverConfigId = _reportServerConfigId;
    if (serverConfigId == null || positionMs <= 0) return;
    final durationMs = _duration.inMilliseconds;
    if (durationMs > 0 && positionMs >= durationMs * 0.9) return;
    unawaited(ref.read(traktProvider.notifier).reportPlaybackProgress(
          serverConfigId: serverConfigId,
          itemId: itemId,
          positionMs: positionMs,
        ));
  }

  void _startReportTimer() {
    _reportTimer?.cancel();
    _reportTimer = Timer.periodic(
      PlayerScreen.playbackReportInterval,
      (_) => _reportProgress(),
    );
  }

  void _stopReportTimer() {
    _reportTimer?.cancel();
    _reportTimer = null;
  }

  void _startOrientationSensor() {
    // sensors_plus 仅 android/ios/web 有原生实现：桌面端订阅前的
    // invokeMethod 会抛未处理的 MissingPluginException → FATAL 误报
    if (!OrientationSensorGate.shouldSubscribeOrientationSensor(
      isAndroid: Platform.isAndroid,
      isIOS: Platform.isIOS,
    )) {
      LogService().log('Sensor', '当前平台无加速度计实现，跳过摇一摇翻转');
      return;
    }
    double filteredX = 0;
    const alpha = 0.45;
    int flipCount = 0;
    // 灵敏度（iOS 实测「不够灵敏」逐档调高）：
    // - 采样 uiInterval(~67ms) 替代 normalInterval(200ms)，样本更密；
    // - 低通 alpha 0.2 → 0.45，滤波不再把翻转拖慢数秒；
    // - 阈值 8.0 → 6.5（手持倾角不必接近竖直）+ 连续 2 次 + 0.7s 冷却。
    const double flipThreshold = 6.5;
    const int requiredSamples = 2;
    const Duration flipCooldown = Duration(milliseconds: 700);
    DateTime? lastFlipAt;

    _accelSub = accelerometerEventStream(
      samplingPeriod: SensorInterval.uiInterval,
    ).listen((event) {
      filteredX = alpha * event.x + (1 - alpha) * filteredX;

      // 仅在横屏模式下检测180度翻转
      final cooldownOver = lastFlipAt == null ||
          DateTime.now().difference(lastFlipAt!) >= flipCooldown;
      if (_orientationMode == _OrientationMode.landscapeLeft) {
        if (filteredX < -flipThreshold) {
          flipCount++;
          if (flipCount >= requiredSamples) {
            if (cooldownOver) {
              _switchToLandscape(_OrientationMode.landscapeRight);
              lastFlipAt = DateTime.now();
            }
            flipCount = 0;
          }
        } else {
          flipCount = 0;
        }
      } else if (_orientationMode == _OrientationMode.landscapeRight) {
        if (filteredX > flipThreshold) {
          flipCount++;
          if (flipCount >= requiredSamples) {
            if (cooldownOver) {
              _switchToLandscape(_OrientationMode.landscapeLeft);
              lastFlipAt = DateTime.now();
            }
            flipCount = 0;
          }
        } else {
          flipCount = 0;
        }
      }
    }, onError: (Object error) {
      // sensors_plus 无 Windows/macOS/Linux 实现：吞掉 MissingPluginException，
      // 摇一摇翻转在桌面端自然失效
      LogService().log('Sensor', '加速度计事件流错误: $error');
    });
  }

  /// 进入/保持沉浸模式（隐藏状态栏与导航栏）。
  ///
  /// ## 为什么需要单独一个方法（697）
  ///
  /// 此前只有 `_switchToLandscape()` 里调 `immersiveSticky`，**竖屏路径
  /// 从未设置过**——进入播放器时若保持竖屏（鸿蒙手机默认竖屏、房间竖屏
  /// 窗口），系统栏仍是默认 `edgeToEdge`，状态栏浮在画面上把顶栏控件
  /// 压住（真机反馈）。
  ///
  /// 另：`_toggleOrientation()` 从横屏切回竖屏时还主动设回
  /// `edgeToEdge`，进一步固化了这个 bug。现在竖屏也走沉浸。
  void _enterImmersive() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  void _switchToLandscape(_OrientationMode mode) {
    if (!mounted) return;
    setState(() => _orientationMode = mode);
    // 单方向强制：双方向列表在引擎侧解码为 USER_LANDSCAPE（尊重系统
    // 旋转锁，系统关转屏时不生效）；单方向 → LANDSCAPE/REVERSE_LANDSCAPE
    // 固定值，锁转屏下也能 180° 翻转。
    requestPlayerLandscape(
      mode == _OrientationMode.landscapeRight
          ? PlayerLandscapeSide.right
          : PlayerLandscapeSide.left,
    );
    _enterImmersive();
  }

  void _toggleOrientation() {
    if (_orientationMode == _OrientationMode.portraitUp) {
      _switchToLandscape(_OrientationMode.landscapeLeft);
    } else {
      setState(() => _orientationMode = _OrientationMode.portraitUp);
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
      // 697：切回竖屏**也要保持沉浸**——此前设回 edgeToEdge 会让状态栏
      // 重新压住顶栏控件。竖屏播放同样不该有系统栏。
      _enterImmersive();
    }
  }

  void _cycleVideoFit() {
    final nextIndex =
        (_videoFitModes.indexOf(_videoFit) + 1) % _videoFitModes.length;
    setState(() => _videoFit = _videoFitModes[nextIndex]);
    _syncNativePanelData();
    // 真机回归：必须把 fit 落到 mpv 属性，否则原生 UI 下画面纹丝不动
    //（只有图标变化 → 用户以为「点了没反应」）。
    final mpv = _player;
    if (mpv is MpvPlayerAdapter) {
      unawaited(mpv.applyVideoFit(_videoFit.name));
      // 594：分栏后 surface 只有左区（横屏）或上区（竖屏）尺寸，
      // `panscan`/`keepaspect` 依赖 surface 当前尺寸做 letterbox。
      // 分栏刚切换时 surface 可能还没完成 onSizeChanged，这里补一次
      // 重同步，确保 fit 落在**最新尺寸**上（真机「全屏控件失效」）。
      unawaited(mpv.refreshSurfaceAfterFit());
    }
  }

  void _onSeekStart(double value) {
    _isDraggingSlider = true;
    _positionNotifier.value = Duration(milliseconds: value.toInt());
  }

  void _onSeekEnd(double value) {
    _isDraggingSlider = false;
    // 立即更新 UI 到目标位置，不等 Timer.periodic
    _position = Duration(milliseconds: value.toInt());
    _positionNotifier.value = _position;
    _skipController.onSeek(
      positionMs: value.toInt(),
      segments: _skipSegments,
      markOutroHandled: false,
    );
    unawaited(_seekGuarded(value.toInt()).then((_) {
      if (mounted) unawaited(_reportProgress());
    }));
    if (widget.roomCode != null) {
      _sendCommand(AppConstants.actionSeek, position: value / 1000);
    }
  }

  /// 带守卫的 seek：置 `_isSeekingPlayback` → await adapter seek（2s
  /// 超时兜底）→ 清零并回读 position 同步 UI（防止原生 seek 窗口内
  /// position 报 0/负值被 _positionTimer 写入 → 进度条跳回开头）。
  Future<void> _seekGuarded(int targetMs) async {
    _isSeekingPlayback = true;
    try {
      // 689：**统一走 `_reportEngine`**——它已包含「Windows + Qt 存活用
      // Qt，否则回退本页引擎」的判定。
      //
      // 旧写法 `widget.roomCode == null ? _player : _roomEngine` 只在
      // **房间模式**用真实引擎，单人模式仍 seek 空闲的 `_player` →
      // Windows Qt 接管时「跳过片头/片尾」点了毫无反应（真机反馈）。
      await _reportEngine
          .seek(positionMs: targetMs)
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
    _isSeekingPlayback = false;
    _lastSeekCompletedAt = DateTime.now();
    if (!mounted) return;
    // 回读也读真实引擎（Qt 接管时 `_player.position` 恒 0）
    final pos = _reportEngine.position;
    if (pos >= 0) {
      _position = Duration(milliseconds: pos);
      _positionNotifier.value = _position;
    }
  }

  // ========== 跳过片头/片尾 ==========

  bool get _segmentFeatureEnabled =>
      _canControlPlayback && ref.read(settingsProvider).skipIntroOutroEnabled;

  bool get _autoSkipSegmentEnabled => PlayerScreen.shouldAutoSkipSegment(
        canControlPlayback: _canControlPlayback,
        skipEnabled: ref.read(settingsProvider).skipIntroOutroEnabled,
        autoSkipEnabled: ref.read(settingsProvider).autoSkipIntroOutroEnabled,
      );

  bool get _isSeriesPlayback {
    if (!_hasEpisodeList ||
        _currentEpisodeIndex < 0 ||
        _currentEpisodeIndex >= _episodes.length) {
      return false;
    }
    final episode = _episodes[_currentEpisodeIndex];
    return _seriesName.isNotEmpty ||
        episode.seriesName.isNotEmpty ||
        episode.season > 0 ||
        episode.number > 0;
  }

  bool get _segmentMarkGestureEnabled =>
      PlayerPlatform.mediaLongPressSpeedBoost &&
      !ref.read(settingsProvider).tvMode &&
      _segmentFeatureEnabled &&
      !_lockController.locked &&
      !_showSubtitleMenu &&
      !_showAudioMenu &&
      !_showKernelMenu &&
      !_showDecodeModeMenu &&
      !_showSpeedMenu &&
      !_showSubtitleStyleMenu &&
      !_showEpisodeMenu &&
      !_showVersionMenu &&
      !_showSegmentMarkPanel &&
      !_showBrightnessBarNotifier.value &&
      !_showVolumeBarNotifier.value;

  String get _segmentKey {
    final item = _segmentMediaItem;
    if (item == null) return '';
    final scope = item.seriesId ?? item.id;
    return '${_segmentServerId.isEmpty ? 'unknown' : _segmentServerId}|$scope';
  }

  int? get _segmentIntroEndMs => _manualSegmentRecord?.introEndMs;
  int? get _segmentCreditsStartMs => _manualSegmentRecord?.creditsStartMs;

  Future<void> _loadSkipSegments(
    MediaItem item, {
    bool suppressAtCurrent = false,
    bool resetController = true,
  }) async {
    final seq = ++_skipLoadSeq;
    final enabled =
        _canControlPlayback && ref.read(settingsProvider).skipIntroOutroEnabled;
    if (!enabled) {
      if (mounted && seq == _skipLoadSeq) {
        setState(() {
          _skipSegments = const [];
          _manualSegmentRecord = null;
          _skipPromptSegment = null;
        });
      }
      return;
    }

    final durationMs = item.runTimeTicks != null && item.runTimeTicks! > 0
        ? item.runTimeTicks! ~/ 10000
        : (_duration.inMilliseconds > 0
            ? _duration.inMilliseconds
            : _segmentDurationMs);
    ManualSegmentRecord? manual;
    final scope = item.seriesId ?? item.id;
    final key =
        '${_segmentServerId.isEmpty ? 'unknown' : _segmentServerId}|$scope';
    if (scope.isNotEmpty) {
      try {
        manual = await _manualSegments.get(key);
      } catch (_) {}
    }
    if (!mounted || seq != _skipLoadSeq) return;

    // 709：片头片尾数据源换 Emby Segments API（开关默认关；手动永远优先）。
    final useServer = ref.read(settingsProvider).useServerSegments;
    var serverSegs = const <ServerMediaSegment>[];
    if (useServer && item.id.isNotEmpty) {
      try {
        serverSegs = await ref.read(mediaServerProvider).getItemSegments(item.id);
      } catch (_) {}
      if (!mounted || seq != _skipLoadSeq) return;
    }
    final segments = MediaSegmentResolver.resolve(
      manual: manual,
      durationMs: durationMs,
      useServerSegments: useServer,
      serverSegments: serverSegs,
    );
    if (resetController) _skipController.reset();
    if (suppressAtCurrent) {
      _skipController.onSeek(
        positionMs: _position.inMilliseconds,
        segments: segments,
      );
    }
    setState(() {
      _segmentMediaItem = item;
      _manualSegmentRecord = manual;
      _segmentDurationMs = durationMs;
      _skipSegments = segments;
      _skipPromptSegment = null;
    });
    _skipPromptTimer?.cancel();
    _resetHideTimer();
    // 片头片尾标记变化（设置/清除）后刷新原生面板数据。
    _syncNativePanelData();
  }

  void _beginSkipPromptSuppression() {
    _skipPromptSuppressed = true;
    _skipPromptTimer?.cancel();
    _skipPromptTimer = null;
    _skipController.reset();
    _skipPromptPlaybackWatch.reset();
    if (mounted && _skipPromptSegment != null) {
      setState(() => _skipPromptSegment = null);
    } else {
      _skipPromptSegment = null;
    }
  }

  /// 画面是否已出（首帧已渲染）。
  ///
  /// 只对 mpv 适配器有精确判据（[MpvPlayerAdapter.firstFrameReady]）；
  /// 其他内核/尚未就绪时按「已出」放行，避免门禁误伤。
  bool get _videoFrameReady {
    // 694：**Qt 接管时必须读 Qt 的真实状态**。
    //
    // 旧实现读 `_player.firstFrameReady`——Windows Qt 接管时 `_player` 是
    // 从未起播的空闲引擎，`firstFramePending` 恒 true → 恒返回 false →
    // `_evaluateSkipPrompt` 在这里 return，跳过提示永不显示
    //（这是第四道漏改的门禁，前三道：playing / 抑制解除 / dirty）。
    if (defaultTargetPlatform == TargetPlatform.windows) {
      final qt = MpvSessionPlatform.activeQtAdapter;
      if (qt != null && qt.isAlive) {
        // Qt 侧没有「首帧」概念，用「已加载媒体」等价判断。
        return qt.hasMedia;
      }
    }
    final player = _player;
    return player is MpvPlayerAdapter ? player.firstFrameReady : true;
  }

  /// 694：跳过提示门禁诊断（节流：同一原因 5 秒内只记一次）。
  ///
  /// 【为什么需要】这个功能连续多版不生效，而链路有 7 道门禁——逐个人工
  /// 猜测效率太低。真机日志能直接指出卡在哪一道。
  String _lastSkipGateReason = '';
  DateTime? _lastSkipGateAt;

  void _logSkipGate(String reason, int positionMs) {
    final now = DateTime.now();
    if (_lastSkipGateReason == reason &&
        _lastSkipGateAt != null &&
        now.difference(_lastSkipGateAt!) < const Duration(seconds: 5)) {
      return;
    }
    _lastSkipGateReason = reason;
    _lastSkipGateAt = now;
    LogService().log(
      'SkipPrompt',
      '门禁拦截: $reason | pos=${positionMs}ms '
          'segments=${_skipSegments.length} '
          'engine=${_reportEngine.state.name} '
          'frameReady=$_videoFrameReady '
          'suppressed=$_skipPromptSuppressed '
          'switching=$_isSwitchingMedia '
          'feature=$_segmentFeatureEnabled',
    );
  }

  void _evaluateSkipPrompt(int positionMs) {
    if (!PlayerScreen.canEvaluateSkipPrompt(
      suppressed: _skipPromptSuppressed,
      switchingMedia: _isSwitchingMedia,
    )) {
      _logSkipGate('suppressed/switching', positionMs);
      return;
    }
    // 588：已显示的提示每 tick 校验是否仍有效（位置仍在片段内）。
    if (_skipPromptSegment != null &&
        !PlayerScreen.shouldKeepSkipPrompt(_skipPromptSegment, positionMs)) {
      _dismissSkipPrompt();
    }
    // 689：**必须读真实引擎**。
    //
    // 旧写法 `_player.state == playing` 在 Windows Qt 接管时恒为 false
    //（`_player` 是从未起播的空闲引擎）→ 在这里就 `return` 了，根本走不到
    // 下面的 `evaluate` → 真机「Qt 播放器跳过片头片尾控件从不显示」。
    final playing = _reportEngine.state == AdapterPlaybackState.playing;
    if (!playing) {
      _logSkipGate('not playing', positionMs);
      _skipPromptPlaybackWatch.stop();
      return;
    }
    if (!_skipPromptPlaybackWatch.isRunning) {
      _skipPromptPlaybackWatch.start();
    }
    // 画面就绪门禁（真机回归：切集后立马弹跳过片头）：起播已上报 playing
    // 但位置仍为 0（首帧未出/解码未起）时不放行提示——计时照常（3 秒
    // gate 从真正起播算），等位置回读 >0（视频加载出来）才显示。
    if (positionMs <= 0) {
      _logSkipGate('position=0', positionMs);
      return;
    }
    // 588：首帧未出（有视频轨但解码器还在起热）时不弹提示。此时进度可能
    // 已被音频推进，但用户看到的仍是黑屏/转圈，弹「跳过片头」时机不对。
    if (!_videoFrameReady) {
      _logSkipGate('frame not ready', positionMs);
      return;
    }
    if (!_segmentFeatureEnabled) {
      _logSkipGate('feature disabled', positionMs);
      return;
    }
    if (_skipSegments.isEmpty) {
      _logSkipGate('no segments', positionMs);
      return;
    }
    final insideIntro = _skipSegments.any(
      (segment) =>
          segment.type == MediaSegmentType.intro &&
          segment.contains(positionMs),
    );
    if (PlayerScreen.shouldDelayIntroPrompt(
      playbackElapsedMs: _skipPromptPlaybackWatch.elapsedMilliseconds,
      insideIntro: insideIntro,
    )) {
      return;
    }
    final durationMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds
        : _segmentDurationMs;
    final segment = _skipController.evaluate(
      positionMs: positionMs,
      durationMs: durationMs,
      // 689：读真实引擎（Windows Qt 接管时 `_player.state` 恒 stopped，
      // 会让 evaluate 认为「未在播放」→ 跳过提示永不触发）。
      playing: _reportEngine.state == AdapterPlaybackState.playing,
      enabled: true,
      segments: _skipSegments,
    );
    if (segment == null) {
      // 694：evaluate 没命中——记录关键参数（位置/段列表/已处理集合）
      _logSkipGate('evaluate miss', positionMs);
      return;
    }
    if (!mounted) return;
    LogService().log('SkipPrompt',
        '命中片段: ${segment.type.name} ${segment.startMs}-${segment.endMs}ms '
        'pos=${positionMs}ms auto=$_autoSkipSegmentEnabled');
    if (_autoSkipSegmentEnabled) {
      _autoSkipSegment(segment);
      return;
    }
    _skipPromptTimer?.cancel();
    setState(() {
      _skipPromptSegment = segment;
      _showControls = true;
    });
    // 689：`_skipPromptSegment` 的 **setter 内部已调 `_syncNativePanelData()`**
    //（见字段定义），这里无需重复推送。
    _resetHideTimer();
    _skipPromptTimer = Timer(const Duration(seconds: 8), () {
      if (mounted) _dismissSkipPrompt();
    });
    if (ref.read(settingsProvider).tvMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _skipPromptSegment != null) {
          _skipPromptFocusNode.requestFocus();
        }
      });
    }
  }

  /// 焦点是否落在玩家可见控件上。
  ///
  /// skipTraversal 根锚点（PlayerHotkey/控制条根/顶栏根等）虽然可能持有
  /// 焦点，但屏幕没有对应焦点环；不能把它们当成有效落点。
  bool _isVisiblePlayerFocus(FocusNode? node) {
    if (node == null || node.skipTraversal) return false;
    return PlayerScreen.focusWithin(_controlsRootFocusNode, node) ||
        PlayerScreen.focusWithin(_topBarRootFocusNode, node) ||
        PlayerScreen.focusWithin(_selectorPanelRootFocusNode, node) ||
        PlayerScreen.focusWithin(_segmentMarkScopeNode, node);
  }

  /// 提示消失/跳过后的焦点兜底：控制条可见时回进度条，隐藏/锁屏时回热键层。
  void _restoreFocusAfterSkipPrompt() {
    if (!mounted) return;
    if (_showControls && !_lockController.locked) {
      _controlsFocusNode.requestFocus();
    } else {
      _hotkeyFocusNode.requestFocus();
    }
  }

  void _dismissSkipPrompt() {
    _skipPromptTimer?.cancel();
    _skipPromptTimer = null;
    if (!mounted || _skipPromptSegment == null) return;
    final primary = FocusManager.instance.primaryFocus;
    // 焦点可能已被方向键/焦点历史送到不可见热键层；此时也不能只判断
    // primary 是否仍在提示按钮上，否则提示移除后焦点会永久悬空。
    final needsRestore =
        primary == _skipPromptFocusNode || !_isVisiblePlayerFocus(primary);
    setState(() => _skipPromptSegment = null);
    // 689：隐藏侧同样由 setter 自动推送，无需重复。
    // 提示期间控制条保持可见，但计时器可能已临近到点；给用户完整操作窗口。
    _resetHideTimer();
    if (needsRestore) {
      _restoreFocusAfterSkipPrompt();
      // 重建可能再次改写焦点；下一帧确认仍不是可见控件再补一次。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!_isVisiblePlayerFocus(FocusManager.instance.primaryFocus)) {
          _restoreFocusAfterSkipPrompt();
        }
      });
    }
  }

  void _autoSkipSegment(MediaSegment segment) {
    _dismissSkipPrompt();
    _skipSegment(segment);
  }

  void _performSkipSegment() {
    final segment = _skipPromptSegment;
    if (segment == null || !_canControlPlayback) return;
    _dismissSkipPrompt();
    _skipSegment(segment);
  }

  void _skipSegment(MediaSegment segment) {
    if (!_canControlPlayback) return;
    final durationMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds
        : _segmentDurationMs;
    final targetMs =
        durationMs > 0 ? segment.endMs.clamp(0, durationMs) : segment.endMs;

    if (segment.type == MediaSegmentType.outro) {
      final completedAtMs = durationMs > 0 ? durationMs : targetMs;
      final hasNextEpisode = PlayerScreen.shouldAdvanceAfterOutroSkip(
        hasEpisodeList: _hasEpisodeList,
        currentEpisodeIndex: _currentEpisodeIndex,
        episodeCount: _episodes.length,
      );
      if (hasNextEpisode) {
        unawaited(_handleEpisodeFinished(completedAtMs: completedAtMs));
        return;
      }
      unawaited(_finishOutroAndExit(
        targetMs: targetMs,
        completedAtMs: completedAtMs,
        showSeriesFinished: PlayerScreen.shouldShowSeriesFinishedAfterOutroSkip(
          isSeries: _isSeriesPlayback,
          hasNextEpisode: hasNextEpisode,
        ),
      ));
      return;
    }

    _position = Duration(milliseconds: targetMs);
    _positionNotifier.value = _position;
    _skipController.onSeek(
      positionMs: targetMs,
      segments: _skipSegments,
    );
    unawaited(_seekGuarded(targetMs).then((_) {
      if (mounted) unawaited(_reportProgress());
    }));
    if (widget.roomCode != null) {
      _sendCommand(AppConstants.actionSeek, position: targetMs / 1000);
    }
  }

  /// 片尾无下一集：跳到片尾终点、标记已观看并退出播放器。
  Future<void> _finishOutroAndExit({
    required int targetMs,
    required int completedAtMs,
    required bool showSeriesFinished,
  }) async {
    if (!mounted) return;
    _endHandled = true;
    final reportService = _reportService;
    final reportItemId = _reportItemId;

    _position = Duration(milliseconds: targetMs);
    _positionNotifier.value = _position;
    _skipController.onSeek(
      positionMs: targetMs,
      segments: _skipSegments,
    );
    if (widget.roomCode != null) {
      _sendCommand(AppConstants.actionSeek, position: targetMs / 1000);
    }
    await _seekGuarded(targetMs);
    if (!mounted) return;

    try {
      _player.state = AdapterPlaybackState.paused;
    } catch (_) {}
    _syncPlayState();
    if (widget.roomCode != null) {
      _sendCommand(AppConstants.actionPause);
    }

    if (showSeriesFinished) {
      _addBroadcastMessage('所有剧集播放完毕');
      showAppToast(context, '所有剧集播放完毕');
    } else {
      showAppToast(context, '播放完毕');
    }

    if (widget.roomCode != null) {
      // 房间会继续换资源播放：只停在片尾，不写进度、不标记、不解散。
      return;
    }

    await _reportStopped(positionMs: completedAtMs);
    await _markWatched(service: reportService, itemId: reportItemId);
    if (!mounted) return;

    Navigator.pop(context);
  }

  /// 显式标记当前条目已观看，并刷新本地续播/列表状态。
  Future<void> _markWatched({
    MediaServerService? service,
    String? itemId,
  }) async {
    if (!_shouldReportPlayback) return;
    final svc = service ?? _reportService;
    final id = itemId ?? _reportItemId;
    if (svc == null || id == null) return;
    final ok = await svc.setWatched(id, true);
    if (!mounted) return;
    if (!ok) {
      LogService().log('Player', '跳过片尾标记已观看失败: $id');
      return;
    }
    ref.read(mediaStateOverrideProvider.notifier).setWatched(id, true);
    _clearResumeHidden(id);
    ref.read(resumeRevisionProvider.notifier).state++;
    final serverConfigId = _reportServerConfigId;
    if (serverConfigId != null) {
      unawaited(ref.read(traktProvider.notifier).reportWatched(
            serverConfigId: serverConfigId,
            itemId: id,
          ));
    }
  }

  Future<void> _markSegmentAt(MediaSegmentType type, {int? positionMs}) async {
    if (!_segmentFeatureEnabled) return;
    final item = _segmentMediaItem;
    if (item == null) {
      showAppToast(context, '尚未获取到影片信息，请稍后再试');
      return;
    }
    final markPositionMs = positionMs ?? _position.inMilliseconds;
    final durationMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds
        : _segmentDurationMs;
    if (markPositionMs <= 0) {
      showAppToast(context, '当前位置为 0，无法标记');
      return;
    }
    if (type == MediaSegmentType.intro &&
        !PlayerScreen.canSetIntroAt(markPositionMs)) {
      showAppToast(context, '播放 3 秒后才能设置片头');
      return;
    }
    if (durationMs > 0 && markPositionMs >= durationMs) {
      showAppToast(context, '当前位置已到结尾，无法标记');
      return;
    }
    // 范围约束（588，全平台全播放器）：片头 ≤10%、片尾 ≥70%。这是权威
    // 校验——原生长按、原生二次确认「更新」、TV 标记面板最终都走本方法。
    final rangeReject = SegmentMarkRules.rejectReason(
      isIntro: type == MediaSegmentType.intro,
      positionMs: markPositionMs,
      durationMs: durationMs,
    );
    if (rangeReject != null) {
      showAppToast(context, rangeReject);
      return;
    }

    final key = _segmentKey;
    final providerIds = item.providerIds;
    try {
      if (type == MediaSegmentType.intro) {
        await _manualSegments.setIntroEnd(
          key: key,
          serverId: _segmentServerId,
          seriesId: item.seriesId,
          itemId: item.id,
          providerIds: providerIds,
          introEndMs: markPositionMs,
        );
      } else {
        await _manualSegments.setCreditsStart(
          key: key,
          serverId: _segmentServerId,
          seriesId: item.seriesId,
          itemId: item.id,
          providerIds: providerIds,
          creditsStartMs: markPositionMs,
        );
      }
      await _loadSkipSegments(item, suppressAtCurrent: true);
      if (!mounted) return;
      final label = type == MediaSegmentType.intro ? '片头结束点' : '片尾开始点';
      showAppToast(
        context,
        '已设置$label：${SegmentMarkPanel.formatMs(markPositionMs)}'
        '${item.seriesId != null ? '（本剧所有集共用）' : ''}',
      );
    } catch (e) {
      LogService().log('Player', '保存片头片尾标记失败: $e');
      if (mounted) showAppToast(context, '保存失败，请重试');
    }
  }

  Future<void> _clearSegmentAt(MediaSegmentType type) async {
    if (!_segmentFeatureEnabled) return;
    final item = _segmentMediaItem;
    if (item == null) return;
    try {
      if (type == MediaSegmentType.intro) {
        await _manualSegments.clearIntro(_segmentKey);
      } else {
        await _manualSegments.clearCredits(_segmentKey);
      }
      await _loadSkipSegments(item, suppressAtCurrent: true);
      if (!mounted) return;
      showAppToast(
        context,
        type == MediaSegmentType.intro ? '已清除片头标记' : '已清除片尾标记',
      );
    } catch (e) {
      LogService().log('Player', '清除片头片尾标记失败: $e');
      if (mounted) showAppToast(context, '清除失败，请重试');
    }
  }

  Future<void> _onSegmentMarkSelected(MediaSegmentType type) async {
    final existing = type == MediaSegmentType.intro
        ? _segmentIntroEndMs
        : _segmentCreditsStartMs;
    _closeSegmentMarkPanel();
    if (!PlayerScreen.hasExistingSegmentMark(existing)) {
      await _markSegmentAt(type);
      return;
    }
    final existingMs = existing!;
    final isIntro = type == MediaSegmentType.intro;
    final action = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(isIntro ? '片头已设置' : '片尾已设置'),
          content: Text(
            '当前标记：${SegmentMarkPanel.formatMs(existingMs)}\n'
            '要用当前位置（${SegmentMarkPanel.formatMs(_position.inMilliseconds)}）更新，还是清除？',
          ),
          actions: [
            TvFocusable(
              onTap: () => Navigator.pop(dialogContext, null),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Text('取消'),
              ),
            ),
            TvFocusable(
              onTap: () => Navigator.pop(dialogContext, false),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Text('清除'),
              ),
            ),
            TvFocusable(
              autofocus: true,
              onTap: () => Navigator.pop(dialogContext, true),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Text('更新'),
              ),
            ),
          ],
        );
      },
    );
    if (!mounted || action == null) return;
    if (action) {
      await _markSegmentAt(type);
    } else {
      await _clearSegmentAt(type);
    }
  }

  void _openSegmentMarkPanel() {
    if (!_segmentFeatureEnabled) return;
    setState(() {
      _showSegmentMarkPanel = true;
      _showControls = true;
      _showSubtitleMenu = false;
      _showKernelMenu = false;
      _showAudioMenu = false;
      _showSpeedMenu = false;
      _showSubtitleStyleMenu = false;
      _showEpisodeMenu = false;
      _showVersionMenu = false;
      _showDecodeModeMenu = false;
    });
    _resetHideTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _showSegmentMarkPanel) {
        _segmentMarkFirstFocusNode.requestFocus();
      }
    });
  }

  void _closeSegmentMarkPanel() {
    if (!_showSegmentMarkPanel) return;
    setState(() => _showSegmentMarkPanel = false);
    if (ref.read(settingsProvider).tvMode) {
      _controlsFocusNode.requestFocus();
    }
    _resetHideTimer();
  }

  void _onVideoLongPressStart(LongPressStartDetails details) {
    final x = details.globalPosition.dx;
    final width = MediaQuery.sizeOf(context).width;
    if (_segmentMarkGestureEnabled) {
      if (x < width / 3) {
        unawaited(_onSegmentMarkSelected(MediaSegmentType.intro));
        return;
      }
      if (x > width * 2 / 3) {
        unawaited(_onSegmentMarkSelected(MediaSegmentType.outro));
        return;
      }
    }
    if (_speedBoostGestureEnabled) _onSpeedBoostStart();
  }

  void _onVideoLongPressEnd(LongPressEndDetails _) {
    _onSpeedBoostEnd();
  }

  Widget _buildSkipPromptButton() {
    final segment = _skipPromptSegment;
    if (segment == null) return const SizedBox.shrink();
    final isIntro = segment.type == MediaSegmentType.intro;
    return TvFocusable(
      focusNode: _skipPromptFocusNode,
      onTap: _performSkipSegment,
      // 提示可见时方向键显式转到进度条：默认方向遍历/焦点历史可能把焦点
      // 送到不可见热键层，提示随后消失就会永久悬空。
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (key != LogicalKeyboardKey.arrowLeft &&
            key != LogicalKeyboardKey.arrowRight &&
            key != LogicalKeyboardKey.arrowUp &&
            key != LogicalKeyboardKey.arrowDown) {
          return KeyEventResult.ignored;
        }
        _resetHideTimer();
        _restoreFocusAfterSkipPrompt();
        return KeyEventResult.handled;
      },
      radius: 14,
      child: GlassContainer(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isIntro ? Icons.skip_next : Icons.skip_previous,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 6),
            Text(
              isIntro ? '跳过片头' : '跳过片尾',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    _logControlsVisibility('点屏');
    _resetHideTimer();
  }

  /// 698 N12-A：TV 遥控全局兜底（HardwareKeyboard 层，与焦点无关）。
  ///
  /// 焦点悬空（同线路重载/面板重建把焦点节点拆掉）时 PlayerHotkey 收不到
  /// 按键——「画面卡住时调不出任何控件」。这里保证：控件隐藏时 OK/上/下
  /// 必达唤出；已显示则放行给焦点链正常处理（不抢按钮交互）。
  /// 仅 TV 模式；每次按键留痕（N12-E 闪退取证）。
  bool _tvGlobalKeyGuard(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (_disposed || !mounted) return false;
    final tvMode = ref.read(settingsProvider.select((s) => s.tvMode));
    if (!tvMode) return false;
    final key = event.logicalKey;
    final isShowKey = key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown;
    if (!isShowKey) return false;
    LogService().log(
        'Diag', 'TV按键 $key（控件${_showControls ? '显' : '隐'}）');
    if (_showControls) return false;
    _showControlsForTv();
    return true;
  }

  /// 698 N12-B：遥控路径防逃逸护栏——任何 Dart 异常绝不外逃成闪退
  ///（同步回调抛出会中断按键分发链），落 FATAL 留痕后吞掉。
  void _guardedRun(String what, void Function() fn) {
    try {
      fn();
    } catch (e, s) {
      LogService().log('FATAL', '遥控[$what]异常: $e\n$s', sync: true);
    }
  }

  /// TV 唤出控制条：隐藏时显示 + 重置自动隐藏计时 + 焦点落进度滑杆
  /// （焦点在滑杆时左右键调进度，上下键移动到控制条按钮）；
  /// 已可见时仅顺延自动隐藏——不抢焦点，否则按钮上按 OK 打开菜单后
  /// 焦点被拽回滑杆（"很难选到"）。
  void _showControlsForTv() {
    if (!_showControls) {
      setState(() => _showControls = true);
      _logControlsVisibility('遥控唤出');
      _resetHideTimer();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _showControls) _controlsFocusNode.requestFocus();
      });
    } else {
      _resetHideTimer();
    }
  }

  /// 控制条/顶栏即将卸载：若焦点在其子树内（滑杆、按钮、菜单面板），
  /// 先回落热键层，避免卸载后焦点悬空（方向键"选不到"）。
  /// 焦点在底部弹窗等其他路由时不抢。
  void _releaseFocusFromControls() {
    if (PlayerScreen.focusWithin(
        _hotkeyFocusNode, FocusManager.instance.primaryFocus)) {
      _hotkeyFocusNode.requestFocus();
    }
  }

  /// 顺延自动隐藏计时（任何真实操作调用；控件隐藏时为空操作）。
  void _resetHideTimer() => _autoHide.reset();

  /// 控件显隐留证（真机排查「控件自己冒出来」）：调用点均在状态已变更
  /// 之后，日志记录本次变化与触发来源，便于对照时间线确认是否真实输入。
  void _logControlsVisibility(String trigger) {
    LogService().log('Diag', '控件${_showControls ? '显示' : '隐藏'}（$trigger）');
  }

  /// 焦点变更监听：焦点**移动到**控件内算操作；焦点停留原地不触发，
  /// 因此"焦点静置在控件上长时间不操作"仍会到点隐藏。
  void _onPrimaryFocusChanged() {
    _autoHide.onFocusChanged(FocusManager.instance.primaryFocus);
  }

  /// 长时间无操作：隐藏全部控件（含选择器面板）并回落焦点。
  void _onControlsIdleHide() {
    if (!mounted) return;
    // 跳过提示有效期内保持控件可见，提示自身 8 秒后消失
    if (_skipPromptSegment != null) {
      _autoHide.reset();
      return;
    }
    // 片头片尾标记面板打开期间保持控件与焦点，避免计时到点回落热键层
    if (_showSegmentMarkPanel) {
      _autoHide.reset();
      return;
    }
    if (_player.state != AdapterPlaybackState.playing) {
      // 起播未完成（慢流首开常见）：本次计时空转，日志留证；
      // 起播成功处会重新起算（见 _loadStream/_playFromUrl）。
      LogService().log('Diag', '自动隐藏跳过（state=${_player.state}）');
      return;
    }
    _releaseFocusFromControls();
    _selectorOpenerNode = null;
    setState(() {
      _showControls = false;
      _showSubtitleMenu = false;
      _showKernelMenu = false;
      _showAudioMenu = false;
      _showDecodeModeMenu = false;
      _showSpeedMenu = false;
      _showSubtitleStyleMenu = false;
      _showEpisodeMenu = false;
      _showVersionMenu = false;
    });
    _logControlsVisibility('自动隐藏');
  }

  /// 打开字幕/音轨/倍速选择器面板：记录来源按钮，postFrame 把焦点精确
  /// 送进面板选中行（TV 按钮已持焦时行内 autofocus 不抢占，必须显式
  /// requestFocus）。
  void _openSelectorPanel(FocusNode opener) {
    _selectorOpenerNode = opener;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _selectorFirstFocusNode.enclosingScope != null) {
        _selectorFirstFocusNode.requestFocus();
      }
    });
  }

  /// 关闭选择器面板并把焦点还给来源按钮（TV 遥控可立即 OK 重开）。
  void _closeSelectorPanel() {
    final opener = _selectorOpenerNode;
    _selectorOpenerNode = null;
    setState(() {
      _showSubtitleMenu = false;
      _showKernelMenu = false;
      _showAudioMenu = false;
      _showSpeedMenu = false;
      _showSubtitleStyleMenu = false;
      _showEpisodeMenu = false;
      _showVersionMenu = false;
    });
    _restoreSelectorOpenerFocus(opener, force: true);
  }

  /// 焦点在面板内时（或 [force]）把焦点还给来源按钮。
  void _restoreSelectorOpenerFocus(FocusNode? opener, {bool force = false}) {
    if (opener == null) return;
    final focusInPanel = PlayerScreen.focusWithin(
      _selectorPanelRootFocusNode,
      FocusManager.instance.primaryFocus,
    );
    if (!force && !focusInPanel) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // enclosingScope == null：未挂树（非 TV 的 TvFocusable 不接管节点），
      // 此时 requestFocus 会置 deferred 标记，须跳过防日后误抢焦
      if (mounted && opener.enclosingScope != null) opener.requestFocus();
    });
  }

  void _closeAllMenus() {
    final opener = _selectorOpenerNode;
    _selectorOpenerNode = null;
    setState(() {
      _showSubtitleMenu = false;
      _showKernelMenu = false;
      _showAudioMenu = false;
      _showDecodeModeMenu = false;
      _showSpeedMenu = false;
      _showSubtitleStyleMenu = false;
      _showEpisodeMenu = false;
      _showVersionMenu = false;
      _showSegmentMarkPanel = false;
    });
    // 焦点正在面板行上（如 Back 关闭）：原路返回来源按钮，防悬空
    _restoreSelectorOpenerFocus(opener);
    _showBrightnessBarNotifier.value = false;
    _showVolumeBarNotifier.value = false;
  }

  // 切集（房主操作 + 发送RTM命令）
  /// 691/692：Qt 自然播完 → 自动切下一集（对齐安卓/鸿蒙 `eof-reached`）。
  /// 699：真假 EOF 分流与恢复统一走 [_onEngineEofEdge]（[EofRecoveryPolicy]）。
  void _handleQtPlaybackEnded() {
    if (!mounted || _disposed) return;
    // 709：触发源打点——「突然跳集」排查时日志必须能锁定谁触发的 eof。
    LogService().log(
        'Player',
        'Qt playbackEnded 边沿 pos=${_reportPosition}ms '
        'dur=${_duration.inMilliseconds}ms state=${_reportEngine.state}');
    _onEngineEofEdge('Qt');
  }

  /// 699：引擎 EOF 边沿统一入口（Qt `playbackEnded` / mpv `end` 状态位）。
  ///
  /// 2s 防抖后才采信：seek/转码流 seek 后 `eof-reached` 会瞬时翻真
  /// （旧「时长未知一律忽略」守卫防的就是这类误报，但同时把**真·假 EOF**
  /// 也吞了 → 画面永久定格，「重新播放才可以」，真机日志 16:37:44 现场）。
  /// 防抖期内位置仍在推进 = 假尖峰，忽略；真 eof 保持定格，2s 后照常采信。
  void _onEngineEofEdge(String source) {
    if (!mounted || _disposed) return;
    // 709：边沿起点打点（2s 防抖前）——定位 eof 来源与防抖窗口。
    LogService().log('Player',
        'eof 边沿($source) pos=${_reportPosition}ms → 2s 防抖采信中');
    _eofEdgePosMs = _reportPosition;
    _eofDebounceTimer?.cancel();
    _eofDebounceTimer = Timer(const Duration(seconds: 2), () {
      _eofDebounceTimer = null;
      _handleEngineEof(source);
    });
  }

  /// 699：防抖后的 EOF 采信与分流（真播完 / 假 EOF 自动恢复 / 中断）。
  void _handleEngineEof(String source) {
    if (!mounted || _disposed) return;
    // 换媒/重载进行中：eof 属于旧流或重载瞬态，不采信。
    if (_isSwitchingMedia ||
        _streamReload.inFlight ||
        _streamReload.hasPending) {
      return;
    }
    // 699：eof 已翻回（seek 瞬态假 eof / 数据已恢复）→ 不采信。
    // 防抖期间位置恢复推进的场景由此复核；引擎无 eof 位时恒 true
    // （由下方位置推进判据兜底）。
    if (!_reportEngine.eofActive) return;
    final pos = _reportPosition;
    // 位置仍在推进 → eof 尖峰（seek/转码流瞬时翻转），忽略。
    if (pos > _eofEdgePosMs + 1000) return;
    // seek 冷却期：拖动/seek 后瞬时假 eof（对齐旧守卫 2）。**不丢事件**，
    // 延后再采信——真 eof 会保持定格，仍能处理（旧实现直接 return，
    // 冷却期内的真 eof 就永远丢了）。
    final seekAt = _lastSeekCompletedAt;
    if (_isSeekingPlayback ||
        _isDraggingSlider ||
        (seekAt != null &&
            DateTime.now().difference(seekAt) <
                PlayerScreen.autoNextSeekCooldown)) {
      _eofDebounceTimer?.cancel();
      _eofDebounceTimer = Timer(const Duration(seconds: 2), () {
        _eofDebounceTimer = null;
        _handleEngineEof(source);
      });
      return;
    }
    final action = _eofPolicy.onEof(
      positionMs: pos,
      durationMs: _duration.inMilliseconds,
    );
    switch (action) {
      case EofAction.finish:
        // 709/710：跳集硬校验——EofPolicy 的 finish 只看位置（贴近片尾
        // 即判），不看播放态。真机：**暂停中** + 42 分钟后断流，mpv
        // `eof-reached` 翻真 → 被当「自然播完」自动跳下一集（用户主诉
        // 「突然自动跳下一集」，日志 12:04:23 现场）。
        //
        // 判据收敛进 [PlayerScreen.shouldAdvanceOnEof]（纯函数可测）：
        // ① 必须正在播放——暂停中的 eof 一律不跳集（断流/挂起假 EOF）；
        // ② 位置必须真到片尾（≥ dur-2s）——在播但位置远离片尾的 finish
        //    = 断流假 EOF → 转恢复重载，不跳集；
        // ③ 时长未知（dur≤0）且在播 → 无法验位置，保持旧行为按播完处理
        //    （否则真播完会定格不前进）。
        if (!PlayerScreen.shouldAdvanceOnEof(
          positionMs: pos,
          durationMs: _duration.inMilliseconds,
          playing: _reportEngine.state == AdapterPlaybackState.playing,
        )) {
          if (_reportEngine.state != AdapterPlaybackState.playing) {
            LogService().log(
                'Player',
                '$source eof 判播完但未在播放（pos=${pos}ms '
                'dur=${_duration.inMilliseconds}ms '
                'state=${_reportEngine.state}）→ 暂停中断流，忽略不跳集');
          } else {
            LogService().log(
                'Player',
                '$source eof 判播完但位置未到片尾（pos=${pos}ms '
                'dur=${_duration.inMilliseconds}ms）→ 断流假 EOF，转恢复');
            _maybeStreamReload('eof 位置未到片尾（断流）');
          }
          return;
        }
        LogService().log('Player', '$source eof → 按播完处理（自动下一集）');
        unawaited(_handleEpisodeFinished(
          completedAtMs:
              _duration.inMilliseconds > 0 ? _duration.inMilliseconds : null,
        ));
      case EofAction.recover:
        LogService().log(
            'Player', '$source 流中断(假 EOF) pos=${pos}ms → 自动重载恢复');
        final willSchedule = _streamReload.canSchedule;
        _maybeStreamReload('流中断(假 EOF)');
        if (!willSchedule && _streamReload.exhausted) {
          showAppToast(context, '网络异常，播放已中断');
        } else if (willSchedule) {
          showAppToast(context, '播放中断，正在自动恢复…');
        }
      case EofAction.interrupt:
        LogService().log(
            'Player', '$source 假 EOF 恢复失败 pos=${pos}ms → 判中断（不误切集）');
        showAppToast(context, '播放中断，自动恢复失败（可回拖进度条重试）');
    }
  }

  /// 当前集播放完毕：自动切下一集；已是最后一集则提示完播。
  /// `_endHandled` 保证单集只触发一次（mdk end 事件与位置兜底并存）。
  /// [completedAtMs] 用于跳过片尾：按总时长上报并显式标记已观看。
  Future<void> _handleEpisodeFinished({int? completedAtMs}) async {
    if (!mounted || _endHandled) return;
    if (_isSwitchingMedia) return;
    if (!_hasEpisodeList || !_canControlPlayback) return;
    _endHandled = true;
    final completed = completedAtMs ??
        (_duration.inMilliseconds > 0 ? _duration.inMilliseconds : null);
    final nextIndex = _currentEpisodeIndex + 1;
    if (nextIndex < _episodes.length) {
      unawaited(_switchToEpisode(nextIndex, completedAtMs: completed));
      return;
    }
    if (widget.roomCode != null) {
      final message = _isSeriesPlayback ? '所有剧集播放完毕' : '播放完毕';
      _addBroadcastMessage(message);
      showAppToast(context, message);
      return;
    }
    unawaited(_finishPlaybackAndExit(completedAtMs: completed));
  }

  Future<void> _finishPlaybackAndExit({required int? completedAtMs}) async {
    final reportService = _reportService;
    final reportItemId = _reportItemId;
    await _reportStopped(positionMs: completedAtMs);
    await _markWatched(service: reportService, itemId: reportItemId);
    if (!mounted) return;
    _addBroadcastMessage('播放完毕');
    showAppToast(context, _isSeriesPlayback ? '所有剧集播放完毕' : '播放完毕');
    Navigator.pop(context);
  }

  Future<void> _switchToEpisode(int index, {int? completedAtMs}) async {
    if (index < 0 || index >= _episodes.length) return;
    if (index == _currentEpisodeIndex && _isPlayerReady) return;
    _beginSkipPromptSuppression();

    final requestId = ++_playRequestId;
    final previousReportService = _reportService;
    final previousReportItemId = _reportItemId;

    // 切集前先落上一集的停止/已看；房间模式这两个能力内部自动 no-op。
    await Future.wait([
      _reportStopped(positionMs: completedAtMs),
      if (completedAtMs != null)
        _markWatched(
          service: previousReportService,
          itemId: previousReportItemId,
        ),
    ]);

    // 换集：先清空上一集弹幕（新集由 _loadEpisodeStream 就绪后并行触发加载，
    // 旧集在飞的请求由 _danmakuLoadSeq 作废）
    if (mounted && _danmakuOn) {
      _cancelDanmakuRetry();
      setState(() {
        _danmakuComments = const [];
        _danmakuLoadedIndex = -1;
        _danmakuLoading = false;
      });
    }

    // 先加载新集，获取 playUrl
    await _loadEpisodeStream(index);
    if (requestId != _playRequestId || !mounted) return;

    // 加载完成后，主持人发送带 playUrl 的 syncPlay 给观众
    if (_isHost && _rtmChannel != null) {
      final rtmService = ref.read(rtmServiceProvider);
      // 677：读真实引擎（Qt 接管时 `_player` 从未起播）
      final position = _roomEngine.position / 1000.0;
      _logSyncEvent(
          '发送 syncPlay: ep=$index, pos=${position.toStringAsFixed(1)}s');
      await rtmService.sendCommand(
        action: AppConstants.actionSyncPlay,
        episodeIndex: index,
        itemId: _episodes[index].id,
        position: position,
        playUrl: _currentPlayUrl,
        token: _currentToken,
        subtitleStreams: _embySubtitleStreams.map((s) => s.toJson()).toList(),
        audioStreams: _embyAudioStreams.map((s) => s.toJson()).toList(),
        videoStream: _embyVideoStream?.toJson(),
        defaultAudioStreamIndex: _embyDefaultAudioIndex,
      );
      // 切集后重广播 roomInfo，确保观众字幕/音轨菜单随新集刷新
      unawaited(_broadcastRoomInfo());
    }

    _rebuildGroups();
  }

  /// 播放中切换当前条目的媒体版本（仅非房间模式）：
  /// 记录当前进度与字幕/音轨选择 → 更新当前集版本 → 重载流并从原进度续播
  /// → 新版本轨按语言迁移后重新应用；暂停态切换后仍保持暂停。
  Future<void> _switchMediaSource(MediaSource source) async {
    if (widget.roomCode != null) return;
    final index = _currentEpisodeIndex;
    if (index < 0 || index >= _episodes.length) return;
    if (source.id == _activeMediaSourceId) return;

    // 切换前快照：进度 + 当前轨（供语言迁移）+ 播放态
    final posMs = _player.position;
    final wasPlaying = _player.state == AdapterPlaybackState.playing;
    final oldAudio = List<MediaStream>.of(_embyAudioStreams);
    final oldSubtitle = List<MediaStream>.of(_embySubtitleStreams);
    final activeAudioPos = _player.activeAudioTracks.isNotEmpty
        ? _player.activeAudioTracks.first
        : -1;
    final oldAudioIndex =
        (activeAudioPos >= 0 && activeAudioPos < oldAudio.length)
            ? oldAudio[activeAudioPos].index
            : null;
    final oldSubtitleIndex = _activeSubtitleIndex;

    // 更新当前集版本并记录生效版本
    setState(() {
      _episodes[index] = _episodes[index].copyWith(mediaSourceId: source.id);
      _activeMediaSourceId = source.id;
    });

    final requestId = ++_playRequestId;
    await _loadEpisodeStream(index, startMs: posMs);
    if (requestId != _playRequestId || !mounted) return;

    // 轨道语言迁移：新版本里找同语言轨，找到才应用
    final migrated = migrateTrackSelection(
      TrackSelection(
        audioIndex: oldAudioIndex,
        subtitleIndex: oldSubtitleIndex,
      ),
      oldAudio: oldAudio,
      newAudio: _embyAudioStreams,
      oldSubtitle: oldSubtitle,
      newSubtitle: _embySubtitleStreams,
    );
    if (migrated != null) {
      final audioPos =
          _embyAudioStreams.indexWhere((s) => s.index == migrated.audioIndex);
      if (migrated.audioIndex != null && audioPos >= 0) {
        _selectEmbyAudio(audioPos);
      }
      final subIndex = migrated.subtitleIndex;
      if (subIndex != null && subIndex >= 0) {
        final subPos =
            _embySubtitleStreams.indexWhere((s) => s.index == subIndex);
        if (subPos >= 0) _selectEmbySubtitle(subPos);
      }
    }

    // 暂停态切换后保持暂停（_loadStream 内部无条件起播）
    if (!wasPlaying && mounted) {
      _player.state = AdapterPlaybackState.paused;
      _syncPlayState();
      setState(() {});
    }

    _rebuildGroups();
  }

  // 删除剧集（sendRtm=true 时为房主操作，false 时为观众端本地删除）
  void _removeEpisode(int index, {bool sendRtm = true}) {
    if (index < 0 || index >= _episodes.length) return;
    if (sendRtm && !_isHost) return;

    final removedName = _episodes[index].name;
    _episodes.removeAt(index);

    if (_currentEpisodeIndex == index) {
      _currentEpisodeIndex = -1;
      _isPlayerReady = false;
      // 【606 真机回归：删除正在播放的资源后仍在播】
      // 旧实现只设 `_player.state = stopped`（该 setter 会调 player.stop()），
      // 但适配器的 500ms 轮询 `_applyPolledState` 里有
      // `if (_prepared && hasProgress) _setState(paused ? paused : playing)`
      // ——`_prepared` 从不重置、duration/position 仍在 → 下一轮立刻把状态
      // 改回 playing → player.play() → 画面继续播。
      // 必须真正卸载媒体（重置 _prepared 与进度字段）。
      //
      // 【680 真机回归：Win 房间删在播资源后 Qt 窗还在放】Qt 接管时真正的
      // 播放引擎是 Qt 进程里的 mpv，本页 `_player` 只是空闲引擎——只重置
      // `_player` 的话 Qt 窗会继续播放已删除的那一集。
      // 因此**两个引擎都要清**（各自幂等）。
      final p = _player;
      if (p is MpvPlayerAdapter) {
        unawaited(p.unloadMedia());
      } else {
        p.state = AdapterPlaybackState.stopped;
      }
      final qt = MpvSessionPlatform.activeQtAdapter;
      if (qt != null && !qt.isDisposed) {
        unawaited(qt.unloadMedia());
      }
      _syncPlayState();
    } else if (_currentEpisodeIndex > index) {
      _currentEpisodeIndex--;
    }

    _hasEpisodeList = _episodes.isNotEmpty;
    _addBroadcastMessage('已移除: $removedName');
    // 604：标记「用户主动删空」，允许推空列表（见 _resourceGroupsCleared）。
    _resourceGroupsCleared = true;
    setState(() {
      _rebuildGroups();
    });
    // 604：删除后立即推原生（否则列表要等下一次播放才刷新）。
    _syncNativePanelData();

    // 房主发送删除命令
    if (sendRtm && _rtmChannel != null) {
      ref.read(rtmServiceProvider).sendCommand(
            action: AppConstants.actionRemoveEpisode,
            episodeIndex: index,
          );
    }
  }

  void _handleAddResource(Map<String, dynamic> message) {
    _addResourceLocally(message);
  }

  void _addResourceLocally(Map<String, dynamic> data) {
    final isSeries = data['isSeries'] as bool? ?? false;
    final name = data['name'] as String? ?? '';
    final poster = data['poster'] as String? ?? '';
    final seriesName = data['seriesName'] as String? ?? '';
    final serverId = data['serverId'] as String?;

    if (isSeries) {
      final episodes = data['episodes'] as List<dynamic>?;
      if (episodes != null && episodes.isNotEmpty) {
        for (final ep in episodes) {
          if (ep is! Map<String, dynamic>) continue;
          final epMap = ep;
          _episodes.add(EpisodeInfo(
            id: epMap['id'] as String? ?? '',
            name: epMap['name'] as String? ?? '',
            season: epMap['season'] as int? ?? 0,
            number: epMap['number'] as int? ?? 0,
            poster: epMap['poster'] as String? ?? '',
            seriesName: seriesName,
            // 加入资源时逐集单选的版本
            mediaSourceId: epMap['mediaSourceId'] as String?,
            serverId: (epMap['serverId'] as String?) ?? serverId,
          ));
        }
        if (_seriesName.isEmpty) {
          _seriesName = seriesName;
        }
        _hasEpisodeList = true;
        _addBroadcastMessage('已添加: $name (${episodes.length}集)');
      }
    } else {
      final itemId = data['itemId'] as String?;
      if (itemId != null && itemId.isNotEmpty) {
        _episodes.add(EpisodeInfo(
          id: itemId,
          name: name,
          poster: poster,
          mediaSourceId: data['mediaSourceId'] as String?,
          serverId: serverId,
        ));
        _hasEpisodeList = true;
        _addBroadcastMessage('已添加: $name');
      }
    }
    setState(() {
      _rebuildGroups();
    });
    // 604：添加后立即推原生（否则原生资源列表要等下一次播放才刷新）。
    _syncNativePanelData();
    // 766：资源变化刷新系统 Now Playing 上/下集可用性。
    unawaited(_pushNowPlayingInfo());
  }

  /// 原生「聚合搜索加资源」入口（590）。
  ///
  /// 原生全屏 Dialog 内无法直接调 Flutter 路由，因此先关闭原生 UI、
  /// 回到 Flutter 播放页执行既有 `pushRoomResourceSearch` 流程，选完资源
  /// 后再由正常路径重开原生 UI。
  Future<void> _openRoomResourceSearchFromNative() async {
    final code = widget.roomCode;
    if (code == null || !mounted) return;
    final mpv = _player;
    // 603：改为 suspend（只隐藏，不销毁）——搜索页返回后 resume 即恢复，
    // 零黑屏。旧实现 closeNativeUi + reopenNativeUi 要重建窗口并重新绑定
    // surface，有「两个 SurfaceView 抢绑定」风险（597 曾为此加 250ms 等待）。
    if (mpv is MpvPlayerAdapter && mpv.nativeUiActive.value) {
      await mpv.suspendNativeUi();
    }
    if (!mounted) return;
    // 813：Qt 让位（与面板入口同款——678 漏网补全）+ 点击即醒。
    _wakeOnTap('搜索');
    _logClickToShow('搜索');
    final qtSuspendedFuture = _suspendQtForDialog();
    final resourceData = await pushRoomResourceSearch(context, roomCode: code);
    await _resumeQtAfterDialog(await qtSuspendedFuture);
    if (!mounted) return;
    if (resourceData != null) {
      _addResourceLocally(resourceData);
      _sendAddResourceRTM(resourceData);
    }
    // 回播放页后按当前内核同步面板数据。
    _syncNativePanelData();
    // 603：恢复被 suspend 隐藏的原生窗口（session 未销毁 → 零黑屏）。
    final resume = _player;
    if (resume is MpvPlayerAdapter && !_disposed) {
      try {
        await resume.resumeNativeUi();
      } catch (e) {
        LogService().log('mpv', '搜索返回恢复原生 UI 失败: $e');
      }
    }
  }

  void _sendAddResourceRTM(Map<String, dynamic> data) {
    if (_rtmChannel == null) return;
    final rtmService = ref.read(rtmServiceProvider);
    final isSeries = data['isSeries'] as bool? ?? false;
    rtmService.sendAddResource(
      itemId: data['itemId'] as String? ?? '',
      name: data['name'] as String? ?? '',
      poster: data['poster'] as String? ?? '',
      isSeries: isSeries,
      seriesName: data['seriesName'] as String? ?? '',
      episodes:
          isSeries ? (data['episodes'] as List<Map<String, dynamic>>?) : null,
      serverId: data['serverId'] as String?,
    );
  }

  // 复制房间码
  Future<void> _copyRoomCode() async {
    final roomCode = widget.roomCode;
    if (roomCode == null) return;
    await Clipboard.setData(ClipboardData(text: roomCode));
    if (mounted) showAppToast(context, '已复制房间码');
  }

  /// 保存二维码到相册（590）。
  ///
  /// [bytes] 由 [RoomShareDialog] 自己截图后传入（弹窗自持 RepaintBoundary
  /// 的 GlobalKey，调用方不再依赖外部 key 的时序）。
  ///
  /// 旧实现直写 `/storage/emulated/0/DCIM/Himi`：Android 10+ 分区存储抛
  /// `PathAccessException: errno = 13`（真机「保存二维码失败」）；鸿蒙同样
  /// 报权限错误。现统一走 [QrExportService] 的四端实现。
  Future<void> _saveQrToGallery(Uint8List? bytes) async {
    if (bytes == null) {
      if (mounted) showAppToast(context, '二维码生成失败，请重试');
      return;
    }
    if (!mounted) return;
    final result = await QrExportService.save(
      bytes,
      fileName: 'himi_qr',
      subDir: 'Himi',
    );
    if (!mounted) return;
    switch (result) {
      case QrExportResult.ok:
        showAppToast(context, '已保存到相册');
      case QrExportResult.cancelled:
        break; // 用户主动取消，不提示
      case QrExportResult.unsupported:
        showAppToast(context, '当前平台暂不支持保存到相册');
      case QrExportResult.failed:
        showAppToast(context, '保存失败，请重试');
    }
  }

  /// 分享二维码（590）：统一走 [QrExportService]（Windows 走剪贴板）。
  Future<void> _shareQrImage(Uint8List? bytes) async {
    if (bytes == null) {
      if (mounted) showAppToast(context, '二维码生成失败，请重试');
      return;
    }
    if (!mounted) return;
    final result = await QrExportService.share(
      bytes,
      fileName: 'himi_qr',
      subject: 'HIMI 房间二维码',
      text: '来一起看电影吧！用 HIMI 扫描二维码加入房间',
    );
    if (!mounted) return;
    switch (result) {
      case QrExportResult.ok:
        if (Platform.isWindows) {
          showAppToast(context, '二维码图片已复制，可直接粘贴');
        }
      case QrExportResult.cancelled:
        break;
      case QrExportResult.unsupported:
        showAppToast(context, '当前平台暂不支持分享');
      case QrExportResult.failed:
        showAppToast(context, '分享失败，请重试');
    }
  }

  /// 弹 Flutter 对话框前隐藏原生窗口（604）。
  ///
  /// 【604 真机回归：分享面板被原生层遮挡】原生播放窗口（鸿蒙子窗口 /
  /// 安卓 Dialog）的 z-order 在 Flutter 页面**之上**——不隐藏会完全盖住
  /// `showDialog`。与 603 的离房确认/资源搜索同一修法。
  ///
  /// 返回是否真的隐藏了（供 [_resumeNativeUiAfterDialog] 判断）。
  Future<bool> _suspendNativeUiForDialog() async {
    final mpv = _player;
    if (mpv is! MpvPlayerAdapter || !mpv.nativeUiActive.value) return false;
    try {
      await mpv.suspendNativeUi();
      return true;
    } catch (e) {
      LogService().log('mpv', '隐藏原生 UI 失败: $e');
      return false;
    }
  }

  /// 对话框关闭后恢复原生窗口（604；session 未销毁 → 零黑屏）。
  Future<void> _resumeNativeUiAfterDialog(bool suspended) async {
    if (!suspended || !mounted || _disposed) return;
    final mpv = _player;
    if (mpv is! MpvPlayerAdapter) return;
    try {
      await mpv.resumeNativeUi();
    } catch (e) {
      LogService().log('mpv', '恢复原生 UI 失败: $e');
    }
  }

  Future<void> _showShareRoomDialog() async {
    final roomCode = widget.roomCode;
    if (_shareDialogOpen || roomCode == null) return;
    _shareDialogOpen = true;
    // 813：点击即醒 +「点击→弹窗首帧」打点（803 已并行让位，这里补
    // 帧饿死场景：弹窗也要等出帧才画）。
    _wakeOnTap('分享');
    _logClickToShow('分享');
    // 604：先隐藏原生窗口，否则分享面板被它完全盖住。
    // 678：Qt 房间模式下「原生窗口」是独立的 Qt 播放窗——把它暂时
    // 置底/失焦，否则 Flutter 弹窗会被它盖住（真机：点分享没反应）。
    // 803：**先弹窗、让位并行**——旧实现串行 await 两次「让位」IPC 之后
    // 才 showDialog（真机「点分享要等一会儿」的一半）。让位命令在函数体内
    // 同步发出（`setWindowVisible` 是 fire-and-forget），不会漏。
    final suspendedFuture = _suspendNativeUiForDialog();
    final qtSuspendedFuture = _suspendQtForDialog();
    if (!mounted) {
      _shareDialogOpen = false;
      await _resumeNativeUiAfterDialog(await suspendedFuture);
      await _resumeQtAfterDialog(await qtSuspendedFuture);
      return;
    }
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => RoomShareDialog(
          roomCode: roomCode,
          onShareQr: _shareQrImage,
          onSaveQr: _saveQrToGallery,
          onCopyCode: _copyRoomCode,
        ),
      );
    } finally {
      _shareDialogOpen = false;
      await _resumeNativeUiAfterDialog(await suspendedFuture);
      await _resumeQtAfterDialog(await qtSuspendedFuture);
    }
  }

  /// 678：房间弹窗期间把 Qt 播放窗让位。
  ///
  /// Qt 播放窗是**顶层窗口**，z-order 高于 Flutter 主窗 —— 不处理的话
  /// 分享/搜索/确认框全被它盖住（真机「点分享没反应」）。
  /// 用全屏时的「最小化到任务栏」不可取（视频会黑），改为 `hide` +
  /// 弹窗关闭后 `show` + 重新置前。
  Future<bool> _suspendQtForDialog() async {
    if (widget.roomCode == null) return false;
    final qt = MpvSessionPlatform.activeQtAdapter;
    if (qt == null || !qt.isAlive) return false;
    try {
      qt.setWindowVisible(false);
      return true;
    } catch (e) {
      LogService().log('Room', 'Qt 让位失败: $e');
      return false;
    }
  }

  /// 678：弹窗关闭后恢复 Qt 播放窗。
  Future<void> _resumeQtAfterDialog(bool suspended) async {
    if (!suspended) return;
    final qt = MpvSessionPlatform.activeQtAdapter;
    if (qt == null || !qt.isAlive) return;
    try {
      qt.setWindowVisible(true);
      qt.focus();
    } catch (e) {
      LogService().log('Room', 'Qt 恢复失败: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 退后台/失去焦点：抢在可能被系统回收前上报一次进度
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(_reportProgress());
    }
    // 熄屏/切后台（同一条事件链）：记录状态，回前台时统一恢复视频输出。
    // 实测（himi_logs）：纹理档在后台后 mdk 原生管线停死，仅换纹理无法
    // 重启，回前台须按当前进度重载当前流（SurfaceView 档由 platform view 自愈）。
    if (PlayerLifecyclePolicy.enterBackground(state)) {
      if (!_appBackgrounded) {
        _appBackgrounded = true;
        _wasPlayingBeforeBackground =
            _isPlayerReady && _player.state == AdapterPlaybackState.playing;
        LogService().log('Player',
            '进入后台/熄屏: output=${_effectiveVideoOutput()} wasPlaying=$_wasPlayingBeforeBackground');
      }
    } else if (state == AppLifecycleState.resumed && _appBackgrounded) {
      _appBackgrounded = false;
      unawaited(_recoverVideoAfterResume());
    }
  }

  /// 回前台/亮屏后恢复视频输出：
  /// - 纹理/直通档：mdk 的解码/渲染管线在后台停死，按当前进度**重载当前
  ///   流**重建整条管线（复用已验证可用的加载路径）；
  /// - SurfaceView 档：platform view 自行重绑，不处理；
  /// - 按熄屏前状态还原：在播则播、暂停则回到暂停帧。
  Future<void> _recoverVideoAfterResume() async {
    if (!mounted || _recoveringVideo) return;
    if (!_isPlayerReady) return;
    final action = PlayerLifecyclePolicy.resumeAction(_effectiveVideoOutput());
    if (action != PlayerResumeAction.reprime) return;
    if (_currentPlayUrl.isEmpty) return;
    _recoveringVideo = true;
    final posMs = _position.inMilliseconds;
    final wasPlaying = _wasPlayingBeforeBackground;
    try {
      LogService()
          .log('Player', '回前台重载当前流恢复管线: pos=$posMs wasPlaying=$wasPlaying');
      // 房间观众：走同步播放重载（内部自行起播/seek）
      if (widget.roomCode != null && !_isHost) {
        _playFromUrl(
          playUrl: _currentPlayUrl,
          token: _currentToken,
          position: posMs / 1000.0,
          epIndex: _currentEpisodeIndex >= 0 ? _currentEpisodeIndex : null,
        );
        return;
      }
      // 单人 / 房主：走已验证的加载路径（重载会重新起播）
      if (_hasEpisodeList && _currentEpisodeIndex >= 0) {
        await _loadEpisodeStream(_currentEpisodeIndex, startMs: posMs);
      } else {
        await _loadStream(startMs: posMs);
      }
      if (!mounted) return;
      // 暂停态：重载默认会起播，需还原暂停。载入时的 keyFrame seek 已把
      // 画面定位到原进度，直接暂停即可——不再做 AnyFrame 精确 seek /
      // renderVideo（那会让 mdk 停在「暂停但仍在 seek/decode」的半死状态，
      // 导致之后点播放无响应）。
      if (!wasPlaying) {
        _player.state = AdapterPlaybackState.paused;
        _position = Duration(milliseconds: posMs);
        _positionNotifier.value = _position;
        _syncPlayState();
        // 管线刚重建，标记「恢复播放前先 seek 兜底」
        _pendingResumeSeek = true;
      }
    } catch (e) {
      LogService().log('Player', '回前台重载恢复失败: $e');
    } finally {
      _recoveringVideo = false;
    }
  }

  @override
  void dispose() {
    // 826：播放结束——关闭多线程代理的全部长连接。
    LocalMediaProxy.instance.releaseAllMultiConnections();
    // 818：流打开失败看门狗（页面销毁后不得再弹提示/回退路由）。
    _streamOpenWatchdogTimer?.cancel();
    _streamOpenWatchdogTimer = null;
    _roomFrameHeartbeat?.cancel();
    _roomFrameHeartbeat = null;
    final jank = _roomJankTimings;
    if (jank != null) {
      WidgetsBinding.instance.removeTimingsCallback(jank);
      _roomJankTimings = null;
      _roomJankUntil = null;
    }
    // 695：注销全局键桥（只清自己注册的，防误清新页面的注册）。
    if (identical(PlayerHotkeyBridge.togglePlayPause, _handleHotkeyTogglePlayPause)) {
      PlayerHotkeyBridge.togglePlayPause = null;
    }
    PlayerHotkeyBridge.isWindowFullscreen = null;
    PlayerHotkeyBridge.exitWindowFullscreen = null;
    // 698 N12-A：注销 TV 遥控全局兜底。
    HardwareKeyboard.instance.removeHandler(_tvGlobalKeyGuard);
    // 640：RTM 清理参数必须在 dispose **开头**捕获——此时 `ref` 仍有效。
    //
    // 真机回归「观众退房后房主人数完全不变」：旧实现在 dispose 末尾的
    // `unawaited` 闭包里 `ref.read(rtmServiceProvider)`，组件销毁后该
    // 调用可能抛异常 → `leave` 消息根本没发出去 → 房主永远收不到离开。
    RtmService? rtmForLeave;
    String? channelForLeave;
    final nameForLeave = _audienceName;
    if (widget.roomCode != null) {
      try {
        rtmForLeave = ref.read(rtmServiceProvider);
        channelForLeave = _rtmChannel;
      } catch (_) {}
    }
    _disposed = true;
    // 669 B4：预启动的 Qt 进程没等到交接就被退出（返回/中断）——
    // 关掉「等待连接」孤儿窗口。已交接的进程归 QtPlayerSession 管。
    if (_qtUiHidden && !_qtHandedOver) {
      unawaited(MpvSessionPlatform.closeQtPlayer());
    }
    // 捕获当前适配器：延迟释放期间若引擎字段被替换，也不能释放错对象。
    final player = _player;
    // 原生 UI 桥先拆除（监听器随适配器销毁；dispose 内部会关原生宿主）。
    _detachNativeUiBridge(player);
    // 先停止播放器，确保音频立即停止；适配器内部会忽略已销毁后的写入。
    try {
      player.state = AdapterPlaybackState.stopped;
    } catch (_) {}

    _positionTimer?.cancel();
    _diagnosticTimer?.cancel();
    _sampleTimer?.cancel();
    _danmakuRetryTimer?.cancel();
    // 699：EOF 防抖定时器清理（防泄漏）
    _eofDebounceTimer?.cancel();
    _dvFelRetryTimer?.cancel();
    // 同线路重载清理（v1.1.245）：取消 pending 定时器防泄漏
    _streamReload.cancelPending();
    _cancelStallWatchdog();
    FocusManager.instance.removeListener(_onPrimaryFocusChanged);
    _autoHide.dispose();
    // 兜底上报：异常 pop/系统 kill 未走 onConfirm 时，尽力补一次「停止」。
    //
    // 694：位置必须走 `_reportPosition`（Qt 真实位置 → 最后已知位置）。
    // 旧实现 `_player.position` 在 Windows Qt 模式是**空闲引擎恒 0**——
    // reportPlaybackStopped(0) 把服务器续播清零（真机回归「单人关 Qt 窗
    // 历史进度归零」）。≤0 时宁可不报（Emby 会话超时会保持旧进度）。
    final reportSvc = _reportService;
    final reportId = _reportItemId;
    if (_shouldReportPlayback &&
        _reportStarted &&
        reportSvc != null &&
        reportId != null) {
      final stopPos = _reportPosition;
      if (stopPos > 0) {
        reportSvc
            .reportPlaybackStopped(
              itemId: reportId,
              playSessionId: _playSessionId,
              mediaSourceId: _reportMediaSourceId,
              positionMs: stopPos,
            )
            .catchError((_) => false);
      }
    }
    _stopReportTimer();
    _speedMeter?.stop();
    _lockController.removeListener(_onLockStateChanged);
    _lockController.dispose();
    _hotkeyFocusNode.dispose();
    _controlsFocusNode.dispose();
    _playPauseFocusNode.dispose();
    _controlsRootFocusNode.dispose();
    _topBarRootFocusNode.dispose();
    _nextEpisodeFocusNode.dispose();
    _danmakuButtonFocusNode.dispose();
    _dmPanelController?.dispose();
    _subtitleButtonFocusNode.dispose();
    _audioButtonFocusNode.dispose();
    _speedButtonFocusNode.dispose();
    _episodeButtonFocusNode.dispose();
    _versionButtonFocusNode.dispose();
    _selectorFirstFocusNode.dispose();
    _selectorPanelRootFocusNode.dispose();
    _subtitleStyleButtonFocusNode.dispose();
    _kernelButtonFocusNode.dispose();
    _skipPromptFocusNode.dispose();
    _segmentMarkFirstFocusNode.dispose();
    _segmentMarkScopeNode.dispose();
    _subtitleDelayReloadTimer?.cancel();
    _subtitleStyleSaveTimer?.cancel();
    _audioFilterDeferTimer?.cancel();
    _subtitleStyleApplyTimer?.cancel();
    _heartbeatTimer?.cancel();
    _rateRestoreTimer?.cancel();
    _stopClockSync();
    _gestureHintTimer?.cancel();
    _gestureBarTimer?.cancel();
    _roomInfoTimeout?.cancel();
    _stopRoomInfoRequestRetry();
    _clearHostOfflineCheck();
    _stopStreamRetry();
    _countRetryScheduler.cancel();
    // 677：退房恢复主窗（并排摆位）——不能等到 Qt 窗关掉才恢复，
    // 否则用户在「已退房但 Qt 还在关」的窗口里看到面板窗只有 380 宽。
    unawaited(_exitRoomSplitLayout());
    // 681：摘掉面板窗 move/resize 监听
    _detachSplitWindowListener();
    // 679：释放关闭拦截（否则应用永远关不掉）+ 摘掉退出请求监听
    RoomExitRequest.seq.removeListener(_onRoomExitRequested);
    RoomExitRequest.detach();
    // 781：只清**自己注册的**钩子（== 比对）——即使页面被意外重建，
    // 旧 State 的 dispose 也拆不掉新 State 刚注册的拦截（真因之一：
    // 翻转重建时旧 dispose 把新 State 的 onCloseTap/preventClose 全擦了）。
    if (WindowControls.onCloseTap == RoomExitRequest.request) {
      WindowControls.onCloseTap = null;
    }
    unawaited(_releasePreventClose());
    _rtmSubscription?.cancel();
    _presenceSubscription?.cancel();
    _tracksSubscription?.cancel();
    _accelSub?.cancel();
    _stateSub?.cancel();
    _statusSub?.cancel();
    _eventSub?.cancel();
    // 648：取消原生窗口事件订阅（独立窗口模式的按键/关闭转发）。
    _hostEventSub?.cancel();
    try {
      _broadcastScrollController.dispose();
    } catch (_) {}

    // 关闭深度诊断日志，避免全局 handler 泄漏
    if (_deepLogActive) {
      _deepLogActive = false;
      _stopDeepDiagnostics();
    }

    // 作废进行中的换源音量渐变，避免 dispose 续体继续写音量
    _fader.cancel();

    // 释放 ValueNotifier（包 try-catch 确保后续代码执行）
    try {
      _positionNotifier.dispose();
    } catch (_) {}
    try {
      _durationNotifier.dispose();
    } catch (_) {}
    try {
      _brightnessNotifier.dispose();
    } catch (_) {}
    try {
      _volumeNotifier.dispose();
    } catch (_) {}
    try {
      _isPlayingNotifier.dispose();
    } catch (_) {}
    try {
      _broadcastVersion.dispose();
    } catch (_) {}
    try {
      _syncEventsVersion.dispose();
    } catch (_) {}
    try {
      _showBrightnessBarNotifier.dispose();
    } catch (_) {}
    try {
      _showVolumeBarNotifier.dispose();
    } catch (_) {}

    // 恢复屏幕亮度
    try {
      ScreenBrightness().resetApplicationScreenBrightness();
    } catch (_) {}

    // 离开播放器时退出窗口全屏，回到普通窗口
    if (_isWindowFullscreen) {
      _isWindowFullscreen = false;
      // 【658 真机回归：关闭播放器后 Flutter UI 变成手机布局】
      //
      // `window_manager.setFullScreen(false)` 会恢复到「进入全屏前的
      // 窗口 bounds」。若那时窗口已被缩小（比如用户手动拖过、或
      // Qt 播放器窗口抢占导致系统缩小），退出后就会落在 < 1000px
      // 的宽度 → 触发 `kShellDesktopBreakpoint` 的手机布局（底部胶囊
      // 导航代替侧边栏）。
      //
      // 这里在退出全屏后补一次「保证不小于桌面断点」，让主界面始终
      // 是桌面布局。桌面端最小可用宽度按断点留 100px 余量。
      unawaited(() async {
        await _windowFullscreenService.setFullScreen(false);
        try {
          final size = await windowManager.getSize();
          if (size.width < kShellDesktopBreakpoint + 100) {
            await windowManager.setSize(Size(
              kShellDesktopBreakpoint + 100,
              size.height < 700 ? 700 : size.height,
            ));
          }
        } catch (_) {}
      }());
    }

    // 释放锁屏保持
    try {
      WakelockPlus.disable();
    } catch (_) {}

    // 清理 RTM（用 dispose 开头捕获的引用，不再读 ref）
    final rtmLeave = rtmForLeave;
    final channelLeave = channelForLeave;
    if (rtmLeave != null) {
      if (channelLeave != null) {
        // 637：**先广播 leave 再退订/登出**。
        //
        // 旧实现只 unsubscribe + logout，房主只能靠 Presence 的
        // remoteLeaveChannel 感知；而退订后立即登出，事件常常来不及
        // 投递 → 房主在线人数不减（真机回归）。
        // dispose 是同步方法，故用 unawaited 串行：leave → 等 300ms
        // （RTM 无 ACK，留投递时间）→ unsubscribe → logout。
        unawaited(() async {
          try {
            await rtmLeave.sendJoinLeave(
              action: 'leave',
              userName: nameForLeave ?? '观众',
            );
            await Future<void>.delayed(const Duration(milliseconds: 300));
            await rtmLeave.unsubscribe(channelLeave);
            await rtmLeave.logout();
          } catch (_) {}
        }());
      } else {
        unawaited(rtmLeave.logout());
      }
    }

    // 765：退出**强制回竖屏**（此前宽容三方向列表无强制力——Android 锁
    // 转屏/iOS 全停在横屏，「退出播放器不回竖屏」真因）。
    // 809：**只作用于手机形态**——TV 版退出被转竖（真机回归：TV 系统会
    // 执行 portraitUp 请求）。tvMode 读取失败时回退旧行为（恢复竖屏）。
    var restorePortrait = true;
    try {
      restorePortrait = PlayerPlatform.shouldRestorePortraitAfterPlayer(
        tvMode: ref.read(settingsProvider.select((s) => s.tvMode)),
      );
    } catch (_) {}
    if (restorePortrait) {
      restorePortraitAfterPlayer();
    }
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

    WidgetsBinding.instance.removeObserver(this);
    // 延迟释放 native player（v1.1.69）：state=stopped 已在 dispose 开头
    // 同步执行（音频立即停）；fvp dispose 内部 updateTexture(width:-1)
    // 会触发 ReleaseRT，与 platform view 销毁时序的 surfaceDestroyed
    // 并发是「返回播放页闪退回桌面」的主嫌。错开 150ms 让 surface 先
    // 释放；随后由适配器等待进行中的 prepare/updateTexture 落定再 delete
    // （加载中返回时 prepare 可能仍在原生线程运行）。
    //
    // 643：用 try/finally 保证 super.dispose() 一定执行。
    // 路由异常（如 go_router `Future already completed`）若在此抛出，
    // 旧实现会让 widget 树永不卸载 → 纹理/原生资源泄漏 → 后续崩溃。
    try {
      unawaited(_disposePlayerAfterDelay(player));
    } finally {
      super.dispose();
    }
  }

  /// 安全退出播放页（643）。
  ///
  /// 顺序：**先卸视频层 → 等纹理释放落定 → 再 pop**。
  ///
  /// 直接 `Navigator.pop` 会让 `PlayerScreen.dispose()` 与路由出栈并发：
  /// widget 树先卸载（`Texture` 随树移除），适配器的纹理注销后到 →
  /// `flutter_windows.dll` 访问违例（0xc0000005 @ 0x1551f）。
  /// 三个引擎偏移一致证明与播放器无关，是公共时序问题。
  ///
  /// [popUntilFirst] 为 true 时用 `popUntil((r) => r.isFirst)`
  /// （房间解散场景需要一次退回根路由）。
  /// 706：CRT 关机动画播放中（点返回后先播完再 pop）。
  bool _crtClosing = false;

  /// 806：隐身播放页被返回（ESC/系统返回）——连弹「播放页 + 详情页」两层。
  ///
  /// 与详情页返回键（798 `_handleDetailBack`）同语义：用户在 Flutter 窗
  /// 看到的是详情页，一次返回就应回到它的上一层（通常首页）。Qt 播放窗
  /// 不跟着关（会话已交接，见 `dispose` 里的 `_qtHandedOver` 判定）。
  void _popPastHiddenPlayer() {
    if (!mounted || _disposed) return;
    final nav = Navigator.of(context);
    if (!nav.canPop()) return;
    nav.pop(); // 隐身播放页
    if (nav.canPop()) {
      nav.pop(); // 详情页 → 上一级
    }
  }

  Future<void> _safePopPlayerPage({bool popUntilFirst = false}) async {
    if (!mounted) return;
    // 649：退出前先复位全局标志，避免详情页误判「窗口还开着」。
    try {
      final notifier = ref.read(nativePlayerActiveProvider.notifier);
      if (notifier.state) notifier.state = false;
    } catch (_) {}
    // 698 N80：退出时清空「当前播放资源」——否则停止后详情页仍置灰。
    try {
      ref.read(currentPlayingItemIdProvider.notifier).state = null;
    } catch (_) {}
    if (!_videoLayerDetached) {
      setState(() => _videoLayerDetached = true);
      // 等一帧：让 Texture/Video widget 真正 dispose，触发引擎释放纹理。
      await WidgetsBinding.instance.endOfFrame;
      // 再给引擎 50ms 落定（Windows D3D 纹理释放是异步的）。
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (!mounted) return;
    // 706：CRT 关机——先播 380ms「压扁→聚线→收灭」，播完再 pop
    //（用户拍板「等播完再 pop」）。减少动画时降级为淡入时长。
    if (!_crtClosing) {
      setState(() => _crtClosing = true);
      final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      await Future<void>.delayed(
        reduce ? CrtTransition.reducedDuration : CrtTransition.closeDuration,
      );
      if (!mounted) return;
    }
    if (popUntilFirst) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      Navigator.pop(context);
    }
    // 698 N76：单人模式 Qt 窗接管后（`forceForeground()` 恒在最前）主窗
    // 一直被压在后面，用户「无法操作 Flutter 窗换资源」。这里在回到详情页
    // 后把主窗抬回前台——Qt 继续在后台播放，想看画面点任务栏（680 两窗
    // 都有任务栏项）或播放窗即可。
    //
    // 【为什么只单人】房间并排两窗本就同层联动；多余抬升会破坏面板摆位。
    if (widget.roomCode == null &&
        defaultTargetPlatform == TargetPlatform.windows) {
      try {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await windowManager.show();   // 兜底：隐藏/最小化也能恢复
        // 698 N77：`show()` 对已可见窗不抬 z-order（window_manager 0.5.2
        // 只在「隐藏→显示」时 SetWindowPos(HWND_TOP)），主窗仍被 Qt 透明
        // 控件层压在下面吞点击/触发系统 beep。`focus()` 无条件
        // SetWindowPos(HWND_TOP)，把主窗真正抬到控件层之上。
        await windowManager.focus();
        LogService().log('Player', '单人：主窗 focus 抬前（Qt 后台播放）');
      } catch (e) {
        LogService().log('Player', '单人返回主窗抬升失败: $e');
      }
    }
  }

  Future<void> _disposePlayerAfterDelay(PlayerAdapter player) async {
    if (_playerDisposeStarted) return;
    _playerDisposeStarted = true;
    try {
      // 643：Windows **所有引擎都不延迟**。
      //
      // 639 只让 MPV 不延迟，MDK 仍等 150ms——反而更危险：widget 树早已
      // 卸载（纹理随树释放），150ms 后才注销纹理 → 撞上已释放的资源。
      // 时序现在统一由 `_safePopPlayerPage` 保证（先卸视频层、等落定、再 pop），
      // 此处无需再额外等待。
      if (defaultTargetPlatform != TargetPlatform.windows) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      final disposable = player is AsyncDisposablePlayer
          ? player as AsyncDisposablePlayer
          : null;
      if (disposable != null) {
        await disposable.disposeAsync().timeout(const Duration(seconds: 5));
      } else {
        player.dispose();
      }
    } catch (_) {}
  }

  bool get _canControlPlayback {
    if (widget.roomCode == null) return true;
    return _isHost;
  }

  /// 677：房间同步要读的**真实播放引擎**。
  ///
  /// 【为什么需要】Qt 接管后 mpv 在 Qt 进程，本页的 `_player` 是一台
  /// **从未起播**的空闲引擎（`prepare()` 在 Qt 接管分支被跳过）。房间
  /// 的心跳、广播、纠偏如果继续读 `_player`：
  ///   - 房主心跳恒定 `position=0 / playing=false` → 观众永远停在开头
  ///   - 观众纠偏 `seek`/`playbackRate` 写到空闲引擎 → Qt 画面纹丝不动
  ///
  /// 因此房间路径统一走这个门面：Qt 存活用 Qt，否则回退本页引擎
  /// （646 路径/非 Qt 环境行为完全不变）。
  PlayerAdapter get _roomEngine {
    if (defaultTargetPlatform == TargetPlatform.windows) {
      final qt = MpvSessionPlatform.activeQtAdapter;
      if (qt != null && qt.isAlive) return qt;
    }
    return _player;
  }

  /// 677：房间同步是否走 Qt（面板态/摆位/权限注入的统一判据）。
  bool get _roomQtActive {
    if (defaultTargetPlatform != TargetPlatform.windows) return false;
    final qt = MpvSessionPlatform.activeQtAdapter;
    return qt != null && qt.isAlive;
  }

  /// 677：房间面板态——Windows + 房间 + Qt 已接管。
  ///
  /// 此态下本页**全窗渲染房间面板**（不渲染视频区），Qt 窗只播视频。
  bool get _roomPanelMode =>
      widget.roomCode != null &&
      defaultTargetPlatform == TargetPlatform.windows &&
      // 680：解散流程中也保持面板态（Qt 已关，但仍要显示「房间已解散」）
      (_roomDestroying || _roomQtActive);

  /// 677：房间面板态的全窗版式。
  ///
  /// 复用既有 `_buildResourcePanel()`（房间头部 + 资源分组 + 播报板，
  /// 数据源 `_resourceGroups` / `_onlineUserCount` / `_broadcastMessages`
  /// 早就在本页维护）。区别只是：
  ///   - 不再 `Row(video, panel)` 分栏，面板独占全窗
  ///   - 实底玻璃背景（`opaque:false` 路由会让详情页透出，必须自带底）
  Widget _buildRoomPanelOnly() {
    return TvBackConfirm(
      enabled: ref.watch(settingsProvider.select((s) => s.tvMode)),
      onBack: () => false,
      onConfirm: () async {
        await _reportStopped();
        final shouldPop = await _confirmLeaveRoom();
        if (shouldPop) await _safePopPlayerPage();
      },
      child: Scaffold(
        // 679：液态玻璃面板——底层透明，改用「近黑渐变 + 光斑」做折射源。
        //
        // 【为什么不能全透明】路由 `opaque: false` 会让详情页透出，
        // 而玻璃需要稳定的深色背景才「透得有层次」（否则文字压在杂乱
        // 内容上不可读）。用户要求「黑底磨砂感、不要太重、有点透」。
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            // ① 近黑渐变底（磨砂感的「底」，不是死黑）
            const Positioned.fill(child: _RoomPanelBackdrop()),
            // ② 极淡光斑（玻璃折射它们才有层次；透明度 4~6%）
            const Positioned(
              top: -90,
              right: -70,
              child: _GlowOrb(size: 280, color: Color(0x146366F1)),
            ),
            const Positioned(
              bottom: 30,
              left: -90,
              child: _GlowOrb(size: 240, color: Color(0x0F8B5CF6)),
            ),
            // ③ 玻璃面板内容
            SafeArea(child: _buildResourcePanel()),
          ],
        ),
      ),
    );
  }

  /// 手机版长按临时倍速是否可用：仅手机、非 TV、未锁定、可控、无面板打开。
  bool get _speedBoostGestureEnabled {
    if (!PlayerPlatform.mediaLongPressSpeedBoost) return false;
    if (_lockController.locked || !_canControlPlayback) return false;
    if (ref.read(settingsProvider).tvMode) return false;
    if (_showSubtitleMenu ||
        _showAudioMenu ||
        _showKernelMenu ||
        _showSpeedMenu ||
        _showSubtitleStyleMenu ||
        _showEpisodeMenu ||
        _showVersionMenu ||
        _showDecodeModeMenu ||
        _showBrightnessBarNotifier.value ||
        _showVolumeBarNotifier.value) {
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    // 视频输出档位（设置页/TV 底部弹窗）变化时即时应用：
    // 切纹理/直通档 → 按 tunnel 参数重建纹理；切 SurfaceView 档 →
    // 释放纹理并由 _buildVideoArea 分支重建 platform view。
    ref.listen(settingsProvider.select((s) => s.videoOutput), (prev, next) {
      if (prev != next) {
        _applyVideoOutputMode();
      }
    });
    // 设置变化（TV 模式/玻璃/网速/时钟/解码/弹幕/片头片尾/调试）→ 重推
    // 原生控制层数据。原生 UI 未激活时 _syncNativePanelData 直接返回。
    ref.listen(settingsProvider, (prev, next) {
      if (identical(prev, next)) return;
      _syncNativePanelData();
    });
    // 649：Windows 原生独立窗口接管时，Flutter 播放页不渲染任何可见内容
    //（详情页在下方透出），但 State 保留在路由栈里，业务逻辑（房间同步/
    // 弹幕加载/进度上报/选集/音轨/字幕）继续运行。
    //
    // 必须放在所有 ref.watch / ref.listen 之后——否则会跳过设置监听。
    if (_nativeUiActive && defaultTargetPlatform == TargetPlatform.windows) {
      return const SizedBox.shrink();
    }
    // 669 B3：Qt 模式起播**不露 Flutter 播放页**——起播直接弹 Qt 窗口，
    // 加载在 Qt 窗口内完成；本页首帧即退场（详情页在下方透出）。
    // 任何失败路径走 [_abandonQtTakeover] 恢复本页 UI（回退兜底）。
    if (_qtUiHidden) {
      // 806：**ESC 一次退到上层（首页）**，且 **Qt 播放窗不关**。
      //
      // 隐身播放页是零尺寸透明路由，用户在 Flutter 窗看到的其实是下方
      // 详情页；旧行为 ESC 只弹掉这层「看不见的页」，要按两次才回首页。
      // 这里拦截 maybePop（全局 ESC 走 `routerKey.maybePop()`），按详情页
      // 返回键（798）同语义连弹两层；Qt 会话已交接（`_qtHandedOver`），
      // dispose 不会关闭播放窗 → 回首页后播放继续、可随时换片源。
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          _popPastHiddenPlayer();
        },
        child: const SizedBox.shrink(),
      );
    }
    // 677：房间模式 + Qt 接管 → 本页全窗渲染**房间面板**（房间头部 +
    // 资源列表 + 播报板），视频区不渲染（视频在 Qt 窗）。
    //
    // 【为什么不走 _qtUiHidden】房间模式需要面板常显，不能隐身。
    // 【为什么必须排在 _qtUiHidden 之后】单人 Qt 仍然要隐身。
    if (_roomPanelMode) {
      return _buildRoomPanelOnly();
    }
    return TvBackConfirm(
      // TV：首按提示、2 秒窗口内第二按才确认退出；非 TV 直接确认（现状）
      enabled: ref.watch(settingsProvider.select((s) => s.tvMode)),
      // 选择器/标记面板打开时：返回键收起面板并把焦点还给来源控件，不退出播放器
      onBack: () {
        if (_showSegmentMarkPanel) {
          _closeSegmentMarkPanel();
          return true;
        }
        if (_showSubtitleMenu ||
            _showAudioMenu ||
            _showKernelMenu ||
            _showSpeedMenu ||
            _showSubtitleStyleMenu ||
            _showEpisodeMenu ||
            _showVersionMenu) {
          _closeSelectorPanel();
          _resetHideTimer();
          return true;
        }
        return false;
      },
      onConfirm: () async {
        // 退出前按「停止」上报（带最终位置）→ 服务器写入续播/自动已观看
        await _reportStopped();
        final shouldPop = await _confirmLeaveRoom();
        // 643：走安全退出（先卸视频层 → 等纹理释放 → 再 pop）。
        if (shouldPop) await _safePopPlayerPage();
      },
      child: PlayerHotkey(
        // 698 N12-B：遥控回调全走防逃逸护栏（异常落 FATAL 不闪退）。
        onTogglePlayPause: () =>
            _guardedRun('播放暂停', _handleHotkeyTogglePlayPause),
        onEscape: _isWindowFullscreen
            ? () => _guardedRun('退全屏', _exitWindowFullscreen)
            : null,
        tvMode: ref.watch(settingsProvider.select((s) => s.tvMode)),
        controlsVisible: _showControls,
        onSeekRelative: (deltaMs) =>
            _guardedRun('快进退', () => _seekRelative(deltaMs)),
        onVolumeDelta: (delta) =>
            _guardedRun('音量', () => _handleHotkeyVolumeDelta(delta)),
        onShowControls: () => _guardedRun('唤出控件', _showControlsForTv),
        focusNode: _hotkeyFocusNode,
        seekFocusNode: _controlsFocusNode,
        playPauseFocusNode: _playPauseFocusNode,
        // 左右组跨界定向：满宽 Spacer 使几何导航跳回上方滑杆
        hopRight: (
          from: (_hasEpisodeList && _totalEpisodeCount > 1)
              ? _nextEpisodeFocusNode
              : _playPauseFocusNode,
          to: _danmakuButtonFocusNode,
        ),
        hopLeft: (
          from: _danmakuButtonFocusNode,
          to: (_hasEpisodeList && _totalEpisodeCount > 1)
              ? _nextEpisodeFocusNode
              : _playPauseFocusNode,
        ),
        // 9-动效：播放器入场「淡入」（706 去缩放；766 路由进场也是淡入——
        // CRT 老电视特效收敛为只在退出播放器用）
        child: Stack(
          fit: StackFit.expand,
          children: [
            PlayerEntranceTransition(
              tvMode: ref.watch(settingsProvider.select((s) => s.tvMode)),
              child: Scaffold(
                // 694：不透明黑底。旧 transparent（Windows 649「详情页透出」语义）
                // 在安卓原生接管瞬间/视频边距处透出下层详情页——「进播放器→跳
                // 详情页→跳回播放器」闪烁与 TV 右侧透详情页的共同根因。Windows
                // 走整页 SizedBox.shrink（背景无关），不受影响。
                backgroundColor: Colors.black,
                // 视频手势（点屏/双击/拖动 seek/音量亮度）在 _buildVideoArea
                // 内只包视频层：若放 body 层做浮层/控制条的祖先，拖动起点在
                // 字幕/音轨/倍速面板内时祖先 drag recognizer 先进手势竞技场
                // 并抢走拖动，面板 ListView 滚不动（且误触音量/亮度）。
                body: _buildResponsiveLayout(),
              ),
            ),
            // 706：CRT 关机叠层——点返回时先播 380ms「压扁→聚线→收灭」，
            // 播完才真正 pop（回到详情页）。
            if (_crtClosing)
              const Positioned.fill(
                child: CrtTransition.close(
                  child: ColoredBox(color: Colors.black),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildResponsiveLayout() {
    final isPortrait =
        MediaQuery.of(context).orientation == Orientation.portrait &&
            PlayerPlatform.isMobile;

    // 【680：安卓/鸿蒙房间资源面板只走原生层】
    //
    // 真机回归（安卓截图）：面板文字出现两层重影 —— Flutter 的
    // `_buildResourcePanel()` 与原生 `roomPanel` **同时在渲染**，两层
    // 错位叠加。
    //
    // 原因：`_buildVideoArea()` 里的 `nativeShortCircuit` 只让**视频区**
    // 退场，本方法仍会渲染右侧 320 的 Flutter 面板。
    //
    // 规则：
    // - 安卓/鸿蒙 + 房间 + 原生 UI 生效 → 面板完全交给原生，Flutter 不画
    // - Windows（Qt 双窗）→ Flutter 面板窗是**唯一**面板，照常渲染
    // - 单人播放 → `showPanel` 本就为 false
    final roomNativePanel = widget.roomCode != null &&
        (Platform.isAndroid
            ? _nativeUiActive
            : (MpvSessionPlatform.isOhos ? _roomUiShouldBeNative : false));
    final showPanel =
        widget.roomCode != null && _showPanel && !roomNativePanel;

    if (isPortrait && showPanel) {
      // 手机竖屏：视频在上，资源面板在下
      return Column(
        children: [
          Expanded(flex: 3, child: _buildVideoArea()),
          SizedBox(
            height: 280,
            child: _buildResourcePanel(),
          ),
        ],
      );
    } else if (showPanel) {
      // 桌面/横屏：视频在左，资源面板在右
      return Row(
        children: [
          Expanded(flex: 3, child: _buildVideoArea()),
          SizedBox(
            width: 320,
            child: _buildResourcePanel(),
          ),
        ],
      );
    } else {
      return _buildVideoArea();
    }
  }

  /// SurfaceView 通道视频内容：fvp/video-view platform view（绕过
  /// Flutter 纹理合成，独立显示层，TV 全分辨率扫描输出）。
  ///
  /// - 尺寸未知时先转圈，_syncVideoNativeSize 拿到 mediaInfo 尺寸后
  ///   setState 重建；
  /// - 用 AspectRatio 按视频比例给 platform view 定框（SurfaceView
  ///   surface buffer 固定为 creationParams 的视频分辨率，合成器按
  ///   视图矩形缩放）；_videoFit 的 fill/cover 裁剪在此档位不生效，
  ///   统一按 contain——platform view 不参与 Flutter Transform。
  Widget _buildSurfaceViewVideo({bool suppressSpinner = false}) {
    // 两阶段重建的 detach 窗口：旧 view 已卸下，等 settle 后 attach
    if (_surfaceDetached) {
      return suppressSpinner
          ? const SizedBox.shrink()
          : const Center(
              child: CircularProgressIndicator(color: Colors.white54),
            );
    }
    final size = _videoNativeSize;
    if (size == null || size.width <= 0 || size.height <= 0) {
      return suppressSpinner
          ? const SizedBox.shrink()
          : const Center(
              child: CircularProgressIndicator(color: Colors.white54),
            );
    }
    // 渲染尺寸夹紧（1.1.198 hdrGlWorkaround）：HDR 内容 + 开关开启时
    // SurfaceView buffer contain-fit 到显示器物理尺寸（fvp#379 size
    // clamp），降低弱 GPU 上 SurfaceFlinger 合成负载。SDR/开关关时
    // 恒原生尺寸。
    final clampTarget =
        (ref.read(settingsProvider).hdrGlWorkaround && _hdrContent)
            ? _clampedRenderSize(size)
            : null;
    final direct = _surfaceViewDirectWrite;
    return Center(
      child: AspectRatio(
        aspectRatio: size.width / size.height,
        child: FvpSurfaceView(
          nativeHandle: _player.nativeHandle,
          videoWidth: (clampTarget?.width ?? size.width).toInt(),
          videoHeight: (clampTarget?.height ?? size.height).toInt(),
          // 直写档恒 true；普通 SurfaceView 档仅 EGL 故障（mdk
          // eglChooseConfig 3004 → GL presenter 无效）时直写，绕开 mdk EGL；
          // 正常时走 GL 以保留 snapshot 回读等能力
          tunnel: direct,
          epoch: _videoSurfaceEpoch,
          onCreated: () {
            if (!mounted) return;
            _surfaceViewCreated = true;
            final vw = (clampTarget?.width ?? size.width).toInt();
            final vh = (clampTarget?.height ?? size.height).toInt();
            LogService().log(
                'Diag',
                'surfaceCreated 绑定完成 (epoch=$_videoSurfaceEpoch '
                    'size=${size.width.toInt()}x${size.height.toInt()}'
                    '${clampTarget != null ? ' → buffer ${vw}x$vh' : ''})');
            // 平台视图首次插入会把视频层放到浮层之上（hybrid composition
            // 重新合成）：补帧让控制条/顶栏回到视频之上，并再补一帧覆盖
            // nativeSetSurface 异步落定 + 解码器重开的窗口。
            _nudgeOverlayRepaint(
                '首次 surfaceCreated (epoch=$_videoSurfaceEpoch)');
            Future.delayed(const Duration(milliseconds: 300), () {
              if (mounted) _nudgeOverlayRepaint('surface 后 300ms');
            });
          },
        ),
      ),
    );
  }

  void _onMpvSurfaceCreated() {
    if (!mounted) return;
    LogService().log('Diag', 'mpv 原生 Surface 平台视图已创建');
    _nudgeOverlayRepaint('mpv 原生 Surface 创建后');
  }

  /// MPV 原生 Surface（鸿蒙 XComponent / Android SurfaceView / Windows HWND）：
  /// mpv 直出到平台原生 Surface，Flutter 控件/弹幕叠加在上方。
  Widget _buildMpvNativeVideo() {
    final size = _videoNativeSize;
    final surface = Platform.isAndroid
        ? HimiMpvAndroidSurfaceView(
            onPlatformViewCreated: (_) => _onMpvSurfaceCreated(),
          )
        : Platform.isWindows
            ? const HimiMpvWindowsSurfaceView()
            : HimiMpvSurfaceView(
                onPlatformViewCreated: (_) => _onMpvSurfaceCreated(),
              );

    // 必须先创建原生 Surface，mpv 才能输出 video-params。
    // 无论尺寸是否就绪都保持同一 Widget 层级：尺寸变化只更新 AspectRatio，
    // 不能拆掉 HimiMpvWindowsSurfaceView（否则会销毁 libmpv 正在使用的 HWND）。
    final aspectRatio = size != null && size.width > 0 && size.height > 0
        ? size.width / size.height
        : 16 / 9;
    // 694 诊断：TV/手机黑屏对比取证——视频层几何/绑定状态签名**变化时**
    // 记一条（build 高频，签名去重防刷屏）。同设备「手机正常、TV 黑屏」
    // 的差异应直接体现在这份签名里。
    final mpv = _player;
    final mpvInfo = mpv is MpvPlayerAdapter
        ? 'surfaceId=${mpv.mpvSurfaceId ?? "-"} '
            'attached=${mpv.mpvSurfaceAttached} '
            'err=${mpv.mpvSurfaceError ?? "-"}'
        : 'surfaceId=-';
    final sig = 'tvMode=${ref.read(settingsProvider).tvMode} '
        'engine=$_currentEngine path=$_mpvActualVideoPath '
        'size=${size ?? "-"} aspect=${aspectRatio.toStringAsFixed(3)} '
        '$mpvInfo switching=$_isSwitchingMedia detached=$_videoLayerDetached';
    if (sig != _lastVideoLayerSig) {
      _lastVideoLayerSig = sig;
      LogService().log('Player', '[video-layer] $sig', sync: true);
    }
    return Center(
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: surface,
      ),
    );
  }

  /// 原生播放器 UI 是否接管中（计划书 §7.3）：mpv Surface 会话 +
  /// 门控通过 + 原生宿主窗口已打开。此时视频与控件全部由全屏原生
  /// 窗口（鸿蒙子窗口 / Android Dialog）承担。
  bool get _nativeUiActive {
    if (_currentEngine != PlayerEngine.mpv) return false;
    final mpv = _player;
    return mpv is MpvPlayerAdapter && mpv.nativeUiActive.value;
  }

  /// 房间 UI 是否应走**原生层**（613）。
  ///
  /// 【真机回归：空房间/初始未播放时房间头部三控件不显示】旧判定只用
  /// `_nativeUiActive`——它要等 `prepare()` 打开原生窗口后才为 true，而
  /// 空房间没有剧集要加载 → `prepare()` 不调用 → Flutter 层一直显示，
  /// 而 Flutter 头部条件 `_roomData != null` 在 async 的
  /// `_setupRoomSync()` 里才满足 → 三控件不显示。
  ///
  /// 修法：房间 UI 的渲染层**跟随播放器内核 + 输出路径设置**（
  /// `prefersNativeRoomUi` 是纯计算、不建会话），不等有媒体才决定。
  bool get _roomUiShouldBeNative {
    if (_currentEngine != PlayerEngine.mpv) return false;
    final mpv = _player;
    return mpv is MpvPlayerAdapter && mpv.prefersNativeRoomUi;
  }

  Widget _buildVideoArea() {
    // 原生播放器 UI 接管：Flutter 侧视频/控件层整体退场（空占位）。
    // 必须在挂载任何 Surface/Texture 之前短路——mpv surface 归属原生
    // 子窗口的 XComponent，Flutter 再挂平台视图会争抢渲染通道。
    //
    // 613：房间模式下用 `_roomUiShouldBeNative`（按设置判定）而不是
    // `_nativeUiActive`（要等 prepare）——空房间/未播放也走原生层。
    //
    // 【614 真机回归：安卓画面拉伸 / 视频贴左上角】安卓的 surface 尺寸由
    // `window.setLayout` + `displayMetrics` 反推，与鸿蒙的 Flex 流式布局
    // 机制不同——提前退场（窗口尚未按分栏设置好 surface 尺寸）会让 mpv
    // 用旧尺寸合成。因此 613 的提前退场**只在鸿蒙生效**，安卓回退到
    // 612 行为（`_nativeUiActive`：窗口真的打开了才退场）。
    final nativeShortCircuit = widget.roomCode != null
        ? (MpvSessionPlatform.isOhos ? _roomUiShouldBeNative : _nativeUiActive)
        : _nativeUiActive;
    if (nativeShortCircuit) {
      // 648：独立原生窗口模式——Flutter 播放页整页退场，不再需要几何同步
      //（窗口由用户自由拖动/缩放，与 Flutter 布局无关）。
      return SizedBox.expand(key: _videoAreaKey);
    }
    // 707：加载指示器**单一来源**——此前主遮罩（靛蓝+文案）与视频内容
    // 占位（灰白 spinner，texture/size 未就绪）在起播期同时成立 → 两个
    // 转圈叠加。此处算一次，内容层在主遮罩显示时不再画自己的 spinner。
    final showLoading = PlayerScreen.shouldShowLoadingSpinner(
      durationMs: _duration.inMilliseconds,
      positionMs: _position.inMilliseconds,
      playerReady: _isPlayerReady,
      startedOnce: _hasStartedPlayback,
      playing: _player.state == AdapterPlaybackState.playing,
      buffering: _player.mediaStatus.test(AdapterMediaStatus.buffering),
    );
    final videoAreaTvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    final clockFormat = ref.watch(
      settingsProvider.select((s) => s.topBarClockFormat),
    );
    final videoAreaPhoneControls = PlayerScreen.isMobilePhoneControls(
      tvMode: videoAreaTvMode,
      mobilePlatform: PlayerPlatform.isMobile,
    );
    // 选择器面板几何：选集面板上下右贴边铺满，其余面板避开顶栏/控制条
    final panelBox = PlayerScreen.selectorPanelBox(
      fullBleed: _showEpisodeMenu,
      safeTop: MediaQuery.of(context).padding.top,
      safeBottom: MediaQuery.of(context).padding.bottom,
    );
    // 视频 / 占位文字
    final erikaPlayer = _player is ErikaPlayerProvider
        ? (_player as ErikaPlayerProvider).erikaPlayer
        : null;
    // 643：退出前视频层已主动退场 → 不再挂任何 Texture/Video widget。
    // 这是 `_safePopPlayerPage` 的关键一步：让纹理在页面仍挂载时释放，
    // 避免与路由出栈的引擎销毁并发（真机崩溃 0x1551f 根因）。
    final videoContent = _videoLayerDetached
        ? const SizedBox.shrink()
        : _isPlayerReady || (!_hasEpisodeList && widget.roomCode == null)
        ? Center(
            child: _switchingEngine
                ? const SizedBox.shrink()
                : _currentEngine == PlayerEngine.erika && erikaPlayer != null
                    // Erika：原生 surface/TextureView（自绘；含位图字幕 PGS 合成）
                    ? ErikaVideoView(player: erikaPlayer)
                    : _usesMpvNativeSurface
                            ? _buildMpvNativeVideo()
                            : _usesSurfaceView
                                ? _buildSurfaceViewVideo(
                                    suppressSpinner: showLoading)
                                : ValueListenableBuilder<int?>(
                                    valueListenable: _player.textureId,
                                    builder: (context, textureId, child) {
                                      if (textureId == null) {
                                        // 707：主遮罩显示时不再画内容层 spinner。
                                        return showLoading
                                            ? const SizedBox.shrink()
                                            : const Center(
                                                child: CircularProgressIndicator(
                                                    color: Colors.white54),
                                              );
                                      }
                                      // 无视频尺寸时先按原尺寸渲染，拿到尺寸后 setState 重新渲染
                                      if (_videoNativeSize == null) {
                                        return Center(
                                          child: Texture(textureId: textureId),
                                        );
                                      }
                                      return LayoutBuilder(
                                        builder: (context, constraints) {
                                          final containerW =
                                              constraints.maxWidth;
                                          final containerH =
                                              constraints.maxHeight;
                                          final renderW =
                                              _videoNativeSize!.width;
                                          final renderH =
                                              _videoNativeSize!.height;

                                          switch (_videoFit) {
                                            case BoxFit.none:
                                              return Texture(
                                                  textureId: textureId);
                                            case BoxFit.fill:
                                              return Center(
                                                child: Transform(
                                                  alignment: Alignment.center,
                                                  transform:
                                                      Matrix4.diagonal3Values(
                                                    containerW / renderW,
                                                    containerH / renderH,
                                                    1.0,
                                                  ),
                                                  child: UnconstrainedBox(
                                                    child: SizedBox(
                                                      width: renderW,
                                                      height: renderH,
                                                      child: Texture(
                                                          textureId: textureId),
                                                    ),
                                                  ),
                                                ),
                                              );
                                            case BoxFit.cover:
                                              final scale = max(
                                                  containerW / renderW,
                                                  containerH / renderH);
                                              return ClipRect(
                                                child: Center(
                                                  child: Transform.scale(
                                                    scale: scale,
                                                    child: UnconstrainedBox(
                                                      child: SizedBox(
                                                        width: renderW,
                                                        height: renderH,
                                                        child: Texture(
                                                            textureId:
                                                                textureId),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              );
                                            default: // contain
                                              return FittedBox(
                                                fit: BoxFit.contain,
                                                child: SizedBox(
                                                  width: renderW,
                                                  height: renderH,
                                                  child: Texture(
                                                      textureId: textureId),
                                                ),
                                              );
                                          }
                                        },
                                      );
                                    },
                                  ),
          )
        : Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.play_circle_outline,
                    size: 64, color: Colors.white24),
                const SizedBox(height: 16),
                Text(
                  '请从资源面板选择要播放的内容',
                  style: TextStyle(color: Colors.white38, fontSize: 14),
                ),
              ],
            ),
          );

    // 指针操作顺延自动隐藏：按下暂停计时（按住不动不隐藏），
    // 松手/取消重新起算 5 秒
    return Listener(
      onPointerDown: (_) => _autoHide.notePointerDown(),
      onPointerUp: (_) => _autoHide.notePointerUp(),
      onPointerCancel: (_) => _autoHide.notePointerUp(),
      child: Stack(
        children: [
          // 视频手势层（VideoGestureLayer：只包视频层，见其类注释）
          VideoGestureLayer(
            onTap: _onVideoAreaTap,
            // 锁定中：双击/横滑(进度)/纵滑(亮度音量)全部解除绑定
            onDoubleTap: _lockController.locked ? null : _onDoubleTap,
            onHorizontalDragUpdate:
                _lockController.locked ? null : _onHorizontalDragUpdate,
            onHorizontalDragEnd:
                _lockController.locked ? null : _onHorizontalDragEnd,
            // Windows 取消音量/亮度垂直手势（改用控制条滑杆），移动平台保留
            onVerticalDragStart:
                PlayerPlatform.verticalVolumeBrightnessGesture &&
                        !_lockController.locked
                    ? _onVerticalDragStart
                    : null,
            onVerticalDragUpdate:
                PlayerPlatform.verticalVolumeBrightnessGesture &&
                        !_lockController.locked
                    ? _onVerticalDragUpdate
                    : null,
            onVerticalDragEnd: PlayerPlatform.verticalVolumeBrightnessGesture &&
                    !_lockController.locked
                ? _onVerticalDragEnd
                : null,
            // 手机版长按：左/右 1/3 标记片头/片尾，中间临时 2× 倍速
            onLongPressStart:
                (_speedBoostGestureEnabled || _segmentMarkGestureEnabled)
                    ? _onVideoLongPressStart
                    : null,
            onLongPressEnd:
                (_speedBoostGestureEnabled || _segmentMarkGestureEnabled)
                    ? _onVideoLongPressEnd
                    : null,
            onLongPressCancel:
                (_speedBoostGestureEnabled || _segmentMarkGestureEnabled)
                    ? _onSpeedBoostEnd
                    : null,
            child: videoContent,
          ),

          // 黑边遮罩（视频层之上、控件之下）：**仅 MDK SurfaceView 档**需要。
          // MPV 不需要（无 SurfaceView 死帧问题），误套会按错误矩形把画面
          // 填黑（694 真机：安卓 TV/手机 MPV「黑幕遮挡」根因）。
          if (_usesSurfaceView &&
              !_surfaceDetached &&
              _videoNativeSize != null &&
              _videoNativeSize!.width > 0 &&
              _videoNativeSize!.height > 0)
            Positioned.fill(
              child: LetterboxBarsCover(
                aspect: _videoNativeSize!.width / _videoNativeSize!.height,
              ),
            ),

          // 加载指示器（渲染在控件层之下：转圈期间顶栏/底栏仍可点返回）。
          // 时长未知的转码/直播流在起播后必须隐藏，不能只看 duration==0。
          // 586：改为「首帧未出 **或** 缓冲中」统一规则（[shouldShowLoadingSpinner]），
          // 与安卓/鸿蒙原生侧读同一个判定（快照字段 `showLoading`）。
          // 707：复用本方法顶部算出的 showLoading——全屏唯一加载指示器。
          if (showLoading)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(color: Color(0xFF6366F1)),
                  // 700（补充 B#5）：区分「起播中」与「缓冲中」——起播是首次
                  // 起流（数据还没到），缓冲是播放中掉速，两者文案不同减少假卡感。
                  if (PlayerScreen.loadingLabel(
                        startedOnce: _hasStartedPlayback,
                        buffering: _player.mediaStatus
                            .test(AdapterMediaStatus.buffering),
                      ) !=
                      null) ...[
                    const SizedBox(height: 12),
                    Text(
                      PlayerScreen.loadingLabel(
                            startedOnce: _hasStartedPlayback,
                            buffering: _player.mediaStatus
                                .test(AdapterMediaStatus.buffering),
                          ) ??
                          '',
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 13),
                    ),
                  ],
                ],
              ),
            ),

          // 切集遮罩：掩盖旧帧残留，新帧就绪后自动消失（同样在控件之下）
          if (_isSwitchingMedia)
            Container(
              color: Colors.black,
              child: const Center(
                child: CircularProgressIndicator(color: Colors.white54),
              ),
            ),

          // 弹幕层（视频之上、控件之下；IgnorePointer 不抢手势）
          // Erika 档改由引擎原生 GPU 合成 → 不挂 Flutter 层
          if (_danmakuOn &&
              _danmakuComments.isNotEmpty &&
              _currentEngine != PlayerEngine.erika)
            Positioned.fill(
              child: Consumer(
                // 局部重建点：行数/屏蔽/上限/三滑杆任一变化只刷新弹幕层
                builder: (context, watchRef, _) {
                  final s = watchRef.watch(settingsProvider);
                  return DanmakuOverlay(
                    comments: _danmakuComments,
                    config: PlayerScreen.danmakuTimelineConfig(s),
                    position: _positionNotifier,
                    playing: _isPlayingNotifier,
                    speed: s.danmakuSpeed,
                    fontSizeScale: s.danmakuFontSize,
                    opacity: s.danmakuOpacity,
                    // 播放速率必须参与投影：否则非 1x 时每来一次位置快照
                    // 就会被拽前/拽后一次（周期性抖动）。
                    playbackRate: _speed,
                    colorMode: s.danmakuColorMode,
                    customColor: s.danmakuCustomColor,
                    outlineWidth: s.danmakuOutlineWidth,
                    outlineColor: s.danmakuOutlineColor,
                  );
                },
              ),
            ),

          // TopBar（渐变浮层；锁定中隐藏，手机版锁钮在下栏）。
          // 加载/切集转圈期间强制显示：黑屏时用户仍可点返回退出。
          // 11 玻璃幕布进出：显隐时机不变（仍由下面的 visible 条件决定），
          // 只把硬切升级为「磨砂层自上滑入 + 透明度呼吸」（隐藏反向）。
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: PlayerControlCurtain(
              visible: (_showControls || _isLoadingMaskVisible) &&
                  !_lockController.locked,
              edge: PlayerCurtainEdge.top,
              tvMode: videoAreaTvMode,
              child: Focus(
                // 顶栏根锚点：自动隐藏焦点判定根（OK 按键事件在此顺延计时）
                focusNode: _topBarRootFocusNode,
                skipTraversal: true,
                onKeyEvent: _autoHide.onKeyEvent,
                child: _buildTopBar(),
              ),
            ),
          ),

          // 642：TV 时钟移到左贴边（返回按钮已隐藏，左侧空出），
          // 原右侧位置让给网速（见下方 TV 网速定位层）。
          PlayerClockLayer(
            format: clockFormat,
            tvMode: videoAreaTvMode,
            onLeft: true,
          ),

          // 642：TV 网速移到最右（原系统时钟位置）。
          // 显隐与顶栏一致（含加载遮罩期），避免黑屏时网速孤立残留。
          if (videoAreaTvMode &&
              (_showControls || _isLoadingMaskVisible) &&
              !_lockController.locked &&
              ref.watch(settingsProvider.select((s) => s.showNetworkSpeed)) &&
              _networkSpeedBps != null)
            Positioned(
              top: MediaQuery.paddingOf(context).top,
              right: 12,
              width: 100,
              height: 48,
              child: IgnorePointer(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    NetworkSpeedMeter.formatMBs(_networkSpeedBps!),
                    key: const ValueKey('playerTvNetworkSpeed'),
                    maxLines: 1,
                    softWrap: false,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.3,
                      fontFeatures: [FontFeature.tabularFigures()],
                      shadows: [
                        Shadow(color: Colors.black54, blurRadius: 4),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // 左缘锁/解锁钮（手机版已移入底栏左数显列；此处置留给桌面；
          // TV 无锁）
          if (!videoAreaPhoneControls &&
              _showControls &&
              PlayerScreen.showLockButton(tvMode: videoAreaTvMode))
            Positioned(
              left: 16,
              top: 0,
              bottom: 0,
              child: Center(
                child: PlayerLockButton(
                  locked: _lockController.locked,
                  onToggle: _toggleScreenLock,
                ),
              ),
            ),

          // 手势提示浮层（快进快退/双击播放暂停）
          if (_showGestureOverlay)
            Positioned(
              bottom: 100,
              left: 0,
              right: 0,
              child: _buildGestureHint(),
            ),

          // 长按临时倍速指示（手机版，画面中央玻璃小胶囊）
          if (_speedBoostActive)
            Positioned.fill(
              child: IgnorePointer(
                child: Center(child: _buildSpeedBoostChip()),
              ),
            ),

          // 亮度柱式进度条（右侧）
          ValueListenableBuilder<bool>(
            valueListenable: _showBrightnessBarNotifier,
            builder: (context, show, _) =>
                show ? _buildBrightnessBar() : const SizedBox.shrink(),
          ),

          // 音量柱式进度条（左侧）
          ValueListenableBuilder<bool>(
            valueListenable: _showVolumeBarNotifier,
            builder: (context, show, _) =>
                show ? _buildVolumeBar() : const SizedBox.shrink(),
          ),

          // TV 长按进度条：居中的片头/片尾标记玻璃面板
          if (_showSegmentMarkPanel)
            Positioned.fill(
              child: GestureDetector(
                onTap: _closeSegmentMarkPanel,
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.45),
                  child: Center(
                    child: FocusScope(
                      node: _segmentMarkScopeNode,
                      skipTraversal: true,
                      onKeyEvent: _autoHide.onKeyEvent,
                      child: FocusTraversalGroup(
                        child: SegmentMarkPanel(
                          positionMs: _position.inMilliseconds,
                          durationMs: _duration.inMilliseconds > 0
                              ? _duration.inMilliseconds
                              : _segmentDurationMs,
                          introEndMs: _segmentIntroEndMs,
                          creditsStartMs: _segmentCreditsStartMs,
                          firstFocusNode: _segmentMarkFirstFocusNode,
                          onSelect: _onSegmentMarkSelected,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Controls（底部渐变浮层，仅视频区域底部；锁定中隐藏——手机版
          // 例外：底栏在锁定时只保留锁钮以便解锁，见 _buildControls）。
          // 加载/切集转圈期间强制显示（同 TopBar）。
          // 11 玻璃幕布进出：自下滑入 + 透明度呼吸（隐藏反向），
          // 显隐时机/条件保持原样。
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: PlayerControlCurtain(
              visible: (_showControls || _isLoadingMaskVisible) &&
                  (!_lockController.locked || videoAreaPhoneControls) &&
                  (_isPlayerReady ||
                      (!_hasEpisodeList && widget.roomCode == null)),
              edge: PlayerCurtainEdge.bottom,
              tvMode: videoAreaTvMode,
              child: _buildControls(),
            ),
          ),

          // 字幕/音轨/倍速/选集/引擎选择器：右侧玻璃浮层（可滚动；随控制条显隐）。
          // 位于控制条之后：选集面板全高（top/bottom/right 贴边）时绘制在
          // 底部控制条之上（进度条右端被面板盖住，对齐参考观感）。
          // 11 玻璃幕布进出：右侧浮层自右滑入 + 透明度呼吸（隐藏反向）；
          // 显隐时机不变（visible 即原 if 条件）。
          Positioned(
            top: panelBox.top,
            bottom: panelBox.bottom,
            right: panelBox.right,
            width: PlayerScreen.selectorPanelWidth(
              MediaQuery.sizeOf(context).width,
            ),
            child: PlayerControlCurtain(
              visible: _showControls &&
                  !_lockController.locked &&
                  !_switchingEngine &&
                  (_showSubtitleMenu ||
                      _showAudioMenu ||
                      _showKernelMenu ||
                      _showSpeedMenu ||
                      _showSubtitleStyleMenu ||
                      _showEpisodeMenu ||
                      _showVersionMenu),
              edge: PlayerCurtainEdge.right,
              tvMode: videoAreaTvMode,
              child: Focus(
                // 面板根锚点：自动隐藏判定"焦点在面板内"的依据；
                // 面板内按键（含 TV OK）顺延自动隐藏计时
                focusNode: _selectorPanelRootFocusNode,
                skipTraversal: true,
                onKeyEvent: _autoHide.onKeyEvent,
                child: SelectorSidePanel(
                  // 全高贴边：右侧圆角放平，避免玻璃圆角悬在屏幕边缘
                  borderRadius: _showEpisodeMenu
                      ? const BorderRadius.horizontal(left: Radius.circular(16))
                      : const BorderRadius.all(Radius.circular(16)),
                  title: _showKernelMenu
                      ? '播放内核'
                      : _showSubtitleMenu
                          ? '字幕'
                          : _showAudioMenu
                              ? '音轨'
                              : _showEpisodeMenu
                                  ? '选集'
                                  : _showSubtitleStyleMenu
                                      ? '显示调节'
                                      : _showVersionMenu
                                          ? '版本'
                                          : '倍速',
                  child: _showKernelMenu
                      ? PlayerKernelPanel(
                          current: _currentEngine,
                          onSelect: (engine) {
                            unawaited(_switchPlayerKernel(engine));
                          },
                          onClose: _closeSelectorPanel,
                          focusNode: _selectorFirstFocusNode,
                          // 681：TV 三引擎 / 手机仅 MPV
                          tvMode: ref.read(settingsProvider).tvMode,
                        )
                      : _showSubtitleStyleMenu
                          ? _buildDisplayAdjustPanel()
                          : _showSubtitleMenu
                              ? SubtitleMenuPanel(
                                  player: _player,
                                  subtitleStreams: _embySubtitleStreams,
                                  activeSubtitleIndex: _activeSubtitleIndex,
                                  useServerBurnIn: _useServerSubtitleBurnIn,
                                  itemId: _episodes.isNotEmpty &&
                                          _currentEpisodeIndex >= 0 &&
                                          _currentEpisodeIndex <
                                              _episodes.length
                                      ? _episodes[_currentEpisodeIndex].id
                                      : widget.itemId,
                                  mediaSourceId: widget.mediaSourceId,
                                  token: _currentToken,
                                  focusNode: _selectorFirstFocusNode,
                                  onSubtitleSelected: (index) {
                                    if (index == null) {
                                      _player.activeSubtitleTracks = [];
                                      _useServerSubtitleBurnIn = false;
                                      _activeSubtitleIndex = null;
                                      _activeLocalSubtitlePath = null;
                                      _subtitleDelayReloadTimer?.cancel();
                                    } else {
                                      _selectEmbySubtitle(index);
                                    }
                                  },
                                  onLoadLocal: _loadLocalSubtitle,
                                  onClose: _closeSelectorPanel,
                                )
                              : _showAudioMenu
                                  ? AudioTrackMenuPanel(
                                      player: _player,
                                      audioStreams: _embyAudioStreams,
                                      focusNode: _selectorFirstFocusNode,
                                      onAudioSelected: _selectEmbyAudio,
                                      onClose: _closeSelectorPanel,
                                    )
                                  : _showEpisodeMenu
                                      ? Builder(builder: (context) {
                                          // 700：选集面板只显示**当前集所在季**
                                          // （飞牛/Emby 通用·拍板）；面板下标 ↔
                                          // `_episodes` 全量下标互映（切换不变）。
                                          final idxs = _panelEpisodeIndexes();
                                          final panelEps = [
                                            for (final i in idxs) _episodes[i],
                                          ];
                                          final cur = _currentEpisodeIndex;
                                          final curPos =
                                              cur < 0 ? -1 : idxs.indexOf(cur);
                                          return EpisodeSelectPanel(
                                            episodes: panelEps,
                                            currentIndex: curPos,
                                            focusNode: _selectorFirstFocusNode,
                                            onEpisodeSelected: (i) {
                                              if (i >= 0 && i < idxs.length) {
                                                _switchToEpisode(idxs[i]);
                                              }
                                              _closeSelectorPanel();
                                            },
                                          );
                                        })
                                      : _showVersionMenu
                                          ? VersionMenuPanel(
                                              sources: _currentMediaSources,
                                              activeSourceId:
                                                  _activeMediaSourceId,
                                              focusNode:
                                                  _selectorFirstFocusNode,
                                              onSourceSelected:
                                                  _switchMediaSource,
                                              onClose: _closeSelectorPanel,
                                            )
                                          : SpeedMenuPanel(
                                              current: _speed,
                                              focusNode:
                                                  _selectorFirstFocusNode,
                                              onSelected: _applySpeed,
                                            ),
                ),
              ),
            ),
          ),

          // 697：播放调试面板（重写版）——只显示播放中实时参数，
          // 重点是 HDR / DV。数据由 DebugMetricsCollector 统一采集，
          // 四端（Flutter/安卓/鸿蒙/Windows Qt）消费同一份指标。
          // 锁定态隐藏（四端一致：锁定后只留锁钮）
          if (ref.watch(settingsProvider).showSyncDebug &&
              !_lockController.locked)
            if (_debugMetricsCollector case final collector?)
              Positioned(
                left: _debugPanelX,
                top: _debugPanelY,
                child: PlaybackDebugPanel(
                  fetch: () => collector.collect(
                    playbackState: _playbackState,
                    positionMs: _positionMs,
                    durationMs: _durationMs,
                    bufferedMs: _bufferedMs,
                    speed: _speed,
                    // 699：DV P7 FEL 增强层合成状态（面板行）。
                    dvFelStatus: _dvFelStatus,
                  ),
                  exportDiagnostics: _exportFullDiagnostics,
                  onDrag: (delta) {
                    setState(() {
                      _debugPanelX += delta.dx;
                      _debugPanelY += delta.dy;
                    });
                  },
                  onClose: () => ref
                      .read(settingsProvider.notifier)
                      .update(showSyncDebug: false),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildTopBar() {
    // 687：只订阅顶栏真正用到的字段（旧写法监听整个 AppSettings，
    // 播放中任何无关设置变化都会重建顶栏 → 与进度条刷新叠加抖动）。
    // 697：新增 `topBarClockFormat`——TV 时钟开启时标题需要让位。
    final (:tvMode, :showNetworkSpeed, :glassUi, :clockFormat) =
        ref.watch(settingsProvider.select(
      (s) => (
        tvMode: s.tvMode,
        showNetworkSpeed: s.showNetworkSpeed,
        glassUi: s.glassUi,
        clockFormat: s.topBarClockFormat,
      ),
    ));
    final mobilePlatform = PlayerPlatform.isMobile;
    final phoneControls = PlayerScreen.isMobilePhoneControls(
      tvMode: tvMode,
      mobilePlatform: mobilePlatform,
    );
    // 竖屏手机不显示标题（589）：尾簇控件多，标题会被压成「…」甚至把
    // 尾簇挤出屏外。横屏/TV/桌面保留。
    final portrait = MediaQuery.of(context).orientation == Orientation.portrait;
    final showTitle = PlayerScreen.showTopBarTitle(
      portrait: portrait,
      mobilePlatform: mobilePlatform,
    );
    return PlayerTopBar(
      title: showTitle ? _currentEpisodeTitle : '',
      // 642：TV 隐藏左上角返回（遥控返回键已覆盖退出），左侧让给时钟/标题。
      showBack: PlayerScreen.showTopBarBackButton(tvMode: tvMode),
      // 642：TV 的网速移到最右（原时钟位置），顶栏 Row 内不再渲染。
      showNetworkSpeed:
          PlayerScreen.showTopBarNetworkSpeed(tvMode: tvMode),
      // 640：TV 模式的引擎切换移到**底栏弹幕开关之后**（遥控更顺手），
      // 顶栏只在非 TV 显示。
      // 681：单引擎平台（安卓手机/鸿蒙/Windows/iOS）不显示内核胶囊
      showKernelButton: !tvMode &&
          !_switchingKernel &&
          !PlayerEngineFactory.isSingleEngine(tvMode: tvMode),
      kernelLabel: _currentEngine.shortLabel,
      kernelMenuOpen: _showKernelMenu,
      kernelFocusNode: _kernelButtonFocusNode,
      onToggleKernel: _toggleKernelMenu,
      networkSpeedText: showNetworkSpeed && _networkSpeedBps != null
          ? NetworkSpeedMeter.formatMBs(_networkSpeedBps!)
          : null,
      // 解码模式胶囊：仅 MPV（showDecodeButton 判据；694：MDK 硬编码硬解
      // 无档位、Erika 无直写档——iOS 恒 Erika，胶囊不出现）。
      showDecodeButton: PlayerScreen.showDecodeButton(
          tvMode: tvMode, engine: _currentEngine),
      decodeModeLabel: _decodeModeLabel,
      // TV 模式「显示调节」入口移到底部控制条（弹幕与字幕之间），顶栏隐藏
      showSubtitleStyleButton:
          PlayerScreen.showTopSubtitleStyleButton(tvMode: tvMode),
      subtitleStyleMenuOpen: _showSubtitleStyleMenu,
      subtitleStyleFocusNode: _subtitleStyleButtonFocusNode,
      onToggleSubtitleStyle: _toggleSubtitleStyleMenu,
      glassEnabled: glassUi,
      // Erika 画面缩放控件暂不可用 → 隐藏
      showVideoFitButton: widget.roomCode == null &&
          !tvMode &&
          _currentEngine != PlayerEngine.erika,
      videoFitIcon: _videoFitIcons[_videoFitModes.indexOf(_videoFit)],
      videoFitLabel: _videoFitLabels[_videoFitModes.indexOf(_videoFit)],
      onCycleVideoFit: _cycleVideoFit,
      // 倍速（网速右侧）/ 转屏（画面比例右侧）：手机版移入顶栏
      showSpeedButton: PlayerScreen.showTopSpeedButton(
        tvMode: tvMode,
        mobilePlatform: mobilePlatform,
        isRoom: widget.roomCode != null,
      ),
      speedLabel: SpeedMenuPanel.formatSpeedLabel(_speed),
      speedMenuOpen: _showSpeedMenu,
      speedButtonFocusNode: _speedButtonFocusNode,
      onToggleSpeed: _toggleSpeedMenu,
      showRotateButton: phoneControls,
      rotateButtonIcon: PlayerScreen.rotateButtonIcon,
      onRotate: _toggleOrientation,
      showShare: widget.roomCode != null,
      onBack: () async {
        final shouldPop = await _confirmLeaveRoom();
        // 643：走安全退出（先卸视频层 → 等纹理释放 → 再 pop）。
        if (shouldPop) await _safePopPlayerPage();
      },
      onCycleDecode: _cycleDecodeMode,
      onShare: _showShareRoomDialog,
      // 697：TV 时钟在左上角——开启时标题让位（预留 112px），
      // 关闭时标题回到原来的最左位置。
      reserveClockSpace: tvMode && clockFormat.enabled,
    );
  }

  /// 顶栏左上角影视信息；无片单（直链播放）返回空串不渲染。
  String get _currentEpisodeTitle =>
      PlayerScreen.mediaTitleAt(_episodes, _currentEpisodeIndex);

  /// 顶栏「字幕样式」按钮：开关样式面板（与字幕/音轨/倍速/解码/选集互斥）。
  void _toggleSubtitleStyleMenu() {
    // 引擎重建中 [_player] 可能仍指向旧引擎；禁止打开面板，避免滑杆写入。
    if (_switchingEngine) return;
    setState(() {
      _showSubtitleStyleMenu = !_showSubtitleStyleMenu;
      _showSubtitleMenu = false;
      _showKernelMenu = false;
      _showAudioMenu = false;
      _showSpeedMenu = false;
      _showDecodeModeMenu = false;
      _showEpisodeMenu = false;
      _showVersionMenu = false;
    });
    if (_showSubtitleStyleMenu) {
      _openSelectorPanel(_subtitleStyleButtonFocusNode);
    }
  }

  /// 倍速按钮（顶栏手机 / 底栏 TV・桌面共用）：开关倍速面板
  /// （与字幕/音轨/字幕样式/选集互斥）。
  void _toggleSpeedMenu() {
    setState(() {
      _showSpeedMenu = !_showSpeedMenu;
      _showSubtitleMenu = false;
      _showKernelMenu = false;
      _showAudioMenu = false;
      _showSubtitleStyleMenu = false;
      _showEpisodeMenu = false;
      _showVersionMenu = false;
    });
    if (_showSpeedMenu) {
      _openSelectorPanel(_speedButtonFocusNode);
    }
  }

  /// 顶栏「播放内核」胶囊：开关内核选择面板。
  void _toggleKernelMenu() {
    if (_switchingEngine || _switchingKernel) return;
    // 681：单引擎平台不允许打开切换菜单（控件已隐藏，这里兜底）
    if (PlayerEngineFactory.isSingleEngine(
      tvMode: ref.read(settingsProvider).tvMode,
    )) {
      return;
    }
    setState(() {
      _showSubtitleMenu = false;
      _showKernelMenu = !_showKernelMenu;
      _showAudioMenu = false;
      _showSpeedMenu = false;
      _showSubtitleStyleMenu = false;
      _showEpisodeMenu = false;
      _showVersionMenu = false;
      _showDecodeModeMenu = false;
    });
    if (_showKernelMenu) _openSelectorPanel(_kernelButtonFocusNode);
  }

  /// 切换播放内核：保留当前位置/音轨/字幕，失败时提示。
  Future<void> _switchPlayerKernel(PlayerEngine target) async {
    if (_switchingKernel || _switchingEngine || target == _currentEngine) {
      return;
    }
    // 697：**必须传 tvMode**。`isSupported` 默认 `tvMode: false`，而 Android
    // 下 `tvMode=false` 只返回 `[mpv]`——安卓 TV 点 MDK/Erika 会被误判为
    // 「当前平台不支持」，切换直接被拦（真机反馈的「点击切换显示不支持」）。
    final tvMode = ref.read(settingsProvider).tvMode;
    if (!PlayerEngineFactory.isSupported(target, tvMode: tvMode)) {
      if (mounted) showAppToast(context, '当前平台不支持 ${target.label}');
      return;
    }

    final previous = _currentEngine;
    final wasPlaying = _player.state == AdapterPlaybackState.playing;
    final positionMs = _player.position;
    final oldAudioPositions = List<int>.of(_player.activeAudioTracks);
    // 引擎的 activeAudioTracks 是「引擎轨表位置」；先换算成 Emby 流
    // index，重载后按同一流找新引擎位置（与字幕恢复保持一致）。
    final oldAudioStreamIndex = oldAudioPositions.isNotEmpty &&
            oldAudioPositions.first >= 0 &&
            oldAudioPositions.first < _embyAudioStreams.length
        ? _embyAudioStreams[oldAudioPositions.first].index
        : null;
    final oldSubtitleIndex = _activeSubtitleIndex;
    final oldLocalSubtitle = _activeLocalSubtitlePath;
    final oldVolume = _volume;
    final oldSpeed = _speed;

    Future<void> restoreTracks() async {
      final audioPos = oldAudioStreamIndex == null
          ? -1
          : _embyAudioStreams.indexWhere((s) => s.index == oldAudioStreamIndex);
      if (audioPos >= 0) {
        _selectEmbyAudio(audioPos);
      } else if (oldAudioPositions.isNotEmpty) {
        _player.activeAudioTracks = oldAudioPositions;
        _applyAudioFilterPolicy();
      }

      if (oldLocalSubtitle != null) {
        await _loadSubtitleFileIntoPlayer(oldLocalSubtitle);
      } else if (oldSubtitleIndex != null) {
        final pos =
            _embySubtitleStreams.indexWhere((s) => s.index == oldSubtitleIndex);
        if (pos >= 0) await _selectEmbySubtitle(pos);
      }
    }

    LogService().log('Player',
        '[switch-kernel] $previous -> $target 开始 pos=${positionMs}ms',
        sync: true);
    setState(() {
      _switchingKernel = true;
      _showKernelMenu = false;
      _showControls = true;
    });
    try {
      await _recreateEngineForLoad(target, ErikaOutputMode.auto);
      if (!mounted) return;

      if (_currentPlayUrl.isNotEmpty) {
        if (_currentToken.isNotEmpty) {
          _player
              .setHttpHeaders(mediaAuthHeaders(_currentPlayUrl, _currentToken));
        }
        _player.media = _currentPlayUrl;
        // 694 C：切换重载 20s 超时（坏源/断网不再永久转圈）——超时抛
        // TimeoutException 走 catch 回滚原引擎 + toast。
        await _player
            .prepare(startMs: positionMs)
            .timeout(const Duration(seconds: 20));
        if (!mounted) return;
        await _ensureTexture();
        await _syncVideoNativeSize();
        await _waitSurfaceCreated();
        if (!mounted) return;
        _player.volume = (oldVolume / 100).clamp(0.0, 1.0);
        _player.playbackRate = oldSpeed;
        await restoreTracks();

        _player.state = wasPlaying
            ? AdapterPlaybackState.playing
            : AdapterPlaybackState.paused;
      }

      _syncPlayState();
    } catch (e) {
      LogService().log('Player', '切换内核失败: $previous -> $target: $e',
          sync: true);
      if (mounted) {
        showAppToast(context, '切换内核失败，保留 ${previous.label}');
      }
      // 旧内核已释放；尽可能回滚到原内核并重载当前位置。
      if (mounted && _currentEngine != previous) {
        try {
          await _recreateEngineForLoad(previous, ErikaOutputMode.auto);
          if (_currentPlayUrl.isNotEmpty) {
            if (_currentToken.isNotEmpty) {
              _player.setHttpHeaders(
                  mediaAuthHeaders(_currentPlayUrl, _currentToken));
            }
            _player.media = _currentPlayUrl;
            await _player.prepare(startMs: positionMs);
            await _ensureTexture();
            await _syncVideoNativeSize();
            await _waitSurfaceCreated();
            if (!mounted) return;
            _player.volume = (oldVolume / 100).clamp(0.0, 1.0);
            _player.playbackRate = oldSpeed;
            await restoreTracks();
            _player.state = wasPlaying
                ? AdapterPlaybackState.playing
                : AdapterPlaybackState.paused;
          }
        } catch (rollbackError) {
          LogService().log('Player', '内核回滚失败: $rollbackError');
        }
      }
    } finally {
      if (mounted) {
        _skipPromptSuppressed = false;
        setState(() => _switchingKernel = false);
        _syncPlayState();
        _syncNativePanelData();
        // 694：TV 遥控——切完内核焦点回内核按钮（对齐「面板关了焦点归还
        // 本按钮」语义；切换期间内核按钮隐藏会把焦点丢掉，真机
        // 「MPV→MDK 后焦点消失」根因）。
        if (ref.read(settingsProvider).tvMode) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _kernelButtonFocusNode.requestFocus();
          });
        }
        // 【613】切内核后重新判定房间 UI 层：原生内核 → 打开原生窗口；
        // 非原生内核 → 关闭原生窗口、交回 Flutter 层。
        // 旧实现只在 `prepare()` 里打开，切到非原生内核时不会关闭，
        // 导致「切到 MDK 后仍是原生房」或「切回 mpv 后仍是 Flutter 房」。
        // 614：房间 UI 层的重新判定**只在鸿蒙生效**（安卓保持 612 行为）。
        if (widget.roomCode != null && MpvSessionPlatform.isOhos) {
          final p = _player;
          if (p is MpvPlayerAdapter) {
            if (p.prefersNativeRoomUi) {
              unawaited(p.reopenNativeUi());
            } else {
              unawaited(p.closeNativeUi());
            }
          }
          // 非 mpv 内核：`_recreateEngineForLoad` 已释放旧适配器（其 dispose
          // 会兜底关原生窗口），此处无需额外处理。
        }
      }
    }
  }

  /// 选集按钮（底栏音轨右侧；仅单人模式多集时显示）：开关选集面板
  /// （与字幕/音轨/倍速/显示调节互斥）。
  void _toggleEpisodeMenu() {
    setState(() {
      _showEpisodeMenu = !_showEpisodeMenu;
      _showSubtitleMenu = false;
      _showKernelMenu = false;
      _showAudioMenu = false;
      _showSpeedMenu = false;
      _showSubtitleStyleMenu = false;
      _showVersionMenu = false;
    });
    if (_showEpisodeMenu) {
      _openSelectorPanel(_episodeButtonFocusNode);
    }
  }

  /// 版本按钮（底栏弹幕右侧；仅非房间模式多版本时显示）：开关版本面板
  /// （与字幕/音轨/倍速/显示调节/选集互斥）。
  void _toggleVersionMenu() {
    if (_switchingEngine) return;
    setState(() {
      _showVersionMenu = !_showVersionMenu;
      _showSubtitleMenu = false;
      _showKernelMenu = false;
      _showAudioMenu = false;
      _showSpeedMenu = false;
      _showSubtitleStyleMenu = false;
      _showEpisodeMenu = false;
    });
    if (_showVersionMenu) {
      _openSelectorPanel(_versionButtonFocusNode);
    }
  }

  // ── 弹幕：开关 / 加载 / 配置 ──

  /// 「显示调节」组合面板：字幕段 + 弹幕段（弹幕三值读写设置）。
  Widget _buildDisplayAdjustPanel() {
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    return DisplayAdjustPanel(
      subtitleScale: _subtitleScale,
      subtitleMarginY: _subtitleMarginY,
      subtitleDelayMs: _subtitleDelayMs,
      subtitleDelayEnabled: _activeSubtitleIndex != null,
      subtitleStyleDisabled: _erikaActiveSubtitleIsBitmap(),
      glassEnabled: _glassUiOn,
      onSubtitleScaleChanged: _onSubtitleScaleChanged,
      onSubtitleMarginChanged: _onSubtitleMarginYChanged,
      onSubtitleDelayChanged: _onSubtitleDelayChanged,
      onSubtitleReset: _onSubtitleStyleReset,
      danmakuSpeed: s.danmakuSpeed,
      danmakuFontSize: s.danmakuFontSize,
      danmakuOpacity: s.danmakuOpacity,
      onDanmakuSpeedChanged: _onDanmakuSpeedChanged,
      onDanmakuFontSizeChanged: _onDanmakuFontSizeChanged,
      onDanmakuOpacityChanged: _onDanmakuOpacityChanged,
      onDanmakuReset: () {
        notifier.update(
          danmakuSpeed: 0.7,
          danmakuFontSize: 0.5,
          danmakuOpacity: 0.8,
        );
        unawaited(_applyErikaDanmakuConfig());
      },
      focusNode: _selectorFirstFocusNode,
    );
  }

  /// 当前激活字幕是否为 PGS/VobSub/DVB 位图字幕。
  bool get _activeSubtitleIsBitmap {
    final idx = _activeSubtitleIndex;
    if (idx == null || idx < 0) return false;
    final pos = _embySubtitleStreams.indexWhere((s) => s.index == idx);
    if (pos < 0) return false;
    return PlayerScreen.isBitmapSubtitleCodec(_embySubtitleStreams[pos].codec);
  }

  /// 当前引擎 Erika 且激活字幕为位图（PGS/VobSub/DVB）→ 样式/位置/延迟不可调。
  ///
  /// 位图字幕由 Erika 以原生尺寸/位置合成，libass 样式/缩放对其无效。
  ///
  /// 621：**只限 Erika**（回退「扩展到 MPV」的尝试）。
  /// 766 起 `subtitleStyleDisabled` 只隐藏大小/位置两行（面板拆分粒度），
  /// **延迟行保留**——Erika 0.3.9 引擎级 `setSubtitleDelay` 对位图同样生效，
  /// 与 mpv `sub-delay`（手册只说样式/位置 *cannot be changed for
  /// fundamental reasons*，时间轴不受限）语义一致。
  ///
  /// MPV + 位图：保持面板可操作（大小/位置对位图无效但无害，延迟有效）。
  bool _erikaActiveSubtitleIsBitmap() =>
      _currentEngine == PlayerEngine.erika && _activeSubtitleIsBitmap;

  /// 766：锁屏/控制中心上一集/下一集按钮 → 复用播放页既有切集逻辑
  ///（与 TV 底栏 skip_previous/skip_next 完全同语义：边界处 no-op）。
  void _onSystemMediaNavigation(String command) {
    if (!mounted || !_canControlPlayback || !_hasEpisodeList) return;
    final index = switch (command) {
      'previous' => _currentEpisodeIndex - 1,
      'next' => _currentEpisodeIndex + 1,
      _ => -1,
    };
    if (index < 0 || index >= _episodes.length) return;
    unawaited(_switchToEpisode(index));
  }

  /// 766：把当前片名/剧名/季集/封面推到系统 Now Playing（锁屏/控制中心）。
  ///
  /// 引擎自带播放/暂停/进度遥控，这里只补元数据 + 上/下集按钮可用性。
  /// 封面取缓存（不阻塞播放；无缓存则仅推文字元数据）。
  Future<void> _pushNowPlayingInfo() async {
    final player = _player;
    if (player is! ErikaSystemMediaPlayer) return;
    // PlayerAdapter 与能力接口无继承关系（Dart 不提升）→ 显式转型。
    final systemPlayer = player as ErikaSystemMediaPlayer;
    final episode = _hasEpisodeList &&
            _currentEpisodeIndex >= 0 &&
            _currentEpisodeIndex < _episodes.length
        ? _episodes[_currentEpisodeIndex]
        : null;
    final title = _currentEpisodeTitle;
    if (title.isEmpty) return;
    final album = episode != null && episode.season > 0
        ? '第 ${episode.season} 季 · 第 ${episode.number} 集'
        : null;
    Uint8List? artwork;
    final poster = episode?.poster ?? '';
    if (poster.isNotEmpty) {
      try {
        final cached = await HimiImageCacheManager.instance.getFileFromCache(poster);
        if (cached != null) artwork = await cached.file.readAsBytes();
      } catch (_) {
        // 封面不可得不阻塞元数据。
      }
    }
    if (!mounted) return;
    await systemPlayer.setNowPlaying(
      title: title,
      artist: episode?.seriesName.isNotEmpty == true ? episode!.seriesName : null,
      album: album,
      artwork: artwork,
    );
    await systemPlayer.setSystemMediaNavigation(
      previousEnabled: _currentEpisodeIndex > 0,
      nextEnabled: _currentEpisodeIndex + 1 < _episodes.length,
    );
  }

  // ── Erika 原生弹幕（引擎内 GPU 合成）──────────────────────

  /// 把当前已解析弹幕 + 开关 + 配置喂给 Erika 原生弹幕（仅 Erika 档生效）。
  void _applyErikaDanmaku() {
    if (_currentEngine != PlayerEngine.erika) return;
    final p = _player;
    if (p is! ErikaDanmakuPlayer) return;
    final danmaku = p as ErikaDanmakuPlayer;
    unawaited(danmaku.setDanmakuEnabled(_danmakuOn));
    unawaited(danmaku.loadDanmakuJsonString(_danmakuJson()));
    unawaited(_applyErikaDanmakuConfig());
  }

  /// 弹幕列表 → Erika JSON：`[{time, content, type, color}]`。
  String _danmakuJson() => PlayerScreen.danmakuJsonFor(_danmakuComments);

  /// 显示调节/弹幕配置 → Erika `setDanmakuConfig`（引擎内部 50ms 合并）。
  Future<void> _applyErikaDanmakuConfig() async {
    if (_currentEngine != PlayerEngine.erika) return;
    final p = _player;
    if (p is! ErikaDanmakuPlayer) return;
    final s = ref.read(settingsProvider);
    await (p as ErikaDanmakuPlayer).setDanmakuConfigHimi(
      fontSize: DanmakuOverlay.baseFontSize * s.danmakuFontSize,
      opacity: s.danmakuOpacity,
      scrollDurationSeconds: s.danmakuSpeed > 0 ? 8.0 / s.danmakuSpeed : 8.0,
      displayArea: 1.0,
      maxLinesPerMode: s.danmakuScrollRows,
      // 698：设置页删除「限制同屏数量」→ 恒不限制（Erika 引擎侧保留该参数）。
      maxQuantity: null,
      blockTop: s.danmakuBlockTop,
      blockBottom: s.danmakuBlockBottom,
      blockWords: s.danmakuBlockWords
          .split(',')
          .map((w) => w.trim())
          .where((w) => w.isNotEmpty)
          .toList(),
    );
  }

  void _onDanmakuSpeedChanged(double v) {
    ref.read(settingsProvider.notifier).update(danmakuSpeed: v);
    unawaited(_applyErikaDanmakuConfig());
  }

  void _onDanmakuFontSizeChanged(double v) {
    ref.read(settingsProvider.notifier).update(danmakuFontSize: v);
    unawaited(_applyErikaDanmakuConfig());
  }

  void _onDanmakuOpacityChanged(double v) {
    ref.read(settingsProvider.notifier).update(danmakuOpacity: v);
    unawaited(_applyErikaDanmakuConfig());
  }

  /// 底栏弹幕钮：翻转开关（不占选择器面板；关掉其他已开面板）。
  void _toggleDanmaku() {
    _resetHideTimer();
    setState(() {
      _showSubtitleMenu = false;
      _showKernelMenu = false;
      _showAudioMenu = false;
      _showSpeedMenu = false;
      _showSubtitleStyleMenu = false;
      _showEpisodeMenu = false;
      _showVersionMenu = false;
      _danmakuOn = !_danmakuOn;
    });
    if (_danmakuOn) {
      _loadDanmaku();
    } else {
      _cancelDanmakuRetry();
      // 698 N62：关闭即清屏（Windows「关了还在显示」修复）——Qt 推送层
      // 清缓存 + 推空窗；下次开启 reset 全量重发。
      _qtDanmakuPushedKeys.clear();
      _qtDanmakuGen = -1;
      _qtDanmakuLastPosMs = 0;
    }
    // Erika 档：开关直接下发引擎原生弹幕
    if (_currentEngine == PlayerEngine.erika) {
      final p = _wrappedAdapter<ErikaPlayerAdapter>();
      if (p != null) unawaited(p.setDanmakuEnabled(_danmakuOn));
    }
    _syncNativePanelData();
  }

  /// 694 S2：mpv 属性路由（Windows Qt 走管道命令；安卓/鸿蒙走会话）。
  /// 699：给当前播放引擎下发 User-Agent（媒体中转网关 UA 白名单拦截，
  /// 见 kEmbyUserAgent）。mpv 走 user-agent 流选项；mdk/Erika 走桥接
  ///（avformat/avio.user_agent / 请求头）。
  void _applyPlaybackUserAgent(String ua) {
    final player = _player;
    if (player is PlayerCoreBridge) {
      player.applyUserAgent(ua);
      return;
    }
    unawaited(_setMpvProperty('user-agent', ua));
  }

  Future<void> _setMpvProperty(String name, String value) async {
    final qt = MpvSessionPlatform.activeQtAdapter;
    if (defaultTargetPlatform == TargetPlatform.windows &&
        qt != null &&
        qt.isAlive) {
      qt.setMpvProperty(name, value);
      return;
    }
    _player.setProperty(name, value);
  }

  /// 694 回读校验：实时读 mpv 属性（区分「写入成功」vs「真挂载」）。
  Future<String?> _readMpvProperty(String name) async {
    // 防御：引擎切换期跳过回读——半初始化引擎 getProperty 可能 native 崩
    // （MDK→其它引擎闪退嫌疑点）；跳过则退回乐观校验。
    if (_switchingKernel || _switchingEngine) return null;
    final qt = MpvSessionPlatform.activeQtAdapter;
    if (defaultTargetPlatform == TargetPlatform.windows &&
        qt != null &&
        qt.isAlive) {
      return qt.readProperty(name);
    }
    final p = _player;
    return p is MpvPlayerAdapter ? p.readProperty(name) : null;
  }

  /// 695：视频流口径网速——mpv `cache-speed`（缓存↔网络 I/O 速率，字节/秒，
  /// 严格视频流加载速度）。非 MPV/读取失败/引擎切换中 → null 回落整机口径。
  Future<double?> _readVideoStreamRate() async {
    final raw = await _readMpvProperty('cache-speed');
    if (raw == null || raw.isEmpty) return null;
    return double.tryParse(raw);
  }

  /// 695：媒体信息刷新（5s 节流；[force] 跳过节流——详情预热用）——
  /// 徽章 + 详情条目同源收集；仅非房间模式。
  Future<void> _refreshMediaInfo({bool force = false}) async {
    if (widget.roomCode != null) return;
    final now = DateTime.now();
    if (!force &&
        now.difference(_lastBadgeRefresh) < const Duration(seconds: 5)) {
      return;
    }
    _lastBadgeRefresh = now;
    final summary = await _collectMediaInfoSummary();
    if (!mounted) return;
    setState(() {
      _mediaBadges = summary.badges;
      _mediaInfoGroups = summary.groups;
    });
  }

  /// 695：全量「视频详细信息」（点信息按钮现采——属性回读较重，不进轮询）。
  /// 仿 mpv `i` 统计页四段；**Emby 主数据源**（产品拍板「都能从 emby 获取
  /// 到」），mpv 属性回读兜底；音频三源兜底（修「少了音频组」）。
  Future<MediaInfoSummary> _collectMediaInfoSummary() async {
    final info = _player.mediaInfo;
    final title =
        PlayerScreen.mediaTitleAt(_episodes, _currentEpisodeIndex);
    final item = _currentMediaItem;
    final emby = item == null
        ? mediaInfoFromPlayer(info, fileName: title)
        : mediaInfoFromEmby(item,
            fileName: title, sourceId: _activeMediaSourceId);
    final props = <String, String?>{};
    for (final name in const [
      'file-size',
      'file-format',
      'container-fps',
      'current-vo',
      'current-gpu-context',
      'display-fps',
      'frame-drop-count',
      'decoder-frame-drop-count',
      'hwdec-current',
      'video-params/pixelformat',
      'video-params/colormatrix',
      'video-params/primaries',
      'video-params/gamma',
      'video-params/sig-peak',
      'video-params/min-luma',
      'video-params/max-luma',
      'video-params/max-cll',
      'audio-codec',
      'audio-params/channels',
      'audio-params/samplerate',
      'audio-bitrate',
      'cache-used',
      'cache-duration',
    ]) {
      props[name] = await _readMpvProperty(name);
    }
    double? pnum(String k) => double.tryParse(props[k] ?? '');
    // mpv `video-params/max-cll` 形如 "1300/1080"（MaxCLL/MaxFALL）。
    final cllParts = (props['video-params/max-cll'] ?? '').split('/');
    final cacheBytes = int.tryParse(props['cache-used'] ?? '');
    final cacheSec = pnum('cache-duration');
    final src = MediaInfoSource(
      fileName: emby.fileName,
      fileBytes: emby.fileBytes ?? int.tryParse(props['file-size'] ?? ''),
      container: emby.container ?? props['file-format'],
      cacheText: cacheBytes == null
          ? null
          : '${(cacheBytes / (1 << 20)).toStringAsFixed(2)} MiB'
              '${cacheSec == null ? '' : ' (${cacheSec.toStringAsFixed(1)} sec)'}',
      vo: props['current-vo'],
      gpuContext: props['current-gpu-context'],
      refreshRateHz: pnum('display-fps'),
      droppedDecoder: int.tryParse(props['decoder-frame-drop-count'] ?? ''),
      droppedOutput: int.tryParse(props['frame-drop-count'] ?? ''),
      videoCodecDesc: emby.videoCodecDesc,
      hwdec: props['hwdec-current'],
      fps: emby.fps ?? pnum('container-fps'),
      width: emby.width,
      height: emby.height,
      pixelFormat: props['video-params/pixelformat'] ?? emby.pixelFormat,
      colorMatrix: props['video-params/colormatrix'],
      primaries: props['video-params/primaries'],
      transfer: props['video-params/gamma'],
      // 695：HDR10 亮度修「值恒为 0」——max-cll 仅 >0 显示（hdr10LumaText）。
      hdr10Text: hdr10LumaText(
        minLuma: pnum('video-params/min-luma'),
        maxLuma: pnum('video-params/max-luma'),
        sigPeak: pnum('video-params/sig-peak'),
        maxCll: double.tryParse(cllParts.isNotEmpty ? cllParts[0] : ''),
        maxFall: double.tryParse(cllParts.length > 1 ? cllParts[1] : ''),
      ),
      videoBitrateBps: emby.videoBitrateBps,
      // 音频三源：Emby（详情页）→ mpv 运行时 → 引擎 mediaInfo
      audioCodecDesc: emby.audioCodecDesc ??
          codecShortName(props['audio-codec']),
      channels: emby.channels ??
          int.tryParse(props['audio-params/channels'] ?? ''),
      sampleRateHz: emby.sampleRateHz ??
          int.tryParse(props['audio-params/samplerate'] ?? ''),
      audioBitrateBps:
          emby.audioBitrateBps ?? int.tryParse(props['audio-bitrate'] ?? ''),
    );
    // 徽章：Emby 主源、运行时兜底、六项全显（产品拍板）。
    final embyBadge = item == null
        ? const MediaBadgeSource()
        : badgeSourceFromEmby(item, sourceId: _activeMediaSourceId);
    final videos = info.video;
    final v = videos.isNotEmpty ? videos.first : null;
    final badges = buildMediaBadges(MediaBadgeSource(
      width: embyBadge.width > 0 ? embyBadge.width : (v?.width ?? 0),
      height: embyBadge.height > 0 ? embyBadge.height : (v?.height ?? 0),
      doviProfile: embyBadge.dvProfileLabel != null ? 0 : (v?.doviProfile ?? 0),
      dvProfileLabel: embyBadge.dvProfileLabel,
      hdr10: embyBadge.hdr10 || props['video-params/gamma'] == 'pq',
      hlg: embyBadge.hlg || props['video-params/gamma'] == 'hlg',
      codecName: embyBadge.codecName ?? v?.codec,
      fps: embyBadge.fps ?? pnum('container-fps'),
      bitRateBps: embyBadge.bitRateBps > 0
          ? embyBadge.bitRateBps
          : (v?.bitRate ?? 0),
      fileBytes: embyBadge.fileBytes ?? int.tryParse(props['file-size'] ?? ''),
    ));
    return MediaInfoSummary(
      badges: badges,
      groups: buildMediaInfoGroups(src),
    );
  }

  /// 695：媒体信息预格式化 JSON（badges + groups，四壳解析渲染；仅非房间）。
  String? get _mediaInfoJson {
    if (widget.roomCode != null) return null;
    if (_mediaBadges.isEmpty && _mediaInfoGroups.isEmpty) return null;
    return jsonEncode({
      'badges': _mediaBadges,
      'groups': [for (final g in _mediaInfoGroups) g.toJson()],
    });
  }

  /// 695：打开「视频详细信息」面板（仅非房间；底栏最右信息按钮）。
  Future<void> _openVideoInfoSheet() async {
    if (widget.roomCode != null) return;
    final summary = await _collectMediaInfoSummary();
    if (!mounted || widget.roomCode != null) return;
    setState(() => _mediaInfoGroups = summary.groups);
    unawaited(showVideoInfoSheet(context, summary));
  }

  /// 最近 mpv 错误日志（抓着色器编译失败）。
  List<String> _recentMpvErrors() {
    if (_switchingKernel || _switchingEngine) return const <String>[];
    final qt = MpvSessionPlatform.activeQtAdapter;
    if (defaultTargetPlatform == TargetPlatform.windows &&
        qt != null &&
        qt.isAlive) {
      return qt.recentMpvErrors();
    }
    final p = _player;
    return p is MpvPlayerAdapter ? p.recentMpvErrors() : const <String>[];
  }

  /// 694 S2：应用 Anime4K（守卫 → 解包 → glsl-shaders；签名不变则跳过）。
  /// 调用时机：初始化 / 尺寸就绪 / 500ms 节拍签名检查 / 设置变更。
  /// 766 阶段 4：iOS/Erika 画质增强 → 引擎原生超分（不走 glsl-shaders）。
  ///
  /// 复用现有 Anime4K 设置（follow 档）或 iOS 独立档（MetalFX/VSR/FSR1），
  /// 发到引擎并回读状态——`inactive` 原因透出到面板（条件不满足别静默）。
  Future<void> _applyErikaUpscaler({bool force = false}) async {
    final settings = ref.read(settingsProvider);
    final mode = resolveErikaUpscaler(
      enabled: settings.anime4kEnabled,
      choice: ErikaUpscalerChoice.fromId(settings.erikaUpscalerChoice),
      mode: Anime4KMode.fromId(settings.anime4kMode),
      quality: Anime4KQuality.fromId(settings.anime4kQuality),
    );
    final sig = '${mode.name}|${settings.anime4kEnabled}|'
        '${settings.erikaUpscalerChoice}';
    if (!force && sig == _erikaUpscalerSig) return;
    _erikaUpscalerSig = sig;

    final player = _player;
    if (player is! ErikaUpscalerPlayer) return;
    final upscaler = player as ErikaUpscalerPlayer;
    await upscaler.setUpscaler(mode);
    final status = await upscaler.getUpscalerStatus();
    final label = erikaUpscalerStatusLabel(mode: mode, status: status);
    if (_anime4kStatus != label) {
      _anime4kStatus = label;
      if (mounted && !_disposed) _syncNativePanelData();
    }
    LogService().log('Anime4K', 'Erika $label');
  }

  String _erikaUpscalerSig = '';

  Future<void> _applyAnime4K({bool force = false}) async {
    final settings = ref.read(settingsProvider);
    // 766 阶段 4：iOS/Erika 不走 mpv glsl-shaders——画质增强统一映射到
    // Erika 原生超分（Anime4K CNN / ArtCNN / MetalFX / VSR / FSR1）。
    if (_currentEngine == PlayerEngine.erika) {
      return _applyErikaUpscaler(force: force);
    }
    // 698 单选互斥：选了动态亮度增强 → glsl-shaders 由 [_applySdrToHdr]
    // 接管，Anime4K 不挂（同槽冲突）；状态行标注。
    if (settings.dynamicBrightness) {
      const status = '关（单选 动态亮度增强）';
      if (_anime4kStatus != status) {
        _anime4kStatus = status;
        if (mounted && !_disposed) _syncNativePanelData();
      }
      return;
    }
    final mpv = _player;
    final size = _videoNativeSize;
    final sig = '${settings.anime4kEnabled}|${settings.decodeMode}|'
        '${settings.anime4kMode}|'
        '${settings.anime4kQuality}|${settings.anime4kIn4k}|'
        '${settings.anime4kOnHdr}|${size?.width ?? 0}x${size?.height ?? 0}|'
        '${mpv is MpvPlayerAdapter ? mpv.isHdrContent : false}';
    // 签名先于门控更新：否则门控早退不更新签名 → 切档后签名陈旧漏重放。
    if (!force && sig == _anime4kSig) return;
    _anime4kSig = sig;
    // 694：Anime4K 仅 HW（copy-back）档生效——HW+（Direct Surface）帧锁在
    // Surface 跑不了着色器，SW 按规则也禁用。非 HW 档时清空 + 标注原因。
    if (settings.anime4kEnabled && settings.decodeMode != 'hw') {
      const status = '已禁用：仅 HW 档生效';
      await _setMpvProperty('glsl-shaders', '');
      if (_anime4kStatus != status) {
        _anime4kStatus = status;
        if (mounted && !_disposed) _syncNativePanelData();
      }
      return;
    }
    // 694 真机回归：ArtCNN 命中不安全尺寸（高%8≠0）→ 临时降 C+（设置不动）。
    final setMode = Anime4KMode.fromId(settings.anime4kMode);
    // 最佳已知尺寸：实测优先，回退 mediaInfo（prepare 后即可用，早于
    // `_videoNativeSize`）。尺寸未知（≤0）时 isArtCnnUnsafe 判不安全 → 降 C+。
    var videoWidth = size?.width.toInt() ?? 0;
    var videoHeight = size?.height.toInt() ?? 0;
    if (videoHeight <= 0) {
      final mi = _readMediaInfoVideoSize();
      videoWidth = mi?.width.toInt() ?? 0;
      videoHeight = mi?.height.toInt() ?? 0;
    }
    final effectiveMode = Anime4KResolve.resolveEffectiveMode(
      mode: setMode,
      videoHeight: videoHeight,
    );
    final result = await Anime4KPipeline.apply(
      enabled: settings.anime4kEnabled,
      mode: effectiveMode,
      quality: Anime4KQuality.fromId(settings.anime4kQuality),
      in4k: settings.anime4kIn4k,
      onHdr: settings.anime4kOnHdr,
      videoWidth: videoWidth,
      videoHeight: videoHeight,
      isHdrContent: mpv is MpvPlayerAdapter ? mpv.isHdrContent : false,
      setProperty: _setMpvProperty,
      readProperty: _readMpvProperty,
      recentErrors: _recentMpvErrors,
    );
    var status = result.statusLabel;
    if (effectiveMode != setMode && result.applied) {
      // 标注临时降档（设置仍是 artcnn，仅本片源临时用 C+）。
      status = '$status（ArtCNN 临时降档：片源高%8≠0）';
    }
    if (_anime4kStatus != status) {
      _anime4kStatus = status;
      // 694 真机回归：状态变了必须推送到原生面板——否则 A4K 行冻结在旧值
      // （开关已开、着色器已设进 mpv，但面板仍显示「关」）。走
      // `_syncNativePanelData` → `applyNativePanelData` → `_nativeUiExtras`
      // → `_buildNativePlayerState`（顶层 anime4kStatus）→ 各壳面板。
      if (mounted && !_disposed) _syncNativePanelData();
    }
    LogService().log('Anime4K', status);
  }

  /// 694 M3：弹幕弹窗共用控制器工厂（Flutter sheet / QML / Android 面板）。
  ///
  /// 按「服务器 + 单集」签名缓存，换集/换源自动重建；无可用弹幕源
  /// 返回 null（调用方提示去配置）。
  DanmakuSearchController? _danmakuPanelController() {
    final fileName = _danmakuMatchFileName();
    if (fileName == null) return null;
    // 与 _loadDanmaku 的服务器循环一致：按优先级取第一个可用弹幕源。
    final settings = ref.read(settingsProvider);
    final servers = settings.danmakuServers
        .where((e) => e.enabled)
        .toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    DandanplayClient? client;
    for (final srv in servers) {
      final c = _danmakuClientFor(srv.baseUrl);
      if (c.isConfigured) {
        client = c;
        break;
      }
    }
    if (client == null) return null;
    final cacheKey =
        _currentEpisodeIndex >= 0 && _currentEpisodeIndex < _episodes.length
            ? _episodes[_currentEpisodeIndex].id
            : widget.itemId;
    final itemKey = DanmakuMatchKeys.item(client.rawBaseUrl, cacheKey);
    final nameKey = DanmakuMatchKeys.name(fileName);
    final signature = '$itemKey|$nameKey';
    final existing = _dmPanelController;
    if (existing != null && _dmPanelSignature == signature) return existing;
    existing?.dispose();
    final controller = DanmakuSearchController(
      client: client,
      itemKey: itemKey,
      nameKey: nameKey,
      fileName: fileName,
      episodeNumber: _currentEpisodeNumber,
    );
    _dmPanelController = controller;
    _dmPanelSignature = signature;
    return controller;
  }

  /// 694 M3：原生壳「搜索」——结果/错误镜像进状态快照推送。
  Future<void> _searchDanmakuFromPanel(String keyword) async {
    final controller = _danmakuPanelController();
    if (controller == null) return;
    // 空关键词 = 用预填标题（TV 无输入法，D-pad 直接触发搜索）。
    final kw = keyword.trim().isEmpty
        ? (_danmakuSearchKeyword() ?? '')
        : keyword;
    setState(() => _dmSearching = true);
    _syncNativePanelData();
    await controller.search(kw);
    if (!mounted || _disposed) return;
    _dmSearching = false;
    _dmSearchError = controller.error ?? '';
    _dmSearchResults
      ..clear()
      ..addAll(controller.results.map(
        (c) => NativeDanmakuSearchResult(
          episodeId: c.episodeId,
          animeTitle: c.animeTitle,
          episodeTitle: c.episodeTitle,
        ),
      ));
    setState(() {});
    _syncNativePanelData();
  }

  /// 694 M3：原生壳「绑定」候选（manual 记忆 + 立即重载）。
  Future<void> _bindDanmakuFromPanel(int episodeId) async {
    final controller = _danmakuPanelController();
    if (controller == null) return;
    MatchCandidate? candidate;
    for (final c in controller.results) {
      if (c.episodeId == episodeId) {
        candidate = c;
        break;
      }
    }
    candidate ??= MatchCandidate(episodeId: episodeId);
    await controller.bind(candidate);
    if (!mounted || _disposed) return;
    _dmBindingLabel = controller.bindingLabel;
    _dmSearchError = '';
    setState(() {});
    _syncNativePanelData();
    unawaited(_loadDanmaku(force: true));
  }

  /// 694 M3：原生壳「解除绑定」（回自动匹配）。
  Future<void> _unbindDanmakuFromPanel() async {
    final controller = _danmakuPanelController();
    if (controller == null) return;
    await controller.unbind();
    if (!mounted || _disposed) return;
    _dmBindingLabel = controller.bindingLabel;
    setState(() {});
    _syncNativePanelData();
    unawaited(_loadDanmaku(force: true));
  }

  /// 694 M3：刷新弹幕弹窗绑定文案（加载成功/换集后调用）。
  Future<void> _refreshDanmakuBindingLabel() async {
    final controller = _danmakuPanelController();
    if (controller == null) return;
    await controller.load();
    if (!mounted || _disposed) return;
    if (_dmBindingLabel != controller.bindingLabel) {
      _dmBindingLabel = controller.bindingLabel;
    }
  }

  /// 694 M3：点击弹幕按钮 → 弹幕弹窗（动效开关 + 绑定状态 + 搜索/换绑）。
  ///
  /// 弹窗内含开关（不再直接 toggle）；搜索/绑定由 [DanmakuSearchController]
  /// 完成，绑定写入匹配记忆后经「记忆优先」加载路径立即生效。
  void _openDanmakuPanel() {
    _resetHideTimer();
    final fileName = _danmakuMatchFileName();
    if (fileName == null) {
      _danmakuSnack('影片信息未就绪，稍后再试');
      return;
    }
    final controller = _danmakuPanelController();
    if (controller == null) {
      _danmakuSnack('请先在 设置 → 弹幕配置 填写弹幕 API 地址');
      return;
    }
    unawaited(controller.load());
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DanmakuControlSheet(
        controller: controller,
        danmakuOn: _danmakuOn,
        onToggle: _toggleDanmaku,
        onReload: () => unawaited(_loadDanmaku(force: true)),
        prefillKeyword: _danmakuSearchKeyword() ?? '',
        currentEpisodeNumber: _currentEpisodeNumber,
        onOpenSettings: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const DanmakuConfigScreen(),
            ),
          );
        },
      ),
    );
  }

  /// 取（或按地址重建）弹幕客户端。
  DandanplayClient _danmakuClientFor(String baseUrl) {
    final key = DandanplayClient.normalizeBaseUrl(baseUrl) ?? '';
    final existing = _danmakuClient;
    if (existing != null && _danmakuClientKey == key) return existing;
    final client = DandanplayClient(baseUrl: key);
    _danmakuClient = client;
    _danmakuClientKey = key;
    return client;
  }

  /// 匹配用文件名：剧集 `剧名.SxxExx` / 电影单集名。
  String? _danmakuMatchFileName() {
    if (_currentEpisodeIndex < 0 || _currentEpisodeIndex >= _episodes.length) {
      return null;
    }
    final ep = _episodes[_currentEpisodeIndex];
    return DanmakuMatcher.resolve(
      name: ep.name,
      seriesName: ep.seriesName,
      season: ep.season,
      number: ep.number,
    );
  }

  /// 「剧名.SxxExx」标准格式（619）。
  ///
  /// Emby 的 `ep.name` 常含字幕组标签（`[ANi]`、`[Lilith-Raws]` 等），
  /// `_danmakuMatchFileName()` 走 `DanmakuMatcher.resolve` 会优先用
  /// **path / 单集名**，导致 match 返回 0 命中（实测 `[ANi] xxx - 01` →
  /// isMatched=false, 0 条）→ 必然落到 search 兜底（实测 105 个候选串行试）。
  ///
  /// 用**纯剧名 + 标准集号**（`葬送的芙莉莲.S01E01`）重试 match 可精确
  /// 命中（实测 isMatched=true，1 条候选），完全跳过 search。
  String? _danmakuSeriesMatchFileName() {
    if (_currentEpisodeIndex < 0 || _currentEpisodeIndex >= _episodes.length) {
      return null;
    }
    final ep = _episodes[_currentEpisodeIndex];
    final series = ep.seriesName.trim().isNotEmpty ? ep.seriesName : ep.name;
    if (series.isEmpty || ep.season <= 0 || ep.number <= 0) return null;
    return DanmakuMatcher.fromEpisode(
      name: ep.name,
      seriesName: series,
      season: ep.season,
      number: ep.number,
    );
  }

  /// 搜索兜底关键词：剧集优先用剧名，电影用片名；清洗发布标签后
  /// 供 `search/episodes` 使用。无可用名返回 null。
  String? _danmakuSearchKeyword() {
    if (_currentEpisodeIndex < 0 || _currentEpisodeIndex >= _episodes.length) {
      return null;
    }
    final ep = _episodes[_currentEpisodeIndex];
    final raw = ep.seriesName.trim().isNotEmpty ? ep.seriesName : ep.name;
    final cleaned = DanmakuMatcher.cleanTitle(raw);
    return cleaned.isEmpty ? null : cleaned;
  }

  /// 当前集号（无 = 0），供候选排序。
  int get _currentEpisodeNumber =>
      _currentEpisodeIndex >= 0 && _currentEpisodeIndex < _episodes.length
          ? _episodes[_currentEpisodeIndex].number
          : 0;

  /// 有序候选 episodeId（错源排除 + 集号优先 + 同桶相似度，
  /// 详见 [DanmakuCandidateSelector]）。
  List<int> _orderedDanmakuCandidates(
    List<MatchCandidate> matched,
    List<MatchCandidate> searched, {
    String title = '',
  }) =>
      DanmakuCandidateSelector.ordered(
        matched,
        searched,
        episodeNumber: _currentEpisodeNumber,
        year: widget.year,
        kind: widget.kind,
        isAnimation: widget.isAnimation,
        title: title,
      );

  /// 依次尝试候选 episodeId，返回首个「非空弹幕」结果；全部失败/为空 → null。
  /// 单个候选 500/网络/空结果静默跳过（记日志），成功结果入缓存。
  Future<({int id, List<DanmakuComment> comments})?> _tryDanmakuCandidates(
    DandanplayClient client,
    List<int> ids,
    int seq,
  ) async {
    for (final id in ids) {
      try {
        final key = id.toString();
        final cached = DanmakuCaches.comments.get(key);
        final comments = cached ?? await client.fetchComments(id);
        if (!mounted || seq != _danmakuLoadSeq) return null;
        if (comments.isNotEmpty) {
          if (cached == null) DanmakuCaches.comments.put(key, comments);
          return (id: id, comments: comments);
        }
      } catch (e) {
        LogService().log('Danmaku', 'candidate $id failed: $e');
      }
      if (!mounted || seq != _danmakuLoadSeq) return null;
    }
    return null;
  }

  /// 用**单个**弹幕服务器完成：匹配记忆 → 缓存命中 → match → search →
  /// 逐候选尝试。
  ///
  /// 返回命中的弹幕；无命中/被取消返回 null（调用方决定换下一个服务器）。
  Future<({int id, List<DanmakuComment> comments})?> _loadDanmakuFromClient({
    required DandanplayClient client,
    required String fileName,
    required String cacheKey,
    required int seq,
  }) async {
    ({int id, List<DanmakuComment> comments})? found;
      // 2) 自动命中时回填记忆用的候选标题（memory 命中/缓存命中时为空）。
      List<MatchCandidate> rememberedCandidates = const [];
      // 0) 匹配记忆（694 M2）：持久绑定优先——冷启动免整套 match/search。
      //    命中后取弹幕失败/为空 → **立即作废**回落自动匹配（防绑错卡死）。
      final memory = DanmakuCaches.matchMemory;
      final memItemKey = DanmakuMatchKeys.item(client.rawBaseUrl, cacheKey);
      final memNameKey = DanmakuMatchKeys.name(fileName);
      DanmakuMatchRecord? remembered =
          await memory.get(itemKey: memItemKey, nameKey: memNameKey);
      if (remembered != null) {
        found = await _tryDanmakuCandidates(client, [remembered.episodeId], seq);
        if (!mounted || seq != _danmakuLoadSeq) return null;
        if (found != null) {
          await memory.put(
            itemKey: memItemKey,
            nameKey: memNameKey,
            record: remembered,
          );
          return found;
        }
        await memory.remove(itemKey: memItemKey, nameKey: memNameKey);
        LogService().log('Danmaku', '匹配记忆失效（弹幕为空/失败），回落自动匹配');
      }

      // 1) 复用上次成功的 episodeId（坏源已不复用：失败会继续找其它候选）
      final cachedId = DanmakuCaches.episode.get(cacheKey);
      if (cachedId != null) {
        found = await _tryDanmakuCandidates(client, [cachedId], seq);
        if (!mounted || seq != _danmakuLoadSeq) return null;
      }

      // 2) 并行 match + 搜索，合并后按「全局集号命中优先 + 错源排除」逐候选试。
      //    并行可省一次串行往返；match 瞬时失败不致命。
      if (found == null) {
        List<MatchCandidate> matched = const [];
        List<MatchCandidate> searched = const [];
        final keyword = _danmakuSearchKeyword();
        await Future.wait<void>([
          () async {
            try {
              matched = await client.match(fileName: fileName);
              // 619：Emby 单集名含字幕组标签时 resolve() 产物匹配不到
              //（实测 0 命中）→ 用「纯剧名.SxxExx」再试一次即可精确命中
              //（实测 isMatched=true, 1 条），完全跳过 105 候选的 search。
              if (matched.isEmpty) {
                final seriesFileName = _danmakuSeriesMatchFileName();
                if (seriesFileName != null && seriesFileName != fileName) {
                  matched = await client.match(fileName: seriesFileName);
                  LogService().log(
                    'Danmaku',
                    'match 重试（剧名+集号）: $seriesFileName → '
                        '${matched.length} 条',
                  );
                }
              }
            } on DanmakuApiException catch (e) {
              LogService()
                  .log('Danmaku', 'match failed: ${e.kind.name} ${e.message}');
            }
          }(),
          () async {
            if (keyword == null) return;
            try {
              searched = await client.searchEpisodes(
              keyword,
              episode: _currentEpisodeNumber,
            );
            } catch (e) {
              LogService().log('Danmaku', 'search failed: $e');
            }
          }(),
        ]);
        if (!mounted || seq != _danmakuLoadSeq) return null;

        rememberedCandidates = <MatchCandidate>[...matched, ...searched];
        final ordered = _orderedDanmakuCandidates(
          matched,
          searched,
          title: keyword ?? '',
        )
            .take(PlayerScreen.maxDanmakuCandidates)
            .toList(growable: false);
        found = await _tryDanmakuCandidates(client, ordered, seq);
        if (!mounted || seq != _danmakuLoadSeq) return null;
      }

      // 自动命中 → 写匹配记忆（694 M2）：下次冷启动免整套匹配。
      if (found != null) {
        final hitId = found.id;
        var animeTitle = '';
        var episodeTitle = '';
        for (final c in rememberedCandidates) {
          if (c.episodeId == hitId) {
            animeTitle = c.animeTitle;
            episodeTitle = c.episodeTitle;
            break;
          }
        }
        await memory.put(
          itemKey: memItemKey,
          nameKey: memNameKey,
          record: DanmakuMatchRecord(
            episodeId: hitId,
            animeTitle: animeTitle,
            episodeTitle: episodeTitle,
            source: DanmakuMatchSource.auto,
          ),
        );
      }
    return found;
  }

  /// 匹配 → 拉弹幕 → 渲染（失败回弹开关并轻提示）。
  /// episodeId 与弹幕列表均有进程内缓存（6h TTL，key 为单集 id，
  /// 换集不串缓存）。
  Future<void> _loadDanmaku({bool force = false}) async {
    if (_danmakuLoading) return;
    // 当前集弹幕已就绪：起播/恢复/重复触发不再重载（避免闪烁）。
    // force=true 用于静默重试，跳过该守卫。
    if (!force &&
        _danmakuComments.isNotEmpty &&
        _danmakuLoadedIndex == _currentEpisodeIndex) {
      return;
    }
    // P5/P2：服务器列表（老配置已自动迁移）。只要有一条可用就继续，
    // 真正「用哪条」由下面的优先级循环决定。
    final settings = ref.read(settingsProvider);
    final hasUsableServer = settings.danmakuServers
        .where((e) => e.enabled)
        .any((e) => DandanplayClient.normalizeBaseUrl(e.baseUrl) != null);
    if (!hasUsableServer) {
      if (mounted) {
        setState(() => _danmakuOn = false);
        _danmakuSnack('请先在 设置 → 弹幕配置 填写弹幕 API 地址');
      }
      return;
    }
    // 影片信息 / 集索引尚未就绪（初始化过早等）：静默跳过，
    // 待集就绪后的触发点再拉取，不弹提示、不关开关。
    final fileName = _danmakuMatchFileName();
    if (fileName == null) {
      LogService().log('Danmaku', 'skip: episode not ready');
      return;
    }
    final seq = ++_danmakuLoadSeq;
    setState(() {
      _danmakuLoading = true;
      // 重试时保留上一次弹幕（失败保留，观感不闪断）；换集正常加载才清空
      if (!force) _danmakuComments = const [];
    });
    try {
      // 单集 id 作缓存 key：换集后同 itemId 也可能指向不同节目
      final cacheKey =
          _currentEpisodeIndex >= 0 && _currentEpisodeIndex < _episodes.length
              ? _episodes[_currentEpisodeIndex].id
              : widget.itemId;
      ({int id, List<DanmakuComment> comments})? found;
      // P2（694 M4）：所有启用服务器**并发**搜索，严格优先级仲裁——
      // 高优先级命中立即采用；低优先级先到也要等高优先级定局；
      // 每源 15s 超时兜底（并发执行，总墙钟 ≈ 15s = 全局超时语义）。
      final servers = settings.danmakuServers
          .where((e) => e.enabled)
          .toList()
        ..sort((a, b) => a.priority.compareTo(b.priority));
      final winner = await runDanmakuServers<
          ({int id, List<DanmakuComment> comments})>(
        count: servers.length,
        timeout: const Duration(seconds: 15),
        run: (i) async {
          if (!mounted || seq != _danmakuLoadSeq) return null;
          final srv = servers[i];
          final c = _danmakuClientFor(srv.baseUrl);
          if (!c.isConfigured) return null;
          final hit = await _loadDanmakuFromClient(
            client: c,
            fileName: fileName,
            cacheKey: cacheKey,
            seq: seq,
          );
          if (hit != null) {
            LogService().log('Danmaku', '命中服务器: ${srv.name}（${srv.baseUrl}）');
          } else {
            LogService().log('Danmaku', '服务器无命中: ${srv.name}');
          }
          return hit;
        },
      );
      if (!mounted || seq != _danmakuLoadSeq) return;
      found = winner?.result;
      if (!mounted || seq != _danmakuLoadSeq) return;
      if (found == null) {
        throw const DanmakuApiException(
          DanmakuApiError.business,
          '未匹配到弹幕，点击弹幕按钮手动搜索',
        );
      }

      DanmakuCaches.episode.put(cacheKey, found.id);
      _cancelDanmakuRetry();
      setState(() {
        _danmakuComments = found!.comments;
        _danmakuLoadedIndex = _currentEpisodeIndex;
        _danmakuLoading = false;
      });
      // Erika 档：改由引擎原生 GPU 弹幕合成，喂已解析列表。
      _applyErikaDanmaku();
      // 694 M3：刷新弹幕弹窗的绑定文案（记忆/自动命中都可能变化）。
      unawaited(_refreshDanmakuBindingLabel());
      LogService().log('Danmaku',
          'loaded ${found.comments.length} (ep=${found.id}, $fileName)');
    } on DanmakuApiException catch (e) {
      if (!mounted || seq != _danmakuLoadSeq) return;
      LogService().log('Danmaku',
          'load failed: ${e.kind.name} ${e.message}${e.statusCode == null ? '' : ' (${e.statusCode})'}');
      _handleDanmakuFailure(_danmakuErrorText(e));
    } catch (e) {
      if (!mounted || seq != _danmakuLoadSeq) return;
      LogService().log('Danmaku', 'load failed: $e');
      _handleDanmakuFailure('弹幕加载失败');
    }
  }

  /// 失败统一处理：保留当前集已有弹幕（不闪断），按退避序列静默重试；
  /// 仅当当前集无任何弹幕且重试耗尽时才提示一次。
  void _handleDanmakuFailure(String message) {
    final hadComments = _danmakuComments.isNotEmpty &&
        _danmakuLoadedIndex == _currentEpisodeIndex;
    setState(() {
      _danmakuLoading = false;
      // 有旧弹幕则保留展示；无则保持空
      if (!hadComments) _danmakuComments = const [];
    });
    final canRetry = _danmakuRetryAttempt < _danmakuRetryDelaysSec.length;
    if (canRetry) {
      _scheduleDanmakuRetry();
    } else if (!hadComments) {
      _danmakuSnack(message);
    }
  }

  /// 按 [_danmakuRetryDelaysSec] 序列调度一次静默重试（force 重载）。
  void _scheduleDanmakuRetry() {
    if (_danmakuRetryAttempt >= _danmakuRetryDelaysSec.length) return;
    final delay = _danmakuRetryDelaysSec[_danmakuRetryAttempt];
    _danmakuRetryAttempt++;
    _danmakuRetryTimer?.cancel();
    _danmakuRetryTimer = Timer(Duration(seconds: delay), () {
      if (!mounted || !_danmakuOn) return;
      _loadDanmaku(force: true);
    });
  }

  /// 取消静默重试并复位计数（成功 / 换集 / 关弹幕 / 销毁）。
  void _cancelDanmakuRetry() {
    _danmakuRetryTimer?.cancel();
    _danmakuRetryTimer = null;
    _danmakuRetryAttempt = 0;
  }

  String _danmakuErrorText(DanmakuApiException e) {
    switch (e.kind) {
      case DanmakuApiError.notConfigured:
        return '请先在 设置 → 弹幕配置 填写弹幕 API 地址';
      case DanmakuApiError.network:
        return '弹幕服务连接失败';
      case DanmakuApiError.business:
        return e.message;
      case DanmakuApiError.http:
        final status = e.statusCode;
        if (status != null && status >= 500) {
          return '弹幕服务暂时不可用，请稍后重试';
        }
        return '弹幕加载失败：${e.message}';
      case DanmakuApiError.invalidResponse:
        return '弹幕加载失败：${e.message}';
    }
  }

  void _danmakuSnack(String message) {
    if (!mounted) return;
    showAppToast(context, message, duration: const Duration(seconds: 3));
  }

  void _onLockStateChanged() {
    if (mounted) setState(() {});
    _syncNativePanelData();
  }

  /// 应用倍速：立即生效 + 关闭面板 + 持久化入设置（换集/重启保持）。
  void _applySpeed(double speed) {
    setState(() {
      _speed = speed;
      _showSpeedMenu = false;
    });
    _player.playbackRate = speed;
    ref.read(settingsProvider.notifier).update(playbackSpeed: speed);
  }

  /// 手机版长按视频区：临时切 [speedBoostMultiplier]（不改设置）。
  void _onSpeedBoostStart() {
    if (_speedBoostActive || !_canControlPlayback) return;
    _speedBoostActive = true;
    _player.playbackRate = PlayerScreen.speedBoostMultiplier;
    setState(() {});
  }

  /// 松手/取消：恢复长按前的倍速 [_speed]。
  void _onSpeedBoostEnd() {
    if (!_speedBoostActive) return;
    _speedBoostActive = false;
    _player.playbackRate = _speed;
    setState(() {});
  }

  /// 启动真实下载速度计：平台不支持（counter 为 null）或连续读取失败时
  /// 保持 `_networkSpeedBps = null`，顶栏不渲染网速。
  /// 首个有效值/首次不可用各记一条日志，便于诊断设备兼容问题。
  void _startSpeedMeter() {
    final counter = createDefaultRxCounter();
    if (counter == null) {
      LogService().log('Speed', '数据源不支持，网速显示关闭');
      return;
    }
    var loggedFirst = false;
    var loggedNull = false;
    _speedMeter = NetworkSpeedMeter(
      counter: counter,
      // 695：MPV 用视频流口径（cache-speed = 缓存↔网络 I/O 速率，严格
      // 视频加载速度）；MDK/Erika 无此指标（_readMpvProperty 返回 null）
      // → 回落整机口径（播放时 ≈ 视频流下载量），网速不断显。
      streamRate: _readVideoStreamRate,
      onSpeed: (bps) {
        if (bps != null && !loggedFirst) {
          loggedFirst = true;
          LogService()
              .log('Speed', '首个网速采样: ${NetworkSpeedMeter.formatMBs(bps)}');
        } else if (bps == null && !loggedNull) {
          loggedNull = true;
          LogService().log('Speed', '连续读取失败，网速显示停止');
        }
        if (!mounted) return;
        setState(() => _networkSpeedBps = bps);
        final text = bps == null ? null : NetworkSpeedMeter.formatMBs(bps);
        if (text != _lastNativeNetworkText) {
          _lastNativeNetworkText = text;
          // 695：网速每秒都变——Qt 走轻量 patch（全量 _syncNativePanelData
          // 会重建整份剧集/弹幕数据，1Hz GUI 卡顿「跑一秒停顿一下」根因）；
          // 其余引擎维持全量（原生面板刷新频率低、无卡顿反馈）。
          final qt = MpvSessionPlatform.activeQtAdapter;
          if (defaultTargetPlatform == TargetPlatform.windows &&
              qt != null &&
              qt.isAlive) {
            qt.pushStatePatch({'networkSpeedText': text});
          } else {
            _syncNativePanelData();
          }
        }
      },
    )..start();
  }

  /// 左缘锁按钮：上锁（收起控制栏/菜单，屏蔽手势与热键）。
  void _lockScreen() {
    _lockController.lock();
    _autoHide.cancel();
    _releaseFocusFromControls();
    setState(() {
      _showControls = false;
      _showSubtitleMenu = false;
      _showKernelMenu = false;
      _showAudioMenu = false;
      _showDecodeModeMenu = false;
      _showSpeedMenu = false;
      _showSubtitleStyleMenu = false;
      _showEpisodeMenu = false;
      _showVersionMenu = false;
      _showSegmentMarkPanel = false;
      _skipPromptSegment = null;
    });
    _skipPromptTimer?.cancel();
  }

  /// 解锁并恢复控制栏。
  void _unlockScreen() {
    _lockController.unlock();
    setState(() => _showControls = true);
    _resetHideTimer();
  }

  void _toggleScreenLock() {
    if (_lockController.locked) {
      _unlockScreen();
    } else {
      _lockScreen();
    }
  }

  /// 视频区单击：锁定中仅浮现左缘解锁钮（顶栏/控制条被 locked 门禁），
  /// 否则收菜单/切换控制栏。
  void _onVideoAreaTap() {
    if (_lockController.locked) {
      setState(() => _showControls = true);
      _logControlsVisibility('锁定态点屏');
      _resetHideTimer();
      return;
    }
    if (_showSubtitleMenu ||
        _showAudioMenu ||
        _showKernelMenu ||
        _showDecodeModeMenu ||
        _showSpeedMenu ||
        _showSubtitleStyleMenu ||
        _showEpisodeMenu ||
        _showVersionMenu ||
        _showSegmentMarkPanel ||
        _showBrightnessBarNotifier.value ||
        _showVolumeBarNotifier.value) {
      _closeAllMenus();
    } else {
      _toggleControls();
    }
  }

  /// 694：MDK 硬编码硬解（忽略解码档，用户拍板）——其余引擎按解码档。
  String _effectiveDecodeMode(String mode) =>
      _currentEngine == PlayerEngine.mdk ? 'hw' : mode;

  /// 解码模式胶囊标签：MPV 三档（SW/HW/HW+）；Erika/MDK 两档（SW/HW）。
  String get _decodeModeLabel {
    final mode = ref.read(settingsProvider).decodeMode;
    return AppSettings.decodeModeLabels[mode] ?? '硬解';
  }

  /// 循环切换解码模式：MPV SW→HW→HW+；Erika/MDK SW→HW（无 Direct Surface 档）。
  void _cycleDecodeMode() {
    final modes = _currentEngine == PlayerEngine.mpv
        ? const <String>['sw', 'hw', 'hwplus']
        : const <String>['sw', 'hw'];
    final cur = ref.read(settingsProvider).decodeMode;
    final idx = modes.indexOf(cur);
    final next = modes[(idx < 0 ? 0 : idx + 1) % modes.length];
    unawaited(_switchDecodeMode(next));
  }

  Future<void> _switchDecodeMode(String mode) async {
    if (_isSwitchingDecode) return;
    _isSwitchingDecode = true;

    try {
      // 获取当前位置
      final currentPos = _player.position;

      if (_currentEngine == PlayerEngine.mpv) {
        _player.videoDecoders = DecodeModeService.resolveDecoders(mode);
        await ref.read(settingsProvider.notifier).update(decodeMode: mode);
        setState(() => _showDecodeModeMenu = false);
        // 694：切解码档立即重放 Anime4K（仅 HW 档生效；force 跳过签名，
        // 否则要等下次重播才生效——真机回归）。
        unawaited(_applyAnime4K(force: true));
        unawaited(_applySdrToHdr());
        unawaited(_applyDvFel());
        // 进度一致：传入切换前捕获的 currentPos（切档前改 videoDecoders
        // 可能已重置 position，内部捕获会丢进度）。
        await _reloadSameLine(resumeMs: currentPos);
        return;
      }

      // 非 MPV（Erika/MDK）：切解码器 + **重载**（与 MPV 同款，进度一致）。
      // 热切（换解码器+seek 刷帧）不算真重载——统一走 _reloadSameLine。
      final decoders = DecodeModeService.resolveDecoders(mode);
      _player.videoDecoders = decoders;
      final audioDecoders = DecodeModeService.resolveAudioDecoders(mode);
      _player.audioDecoders = audioDecoders;
      LogService().log(
          'Player', '切换解码配置: $mode → video=$decoders audio=$audioDecoders');
      await ref.read(settingsProvider.notifier).update(decodeMode: mode);
      setState(() => _showDecodeModeMenu = false);
      await _reloadSameLine(resumeMs: currentPos);
    } finally {
      _isSwitchingDecode = false;
    }
  }

  // ========== 手势控制 ==========
  double _horizontalDragAccumulator = 0;

  void _onDoubleTap() {
    if (!_canControlPlayback) return;
    _togglePlayPause();
    // 指示器显示切换后的「当前可执行动作」，与底部控制栏按钮语义一致
    _showGestureIcon(
        playPauseHintIcon(_player.state == AdapterPlaybackState.playing));
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (!_canControlPlayback) return;
    _horizontalDragAccumulator += details.primaryDelta ?? 0;
    // 每累计 100 像素显示一次预览
    if (_horizontalDragAccumulator.abs() > 100) {
      final deltaMs = (_horizontalDragAccumulator / 100 * 5000)
          .round()
          .clamp(-60000, 60000);
      final currentMs = _position.inMilliseconds;
      final previewMs =
          (currentMs + deltaMs).clamp(0, _duration.inMilliseconds);
      final previewDuration = Duration(milliseconds: previewMs);
      final minutes = previewDuration.inMinutes;
      final seconds =
          (previewDuration.inSeconds % 60).toString().padLeft(2, '0');
      _showGestureHint('$minutes:$seconds');
    }
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    if (!_canControlPlayback) return;
    // 使用与预览相同的累加器计算，确保预览与实际 seek 位置一致
    final deltaMs =
        (_horizontalDragAccumulator / 100 * 5000).round().clamp(-60000, 60000);
    _horizontalDragAccumulator = 0;
    if (deltaMs != 0) {
      _seekRelative(deltaMs);
    } else {
      // 没有足够拖动距离时使用速度回退
      final delta = details.primaryVelocity ?? 0;
      final seekDelta = (delta / 100 * 5000).round();
      if (seekDelta != 0) _seekRelative(seekDelta);
    }
  }

  void _seekRelative(int deltaMs) {
    if (_lockController.locked) return;
    // 698 N12-C：同线路重载进行中忽略快进退（半初始化流上 seek 易出错）。
    if (_streamReload.inFlight) {
      LogService().log('Player', '重载进行中，忽略快进退');
      return;
    }
    _resetHideTimer();
    // 限制最大跳转 ±60 秒
    final clampedDelta = deltaMs.clamp(-60000, 60000);
    final currentMs = _position.inMilliseconds;
    final targetMs =
        (currentMs + clampedDelta).clamp(0, _duration.inMilliseconds);

    // 立即更新 UI
    _position = Duration(milliseconds: targetMs);
    _positionNotifier.value = _position;

    unawaited(_seekGuarded(targetMs));

    final seconds = (clampedDelta / 1000).round();
    _showGestureHint(seconds > 0 ? '+${seconds}s' : '${seconds}s');

    if (widget.roomCode != null) {
      _sendCommand(AppConstants.actionSeek, position: targetMs / 1000);
    }
  }

  void _showGestureIcon(IconData icon) {
    _gestureHintTimer?.cancel();
    setState(() {
      _gestureOverlayIcon = icon;
      _showGestureOverlay = true;
    });
    _gestureHintTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _showGestureOverlay = false);
    });
  }

  void _showGestureHint(String text) {
    _gestureHintTimer?.cancel();
    setState(() {
      _gestureHintText = text;
      _gestureOverlayIcon = null;
      _showGestureOverlay = true;
    });
    _gestureHintTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) setState(() => _showGestureOverlay = false);
    });
  }

  /// 长按临时倍速指示（画面中央玻璃小胶囊）。
  Widget _buildSpeedBoostChip() {
    return GlassContainer(
      borderRadius: BorderRadius.circular(UiTokens.radiusMd),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.fast_forward, color: Colors.white, size: 18),
          const SizedBox(width: 6),
          Text(
            '${PlayerScreen.speedBoostMultiplier.toStringAsFixed(1)}× 播放中',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGestureHint() {
    if (_gestureOverlayIcon != null) {
      return Center(
        child: Icon(_gestureOverlayIcon!, color: Colors.white70, size: 48),
      );
    }
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(UiTokens.radiusMd),
        ),
        child: Text(
          _gestureHintText,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  // ========== 垂直手势：亮度/音量 ==========
  void _onVerticalDragStart(DragStartDetails details) {
    final screenWidth = MediaQuery.of(context).size.width;
    _isLeftSide = details.globalPosition.dx < screenWidth / 2;
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    final delta = details.primaryDelta ?? 0;
    if (_isLeftSide) {
      // 左侧：调节亮度
      _brightness = (_brightness - delta / 600).clamp(0.0, 1.0);
      _setBrightness(_brightness);
      _brightnessNotifier.value = _brightness;
      _showBrightnessBarNotifier.value = true;
      _showVolumeBarNotifier.value = false;
    } else {
      // 右侧：调节音量
      final newVol = (_volume - delta / 600 * 100).clamp(0.0, 100.0);
      _volume = newVol;
      _player.volume = newVol / 100.0; // fvp 使用 0.0-1.0 范围
      _volumeNotifier.value = _volume;
      _showVolumeBarNotifier.value = true;
      _showBrightnessBarNotifier.value = false;
    }
    _startGestureBarTimer();
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    _startGestureBarTimer();
  }

  Future<void> _setBrightness(double value) async {
    // 803：统一感知曲线（与 Kotlin 原生 UI 同公式）——低段放大暗部变化。
    try {
      await ScreenBrightness()
          .setApplicationScreenBrightness(PlayerBrightness.curve(value));
    } catch (e) {
      // 803：失败不再静默（旧实现 catch 后无任何痕迹）。
      LogService().log('Player', '亮度设置失败: $e');
    }
  }

  void _startGestureBarTimer() {
    _gestureBarTimer?.cancel();
    _gestureBarTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) {
        _showBrightnessBarNotifier.value = false;
        _showVolumeBarNotifier.value = false;
      }
    });
  }

  Widget _buildBrightnessBar() {
    return Positioned(
      // 624：长度统一为 40%（上下各留 30%；旧值 15% → 70% 偏高）。
      top: MediaQuery.of(context).size.height * 0.30,
      bottom: MediaQuery.of(context).size.height * 0.30,
      right: 20,
      child: ValueListenableBuilder<double>(
        valueListenable: _brightnessNotifier,
        builder: (context, brightness, _) {
          return _buildVerticalBar(
            value: brightness,
            icon: Icons.brightness_6,
            color: const Color(0xFFFFD54F),
          );
        },
      ),
    );
  }

  Widget _buildVolumeBar() {
    return Positioned(
      // 624：长度统一为 40%（与亮度条、安卓、鸿蒙一致）。
      top: MediaQuery.of(context).size.height * 0.30,
      bottom: MediaQuery.of(context).size.height * 0.30,
      left: 20,
      child: ValueListenableBuilder<double>(
        valueListenable: _volumeNotifier,
        builder: (context, volume, _) {
          return _buildVerticalBar(
            value: volume / 100,
            icon: volume == 0
                ? Icons.volume_off
                : volume < 50
                    ? Icons.volume_down
                    : Icons.volume_up,
            color: const Color(0xFF6366F1),
          );
        },
      ),
    );
  }

  Widget _buildVerticalBar({
    required double value,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      width: 36,
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(UiTokens.radiusLg),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 12),
          Icon(icon, color: Colors.white70, size: 18),
          const SizedBox(height: 8),
          Expanded(
            child: RotatedBox(
              quarterTurns: -1,
              child: SliderTheme(
                data: glassSliderTheme(
                  accent: color,
                  trackHeight: 4,
                  thumbRadius: 6,
                  overlayRadius: 10,
                  glassEnabled: _glassUiOn,
                ),
                child: Slider(
                  value: value,
                  onChanged: null,
                ),
              ),
            ),
          ),
          Text(
            '${(value * 100).round()}',
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  /// 手机锁定态底栏：只留锁钮（与进度条左数显同列），供解锁。
  Widget _buildLockOnlyControls() {
    return Focus(
      focusNode: _controlsRootFocusNode,
      skipTraversal: true,
      onKeyEvent: _autoHide.onKeyEvent,
      child: GestureDetector(
        onTap: () {},
        child: Container(
          padding: EdgeInsets.fromLTRB(
            NativePlayerTheme.barPadH,
            NativePlayerTheme.barPadTop,
            NativePlayerTheme.barPadH,
            NativePlayerTheme.barPadBottom +
                MediaQuery.of(context).padding.bottom,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                // 11 三级磨砂深度：底栏 = 二级膜（PlayerGlassTiers →
                // GlassConfig.barTintOf；顶栏一级更浅、弹层三级更深）
                PlayerGlassTiers.bottomBarTint,
                Colors.black.withValues(alpha: 0.85),
              ],
            ),
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: SeekTimeLabels.cellWidth(_durationNotifier.value),
              child: Align(
                alignment: Alignment.center,
                child: PlayerLockButton(
                  locked: _lockController.locked,
                  onToggle: _toggleScreenLock,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildControls() {
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    final mobilePlatform = PlayerPlatform.isMobile;
    final phoneControls = PlayerScreen.isMobilePhoneControls(
      tvMode: tvMode,
      mobilePlatform: mobilePlatform,
    );
    final showPhoneLock =
        phoneControls && PlayerScreen.showLockButton(tvMode: tvMode);
    final segmentTvMark = _segmentFeatureEnabled && tvMode;
    // 手机锁定态：底栏只保留锁钮（与进度条左数显同列），供解锁。
    if (showPhoneLock && _lockController.locked) {
      return _buildLockOnlyControls();
    }
    // 控制条根焦点：仅作"焦点是否停留在控制条内"的判定锚点
    // （自动隐藏顺延），skipTraversal 不参与方向遍历
    return Focus(
      focusNode: _controlsRootFocusNode,
      skipTraversal: true,
      onKeyEvent: _autoHide.onKeyEvent,
      child: GestureDetector(
        onTap: () {},
        child: Container(
          padding: EdgeInsets.fromLTRB(
            NativePlayerTheme.barPadH,
            NativePlayerTheme.barPadTop,
            NativePlayerTheme.barPadH,
            NativePlayerTheme.barPadBottom +
                MediaQuery.of(context).padding.bottom,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                // 11 三级磨砂深度：底栏 = 二级膜（PlayerGlassTiers →
                // GlassConfig.barTintOf；顶栏一级更浅、弹层三级更深）
                PlayerGlassTiers.bottomBarTint,
                Colors.black.withValues(alpha: 0.85),
              ],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 标题艺术字（Logo 图）：进度条上方左对齐，随控制条显隐；
              // 房间模式不显示，404/加载失败静默隐藏
              if (PlayerScreen.showLogoInControls(
                logoUrl: widget.logoUrl,
                isRoom: widget.roomCode != null,
              )) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 240,
                    height: 44,
                    child: EmbyImage(
                      url: widget.logoUrl,
                      fit: BoxFit.contain,
                      placeholder: const SizedBox.shrink(),
                      errorWidget: const SizedBox.shrink(),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
              ],
              // 695：媒体徽章行（进度条上方右对齐、玻璃胶囊、避让标识图）。
              // 仅非房间模式（产品拍板）。
              if (widget.roomCode == null && _mediaBadges.isNotEmpty)
                MediaBadgeRow(badges: _mediaBadges),
              // 焦点承载在滑杆外层：TV 描边环显示在进度条上，且 Slider 自带
              // Shortcuts（_AdjustSliderIntent）脱离焦点冒泡链——左右键改由
              // PlayerHotkey 接管（单击 ±5 秒 / 长按每步 ±10 秒）；
              // ExcludeFocus 屏蔽 Slider 内部焦点节点（防同 rect 双候选，
              // 触摸拖动不受影响）。数显拆分至进度条左右两侧（同水平中线），
              // 焦点环仍只框滑杆本体
              SizedBox(
                height: NativePlayerTheme.bottomProgressRowHeight,
                child: ValueListenableBuilder2<Duration, Duration>(
                first: _positionNotifier,
                second: _durationNotifier,
                builder: (context, pos, dur, _) {
                  return SeekTimeLabels(
                    position: pos,
                    duration: dur,
                    child: TvFocusable(
                      focusNode: _controlsFocusNode,
                      // 进度条不承担播放/暂停：短按 OK 不触发任何动作，
                      // 长按 OK 打开片头/片尾标记面板；播放/暂停只走
                      // 底部播放按钮，避免长按标记时误切播放状态。
                      onTap: null,
                      onLongPress: segmentTvMark ? _openSegmentMarkPanel : null,
                      scale: 1.0,
                      child: ExcludeFocus(
                        // 13 进度条动效：缓冲段流光（13a）+ 拖动时间气泡（13b）。
                        // Stack 用 passthrough：滑杆拿到的约束/布局/命中与
                        // 改造前完全一致（不破坏既有拖动手感与焦点环框定）。
                        child: Stack(
                          fit: StackFit.passthrough,
                          clipBehavior: Clip.none,
                          children: [
                            SliderTheme(
                              data: glassSliderTheme(glassEnabled: _glassUiOn),
                              child: Slider(
                                value: dur.inMilliseconds > 0
                                    ? pos.inMilliseconds
                                        .toDouble()
                                        .clamp(0, dur.inMilliseconds.toDouble())
                                    : 0,
                                max: dur.inMilliseconds > 0
                                    ? dur.inMilliseconds.toDouble()
                                    : 1,
                                onChangeStart: (v) {
                                  // 13b：气泡放大跟随手指/鼠标；原有拖动
                                  // 逻辑仍只在 _canControlPlayback 时下发。
                                  setState(() {
                                    _seekDragBubbleVisible = true;
                                    _seekDragValueMs = v;
                                  });
                                  if (_canControlPlayback) _onSeekStart(v);
                                },
                                onChanged: (v) {
                                  // 位置快照先行（原逻辑不变），气泡同值跟随
                                  _seekDragValueMs = v;
                                  _resetHideTimer();
                                  _positionNotifier.value =
                                      Duration(milliseconds: v.toInt());
                                },
                                onChangeEnd: (v) {
                                  // 13b：松开淡出
                                  setState(
                                      () => _seekDragBubbleVisible = false);
                                  if (_canControlPlayback) _onSeekEnd(v);
                                },
                              ),
                            ),
                            // 13a：缓冲段流光（低开销 CustomPainter，
                            // 不参与命中测试）
                            Positioned.fill(
                              child: IgnorePointer(
                                child: BufferedShimmerOverlay(
                                  positionFraction: dur.inMilliseconds > 0
                                      ? pos.inMilliseconds /
                                          dur.inMilliseconds
                                      : 0,
                                  bufferedFraction: dur.inMilliseconds > 0
                                      ? _bufferedMs / dur.inMilliseconds
                                      : 0,
                                  trackHeight: _glassUiOn ? 6 : 3,
                                ),
                              ),
                            ),
                            // 13b：拖动时间气泡（不参与命中测试）
                            Positioned.fill(
                              child: IgnorePointer(
                                child: SeekDragBubble(
                                  dragging: _seekDragBubbleVisible,
                                  valueMs: _seekDragValueMs,
                                  durationMs: dur.inMilliseconds,
                                  trackHeight: _glassUiOn ? 6 : 3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              ),
              const SizedBox(height: NativePlayerTheme.bottomRowGap),
              // 字幕/音轨/倍速选择器已移至右侧玻璃浮层（SelectorSidePanel）
              // 手机版：传输组居中、右组贴右；TV/桌面：传输组置左、右组贴右。
              SizedBox(
                height: NativePlayerTheme.bottomControlRowHeight,
                child: PlayerBottomRow(
                centered: phoneControls,
                transport: [
                  // 传输控制组：上一集 / 播放暂停 / 下一集。无剧集导航（电影/
                  // 单集）时仍保留上一集/下一集占位宽度，保证播放/暂停按钮
                  // 位置与剧集播放时完全一致（不漂移）。
                  if (_canControlPlayback) ...[
                    if (_hasEpisodeList && _totalEpisodeCount > 1)
                      TvFocusable(
                        onTap: _currentEpisodeIndex > 0
                            ? () => _switchToEpisode(_currentEpisodeIndex - 1)
                            : null,
                        child: Icon(
                          Icons.skip_previous,
                          color: _currentEpisodeIndex > 0
                              ? Colors.white
                              : Colors.white24,
                          size: 28,
                        ),
                      )
                    else
                      const SizedBox(width: 28),
                    const SizedBox(width: 8),

                    // 播放/暂停（位置固定，焦点落点统一由 _showControlsForTv
                    // 决定，不再 autofocus；滑杆按落键由 PlayerHotkey 定向落到此节点）
                    TvFocusable(
                      focusNode: _playPauseFocusNode,
                      onTap: _togglePlayPause,
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _isPlayingNotifier,
                        builder: (context, isPlaying, child) => Icon(
                          isPlaying
                              ? Icons.pause_circle_filled
                              : Icons.play_circle_fill,
                          color: Colors.white,
                          size: 36,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),

                    if (_hasEpisodeList && _totalEpisodeCount > 1)
                      TvFocusable(
                        focusNode: _nextEpisodeFocusNode,
                        onTap: _currentEpisodeIndex < _totalEpisodeCount - 1
                            ? () => _switchToEpisode(_currentEpisodeIndex + 1)
                            : null,
                        child: Icon(
                          Icons.skip_next,
                          color: _currentEpisodeIndex < _totalEpisodeCount - 1
                              ? Colors.white
                              : Colors.white24,
                          size: 28,
                        ),
                      )
                    else
                      const SizedBox(width: 28),
                    const SizedBox(width: 8),
                  ],
                ],

                // 左槽：手机版锁钮（与进度条左数显同列）；Windows 音量/亮度滑杆
                leading: [
                  if (showPhoneLock)
                    SizedBox(
                      width: SeekTimeLabels.cellWidth(_durationNotifier.value),
                      child: Align(
                        alignment: Alignment.center,
                        child: PlayerLockButton(
                          locked: _lockController.locked,
                          onToggle: _toggleScreenLock,
                        ),
                      ),
                    ),
                  if (_skipPromptSegment != null && _segmentFeatureEnabled) ...[
                    if (showPhoneLock) const SizedBox(width: 8),
                    _buildSkipPromptButton(),
                    const SizedBox(width: 12),
                  ],
                  if (PlayerPlatform.volumeBrightnessSliders) ...[
                    const SizedBox(width: 16),
                    _buildVolumeSlider(),
                    const SizedBox(width: 16),
                    _buildBrightnessSlider(),
                  ],
                ],

                trailing: [
                  // 弹幕开关（右组头；房间联播也显示——弹幕本地渲染）
                  _buildControlButton(
                    icon: _danmakuOn ? Icons.comment : Icons.comments_disabled,
                    iconColor: _danmakuOn ? const Color(0xFFFF8A3D) : null,
                    focusNode: _danmakuButtonFocusNode,
                    // 694 M3：点击弹幕按钮 → 弹幕弹窗（开关/绑定/搜索），
                    // 不再直接 toggle；开关能力全在弹窗内。
                    onTap: _openDanmakuPanel,
                  ),
                  const SizedBox(width: 20),

                  // 694：解码模式胶囊（SW/HW/HW+）：文字，点击循环切换。
                  // TV 放底栏引擎控件左侧。仅 MPV（MDK 硬编码硬解、Erika 无档）。
                  if (tvMode && _currentEngine == PlayerEngine.mpv) ...[
                    TvFocusable(
                      key: const ValueKey('playerDecodeButton'),
                      radius: 10,
                      onTap: _cycleDecodeMode,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 6),
                        child: Text(
                          _decodeModeLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 20),
                  ],

                  // 640：TV 模式的引擎切换（从顶栏移来，紧邻弹幕开关）。
                  // 遥控链路：OK → _toggleKernelMenu → _openSelectorPanel
                  // 把焦点交给面板首项；面板内 D-pad 选择；返回 →
                  // _closeSelectorPanel 把焦点还给本按钮。
                  // 681：TV 保留三引擎才显示；单引擎平台（鸿蒙/Windows/iOS）
                  // 即使在 TV 模式下也不显示。
                  // 694：引擎胶囊改**纯文字**（MDK/Erika/MPV），样式同解码
                  // 胶囊；点击打开引擎面板选择（不循环）。切换引擎后文案
                  // 随 _currentEngine 联动更新。
                  if (tvMode &&
                      !_switchingKernel &&
                      !PlayerEngineFactory.isSingleEngine(tvMode: true)) ...[
                    TvFocusable(
                      key: const ValueKey('playerKernelTextChip'),
                      radius: 10,
                      focusNode: _kernelButtonFocusNode,
                      onTap: _toggleKernelMenu,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 6),
                        decoration: BoxDecoration(
                          color: _showKernelMenu
                              ? Colors.white.withValues(alpha: 0.30)
                              : Colors.white.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(UiTokens.radiusSm),
                        ),
                        child: Text(
                          _currentEngine.shortLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 20),
                  ],

                  // 多版本切换（弹幕之后；仅非房间模式且有多版本时显示）
                  if (widget.roomCode == null &&
                      _currentMediaSources.length > 1) ...[
                    _buildControlButton(
                      icon: Icons.high_quality,
                      focusNode: _versionButtonFocusNode,
                      onTap: _toggleVersionMenu,
                      badge: '${_currentMediaSources.length}',
                    ),
                    const SizedBox(width: 20),
                  ],

                  // 显示调节（TV：从顶栏移入底栏，位于弹幕与字幕之间）
                  if (PlayerScreen.showBottomDisplayAdjustButton(
                      tvMode: tvMode)) ...[
                    _buildControlButton(
                      icon: Icons.tune,
                      focusNode: _subtitleStyleButtonFocusNode,
                      onTap: _toggleSubtitleStyleMenu,
                    ),
                    const SizedBox(width: 20),
                  ],

                  // 字幕
                  _buildControlButton(
                    icon: Icons.subtitles,
                    focusNode: _subtitleButtonFocusNode,
                    onTap: () {
                      setState(() {
                        _showSubtitleMenu = !_showSubtitleMenu;
                        _showAudioMenu = false;
                        _showSpeedMenu = false;
                        _showSubtitleStyleMenu = false;
                        _showEpisodeMenu = false;
                        _showVersionMenu = false;
                      });
                      if (_showSubtitleMenu) {
                        _openSelectorPanel(_subtitleButtonFocusNode);
                      }
                    },
                    badge: _embySubtitleStreams.isNotEmpty
                        ? '${_embySubtitleStreams.length}'
                        : null,
                  ),
                  const SizedBox(width: 20),

                  // 音轨
                  _buildControlButton(
                    icon: Icons.audiotrack,
                    focusNode: _audioButtonFocusNode,
                    onTap: () {
                      setState(() {
                        _showAudioMenu = !_showAudioMenu;
                        _showSubtitleMenu = false;
                        _showKernelMenu = false;
                        _showSpeedMenu = false;
                        _showSubtitleStyleMenu = false;
                        _showEpisodeMenu = false;
                        _showVersionMenu = false;
                      });
                      if (_showAudioMenu) {
                        _openSelectorPanel(_audioButtonFocusNode);
                      }
                    },
                    badge: _embyAudioStreams.isNotEmpty
                        ? '${_embyAudioStreams.length}'
                        : null,
                  ),

                  // 选集（音轨右侧；仅单人模式多集时显示，房间模式不加）
                  if (widget.roomCode == null &&
                      _hasEpisodeList &&
                      _totalEpisodeCount > 1) ...[
                    const SizedBox(width: 20),
                    _buildControlButton(
                      icon: Icons.playlist_play,
                      focusNode: _episodeButtonFocusNode,
                      onTap: _toggleEpisodeMenu,
                      badge: '$_totalEpisodeCount',
                    ),
                  ],

                  // 倍速（TV/桌面本地单人；手机版已移至顶栏网速右侧）
                  if (PlayerScreen.showBottomSpeedButton(
                    tvMode: tvMode,
                    mobilePlatform: mobilePlatform,
                    isRoom: widget.roomCode != null,
                  )) ...[
                    const SizedBox(width: 20),
                    TvFocusable(
                      focusNode: _speedButtonFocusNode,
                      onTap: _toggleSpeedMenu,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.speed,
                                color: Colors.white, size: 24),
                            const SizedBox(width: 4),
                            Text(
                              SpeedMenuPanel.formatSpeedLabel(_speed),
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  // 面板切换（仅房间模式）
                  if (widget.roomCode != null) ...[
                    const SizedBox(width: 20),
                    _buildControlButton(
                      icon: _showPanel
                          ? Icons.close_fullscreen
                          : Icons.open_in_full,
                      onTap: () => setState(() => _showPanel = !_showPanel),
                    ),
                  ],

                  // 横竖屏已移至顶栏（画面比例右侧，仅手机）

                  // 窗口全屏（桌面三端）
                  if (PlayerPlatform.windowFullscreenButton) ...[
                    const SizedBox(width: 20),
                    _buildControlButton(
                      icon: _isWindowFullscreen
                          ? Icons.fullscreen_exit
                          : Icons.fullscreen,
                      onTap: _toggleWindowFullscreen,
                    ),
                  ],

                  // 695：视频详细信息按钮（底栏最右；仅非房间模式，产品拍板）
                  if (widget.roomCode == null) ...[
                    const SizedBox(width: 20),
                    _buildControlButton(
                      icon: Icons.info_outline,
                      onTap: () => unawaited(_openVideoInfoSheet()),
                    ),
                  ],
                ],
              ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 玻璃滑杆主题（设置页"液态玻璃"关闭时回退纯色旧观）
  bool get _glassUiOn => ref.watch(settingsProvider.select((s) => s.glassUi));

  /// 控制条小滑杆主题（与进度条统一玻璃观）；须在 build 期间求值，
  /// 调用方在方法顶部取值，勿放进 ValueListenableBuilder 回调。
  SliderThemeData _miniSliderTheme() => glassSliderTheme(
        thumbRadius: 7,
        overlayRadius: 12,
        glassEnabled: _glassUiOn,
      );

  /// 控制条音量滑杆（0-100，实时写入播放器）
  Widget _buildVolumeSlider() {
    final theme = _miniSliderTheme();
    return TvFocusable(
      onTap: null,
      radius: 6,
      child: ValueListenableBuilder<double>(
        valueListenable: _volumeNotifier,
        builder: (context, volume, _) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                volume <= 0
                    ? Icons.volume_off
                    : volume < 50
                        ? Icons.volume_down
                        : Icons.volume_up,
                color: Colors.white70,
                size: 18,
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 96,
                height: 24,
                child: SliderTheme(
                  data: theme,
                  child: Slider(
                    value: volume.clamp(0.0, 100.0),
                    max: 100,
                    onChanged: (v) {
                      _resetHideTimer();
                      _volume = v;
                      _player.volume = v / 100.0;
                      _volumeNotifier.value = v;
                    },
                  ),
                ),
              ),
              SizedBox(
                width: 28,
                child: Text(
                  '${volume.round()}',
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 控制条亮度滑杆（0-1，拖动才写入应用亮度）
  Widget _buildBrightnessSlider() {
    final theme = _miniSliderTheme();
    return TvFocusable(
      onTap: null,
      radius: 6,
      child: ValueListenableBuilder<double>(
        valueListenable: _brightnessNotifier,
        builder: (context, brightness, _) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.brightness_6,
                  color: Color(0xFFFFD54F), size: 18),
              const SizedBox(width: 4),
              SizedBox(
                width: 96,
                height: 24,
                child: SliderTheme(
                  data: theme,
                  child: Slider(
                    value: brightness.clamp(0.0, 1.0),
                    onChanged: (v) {
                      _resetHideTimer();
                      _brightness = v;
                      _brightnessNotifier.value = v;
                      _setBrightness(v);
                    },
                  ),
                ),
              ),
              SizedBox(
                width: 34,
                child: Text(
                  '${(brightness * 100).round()}%',
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildControlButton({
    required IconData icon,
    required VoidCallback onTap,
    String? badge,
    FocusNode? focusNode,
    Color? iconColor,
  }) {
    return TvFocusable(
      focusNode: focusNode,
      onTap: onTap,
      child: Padding(
        // 内边距扩大焦点热区：24px 图标贴边框时描边环几乎不可见
        padding: const EdgeInsets.all(4),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(icon, color: iconColor ?? Colors.white, size: 24),
            if (badge != null)
              Positioned(
                right: -6,
                top: -4,
                child: Container(
                  // 角标正圆：按数量分档（1~2 位 15、3 位 19、4 位起 24），
                  // 见 [NativePlayerTheme.badgeSizeFor]。
                  // 必须固定 width == height（不能只给 constraints 下限）：
                  // 两位数会把容器撑宽 → 15×17 变成椭圆（589 真机回归）。
                  width: NativePlayerTheme.badgeSizeFor(badge),
                  height: NativePlayerTheme.badgeSizeFor(badge),
                  alignment: Alignment.center,
                  padding: EdgeInsets.zero,
                  decoration: const BoxDecoration(
                    color: NativePlayerTheme.accent,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    badge,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: NativePlayerTheme.badgeFontSize,
                      height: 1.0,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ========== 资源面板 ==========
  Widget _buildResourcePanel() {
    // 679：液态玻璃面板——头部 / 列表 / 播报板各是一张玻璃卡
    // （`popup: true` = 播放器弹层专用的 65% 深色磨砂 + 白描边 + 投影）。
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      child: Column(
        children: [
          // ── 面板头部（玻璃卡）──
          GlassContainer(
            popup: true,
        tier: GlassTier.far,
            borderRadius: BorderRadius.circular(UiTokens.radiusMd),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '资源',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_roomData != null &&
                    _isHost &&
                    _canControlPlayback &&
                    _roomEngine.state != AdapterPlaybackState.playing) ...[
                  TvFocusable(
                    onTap: () async {
                      // 813：点击即醒（帧饿死时点击也立刻弹出）。
                      _wakeOnTap('搜索');
                      _logClickToShow('搜索');
                      // 813：Qt 让位——678 原定语义「分享/搜索/确认框全被
                      // 顶层 Qt 窗盖住」，当时只给分享/确认框接了让位，
                      // 搜索漏了（真机「点搜索等几秒才出来」= 页面被盖住）。
                      // 与分享同款：让位命令 fire-and-forget，与 push 并行。
                      final qtSuspendedFuture = _suspendQtForDialog();
                      // 房间模式聚合搜索（竖屏窗口见 pushRoomResourceSearch）：
                      // 选片进 roomMode 详情挑资源，数据经搜索页带回。
                      final resourceData = await pushRoomResourceSearch(
                        context,
                        roomCode: widget.roomCode!,
                      );
                      // 搜索页关闭后恢复 Qt 播放窗（678 让位的后半段）。
                      await _resumeQtAfterDialog(await qtSuspendedFuture);
                      // 同步播放页横屏状态（方向已在函数内恢复，幂等重申）
                      _switchToLandscape(_OrientationMode.landscapeLeft);
                      if (resourceData != null && mounted) {
                        _addResourceLocally(resourceData);
                        _sendAddResourceRTM(resourceData);
                      }
                    },
                    // 705：换自绘 search PNG（Material 放大镜兜底）。
                    child: const TintableIcon(
                      ComponentIcons.search,
                      size: 20,
                      color: Colors.white70,
                      fallback: Icons.search,
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                if (_roomData != null) ...[
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white12,
                      borderRadius: BorderRadius.circular(UiTokens.radiusSm),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.people,
                            color: Colors.white70, size: 12),
                        const SizedBox(width: 3),
                        Text('$_onlineUserCount',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 11)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                if (_roomData != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: _isHost ? const Color(0xFF6366F1) : Colors.red,
                      borderRadius: BorderRadius.circular(UiTokens.radiusSm),
                    ),
                    child: Text(
                      _isHost ? '房主' : (_audienceName ?? '观众'),
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                // 678：分享房间（**仅房主**，对齐 Flutter 顶栏 `showShare`
                // 与安卓/鸿蒙「观众隐藏分享」语义）。
                if (_roomData != null && _isHost) ...[
                  const SizedBox(width: 6),
                  TvFocusable(
                    onTap: _showShareRoomDialog,
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.share, color: Colors.white70, size: 18),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),

          // ── 资源分组列表（玻璃卡）──
          Expanded(
            child: GlassContainer(
              popup: true,
        tier: GlassTier.far,
              borderRadius: BorderRadius.circular(UiTokens.radiusMd),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: _resourceGroups.isEmpty
                  ? const Center(
                      child: Text('暂无资源',
                          style:
                              TextStyle(color: Colors.white24, fontSize: 13)),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 4),
                      itemCount: _resourceGroups.length,
                      itemBuilder: (ctx, i) =>
                          _buildGroupWidget(_resourceGroups[i]),
                    ),
            ),
          ),

          // ── 播报板（玻璃卡）──
          if (_roomData != null) ...[
            const SizedBox(height: 8),
            _buildBroadcastBoardInPanel(),
          ],
        ],
      ),
    );
  }

  /// 679：展开/收起动画参数（分组与季分组共用，避免两处硬编码）。
  static const Duration _kExpandDuration = Duration(milliseconds: 220);
  static const Curve _kExpandCurve = Curves.easeOutCubic;

  Widget _buildGroupWidget(_ResourceGroup group) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 组标题（玻璃卡）
        GlassContainer(
          popup: true,
        tier: GlassTier.far,
          borderRadius: BorderRadius.circular(UiTokens.radiusMd),
          child: InkWell(
            borderRadius: BorderRadius.circular(UiTokens.radiusMd),
            onTap: () => setState(() => group.collapsed = !group.collapsed),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  // 679：箭头旋转 90°（收起 0° → 展开 90°），不再换图标。
                  // `chevron_right` 是「尖朝右的 V」，顺时针转 90° 后尖朝下，
                  // 视觉上等价 `expand_more`，但能平滑过渡。
                  AnimatedRotation(
                    turns: group.collapsed ? 0.0 : 0.25,
                    duration: _kExpandDuration,
                    curve: _kExpandCurve,
                    child: const Icon(
                      Icons.chevron_right,
                      color: Colors.white70,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      group.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    group.isMovie
                        ? '(${group.totalCount})'
                        : '(${group.totalCount}集)',
                    style:
                        const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),

        // 展开内容（679：高度动画 + 淡入，不再瞬间跳变）
        ClipRect(
          child: AnimatedSize(
            duration: _kExpandDuration,
            curve: _kExpandCurve,
            alignment: Alignment.topCenter,
            child: AnimatedOpacity(
              opacity: group.collapsed ? 0 : 1,
              duration: _kExpandDuration,
              curve: Curves.easeOut,
              child: group.collapsed
                  // 收起态保持宽度占满（`SizedBox.shrink` 会让宽度抖动）
                  ? const SizedBox(width: double.infinity)
                  : _buildGroupContent(group),
            ),
          ),
        ),
      ],
    );
  }

  /// 679：分组展开内容（抽出来给 `AnimatedSize` 用）。
  Widget _buildGroupContent(_ResourceGroup group) {
    if (group.isMovie) {
      if (group.seasons.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: group.seasons.first.episodes.map((item) {
          final flatIndex = _findFlatIndex(item.id);
          return _buildEpisodeListItem(flatIndex, item);
        }).toList(growable: false),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _panelSeasonsOf(group)
          .map((season) => _buildSeasonWidget(group, season))
          .toList(growable: false),
    );
  }

  Widget _buildSeasonWidget(_ResourceGroup group, _SeasonGroup season) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 季标题（679：玻璃条 + 箭头旋转）
        Padding(
          padding: const EdgeInsets.only(left: 8, right: 4, top: 2),
          child: GlassContainer(
            popup: true,
        tier: GlassTier.far,
            borderRadius: BorderRadius.circular(UiTokens.radiusSm),
            child: InkWell(
              borderRadius: BorderRadius.circular(UiTokens.radiusSm),
              onTap: () =>
                  setState(() => season.collapsed = !season.collapsed),
              child: Padding(
                padding:
                    const EdgeInsets.only(left: 10, right: 8, top: 6, bottom: 6),
                child: Row(
                  children: [
                    AnimatedRotation(
                      turns: season.collapsed ? 0.0 : 0.25,
                      duration: _kExpandDuration,
                      curve: _kExpandCurve,
                      child: const Icon(
                        Icons.chevron_right,
                        color: Colors.white54,
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        '第${season.seasonNumber}季',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      '(${season.episodes.length}集)',
                      style:
                          const TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // 展开时显示集列表（679：高度动画 + 淡入）
        ClipRect(
          child: AnimatedSize(
            duration: _kExpandDuration,
            curve: _kExpandCurve,
            alignment: Alignment.topCenter,
            child: AnimatedOpacity(
              opacity: season.collapsed ? 0 : 1,
              duration: _kExpandDuration,
              curve: Curves.easeOut,
              child: season.collapsed
                  ? const SizedBox(width: double.infinity)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: season.episodes.map((item) {
                        final flatIndex = _findFlatIndex(item.id);
                        return _buildEpisodeListItem(flatIndex, item);
                      }).toList(growable: false),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  int _findFlatIndex(String itemId) {
    return _episodes.indexWhere((e) => e.id == itemId);
  }

  /// 700：选集面板只显示**当前集所在季**（飞牛/Emby 通用·拍板）——
  /// 返回面板显示用的 `_episodes` 全量下标（切换语义不变）。
  /// 未开播（无当前集）→ 全量。纯函数见 [PlayerScreen.panelEpisodeIndexes]。
  List<int> _panelEpisodeIndexes() =>
      PlayerScreen.panelEpisodeIndexes(_episodes, _currentEpisodeIndex);

  /// 700：含当前集的资源组只显示当前季（其他资源组不动；同
  /// [_nativeResourceGroups] 的过滤语义，Flutter 面板共用）。
  List<_SeasonGroup> _panelSeasonsOf(_ResourceGroup group) {
    final curIdx = _currentEpisodeIndex;
    if (curIdx < 0 || curIdx >= _episodes.length) return group.seasons;
    final curId = _episodes[curIdx].id;
    final curSeason = _episodes[curIdx].season;
    final groupHasCur =
        group.seasons.any((s) => s.episodes.any((e) => e.id == curId));
    if (!groupHasCur) return group.seasons;
    return group.seasons.where((s) => s.seasonNumber == curSeason).toList();
  }

  Widget _buildEpisodeListItem(int flatIndex, _ResourceItem item) {
    final isPlaying = flatIndex == _currentEpisodeIndex;
    final isMovie = item.isMovie;

    // 679：玻璃卡片行；选中态加主色 2px 描边（原为左侧竖条 + 底色）。
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: GlassContainer(
        popup: true,
        tier: GlassTier.far,
        borderRadius: BorderRadius.circular(UiTokens.radiusSm),
        tint: isPlaying
            ? const Color(0xFF6366F1).withValues(alpha: 0.22)
            : GlassConfig.panelTint,
        child: InkWell(
          borderRadius: BorderRadius.circular(UiTokens.radiusSm),
          onTap: () {
            if (!_isHost) return;
            if (isPlaying) {
              _togglePlayPause();
            } else {
              _switchToEpisode(flatIndex);
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(UiTokens.radiusSm),
              border: Border.all(
                color: isPlaying
                    ? const Color(0xFF6366F1)
                    : Colors.transparent,
                width: 2,
              ),
            ),
            child: Row(
              children: [
                // 播放/暂停按钮（仅房主）
                if (_isHost)
                  TvFocusable(
                    onTap: () {
                      if (isPlaying) {
                        _togglePlayPause();
                      } else {
                        _switchToEpisode(flatIndex);
                      }
                    },
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _isPlayingNotifier,
                      builder: (context, isPlayingNow, child) {
                        return Icon(
                          isPlaying && isPlayingNow
                              ? Icons.pause_circle
                              : Icons.play_circle,
                          color: isPlaying
                              ? const Color(0xFF6366F1)
                              : Colors.white54,
                          size: 22,
                        );
                      },
                    ),
                  ),
                if (_isHost) const SizedBox(width: 8),

            // 缩略图
            ClipRRect(
              borderRadius: BorderRadius.circular(UiTokens.radiusXs),
              child: SizedBox(
                width: 56,
                height: 36,
                child: item.poster.isNotEmpty
                    ? EmbyImage(url: item.poster, fit: BoxFit.cover)
                    : Container(
                        color: Colors.grey[800],
                        child: const Icon(Icons.movie,
                            size: 16, color: Colors.grey),
                      ),
              ),
            ),
            const SizedBox(width: 8),

            // 集信息
            Expanded(
              child: isMovie
                  ? Text(
                      item.name,
                      style: TextStyle(
                        color: isPlaying ? Colors.white : Colors.white54,
                        fontSize: 12,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          PlayerScreen.episodeCode(item.season, item.number),
                          style: TextStyle(
                            color: isPlaying
                                ? const Color(0xFF6366F1)
                                : Colors.white70,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.name,
                          style: TextStyle(
                            color: isPlaying ? Colors.white : Colors.white54,
                            fontSize: 12,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
            ),

            // 删除按钮（仅房主）
            if (_isHost)
              TvFocusable(
                onTap: () => _removeEpisode(flatIndex),
                child: const Icon(Icons.close, color: Colors.white24, size: 18),
              ),
          ],
        ),
          ),
        ),
      ),
    );
  }

  Widget _buildBroadcastBoardInPanel() {
    // 679：玻璃卡（播报板）
    return GlassContainer(
      popup: true,
        tier: GlassTier.far,
      borderRadius: BorderRadius.circular(UiTokens.radiusMd),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: SizedBox(
        height: 112,
        child: ValueListenableBuilder<int>(
          valueListenable: _broadcastVersion,
          builder: (context, version, _) {
            return Column(
              children: [
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.campaign,
                          color: Colors.white70, size: 12),
                      const SizedBox(width: 4),
                      Text('播报 (${_broadcastMessages.length})',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 11)),
                    ],
                  ),
                ),
                Expanded(
                  child: _broadcastMessages.isEmpty
                      ? const Center(
                          child: Text('暂无消息',
                              style: TextStyle(
                                  color: Colors.white24, fontSize: 11)),
                        )
                      : ListView.builder(
                          controller: _broadcastScrollController,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          itemCount: _broadcastMessages.length,
                          itemBuilder: (ctx, i) => Text(
                            _broadcastMessages[i],
                            style: const TextStyle(
                                color: Colors.white54, fontSize: 11),
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// 当前播放内容的 (itemId, serverId)：剧集用选中集，否则用入参
  ///（serverId 为 null 时调用方回退 widget.serverId）。
  (String, String?) get _currentSubtitleContent {
    final hasEp = _episodes.isNotEmpty &&
        _currentEpisodeIndex >= 0 &&
        _currentEpisodeIndex < _episodes.length;
    return hasEp
        ? (
            _episodes[_currentEpisodeIndex].id,
            _episodes[_currentEpisodeIndex].serverId
          )
        : (widget.itemId, null);
  }

  /// 解析字幕请求使用的媒体源 id。
  ///
  /// 多版本切换/切集后 [_activeMediaSourceId] 是当前播放源；播放会话值
  /// 与 widget 入参仅作兜底。都缺失时向 Emby 查询首个媒体源。
  Future<String?> _resolveSubtitleMediaSourceId() async {
    final direct =
        _activeMediaSourceId ?? _reportMediaSourceId ?? widget.mediaSourceId;
    if (direct != null && direct.isNotEmpty) return direct;

    final (itemId, serverId) = _currentSubtitleContent;
    try {
      final service =
          ref.read(mediaServerForProvider(serverId ?? widget.serverId));
      final info = await service.getPlaybackInfo(itemId: itemId);
      if (!mounted) return null;
      for (final source in info.sources) {
        if (source.id.isNotEmpty) return source.id;
      }
    } catch (e) {
      LogService().log('Player', '解析字幕媒体源失败: $e');
    }
    return null;
  }

  /// 字幕样式落盘键：当前播放内容 id（剧集 = 选中集）；多服务器时带
  /// serverId 前缀防碰撞。
  String get _subtitleStyleKey {
    final (id, serverId) = _currentSubtitleContent;
    final sid = serverId ?? widget.serverId;
    return sid != null ? '$sid:$id' : id;
  }

  Future<void> _selectEmbySubtitle(int embyIndex) async {
    final stream = _embySubtitleStreams[embyIndex];
    final isExternal =
        stream.isExternal || stream.subtitleLocationType == 'ExternalStream';
    LogService().log(
        'Player',
        '切字幕: engine=${_currentEngine.id} idx=$embyIndex codec=${stream.codec} '
            'external=$isExternal bitmap=${PlayerScreen.isBitmapSubtitleCodec(stream.codec)}');

    if (isExternal) {
      // 外挂字幕：用 fvp setMedia 加载外部文件，不重载流
      final (itemId, serverId) = _currentSubtitleContent;
      final embyService =
          ref.read(mediaServerForProvider(serverId ?? widget.serverId));
      final config =
          ref.read(embyConfigForProvider(serverId ?? widget.serverId));
      final mediaSourceId = await _resolveSubtitleMediaSourceId();
      if (mediaSourceId == null) {
        LogService().log('Player', '加载外挂字幕失败: 无法确定 MediaSourceId');
        if (mounted) showAppToast(context, '无法确定媒体版本，无法加载字幕');
        return;
      }
      final subtitleUrl = embyService.getSubtitleUrl(
        itemId,
        subtitleIndex: stream.index,
        mediaSourceId: mediaSourceId,
      );
      final token = config?.accessToken ?? '';
      if (token.isNotEmpty) {
        _player.setHttpHeaders(mediaAuthHeaders(subtitleUrl, token));
      }
      try {
        // 617：外挂字幕走 `sub-add ... select`，mpv 会把它**追加到容器末尾**
        // 并自动选中——此时「Emby 索引」与「容器内轨道序号」不再对应
        //（外挂轨总在最后）。故这里**不能**再按 `[embyIndex]` 选轨，否则会
        // 切到别的内嵌轨，面板显示与实际播放不一致。
        await _player.setMedia(subtitleUrl, type: AdapterMediaType.subtitle);
      } catch (e) {
        LogService().log('Player', '加载外挂字幕失败: $e');
      }
      // 「真实字幕轨数 - 1」选中末尾那条（外挂轨追加在末尾）。
      final count = _player.mediaInfo.subtitleCount;
      if (count > 0) _player.activeSubtitleTracks = [count - 1];
    } else {
      // 内嵌字幕：按 Emby 服务端流顺序映射到 mpv track id。
      _player.activeSubtitleTracks = [embyIndex];
    }

    _useServerSubtitleBurnIn = false;
    _activeSubtitleIndex = stream.index;
    _activeLocalSubtitlePath = null;
    // 618：样式写入延后到切轨窗口之后（窗口内写会叠加重建 → 卡顿）。
    _enterTrackSwitchWindow();
    // 620：MPV 的延迟是原生属性，切轨窗口结束后由 _enterTrackSwitchWindow
    // 的定时器补写（不再重新下载/改写字幕文件）。其他引擎仍走偏移重载。
    if (_currentEngine != PlayerEngine.mpv) {
      // 延迟 ≠0：窗口结束后再用偏移后的 SRT 替换刚激活的轨（避免在
      // 重建窗口内再触发一次 sub-add）。
      _maybeApplySubtitleDelay();
    }
  }

  void _selectEmbyAudio(int embyIndex) {
    // fvp: 通过 activeAudioTracks 选择音轨。
    // 【滤镜延后】mpv aid 切换本身要重建音频解码链（含 demuxer 重对齐），
    // 紧接着同步写 af/audio.avfilter 会再触发一次音频输出重建——两次重建
    // 叠加 = 明显卡顿（真机回归：切换音频卡住一下）。安卓 setAudioTrack
    // 只做纯轨切换、不在切轨路径改滤镜，此处对齐：滤镜延后到切轨完成
    //（300ms ≈ mpv 音频链重建窗口）后再按新 codec 落盘。
    // 618：进入切轨窗口（窗口内抑制字幕样式写入；音频滤镜本就延后 300ms）。
    _enterTrackSwitchWindow();
    _player.activeAudioTracks = [embyIndex];
    this._audioFilterDeferTimer?.cancel();
    this._audioFilterDeferTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      _applyAudioFilterPolicy(
        codec: embyIndex >= 0 && embyIndex < _embyAudioStreams.length
            ? _embyAudioStreams[embyIndex].codec
            : null,
      );
    });
  }

  // ========== 切轨窗口（618） ==========

  /// 进入切轨窗口：抑制样式写入，窗口结束后补写一次。
  ///
  /// 【618 真机回归：MPV 选字幕/音轨后画面卡住好久】`aid`/`sid` 切换本身
  /// 要重建解码链 + demuxer 重对齐；紧接着同步写 `sub-scale`/`sub-pos` 或
  /// 音频滤镜会**再触发一次重建** → 两次叠加 = 明显卡顿。
  ///
  /// 音轨侧早有 `_audioFilterDeferTimer`（300ms）先例；字幕侧一直是同步
  /// 写入，本轮补齐同构保护。
  ///
  /// 300ms ≈ mpv 轨道重建窗口（与 `_audioFilterDeferTimer` 取值一致）。
  void _enterTrackSwitchWindow() {
    _trackSwitchInFlight = true;
    _trackSwitchTimer?.cancel();
    _trackSwitchTimer = Timer(const Duration(milliseconds: 300), () {
      _trackSwitchInFlight = false;
      if (!mounted) return;
      // 窗口结束后补写一次样式（切轨期间被跳过的值在这里落地）。
      // 620：MPV 分支的 _applySubtitleStyle 已包含 sub-delay，无需另调。
      _applySubtitleStyle();
    });
  }

  // ========== 字幕样式（大小/位置/延迟） ==========

  /// 应用字幕大小/位置（mdk 属性，暂停也立即生效）。
  ///
  /// 引擎热切换/内容路由重建期间（[_switchingEngine]）跳过：此刻 [_player]
  /// 可能仍指向已释放的旧引擎，写入会命中悬垂原生对象（Windows 闪退根因）。
  /// 重建完成后 [._recreateEngineForLoad] 会再次调用本方法补写。
  void _applySubtitleStyle() {
    if (!PlayerScreen.canWriteSubtitleStyle(
      mounted: mounted,
      switchingEngine: _switchingEngine,
    )) {
      return;
    }
    // 618：切轨窗口内不写——mpv 正在重建解码链，此刻写属性会再触发一次
    // 重建（两次叠加 = 明显卡顿）。窗口结束后 _enterTrackSwitchWindow
    // 的定时器会补写。
    if (_trackSwitchInFlight) return;
    if (_currentEngine == PlayerEngine.mpv) {
      _player.setProperty('sub-scale', _subtitleScale.toStringAsFixed(2));
      // 621：位置统一走 `sub-pos`（**百分比**，对所有字幕类型生效）。
      //
      // 为什么不用 `sub-margin-y`（像素）：mpv 手册明确它只对
      // *unstyled text subtitles* 生效——**对 ASS 无效**；而 `sub-pos`
      // 手册写明 *This affects ASS subtitles as well*。统一用 `sub-pos`
      // 才能让 ASS / 位图 / SRT 三种类型都走同一条路径、行为一致。
      //
      // 相对 v1.5.40 的两处修正：
      // - `clamp(0, 150)` → `clamp(0, 100)`：手册警告 *Text subtitles may
      //   be **cut off** if the value is above 100*（libass 限制）；
      // - 保留 `(100 - marginY/4)` 的映射方向（marginY↑ = 字幕上移），
      //   与面板「位置」语义一致。
      final pos = (100 - _subtitleMarginY / 4).clamp(0, 100).round();
      _player.setProperty('sub-pos', '$pos');
      // 620：延迟走原生属性（毫秒 → 秒）。切轨后 mpv 会重建字幕链，
      // 三项在这里一次落全（比单独调 _applyMpvSubtitleDelay 更省）。
      _player.setProperty(
        'sub-delay',
        (_subtitleDelayMs / 1000.0).toStringAsFixed(3),
      );
      return;
    }
    final forceBitmapBottom =
        _currentEngine == PlayerEngine.mdk && _activeSubtitleIsBitmap;
    // 694：mdk 0.40.0 新增 `subtitle.delay`（秒）——切轨/样式补写时一并落。
    // 766：Erika 0.3.9 引擎级 setSubtitleDelay 同键同单位（秒），切轨重建后
    // 随样式一次落全（NipaErikaAdapter 映射）。
    if (_currentEngine == PlayerEngine.mdk ||
        _currentEngine == PlayerEngine.erika) {
      _player.setProperty(
        'subtitle.delay',
        (_subtitleDelayMs / 1000.0).toStringAsFixed(3),
      );
    }
    for (final write in PlayerScreen.subtitleStyleWrites(
      forceBitmapBottom: forceBitmapBottom,
      scale: _subtitleScale,
      marginY: _subtitleMarginY,
    )) {
      _player.setProperty(write.name, write.value);
    }
  }

  /// 滑杆拖动期间的去抖写入（100ms）；最终值由 [_applySubtitleStyle] 落定。
  void _scheduleSubtitleStyleApply() {
    _subtitleStyleApplyTimer?.cancel();
    _subtitleStyleApplyTimer = Timer(const Duration(milliseconds: 100), () {
      if (!mounted) return;
      _applySubtitleStyle();
    });
  }

  /// 按内容 id 恢复落盘样式（无记录沿用当前内存值）并套用到当前轨。
  Future<void> _restoreSubtitleStyleForContent() async {
    final prefs = await _subtitleStyleStore.get(_subtitleStyleKey);
    if (!mounted) return;
    if (prefs != null) {
      setState(() {
        _subtitleScale = prefs.scale;
        _subtitleMarginY = prefs.marginY;
        _subtitleDelayMs = prefs.delayMs;
      });
    }
    _applySubtitleStyle();
    _maybeApplySubtitleDelay(immediate: true);
  }

  void _onSubtitleScaleChanged(double v) {
    setState(() => _subtitleScale = v);
    _scheduleSubtitleStyleApply();
    _resetHideTimer();
    _scheduleSubtitleStyleSave();
    _syncNativePanelData();
  }

  void _onSubtitleMarginYChanged(int v) {
    setState(() => _subtitleMarginY = v);
    _scheduleSubtitleStyleApply();
    _resetHideTimer();
    _scheduleSubtitleStyleSave();
    _syncNativePanelData();
  }

  void _onSubtitleDelayChanged(int v) {
    setState(() => _subtitleDelayMs = v);
    _resetHideTimer();
    _scheduleSubtitleStyleSave();
    _syncNativePanelData();
    _subtitleDelayReloadTimer?.cancel();
    // 620：MPV 走原生 `sub-delay`（毫秒 → 秒，正=晚显示，与面板语义一致）。
    //
    // 【真机回归：拖延迟滑杆要等好几秒才生效】旧实现（重写字幕文件）流程是
    //   ① 重新下载整份字幕 → ② 改写时间轴 + 写临时文件 → ③ sub-add 新轨
    // 每拖一格都可能触发一次，且：
    // - 位图字幕（PGS/VobSub）**完全无法改写**（二进制），延迟彻底失效；
    // - 连续拖动会**堆积多条临时轨**（每次 sub-add 都新增一条）；
    // - 归零时要重新下载原轨（黑屏一瞬）；
    // - 每次都有网络往返。
    // mpv 的 `sub-delay` 是**单个属性**：立即生效、毫秒精度、对位图字幕
    // 同样有效、零网络、不动字幕内容（不影响 ASS 的 \move/\fade 相对时序）。
    if (_currentEngine == PlayerEngine.mpv) {
      _applyMpvSubtitleDelay(v);
      return;
    }
    // 694：mdk 0.40.0 起有 `subtitle.delay` 等价属性（秒，浮点）——同 620
    // 全部收益（立即生效/位图字幕有效/零网络/不动 ASS 相对时序），
    // 弃用重写文件方案。
    if (_currentEngine == PlayerEngine.mdk) {
      if (!_trackSwitchInFlight) {
        final seconds = (v / 1000.0).toStringAsFixed(3);
        _player.setProperty('subtitle.delay', seconds);
        LogService().log('Player', 'MDK subtitle.delay=$seconds（${v}ms）');
      }
      return;
    }
    // 766：Erika 0.3.9 起有引擎级 `setSubtitleDelay`（±10min，内嵌/外挂/
    // 位图同效）——与 MDK 共用 `subtitle.delay` 键（秒），由
    // NipaErikaAdapter 映射到 setSubtitleDelay。同样弃用重写文件方案。
    if (_currentEngine == PlayerEngine.erika) {
      if (!_trackSwitchInFlight) {
        final seconds = (v / 1000.0).toStringAsFixed(3);
        _player.setProperty('subtitle.delay', seconds);
        LogService().log('Player', 'Erika subtitle.delay=$seconds（${v}ms）');
      }
      return;
    }
    // 其余引擎（当前无；未来引擎若无等价属性）保留重写文件方案。
    if (v == 0) {
      // 归零：立即恢复原素材轨
      _restoreActiveSubtitleSource();
    } else {
      _maybeApplySubtitleDelay();
    }
  }

  /// MPV 字幕延迟：写原生 `sub-delay` 属性（620）。
  ///
  /// mpv 语义：正值 = 字幕**延后**出现，负值 = **提前**——与面板
  /// 「正=晚显示」一致，故直接 `delayMs / 1000` 映射。
  ///
  /// 单位是**秒**（浮点），面板是毫秒整数（±5000ms / 步进 100ms）。
  void _applyMpvSubtitleDelay(int delayMs) {
    // 切轨窗口内不写（618）：sid 重建期间写属性会叠加重建 → 卡顿。
    // 窗口结束后 _enterTrackSwitchWindow 的定时器会补写样式；
    // 延迟值已在 `_subtitleDelayMs` 里，补写时随 _applySubtitleStyle 一起落。
    if (_trackSwitchInFlight) return;
    final seconds = (delayMs / 1000.0).toStringAsFixed(3);
    _player.setProperty('sub-delay', seconds);
    LogService().log('Player', 'MPV sub-delay=$seconds（${delayMs}ms）');
  }

  void _onSubtitleStyleReset() {
    final hadDelay = _subtitleDelayMs != SubtitleStylePanel.defaultDelayMs;
    setState(() {
      _subtitleScale = SubtitleStylePanel.defaultScale;
      _subtitleMarginY = SubtitleStylePanel.defaultMarginY;
      _subtitleDelayMs = SubtitleStylePanel.defaultDelayMs;
    });
    _applySubtitleStyle();
    _resetHideTimer();
    _scheduleSubtitleStyleSave();
    _subtitleDelayReloadTimer?.cancel();
    // 620：MPV 归零只需把 `sub-delay` 写成 0（无需重新下载原轨）。
    // 766：MDK/Erika 同理——`_applySubtitleStyle` 已把 subtitle.delay 写 0；
    // 只有「重写文件」引擎才需要恢复原素材轨（重写轨替换了激活轨）。
    if (_currentEngine == PlayerEngine.mpv) {
      _applyMpvSubtitleDelay(0);
    } else if (hadDelay &&
        PlayerScreen.subtitleDelayViaFileRewrite(_currentEngine)) {
      _restoreActiveSubtitleSource();
    }
  }

  /// 样式落盘去抖（500ms）：滑杆连续拖动只写最后一次。
  void _scheduleSubtitleStyleSave() {
    _subtitleStyleSaveTimer?.cancel();
    _subtitleStyleSaveTimer = Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      unawaited(_subtitleStyleStore.put(
        _subtitleStyleKey,
        SubtitleStylePrefs(
          scale: _subtitleScale,
          marginY: _subtitleMarginY,
          delayMs: _subtitleDelayMs,
        ),
      ));
    });
  }

  /// 延迟 ≠0 且有激活字幕轨时重载偏移字幕
  ///（轨刚定型时立即，滑杆拖动时 300ms 去抖）。
  void _maybeApplySubtitleDelay({bool immediate = false}) {
    _subtitleDelayReloadTimer?.cancel();
    // 766：引擎级延迟全覆盖（MPV/MDK/Erika）→ 重写文件只作未来引擎兜底。
    // 短路还顺带修掉 620/694 遗留隐患：本方法在 _autoSelectDefaultTracks /
    // _restoreSubtitleStyleForContent / _loadLocalSubtitle 三个调用点没有
    // 引擎分流，MPV/MDK 存延迟 ≠0 时会「原生属性 + 重写轨」双重偏移（翻倍）。
    if (!PlayerScreen.subtitleDelayViaFileRewrite(_currentEngine)) return;
    if (_activeSubtitleIndex == null || _subtitleDelayMs == 0) return;
    // 618：切轨窗口内不重载——`_reloadSubtitleForDelay` 会重新下载整份
    // 字幕 + 写临时文件 + `sub-add` 新轨，在 mpv 重建窗口内叠加 = 卡顿。
    // 窗口结束后再走（`immediate` 也延后到窗口外，语义仍正确）。
    if (_trackSwitchInFlight) {
      _subtitleDelayReloadTimer = Timer(
        const Duration(milliseconds: 300),
        () => _maybeApplySubtitleDelay(immediate: true),
      );
      return;
    }
    if (immediate) {
      unawaited(_reloadSubtitleForDelay());
    } else {
      _subtitleDelayReloadTimer = Timer(
        const Duration(milliseconds: 300),
        () => unawaited(_reloadSubtitleForDelay()),
      );
    }
  }

  /// 恢复当前字幕轨原素材（延迟归零/重置时）。
  void _restoreActiveSubtitleSource() {
    final idx = _activeSubtitleIndex;
    if (idx == null) return;
    if (idx == -1) {
      final path = _activeLocalSubtitlePath;
      if (path == null) return;
      unawaited(_loadSubtitleFileIntoPlayer(path));
    } else {
      final pos = _embySubtitleStreams.indexWhere((s) => s.index == idx);
      if (pos >= 0) _selectEmbySubtitle(pos);
    }
  }

  /// 按 [_subtitleDelayMs] 偏移后重载当前字幕轨：
  /// Emby 轨下载 SRT（服务端转出）/ 本地文件直读 → 偏移 → 临时文件 →
  /// setMedia 外挂并激活。
  Future<void> _reloadSubtitleForDelay() async {
    if (!mounted) return;
    final idx = _activeSubtitleIndex;
    if (idx == null || _subtitleDelayMs == 0) return;
    try {
      String? text;
      if (idx == -1) {
        final path = _activeLocalSubtitlePath;
        if (path == null) return;
        text = await File(path).readAsString();
      } else {
        final (itemId, serverId) = _currentSubtitleContent;
        final service =
            ref.read(mediaServerForProvider(serverId ?? widget.serverId));
        final mediaSourceId = await _resolveSubtitleMediaSourceId();
        if (mediaSourceId == null) {
          LogService().log('Player', '字幕延迟重载失败: 无法确定 MediaSourceId');
          return;
        }
        text = await service.fetchSubtitleText(
          itemId,
          subtitleIndex: idx,
          mediaSourceId: mediaSourceId,
        );
      }
      if (text.isEmpty || !mounted) return;
      final dir = await getTemporaryDirectory();
      final path = await SubtitleDelayFile.write(
        text: text,
        delayMs: _subtitleDelayMs,
        dir: dir,
      );
      if (!mounted) return;
      await _loadSubtitleFileIntoPlayer(path);
    } catch (e) {
      LogService().log('Player', '字幕延迟重载失败: $e');
    }
  }

  /// setMedia 外挂字幕文件并激活末轨（新轨追加在末尾）；返回激活位置。
  ///
  /// setMedia 是同步追加，count-1 语义成立。
  Future<int> _loadSubtitleFileIntoPlayer(String path) async {
    await _player.setMedia(path, type: AdapterMediaType.subtitle);
    final count = _player.mediaInfo.subtitleCount;
    if (count > 0) {
      _player.activeSubtitleTracks = [count - 1];
      return count - 1;
    }
    return -1;
  }

  Future<void> _loadLocalSubtitle() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['srt', 'ass', 'ssa', 'vtt', 'sub', 'idx'],
      );
      if (result == null || result.files.isEmpty || !mounted) return;

      final file = result.files.first;
      final filePath = file.path;
      if (filePath == null) return;

      // 加载本地字幕文件
      await _loadSubtitleFileIntoPlayer(filePath);

      setState(() {
        _activeSubtitleIndex = -1;
        _activeLocalSubtitlePath = filePath;
        _useServerSubtitleBurnIn = false;
      });
      _applySubtitleStyle();
      // 延迟 ≠0：用偏移后的副本替换本地原文件
      _maybeApplySubtitleDelay();

      if (mounted) {
        showAppToast(context, '已加载字幕: ${file.name}');
      }
    } catch (e) {
      LogService().log('Player', '加载本地字幕失败: $e');
      if (mounted) {
        showAppToast(context, '加载字幕失败: $e');
      }
    }
  }
}

/// 同时监听两个 ValueNotifier 的 Builder
class ValueListenableBuilder2<A, B> extends StatelessWidget {
  final ValueListenable<A> first;
  final ValueListenable<B> second;
  final Widget Function(BuildContext, A, B, Widget?) builder;
  final Widget? child;

  const ValueListenableBuilder2({
    super.key,
    required this.first,
    required this.second,
    required this.builder,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<A>(
      valueListenable: first,
      builder: (context, a, _) {
        return ValueListenableBuilder<B>(
          valueListenable: second,
          builder: (context, b, child) {
            return builder(context, a, b, child);
          },
          child: child,
        );
      },
    );
  }
}

/// 679：房间面板窗的**底层渐变**（玻璃的折射源）。
///
/// 【为什么不用纯色】纯 `0xFF12121C` 会让上面的玻璃层「折射出死黑」，
/// 磨砂感变成一块实板。这里用「近黑 → 略亮 → 近黑」的竖向渐变，
/// 玻璃才有可辨识的层次（用户要求「黑底磨砂感、有点透」）。
class _RoomPanelBackdrop extends StatelessWidget {
  const _RoomPanelBackdrop();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF0B0B10),
            Color(0xFF14141E),
            Color(0xFF0B0B10),
          ],
        ),
      ),
    );
  }
}

/// 679：极淡的柔光光斑（给玻璃提供可折射的层次）。
///
/// 透明度刻意压得很低（4~6%）——用户明确「磨砂感不要太重」。
/// 它不参与交互，也不消耗额外图层（纯 Decoration）。
class _GlowOrb extends StatelessWidget {
  const _GlowOrb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: size,
        height: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [color, color.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }
}

/// 681：房间并排——面板窗 move/resize 监听。
///
/// 【为什么需要】681 删掉了 Qt 侧每 50ms 的「把 Qt 拽回原位」轮询，
/// 双向跟随改由事件驱动。本类负责「用户拖动/缩放**面板窗**」这一半：
/// 通知播放页把新矩形下发给 Qt（`setWindowRect`）。
///
/// 【防回环】播放页在响应 Qt 拖动时会程序性 `setBounds` 面板，那也会
/// 触发本监听；播放页用 `_applyingFollowBounds` 标志过滤掉。
class _RoomSplitWindowListener with WindowListener {
  _RoomSplitWindowListener(this._onChanged);

  final VoidCallback _onChanged;

  @override
  void onWindowMove() => _onChanged();

  @override
  void onWindowResized() => _onChanged();

  @override
  void onWindowMoved() => _onChanged();
}

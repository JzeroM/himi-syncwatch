import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';
import 'package:himi_syncwatch/services/player/player_adapter.dart';
import 'package:himi_syncwatch/services/player/anime4k/anime4k_catalog.dart';
import 'package:himi_syncwatch/services/player/anime4k/erika_upscaler_mapping.dart';
import 'package:himi_syncwatch/services/player/player_engine.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/glass/glass_controls.dart';
import 'package:himi_syncwatch/widgets/settings/device_capability_card.dart';
import 'package:himi_syncwatch/widgets/tv/tv_app_bar_icon_button.dart';
import 'package:himi_syncwatch/core/himi_text.dart';

/// 「播放器配置」：顶部 TabBar 按引擎分页（MDK / Erika / MPV），
/// 每个 tab 是**该引擎专属设置**。
///
/// 内核选择在播放器顶栏切换；本页按当前平台可用内核展示各自设置。
/// tab 列表 = 当前平台可用内核（Android TV: MDK/Erika/MPV；
/// 其余平台单引擎无切换）；MDK / Erika tab 顶部展示设备能力评估卡片。
class EngineConfigScreen extends ConsumerStatefulWidget {
  const EngineConfigScreen({super.key});

  @override
  ConsumerState<EngineConfigScreen> createState() => _EngineConfigScreenState();
}

class _EngineConfigScreenState extends ConsumerState<EngineConfigScreen>
    with SingleTickerProviderStateMixin {
  late final List<PlayerEngine> _engines;
  late final TabController _tab;

  @override
  void initState() {
    super.initState();
    // 681：单引擎平台（安卓手机/鸿蒙/Windows/iOS）只出一个 tab
    _engines = PlayerEngineFactory.supportedEngines(
      tvMode: ref.read(settingsProvider).tvMode,
    );
    _tab = TabController(length: _engines.length, vsync: this);
  }

  @override
  void dispose() {
    _tab.dispose();
    // 697：板块焦点节点随页面销毁释放（否则反复进出会泄漏 FocusNode）
    for (final node in _boardFocusNodes.values) {
      node.dispose();
    }
    _boardFocusNodes.clear();
    super.dispose();
  }

  /// 697：TV 点引擎板块 → 进该引擎独立子页。
  ///
  /// 返回时焦点回到进入时那个板块（`SettingsCategoryCard` 的 `autofocus`
  /// 只在首次构建生效，故返回后主动请求一次焦点）。
  Future<void> _openEngineDetail(
    BuildContext context,
    PlayerEngine engine,
  ) async {
    await context.push('/settings/player/engine-config/${engine.id}');
    if (!mounted) return;
    // 回到列表后把焦点还给刚才那个板块（用户明确要求）。
    //
    // 【为什么要等一帧】`push` 返回时子页的路由退出动画可能还没结束，
    // 此刻板块的 `Focus` 尚未重新挂上——立即 `requestFocus()` 会被
    // 焦点系统丢弃（真机表现为「返回后焦点回到第一个板块」）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final node = _boardFocusNodes[engine];
      if (node != null && node.context != null) {
        node.requestFocus();
      }
    });
  }

  /// 每个引擎板块的焦点节点（用于返回时恢复焦点）。
  final Map<PlayerEngine, FocusNode> _boardFocusNodes = {};

  FocusNode _boardFocusNode(PlayerEngine engine) => _boardFocusNodes.putIfAbsent(
        engine,
        () => FocusNode(debugLabel: 'engineBoard_${engine.id}'),
      );

  static IconData _engineIcon(PlayerEngine engine) => switch (engine) {
        PlayerEngine.mdk => Icons.memory,
        PlayerEngine.erika => Icons.auto_awesome,
        PlayerEngine.mpv => Icons.movie_filter_outlined,
      };

  static String _engineBoardSubtitle(PlayerEngine engine) => switch (engine) {
        PlayerEngine.mdk => 'MDK / FVP，兼容性与 HDR 直通',
        PlayerEngine.erika => 'Erika，Rust 内核，原生位图字幕',
        PlayerEngine.mpv => 'MPV / libmpv，Surface/纹理可配',
      };

  @override
  Widget build(BuildContext context) {
    // 690：TV 多引擎用分段胶囊（遥控器友好），非 TV 保留 TabBar。
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    return SettingsPageBackground(
      child: Scaffold(
        key: const ValueKey('engineConfigPage'),
        backgroundColor: Colors.transparent,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          title: const Text('播放器配置'),
          backgroundColor: Colors.transparent,
          elevation: 0,
          flexibleSpace: const GlassBackdrop(),
          leading: const TvBackButton(),
          // 681：单引擎平台不渲染 TabBar（只有一个 tab 时纯占位）。
          // 690：**TV 多引擎用分段胶囊**（遥控器左右键切换），不用 TabBar。
          bottom: _engines.length <= 1 || tvMode
              ? null
              : TabBar(
                  controller: _tab,
                  isScrollable: _engines.length > 2,
                  tabs: [for (final e in _engines) Tab(text: e.label)],
                ),
        ),
        body: tvMode && _engines.length > 1
            // 697：TV 改为**纵向引擎板块**。
            //
            // 【为什么换掉分段胶囊】690 的 `_EngineSegmentedSelector` 用了
            // `Focus(canRequestFocus: false)`——节点永远拿不到焦点，
            // `onKeyEvent` 里的左右键处理是死代码，遥控器切不到别的引擎
            //（真机反馈「焦点切换不到别的引擎上」）。
            //
            // 现在每引擎一张 `SettingsCategoryCard`（TV 下自带焦点环，
            // 上下键天然可遍历），点击进独立子页；返回时焦点回到本板块。
            ? ListView(
                key: const ValueKey('engineBoardList'),
                padding: EdgeInsets.only(
                  top: GlassConfig.topInsetOf(context) + 8,
                  bottom: GlassConfig.bottomReserveOf(context),
                ),
                children: [
                  for (final e in _engines)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: SettingsCategoryCard(
                        key: ValueKey('engineBoard_${e.id}'),
                        icon: _engineIcon(e),
                        title: e.label,
                        subtitle: _engineBoardSubtitle(e),
                        tvMode: tvMode,
                        autofocus: e == _engines.first,
                        focusNode: _boardFocusNode(e),
                        onTap: () => _openEngineDetail(context, e),
                      ),
                    ),
                ],
              )
            : TabBarView(
                controller: _tab,
                children: [
                  for (final e in _engines) EngineTabBody(engine: e),
                ],
              ),
      ),
    );
  }
}

/// 单个引擎的设置项列表（697：抽为公开组件，供 [EngineDetailScreen] 复用）。
///
/// 非 TV 平台由「播放器配置」的 TabBar 直接内嵌；TV 平台由引擎板块
/// 跳转到独立子页后复用同一份内容（单一事实源，避免两处漂移）。
class EngineTabBody extends ConsumerWidget {
  const EngineTabBody({
    super.key,
    required this.engine,
    this.topPadding,
  });

  final PlayerEngine engine;

  /// 顶部内边距。null = 按 TabBar 场景计算（默认）。
  ///
  /// TV 子页没有 TabBar，传 `GlassConfig.topInsetOf(context)` 即可。
  final double? topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListView(
      key: ValueKey('engineTab_${engine.id}'),
      padding: EdgeInsets.only(
        top: topPadding ??
            (GlassConfig.topInsetOf(context) + kTextTabBarHeight),
        bottom: GlassConfig.bottomReserveOf(context),
      ),
      children: engineSettingChildren(context, ref, engine),
    );
  }
}

/// 697：按引擎取设置项列表（**单一事实源**）。
///
/// 非 TV 平台的 TabBar 与 TV 的引擎子页都走这里，避免两处设置项漂移。
List<Widget> engineSettingChildren(
  BuildContext context,
  WidgetRef ref,
  PlayerEngine engine,
) {
  final settings = ref.watch(settingsProvider);
  final notifier = ref.read(settingsProvider.notifier);
  return switch (engine) {
    PlayerEngine.mdk => _mdkChildren(context, settings, notifier),
    PlayerEngine.erika => _erikaChildren(context, settings, notifier),
    PlayerEngine.mpv => _mpvChildren(context, settings, notifier),
  };
}

List<Widget> _mpvChildren(
  BuildContext context,
  AppSettings settings,
  SettingsNotifier notifier,
) {
  return [
    SettingsGroupCard(
      icon: Icons.play_circle_outlined,
      title: '内核',
      children: [
        // 640：原文案写死「HarmonyOS MPV」+「ohcodec 硬件解码」——Android /
        // Windows 也用 MPV（默认内核），且硬解器按平台不同
        // （Android=MediaCodec、Windows=D3D11/DXVA、鸿蒙=ohcodec）。
        // 685：Windows 已统一为 MPV（Qt 独立播放窗 + vo=gpu-next 直出），
        // 原先「641：Windows 已移除 MPV」的说明已过时。
        const SettingsRow(
          icon: Icons.play_circle_outlined,
          title: 'MPV',
          subtitle: 'libmpv 内核（Android / Windows / 鸿蒙默认），'
              '支持平台硬件解码、ASS/PGS 字幕与网络缓存。'
              'Windows 走原生顶层窗口 + vo=gpu-next，支持 HDR 直出',
        ),
      ],
    ),
    // 695：缓冲双滑杆（三端统一默认 256MB/60s；TV 遥控：整行聚焦 +
    // 左右键 ±step 调值，settingsTvSliderRow 既有范式）。
    SettingsGroupCard(
      icon: Icons.sd_storage_outlined,
      title: '缓冲',
      children: [
        settingsTvSliderRow(
          context: context,
          tvMode: settings.tvMode,
          icon: Icons.sd_storage_outlined,
          title: '最大缓冲大小',
          subtitle: '抗网速波动的缓存上限（越大越费内存），默认 500 MB',
          sliderKey: 'mpvMaxBufferMb',
          value: settings.mpvMaxBufferMb.toDouble(),
          min: 32,
          max: 2048,
          divisions: 63,
          label: '${settings.mpvMaxBufferMb} MB',
          step: 32,
          onChanged: (v) => notifier.update(mpvMaxBufferMb: v.round()),
        ),
        settingsTvSliderRow(
          context: context,
          tvMode: settings.tvMode,
          icon: Icons.timer_outlined,
          title: '最大缓冲时长',
          subtitle: '提前缓冲的最长时间，秒，默认 60 s',
          sliderKey: 'mpvMaxBufferSecs',
          value: settings.mpvMaxBufferSecs.toDouble(),
          min: 5,
          max: 600,
          divisions: 119,
          label: '${settings.mpvMaxBufferSecs} 秒',
          step: 5,
          onChanged: (v) => notifier.update(mpvMaxBufferSecs: v.round()),
        ),
      ],
    ),
    // 694：解码方式与视频路径从设置页移除——解码模式改为播放器顶栏胶囊
    // （SW/HW/HW+），视频路径 MPV 全平台恒 Surface（按解码模式自动路由）。
    // 655：渲染器手动选择（仅 Android Surface 路径有意义）。
    //
    // 取代 639 的「GLES 版本自动探测」——版本号无法预测 gpu-next 能否
    // 真正跑起来（驱动可能虚报，Mali-450 就是典型）。现在由用户决定，
    // 遇到黑屏/花屏时手动切 gpu。
    if (defaultTargetPlatform == TargetPlatform.android)
      SettingsGroupCard(
        icon: Icons.memory_outlined,
        title: '渲染',
        children: [
          settingOptionTile(
            context: context,
            tvMode: settings.tvMode,
            icon: Icons.memory_outlined,
            title: '渲染器',
            subtitle: '默认 gpu-next（支持 HDR 直出）。'
                '若出现黑屏或花屏，切到「gpu（兼容）」',
            labels: AppSettings.mpvRendererLabels,
            value: settings.mpvRenderer,
            onSelected: (v) => notifier.update(mpvRenderer: v),
          ),
        ],
      ),
    // ── 音频直通（bitstream passthrough）────────────────────
    // 【700】三端可见（iOS 走 Erika 无 mpv 通路，隐藏）；鸿蒙仅支持
    // E-AC-3（Dolby Digital+/Atmos），Android/Windows 全格式。
    if (defaultTargetPlatform != TargetPlatform.iOS)
      SettingsGroupCard(
        icon: Icons.speaker_outlined,
        title: '音频直通',
        children: [
          settingsTvWrapRow(
            tvMode: settings.tvMode,
            onTap: () {
              final on = !settings.audioPassthrough;
              notifier.update(audioPassthrough: on);
              // 关直通时兜底无意义（PCM 本地解码时转 AC3 白烧 CPU）→ 一并关。
              if (!on && settings.audioPassthroughFallback) {
                notifier.update(audioPassthroughFallback: false);
              }
            },
            child: SettingsRow(
              icon: Icons.speaker_outlined,
              title: '音频直通',
              subtitle: 'AC3/E-AC-3/DTS/TrueHD 比特流直发功放/回音壁解码',
              detail: 'AC3/E-AC-3/DTS/TrueHD 比特流直发功放/回音壁解码（需外接设备'
                  '且系统输出设为 RAW/直通；ARC 只过 AC3/DTS 核心，无损需 eARC）。'
                  '鸿蒙仅支持 E-AC-3（Dolby Digital+/Atmos）',
              trailing: GlassSwitch(
                value: settings.audioPassthrough,
                onChanged: (v) {
                  notifier.update(audioPassthrough: v);
                  if (!v && settings.audioPassthroughFallback) {
                    notifier.update(audioPassthroughFallback: false);
                  }
                },
              ),
            ),
          ),
          // 子开关：仅直通开时可用（置灰体现依赖）。
          settingsTvWrapRow(
            tvMode: settings.tvMode,
            onTap: settings.audioPassthrough
                ? () => notifier.update(
                    audioPassthroughFallback: !settings.audioPassthroughFallback)
                : () {}, // 置灰态：TV 焦点壳回调留空（视觉置灰由开关承担）
            child: SettingsRow(
              icon: Icons.transform_outlined,
              title: 'PCM 转 AC3 兜底',
              subtitle: '多声道 PCM 转码透传，老功放也能出环绕',
              detail: '多声道 PCM（AAC 5.1/FLAC 等）转码透传，老功放也能出环绕；'
                  '有 CPU 开销与轻微音质损耗，无损功放无需开启',
              contentPadding: const EdgeInsetsDirectional.only(start: 56, end: 16),
              trailing: GlassSwitch(
                value: settings.audioPassthroughFallback,
                // 依赖主开关：直通关时置灰不可点。
                onChanged: settings.audioPassthrough
                    ? (v) => notifier.update(audioPassthroughFallback: v)
                    : null,
              ),
            ),
          ),
        ],
      ),
    // 685：Windows **不再展示**「使用 Qt 播放器窗口」开关——
    // Qt 窗口是 Windows 上唯一完整的播放器（进度条/播放控制/音量/
    // 选集/音轨/字幕）。关掉只剩「有视频没控件」的裸窗口，没有合理
    // 场景。运行时由 `MpvSessionPlatform.qtPlayerEnabled` 恒 true 兜底。

    // ── 698：SDR→HDR 增强（mpv 直出 + 可选动态上映射着色器）──
    SettingsGroupCard(
      icon: Icons.hdr_plus_outlined,
      title: 'SDR→HDR 增强',
      children: [
        const SettingsRow(
          icon: Icons.hdr_plus_outlined,
          title: 'SDR→HDR 增强',
          subtitle: 'SDR 片源在 HDR 屏上以更高亮度输出。仅 HDR 屏 + SDR 片源生效，'
              '其余静默跳过（iOS 无 mpv 通路）',
        ),
        settingsTvWrapRow(
          tvMode: settings.tvMode,
          onTap: () => notifier.update(sdrToHdr: !settings.sdrToHdr),
          child: SettingsRow(
            icon: Icons.hdr_on_outlined,
            title: 'SDR→HDR 直出',
            subtitle: 'mpv 把 SDR 片源以 PQ/HDR 直出（①）',
            trailing: GlassSwitch(
              value: settings.sdrToHdr,
              onChanged: (v) {
                // 699：与「动态亮度增强」解耦——关直出不再联动关着色器
                //（着色器跟随输出状态自动生效/停用）。
                notifier.update(sdrToHdr: v);
              },
            ),
          ),
        ),
        if (settings.sdrToHdr)
          settingOptionTile(
            context: context,
            tvMode: settings.tvMode,
            icon: Icons.light_mode_outlined,
            title: '目标峰值亮度',
            subtitle: 'SDR→HDR 输出峰值（nits）；对齐显示器峰值',
            labels: const {
              '600': '600 nits',
              '1000': '1000 nits',
              '1500': '1500 nits',
              '2000': '2000 nits',
            },
            value: '${settings.sdrToHdrTargetNits}',
            onSelected: (v) =>
                notifier.update(sdrToHdrTargetNits: int.tryParse(v) ?? 1000),
          ),
      ],
    ),

    // ── 699：杜比视界 P7 FEL 增强层合成（mpv 0.42+ / gpu-next）──
    SettingsGroupCard(
      icon: Icons.movie_filter_outlined,
      title: '杜比视界',
      children: [
        settingsTvWrapRow(
          tvMode: settings.tvMode,
          onTap: () => notifier.update(dvFel: !settings.dvFel),
          child: SettingsRow(
            icon: Icons.movie_filter_outlined,
            title: '杜比视界 P7 FEL 增强层合成',
            subtitle: '双层杜比视界（P7）合成增强层，画质更完整',
            detail: '双层杜比视界（P7）合成增强层，画质更完整；逐帧合成占用 GPU，'
                '默认关闭，低端设备可保持关闭',
            trailing: GlassSwitch(
              value: settings.dvFel,
              onChanged: (v) => notifier.update(dvFel: v),
            ),
          ),
        ),
      ],
    ),

    // ── 694：Anime4K 实时画质增强（mpv glsl-shaders）──
    // 694 真机验证后四端一致展示（含鸿蒙；调试面板另有快捷开关）。
    SettingsGroupCard(
      icon: Icons.auto_awesome_outlined,
      title: '画质增强',
      children: [
        const SettingsRow(
          icon: Icons.auto_awesome_outlined,
          title: '画质增强',
          subtitle: 'GLSL 着色器：Anime4K（超分锐化）/ 动态亮度增强。单选；'
              '增强会占用 GPU',
        ),
        // 698/699：增强着色器**单选**（off / anime4k / dynamicBrightness）——
        // 二者同写 mpv glsl-shaders 槽位，互斥。动态亮度增强跟随「输出是否
        // HDR」生效（HDR 片源或开直出；SDR 输出不应用），与开关①解耦。
        settingOptionTile(
          context: context,
          tvMode: settings.tvMode,
          icon: Icons.brush_outlined,
          title: '增强着色器',
          subtitle: '关 / Anime4K / 动态亮度增强（单选互斥；HDR 输出时生效）',
          labels: const {
            'off': '关',
            'anime4k': 'Anime4K（超分锐化）',
            'dynamicBrightness': '动态亮度增强',
          },
          value: settings.dynamicBrightness
              ? 'dynamicBrightness'
              : (settings.anime4kEnabled ? 'anime4k' : 'off'),
          onSelected: (v) {
            // 699：与开关①解耦——不拦截、不联动（SDR 片源想生效开直出即可，
            // 状态行/子标题已说明；选中与否都随时可切）。
            notifier.update(
              anime4kEnabled: v == 'anime4k',
              dynamicBrightness: v == 'dynamicBrightness',
            );
          },
        ),
        settingOptionTile(
          context: context,
          tvMode: settings.tvMode,
          icon: Icons.tune_outlined,
          title: '增强模式',
          subtitle: 'A=标准 / B=抗噪 / C=高画质（+ 高光钳制）；'
              '+ =柔和修复；ArtCNN=画质最好耗电最高',
          // 「关闭」由总开关控制，模式下拉不含 off；历史存档若为 off 则回退 b。
          labels: {
            for (final m in Anime4KMode.values)
              if (m != Anime4KMode.off) m.id: m.label,
          },
          value: settings.anime4kMode == Anime4KMode.off.id
              ? Anime4KMode.b.id
              : settings.anime4kMode,
          onSelected: (v) => notifier.update(anime4kMode: v),
        ),
        settingOptionTile(
          context: context,
          tvMode: settings.tvMode,
          icon: Icons.high_quality_outlined,
          title: '画质档',
          subtitle: 'CNN 尺寸（Fast=S / Balanced=M / High=L）；'
              '越高越清晰，也越耗 GPU',
          labels: {for (final q in Anime4KQuality.values) q.id: q.label},
          value: settings.anime4kQuality,
          onSelected: (v) => notifier.update(anime4kQuality: v),
        ),
        settingsTvWrapRow(
          tvMode: settings.tvMode,
          onTap: () => notifier.update(anime4kIn4k: !settings.anime4kIn4k),
          child: SettingsRow(
            icon: Icons.four_k_outlined,
            title: '4K 内容强开',
            subtitle: '默认跳过 4K+ 内容防过热；开启后强制增强',
            trailing: GlassSwitch(
              value: settings.anime4kIn4k,
              onChanged: (v) => notifier.update(anime4kIn4k: v),
            ),
          ),
        ),
        settingsTvWrapRow(
          tvMode: settings.tvMode,
          onTap: () => notifier.update(anime4kOnHdr: !settings.anime4kOnHdr),
          child: SettingsRow(
            icon: Icons.hdr_strong_outlined,
            title: 'HDR 内容强开',
            subtitle: '默认跳过 HDR/DV 内容（管线兼容未实测）；开启后强制增强',
            trailing: GlassSwitch(
              value: settings.anime4kOnHdr,
              onChanged: (v) => notifier.update(anime4kOnHdr: v),
            ),
          ),
        ),
      ],
    ),
  ];
}

// ── MDK ───────────────────────────────────────────────────
List<Widget> _mdkChildren(
  BuildContext context,
  AppSettings settings,
  SettingsNotifier notifier,
) {
  return [
    // 启动设备能力评估结果（HDR/GL/Vulkan/硬解/DV）+ 路由策略预览
    const DeviceCapabilityCard(),
    SettingsGroupCard(
      icon: Icons.surround_sound_outlined,
      title: '音频',
      children: [
        settingsTvWrapRow(
          tvMode: settings.tvMode,
          onTap: () => notifier.update(stereoDownmix: !settings.stereoDownmix),
          child: SettingsRow(
            icon: Icons.surround_sound_outlined,
            title: '立体声降混',
            subtitle: '将多声道音频降混为立体声（解决部分声道无声问题）',
            trailing: GlassSwitch(
              value: settings.stereoDownmix,
              onChanged: (v) => notifier.update(stereoDownmix: v),
            ),
          ),
        ),
      ],
    ),
    // ── 网络流缓冲（v1.2.29，setBufferRange / demux.buffer.ranges）──
    // 弱网/高码率（如 4K remux）"一顿一顿"时调大；修改后下次起播生效。
    SettingsGroupCard(
      icon: Icons.wifi_tethering_outlined,
      title: '网络流缓冲',
      children: [
        settingsTvSliderRow(
          context: context,
          tvMode: settings.tvMode,
          icon: Icons.download_outlined,
          title: '最小缓冲',
          subtitle: '${settings.mdkBufferMinMs} ms：起播/欠载恢复前需攒够的缓冲。'
              '越大越不易"一顿一顿"，起播越慢',
          sliderKey: 'mdkBufferMinSlider',
          value: settings.mdkBufferMinMs.toDouble(),
          min: AppSettings.mdkBufferMinMsLower.toDouble(),
          max: AppSettings.mdkBufferMinMsUpper.toDouble(),
          divisions: (AppSettings.mdkBufferMinMsUpper -
                  AppSettings.mdkBufferMinMsLower) ~/
              100,
          label: '${settings.mdkBufferMinMs} ms',
          step: 100,
          onChanged: (v) => notifier.update(mdkBufferMinMs: v.round()),
        ),
        settingsTvSliderRow(
          context: context,
          tvMode: settings.tvMode,
          icon: Icons.storage_outlined,
          title: '最大缓冲',
          subtitle: settings.mdkBufferMaxMs == 0
              ? '无限：最大程度扛网络抖动（占内存最多）'
              : '${settings.mdkBufferMaxMs} ms：缓冲上限，越大越扛网络抖动、'
                  '不影响延迟（占内存）',
          sliderKey: 'mdkBufferMaxSlider',
          value: settings.mdkBufferMaxMs.toDouble(),
          min: AppSettings.mdkBufferMaxMsLower.toDouble(),
          max: AppSettings.mdkBufferMaxMsUpper.toDouble(),
          divisions: AppSettings.mdkBufferMaxMsUpper ~/ 1000,
          label: settings.mdkBufferMaxMs == 0
              ? '无限'
              : '${settings.mdkBufferMaxMs} ms',
          step: 1000,
          onChanged: (v) => notifier.update(mdkBufferMaxMs: v.round()),
        ),
        settingOptionTile(
          context: context,
          tvMode: settings.tvMode,
          icon: Icons.layers_outlined,
          title: '段缓存',
          subtitle: settings.mdkDemuxCacheRanges == 0
              ? '关闭：不保留已下载数据（后退 seek 需重下）'
              : '${settings.mdkDemuxCacheRanges} 段：网络流只下一次、加速后退 '
                  'seek（纯内存，占内存）',
          labels: const {
            '0': '关闭',
            '2': '2 段',
            '4': '4 段',
            '8': '8 段',
            '16': '16 段',
            '32': '32 段',
          },
          value: '${settings.mdkDemuxCacheRanges}',
          onSelected: (v) => notifier.update(mdkDemuxCacheRanges: int.parse(v)),
        ),
      ],
    ),
    if (defaultTargetPlatform == TargetPlatform.android)
      SettingsGroupCard(
        icon: Icons.video_settings_outlined,
        title: '输出',
        children: [
          settingOptionTile(
            context: context,
            tvMode: settings.tvMode,
            icon: Icons.speaker_outlined,
            title: '音频后端',
            subtitle: audioRendererDescription(settings.audioRenderer),
            labels: AppSettings.audioRendererLabels,
            value: settings.audioRenderer,
            onSelected: (v) => notifier.update(audioRenderer: v),
          ),
          settingOptionTile(
            context: context,
            tvMode: settings.tvMode,
            icon: Icons.video_settings_outlined,
            title: '视频输出',
            subtitle: videoOutputDescription(settings.videoOutput),
            labels: AppSettings.videoOutputLabels,
            value: settings.videoOutput,
            onSelected: (v) => notifier.update(videoOutput: v),
          ),
        ],
      ),
  ];
}

// ── Erika ─────────────────────────────────────────────────
List<Widget> _erikaChildren(
  BuildContext context,
  AppSettings settings,
  SettingsNotifier notifier,
) {
  return [
    // 启动设备能力评估结果（HDR/GL/Vulkan/硬解/DV）+ 路由策略预览
    const DeviceCapabilityCard(),
    // 823：网络缓冲（与 MPV 侧「缓冲」组对齐）。
    //
    // 【为什么必须有】Erika 原生 HTTP 预读默认只有 **2 MiB**——40 Mbps 片源
    // 只够 0.4 秒，点「继续播放」时网络一抖就报「播放失败，重试」。MPV 侧
    // 一直有 demuxer-max-bytes 兜着，只有 iOS 缺，故把这两项暴露出来。
    SettingsGroupCard(
      icon: Icons.sd_storage_outlined,
      title: '缓冲',
      children: [
        settingsTvSliderRow(
          context: context,
          tvMode: settings.tvMode,
          icon: Icons.download_outlined,
          title: '预读大小',
          subtitle: '提前缓冲的数据量（越大越抗网络抖动，也越费内存），默认 32 MB',
          sliderKey: 'erikaReadAheadMb',
          value: settings.erikaReadAheadMb.toDouble(),
          min: 16,
          max: 128,
          divisions: 7,
          label: '${settings.erikaReadAheadMb} MB',
          step: 16,
          onChanged: (v) => notifier.update(erikaReadAheadMb: v.round()),
        ),
        settingsTvSliderRow(
          context: context,
          tvMode: settings.tvMode,
          icon: Icons.timer_outlined,
          title: '回退缓存',
          subtitle: '往回拖进度时免重新下载的范围，默认 64 MB',
          sliderKey: 'erikaBackBufferMb',
          value: settings.erikaBackBufferMb.toDouble(),
          min: 16,
          max: 256,
          divisions: 15,
          label: '${settings.erikaBackBufferMb} MB',
          step: 16,
          onChanged: (v) => notifier.update(erikaBackBufferMb: v.round()),
        ),
      ],
    ),
    SettingsGroupCard(
      icon: Icons.info_outlined,
      title: '内核',
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'Erika：原生位图字幕（PGS/VobSub）、原生 GPU 弹幕、'
            '真 HDR10/EDR 输出。\n'
            '输出模式由 Erika 按显示能力协商（HDR/EDR 或 SDR），不再按片源自动切内核。'
            'Android HDR 需可渲染（Vulkan/GLES3，能力卡片可查）：'
            '真 HDR10 另需 Vulkan + HDR 显示，无 HDR 显示时自动回退 SDR。',
            style: TextStyle(fontSize: 12, color: HimiText.t54(context)),
          ),
        ),
        SettingsRow(
          icon: Icons.headphones_outlined,
          title: '后台播放',
          subtitle: '切后台/锁屏后继续播放音频，可在控制中心遥控',
          detail: 'iOS 切后台或锁屏后继续播放音频，并显示片名/封面于锁屏与'
              '控制中心（可播放/暂停/跳进度/切集）。关闭则切后台即暂停。',
          trailing: GlassSwitch(
            value: settings.erikaBackgroundPlayback,
            onChanged: (v) =>
                notifier.update(erikaBackgroundPlayback: v),
          ),
        ),
        settingOptionTile(
          context: context,
          tvMode: settings.tvMode,
          icon: Icons.auto_awesome_outlined,
          title: '超分档',
          subtitle: '跟随画质增强 / MetalFX 空间超分 / 视频超分（VSR）/ FSR 1.0；'
              '条件不满足时引擎自动回落并标注原因',
          labels: {
            for (final c in ErikaUpscalerChoice.values) c.id: c.label,
          },
          value: settings.erikaUpscalerChoice,
          onSelected: (v) => notifier.update(erikaUpscalerChoice: v),
        ),
      ],
    ),
  ];
}

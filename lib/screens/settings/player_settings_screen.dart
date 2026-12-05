import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';
import 'package:himi_syncwatch/services/player/player_engine.dart';

/// 播放器设置枢纽页：默认播放器说明 / 播放器配置入口 / 网速 / 弹幕配置。
///
/// 引擎专属设置（解码/音频/视频输出）在「播放器配置」tabbed 子页。
/// 默认播放器为平台默认：**Android / 鸿蒙 / Windows 使用 MPV，
/// iOS 使用 Erika**（MDK 作为 TV 备选内核保留在设置里）。
/// 每次进入播放器从平台默认开始；播放页顶栏切换仅当前播放会话生效，
/// 不改变默认，剧集下一集沿用当前内核。
///
/// 701：行统一走 `SettingsRow` 规格（图标 + 标题 + 副标题 + 右控件）。
class PlayerSettingsScreen extends ConsumerWidget {
  const PlayerSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return SettingsSubPage(
      pageKey: const ValueKey('playerSettingsPage'),
      title: '播放器',
      children: [
        // 690：分组玻璃卡片——播放引擎 / 播放行为 / 弹幕
        SettingsGroupCard(
          icon: Icons.memory_outlined,
          title: '播放引擎',
          children: [
            // 694：默认播放引擎（可改，写 playerKernel）——选项/文案只写
            // **当前平台**引擎（TV：MDK / MPV；手机：MPV；iOS：Erika）。
            // 每次进入播放器从默认引擎开始；播放页切换仅当前播放，下一集
            // 沿用当前内核。
            KeyedSubtree(
              key: const ValueKey('defaultPlayerInfo'),
              child: Builder(builder: (context) {
                final engines = PlayerEngineFactory.supportedEngines(
                    tvMode: settings.tvMode);
                final names = engines.map((e) => e.label).join(' / ');
                return settingOptionTile(
                  context: context,
                  tvMode: settings.tvMode,
                  icon: Icons.play_circle_outlined,
                  title: '默认播放器',
                  subtitle: '当前平台（$names）：每次进入播放器从默认引擎开始；'
                      '播放页切换仅当前播放，下一集沿用当前内核',
                  labels: {for (final e in engines) e.id: e.label},
                  value: PlayerEngineFactory.resolveSelectedEngine(
                          settings.playerKernel,
                          tvMode: settings.tvMode)
                      .id,
                  onSelected: (v) => notifier.update(playerKernel: v),
                );
              }),
            ),
            settingsNavRow(
              key: const ValueKey('engineConfigEntry'),
              context: context,
              tvMode: settings.tvMode,
              icon: Icons.tune_outlined,
              title: '播放器配置',
              subtitle: '各引擎解码/音频/视频设置',
              onTap: () => context.push('/settings/player/engine-config'),
            ),
          ],
        ),
        SettingsGroupCard(
          icon: Icons.playlist_play_outlined,
          title: '播放行为',
          children: [
            settingsNavRow(
              key: const ValueKey('introOutroConfigEntry'),
              context: context,
              tvMode: settings.tvMode,
              icon: Icons.skip_next_outlined,
              title: '片头片尾配置',
              subtitle: '跳过提示、手动标记与自动跳过',
              onTap: () => context.push('/settings/player/intro-outro'),
            ),
            settingsSwitchRow(
              tvMode: settings.tvMode,
              icon: Icons.speed_outlined,
              title: '显示网速',
              subtitle: '播放页顶栏显示网速',
              detail: '播放页顶栏显示网速（MPV 为视频流加载速度；'
                  'MDK/Erika 为设备下载速度近似）',
              value: settings.showNetworkSpeed,
              onChanged: (v) => notifier.update(showNetworkSpeed: v),
            ),
          ],
        ),
        SettingsGroupCard(
          icon: Icons.forum_outlined,
          title: '弹幕',
          children: [
            settingsNavRow(
              key: const ValueKey('danmakuConfigEntry'),
              context: context,
              tvMode: settings.tvMode,
              icon: Icons.subtitles_outlined,
              title: '弹幕配置',
              subtitle: '弹幕源、行数、屏蔽与样式',
              onTap: () => context.push('/settings/player/danmaku'),
            ),
          ],
        ),
      ],
    );
  }
}

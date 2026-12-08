
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/models/top_bar_clock_format.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';

/// 通用设置子页：TV 模式 / 同步。
///
/// 701：行统一走 `SettingsRow` 规格（图标 + 标题 + 副标题 + 右控件）。
class GeneralSettingsScreen extends ConsumerWidget {
  const GeneralSettingsScreen({super.key});

  /// 测试用平台覆盖（642）。
  ///
  /// 真实判定是 `Platform.isAndroid`，但 `flutter test` 跑在 Linux 主机上，
  /// 无法用 `debugDefaultTargetPlatformOverride` 影响 `dart:io` 的
  /// `Platform.isAndroid` → 需要这个显式开关验证「TV 模式开关仅安卓可见」。
  @visibleForTesting
  static bool? debugPlatformIsAndroidOverride;

  /// TV 模式开关是否显示：**仅安卓**（642）。
  ///
  /// TV 模式是「遥控器 D-pad 适配」，只有安卓 TV/盒子有遥控。Windows /
  /// 鸿蒙 / iOS 显示它只会把布局切成 TV 观感却无法用遥控操作。
  @visibleForTesting
  static bool showTvModeSwitch() =>
      // 709：TV/手机彻底分离——模式由安装包决定（kTvEdition/kPhoneEdition
      // 启动时强制写入），设置页不再提供运行时开关（两包都不显示）。
      false;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return SettingsSubPage(
      pageKey: const ValueKey('generalSettingsPage'),
      title: '通用',
      children: [
        // 690：分组玻璃卡片——TV 与遥控 / 同步 / 诊断
        if (showTvModeSwitch() || !settings.tvMode || settings.tvMode)
          SettingsGroupCard(
            icon: Icons.tv_outlined,
            title: 'TV 与遥控',
            children: [
              // TV 模式：仅安卓显示（642）
              if (showTvModeSwitch())
                settingsSwitchRow(
                  tvMode: settings.tvMode,
                  icon: Icons.tv_outlined,
                  title: 'TV 模式',
                  subtitle: '适配遥控器：方向键导航，OK 键选择',
                  value: settings.tvMode,
                  onChanged: (v) => notifier.update(tvMode: v),
                ),
              // 同步到 TV：TV 模式下隐藏（TV 是被推送方）
              if (!settings.tvMode)
                settingsSwitchRow(
                  tvMode: settings.tvMode,
                  icon: Icons.cast_outlined,
                  title: '同步到 TV',
                  subtitle: '服务器页显示电视机控件，可发现局域网 TV 并推送配置',
                  value: settings.tvSyncEnabled,
                  onChanged: (v) => notifier.update(tvSyncEnabled: v),
                ),
              if (settings.tvMode)
                KeyedSubtree(
                  key: const ValueKey('topBarClockSetting'),
                  child: settingOptionTile(
                    context: context,
                    tvMode: settings.tvMode,
                    icon: Icons.schedule_outlined,
                    title: '顶栏时间',
                    subtitle: '播放器左上角显示系统时间，控制栏隐藏后仍显示',
                    labels: const {
                      'off': '关闭',
                      '12h': '12 小时制',
                      '24h': '24 小时制',
                    },
                    value: settings.topBarClockFormat.storageValue,
                    onSelected: (value) => notifier.update(
                      topBarClockFormat: TopBarClockFormat.fromStorage(value),
                    ),
                  ),
                ),
            ],
          ),
        SettingsGroupCard(
          icon: Icons.sync_alt_outlined,
          title: '同步',
          children: [
            settingsNavRow(
              key: const ValueKey('traktSettingsEntry'),
              context: context,
              tvMode: settings.tvMode,
              icon: Icons.sync_alt_outlined,
              title: 'Trakt 同步',
              subtitle: '跨服务器同步已看状态与播放进度',
              onTap: () => context.push('/settings/general/trakt'),
            ),
          ],
        ),
        // 697：「导出运行日志」已迁到「实验性 → 诊断」，此处不再重复。
      ],
    );
  }
}
